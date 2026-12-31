import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/signals_model.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/domain/wellbeing.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/platform/signals.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/signals/signal_features.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() => AppTime.init());

  int ms(DateTime utc) => utc.millisecondsSinceEpoch;

  test('daily aggregate maps to a SignalDay record with a deterministic id', () {
    final r = SignalModel.record({
      'date': '2026-03-11',
      'approximate': false,
      'screenOnMinutes': 212,
      'unlockCount': 41,
      'longestFreeStartMs': ms(DateTime.utc(2026, 3, 10, 19, 42)),
      'longestFreeEndMs': ms(DateTime.utc(2026, 3, 11, 1, 15)),
      'longestFreeMinutes': 333,
      'sleepStartMs': ms(DateTime.utc(2026, 3, 10, 19, 42)),
      'sleepEndMs': ms(DateTime.utc(2026, 3, 11, 1, 15)),
      'notificationsByHour': List.filled(24, 1).join(','),
    });
    expect(r['id'], isNull, reason: 'the id depends on the account');
    expect(r['longestFreeStartUtc'], '2026-03-10T19:42:00.000Z');
    expect(r['sleepEstimateEndUtc'], '2026-03-11T01:15:00.000Z');
    expect(r['firstUnlockAfterFreeUtc'], isNull);
    expect(SignalModel.hourly(r)!.reduce((a, b) => a + b), 24);
    expect(SignalModel.changed(r, Map.of(r)), isFalse);
    expect(SignalModel.changed(r, {...r, 'unlockCount': 42}), isTrue);
    expect(SignalModel.record({'date': '2026-03-12', 'longestFreeMinutes': 0})['longestFreeMinutes'], isNull);
  });

  test('plan uses routine sleep blocks, falls back to 23:00-07:00, and includes study blocks and shifts', () {
    final today = DateTime(2026, 3, 11);
    final s = DataSnapshot({
      EntityType.calendarEvent: [
        {'id': 's', 'routineKind': 'sleep', 'startUtc': '2026-03-11T00:30:00Z', 'endUtc': '2026-03-11T07:30:00Z'},
        {'id': 'st', 'routineKind': 'study', 'startUtc': '2026-03-11T08:30:00Z', 'endUtc': '2026-03-11T09:30:00Z'},
        {'id': 'other', 'eventType': 'meeting', 'startUtc': '2026-03-11T10:00:00Z', 'endUtc': '2026-03-11T11:00:00Z'},
      ],
      EntityType.workShift: [
        {'id': 'w', 'status': 'scheduled', 'startUtc': '2026-03-10T15:30:00Z', 'endUtc': '2026-03-10T23:30:00Z'},
        {'id': 'c', 'status': 'cancelled', 'startUtc': '2026-03-09T15:30:00Z', 'endUtc': '2026-03-09T23:30:00Z'},
      ],
    });
    final p = SignalModel.plan(s, today);
    expect(p['sleep']!.where((w) => w[0] == ms(DateTime.utc(2026, 3, 11, 0, 30))), hasLength(1));
    // 11 days in the window, one of them covered by the routine block.
    expect(p['sleep'], hasLength(11));
    final fallback = p['sleep']!.firstWhere((w) => w[1] == ms(AppTime.toUtc(DateTime(2026, 3, 12, 7))));
    expect(fallback[0], ms(AppTime.toUtc(DateTime(2026, 3, 11, 23))));
    expect(p['study'], [[ms(DateTime.utc(2026, 3, 11, 8, 30)), ms(DateTime.utc(2026, 3, 11, 9, 30))]]);
    expect(p['shift'], hasLength(1));
  });

  test('sleep pre-fill prefers the signal estimate; study suggestion is split and capped', () {
    final now = DateTime.utc(2026, 3, 11, 4);
    final day = SignalModel.record({
      'date': '2026-03-11',
      'sleepStartMs': ms(DateTime.utc(2026, 3, 10, 18)),
      'sleepEndMs': ms(DateTime.utc(2026, 3, 11, 1, 30)),
      'studyAppDuringStudyMinutes': 150,
    });
    final s = DataSnapshot({
      EntityType.signalDay: [day],
      EntityType.calendarEvent: [
        {'id': 'a', 'routineKind': 'study', 'startUtc': '2026-03-11T08:30:00Z', 'endUtc': '2026-03-11T09:30:00Z'},
        {'id': 'b', 'routineKind': 'study', 'startUtc': '2026-03-11T12:30:00Z', 'endUtc': '2026-03-11T14:30:00Z'},
      ],
    });
    final p = SleepLog.prefill(s, now, fromSignals: SignalModel.sleepPrefill(s, now));
    expect(p.source, 'phoneSignals');
    expect(p.minutes, 450);
    expect(SignalModel.studySuggestion(s, s[EntityType.calendarEvent][0]), 50); // 150 × 60/180
    expect(SignalModel.studySuggestion(s, s[EntityType.calendarEvent][1]), 100);
    final capped = DataSnapshot({EntityType.signalDay: [{...day, 'studyAppDuringStudyMinutes': 500}], EntityType.calendarEvent: [s[EntityType.calendarEvent][0]]});
    expect(SignalModel.studySuggestion(capped, capped[EntityType.calendarEvent][0]), 60);
  });

  test('workplace geofence suggests actual times and overtime for an overnight shift', () {
    final shift = {'id': 'w', 'shiftDate': '2026-03-10', 'status': 'scheduled', 'startUtc': '2026-03-10T15:30:00Z', 'endUtc': '2026-03-10T23:30:00Z'};
    final s = DataSnapshot({
      EntityType.signalDay: [
        SignalModel.record({'date': '2026-03-10', 'workplaceArrivalMs': ms(DateTime.utc(2026, 3, 10, 15, 15))}),
        SignalModel.record({'date': '2026-03-11', 'workplaceDepartureMs': ms(DateTime.utc(2026, 3, 11, 0, 10))}),
      ],
    });
    final a = ShiftActuals.of(s, shift)!;
    expect(a.earlyMinutes, 15);
    expect(a.overtimeMinutes, 40);
    expect(ShiftActuals.of(DataSnapshot({}), shift), isNull);
  });

  test('signal settings default to everything off', () {
    const s = SignalSettings();
    expect(s.anyEnabled, isFalse);
    expect(s.syncToServer, isFalse);
    final back = SignalSettings.fromJson(s.copyWith(usage: true, distractionApps: {'a'}).toJson());
    expect(back.usage, isTrue);
    expect(back.distractionApps, {'a'});
    expect(back.paymentApps, SignalSettings.defaultPaymentApps);
  });

  group('device-only storage', () {
    late AppDatabase db;
    late LocalStore store;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = LocalStore(db);
    });
    tearDown(() => db.close());

    test('signal days are not queued for sync until the user opts in', () async {
      await store.save(EntityType.signalDay, SignalModel.record({'date': '2026-03-11', 'unlockCount': 3}));
      await store.save(EntityType.healthRecord, {'date': '2026-03-11', 'metric': 'water', 'value': 250, 'unit': 'ml'});
      var outbox = await db.select(db.outbox).get();
      expect(outbox.map((o) => o.entityType), ['HealthRecord']);

      await store.setDeviceOnly(EntityType.signalDay, false);
      outbox = await db.select(db.outbox).get();
      expect(outbox.map((o) => o.entityType).toSet(), {'HealthRecord', 'SignalDay'});

      // Deleting a never-synced device record leaves nothing behind.
      await store.setDeviceOnly(EntityType.signalDay, true);
      final day = await store.save(EntityType.signalDay, SignalModel.record({'date': '2026-03-12'}));
      await store.remove(EntityType.signalDay, day['id'] as String);
      expect(await store.get(EntityType.signalDay, day['id'] as String), isNull);
    });
  });
}
