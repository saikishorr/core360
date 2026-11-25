import 'dart:convert';
import 'dart:io';

import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/home_widgets/home_widget_sync.dart';
import 'package:core360/features/onboarding/starter_import.dart';
import 'package:core360/features/recovery/recovery_screens.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

Future<DataSnapshot> _snapshot(LocalStore store) async => DataSnapshot({for (final t in EntityType.values) t: await store.all(t)});

void main() {
  setUpAll(() => AppTime.init());

  test('the bundled starter template imports cleanly, skips examples and is idempotent', () async {
    final store = LocalStore(AppDatabase(NativeDatabase.memory()));
    await store.seedDefaults();
    final json = File('assets/starter/core360-starter-template.json').readAsStringSync();
    final today = DateTime(2026, 11, 24);

    final report = await StarterImport.run(store, json, today: today);
    expect(report.problems, isEmpty);
    expect(report.examplesSkipped, greaterThan(10));
    expect(report.added['Habit'], 1);
    expect(report.added['Savings goal'], 1);
    expect(report.added['Goal'], 1);
    expect(report.added['Milestone'], 4);
    expect(report.added['Project'], 1);
    expect(report.added['Task'], 8);

    final goal = (await store.all(EntityType.savingsGoal)).single;
    expect(goal['targetAmountMinor'], 15000000);
    expect(goal['targetDate'], '2027-02-01');
    final habit = (await store.all(EntityType.habit)).single;
    expect(habit['icon'], 'recovery');
    expect(habit['reminderTime'], '22:00:00');

    final again = await StarterImport.run(store, json, today: today);
    expect(again.addedTotal, 0);
    expect(again.alreadyThere, report.addedTotal);
  });

  test('starter import converts friendly values and reports invalid entries', () async {
    final store = LocalStore(AppDatabase(NativeDatabase.memory()));
    final report = await StarterImport.run(
        store,
        jsonEncode({
          'format': 'core360-starter',
          'employment': [
            {'company': 'Acme', 'role': 'Engineer', 'type': 'Full time', 'startDate': '2025-04-01', 'annualCtc': '6,00,000', 'monthlyInHand': 42000.5},
          ],
          'loans': [
            {'name': 'Bike loan', 'direction': 'Borrowed', 'kind': 'vehicle_loan', 'principal': 120000, 'interestRatePercent': 9, 'tenureMonths': 12, 'startDate': '2026-01-01'},
          ],
          'budgets': [
            {'name': 'Food', 'category': 'Groceries', 'monthlyLimit': 5000},
          ],
          'skills': [
            {'name': 'Dart', 'category': 'programming language', 'currentLevel': 9},
          ],
          'goals': [
            {'title': '', 'area': 'health'},
          ],
          'habits': 'not a list',
        }));
    final job = (await store.all(EntityType.employment)).single;
    expect(job['employmentType'], 'fullTime');
    expect(job['isCurrent'], true);
    final salary = (await store.all(EntityType.salaryRecord)).single;
    expect(salary['annualCtcMinor'], 60000000);
    expect(salary['monthlyNetMinor'], 4200050);
    final loan = (await store.all(EntityType.loan)).single;
    expect(loan['loanKind'], 'vehicleLoan');
    expect(loan['interestRateBps'], 900);
    expect(loan['emiAmountMinor'], greaterThan(0));
    final budget = (await store.all(EntityType.budget)).single;
    final category = await store.get(EntityType.financialCategory, budget['categoryId'] as String);
    expect(category!['name'], 'Groceries');
    expect((await store.all(EntityType.skill)).single['proficiency'], 5);
    expect(report.problems, hasLength(2), reason: 'goal without a title and habits not a list');
    expect(() => StarterImport.run(store, '{"format":"x"}'), throwsFormatException);
    expect(() => StarterImport.run(store, '{oops'), throwsFormatException);
  });

  test('home widget summary shows the clean streak, tasks, savings pace and spending', () async {
    final store = LocalStore(AppDatabase(NativeDatabase.memory()));
    final today = AppTime.today();
    final started = await RecoveryCalc.startRecovery(store);
    final habit = await store.save(EntityType.habit, {...started, 'startDate': AppTime.isoDate(today.subtract(const Duration(days: 7)))});
    for (var i = 0; i < 3; i++) {
      await store.save(EntityType.habitLog, {'habitId': habit['id'], 'date': AppTime.isoDate(today.subtract(Duration(days: i))), 'count': 1});
    }
    await store.save(EntityType.taskItem, {'title': 'Pay rent', 'status': 'todo', 'priority': 'high', 'dueAtUtc': AppTime.isoUtc(AppTime.toUtc(DateTime(today.year, today.month, today.day, 18)))});
    await store.save(EntityType.savingsGoal, {'name': 'Bike', 'status': 'active', 'targetAmountMinor': 1000000, 'targetDate': AppTime.isoDate(today.add(const Duration(days: 10)))});

    final values = HomeWidgetSummary.compute(await _snapshot(store), today);
    expect(values['streak_days'], '3');
    expect(values['streak_line'], contains('checked in'));
    expect(values['tasks_line'], '1 task due · Pay rent');
    expect(values['savings_line'], contains('/day · Bike'));
    expect(values['money_line'], startsWith('Spent this month'));

    // A slip removes today's check-in, so the streak restarts honestly.
    await RecoveryCalc.logUrge(store, await _snapshot(store), slipped: true, intensity: 8, trigger: 'Late night');
    final after = await _snapshot(store);
    expect(RecoveryCalc.currentStreak(after, RecoveryCalc.habit(after)!, today), 0);
    expect(RecoveryCalc.checkedInToday(after, RecoveryCalc.habit(after)!, today), isFalse);
    expect(RecoveryCalc.journal(after).single['title'], contains('Slip'));
  });
}
