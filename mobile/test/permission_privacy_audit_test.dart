import 'dart:convert';

import 'package:core360/core/backup/backup_service.dart';
import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/platform/signals.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/signals/signals_screens.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _PermissionFixture extends SignalsNotifier {
  @override
  SignalsState build() => const SignalsState(supported: true);

  @override
  Future<void> refreshStatus() async {}

  void permissions(Map<String, Object?> value) {
    state = state.copyWith(status: value);
  }
}

// Characterization tests for the audit, including current privacy limitations.
// Assertions describing findings must change when the corresponding fix lands.
void main() {
  setUpAll(AppTime.init);
  late AppDatabase db;
  late LocalStore store;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  // Mocked UI state only: Android settings and platform revocation need a device.
  for (final kind in SignalKind.values) {
    testWidgets('${kind.name}: activation follows missing, restored and revoked access', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final fixture = _PermissionFixture();
      await tester.pumpWidget(ProviderScope(
        overrides: [signalsProvider.overrideWith(() => fixture)],
        child: MaterialApp(home: SignalExplainScreen(kind: kind)),
      ));
      final turnOn = find.widgetWithText(FilledButton, 'Turn on');
      expect(tester.widget<FilledButton>(turnOn).onPressed, isNull);
      fixture.permissions({
        'usageAccess': true,
        'activityRecognition': true,
        'stepSensor': true,
        'fineLocation': true,
        'backgroundLocation': true,
        'notificationAccess': true,
      });
      await tester.pump();
      expect(tester.widget<FilledButton>(turnOn).onPressed, isNotNull);
      fixture.permissions({});
      await tester.pump();
      expect(tester.widget<FilledButton>(turnOn).onPressed, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  test('AUD-01: sync off currently leaves an already queued signal upload', () async {
    await store.save(EntityType.signalDay, {'id': 'synthetic-day', 'date': '2026-11-25', 'unlockCount': 7});
    expect(await db.select(db.outbox).get(), isEmpty);
    await store.setDeviceOnly(EntityType.signalDay, false);
    await store.setDeviceOnly(EntityType.signalDay, true);
    expect((await db.select(db.outbox).get()).single.entityType, 'SignalDay');
  });

  test('AUD-02: device backup includes signals and drafts with sync off', () async {
    await store.save(EntityType.signalDay, {'id': 'synthetic-day', 'date': '2026-11-25', 'unlockCount': 7});
    await store.save(EntityType.transactionDraft, {'id': 'synthetic-draft', 'merchant': 'QA Merchant', 'amountMinor': 12300});
    expect(await db.select(db.outbox).get(), isEmpty);
    final backup = jsonDecode(await BackupService.exportJson(store)) as Map;
    final data = backup['data'] as Map;
    expect((data['SignalDay'] as List).single['unlockCount'], 7);
    expect((data['TransactionDraft'] as List).single['merchant'], 'QA Merchant');
  });

  test('AUD-03: device-only collection does not prevent unrelated task writes', () async {
    await store.save(EntityType.signalDay, {'id': 'synthetic-day', 'date': '2026-11-25'});
    final task = await store.save(EntityType.taskItem, {'title': 'QA manual task', 'status': 'todo'});
    expect((await store.get(EntityType.taskItem, task['id'] as String))!['title'], 'QA manual task');
    expect((await db.select(db.outbox).get()).map((o) => o.entityType), ['TaskItem']);
  });
}
