import 'dart:math' as math;

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'calculators.dart';
import 'invest.dart';
import 'safe_to_spend.dart';
import 'snapshot.dart';

/// Personal finance maths. Mirrors backend Domain/Common/PersonalFinance.cs – same test vectors.
abstract final class SpendingAnomalies {
  static const minHistory = 5;

  /// Middle value; the mean of the two middle values (rounded down) for an even count.
  static int median(Iterable<int> values) {
    final s = values.toList()..sort();
    if (s.isEmpty) return 0;
    final m = s.length ~/ 2;
    return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) ~/ 2;
  }

  /// The amount above which an expense is unusual for its category: the larger of 3 × median and median + 5 × the median
  /// absolute deviation, but at least [floorMinor] above the median. Null with fewer than five earlier expenses.
  static int? threshold(Iterable<int> history, {int floorMinor = 50000}) {
    if (history.length < minHistory) return null;
    final m = median(history);
    final mad = median(history.map((v) => (v - m).abs()));
    return math.max<int>(math.max<int>(3 * m, m + 5 * mad), m + floorMinor);
  }
}

abstract final class FinancialHealth {
  /// Months the liquid money would last at the average monthly expense, one decimal (rounded down). Null without expenses.
  static double? emergencyMonths(int liquidMinor, int monthlyExpenseMinor) =>
      monthlyExpenseMinor <= 0 ? null : math.max<int>(0, liquidMinor) * 10 ~/ monthlyExpenseMinor / 10;

  /// Share of income in basis points (3500 = 35 %), rounded down towards zero. Null without income.
  static int? shareBps(int partMinor, int incomeMinor) => incomeMinor <= 0 ? null : partMinor * 10000 ~/ incomeMinor;

  /// Money still missing to a fund of [targetMonths] months of expenses.
  static int emergencyGap(int liquidMinor, int monthlyExpenseMinor, int targetMonths) =>
      math.max<int>(0, monthlyExpenseMinor * targetMonths - math.max<int>(0, liquidMinor));
}

typedef SalaryPlanResult = ({int commitments, int essentials, int emergency, int goals, int flexible, int shortfall});

/// A starting point for splitting a salary: commitments first, then usual essentials, then up to half of what is left for
/// the emergency fund until it is full, then what the savings goals need. The rest is flexible. The user confirms it.
SalaryPlanResult suggestSalaryPlan({required int salary, required int commitments, required int essentials, required int emergencyGap, required int goals}) {
  var left = math.max<int>(0, salary);
  int take(int want) {
    final got = math.min<int>(left, math.max<int>(0, want));
    left -= got;
    return got;
  }

  final c = take(commitments);
  final e = take(essentials);
  final em = take(math.min<int>(emergencyGap, left ~/ 2));
  final g = take(goals);
  return (commitments: c, essentials: e, emergency: em, goals: g, flexible: left, shortfall: math.max<int>(0, commitments) + math.max<int>(0, essentials) - c - e);
}

/// [surchargeApplies]: income above ₹50 lakh; the surcharge is not included in [totalMinor].
typedef TaxResult = ({int taxableMinor, int slabTaxMinor, int rebateMinor, int cessMinor, int totalMinor, bool surchargeApplies});

/// Income tax estimate for a salaried resident below 60 in tax year 2026-27 (Income-tax Act 2025, sections 19, 156 and
/// 202). Only salary at slab rates: no capital gains, other special-rate income or surcharge. Not tax advice.
abstract final class IndiaTax {
  static const taxYear = '2026-27';
  static const _lakh = 10000000; // ₹1,00,000 in paise
  static const _top = 1 << 52;
  static const _newSlabs = [(4 * _lakh, 0), (8 * _lakh, 5), (12 * _lakh, 10), (16 * _lakh, 15), (20 * _lakh, 20), (24 * _lakh, 25), (_top, 30)];
  static const _oldSlabs = [(_lakh * 5 ~/ 2, 0), (5 * _lakh, 5), (10 * _lakh, 20), (_top, 30)];

  static TaxResult newRegime(int grossSalaryMinor) {
    final taxable = math.max<int>(0, grossSalaryMinor - 7500000);
    final tax = _slabTax(taxable, _newSlabs);
    return _finish(taxable, tax, taxable <= 12 * _lakh ? math.min<int>(tax, 6000000) : math.max<int>(0, tax - (taxable - 12 * _lakh)));
  }

  static TaxResult oldRegime(int grossSalaryMinor, {int section80C = 0, int section80D = 0, int homeLoanInterest = 0, int hraExempt = 0, int other = 0}) {
    final deductions = 5000000 +
        section80C.clamp(0, 15000000) +
        math.max<int>(0, section80D) +
        homeLoanInterest.clamp(0, 20000000) +
        math.max<int>(0, hraExempt) +
        math.max<int>(0, other);
    final taxable = math.max<int>(0, grossSalaryMinor - deductions);
    final tax = _slabTax(taxable, _oldSlabs);
    return _finish(taxable, tax, taxable <= 5 * _lakh ? math.min<int>(tax, 1250000) : 0);
  }

  static TaxResult _finish(int taxable, int tax, int rebate) {
    final cess = (tax - rebate) * 4 ~/ 100;
    return (taxableMinor: taxable, slabTaxMinor: tax, rebateMinor: rebate, cessMinor: cess, totalMinor: tax - rebate + cess, surchargeApplies: taxable > 50 * _lakh);
  }

  static int _slabTax(int taxable, List<(int, int)> slabs) {
    var tax = 0;
    var lower = 0;
    for (final (upper, rate) in slabs) {
      if (taxable <= lower) break;
      tax += (math.min<int>(taxable, upper) - lower) * rate ~/ 100;
      lower = upper;
    }
    return tax;
  }
}

typedef NetWorth = ({int accounts, int investments, int portfolio, int assets, int receivables, int liabilities, int total});
typedef SpendingAnomaly = ({Json transaction, String category, int usualMinor, int thresholdMinor});
typedef HealthFigures = ({
  int months,
  int liquid,
  int income,
  int expense,
  int emi,
  double? emergencyMonths,
  int? savingsRateBps,
  int? emiShareBps,
});

/// Read models over the local records (same rules as the server's FinanceService).
abstract final class FinanceView {
  static NetWorth netWorth(DataSnapshot s, DateTime today) {
    var accounts = 0;
    for (final a in s[EntityType.financialAccount]) {
      if (a['includeInNetWorth'] != false) accounts += FinanceCalc.balance(a, s[EntityType.transaction]);
    }
    final investments = s[EntityType.investment].where((i) => !i.flag('isClosed')).fold(0, (sum, i) => sum + i.integer('currentValueMinor'));
    final portfolio = PortfolioMath.build(s[EntityType.investmentTransaction], s[EntityType.pricePoint], today).totals.valueMinor;
    var receivables = 0;
    var liabilities = 0;
    for (final l in s[EntityType.loan].where((l) => l['status'] == 'active')) {
      final left = FinanceCalc.loanOutstanding(l, s[EntityType.loanPayment]);
      l['direction'] == 'lent' ? receivables += left : liabilities += left;
    }
    var assets = 0;
    for (final a in s[EntityType.assetItem].where((a) => !a.flag('isClosed') && a['includeInNetWorth'] != false)) {
      a['kind'] == 'otherLiability' ? liabilities += a.integer('valueMinor') : assets += a.integer('valueMinor');
    }
    return (
      accounts: accounts,
      investments: investments,
      portfolio: portfolio,
      assets: assets,
      receivables: receivables,
      liabilities: liabilities,
      total: accounts + investments + portfolio + assets + receivables - liabilities,
    );
  }

  /// Averages use the complete months (at most three) before [today] that have transactions.
  static HealthFigures health(DataSnapshot s, DateTime today) {
    var months = 0;
    var income = 0;
    var expense = 0;
    for (var i = 1; i <= 3; i++) {
      final from = DateTime(today.year, today.month - i);
      final (inc, exp) = totals(s, from, DateTime(from.year, from.month + 1));
      if (inc == 0 && exp == 0) continue;
      months++;
      income += inc;
      expense += exp;
    }
    if (months > 0) {
      income ~/= months;
      expense ~/= months;
    }
    final liquid = s[EntityType.financialAccount]
        .where((a) => const {'cash', 'bank', 'digitalWallet'}.contains(a['accountType']))
        .fold(0, (sum, a) => sum + math.max<int>(0, FinanceCalc.balance(a, s[EntityType.transaction])));
    final emi = s[EntityType.loan].where((l) => l['status'] == 'active' && l['direction'] == 'borrowed').fold(0, (sum, l) => sum + l.integer('emiAmountMinor'));
    return (
      months: months,
      liquid: liquid,
      income: income,
      expense: expense,
      emi: emi,
      emergencyMonths: FinancialHealth.emergencyMonths(liquid, expense),
      savingsRateBps: FinancialHealth.shareBps(income - expense, income),
      emiShareBps: FinancialHealth.shareBps(emi, income),
    );
  }

  /// (income, expense) of recorded transactions in `[from, until)` by local date.
  static (int, int) totals(DataSnapshot s, DateTime from, DateTime until) {
    var income = 0;
    var expense = 0;
    final (start, end) = (AppTime.startOfDayUtc(from), AppTime.startOfDayUtc(until));
    for (final t in s[EntityType.transaction]) {
      final kind = t['transactionType'];
      if (t['status'] == 'expected' || (kind != 'income' && kind != 'expense')) continue;
      final at = t.utc('occurredAtUtc');
      if (at == null || at.isBefore(start) || !at.isBefore(end)) continue;
      kind == 'income' ? income += t.integer('amountMinor') : expense += t.integer('amountMinor');
    }
    return (income, expense);
  }

  /// Expenses of the last 30 days far above the usual amount of their category in the 180 days before.
  static List<SpendingAnomaly> anomalies(DataSnapshot s, DateTime nowUtc) {
    final split = nowUtc.subtract(const Duration(days: 30));
    final from = split.subtract(const Duration(days: 180));
    final names = {for (final c in s[EntityType.financialCategory]) c.id: c.str('name')};
    final byCategory = <String, List<Json>>{};
    for (final t in s[EntityType.transaction]) {
      final at = t.utc('occurredAtUtc');
      final category = t.strOrNull('categoryId');
      if (t['transactionType'] != 'expense' || t['status'] == 'expected' || category == null || at == null || at.isBefore(from)) continue;
      (byCategory[category] ??= []).add(t);
    }
    final result = <SpendingAnomaly>[];
    byCategory.forEach((category, rows) {
      final history = [for (final t in rows) if (t.utc('occurredAtUtc')!.isBefore(split)) t.integer('amountMinor')];
      final limit = SpendingAnomalies.threshold(history);
      if (limit == null) return;
      final usual = SpendingAnomalies.median(history);
      for (final t in rows) {
        if (!t.utc('occurredAtUtc')!.isBefore(split) && t.integer('amountMinor') > limit) {
          result.add((transaction: t, category: names[category] ?? 'Uncategorised', usualMinor: usual, thresholdMinor: limit));
        }
      }
    });
    return result..sort((a, b) => b.transaction.str('occurredAtUtc').compareTo(a.transaction.str('occurredAtUtc')));
  }

  /// What each active savings goal with a future target date needs per month.
  static List<({String name, int minor})> goalNeeds(DataSnapshot s, DateTime today) {
    final out = <({String name, int minor})>[];
    for (final g in s[EntityType.savingsGoal].where((g) => g['status'] == 'active')) {
      final target = g.date('targetDate');
      if (target == null || !target.isAfter(today)) continue;
      final saved = s[EntityType.savingsContribution].where((c) => c['savingsGoalId'] == g.id).fold(0, (a, c) => a + c.integer('amountMinor'));
      final left = g.integer('targetAmountMinor') - saved;
      if (left <= 0) continue;
      final months = math.max<int>(1, (target.year - today.year) * 12 + target.month - today.month);
      out.add((name: g.str('name'), minor: (left + months - 1) ~/ months));
    }
    return out;
  }

  /// Balance of the accounts in the net worth at the start of [day], from their opening balances and transactions.
  static int accountsAt(DataSnapshot s, DateTime day) {
    final before = AppTime.startOfDayUtc(day);
    final txs = [for (final t in s[EntityType.transaction]) if (t.utc('occurredAtUtc')?.isBefore(before) ?? false) t];
    return s[EntityType.financialAccount].where((a) => a['includeInNetWorth'] != false).fold(0, (sum, a) => sum + FinanceCalc.balance(a, txs));
  }
}

/// [months] until the loan is repaid and the interest still to be paid.
typedef Payoff = ({int months, int interestMinor});

abstract final class LoanPayoff {
  /// Projection on the reducing balance with a fixed monthly payment. Null when the payment does not cover the interest,
  /// so the loan would never be repaid.
  static Payoff? of({required int outstandingMinor, required int annualRateBps, required int paymentMinor}) {
    var balance = outstandingMinor;
    var interest = 0;
    for (var month = 0; month <= 1200; month++) {
      if (balance <= 0) return (months: month, interestMinor: interest);
      final due = (balance * annualRateBps / 120000).round();
      if (paymentMinor <= due) return null;
      interest += due;
      balance += due - paymentMinor;
    }
    return null;
  }
}

/// The pay cycle a salary plan is for, and the salary that opened it.
final class SalaryCycle {
  const SalaryCycle._(this.payday, this.start, this.next, this.salary);

  /// Day of the month from the planning profile, else the day of the latest salary.
  final int payday;
  final DateTime start;
  final DateTime next;

  /// The recorded salary of this cycle; null when none is recorded yet.
  final Json? salary;

  /// There is one plan per month, named after the month the cycle starts in.
  DateTime get month => DateTime(start.year, start.month);

  static DateTime _dayOf(Json t) => AppTime.dateOnly(AppTime.local(t.utc('occurredAtUtc')!));

  /// Salaries often arrive some days before the payday (weekend, holiday). One paid in the week before a payday belongs to
  /// the cycle that this payday starts, so the plan for it is offered at once.
  static SalaryCycle of(DataSnapshot s, DateTime today) {
    final categories = {for (final c in s[EntityType.financialCategory]) if (c['kind'] != 'expense' && c.str('name').toLowerCase().contains('salary')) c.id};
    final oldest = DateTime(today.year, today.month, today.day - 45);
    final paid = [
      for (final t in s[EntityType.transaction])
        if (t['transactionType'] == 'income' && t['status'] != 'expected' && categories.contains(t['categoryId']) && t.utc('occurredAtUtc') != null)
          if (_dayOf(t) case final d when !d.isAfter(today) && d.isAfter(oldest)) t,
    ]..sort((a, b) => b.str('occurredAtUtc').compareTo(a.str('occurredAtUtc')));
    final payday = s[EntityType.planningProfile].firstOrNull?.intOrNull('paydayDayOfMonth') ?? (paid.isEmpty ? 1 : _dayOf(paid.first).day);
    DateTime weekBefore(DateTime d) => DateTime(d.year, d.month, d.day - 7);
    var (start, next) = SafeToSpend.cycle(payday, today);
    if (paid.any((t) => !_dayOf(t).isBefore(weekBefore(next)))) (start, next) = SafeToSpend.cycle(payday, next);
    final mine = paid.where((t) => !_dayOf(t).isBefore(weekBefore(start))).toList()..sort((a, b) => b.integer('amountMinor').compareTo(a.integer('amountMinor')));
    return SalaryCycle._(payday, start, next, mine.firstOrNull);
  }
}

/// Everything a salary plan is based on, read from the records. Amounts are for one pay cycle.
final class SalaryPlanBasis {
  SalaryPlanBasis._({
    required this.month,
    required this.cycleStart,
    required this.nextPayday,
    required this.transaction,
    required this.salary,
    required this.bills,
    required this.emis,
    required this.sips,
    required this.goals,
    required this.everyday,
    required this.historyMonths,
    required this.emergencyTarget,
    required this.emergencyGap,
    required this.emergencyMonths,
  });

  final DateTime month;
  final DateTime cycleStart;
  final DateTime nextPayday;

  /// The recorded salary this plan starts from; null when none is recorded this month.
  final Json? transaction;
  final int salary;
  final List<CashItem> bills;
  final List<CashItem> emis;
  final List<CashItem> sips;
  final List<({String name, int minor})> goals;

  /// Usual monthly spending without the bills and EMIs above, from the last [historyMonths] complete months.
  final int everyday;
  final int historyMonths;

  /// Months of expenses the user wants to keep as an emergency fund.
  final int emergencyTarget;
  final int emergencyGap;
  final double? emergencyMonths;

  static int sum(List<CashItem> items) => items.fold(0, (a, i) => a + i.amountMinor);

  int get committed => sum(bills) + sum(emis);

  static SalaryPlanBasis of(DataSnapshot s, DateTime today) {
    // From the start of the cycle, so bills due since then are part of the plan even when it is made some days later.
    final cycle = SalaryCycle.of(s, today);
    final (cycleStart, next, salary) = (cycle.start, cycle.next, cycle.salary);
    final result = SafeToSpend.compute(
      cycle.payday,
      cycleStart,
      transactions: const [],
      recurring: s[EntityType.recurringTransaction].where((r) => r['transactionType'] == 'expense'),
      subscriptions: s[EntityType.subscription],
      investments: s[EntityType.investment],
      sipPlans: s[EntityType.sipPlan],
    );
    bool inCycle(DateTime? d) => d != null && !d.isBefore(cycleStart) && d.isBefore(next);
    final emis = <CashItem>[];
    for (final l in s[EntityType.loan].where((l) => l['status'] == 'active' && l['direction'] == 'borrowed')) {
      // Instalments of this cycle, paid or not, plus older ones that are still open.
      final mine = s[EntityType.loanPayment].where((p) {
        final due = p.date('dueDate');
        return p['loanId'] == l.id && (inCycle(due) && p['status'] != 'skipped' || p['status'] == 'due' && (due?.isBefore(next) ?? false));
      }).toList();
      for (final p in mine) {
        emis.add(CashItem('emi', l.str('name'), p.date('dueDate')!, p.integer('amountMinor'), p));
      }
      // Loans whose instalments are not scheduled one by one.
      if (mine.isEmpty && l.integer('emiAmountMinor') > 0) {
        if (_emiDay(l, cycleStart, next) case final day?) emis.add(CashItem('emi', l.str('name'), day, l.integer('emiAmountMinor'), l));
      }
    }
    emis.sort((a, b) => a.date.compareTo(b.date));
    // Bills that were already paid since the salary came in moved on to their next date, so they are read from the payments.
    final names = {
      for (final r in s[EntityType.recurringTransaction]) r.id: r.str('name'),
      for (final x in s[EntityType.subscription]) x.id: x.str('name'),
    };
    final bills = [
      for (final t in s[EntityType.transaction])
        if (t['transactionType'] == 'expense' && t['status'] != 'expected')
          if (names[t['recurringTransactionId']] ?? names[t['subscriptionId']] case final String name)
            if (t.utc('occurredAtUtc') case final at? when inCycle(AppTime.dateOnly(AppTime.local(at))) && !at.isAfter(AppTime.startOfDayUtc(DateTime(today.year, today.month, today.day + 1))))
              CashItem('bill', name, AppTime.dateOnly(AppTime.local(at)), t.integer('amountMinor'), t),
      for (final i in result.upcoming)
        if (const {'bill', 'subscription', 'recharge'}.contains(i.kind)) i,
    ]..sort((a, b) => a.date.compareTo(b.date));
    final h = FinanceView.health(s, today);
    final target = s[EntityType.investmentProfile].firstOrNull?.intOrNull('emergencyFundMonths') ?? 6;
    return SalaryPlanBasis._(
      month: cycle.month,
      cycleStart: cycleStart,
      nextPayday: next,
      transaction: salary,
      salary: salary?.integer('amountMinor') ?? 0,
      bills: bills,
      emis: emis,
      sips: result.upcoming.where((i) => i.kind == 'sip').toList(),
      goals: FinanceView.goalNeeds(s, today),
      everyday: math.max<int>(0, h.expense - sum(bills) - sum(emis)),
      historyMonths: h.months,
      emergencyTarget: target,
      emergencyGap: FinancialHealth.emergencyGap(h.liquid, h.expense, target),
      emergencyMonths: h.emergencyMonths,
    );
  }

  static DateTime? _emiDay(Json loan, DateTime start, DateTime next) {
    final day = loan.intOrNull('emiDayOfMonth') ?? 1;
    for (final m in [DateTime(start.year, start.month), DateTime(start.year, start.month + 1)]) {
      final last = DateTime(m.year, m.month + 1, 0).day;
      final d = DateTime(m.year, m.month, day > last ? last : day);
      if (!d.isBefore(start) && d.isBefore(next)) return d;
    }
    return null;
  }

  /// The proposed split of [salary] in the order bills, EMIs, SIPs, everyday, emergency fund, goals.
  ({int commitments, int essentials, int emergency, int goals, int investments, int flexible, int shortfall}) suggest(int salary) {
    final r = suggestSalaryPlan(salary: salary, commitments: committed + sum(sips), essentials: everyday, emergencyGap: emergencyGap, goals: goals.fold(0, (a, g) => a + g.minor));
    final fixed = math.min<int>(r.commitments, committed);
    return (commitments: fixed, essentials: r.essentials, emergency: r.emergency, goals: r.goals, investments: r.commitments - fixed, flexible: r.flexible, shortfall: r.shortfall);
  }
}
