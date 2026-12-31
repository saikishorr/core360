import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/calculators.dart';
import 'package:core360/core/domain/insights.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/notifications/notification_planner.dart';
import 'package:core360/core/utils/csv.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/reports/reports_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() => AppTime.init('Asia/Kolkata'));

  group('MoneyFmt', () {
    test('parses user input into exact minor units', () {
      expect(MoneyFmt.parse('1,250.50'), 125050);
      expect(MoneyFmt.parse('₹ 0.1'), 10);
      expect(MoneyFmt.parse('19.99'), 1999);
      expect(MoneyFmt.parse('-5'), -500);
      expect(MoneyFmt.parse('1.234'), isNull, reason: 'more than 2 decimals is rejected');
      expect(MoneyFmt.parse('abc'), isNull);
      expect(MoneyFmt.parse(''), isNull);
    });

    test('round-trips edit representation and formats INR grouping', () {
      expect(MoneyFmt.toInput(125050), '1250.50');
      expect(MoneyFmt.toInput(-5), '-0.05');
      expect(MoneyFmt.parse(MoneyFmt.toInput(98765432)), 98765432);
      expect(MoneyFmt.format(1234567), '₹12,345.67');
      expect(MoneyFmt.format(10000000000), '₹10,00,00,000.00');
    });
  });

  group('ShiftCalc', () {
    test('overnight shift ends on the following date (IST)', () {
      final (start, end) = ShiftCalc.interval(DateTime(2026, 3, 10), '22:00:00', '06:00:00');
      expect(start, DateTime.utc(2026, 3, 10, 16, 30));
      expect(end, DateTime.utc(2026, 3, 11, 0, 30));
    });

    test('worked minutes subtract break and add overtime; leave is zero', () {
      final shift = {'startUtc': '2026-03-10T03:30:00.000Z', 'endUtc': '2026-03-10T12:30:00.000Z', 'breakMinutes': 60, 'overtimeMinutes': 30, 'status': 'worked'};
      expect(ShiftCalc.workedMinutes(shift), 9 * 60 - 60 + 30);
      expect(ShiftCalc.workedMinutes({...shift, 'status': 'leave'}), 0);
    });
  });

  group('FinanceCalc', () {
    final bank = {'id': 'bank', 'openingBalanceMinor': 10000000};
    final cash = {'id': 'cash', 'openingBalanceMinor': 0};
    final txs = <Json>[
      {'transactionType': 'transfer', 'accountId': 'bank', 'toAccountId': 'cash', 'amountMinor': 500000, 'status': 'cleared', 'occurredAtUtc': '2026-03-05T05:00:00.000Z'},
      {'transactionType': 'expense', 'accountId': 'cash', 'amountMinor': 125050, 'categoryId': 'food', 'status': 'cleared', 'occurredAtUtc': '2026-03-06T05:00:00.000Z'},
      {'transactionType': 'income', 'accountId': 'bank', 'amountMinor': 5000000, 'categoryId': 'salary', 'status': 'cleared', 'occurredAtUtc': '2026-03-01T05:00:00.000Z'},
      {'transactionType': 'adjustment', 'accountId': 'bank', 'amountMinor': -100, 'status': 'cleared', 'occurredAtUtc': '2026-03-07T05:00:00.000Z'},
      {'transactionType': 'expense', 'accountId': 'bank', 'amountMinor': 1000, 'status': 'expected', 'occurredAtUtc': '2026-03-08T05:00:00.000Z'},
    ];

    test('transfers move money without being income or expense', () {
      expect(FinanceCalc.balance(bank, txs), 14499900);
      expect(FinanceCalc.balance(cash, txs), 374950);
      final m = FinanceCalc.month(txs, 2026, 3);
      expect(m.income, 5000000);
      expect(m.expense, 125050, reason: 'transfer, adjustment and expected items are excluded');
    });

    test('month boundaries use the user time zone', () {
      // 31 Mar 20:00 UTC is 1 Apr 01:30 IST.
      final tx = {'transactionType': 'expense', 'amountMinor': 100, 'status': 'cleared', 'occurredAtUtc': '2026-03-31T20:00:00.000Z'};
      expect(FinanceCalc.inMonth(tx, 2026, 4), isTrue);
      expect(FinanceCalc.inMonth(tx, 2026, 3), isFalse);
    });

    test('budget status flags alerts and month-specific override', () {
      final m = FinanceCalc.month(txs, 2026, 3);
      final budgets = FinanceCalc.budgets([
        {'id': 'b1', 'categoryId': 'food', 'limitMinor': 100000, 'alertThresholdPercent': 80},
        {'id': 'b2', 'categoryId': 'food', 'limitMinor': 200000, 'alertThresholdPercent': 80, 'month': '2026-03-01'},
      ], m, DateTime(2026, 3));
      expect(budgets, hasLength(1));
      expect(budgets.single.budget['id'], 'b2');
      expect(budgets.single.exceeded, isFalse);
      expect(budgets.single.remaining, 74950);
    });

    test('savings pace matches the backend calculator', () {
      // Rs 1,50,000 to save before 1 Feb 2027, starting 24 Nov 2026 (69 days).
      final pace = SavingsPace.of(15000000, DateTime(2026, 11, 24), DateTime(2027, 2, 1))!;
      expect(pace.daysLeft, 69);
      expect(pace.perDayMinor, 217392);
      expect(pace.perWeekMinor, 1521740);
      expect(pace.perMonthMinor, 6612319);
      expect(SavingsPace.of(100000, DateTime(2026, 1, 1), DateTime(2026, 1, 3))!.perWeekMinor, 100000);
      expect(SavingsPace.of(0, DateTime(2026, 1, 1), DateTime(2026, 2, 1)), isNull);
      expect(SavingsPace.of(100, DateTime(2026, 2, 1), DateTime(2026, 2, 1)), isNull);
    });

    test('EMI matches the backend calculator', () {
      expect(FinanceCalc.emi(100000000, 900, 60), 2075836);
      expect(FinanceCalc.emi(12000000, 0, 12), 1000000);
    });

    test('subscriptions normalise to monthly cost', () {
      expect(FinanceCalc.monthlyCost({'amountMinor': 120000, 'billingCycle': 'yearly'}), 10000);
      expect(FinanceCalc.monthlyCost({'amountMinor': 10000, 'billingCycle': 'weekly'}), 43333);
    });
  });

  group('HabitCalc', () {
    test('streak tolerates an unfinished today and skips rest days', () {
      final habit = {'id': 'h', 'startDate': '2026-01-01', 'targetCount': 1, 'daysOfWeekMask': 31}; // weekdays
      final logs = [
        {'habitId': 'h', 'date': '2026-01-08', 'count': 1}, // Thu
        {'habitId': 'h', 'date': '2026-01-09', 'count': 1}, // Fri
        {'habitId': 'h', 'date': '2026-01-12', 'count': 1}, // Mon
      ];
      expect(HabitCalc.streak(habit, logs, DateTime(2026, 1, 12)), 3);
      expect(HabitCalc.streak(habit, logs, DateTime(2026, 1, 13)), 3, reason: 'Tuesday not done yet');
    });
  });

  group('Notification planner', () {
    final now = DateTime.utc(2026, 3, 10, 6); // 11:30 IST
    test('defers notifications inside quiet hours and respects disabled categories', () {
      final data = {
        EntityType.reminder: [
          {'id': 'r1', 'title': 'Late', 'remindAtUtc': '2026-03-10T17:30:00.000Z', 'category': 'general'}, // 23:00 IST
          {'id': 'r2', 'title': 'Bill', 'remindAtUtc': '2026-03-10T08:30:00.000Z', 'category': 'billPayment'},
        ],
      };
      const prefs = NotificationPrefs(quietStartMinutes: 22 * 60, quietEndMinutes: 7 * 60, disabled: {NotifyCategory.billPayment});
      final planned = planNotifications(data, prefs, now);
      expect(planned, hasLength(1));
      expect(planned.single.whenUtc, DateTime.utc(2026, 3, 11, 1, 30), reason: '07:00 IST next day');
    });

    test('creates shift and interview reminders with stable ids', () {
      final data = {
        EntityType.workShift: [
          {'id': 's1', 'status': 'scheduled', 'startUtc': '2026-03-10T16:30:00.000Z', 'endUtc': '2026-03-11T00:30:00.000Z'},
        ],
        EntityType.interview: [
          {'id': 'i1', 'roundName': 'HR', 'outcome': 'pending', 'scheduledAtUtc': '2026-03-12T06:00:00.000Z'},
        ],
      };
      final a = planNotifications(data, const NotificationPrefs(), now);
      final b = planNotifications(data, const NotificationPrefs(), now);
      expect(a.map((n) => n.id), b.map((n) => n.id));
      expect(a.map((n) => n.key), containsAll(['shift-s1', 'shift-break-s1', 'interview-day-i1', 'interview-hour-i1']));
    });
  });

  group('Intelligence engine', () {
    test('explains budget overspending with numbers', () {
      final now = AppTime.nowUtc();
      final s = DataSnapshot({
        EntityType.financialCategory: [
          {'id': 'food', 'name': 'Food & Dining', 'kind': 'expense'},
        ],
        EntityType.budget: [
          {'id': 'b', 'name': 'Food', 'categoryId': 'food', 'limitMinor': 100000, 'alertThresholdPercent': 80},
        ],
        EntityType.transaction: [
          {'id': 't', 'transactionType': 'expense', 'amountMinor': 120000, 'categoryId': 'food', 'status': 'cleared', 'occurredAtUtc': AppTime.isoUtc(now)},
        ],
      });
      final insight = computeInsights(s, now).firstWhere((i) => i.key.startsWith('budget-'));
      expect(insight.level, InsightLevel.warning);
      expect(insight.explanation, contains('₹1,200.00'));
    });

    test('suggests a study session before an upcoming interview (requires approval)', () {
      final now = AppTime.nowUtc();
      final s = DataSnapshot({
        EntityType.interview: [
          {'id': 'i', 'roundName': 'Technical', 'outcome': 'pending', 'scheduledAtUtc': AppTime.isoUtc(now.add(const Duration(days: 2))), 'jobApplicationId': 'a'},
        ],
        EntityType.taskItem: [
          {'id': 't', 'title': 'Prep', 'status': 'todo', 'interviewId': 'i'},
        ],
      });
      final insight = computeInsights(s, now).firstWhere((i) => i.key == 'interview-i');
      expect(insight.explanation, contains('1 preparation task(s) open'));
      expect(insight.action?.type, EntityType.studySession);
    });
  });

  test('CSV export escapes quotes and neutralises formula injection', () {
    final s = DataSnapshot({
      EntityType.financialAccount: [
        {'id': 'a', 'name': 'Cash'},
      ],
      EntityType.transaction: [
        {'id': 't', 'transactionType': 'expense', 'amountMinor': 125050, 'accountId': 'a', 'merchant': '=HYPERLINK("x")', 'notes': 'a, "b"', 'status': 'cleared', 'occurredAtUtc': '2026-03-05T05:00:00.000Z'},
      ],
    });
    final csv = transactionsCsv(s).split('\n')[1];
    expect(csv, contains('1250.50'));
    expect(csv, contains('"\'=HYPERLINK(""x"")"'));
    expect(csv, contains('"a, ""b"""'));
  });

  test('a CSV cell never starts a formula, and numbers stay numbers', () {
    expect(
      [for (final v in ['=1+1', ' =1+1', '\t=1', '@x', '-5', -5, 2.5, null, 'a\rb', 'plain']) csvCell(v)],
      ["'=1+1", "' =1+1", "'\t=1", "'@x", "'-5", '-5', '2.5', '', '"a\rb"', 'plain'],
    );
  });
}
