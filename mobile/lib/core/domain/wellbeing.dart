import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'snapshot.dart';

/// Weight goal maths. Mirrors backend Domain/Common/WellbeingServices.cs (WeightTrend) – same test vectors.
final class WeightTrendResult {
  const WeightTrendResult(this.current, this.ratePerWeek, this.spanDays, this.target, this.reached, this.projectedDate);

  final double current;

  /// Least-squares slope over the last 4 weeks in kg/week, rounded to 0.01 (negative = losing).
  final double ratePerWeek;
  final int spanDays;
  final double? target;
  final bool reached;

  /// Date the target is reached at the current rate; null when flat or moving away from it.
  final DateTime? projectedDate;
}

abstract final class WeightTrend {
  static const windowDays = 28;

  static double _round2(double v) => (v * 100).round() / 100; // half away from zero, like decimal.Round(AwayFromZero)

  /// Null when fewer than two readings at least 7 days apart exist in the last 4 weeks.
  static WeightTrendResult? compute(Iterable<(DateTime, double)> readings, DateTime today, double? target) {
    final t0 = AppTime.dateOnly(today);
    final from = t0.subtract(const Duration(days: windowDays - 1));
    int day(DateTime d) => DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays;
    final points = readings.where((r) => !r.$1.isBefore(from) && !r.$1.isAfter(t0)).toList()..sort((a, b) => a.$1.compareTo(b.$1));
    if (points.length < 2 || day(points.last.$1) - day(points.first.$1) < 7) return null;

    final xs = points.map((p) => day(p.$1).toDouble()).toList();
    final mx = xs.reduce((a, b) => a + b) / xs.length;
    final my = points.map((p) => p.$2).reduce((a, b) => a + b) / points.length;
    var num = 0.0;
    var den = 0.0;
    for (var i = 0; i < points.length; i++) {
      num += (xs[i] - mx) * (points[i].$2 - my);
      den += (xs[i] - mx) * (xs[i] - mx);
    }
    final rate = _round2(num / den * 7);
    final current = points.last.$2;
    final span = day(points.last.$1) - day(points.first.$1);
    if (target == null) return WeightTrendResult(current, rate, span, null, false, null);

    final losing = target < points.first.$2;
    final reached = losing ? current <= target : current >= target;
    DateTime? projected;
    if (!reached && (losing ? rate < 0 : rate > 0)) {
      projected = t0.add(Duration(days: ((target - current).abs() * 7 / rate.abs() - 1e-9).ceil()));
    }
    return WeightTrendResult(current, rate, span, target, reached, projected);
  }

  /// Weight readings (one per date, latest entry wins) from health records.
  static List<(DateTime, double)> readings(Iterable<Json> health) {
    final byDate = <String, Json>{};
    for (final r in health.where((r) => r['metric'] == 'weight' && r['value'] is num)) {
      final prev = byDate[r.str('date')];
      if (prev == null || r.str('updatedAtUtc').compareTo(prev.str('updatedAtUtc')) > 0) byDate[r.str('date')] = r;
    }
    return [for (final r in byDate.values) (r.date('date')!, (r['value'] as num).toDouble())];
  }

  /// The active weight goal, if any.
  static Json? activeGoal(DataSnapshot s) =>
      s[EntityType.goal].where((g) => g['targetMetric'] == 'weight' && g['targetValue'] is num && g['status'] != 'completed' && g['status'] != 'abandoned').firstOrNull;
}

/// A sleep period to pre-fill the post-shift sleep log, with where it came from.
final class SleepPrefill {
  const SleepPrefill(this.startUtc, this.endUtc, this.source, this.label);

  final DateTime startUtc;
  final DateTime endUtc;

  /// HealthRecord source: phoneSignals, routine or manual.
  final String source;
  final String label;

  int get minutes => endUtc.difference(startUtc).inMinutes;
}

abstract final class SleepLog {
  /// Pre-fill for "last sleep": the planned routine sleep block that ended most recently (within 18 h), otherwise 23:00–07:00.
  /// A phone-signal estimate (when the user enabled it) takes precedence – see [fromSignals].
  static SleepPrefill prefill(DataSnapshot s, DateTime nowUtc, {SleepPrefill? fromSignals}) {
    if (fromSignals != null) return fromSignals;
    final blocks = s[EntityType.calendarEvent].where((e) {
      final end = e.utc('endUtc');
      return e['routineKind'] == 'sleep' && end != null && !end.isAfter(nowUtc.add(const Duration(hours: 2))) && nowUtc.difference(end).inHours < 18;
    }).toList()
      ..sort((a, b) => b.utc('endUtc')!.compareTo(a.utc('endUtc')!));
    final block = blocks.firstOrNull;
    if (block != null) return SleepPrefill(block.utc('startUtc')!, block.utc('endUtc')!, 'routine', 'From your routine – adjust if it was different');
    final today = AppTime.dateOnly(AppTime.local(nowUtc));
    final y = today.subtract(const Duration(days: 1));
    return SleepPrefill(AppTime.toUtc(DateTime(y.year, y.month, y.day, 23)), AppTime.toUtc(DateTime(today.year, today.month, today.day, 7)), 'manual', 'Enter when you slept');
  }

  /// HealthRecord for a confirmed sleep period. The record's date is the local wake-up date.
  static Json record(DateTime startUtc, DateTime endUtc, String source, {int? interruptions, String? notes}) => {
        'date': AppTime.isoDate(AppTime.dateOnly(AppTime.local(endUtc))),
        'metric': 'sleep',
        'value': endUtc.difference(startUtc).inMinutes,
        'unit': 'min',
        'startUtc': AppTime.isoUtc(startUtc),
        'endUtc': AppTime.isoUtc(endUtc),
        'source': source,
        'interruptions': ?interruptions,
        'notes': ?notes,
      };

  /// Most recent confirmed sleep (by end time).
  static Json? last(DataSnapshot s) {
    (Json, DateTime)? latest;
    for (final r in s[EntityType.healthRecord].where((r) => r['metric'] == 'sleep')) {
      final end = r.utc('endUtc') ?? r.date('date')!;
      if (latest == null || end.isAfter(latest.$2)) latest = (r, end);
    }
    return latest?.$1;
  }
}

abstract final class EnergyStats {
  /// Daily average energy for the last [days] days (oldest first); days without check-ins are null.
  static List<double?> daily(Iterable<Json> checkIns, DateTime today, {int days = 7}) {
    final byDay = <String, List<int>>{};
    for (final c in checkIns) {
      final at = c.utc('atUtc');
      if (at == null) continue;
      (byDay[AppTime.isoDate(AppTime.dateOnly(AppTime.local(at)))] ??= []).add(c.integer('level'));
    }
    return [
      for (var i = days - 1; i >= 0; i--)
        () {
          final l = byDay[AppTime.isoDate(today.subtract(Duration(days: i)))];
          return l == null ? null : l.reduce((a, b) => a + b) / l.length;
        }(),
    ];
  }
}
