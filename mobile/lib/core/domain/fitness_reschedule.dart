import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'fitness.dart';
import 'fitness_data.dart';
import 'routine.dart';
import 'snapshot.dart';

/// Missed workouts and meals. Runs on the device only: a moved block is a normal user-edited calendar event, which the planner on
/// both sides keeps and plans around.

const missedGraceMinutes = 45;
const makeUpNote = 'Make-up workout';
const _makeUpDays = 2;

bool _isMealBlock(Json e) => e['routineKind'] == 'meal' && e['linkedEntityType'] == FitnessPlanner.mealSource;

bool _isStrengthBlock(Json e) => e['routineKind'] == 'workout' && e['linkedEntityType'] == 'WorkoutRoutine' && !e.str('title').endsWith('(optional)');

bool _isPast(Json e, DateTime nowUtc) => e.utc('endUtc')?.add(const Duration(minutes: missedGraceMinutes)).isBefore(nowUtc) ?? false;

/// Planned strength sessions of today and the last two days with no session and no close-out answer.
List<Json> missedWorkouts(DataSnapshot s, DateTime nowUtc) {
  final today = AppTime.dateOnly(AppTime.local(nowUtc));
  final from = AppTime.isoDate(DateTime(today.year, today.month, today.day - _makeUpDays));
  final to = AppTime.isoDate(today);
  final answered = {for (final l in s[EntityType.routineLog]) l['calendarEventId']};
  final trained = {
    for (final w in s[EntityType.workoutSession])
      if (w['status'] != 'abandoned') '${w['date']}|${w['workoutRoutineId']}',
  };
  return s[EntityType.calendarEvent].where((e) {
    final date = e.str('routineDate');
    return _isStrengthBlock(e) &&
        date.compareTo(from) >= 0 &&
        date.compareTo(to) <= 0 &&
        _isPast(e, nowUtc) &&
        e['description'] != makeUpNote &&
        !answered.contains(e.id) &&
        !trained.contains('$date|${e['linkedEntityId']}');
  }).toList()..sort((a, b) => a.str('startUtc').compareTo(b.str('startUtc')));
}

/// Next free time for a missed session: later today, or a day within two days of the plan that has no other strength session. Shift,
/// cab, sleep and meal times are avoided. Null when nothing fits – the next planned session simply goes ahead.
DateTime? makeUpTime(DataSnapshot s, Json block, DateTime nowUtc) {
  final start = block.utc('startUtc'), end = block.utc('endUtc'), planned = block.date('routineDate');
  if (start == null || end == null || planned == null) return null;
  final minutes = end.difference(start).inMinutes;
  final events = s[EntityType.calendarEvent].where((e) => e.id != block.id && e.utc('startUtc') != null && e.utc('endUtc') != null).toList();
  final shifts = s[EntityType.workShift].where((x) => RoutinePlanner.isActiveShift(x) && x.utc('startUtc') != null && x.utc('endUtc') != null).toList();
  final (travel, sleep) = shiftRecovery(shifts, [
    for (final e in events)
      if (e['routineKind'] == 'sleep') (e.utc('startUtc')!, e.utc('endUtc')!),
  ], FitnessData.profile(s)?.integer('sleepTargetMinutes', 480) ?? 480);
  final work = [for (final x in shifts) (x.utc('startUtc')!, x.utc('endUtc')!.add(Duration(minutes: x.integer('overtimeMinutes'))))];
  final today = AppTime.dateOnly(AppTime.local(nowUtc));
  for (var i = 0; i <= _makeUpDays; i++) {
    final date = DateTime(planned.year, planned.month, planned.day + i);
    if (date.isBefore(today)) continue;
    final iso = AppTime.isoDate(date);
    if (events.any((e) => e['routineDate'] == iso && _isStrengthBlock(e)) || s[EntityType.workoutSession].any((w) => w['date'] == iso && w['status'] != 'abandoned')) continue;
    final (wake, bed) = FitnessPlanner.dayFrame(date, sleep);
    final at = FitnessPlanner.placeWorkout(minutes, wake, bed, work, sleep, [
      ...travel,
      for (final e in events)
        if (e['allDay'] != true && !e.str('title').endsWith('(optional)')) (e.utc('startUtc')!, e.utc('endUtc')!),
    ], notBefore: nowUtc.add(const Duration(minutes: 15)));
    if (at != null) return at;
  }
  return null;
}

Future<void> _logSkipped(LocalStore store, Json e, String kind, String note) => store.save(EntityType.routineLog, {
  'id': DeterministicId.create('core360:missed:${e.id}:${e['startUtc']}'),
  'date': e['routineDate'],
  'calendarEventId': e.id,
  'routineItemId': e['routineItemId'],
  'kind': kind,
  'title': e.str('title'),
  'status': 'skipped',
  'plannedMinutes': e.utc('endUtc')!.difference(e.utc('startUtc')!).inMinutes,
  'actualMinutes': 0,
  'plannedStartUtc': e['startUtc'],
  'notes': note,
}, runHooks: false);

/// Moves each missed session to its make-up time and re-plans the days involved. Returns the moved blocks. A session is moved once;
/// one that cannot be placed is left as it was.
Future<List<Json>> rescheduleMissedWorkouts(LocalStore store, {DateTime? nowUtc}) => store.db.transaction(() async {
  final now = nowUtc ?? AppTime.nowUtc();
  Future<DataSnapshot> load() async => DataSnapshot({
    for (final t in const [
      EntityType.calendarEvent,
      EntityType.routineLog,
      EntityType.workoutSession,
      EntityType.workShift,
      EntityType.planningProfile,
    ])
      t: await store.all(t),
  });
  final moved = <Json>[];
  final dates = <DateTime>{};
  for (final block in missedWorkouts(await load(), now)) {
    final at = makeUpTime(await load(), block, now);
    if (at == null) continue;
    final length = block.utc('endUtc')!.difference(block.utc('startUtc')!);
    final date = AppTime.dateOnly(AppTime.local(at));
    moved.add(
      await store.save(EntityType.calendarEvent, {
        ...block,
        'startUtc': AppTime.isoUtc(at),
        'endUtc': AppTime.isoUtc(at.add(length)),
        'routineDate': AppTime.isoDate(date),
        'isUserEdited': true,
        'description': makeUpNote,
      }, runHooks: false),
    );
    dates.addAll([DateTime.parse(block.str('routineDate')), date]);
  }
  final today = AppTime.dateOnly(AppTime.local(now));
  await reconcileFitnessDays(store, dates.where((d) => !d.isBefore(today)));
  return moved;
});

/// Automatic mode only (the same setting as ShiftSync planning; automatic unless the user chose otherwise).
Future<void> autoRescheduleWorkouts(LocalStore store) async {
  if ((await store.db.getValue('shiftsync.mode') ?? 'automatic') == 'automatic') await rescheduleMissedWorkouts(store);
}

Future<void> skipBlock(LocalStore store, Json block) => _logSkipped(store, block, block.str('routineKind', 'custom'), 'Skipped by user');

/// A meal that was planned earlier today and has nothing ticked. [moveTo] is null when it is too close to the next meal: its calories
/// are then best added to the meals that are left.
final class MissedMeal {
  const MissedMeal(this.slot, this.moveTo, this.next);

  final PlateSlot slot;
  final DateTime? moveTo;
  final PlateSlot? next;
}

bool slotEaten(DataSnapshot s, PlateSlot slot, DateTime day) {
  final iso = AppTime.isoDate(day);
  final ids = {for (final i in slot.items) plateLogId(day, i.item.id)};
  return s[EntityType.healthRecord].any((r) => r['metric'] == 'meal' && r['date'] == iso && ids.contains(r.id));
}

List<MissedMeal> missedMeals(DataSnapshot s, DayPlate plate, DateTime nowUtc) {
  final today = AppTime.dateOnly(AppTime.local(nowUtc));
  if (!AppTime.sameDay(plate.date, today)) return const [];
  final answered = {for (final l in s[EntityType.routineLog]) l['calendarEventId']};
  final shifts = s[EntityType.workShift].where((x) => RoutinePlanner.isActiveShift(x) && x.utc('startUtc') != null && x.utc('endUtc') != null).toList();
  final events = s[EntityType.calendarEvent].where((e) => e.utc('startUtc') != null && e.utc('endUtc') != null);
  final (travel, sleep) = shiftRecovery(shifts, [
    for (final e in events)
      if (e['routineKind'] == 'sleep') (e.utc('startUtc')!, e.utc('endUtc')!),
  ], FitnessData.profile(s)?.integer('sleepTargetMinutes', 480) ?? 480);
  final (wake, bed) = FitnessPlanner.dayFrame(today, sleep);
  final out = <MissedMeal>[];
  for (final slot in plate.slots) {
    final block = slot.block;
    if (block == null || !_isMealBlock(block) || slot.items.isEmpty || !_isPast(block, nowUtc) || answered.contains(block.id) || slotEaten(s, slot, today)) continue;
    final upcoming = [
      for (final x in plate.slots)
        if (x.block?.utc('startUtc')?.isAfter(nowUtc) ?? false) x,
    ]..sort((a, b) => a.block!.str('startUtc').compareTo(b.block!.str('startUtc')));
    final next = upcoming.firstOrNull;
    final minutes = block.utc('endUtc')!.difference(block.utc('startUtc')!).inMinutes;
    const step = 5 * 60 * 1000;
    final from = DateTime.fromMillisecondsSinceEpoch((nowUtc.millisecondsSinceEpoch ~/ step + 2) * step, isUtc: true);
    final at = FitnessPlanner.placeMeal(from, minutes, from, bed, [
      ...travel,
      ...sleep,
      for (final e in events)
        if (e['routineKind'] == 'workout') (e.utc('startUtc')!, e.utc('endUtc')!),
    ], const []);
    final end = at.add(Duration(minutes: minutes));
    final busy = [...travel, ...sleep].any((b) => at.isBefore(b.$2) && end.isAfter(b.$1));
    final limit = next?.block!.utc('startUtc') ?? bed;
    final fits = !at.isBefore(wake) && !busy && !end.add(const Duration(minutes: 60)).isAfter(limit);
    // Only the latest missed meal is worth moving; eating two at once helps nobody.
    if (fits && out.isNotEmpty) out[out.length - 1] = MissedMeal(out.last.slot, null, next);
    out.add(MissedMeal(slot, fits ? at : null, next));
  }
  return out;
}

Future<void> moveMeal(LocalStore store, Json block, DateTime startUtc) => store.save(EntityType.calendarEvent, {
  ...block,
  'startUtc': AppTime.isoUtc(startUtc),
  'endUtc': AppTime.isoUtc(startUtc.add(block.utc('endUtc')!.difference(block.utc('startUtc')!))),
  'isUserEdited': true,
});
