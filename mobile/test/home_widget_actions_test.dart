import 'dart:convert';

import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/home_widgets/widget_data.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => AppTime.init());

  test('tasks use local calendar date, exclude completed, and cap at five', () {
    final today = DateTime(2026, 11, 27);
    final data = extraWidgetData(
      DataSnapshot({
        EntityType.taskItem: [
          for (var i = 0; i < 7; i++)
            {
              'id': '$i',
              'title': 'Task $i',
              'status': 'todo',
              'dueAtUtc': '2026-11-26T20:00:00Z',
            },
          {'id': 'old', 'status': 'todo', 'dueAtUtc': '2026-11-26T00:00:00Z'},
          {'id': 'done', 'status': 'done', 'dueAtUtc': '2026-11-27T00:00:00Z'},
        ],
      }),
      today,
    );
    final tasks = jsonDecode(data['widget_tasks']!) as List;
    expect(tasks.length, 5);
    expect(tasks.every((t) => t['id'] != 'old' && t['id'] != 'done'), isTrue);
  });

  test('habit list respects schedule, archive, start, sort order and cap', () {
    final today = DateTime(2026, 11, 27);
    final data = extraWidgetData(
      DataSnapshot({
        EntityType.habit: [
          for (var i = 0; i < 8; i++)
            {'id': '$i', 'name': 'Habit $i', 'sortOrder': 8 - i},
          {'id': 'archived', 'isArchived': true, 'sortOrder': -1},
          {'id': 'future', 'startDate': '2027-01-01', 'sortOrder': -1},
          {'id': 'monday', 'daysOfWeekMask': 1, 'sortOrder': -1},
        ],
      }),
      today,
    );
    final habits = jsonDecode(data['widget_habits']!) as List;
    expect(habits.length, 6);
    expect(habits.first['id'], '7');
    expect(habits.last['id'], '2');
  });

  test(
    'habit check reaches target once through the outbox and rejects stale taps',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = LocalStore(db);
      final habit = await store.save(EntityType.habit, {
        'name': 'Water',
        'targetCount': 8,
      });
      final id = habit['id'] as String;
      final date = AppTime.isoDate(AppTime.today());
      await completeWidgetHabit(db, id, '2000-01-01');
      expect(await store.all(EntityType.habitLog), isEmpty);
      await completeWidgetHabit(db, id, date);
      await completeWidgetHabit(db, id, date);
      final logs = await store.all(EntityType.habitLog);
      expect(logs.single['count'], 8);
      final outbox = await db.select(db.outbox).get();
      expect(outbox.where((o) => o.entityType == 'HabitLog').length, 1);
    },
  );

  test(
    'archived and missing habits cannot be completed from stale widgets',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = LocalStore(db);
      final habit = await store.save(EntityType.habit, {
        'name': 'Old',
        'isArchived': true,
      });
      final date = AppTime.isoDate(AppTime.today());
      await completeWidgetHabit(db, habit['id'] as String, date);
      await completeWidgetHabit(db, 'missing', date);
      expect(await store.all(EntityType.habitLog), isEmpty);
    },
  );

  test(
    'finance uses minor units and fitness completion includes burned kcal',
    () {
      final today = DateTime(2026, 11, 27);
      final data = extraWidgetData(
        DataSnapshot({
          EntityType.financialAccount: [
            {'id': 'a', 'openingBalanceMinor': 10000},
          ],
          EntityType.investment: [
            {'currentValueMinor': 20000},
          ],
          EntityType.workoutSession: [
            {'date': '2026-11-27', 'status': 'completed', 'estimatedKcal': 230},
          ],
        }),
        today,
      );
      expect(data['widget_worth'], MoneyFmt.format(30000, compact: true));
      expect(data['widget_fitness'], contains('230 kcal'));
      expect(data['widget_fitness_action'], 'Done ✓');
    },
  );
}
