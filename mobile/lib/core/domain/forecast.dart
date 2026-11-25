import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'snapshot.dart';

/// Sleep debt and the pre-shift energy forecast. Mirrors backend Domain/Common/ForecastServices.cs – same test vectors.
/// Personal tracking only: the forecast is a transparent rule score, not a health assessment.

int _dayNo(DateTime d) => DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

/// The user's planning settings (sleep target, commute, payday). Defaults apply until a profile is saved.
abstract final class Planning {
  static const defaultSleepTarget = 480;

  static Json? profile(DataSnapshot s) => s[EntityType.planningProfile].firstOrNull;

  static int sleepTarget(DataSnapshot s) => profile(s)?.intOrNull('sleepTargetMinutes') ?? defaultSleepTarget;
}

final class SleepDebtResult {
  const SleepDebtResult(this.targetMinutes, this.debtMinutes, this.loggedDays, this.sleptMinutes);

  final int targetMinutes;

  /// max(0, Σ(target − slept)) over the logged days of the window. Oversleep repays debt.
  final int debtMinutes;

  /// Wake-up dates in the window with at least one confirmed sleep entry.
  final int loggedDays;
  final int sleptMinutes;

  static const windowDays = 7;
}

abstract final class SleepDebt {
  /// Entries are keyed by their wake-up date; several on one date (naps) add up; days without an entry are unknown.
  static SleepDebtResult compute(Iterable<(DateTime, int)> sleeps, DateTime today, int targetMinutes) {
    final t = _dayNo(today);
    final byDay = <int, int>{};
    for (final (date, minutes) in sleeps) {
      final d = _dayNo(date);
      if (d < t - (SleepDebtResult.windowDays - 1) || d > t || minutes <= 0) continue;
      byDay[d] = (byDay[d] ?? 0) + minutes;
    }
    var slept = 0;
    var balance = 0;
    for (final m in byDay.values) {
      slept += m;
      balance += targetMinutes - m;
    }
    return SleepDebtResult(targetMinutes, balance < 0 ? 0 : balance, byDay.length, slept);
  }

  /// (wake-up date, minutes) of every confirmed sleep record.
  static List<(DateTime, int)> entries(Iterable<Json> health) => [
        for (final r in health.where((r) => r['metric'] == 'sleep' && r['value'] is num && r.date('date') != null))
          (r.date('date')!, (r['value'] as num).round()),
      ];

  static SleepDebtResult of(DataSnapshot s, DateTime today) => compute(entries(s[EntityType.healthRecord]), today, Planning.sleepTarget(s));
}

enum ForecastLevel {
  low('Low'),
  medium('Medium'),
  high('High');

  const ForecastLevel(this.label);

  final String label;
}

final class ForecastReason {
  const ForecastReason(this.key, this.points, this.text);

  /// lastSleep · sleepDebt · awake · recovery · history.
  final String key;

  /// Signed contribution to the score (0 = shown for transparency, no effect).
  final int points;
  final String text;
}

final class ForecastResult {
  const ForecastResult(this.level, this.score, this.reasons);

  final ForecastLevel level;
  final int score;
  final List<ForecastReason> reasons;
}

final class ForecastInput {
  const ForecastInput({
    required this.sleepTargetMinutes,
    this.lastSleepMinutes,
    required this.debtMinutes,
    required this.loggedDays,
    this.awakeAtShiftEndMinutes,
    this.recoveryGapMinutes,
    this.similarCount = 0,
    this.similarAverageTenths,
  });

  final int sleepTargetMinutes;
  final int? lastSleepMinutes;
  final int debtMinutes;
  final int loggedDays;
  final int? awakeAtShiftEndMinutes;
  final int? recoveryGapMinutes;
  final int similarCount;

  /// Average past energy ×10 (rounded half up) after similar sleep.
  final int? similarAverageTenths;
}

/// A forecast for one shift, with the shift it belongs to.
final class ShiftForecast {
  const ShiftForecast(this.shift, this.result);

  final Json shift;
  final ForecastResult result;
}

abstract final class EnergyForecast {
  static const minHistory = 3;

  /// "7h 30m" / "7h" / "45m" – identical on the server.
  static String hm(int minutes) {
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return h == 0 ? '${m}m' : m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  static ForecastResult evaluate(ForecastInput i) {
    final reasons = <ForecastReason>[];
    final target = i.sleepTargetMinutes;

    final last = i.lastSleepMinutes;
    if (last != null) {
      final points = last >= target - 30 ? 1 : last < target - 180 ? -2 : last < target - 60 ? -1 : 0;
      reasons.add(ForecastReason('lastSleep', points, 'Last sleep ${hm(last)} vs your ${hm(target)} target'));
    } else {
      reasons.add(const ForecastReason('lastSleep', 0, 'No confirmed sleep before this shift'));
    }

    if (i.loggedDays >= 3) {
      final d = i.debtMinutes;
      final points = d < 60 ? 1 : d >= 300 ? -2 : d >= 120 ? -1 : 0;
      reasons.add(ForecastReason('sleepDebt', points, '7-day sleep debt ${hm(d)} (${i.loggedDays} of 7 days logged)'));
    } else {
      reasons.add(ForecastReason('sleepDebt', 0, 'Sleep logged on only ${i.loggedDays} of the last 7 days'));
    }

    final awake = i.awakeAtShiftEndMinutes;
    if (awake != null) {
      final points = awake > 1080 ? -2 : awake > 840 ? -1 : 0;
      reasons.add(ForecastReason('awake', points, 'About ${hm(awake)} awake by the end of the shift'));
    }

    final gap = i.recoveryGapMinutes;
    if (gap != null) {
      final points = gap < 480 ? -2 : gap < 660 ? -1 : 0;
      reasons.add(ForecastReason('recovery', points, '${hm(gap)} since your previous shift ended'));
    }

    final avg = i.similarAverageTenths;
    if (i.similarCount >= minHistory && avg != null) {
      final points = avg <= 24 ? -1 : avg >= 36 ? 1 : 0;
      reasons.add(ForecastReason('history', points, 'Your ${i.similarCount} check-ins after similar sleep averaged ${avg ~/ 10}.${avg % 10}/5'));
    } else if (i.similarCount > 0) {
      reasons.add(ForecastReason('history', 0, 'Only ${i.similarCount} check-in(s) after similar sleep so far'));
    }

    final score = reasons.fold(0, (a, r) => a + r.points);
    final level = score >= 1 ? ForecastLevel.high : score <= -2 ? ForecastLevel.low : ForecastLevel.medium;
    return ForecastResult(level, score, reasons);
  }

  /// Sleep band used to find "similar" past nights: under 5 h, 5–7 h, 7 h or more.
  static int sleepBand(int minutes) => minutes < 300 ? 0 : minutes < 420 ? 1 : 2;

  static (int, int?) similar(Iterable<(int, int)> history, int? lastSleepMinutes) {
    if (lastSleepMinutes == null) return (0, null);
    final band = sleepBand(lastSleepMinutes);
    final levels = [for (final (sleep, level) in history) if (sleepBand(sleep) == band) level];
    if (levels.isEmpty) return (0, null);
    final sum = levels.fold(0, (a, b) => a + b);
    return (levels.length, (sum * 20 + levels.length) ~/ (2 * levels.length));
  }

  static bool _counts(Json shift) => shift['status'] == 'scheduled' || shift['status'] == 'worked';

  /// Forecast for [shift]: same record rules as the server (last sleep within 30 h, previous shift within 48 h,
  /// each past check-in paired with the sleep that ended up to 20 h before it).
  static ForecastResult forShift(Json shift, Iterable<Json> shifts, Iterable<Json> health, Iterable<Json> checkIns, int sleepTargetMinutes, DateTime today) {
    final sleeps = health.where((h) => h['metric'] == 'sleep' && h['value'] is num).toList();
    final debt = SleepDebt.compute(SleepDebt.entries(sleeps), today, sleepTargetMinutes);
    final timed = sleeps.where((s) => s.utc('endUtc') != null).toList()..sort((a, b) => a.utc('endUtc')!.compareTo(b.utc('endUtc')!));
    int minutes(Json r) => (r['value'] as num).round();

    Json? lastBefore(DateTime at, int maxHours) {
      for (final s in timed.reversed) {
        final end = s.utc('endUtc')!;
        if (!end.isAfter(at) && at.difference(end).inMinutes <= maxHours * 60) return s;
      }
      return null;
    }

    final start = shift.utc('startUtc')!;
    final end = shift.utc('endUtc')!;
    final last = lastBefore(start, 30);
    final awake = last == null ? null : end.difference(last.utc('endUtc')!).inMinutes;

    Json? previous;
    for (final s in shifts) {
      final sEnd = s.utc('endUtc');
      if (s['id'] == shift['id'] || !_counts(s) || sEnd == null || sEnd.isAfter(start) || start.difference(sEnd).inMinutes > 48 * 60) continue;
      if (previous == null || sEnd.isAfter(previous.utc('endUtc')!)) previous = s;
    }
    final gap = previous == null ? null : start.difference(previous.utc('endUtc')!).inMinutes;

    final history = <(int, int)>[];
    for (final c in checkIns) {
      final at = c.utc('atUtc');
      if (at == null || !at.isBefore(start)) continue;
      final s = lastBefore(at, 20);
      if (s != null) history.add((minutes(s), c.integer('level')));
    }

    final (count, avg) = similar(history, last == null ? null : minutes(last));
    return evaluate(ForecastInput(
      sleepTargetMinutes: sleepTargetMinutes,
      lastSleepMinutes: last == null ? null : minutes(last),
      debtMinutes: debt.debtMinutes,
      loggedDays: debt.loggedDays,
      awakeAtShiftEndMinutes: awake,
      recoveryGapMinutes: gap,
      similarCount: count,
      similarAverageTenths: avg,
    ));
  }

  /// Forecasts for scheduled shifts that have not ended and start within [hours].
  static List<ShiftForecast> upcoming(DataSnapshot s, DateTime nowUtc, {int hours = 48}) {
    final today = AppTime.dateOnly(AppTime.local(nowUtc));
    final until = nowUtc.add(Duration(hours: hours));
    final shifts = s[EntityType.workShift];
    final target = Planning.sleepTarget(s);
    final next = shifts.where((x) {
      final st = x.utc('startUtc');
      final en = x.utc('endUtc');
      return x['status'] == 'scheduled' && st != null && en != null && en.isAfter(nowUtc) && st.isBefore(until);
    }).toList()
      ..sort((a, b) => a.utc('startUtc')!.compareTo(b.utc('startUtc')!));
    return [for (final x in next) ShiftForecast(x, forShift(x, shifts, s[EntityType.healthRecord], s[EntityType.energyCheckIn], target, today))];
  }
}
