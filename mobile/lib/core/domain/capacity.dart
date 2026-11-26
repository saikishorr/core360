import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'forecast.dart';
import 'snapshot.dart';

/// Weekly capacity planner. Mirrors backend Domain/Common/CapacityServices.cs – same test vectors.

enum CapacityStatus { ok, tight, overcommitted }

final class CapacityResult {
  const CapacityResult({
    required this.weekStart,
    required this.totalMinutes,
    required this.shiftMinutes,
    required this.shiftDays,
    required this.sleepMinutes,
    required this.mealMinutes,
    required this.commuteMinutes,
    required this.freeMinutes,
    required this.allocatedMinutes,
    required this.status,
  });

  final DateTime weekStart;
  final int totalMinutes;
  final int shiftMinutes;
  final int shiftDays;
  final int sleepMinutes;
  final int mealMinutes;
  final int commuteMinutes;

  /// max(0, total − shifts − sleep target × 7 − routine meals − commute × shift days).
  final int freeMinutes;
  final int allocatedMinutes;
  final CapacityStatus status;
}

final class CommitmentWeek {
  const CommitmentWeek(this.commitment, this.allocatedMinutes, this.actualMinutes, this.studyMinutes, this.routineMinutes, this.taskMinutes);

  final Json commitment;
  final int allocatedMinutes;

  /// Per day the larger of study sessions and close-out actuals, plus completed tasks.
  final int actualMinutes;
  final int studyMinutes;
  final int routineMinutes;
  final int taskMinutes;

  String get name => commitment.str('name');
}

int _dayNo(DateTime d) => DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

abstract final class Capacity {
  /// Weeks start on Monday (ISO), the same on every device and the server.
  static DateTime weekStart(DateTime date) {
    final d = AppTime.dateOnly(date);
    return DateTime(d.year, d.month, d.day - (d.weekday - 1));
  }

  /// Overcommitted when allocated is more than free; tight from 90 % of free.
  static CapacityStatus statusOf(int allocated, int free) =>
      allocated > free ? CapacityStatus.overcommitted : allocated > 0 && allocated * 10 >= free * 9 ? CapacityStatus.tight : CapacityStatus.ok;

  static int _overlap(DateTime start, DateTime end, DateTime from, DateTime to) {
    final s = start.isAfter(from) ? start : from;
    final e = end.isBefore(to) ? end : to;
    return e.isAfter(s) ? e.difference(s).inMinutes : 0;
  }

  /// [shifts]: (startUtc, endUtc, local shift date) of scheduled/worked shifts. [meals]: routine meal blocks.
  static CapacityResult compute(DateTime weekStart, DateTime weekStartUtc, DateTime weekEndUtc, Iterable<(DateTime, DateTime, DateTime)> shifts,
      Iterable<(DateTime, DateTime)> meals, int sleepTargetMinutes, int? commuteMinutes, int allocatedMinutes) {
    final total = weekEndUtc.difference(weekStartUtc).inMinutes;
    final w0 = _dayNo(weekStart);
    var shiftMinutes = 0;
    final days = <int>{};
    for (final (s, e, date) in shifts) {
      shiftMinutes += _overlap(s, e, weekStartUtc, weekEndUtc);
      final d = _dayNo(date);
      if (d >= w0 && d < w0 + 7) days.add(d);
    }
    final meal = meals.fold(0, (a, m) => a + _overlap(m.$1, m.$2, weekStartUtc, weekEndUtc));
    final sleep = sleepTargetMinutes * 7;
    final commute = (commuteMinutes ?? 0) * days.length;
    final raw = total - shiftMinutes - sleep - meal - commute;
    final free = raw < 0 ? 0 : raw;
    return CapacityResult(
      weekStart: weekStart,
      totalMinutes: total,
      shiftMinutes: shiftMinutes,
      shiftDays: days.length,
      sleepMinutes: sleep,
      mealMinutes: meal,
      commuteMinutes: commute,
      freeMinutes: free,
      allocatedMinutes: allocatedMinutes,
      status: statusOf(allocatedMinutes, free),
    );
  }

  static bool _active(Json c) => c['isActive'] != false;

  static List<Json> activeCommitments(Iterable<Json> commitments) => commitments.where(_active).toList()
    ..sort((a, b) {
      final o = a.dbl('sortOrder').compareTo(b.dbl('sortOrder'));
      return o != 0 ? o : a.str('name').compareTo(b.str('name'));
    });

  /// Allocated vs actual per active commitment for the week starting [weekStart] (local dates).
  static List<CommitmentWeek> actuals(Iterable<Json> commitments, Iterable<Json> sessions, Iterable<Json> logs, Iterable<Json> items, Iterable<Json> tasks, DateTime weekStart,
      {Iterable<Json> workouts = const []}) {
    final active = activeCommitments(commitments);
    final ids = {for (final c in active) c.id};
    final w0 = _dayNo(weekStart);
    bool inWeek(int d) => d >= w0 && d < w0 + 7;
    String? first(bool Function(Json) f) => active.where(f).firstOrNull?.id;
    String? resolve(String? explicit, bool Function(Json) f) => explicit != null ? (ids.contains(explicit) ? explicit : null) : first(f);

    final study = <String, int>{};
    final routine = <String, int>{};
    final taskMinutes = <String, int>{};
    String k(String id, int day) => '$id|$day';

    for (final s in sessions) {
      final start = s.utc('startUtc');
      if (start == null) continue;
      final day = _dayNo(AppTime.local(start));
      if (!inWeek(day)) continue;
      final explicit = s.strOrNull('commitmentId');
      final c = explicit != null
          ? resolve(explicit, (_) => false)
          : resolve(null, (c) => c['roadmapId'] != null && c['roadmapId'] == s['roadmapId']) ?? resolve(null, (c) => c['skillId'] != null && c['skillId'] == s['skillId']);
      if (c == null) continue;
      final m = s.integer('durationMinutes');
      study[k(c, day)] = (study[k(c, day)] ?? 0) + (m < 0 ? 0 : m);
    }

    // Workout sessions count towards the first active Fitness commitment (session time, like study sessions).
    final fitness = active.where((c) => c['kind'] == 'fitness').firstOrNull?.id;
    if (fitness != null) {
      for (final w in workouts) {
        final date = w.date('date');
        final a = w.utc('startedAtUtc');
        final b = w.utc('endedAtUtc');
        if (date == null || a == null || b == null || !inWeek(_dayNo(date))) continue;
        final m = b.difference(a).inMinutes;
        study[k(fitness, _dayNo(date))] = (study[k(fitness, _dayNo(date))] ?? 0) + (m < 0 ? 0 : m);
      }
    }

    final itemCommitment = {for (final i in items) if (i['commitmentId'] != null) i.id: i.str('commitmentId')};
    for (final l in logs) {
      final date = l.date('date');
      if (date == null || !inWeek(_dayNo(date)) || l['status'] == 'skipped') continue;
      final c = itemCommitment[l['routineItemId']];
      if (c == null || !ids.contains(c)) continue;
      final m = l.intOrNull('actualMinutes') ?? (l['status'] == 'done' ? l.integer('plannedMinutes') : 0);
      final key = k(c, _dayNo(date));
      routine[key] = (routine[key] ?? 0) + (m < 0 ? 0 : m);
    }

    for (final t in tasks) {
      final done = t.utc('completedAtUtc');
      if (t['status'] != 'done' || done == null || !inWeek(_dayNo(AppTime.local(done)))) continue;
      final c = resolve(t.strOrNull('commitmentId'), (c) => c['projectId'] != null && c['projectId'] == t['projectId']);
      if (c == null) continue;
      final m = t.integer('estimatedMinutes');
      taskMinutes[c] = (taskMinutes[c] ?? 0) + (m < 0 ? 0 : m);
    }

    return [
      for (final c in active)
        () {
          var s = 0, r = 0, both = 0;
          for (var d = w0; d < w0 + 7; d++) {
            final a = study[k(c.id, d)] ?? 0;
            final b = routine[k(c.id, d)] ?? 0;
            s += a;
            r += b;
            both += a > b ? a : b;
          }
          final t = taskMinutes[c.id] ?? 0;
          return CommitmentWeek(c, c.integer('weeklyMinutes'), both + t, s, r, t);
        }(),
    ];
  }

  /// Capacity for the week containing [date], from local records (same inputs as GET /dashboard/capacity).
  static (CapacityResult, List<CommitmentWeek>) forWeek(DataSnapshot s, DateTime date) {
    final start = weekStart(date);
    final end = DateTime(start.year, start.month, start.day + 7);
    final fromUtc = AppTime.toUtc(start);
    final toUtc = AppTime.toUtc(end);
    bool overlaps(Json r, String a, String b) {
      final st = r.utc(a);
      final en = r.utc(b);
      return st != null && en != null && st.isBefore(toUtc) && en.isAfter(fromUtc);
    }

    final shifts = [
      for (final x in s[EntityType.workShift])
        if ((x['status'] == 'scheduled' || x['status'] == 'worked') && overlaps(x, 'startUtc', 'endUtc') && x.date('shiftDate') != null)
          (x.utc('startUtc')!, x.utc('endUtc')!, x.date('shiftDate')!),
    ];
    final meals = [
      for (final e in s[EntityType.calendarEvent])
        if (e['routineKind'] == 'meal' && overlaps(e, 'startUtc', 'endUtc')) (e.utc('startUtc')!, e.utc('endUtc')!),
    ];
    final commitments = s[EntityType.commitment];
    final allocated = commitments.where(_active).fold(0, (a, c) => a + c.integer('weeklyMinutes'));
    final profile = Planning.profile(s);
    final capacity = compute(start, fromUtc, toUtc, shifts, meals, Planning.sleepTarget(s), profile?.intOrNull('commuteMinutes'), allocated);
    final weekly = actuals(commitments, s[EntityType.studySession], s[EntityType.routineLog], s[EntityType.routineItem], s[EntityType.taskItem], start, workouts: s[EntityType.workoutSession]);
    return (capacity, weekly);
  }
}
