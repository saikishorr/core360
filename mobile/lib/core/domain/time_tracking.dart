import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';

/// Development timer and time maths. Mirrors backend `Core360.Domain/Common/TimeTrackingServices.cs` – keep the vectors
/// identical. Durations are whole seconds; minutes are rounded down per entry.

const maxEntrySeconds = 7 * 24 * 3600;

final class TimeSummary {
  const TimeSummary(this.totalMinutes, this.entries, this.byDay, this.byProject, this.byTask);

  final int totalMinutes;
  final int entries;

  /// Minutes per local start date (an entry counts on the day it started), ascending.
  final Map<DateTime, int> byDay;
  final Map<String, int> byProject;
  final Map<String, int> byTask;
}

abstract final class TimeTracking {
  static Json start(String projectId, String? taskId, DateTime nowUtc, {String? description}) => {
        'projectId': projectId,
        'taskItemId': ?taskId,
        'description': ?description,
        'state': 'running',
        'startedAtUtc': AppTime.isoUtc(nowUtc),
        'lastResumedAtUtc': AppTime.isoUtc(nowUtc),
        'accumulatedSeconds': 0,
        'isManual': false,
        'isBillable': false,
      };

  static int _run(Json e, DateTime nowUtc) {
    final r = e.utc('lastResumedAtUtc');
    if (e['state'] != 'running' || r == null || !nowUtc.isAfter(r)) return 0;
    return nowUtc.difference(r).inSeconds;
  }

  static int elapsedSeconds(Json e, DateTime nowUtc) => e.integer('accumulatedSeconds') + _run(e, nowUtc);

  static int minutes(Json e, DateTime nowUtc) => elapsedSeconds(e, nowUtc) ~/ 60;

  static Json pause(Json e, DateTime nowUtc) {
    if (e['state'] != 'running') return e;
    return {...e, 'accumulatedSeconds': elapsedSeconds(e, nowUtc), 'lastResumedAtUtc': null, 'state': 'paused'};
  }

  static Json resume(Json e, DateTime nowUtc) {
    if (e['state'] != 'paused') return e;
    return {...e, 'lastResumedAtUtc': AppTime.isoUtc(nowUtc), 'state': 'running'};
  }

  static Json stop(Json e, DateTime nowUtc) {
    if (e['state'] == 'stopped') return e;
    return {...e, 'accumulatedSeconds': elapsedSeconds(e, nowUtc), 'lastResumedAtUtc': null, 'stoppedAtUtc': AppTime.isoUtc(nowUtc), 'state': 'stopped'};
  }

  static Json manual(String projectId, String? taskId, DateTime startUtc, int minutes, {String? description}) => {
        'projectId': projectId,
        'taskItemId': ?taskId,
        'description': ?description,
        'state': 'stopped',
        'startedAtUtc': AppTime.isoUtc(startUtc),
        'stoppedAtUtc': AppTime.isoUtc(startUtc.add(Duration(minutes: minutes))),
        'accumulatedSeconds': minutes * 60,
        'isManual': true,
        'isBillable': false,
      };

  /// Field errors for an entry (empty when consistent) – same rules and field names as the server.
  static Map<String, String> validate(Json e, DateTime nowUtc) {
    final errors = <String, String>{};
    final start = e.utc('startedAtUtc');
    final acc = e.integer('accumulatedSeconds');
    if (start == null) {
      errors['startedAtUtc'] = 'A start time is required';
      return errors;
    }
    if (start.isAfter(nowUtc.add(const Duration(minutes: 5)))) errors['startedAtUtc'] = 'A session cannot start in the future';
    if (acc < 0 || acc > maxEntrySeconds) errors['accumulatedSeconds'] = 'A session must be between 0 and 7 days long';
    final resumed = e.utc('lastResumedAtUtc'), stopped = e.utc('stoppedAtUtc');
    switch (e['state']) {
      case 'running' when resumed == null || resumed.isBefore(start):
        errors['lastResumedAtUtc'] = 'A running timer needs a resume time after its start';
      case 'stopped' when stopped == null || stopped.isBefore(start):
        errors['stoppedAtUtc'] = 'A stopped session needs an end time after its start';
      case 'stopped' when acc > (stopped!.difference(start).inMicroseconds / 1000000).ceil():
        errors['accumulatedSeconds'] = 'The duration is longer than the time between start and end';
    }
    return errors;
  }

  static TimeSummary summarize(Iterable<Json> entries, DateTime nowUtc) {
    final list = entries.where((e) => e['isDeleted'] != true).toList();
    final byDay = <DateTime, int>{}, byProject = <String, int>{}, byTask = <String, int>{};
    var total = 0;
    for (final e in list) {
      final m = minutes(e, nowUtc);
      total += m;
      final start = e.utc('startedAtUtc');
      if (start != null) {
        final day = AppTime.dateOnly(AppTime.local(start));
        byDay[day] = (byDay[day] ?? 0) + m;
      }
      final p = e['projectId'] as String?;
      if (p != null) byProject[p] = (byProject[p] ?? 0) + m;
      final t = e['taskItemId'] as String?;
      if (t != null) byTask[t] = (byTask[t] ?? 0) + m;
    }
    final days = byDay.keys.toList()..sort();
    return TimeSummary(total, list.length, {for (final d in days) d: byDay[d]!}, byProject, byTask);
  }

  /// A task's actual minutes: tracked time when any exists, otherwise the manually entered value (null = no data).
  static int? taskActualMinutes(Json task, Iterable<Json> entries, DateTime nowUtc) {
    final mine = entries.where((e) => e['isDeleted'] != true && e['taskItemId'] == task['id']).toList();
    return mine.isNotEmpty ? mine.fold<int>(0, (a, e) => a + minutes(e, nowUtc)) : task.intOrNull('actualMinutes');
  }

  /// Tracked minutes per task in one pass (use in loops instead of [taskActualMinutes] per task).
  static Map<String, int> minutesByTask(Iterable<Json> entries, DateTime nowUtc) {
    final out = <String, int>{};
    for (final e in entries) {
      final t = e['taskItemId'] as String?;
      if (t == null || e['isDeleted'] == true) continue;
      out[t] = (out[t] ?? 0) + minutes(e, nowUtc);
    }
    return out;
  }

  /// [taskActualMinutes] with a precomputed [minutesByTask] map.
  static int? actualFrom(Json task, Map<String, int> byTask) => byTask[task['id']] ?? task.intOrNull('actualMinutes');

  /// The running or paused timer, if any (at most one).
  static Json? active(Iterable<Json> entries) => entries.where((e) => e['isDeleted'] != true && e['state'] != null && e['state'] != 'stopped').firstOrNull;
}

/// Starts a timer unless another one is active (returns that one instead, so the UI can offer to stop it first).
Future<({Json? started, Json? blockedBy})> startTimer(LocalStore store, String projectId, {String? taskId, String? description}) async {
  final current = TimeTracking.active(await store.all(EntityType.devTimeEntry));
  if (current != null) return (started: null, blockedBy: current);
  return (started: await store.save(EntityType.devTimeEntry, TimeTracking.start(projectId, taskId, AppTime.nowUtc(), description: description)), blockedBy: null);
}

String formatElapsed(int seconds) {
  final h = seconds ~/ 3600, m = (seconds % 3600) ~/ 60, s = seconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}
