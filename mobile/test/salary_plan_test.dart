import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/personal_finance.dart';
import 'package:core360/core/domain/safe_to_spend.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:core360/features/finance/finance_screens.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(AppTime.init);

  Json tx(String id, String type, int minor, String day, {String? category, Json extra = const {}}) =>
      {'id': id, 'accountId': 'bank', 'transactionType': type, 'amountMinor': minor, 'status': 'cleared', 'categoryId': category, 'occurredAtUtc': '${day}T06:00:00Z', ...extra};

  /// Payday on the 1st, three complete months of ₹60,000 spending, salary of ₹1,00,000 on 1 June 2026.
  DataSnapshot june({int? payday = 1, List<Json> more = const []}) => DataSnapshot({
        EntityType.planningProfile: [if (payday != null) {'id': 'p', 'paydayDayOfMonth': payday}],
        EntityType.financialCategory: [{'id': 'salary', 'name': 'Salary', 'kind': 'income'}, {'id': 'rent', 'name': 'Rent', 'kind': 'expense'}],
        EntityType.financialAccount: [{'id': 'bank', 'name': 'Bank', 'accountType': 'bank', 'openingBalanceMinor': 20000000, 'includeInNetWorth': true}],
        EntityType.transaction: [
          for (final m in ['03', '04', '05']) tx('spent$m', 'expense', 6000000, '2026-$m-10', category: 'food'),
          tx('pay', 'income', 10000000, '2026-06-01', category: 'salary'),
          tx('rentPaid', 'expense', 2000000, '2026-06-02', category: 'rent', extra: {'recurringTransactionId': 'rent'}),
          ...more,
        ],
        EntityType.recurringTransaction: [
          {'id': 'rent', 'name': 'Rent', 'transactionType': 'expense', 'amountMinor': 2000000, 'frequency': 'monthly', 'interval': 1, 'nextDueDate': '2026-07-02', 'startDate': '2026-01-02', 'isActive': true},
        ],
        EntityType.subscription: [{'id': 'net', 'name': 'Broadband', 'amountMinor': 50000, 'billingCycle': 'monthly', 'status': 'active', 'nextRenewalDate': '2026-06-20'}],
        EntityType.loan: [
          {'id': 'car', 'name': 'Car loan', 'direction': 'borrowed', 'status': 'active', 'principalMinor': 30000000, 'interestRateBps': 900, 'emiAmountMinor': 1000000, 'emiDayOfMonth': 5},
          {'id': 'friend', 'name': 'Lent to a friend', 'direction': 'lent', 'status': 'active', 'principalMinor': 500000, 'emiAmountMinor': 100000},
        ],
        EntityType.investment: [{'id': 'sip', 'name': 'Index fund', 'sipAmountMinor': 500000}],
        EntityType.savingsGoal: [{'id': 'trip', 'name': 'Trip', 'status': 'active', 'targetAmountMinor': 6000000, 'targetDate': '2026-12-15'}],
        EntityType.savingsContribution: [{'id': 'c', 'savingsGoalId': 'trip', 'amountMinor': 600000, 'date': '2026-05-01'}],
      });

  test('the plan counts bills already paid, EMIs, SIPs, goals and usual spending once', () {
    final b = SalaryPlanBasis.of(june(), DateTime(2026, 6, 15));
    expect((b.month, b.cycleStart, b.nextPayday), (DateTime(2026, 6), DateTime(2026, 6), DateTime(2026, 7)));
    expect(b.salary, 10000000);
    expect([for (final i in b.bills) (i.name, i.date, i.amountMinor)], [('Rent', DateTime(2026, 6, 2), 2000000), ('Broadband', DateTime(2026, 6, 20), 50000)]);
    expect([for (final i in b.emis) (i.name, i.date, i.amountMinor)], [('Car loan', DateTime(2026, 6, 5), 1000000)]);
    expect([for (final i in b.sips) i.amountMinor], [500000]);
    expect([for (final g in b.goals) (g.name, g.minor)], [('Trip', 900000)]); // 54,000 left over six months
    expect(b.everyday, 6000000 - 2050000 - 1000000);
    // Bank: 2,00,000 − 1,80,000 + 1,00,000 − 20,000 = 1,00,000; six months of 60,000 are 3,60,000.
    expect(b.emergencyGap, 26000000);

    final r = b.suggest(b.salary);
    // 1,00,000 − (30,500 + 5,000) − 29,500 = 35,000: half of it for the emergency fund, then the goal.
    expect(r, (commitments: 3050000, essentials: 2950000, emergency: 1750000, goals: 900000, investments: 500000, flexible: 850000, shortfall: 0));
    expect(r.commitments + r.essentials + r.emergency + r.goals + r.investments + r.flexible, b.salary);
  });

  test('a salary too small for the commitments shows the shortfall and never plans more than there is', () {
    final b = SalaryPlanBasis.of(june(), DateTime(2026, 6, 15));
    for (final salary in [0, 100000, 3000000, 3300000, 5000000, 6400000]) {
      final r = b.suggest(salary);
      expect(r.commitments + r.essentials + r.emergency + r.goals + r.investments + r.flexible, salary, reason: '$salary');
      expect([r.commitments, r.essentials, r.emergency, r.goals, r.investments, r.flexible].every((v) => v >= 0), isTrue, reason: '$salary');
    }
    expect(b.suggest(5000000).shortfall, 3550000 + 2950000 - 5000000);
  });

  test('scheduled instalments replace the monthly EMI, skipped ones are left out', () {
    final s = june();
    s[EntityType.loan]; // same records, now with instalments
    final withSchedule = DataSnapshot({
      for (final t in EntityType.values) t: s[t],
      EntityType.loanPayment: [
        {'id': '1', 'loanId': 'car', 'dueDate': '2026-05-05', 'amountMinor': 990000, 'status': 'due'}, // overdue
        {'id': '2', 'loanId': 'car', 'dueDate': '2026-06-05', 'amountMinor': 1010000, 'status': 'paid'},
        {'id': '3', 'loanId': 'car', 'dueDate': '2026-07-05', 'amountMinor': 1010000, 'status': 'due'}, // next cycle
        {'id': '4', 'loanId': 'car', 'dueDate': '2026-06-06', 'amountMinor': 5, 'status': 'skipped'},
      ],
    });
    expect([for (final i in SalaryPlanBasis.of(withSchedule, DateTime(2026, 6, 15)).emis) i.amountMinor], [990000, 1010000]);
  });

  test('the pay cycle follows the salary', () {
    (DateTime, DateTime, String?) cycle(DataSnapshot s, DateTime today) {
      final c = SalaryCycle.of(s, today);
      return (c.start, c.next, c.salary?.id);
    }

    // Payday on the 1st: a salary paid on 30 June opens the July cycle at once.
    final early = june(more: [tx('july', 'income', 10500000, '2026-06-30', category: 'salary')]);
    expect(cycle(early, DateTime(2026, 6, 29)), (DateTime(2026, 6), DateTime(2026, 7), 'pay'));
    expect(cycle(early, DateTime(2026, 6, 30)), (DateTime(2026, 7), DateTime(2026, 8), 'july'));
    expect(cycle(early, DateTime(2026, 7, 10)), (DateTime(2026, 7), DateTime(2026, 8), 'july'));
    expect(cycle(early, DateTime(2026, 8, 2)), (DateTime(2026, 8), DateTime(2026, 9), null));
    // Payday on the last day of the month, without a planning profile.
    final last = june(payday: null, more: [tx('end', 'income', 10500000, '2026-12-31', category: 'salary')]);
    expect(cycle(last, DateTime(2027, 1, 2)), (DateTime(2026, 12, 31), DateTime(2027, 1, 31), 'end'));
    expect(SalaryCycle.of(last, DateTime(2027, 1, 2)).month, DateTime(2026, 12));
    // A bonus in another category is not a salary.
    expect(cycle(june(more: [tx('gift', 'income', 99900000, '2026-06-10', category: 'other')]), DateTime(2026, 6, 15)).$3, 'pay');
  });

  test('loan payoff on the reducing balance', () {
    expect(LoanPayoff.of(outstandingMinor: 0, annualRateBps: 900, paymentMinor: 1), (months: 0, interestMinor: 0));
    expect(LoanPayoff.of(outstandingMinor: 120000, annualRateBps: 0, paymentMinor: 10000), (months: 12, interestMinor: 0));
    // 1% a month: 1000 + 505 + 5.05 (rounded) on 100000 → 49000 → 0 …
    expect(LoanPayoff.of(outstandingMinor: 100000, annualRateBps: 1200, paymentMinor: 51000), (months: 2, interestMinor: 1000 + 500));
    expect(LoanPayoff.of(outstandingMinor: 100000, annualRateBps: 1200, paymentMinor: 1000), isNull);
    final slow = LoanPayoff.of(outstandingMinor: 30000000, annualRateBps: 900, paymentMinor: 1000000)!;
    final fast = LoanPayoff.of(outstandingMinor: 30000000, annualRateBps: 900, paymentMinor: 1500000)!;
    expect(fast.months < slow.months && fast.interestMinor < slow.interestMinor, isTrue);
  });

  test('account balances of the past come from the transactions before that day', () {
    final s = june();
    expect(FinanceView.accountsAt(s, DateTime(2026, 3)), 20000000);
    expect(FinanceView.accountsAt(s, DateTime(2026, 5)), 8000000);
    expect(FinanceView.accountsAt(s, DateTime(2026, 6, 2)), 12000000);
    expect(FinanceView.accountsAt(s, DateTime(2027)), FinanceView.netWorth(s, DateTime(2026, 6, 15)).accounts);
  });

  test('monthly payments due on the last days of a month never skip a month', () {
    final days = <DateTime>[DateTime(2026, 12, 31)];
    for (var i = 0; i < 5; i++) {
      days.add(SafeToSpend.recurrenceNext(days.last, 'monthly', 1, anchorDay: 31));
    }
    expect(days, [DateTime(2026, 12, 31), DateTime(2027, 1, 31), DateTime(2027, 2, 28), DateTime(2027, 3, 31), DateTime(2027, 4, 30), DateTime(2027, 5, 31)]);
    expect(SafeToSpend.recurrenceNext(DateTime(2024, 2, 29), 'yearly', 1, anchorDay: 29), DateTime(2025, 2, 28));
    expect(SafeToSpend.recurrenceNext(DateTime(2026, 11, 30), 'quarterly', 1, anchorDay: 30), DateTime(2027, 2, 28));
    // The user moved the due date to the 5th: the first day no longer matters.
    expect(SafeToSpend.recurrenceNext(DateTime(2026, 3, 5), 'monthly', 1, anchorDay: 31), DateTime(2026, 4, 5));
  });

  test('recurring payments due on the 31st are recorded in February too', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final store = LocalStore(db);
    final today = AppTime.today();
    // The last 31st of a month that was followed by a shorter month, at least five months ago.
    var start = DateTime(today.year - 1, 1, 31);
    final account = await store.save(EntityType.financialAccount, {'name': 'Bank', 'accountType': 'bank', 'openingBalanceMinor': 0, 'openingDate': '2020-01-01'});
    await store.save(EntityType.recurringTransaction, {
      'name': 'Rent', 'transactionType': 'expense', 'amountMinor': 100, 'accountId': account.id, 'frequency': 'monthly', 'interval': 1,
      'startDate': AppTime.isoDate(start), 'nextDueDate': AppTime.isoDate(start), 'endDate': AppTime.isoDate(DateTime(start.year, 5, 31)), 'autoPost': true, 'isActive': true,
    });
    expect(await postDueRecurring(store), 5);
    final posted = [for (final t in await store.all(EntityType.transaction)) AppTime.isoDate(AppTime.local(t.utc('occurredAtUtc')!))]..sort();
    final february = DateTime(start.year, 3, 0).day;
    expect(posted, ['${start.year}-01-31', '${start.year}-02-$february', '${start.year}-03-31', '${start.year}-04-30', '${start.year}-05-31']);
    expect(await postDueRecurring(store), 0);
  });
}
