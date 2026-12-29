import 'dart:convert';

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/json.dart';
import 'fitness_data.dart';
import 'fitness_seed.dart';
import 'snapshot.dart';

/// Weekly plans with one timed workout a day. They are ordinary training days, so every day stays editable. Choosing one pauses the
/// training days that were active; [restore] brings those back. The meal plan is not changed.
abstract final class TimedSplits {
  static const _previousKey = 'fitness.split.previous';

  /// (key, name, summary, [(weekday, routine key or null for an optional walk)]). Sunday is a rest day.
  static const all = <(String, String, String, List<(String, String?)>)>[
    (
      'body-part',
      'One body part a day',
      'Mon chest · Tue back · Wed legs · Thu arms · Fri Burn 100 Calories (optional) · Sat walk (optional)',
      [('monday', 'chest-day'), ('tuesday', 'back-day'), ('wednesday', 'leg-day'), ('thursday', 'arm-day'), ('friday', 'burn-100'), ('saturday', null)],
    ),
    (
      'push-pull-legs',
      'Push, pull, legs',
      'Mon push · Tue pull · Wed legs · Thu walk (optional) · Fri push · Sat pull',
      [('monday', 'push-day'), ('tuesday', 'pull-day'), ('wednesday', 'leg-day'), ('thursday', null), ('friday', 'push-day'), ('saturday', 'pull-day')],
    ),
  ];

  static const _burn100 = 'Burn 100 Calories';

  static String _note(String name) => '$name plan';

  static bool _isDayOf(Json slot, String name) => slot.str('notes') == _note(name);

  static bool _isSplitDay(Json slot) => all.any((s) => _isDayOf(slot, s.$2));

  /// Key of the plan in use, or null.
  static String? active(DataSnapshot s) {
    final days = s[EntityType.workoutScheduleSlot].where((x) => x['isActive'] != false);
    return all.where((split) => days.any((d) => _isDayOf(d, split.$2))).firstOrNull?.$1;
  }

  static Future<void> _setActive(LocalStore store, Json slot, bool active) async {
    if ((slot['isActive'] != false) != active) await store.save(EntityType.workoutScheduleSlot, {...slot, 'isActive': active}, runHooks: false);
  }

  /// Turns the plan [key] on. Safe to run again.
  static Future<void> apply(LocalStore store, String namespace, String key) => store.db.transaction(() async {
    final (_, name, _, days) = all.firstWhere((s) => s.$1 == key);
    await FitnessSeed.addTimedRoutines(store);
    final names = {for (final r in FitnessSeed.timedRoutines) r.$1: r.$2, 'burn-100': _burn100};
    final routines = {for (final r in await store.all(EntityType.workoutRoutine)) r.str('name'): r.id};
    if (!days.any((d) => d.$2 != null && d.$2 != 'burn-100' && routines.containsKey(names[d.$2]))) throw StateError('The timed workouts are not available.');

    // Pause first: the server allows two conditioning days at a time.
    final rows = await store.all(EntityType.workoutScheduleSlot);
    final paused = [
      for (final r in rows)
        if (r['isActive'] != false && !_isSplitDay(r)) r.id,
    ];
    final switching = rows.any((r) => r['isActive'] != false && _isSplitDay(r));
    for (final r in rows) {
      if (!_isDayOf(r, name)) await _setActive(store, r, false);
    }
    for (final (i, (day, routine)) in days.indexed) {
      final id = FitnessSeed.id(namespace, 'split:$key:$day');
      final row = rows.where((r) => r.id == id || (_isDayOf(r, name) && r['sortOrder'] == i)).firstOrNull;
      if (row != null) {
        await _setActive(store, row, true);
        continue;
      }
      final routineId = routine == null ? null : routines[names[routine]];
      if (routine != null && routineId == null) continue; // Deleted by the user.
      await store.save(EntityType.workoutScheduleSlot, {
        'id': id,
        'dayOfWeek': day,
        'weekParity': 0,
        'kind': routine == null ? 'walk' : (routine == 'burn-100' ? 'conditioning' : 'strength'),
        'workoutRoutineId': routineId,
        'isOptional': routine == null || routine == 'burn-100',
        'durationMinutes': routine == null ? 20 : null,
        'isActive': true,
        'sortOrder': i,
        'notes': _note(name),
      }, runHooks: false);
    }
    // Switching from one split to the other keeps the plan from before the first one.
    final earlier = switching ? _previous(await store.db.getValue(_previousKey)) : const <String>{};
    if (paused.isNotEmpty || !switching) await store.db.setValue(_previousKey, jsonEncode([...{...earlier, ...paused}]));
    await refreshUpcomingFitness(store);
  });

  static Set<String> _previous(String? raw) {
    try {
      return {...?(jsonDecode(raw ?? '[]') as List?)?.cast<String>()};
    } on Object {
      return {};
    }
  }

  /// Turns the split off and the training days that were active before it back on.
  static Future<void> restore(LocalStore store, String namespace) => store.db.transaction(() async {
    final before = _previous(await store.db.getValue(_previousKey));
    // Without the note (e.g. a new phone) the built-in training days come back.
    if (before.isEmpty) before.addAll([for (final x in FitnessSeed.schedule) FitnessSeed.id(namespace, 'slot:${x.$1}')]);
    final rows = await store.all(EntityType.workoutScheduleSlot);
    for (final r in rows.where(_isSplitDay)) {
      await _setActive(store, r, false);
    }
    for (final r in rows.where((r) => before.contains(r.id) && !_isSplitDay(r))) {
      await _setActive(store, r, true);
    }
    await store.db.removeValue(_previousKey);
    await refreshUpcomingFitness(store);
  });
}
