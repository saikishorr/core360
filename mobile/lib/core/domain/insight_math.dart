/// Integer maths behind the shift-worker insights. Mirrors backend Domain/Common/InsightMath.cs – identical test vectors.
library;

final class EnergyComparison {
  const EnergyComparison(this.conditionAvgTenths, this.conditionCount, this.otherAvgTenths, this.otherCount);

  static const minPerGroup = 3;

  final int conditionAvgTenths;
  final int conditionCount;
  final int otherAvgTenths;
  final int otherCount;

  bool get fires => conditionCount >= minPerGroup && otherCount >= minPerGroup && otherAvgTenths - conditionAvgTenths >= 5;
}

final class FoodPaceResult {
  const FoodPaceResult(this.projectedMinor, this.willExceed, this.remainingPerDayMinor, this.daysLeft);

  final int projectedMinor;
  final bool willExceed;
  final int remainingPerDayMinor;
  final int daysLeft;
}

final class RecurringCandidate {
  const RecurringCandidate(this.merchantKey, this.amountMinor, this.occurrences, this.lastDate, this.nextDate);

  final String merchantKey;
  final int amountMinor;
  final int occurrences;
  final DateTime lastDate;
  final DateTime nextDate;
}

final class SleepDriftResult {
  const SleepDriftResult(this.pairs, this.avgStartDeltaMinutes, this.avgWakeDeltaMinutes);

  final int pairs;
  final int avgStartDeltaMinutes;
  final int avgWakeDeltaMinutes;

  bool get fires => pairs >= 4 && (avgStartDeltaMinutes.abs() >= 60 || avgWakeDeltaMinutes.abs() >= 60);
}

final class InterruptionPeakResult {
  const InterruptionPeakResult(this.days, this.protectedHours, this.protectedAvgTenths, this.otherAvgTenths, this.peakHour);

  final int days;
  final int protectedHours;
  final int protectedAvgTenths;
  final int otherAvgTenths;
  final int peakHour;

  bool get fires => days >= 3 && protectedHours >= 3 && protectedAvgTenths >= 40 && protectedAvgTenths * 2 >= otherAvgTenths * 3;
}

abstract final class InsightMath {
  static int avgTenths(List<int> values) => values.isEmpty ? 0 : (values.fold(0, (a, b) => a + b) * 10 + values.length ~/ 2) ~/ values.length;

  static EnergyComparison compareEnergy(Iterable<(bool, int)> points) {
    final a = [for (final p in points) if (p.$1) p.$2];
    final b = [for (final p in points) if (!p.$1) p.$2];
    return EnergyComparison(avgTenths(a), a.length, avgTenths(b), b.length);
  }

  static FoodPaceResult foodPace(int spentMinor, int limitMinor, int dayOfMonth, int daysInMonth) {
    final projected = spentMinor * daysInMonth ~/ (dayOfMonth < 1 ? 1 : dayOfMonth);
    final daysLeft = daysInMonth - dayOfMonth + 1;
    final left = limitMinor - spentMinor;
    return FoodPaceResult(projected, projected > limitMinor, (left < 0 ? 0 : left) ~/ daysLeft, daysLeft);
  }

  static int _day(DateTime d) => DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

  static DateTime _addMonth(DateTime d) {
    final m = DateTime(d.year, d.month + 1);
    final last = DateTime(m.year, m.month + 1, 0).day;
    return DateTime(m.year, m.month, d.day > last ? last : d.day);
  }

  /// Merchants paid at least 3 times in a row about monthly (25–35 days apart) with amounts within 5 % of the latest.
  static List<RecurringCandidate> recurringPayments(Iterable<(String, DateTime, int)> payments) {
    final groups = <String, List<(String, DateTime, int)>>{};
    for (final p in payments) {
      (groups[p.$1] ??= []).add(p);
    }
    final out = <RecurringCandidate>[];
    for (final key in groups.keys.toList()..sort()) {
      final items = groups[key]!..sort((a, b) => a.$2.compareTo(b.$2));
      final last = items.last;
      var run = 1;
      for (var i = items.length - 2; i >= 0; i--) {
        final gap = _day(items[i + 1].$2) - _day(items[i].$2);
        if (gap < 25 || gap > 35 || (items[i].$3 - last.$3).abs() * 20 > last.$3) break;
        run++;
      }
      if (run >= 3) out.add(RecurringCandidate(key, last.$3, run, last.$2, _addMonth(last.$2)));
    }
    return out;
  }

  /// Average signed difference (actual − planned) of sleep start and wake-up in minutes (truncated toward zero).
  static SleepDriftResult sleepDrift(List<(DateTime, DateTime, DateTime, DateTime)> pairs) {
    if (pairs.isEmpty) return const SleepDriftResult(0, 0, 0);
    final start = pairs.fold(0, (a, p) => a + p.$3.difference(p.$1).inMinutes);
    final wake = pairs.fold(0, (a, p) => a + p.$4.difference(p.$2).inMinutes);
    return SleepDriftResult(pairs.length, start ~/ pairs.length, wake ~/ pairs.length);
  }

  static InterruptionPeakResult interruptionPeaks(Iterable<(List<int>, Set<int>)> days) {
    var protectedSum = 0, otherSum = 0, protectedHours = 0, otherHours = 0, n = 0;
    final perHour = List.filled(24, 0);
    for (final (counts, hours) in days) {
      n++;
      for (var h = 0; h < 24; h++) {
        if (hours.contains(h)) {
          protectedSum += counts[h];
          protectedHours++;
          perHour[h] += counts[h];
        } else if (h >= 7 && h < 23) {
          otherSum += counts[h];
          otherHours++;
        }
      }
    }
    int tenths(int sum, int count) => count == 0 ? 0 : (sum * 10 + count ~/ 2) ~/ count;
    var peak = 0;
    for (var h = 1; h < 24; h++) {
      if (perHour[h] > perHour[peak]) peak = h;
    }
    return InterruptionPeakResult(n, protectedHours, tenths(protectedSum, protectedHours), tenths(otherSum, otherHours), peak);
  }

  /// Merchant key shared with payment drafts: lower-case, VPA domain removed, first word of 2+ characters.
  static String? merchantKey(String? merchant) {
    if (merchant == null || merchant.trim().isEmpty) return null;
    final base = merchant.toLowerCase().split('@').first.replaceAll(RegExp('[^a-z0-9 ]'), ' ').trim();
    return base.split(RegExp(r'\s+')).where((w) => w.length >= 2).firstOrNull;
  }
}
