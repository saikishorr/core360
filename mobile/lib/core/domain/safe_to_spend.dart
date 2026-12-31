import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'forecast.dart';
import 'invest.dart';
import 'snapshot.dart';

/// Safe-to-spend today within the pay cycle. Mirrors backend Domain/Common/SafeToSpendServices.cs – same test vectors.
/// Transfers and adjustments never count as income or spending; expected transactions are ignored; SIPs and savings-goal
/// contributions are set aside in full every cycle.

int _dayNo(DateTime d) => DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

DateTime _date(DateTime d) => DateTime(d.year, d.month, d.day);

int _daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

/// Calendar month arithmetic clamped to the month's last day (like .NET AddMonths).
DateTime addMonthsClamped(DateTime d, int months) {
  final first = DateTime(d.year, d.month + months);
  final last = _daysInMonth(first.year, first.month);
  return DateTime(first.year, first.month, d.day > last ? last : d.day);
}

DateTime _addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

final class CashItem {
  const CashItem(this.kind, this.name, this.date, this.amountMinor, [this.record]);

  /// income · bill · subscription · recharge · emi · sip · savings.
  final String kind;
  final String name;
  final DateTime date;
  final int amountMinor;

  /// The source record (device only), e.g. the subscription for "Recharged today".
  final Json? record;
}

final class SafeToSpendResult {
  const SafeToSpendResult({
    required this.cycleStart,
    required this.nextPayday,
    required this.daysLeft,
    required this.incomeMinor,
    required this.upcomingIncomeMinor,
    required this.spentMinor,
    required this.spentTodayMinor,
    required this.committedMinor,
    required this.availableMinor,
    required this.dailyAllowanceMinor,
    required this.safeTodayMinor,
    required this.upcoming,
  });

  final DateTime cycleStart;
  final DateTime nextPayday;
  final int daysLeft;
  final int incomeMinor;
  final int upcomingIncomeMinor;
  final int spentMinor;
  final int spentTodayMinor;
  final int committedMinor;

  /// Income this cycle (received + recurring still due) − spending before today − commitments still due.
  final int availableMinor;

  /// ⌊available ÷ days left (today included)⌋ – may be negative when overspent.
  final int dailyAllowanceMinor;

  /// Allowance − spent today. Negative = over today's allowance.
  final int safeTodayMinor;
  final List<CashItem> upcoming;
}

abstract final class SafeToSpend {
  static DateTime paydayIn(int year, int month, int day) {
    final last = _daysInMonth(year, month);
    final d = day < 1 ? 1 : day;
    return DateTime(year, month, d > last ? last : d);
  }

  /// The cycle containing [today]: [last payday ≤ today, next payday).
  static (DateTime, DateTime) cycle(int paydayDay, DateTime today) {
    final t = _date(today);
    final current = paydayIn(t.year, t.month, paydayDay);
    final next = DateTime(t.year, t.month + 1);
    final prev = DateTime(t.year, t.month - 1);
    return _dayNo(t) >= _dayNo(current) ? (current, paydayIn(next.year, next.month, paydayDay)) : (paydayIn(prev.year, prev.month, paydayDay), current);
  }

  static int floorDiv(int a, int b) => a ~/ b - (a % b != 0 && (a < 0) != (b < 0) ? 1 : 0);

  static int _ceilDiv(int a, int b) => (a + b - 1) ~/ b;

  static Iterable<DateTime> _occurrences(DateTime first, DateTime Function(DateTime) step, DateTime from, DateTime until, {DateTime? end}) sync* {
    var d = _date(first);
    for (var guard = 0; _dayNo(d) < _dayNo(until) && guard < 400; guard++, d = step(d)) {
      if (end != null && _dayNo(d) > _dayNo(end)) return;
      if (_dayNo(d) >= _dayNo(from)) yield d;
    }
  }

  /// The due date after [d]. Months end on their last day (31 January, then 28 February). With [anchorDay], the day the
  /// template started on, the date returns to that day as soon as a month has it (31 March) instead of staying on the 28th.
  static DateTime recurrenceNext(DateTime d, String? frequency, int interval, {int? anchorDay}) {
    final n = interval < 1 ? 1 : interval;
    DateTime months(int m) {
      final next = addMonthsClamped(d, m);
      if (anchorDay == null || anchorDay <= d.day || d.day != _daysInMonth(d.year, d.month)) return next;
      final last = _daysInMonth(next.year, next.month);
      return DateTime(next.year, next.month, anchorDay > last ? last : anchorDay);
    }

    return switch (frequency) {
      'daily' => _addDays(d, n),
      'weekly' => _addDays(d, 7 * n),
      'quarterly' => months(3 * n),
      'yearly' => months(12 * n),
      _ => months(n),
    };
  }

  static DateTime _renewalNext(DateTime d, String? cycle) => switch (cycle) {
        'weekly' => _addDays(d, 7),
        'quarterly' => addMonthsClamped(d, 3),
        'halfYearly' => addMonthsClamped(d, 6),
        'yearly' => addMonthsClamped(d, 12),
        _ => addMonthsClamped(d, 1),
      };

  static SafeToSpendResult compute(
    int paydayDay,
    DateTime today, {
    required Iterable<Json> transactions,
    Iterable<Json> recurring = const [],
    Iterable<Json> subscriptions = const [],
    Iterable<Json> loanPayments = const [],
    Iterable<Json> investments = const [],
    Iterable<Json> goals = const [],
    Iterable<Json> contributions = const [],
    Iterable<Json> sipPlans = const [],
  }) {
    final t = _date(today);
    final (start, next) = cycle(paydayDay, t);
    final daysLeft = _dayNo(next) - _dayNo(t);
    var income = 0, spent = 0, spentToday = 0;
    for (final x in transactions) {
      final at = x.utc('occurredAtUtc');
      if (at == null || x['status'] == 'expected') continue;
      final d = _dayNo(AppTime.local(at));
      if (d < _dayNo(start) || d > _dayNo(t)) continue;
      final amount = x.integer('amountMinor');
      if (x['transactionType'] == 'income') income += amount;
      if (x['transactionType'] == 'expense') {
        spent += amount;
        if (d == _dayNo(t)) spentToday += amount;
      }
    }

    final items = <CashItem>[];
    for (final r in recurring) {
      final type = r['transactionType'];
      final first = r.date('nextDueDate');
      if (r['isActive'] == false || first == null || (type != 'income' && type != 'expense')) continue;
      for (final d in _occurrences(first, (x) => recurrenceNext(x, r.strOrNull('frequency'), r.integer('interval', 1)), t, next, end: r.date('endDate'))) {
        items.add(CashItem(type == 'income' ? 'income' : 'bill', r.str('name'), d, r.integer('amountMinor')));
      }
    }
    for (final s in subscriptions) {
      final first = s.date('nextRenewalDate');
      if (s['status'] != 'active' || first == null) continue;
      final kind = switch (s['kind']) { 'recharge' => 'recharge', 'bill' => 'bill', _ => 'subscription' };
      final validity = s.integer('validityDays');
      for (final d in _occurrences(first, validity > 0 ? (x) => _addDays(x, validity) : (x) => _renewalNext(x, s.strOrNull('billingCycle')), t, next)) {
        items.add(CashItem(kind, s.str('name'), d, s.integer('amountMinor'), s));
      }
    }
    for (final p in loanPayments) {
      final due = p.date('dueDate');
      if (p['status'] == 'due' && due != null && _dayNo(due) < _dayNo(next)) items.add(CashItem('emi', 'EMI', due, p.integer('amountMinor')));
    }
    for (final i in investments) {
      final sip = i.integer('sipAmountMinor');
      if (i['isClosed'] != true && sip > 0) items.add(CashItem('sip', i.str('name'), start, sip));
    }
    // Invest360 SIPs: every instalment of the cycle stays reserved (purchases are investment movements, never "spent").
    for (final p in sipPlans) {
      if ((p['status'] ?? 'active') != 'active' || p['isDeleted'] == true) continue;
      for (final d in InvestMath.planDates(p, start, next.subtract(const Duration(days: 1)))) {
        items.add(CashItem('sip', 'SIP instalment', d, InvestMath.sipAmountOn(p, d)));
      }
    }
    for (final g in goals) {
      final target = g.date('targetDate');
      if ((g['status'] ?? 'active') != 'active' || target == null || _dayNo(target) <= _dayNo(t)) continue;
      final savedBefore = contributions.where((c) => c['savingsGoalId'] == g['id'] && c.date('date') != null && _dayNo(c.date('date')!) < _dayNo(start)).fold(0, (a, c) => a + c.integer('amountMinor'));
      final remaining = g.integer('targetAmountMinor') - savedBefore;
      if (remaining <= 0) continue;
      final m = (target.year - t.year) * 12 + target.month - t.month;
      items.add(CashItem('savings', g.str('name'), start, _ceilDiv(remaining, m < 1 ? 1 : m)));
    }

    final upcomingIncome = items.where((i) => i.kind == 'income').fold(0, (a, i) => a + i.amountMinor);
    final committed = items.where((i) => i.kind != 'income').fold(0, (a, i) => a + i.amountMinor);
    final available = income + upcomingIncome - (spent - spentToday) - committed;
    final allowance = floorDiv(available, daysLeft);
    items.sort((a, b) {
      final o = _dayNo(a.date).compareTo(_dayNo(b.date));
      if (o != 0) return o;
      final n = a.name.compareTo(b.name);
      return n != 0 ? n : a.kind.compareTo(b.kind);
    });
    return SafeToSpendResult(
      cycleStart: start,
      nextPayday: next,
      daysLeft: daysLeft,
      incomeMinor: income,
      upcomingIncomeMinor: upcomingIncome,
      spentMinor: spent,
      spentTodayMinor: spentToday,
      committedMinor: committed,
      availableMinor: available,
      dailyAllowanceMinor: allowance,
      safeTodayMinor: allowance - spentToday,
      upcoming: items,
    );
  }

  /// From local records; null until a payday is set in the planning profile.
  static SafeToSpendResult? of(DataSnapshot s, DateTime today) {
    final payday = Planning.profile(s)?.intOrNull('paydayDayOfMonth');
    if (payday == null) return null;
    return compute(
      payday,
      today,
      transactions: s[EntityType.transaction],
      recurring: s[EntityType.recurringTransaction],
      subscriptions: s[EntityType.subscription],
      loanPayments: s[EntityType.loanPayment],
      investments: s[EntityType.investment],
      sipPlans: s[EntityType.sipPlan],
      goals: s[EntityType.savingsGoal],
      contributions: s[EntityType.savingsContribution],
    );
  }

  /// Home-screen widget line, or '' when not configured.
  static String widgetLine(SafeToSpendResult? r) => r == null
      ? ''
      : r.safeTodayMinor < 0
          ? 'Over today by ${MoneyFmt.format(-r.safeTodayMinor)} · payday in ${r.daysLeft}d'
          : 'Safe to spend ${MoneyFmt.format(r.safeTodayMinor)} · payday in ${r.daysLeft}d';
}

/// Prepaid recharge prediction: next due = last recharge + plan validity (same on the server).
abstract final class RechargePredictor {
  static DateTime? next(DateTime? lastPaidOn, int? validityDays) =>
      lastPaidOn == null || validityDays == null || validityDays <= 0 ? null : _addDays(lastPaidOn, validityDays);
}
