import 'package:core360/core/domain/safe_to_spend.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shared vectors with backend/tests/Core360.UnitTests/SafeToSpendTests.cs.
void main() {
  setUpAll(() => AppTime.init());

  Map<String, dynamic> tx(String type, int amount, String at, [String status = 'cleared']) =>
      {'transactionType': type, 'amountMinor': amount, 'occurredAtUtc': at, 'status': status};

  List<Map<String, dynamic>> transactions({bool salary = true}) => [
        if (salary) tx('income', 6000000, '2026-03-01T04:30:00Z'),
        tx('expense', 1500000, '2026-03-02T05:00:00Z'),
        tx('expense', 250000, '2026-03-05T12:00:00Z'),
        tx('expense', 30000, '2026-03-11T07:00:00Z'),
        tx('transfer', 1000000, '2026-03-03T05:00:00Z'),
        tx('expense', 99999, '2026-03-20T05:00:00Z', 'expected'),
        tx('expense', 500000, '2026-02-28T05:00:00Z'),
      ];
  final recurring = [
    {'name': 'Internet', 'transactionType': 'expense', 'amountMinor': 99900, 'frequency': 'monthly', 'interval': 1, 'nextDueDate': '2026-03-15', 'isActive': true},
    {'name': 'Freelance', 'transactionType': 'income', 'amountMinor': 1000000, 'frequency': 'monthly', 'interval': 1, 'nextDueDate': '2026-03-25', 'isActive': true},
    {'name': 'Old plan', 'transactionType': 'expense', 'amountMinor': 50000, 'frequency': 'monthly', 'interval': 1, 'nextDueDate': '2026-03-12', 'isActive': false},
  ];
  final subscriptions = [
    {'name': 'Netflix', 'amountMinor': 64900, 'billingCycle': 'monthly', 'nextRenewalDate': '2026-03-20', 'status': 'active', 'kind': 'subscription'},
    {'name': 'Mobile', 'kind': 'recharge', 'amountMinor': 29900, 'validityDays': 28, 'lastPaidOn': '2026-03-01', 'nextRenewalDate': '2026-03-29', 'status': 'active', 'billingCycle': 'monthly'},
    {'name': 'Cancelled', 'amountMinor': 40000, 'billingCycle': 'monthly', 'nextRenewalDate': '2026-03-15', 'status': 'cancelled'},
    {'name': 'Tiffin', 'amountMinor': 10000, 'billingCycle': 'weekly', 'nextRenewalDate': '2026-03-12', 'status': 'active'},
  ];
  final emis = [
    {'dueDate': '2026-03-05', 'amountMinor': 1200000, 'status': 'due'},
    {'dueDate': '2026-04-05', 'amountMinor': 1200000, 'status': 'due'},
    {'dueDate': '2026-02-05', 'amountMinor': 1200000, 'status': 'paid'},
  ];
  final investments = [
    {'name': 'Index SIP', 'sipAmountMinor': 500000},
    {'name': 'Closed SIP', 'sipAmountMinor': 300000, 'isClosed': true},
  ];
  final goals = [
    {'id': 'g', 'name': 'Bike', 'targetAmountMinor': 12000000, 'targetDate': '2026-08-31', 'status': 'active'},
  ];
  final contributions = [
    {'savingsGoalId': 'g', 'amountMinor': 2000000, 'date': '2026-02-10'},
    {'savingsGoalId': 'g', 'amountMinor': 500000, 'date': '2026-03-05'},
  ];

  SafeToSpendResult run(DateTime today, List<Map<String, dynamic>> txs, {int payday = 1}) => SafeToSpend.compute(payday, today,
      transactions: txs, recurring: recurring, subscriptions: subscriptions, loanPayments: emis, investments: investments, goals: goals, contributions: contributions);

  test('mid-cycle', () {
    final r = run(DateTime(2026, 3, 11), transactions());
    expect((r.cycleStart, r.nextPayday, r.daysLeft), (DateTime(2026, 3, 1), DateTime(2026, 4, 1), 21));
    expect((r.incomeMinor, r.upcomingIncomeMinor, r.spentMinor, r.spentTodayMinor), (6000000, 1000000, 1780000, 30000));
    expect(r.committedMinor, 3924700);
    expect(r.availableMinor, 1325300);
    expect((r.dailyAllowanceMinor, r.safeTodayMinor), (63109, 33109));
    expect(r.upcoming.map((i) => '${i.kind}:${i.name}:${AppTime.isoDate(i.date)}:${i.amountMinor}'), [
      'savings:Bike:2026-03-01:2000000', 'sip:Index SIP:2026-03-01:500000', 'emi:EMI:2026-03-05:1200000', 'subscription:Tiffin:2026-03-12:10000', 'bill:Internet:2026-03-15:99900',
      'subscription:Tiffin:2026-03-19:10000', 'subscription:Netflix:2026-03-20:64900', 'income:Freelance:2026-03-25:1000000', 'subscription:Tiffin:2026-03-26:10000', 'recharge:Mobile:2026-03-29:29900',
    ]);
  });

  test('overspent values go negative and round down', () {
    final big = transactions()..add(tx('expense', 2000000, '2026-03-11T10:00:00Z'));
    expect(run(DateTime(2026, 3, 11), big).safeTodayMinor, -1966891);
    final noSalary = run(DateTime(2026, 3, 11), transactions(salary: false));
    expect(noSalary.availableMinor, -4674700);
    expect((noSalary.dailyAllowanceMinor, noSalary.safeTodayMinor), (-222605, -252605));
    expect(SafeToSpend.widgetLine(noSalary), startsWith('Over today by'));
  });

  test('payday rolls the cycle over', () {
    final txs = transactions()..add(tx('income', 6000000, '2026-04-01T04:30:00Z'));
    final r = run(DateTime(2026, 4, 1), txs);
    expect((r.cycleStart, r.nextPayday, r.daysLeft), (DateTime(2026, 4, 1), DateTime(2026, 5, 1), 30));
    expect((r.incomeMinor, r.upcomingIncomeMinor, r.spentMinor), (6000000, 1000000, 0));
    expect(r.committedMinor, 5519700);
    expect((r.availableMinor, r.dailyAllowanceMinor, r.safeTodayMinor), (1480300, 49343, 49343));
  });

  test('payday is clamped to the end of short months', () {
    expect(SafeToSpend.cycle(31, DateTime(2026, 2, 15)), (DateTime(2026, 1, 31), DateTime(2026, 2, 28)));
    expect(SafeToSpend.cycle(31, DateTime(2026, 2, 28)), (DateTime(2026, 2, 28), DateTime(2026, 3, 31)));
    expect(SafeToSpend.cycle(31, DateTime(2026, 3, 31)), (DateTime(2026, 3, 31), DateTime(2026, 4, 30)));
    expect(SafeToSpend.cycle(25, DateTime(2026, 4, 24)), (DateTime(2026, 3, 25), DateTime(2026, 4, 25)));
    expect(run(DateTime(2026, 2, 15), const [], payday: 31).daysLeft, 13);
  });

  test('floor division and recharge prediction', () {
    expect((SafeToSpend.floorDiv(7, 2), SafeToSpend.floorDiv(-7, 2), SafeToSpend.floorDiv(-6, 2), SafeToSpend.floorDiv(0, 5)), (3, -4, -3, 0));
    expect(RechargePredictor.next(DateTime(2026, 3, 1), 28), DateTime(2026, 3, 29));
    expect(RechargePredictor.next(DateTime(2026, 3, 1), 84), DateTime(2026, 5, 24));
    expect(RechargePredictor.next(null, 28), isNull);
    expect(RechargePredictor.next(DateTime(2026, 3, 1), null), isNull);
    expect(addMonthsClamped(DateTime(2026, 1, 31), 1), DateTime(2026, 2, 28));
  });
}
