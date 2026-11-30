import 'dart:convert';

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'calculators.dart';
import 'fitness.dart';

/// Mirrors WorkoutHabitHooks.cs, including source keys and manual ownership.
Future<void> syncWorkoutHabits(LocalStore store, EntityType type, Json? previous, Json saved) =>
    store.db.transaction(() => _syncWorkoutHabits(store, type, previous, saved));

Future<void> _syncWorkoutHabits(LocalStore store, EntityType type, Json? previous, Json saved) async {
  final session = type == EntityType.workoutSession;
  final key = '${session ? 'session' : 'health'}:${saved.id}';
  final remove = <String>{key};
  late DateTime day;
  late num minutes;
  late bool completed;
  late String note;
  if (session) {
    final start = saved.utc('startedAtUtc');
    final end = saved.utc('endedAtUtc');
    if (start == null || end == null) return;
    day = AppTime.dateOnly(AppTime.local(start));
    minutes = end.difference(start).inSeconds / 60;
    completed = !saved.flag('isDeleted') && saved['status'] == 'completed';
    note = 'Auto: ${saved.str('routineName')} · ${minutes.toInt()} min';
    remove.add('health:${FitnessIds.sessionLog(saved.id)}');
    for (final id in [saved['healthRecordId'], previous?['healthRecordId']]) {
      if (id != null) remove.add('health:$id');
    }
  } else {
    if (saved['metric'] != 'workout' && previous?['metric'] != 'workout') return;
    // Include deleted sessions so their health mirror cannot restore a contribution.
    final rows = await (store.db.select(store.db.records)..where((r) => r.entityType.equals(EntityType.workoutSession.typeName))).get();
    for (final row in rows.where((r) => r.entityType == EntityType.workoutSession.typeName)) {
      final s = (await store.getWithDeleted(EntityType.workoutSession, row.id))!.$1;
      if (s['healthRecordId'] == saved.id || FitnessIds.sessionLog(s.id) == saved.id) return;
    }
    day = saved.date('date')!;
    minutes = saved.dbl('value');
    completed = !saved.flag('isDeleted') && saved['metric'] == 'workout' && (saved['source'] ?? 'manual') == 'manual' && saved['unit'] == 'min';
    note = 'Auto: Workout · ${minutes.toInt()} min';
  }
  final date = AppTime.isoDate(day);
  final rows = await (store.db.select(store.db.records)..where((r) => r.entityType.equals(EntityType.habitLog.typeName))).get();
  final logs = [
    for (final row in rows) <String, dynamic>{...jsonDecode(row.data) as Map<String, dynamic>, 'isDeleted': row.isDeleted},
  ];
  for (final habit in await store.all(EntityType.habit)) {
    final eligible = completed && WorkoutHabitRules.eligible(habit, day, minutes);
    final targets = logs.where((l) => l['habitId'] == habit.id && (l['date'] == date || l['autoWorkoutSources'] != null)).toList();
    if (eligible && !targets.any((l) => l['date'] == date)) {
      final id = WorkoutHabitRules.logId(habit.id, date);
      if (await store.getWithDeleted(EntityType.habitLog, id) == null) {
        targets.add({'id': id, 'habitId': habit.id, 'date': date, 'count': 0, 'autoWorkoutSources': '{}'});
      }
    }
    for (final log in targets) {
      if (log.flag('isDeleted') || log['autoWorkoutSources'] == null) continue;
      final sources = Map<String, String>.from(jsonDecode(log['autoWorkoutSources'] as String) as Map);
      for (final k in remove) {
        sources.remove(k);
      }
      if (eligible && log['date'] == date) sources[key] = note;
      final keys = sources.keys.toList()..sort();
      final json = jsonEncode({for (final k in keys) k: sources[k]});
      final count = sources.length.clamp(0, habit.integer('targetCount', 1));
      final firstNote = keys.isEmpty ? '' : sources[keys.first]!;
      final description = firstNote.substring(0, firstNote.length.clamp(0, 500));
      if (log['autoWorkoutSources'] == json && log['count'] == count && log['note'] == description) continue;
      await store.save(EntityType.habitLog, {...log, 'autoWorkoutSources': json, 'count': count, 'note': description}, runHooks: false);
    }
  }
}
