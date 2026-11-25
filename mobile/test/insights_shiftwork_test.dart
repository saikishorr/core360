import 'package:core360/core/domain/insight_math.dart';
import 'package:core360/core/domain/insights.dart';
import 'package:core360/core/domain/shift_insights.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shared vectors with backend/tests/Core360.UnitTests/InsightMathTests.cs, then rule scenarios.
void main() {
  setUpAll(() => AppTime.init());

  test('energy groups are averaged in tenths rounded half up', () {
    final c = InsightMath.compareEnergy([(true, 2), (true, 3), (true, 2), (false, 4), (false, 4), (false, 3), (false, 5)]);
    expect((c.conditionAvgTenths, c.conditionCount, c.otherAvgTenths, c.otherCount), (23, 3, 40, 4));
    expect(c.fires, isTrue);
    expect(InsightMath.avgTenths([1, 2]), 15);
    expect(InsightMath.compareEnergy([(true, 1), (true, 1), (false, 5), (false, 5), (false, 5)]).fires, isFalse);
  });

  test('food pace projects month-end spending', () {
    final r = InsightMath.foodPace(600000, 1000000, 12, 30);
    expect((r.projectedMinor, r.willExceed, r.daysLeft, r.remainingPerDayMinor), (1500000, true, 19, 21052));
    expect(InsightMath.foodPace(300000, 1000000, 15, 30).willExceed, isFalse);
  });

  test('recurring monthly payments become subscription candidates', () {
    final c = InsightMath.recurringPayments([
      ('netflix', DateTime(2026, 1, 5), 64900), ('netflix', DateTime(2026, 2, 5), 64900), ('netflix', DateTime(2026, 3, 5), 64900),
      ('swiggy', DateTime(2026, 3, 1), 30000), ('swiggy', DateTime(2026, 3, 4), 30000), ('swiggy', DateTime(2026, 3, 14), 30000),
      ('jio', DateTime(2025, 12, 1), 29900), ('jio', DateTime(2026, 1, 1), 29900), ('jio', DateTime(2026, 1, 31), 31900),
    ]);
    expect(c, hasLength(1));
    expect((c.single.merchantKey, c.single.amountMinor, c.single.occurrences, c.single.nextDate), ('netflix', 64900, 3, DateTime(2026, 4, 5)));
  });

  test('sleep drift and interruption peaks', () {
    DateTime t(int d, int h, [int m = 0]) => DateTime.utc(2026, 3, d, h, m);
    final drift = InsightMath.sleepDrift([
      (t(1, 23), t(2, 7), t(2, 0, 30), t(2, 7, 45)),
      (t(2, 23), t(3, 7), t(3, 0), t(3, 7, 30)),
      (t(3, 23), t(4, 7), t(4, 1, 10), t(4, 8)),
      (t(4, 23), t(5, 7), t(4, 23, 30), t(5, 7, 15)),
    ]);
    expect((drift.pairs, drift.avgStartDeltaMinutes, drift.avgWakeDeltaMinutes), (4, 77, 37));
    expect(drift.fires, isTrue);

    List<int> day() {
      final c = List.filled(24, 0);
      for (var h = 7; h < 23; h++) {
        c[h] = 2;
      }
      c[14] = 8;
      c[15] = 6;
      c[0] = 1;
      c[1] = 1;
      return c;
    }

    final p = InsightMath.interruptionPeaks([for (var i = 0; i < 3; i++) (day(), {14, 15, 0, 1})]);
    expect((p.days, p.protectedHours, p.protectedAvgTenths, p.otherAvgTenths, p.peakHour), (3, 12, 40, 20, 14));
    expect(p.fires, isTrue);
    expect(InsightMath.merchantKey('Swiggy@ICICI'), 'swiggy');
    expect(InsightMath.merchantKey('acme.payroll@hdfcbank'), 'acme');
  });

  group('rules', () {
    final now = DateTime.utc(2026, 3, 20, 6); // 11:30 IST
    String iso(DateTime d) => AppTime.isoDate(d);
    DateTime day(int n) => DateTime(2026, 3, 20).subtract(Duration(days: n));

    test('no new data → no shift-work insights (behaves as before)', () {
      expect(shiftWorkInsights(DataSnapshot({}), now), isEmpty);
    });

    test('short sleep followed by low energy fires with its data in the explanation', () {
      final sleep = [for (var i = 1; i <= 7; i++) {'id': 's$i', 'date': iso(day(i)), 'metric': 'sleep', 'value': i <= 3 ? 300 : 450, 'unit': 'min'}];
      final energy = [
        for (var i = 1; i <= 7; i++) {'id': 'e$i', 'atUtc': AppTime.isoUtc(AppTime.toUtc(DateTime(day(i).year, day(i).month, day(i).day, 15))), 'level': i <= 3 ? 2 : 4, 'context': 'manual'},
      ];
      final insights = shiftWorkInsights(DataSnapshot({EntityType.healthRecord: sleep, EntityType.energyCheckIn: energy}), now);
      final i = insights.singleWhere((x) => x.key.startsWith('energy-sleep'));
      expect(i.explanation, contains('2.0/5 (3 check-ins)'));
      expect(i.explanation, contains('4.0/5 (4 check-ins)'));
      expect(i.action?.type, EntityType.reminder);
    });

    test('food pace and subscription candidates fire; approval creates the suggested records only', () {
      final food = {'id': 'food', 'name': 'Food & Dining', 'kind': 'expense'};
      final txs = [
        {'id': 't1', 'transactionType': 'expense', 'amountMinor': 1000000, 'categoryId': 'food', 'accountId': 'a', 'occurredAtUtc': AppTime.isoUtc(DateTime.utc(2026, 3, 10, 6)), 'status': 'cleared'},
        for (final (i, m) in [(1, 12), (2, 11), (3, 13)].indexed)
          {'id': 'n$i', 'transactionType': 'expense', 'amountMinor': 64900, 'merchant': 'NETFLIX', 'accountId': 'a', 'occurredAtUtc': AppTime.isoUtc(DateTime.utc(2026, m.$1, m.$2, 6)), 'status': 'cleared'},
      ];
      final budget = {'id': 'b', 'name': 'Food', 'categoryId': 'food', 'limitMinor': 1500000, 'isActive': true, 'alertThresholdPercent': 95};
      final insights = shiftWorkInsights(DataSnapshot({EntityType.financialCategory: [food], EntityType.transaction: txs, EntityType.budget: [budget]}), now);
      final pace = insights.singleWhere((x) => x.key.startsWith('food-pace'));
      expect(pace.level, InsightLevel.warning);
      expect(pace.explanation, contains('in 20 days'));
      final sub = insights.singleWhere((x) => x.key == 'subscription-netflix');
      expect(sub.action!.type, EntityType.subscription);
      expect(sub.action!.record['amountMinor'], 64900);
      expect(sub.action!.record['nextRenewalDate'], '2026-04-13');

      // An existing subscription for the merchant suppresses the suggestion.
      final again = shiftWorkInsights(DataSnapshot({EntityType.transaction: txs, EntityType.subscription: [{'id': 'x', 'name': 'Netflix'}]}), now);
      expect(again.where((x) => x.key == 'subscription-netflix'), isEmpty);
    });

    test('flat weight with an active goal fires after 3 weeks', () {
      final weights = [for (final (i, n) in [21, 14, 7, 0].indexed) {'id': 'w$i', 'date': iso(day(n)), 'metric': 'weight', 'value': 80.0 + (i.isEven ? 0.1 : 0), 'unit': 'kg'}];
      final goal = {'id': 'g', 'title': 'Reach 72 kg', 'targetMetric': 'weight', 'targetValue': 72, 'status': 'inProgress'};
      final insights = computeInsights(DataSnapshot({EntityType.healthRecord: weights, EntityType.goal: [goal]}), now);
      expect(insights.where((x) => x.key.startsWith('weight-flat-g')), hasLength(1));
    });
  });
}
