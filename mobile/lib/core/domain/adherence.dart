import 'package:uuid/uuid.dart';

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'snapshot.dart';

/// Plan adherence. Mirrors backend Domain/Common/AdherenceServices.cs – integer maths only, same test vectors.
final class AdherenceBlock {
  const AdherenceBlock(this.id, this.date, this.kind, this.plannedMinutes);

  final String id;
  final DateTime date;
  final String kind;
  final int plannedMinutes;

  /// A generated planner block (CalendarEvent with routine metadata).
  static AdherenceBlock? fromEvent(Json e) {
    final date = e.date('routineDate');
    final s = e.utc('startUtc');
    final en = e.utc('endUtc');
    if (e['routineItemId'] == null || date == null || s == null || en == null) return null;
    return AdherenceBlock(e.id, date, e.str('routineKind', 'custom'), en.difference(s).inMinutes);
  }
}

final class AdherenceSummary {
  const AdherenceSummary({
    required this.plannedItems,
    required this.completedPercent,
    required this.done,
    required this.partial,
    required this.skipped,
    required this.studyPlannedMinutes,
    required this.studyActualMinutes,
    required this.mealsPlanned,
    required this.mealsCompleted,
    required this.days,
    required this.daysWithSpending,
    required this.closeOutStreak,
    required this.spendingStreak,
  });

  final int plannedItems;

  /// Done = 1, partly done = ½, rounded half up; null when nothing was planned.
  final int? completedPercent;
  final int done;
  final int partial;
  final int skipped;
  final int studyPlannedMinutes;
  final int studyActualMinutes;
  final int mealsPlanned;
  final int mealsCompleted;
  final int days;
  final int daysWithSpending;
  final int closeOutStreak;
  final int spendingStreak;

  bool get hasData => plannedItems > 0 || closeOutStreak > 0;
}

abstract final class Adherence {
  static int _day(DateTime d) => DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

  static AdherenceSummary summarize(Iterable<AdherenceBlock> blocks, Iterable<Json> logs, Iterable<DateTime> expenseDates, Iterable<DateTime> closeOutDates, DateTime from, DateTime to) {
    final f = _day(from);
    final t = _day(to);
    final planned = blocks.where((b) => _day(b.date) >= f && _day(b.date) <= t).toList();
    final ids = {for (final b in planned) b.id: b};
    final byBlock = <String, Json>{};
    for (final l in logs) {
      final id = l['calendarEventId'] as String?;
      if (l['isDeleted'] == true || id == null || !ids.containsKey(id)) continue;
      final prev = byBlock[id];
      if (prev == null || l.str('updatedAtUtc').compareTo(prev.str('updatedAtUtc')) > 0) byBlock[id] = l;
    }

    var done = 0, partial = 0, skipped = 0, studyActual = 0, mealsDone = 0;
    for (final MapEntry(key: id, value: log) in byBlock.entries) {
      final block = ids[id]!;
      final status = log['status'];
      switch (status) {
        case 'done':
          done++;
        case 'partial':
          partial++;
        default:
          skipped++;
      }
      if (block.kind == 'study') {
        studyActual += log.intOrNull('actualMinutes') ?? (status == 'done' ? block.plannedMinutes : status == 'partial' ? block.plannedMinutes ~/ 2 : 0);
      }
      if (block.kind == 'meal' && status != 'skipped') mealsDone++;
    }

    final halfPoints = done * 2 + partial;
    final spending = expenseDates.map(_day).where((d) => d >= f && d <= t).toSet();
    return AdherenceSummary(
      plannedItems: planned.length,
      completedPercent: planned.isEmpty ? null : (halfPoints * 100 + planned.length) ~/ (2 * planned.length),
      done: done,
      partial: partial,
      skipped: skipped,
      studyPlannedMinutes: planned.where((b) => b.kind == 'study').fold(0, (a, b) => a + b.plannedMinutes),
      studyActualMinutes: studyActual,
      mealsPlanned: planned.where((b) => b.kind == 'meal').length,
      mealsCompleted: mealsDone,
      days: t - f + 1,
      daysWithSpending: spending.length,
      closeOutStreak: streak(closeOutDates, to),
      spendingStreak: streak(expenseDates, to),
    );
  }

  /// Consecutive days ending at [today] (or yesterday, if today is not done yet).
  static int streak(Iterable<DateTime> days, DateTime today) {
    final set = days.map(_day).toSet();
    var d = set.contains(_day(today)) ? _day(today) : _day(today) - 1;
    var n = 0;
    while (set.contains(d)) {
      n++;
      d--;
    }
    return n;
  }

  /// Adherence from local data for [from]..[to] (inclusive local dates).
  static AdherenceSummary fromSnapshot(DataSnapshot s, DateTime from, DateTime to) => summarize(
        s[EntityType.calendarEvent].map(AdherenceBlock.fromEvent).whereType<AdherenceBlock>(),
        s[EntityType.routineLog],
        s[EntityType.transaction]
            .where((t) => t['transactionType'] == 'expense' && t['status'] != 'expected' && t.utc('occurredAtUtc') != null)
            .map((t) => AppTime.dateOnly(AppTime.local(t.utc('occurredAtUtc')!))),
        s[EntityType.dayCloseOut].map((c) => c.date('date')).whereType<DateTime>(),
        from,
        to,
      );
}

/// Deterministic ids so a repeated close-out updates instead of duplicating.
abstract final class CloseOutIds {
  static String log(String calendarEventId) => const Uuid().v5(Namespace.url.value, 'core360:routinelog:$calendarEventId');

  /// Key for `LocalStore.scopedId`. Look an existing close-out up by its date: older versions used another id.
  static String dayKey(DateTime date) => 'closeout:${AppTime.isoDate(date)}';
}
