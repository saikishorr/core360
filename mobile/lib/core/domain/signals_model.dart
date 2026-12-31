import 'package:uuid/uuid.dart';

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'routine.dart';
import 'snapshot.dart';
import 'wellbeing.dart';

/// Pure helpers for the Passive Signals module (testable without Android).
abstract final class SignalModel {
  /// The id of versions before 0.16.0. Every account had the same one, which a server shared by several accounts accepts only once.
  static String earlierDayId(String isoDate) => const Uuid().v5(Namespace.url.value, 'core360:signalday:$isoDate');

  /// Stores the daily aggregates of the Kotlin layer. A day that is here already, also from another device, keeps its id.
  static Future<void> importDays(LocalStore store, Iterable<Map<Object?, Object?>> days) async {
    final stored = {for (final d in await store.all(EntityType.signalDay)) d.str('date'): d};
    for (final m in days) {
      final date = m['date'] as String;
      final existing = stored[date];
      final next = record(m, existing: existing);
      if (!changed(existing, next)) continue;
      final id = existing?.id ?? await store.recordId(EntityType.signalDay, 'signalday:$date', earlierId: earlierDayId(date));
      await store.save(EntityType.signalDay, {...next, 'id': id});
    }
  }

  static String? _iso(Object? ms) => ms is int ? AppTime.isoUtc(DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true)) : null;

  /// SignalDay record (server format) from a daily aggregate delivered by the Kotlin layer.
  static Json record(Map<Object?, Object?> m, {Json? existing}) {
    final date = m['date'] as String;
    final free = m['longestFreeMinutes'] as int?;
    return {
      ...?existing,
      'date': date,
      'isApproximate': m['approximate'] == true,
      'screenOnMinutes': m['screenOnMinutes'],
      'unlockCount': m['unlockCount'],
      'longestFreeStartUtc': _iso(m['longestFreeStartMs']),
      'longestFreeEndUtc': _iso(m['longestFreeEndMs']),
      'longestFreeMinutes': free == null || free == 0 ? null : free,
      'firstUnlockAfterFreeUtc': _iso(m['firstUnlockAfterFreeMs']),
      'sleepEstimateStartUtc': _iso(m['sleepStartMs']),
      'sleepEstimateEndUtc': _iso(m['sleepEndMs']),
      'wakeUnlockUtc': _iso(m['wakeUnlockMs']),
      'lateNightScreenMinutes': m['lateNightScreenMinutes'],
      'distractionMinutes': m['distractionMinutes'],
      'studyAppMinutes': m['studyAppMinutes'],
      'distractionDuringStudyMinutes': m['distractionDuringStudyMinutes'],
      'studyAppDuringStudyMinutes': m['studyAppDuringStudyMinutes'],
      'doomscrollSessions': m['doomscrollSessions'],
      'steps': m['steps'],
      'longestStillOnShiftMinutes': m['longestStillOnShiftMinutes'],
      'workplaceArrivalUtc': _iso(m['workplaceArrivalMs']),
      'workplaceDepartureUtc': _iso(m['workplaceDepartureMs']),
      'notificationsByHour': m['notificationsByHour'],
    };
  }

  static const _system = {'id', 'createdAtUtc', 'updatedAtUtc', 'version', 'isDeleted'};

  /// True when [next] differs from [current] in any aggregate (avoids rewriting unchanged days).
  static bool changed(Json? current, Json next) =>
      current == null || next.entries.any((e) => !_system.contains(e.key) && current[e.key] != e.value);

  /// Windows the Kotlin layer needs: planned sleep (routine sleep blocks, else 23:00–07:00), study blocks and shifts,
  /// from 8 days ago to 2 days ahead. Times are epoch milliseconds.
  static Map<String, List<List<int>>> plan(DataSnapshot s, DateTime today) {
    final from = AppTime.startOfDayUtc(today.subtract(const Duration(days: 8)));
    final to = AppTime.startOfDayUtc(today.add(const Duration(days: 3)));
    bool inRange(DateTime? a, DateTime? b) => a != null && b != null && b.isAfter(from) && a.isBefore(to);
    List<int> w(DateTime a, DateTime b) => [a.millisecondsSinceEpoch, b.millisecondsSinceEpoch];

    final events = s[EntityType.calendarEvent];
    final sleep = <List<int>>[];
    final sleepDays = <String>{};
    for (final e in events.where((e) => e['routineKind'] == 'sleep' && inRange(e.utc('startUtc'), e.utc('endUtc')))) {
      sleep.add(w(e.utc('startUtc')!, e.utc('endUtc')!));
      sleepDays.add(AppTime.isoDate(AppTime.dateOnly(AppTime.local(e.utc('endUtc')!))));
    }
    for (var d = today.subtract(const Duration(days: 8)); !d.isAfter(today.add(const Duration(days: 2))); d = d.add(const Duration(days: 1))) {
      if (sleepDays.contains(AppTime.isoDate(d))) continue;
      final prev = d.subtract(const Duration(days: 1));
      sleep.add(w(AppTime.toUtc(DateTime(prev.year, prev.month, prev.day, 23)), AppTime.toUtc(DateTime(d.year, d.month, d.day, 7))));
    }
    final study = [
      for (final e in events.where((e) => (e['routineKind'] == 'study' || e['eventType'] == 'study') && inRange(e.utc('startUtc'), e.utc('endUtc'))))
        w(e.utc('startUtc')!, e.utc('endUtc')!),
    ];
    final shifts = [
      for (final x in s[EntityType.workShift].where((x) => RoutinePlanner.isActiveShift(x) && inRange(x.utc('startUtc'), x.utc('endUtc'))))
        w(x.utc('startUtc')!, x.utc('endUtc')!),
    ];
    return {'sleep': sleep, 'study': study, 'shift': shifts};
  }

  /// Today's signal aggregate (the wake-up day), if any.
  static Json? day(DataSnapshot s, DateTime date) {
    final iso = AppTime.isoDate(date);
    return s[EntityType.signalDay].where((d) => d['date'] == iso).firstOrNull;
  }

  /// Sleep estimate to pre-fill the sleep log (user always confirms).
  static SleepPrefill? sleepPrefill(DataSnapshot s, DateTime nowUtc) {
    final d = day(s, AppTime.dateOnly(AppTime.local(nowUtc)));
    final start = d?.utc('sleepEstimateStartUtc');
    final end = d?.utc('sleepEstimateEndUtc');
    if (start == null || end == null || end.difference(start).inMinutes < 60) return null;
    final approx = d!.flag('isApproximate') ? ' (approximate on this Android version)' : '';
    return SleepPrefill(start, end, 'phoneSignals', 'Estimated from your longest phone-free stretch$approx – adjust if it was different');
  }

  /// Study-app minutes during a study block, suggested as actual study time. Per-day totals are shared between the
  /// day's study blocks in proportion to their planned length; never more than the block itself.
  static int? studySuggestion(DataSnapshot s, Json block) {
    final start = block.utc('startUtc');
    final end = block.utc('endUtc');
    if (block['routineKind'] != 'study' || start == null || end == null) return null;
    final date = AppTime.dateOnly(AppTime.local(start));
    final total = day(s, date)?.intOrNull('studyAppDuringStudyMinutes');
    if (total == null) return null;
    final blocks = s[EntityType.calendarEvent].where((e) => e['routineKind'] == 'study' && e.utc('startUtc') != null && AppTime.sameDay(AppTime.local(e.utc('startUtc')!), date));
    final planned = blocks.fold(0, (a, e) => a + e.utc('endUtc')!.difference(e.utc('startUtc')!).inMinutes);
    final mine = end.difference(start).inMinutes;
    if (planned == 0) return null;
    final share = total * mine ~/ planned;
    return share > mine ? mine : share;
  }

  /// Interruptions (notifications) per local hour for a day, or null when not tracked.
  static List<int>? hourly(Json? day) {
    final raw = day?.strOrNull('notificationsByHour');
    if (raw == null) return null;
    final parts = raw.split(',').map(int.tryParse).toList();
    return parts.length == 24 && parts.every((p) => p != null) ? parts.cast<int>() : null;
  }
}
