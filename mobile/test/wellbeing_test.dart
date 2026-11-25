import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/calculators.dart';
import 'package:core360/core/domain/wellbeing.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/notifications/notification_planner.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/shiftwork/wellbeing_widgets.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shared vectors with backend/tests/Core360.UnitTests (WeightTrendTests).
void main() {
  setUpAll(() => AppTime.init());

  final start = DateTime(2026, 3, 1);
  List<(DateTime, double)> readings() => [
        (start, 80.0),
        (start.add(const Duration(days: 7)), 79.6),
        (start.add(const Duration(days: 14)), 79.1),
        (start.add(const Duration(days: 21)), 78.9),
        (start.add(const Duration(days: 27)), 78.5),
      ];

  test('weight trend: 4-week rate and projected date', () {
    final r = WeightTrend.compute(readings(), start.add(const Duration(days: 27)), 75)!;
    expect(r.current, 78.5);
    expect(r.ratePerWeek, -0.38);
    expect(r.spanDays, 27);
    expect(r.reached, isFalse);
    expect(r.projectedDate, DateTime(2026, 6, 1));
  });

  test('weight trend: moving away, reached, too few readings', () {
    final today = start.add(const Duration(days: 27));
    expect(WeightTrend.compute(readings(), today, 85)!.projectedDate, isNull);
    expect(WeightTrend.compute(readings(), today, 79)!.reached, isTrue);
    expect(WeightTrend.compute([(start, 80), (start.add(const Duration(days: 3)), 79)], start.add(const Duration(days: 3)), 75), isNull);
  });

  test('sleep record is dated on the wake-up day and keeps its source', () {
    final r = SleepLog.record(DateTime.utc(2026, 3, 10, 18), DateTime.utc(2026, 3, 11, 1, 30), 'routine');
    expect(r['date'], '2026-03-11'); // 07:00 IST
    expect(r['value'], 450);
    expect(r['source'], 'routine');
    expect(r.containsKey('interruptions'), isFalse);
  });

  test('energy prompts are off by default and follow the shift when enabled', () {
    final (s, e) = ShiftCalc.interval(DateTime(2030, 1, 10), '21:00:00', '05:00:00');
    final shift = {'id': 'sh', 'status': 'scheduled', 'startUtc': AppTime.isoUtc(s), 'endUtc': AppTime.isoUtc(e)};
    final now = s.subtract(const Duration(hours: 3));
    final off = planNotifications({EntityType.workShift: [shift]}, const NotificationPrefs(), now);
    expect(off.where((n) => n.category == NotifyCategory.energy), isEmpty);

    final on = planNotifications({EntityType.workShift: [shift]}, const NotificationPrefs(enabledOptIn: {NotifyCategory.energy}), now)
        .where((n) => n.category == NotifyCategory.energy)
        .toList();
    expect(on, hasLength(3));
    expect(on.first.route, '/checkin?ctx=shiftStart&shift=sh');
    expect(on.last.whenUtc.isAtSameMomentAs(e.subtract(const Duration(minutes: 10))), isTrue);

    // Quiet hours 00:00–06:00 push the mid-shift (01:05) prompt to 06:00 local.
    final quiet = planNotifications({EntityType.workShift: [shift]}, const NotificationPrefs(enabledOptIn: {NotifyCategory.energy}, quietStartMinutes: 0, quietEndMinutes: 360), now);
    final mid = quiet.firstWhere((n) => n.key == 'energy-mid-sh');
    expect(AppTime.local(mid.whenUtc).hour, 6);
  });

  test('prefs round-trip keeps opt-in categories', () {
    const p = NotificationPrefs(enabledOptIn: {NotifyCategory.energy});
    final back = NotificationPrefs.fromJson(p.toJson());
    expect(back.isEnabled(NotifyCategory.energy), isTrue);
    expect(back.isEnabled(NotifyCategory.closeOut), isFalse);
    expect(back.isEnabled(NotifyCategory.shift), isTrue);
  });

  test('energy check-in is stored offline and queued for sync', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final store = LocalStore(db);
    final saved = await saveEnergyCheckIn(store, 4, context: 'shiftEnd', shiftId: 'sh');
    expect((await store.all(EntityType.energyCheckIn)).single['level'], 4);
    final outbox = await db.select(db.outbox).get();
    expect(outbox.single.entityType, 'EnergyCheckIn');
    expect(outbox.single.entityId, saved['id']);
    await db.close();
  });
}
