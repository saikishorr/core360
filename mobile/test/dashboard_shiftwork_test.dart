import 'package:core360/core/domain/drafts.dart';
import 'package:core360/core/domain/shiftwork_summary.dart';
import 'package:core360/core/domain/signals_model.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/home_widgets/home_widget_sync.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() => AppTime.init());
  final now = DateTime.utc(2026, 3, 11, 4); // 09:30 IST

  test('with every feature off the cards and widget lines stay hidden', () {
    final sw = ShiftWorkSummary(DataSnapshot({}), now);
    expect(sw.lastSleep, isNull);
    expect(sw.phoneFreeMinutes, isNull);
    expect(sw.energyLast7, isNull);
    expect(sw.foodBudget, isNull);
    expect(sw.pendingDrafts, isEmpty);
    final lines = HomeWidgetSummary.compute(DataSnapshot({}), DateTime(2026, 3, 11), now: AppTime.local(now));
    expect(lines['signals_line'], '');
    expect(lines['drafts_line'], '');
  });

  test('signals, energy, food budget and drafts feed the cards and widget lines', () {
    int ms(DateTime d) => d.millisecondsSinceEpoch;
    final s = DataSnapshot({
      EntityType.signalDay: [
        SignalModel.record({
          'date': '2026-03-11',
          'longestFreeMinutes': 333,
          'longestFreeStartMs': ms(DateTime.utc(2026, 3, 10, 19, 42)),
          'longestFreeEndMs': ms(DateTime.utc(2026, 3, 11, 1, 15)),
          'sleepStartMs': ms(DateTime.utc(2026, 3, 10, 19, 42)),
          'sleepEndMs': ms(DateTime.utc(2026, 3, 11, 1, 15)),
        }),
      ],
      EntityType.energyCheckIn: [
        {'id': 'e', 'atUtc': '2026-03-10T10:00:00Z', 'level': 3},
      ],
      EntityType.financialCategory: [
        {'id': 'food', 'name': 'Food & Dining', 'kind': 'expense'},
      ],
      EntityType.budget: [
        {'id': 'b', 'name': 'Food', 'categoryId': 'food', 'limitMinor': 800000, 'isActive': true},
      ],
      EntityType.transaction: [
        {'id': 't', 'transactionType': 'expense', 'amountMinor': 200000, 'categoryId': 'food', 'accountId': 'a', 'occurredAtUtc': '2026-03-05T06:00:00Z', 'status': 'cleared'},
      ],
      EntityType.transactionDraft: [
        Drafts.fromNative({'key': 'k', 'amountMinor': 45000, 'direction': 'debit', 'merchant': 'Swiggy', 'kind': 'FOOD_DELIVERY', 'atMs': ms(now), 'sourceApp': 'x'}),
      ],
    });
    final sw = ShiftWorkSummary(s, now);
    expect(sw.lastSleep!.estimated, isTrue);
    expect(sw.lastSleep!.minutes, 333);
    expect(sw.phoneFreeLine, 'Phone-free 5h 33m (01:12–06:45)');
    expect(sw.energyLast7!.whereType<double>(), [3.0]);
    expect(sw.foodBudget!.used, 0.25);
    expect(sw.draftsLine, '1 payment to confirm · ₹450.00');

    final lines = HomeWidgetSummary.compute(s, DateTime(2026, 3, 11), now: AppTime.local(now));
    expect(lines['signals_line'], sw.phoneFreeLine);
    expect(lines['drafts_line'], sw.draftsLine);

    // A confirmed sleep entry replaces the estimate.
    final confirmed = DataSnapshot({
      ...s.raw,
      EntityType.healthRecord: [
        {'id': 'h', 'date': '2026-03-11', 'metric': 'sleep', 'value': 400, 'startUtc': '2026-03-10T19:00:00Z', 'endUtc': '2026-03-11T01:40:00Z', 'interruptions': 2, 'updatedAtUtc': '2026-03-11T03:00:00Z'},
      ],
    });
    final c = ShiftWorkSummary(confirmed, now).lastSleep!;
    expect((c.estimated, c.minutes, c.interruptions), (false, 400, 2));
  });
}
