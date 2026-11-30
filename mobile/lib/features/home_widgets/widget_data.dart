import 'dart:convert';

import '../../core/db/app_database.dart';
import '../../core/db/local_store.dart';
import '../../core/domain/calculators.dart';
import '../../core/domain/invest.dart';
import '../../core/domain/safe_to_spend.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';

/// Read through LocalStore so widget actions use the same records and outbox as the UI.
Future<DataSnapshot> widgetSnapshot(LocalStore store) async => DataSnapshot({
  for (final type in EntityType.values) type: await store.all(type),
});

Map<String, String> extraWidgetData(DataSnapshot s, DateTime today) {
  final iso = AppTime.isoDate(today);
  final tasks =
      s[EntityType.taskItem]
          .where(
            (t) =>
                TaskCalc.isOpen(t) &&
                t.utc('dueAtUtc') != null &&
                AppTime.isoDate(AppTime.local(t.utc('dueAtUtc')!)) == iso,
          )
          .toList()
        ..sort(TaskCalc.compare);
  final habits =
      s[EntityType.habit]
          .where(
            (h) =>
                !h.flag('isArchived') &&
                HabitCalc.isScheduled(h, today) &&
                !(h.date('startDate')?.isAfter(today) ?? false),
          )
          .toList()
        ..sort((a, b) {
          final order = a
              .integer('sortOrder')
              .compareTo(b.integer('sortOrder'));
          return order != 0 ? order : a.str('name').compareTo(b.str('name'));
        });
  final accounts = s[EntityType.financialAccount].where(
    (a) => !a.flag('isArchived') && a['includeInNetWorth'] != false,
  );
  var worth = accounts.fold(
    0,
    (v, a) => v + FinanceCalc.balance(a, s[EntityType.transaction]),
  );
  worth += s[EntityType.investment]
      .where((i) => !i.flag('isClosed'))
      .fold(0, (v, i) => v + i.integer('currentValueMinor'));
  worth += PortfolioMath.build(
    s[EntityType.investmentTransaction],
    s[EntityType.pricePoint],
    today,
  ).totals.valueMinor;
  for (final loan in s[EntityType.loan].where((l) => l['status'] == 'active')) {
    final amount = FinanceCalc.loanOutstanding(loan, s[EntityType.loanPayment]);
    worth += loan['direction'] == 'lent' ? amount : -amount;
  }
  final done = s[EntityType.workoutSession]
      .where((w) => w['date'] == iso && w['status'] == 'completed')
      .toList();
  final blocks =
      s[EntityType.calendarEvent]
          .where(
            (b) => b['routineKind'] == 'workout' && b['routineDate'] == iso,
          )
          .toList()
        ..sort((a, b) => a.str('startUtc').compareTo(b.str('startUtc')));
  final block = blocks.firstOrNull;
  final routine = block?['linkedEntityType'] == 'WorkoutRoutine'
      ? s.byId(EntityType.workoutRoutine, block?['linkedEntityId'] as String?)
      : null;
  final safe = SafeToSpend.of(s, today);
  return {
    'widget_tasks': jsonEncode(
      tasks.take(5).map((t) => {'id': t.id, 'title': t.str('title')}).toList(),
    ),
    'widget_habits': jsonEncode(
      habits.take(6).map((h) {
        final logs = s[EntityType.habitLog].where((l) => l['habitId'] == h.id);
        return {
          'id': h.id,
          'name': h.str('name'),
          'icon': h.str('icon', '\u25cf'),
          'date': iso,
          'done': HabitCalc.countOn(logs, today) >= h.integer('targetCount', 1),
          'streak': HabitCalc.streak(h, logs, today),
        };
      }).toList(),
    ),
    'widget_safe': safe == null
        ? 'Set up Finance'
        : MoneyFmt.format(safe.safeTodayMinor, compact: true),
    'widget_worth': MoneyFmt.format(worth, compact: true),
    'widget_fitness': done.isNotEmpty
        ? 'Done \u2713 \u00b7 \u2248 ${done.fold(0, (v, w) => v + w.integer('estimatedKcal'))} kcal / ${done.fold(0, (v, w) => v + w.integer('activeSeconds')) ~/ 60} min'
        : routine?.str('name') ??
              block?.str('title') ??
              'No workout planned today',
    'widget_fitness_uri': done.isEmpty && routine != null
        ? 'core360://life/fitness/play/${routine.id}'
        : 'core360://life/fitness',
    'widget_fitness_action': done.isNotEmpty
        ? 'Done \u2713'
        : routine != null
        ? 'Start'
        : 'Open Fitness',
  };
}

/// Idempotent check-off: repeated PendingIntents never increment or undo completion.
Future<void> completeWidgetHabit(AppDatabase db, String id, String date) async {
  if (date != AppTime.isoDate(AppTime.today())) return;
  final store = LocalStore(db);
  await db.transaction(() async {
    final h = (await store.all(EntityType.habit))
        .where((h) => h.id == id)
        .firstOrNull;
    if (h == null ||
        h.flag('isArchived') ||
        !HabitCalc.isScheduled(h, AppTime.today()) ||
        (h.date('startDate')?.isAfter(AppTime.today()) ?? false)) {
      return;
    }
    final logs = (await store.all(EntityType.habitLog))
        .where((l) => l['habitId'] == id && l['date'] == date)
        .toList();
    final target = h.integer('targetCount', 1);
    final count = HabitCalc.countOn(logs, AppTime.today());
    if (count >= target) return;
    final existing = logs.firstOrNull;
    await store.save(
      EntityType.habitLog,
      existing == null
          ? {'habitId': id, 'date': date, 'count': target}
          : {
              ...existing,
              'count': existing.integer('count', 1) + target - count,
            },
    );
  });
}
