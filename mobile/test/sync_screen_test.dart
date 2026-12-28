import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/sync/sync_engine.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/settings/settings_screens.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() => AppTime.init());

  testWidgets('a rejected change can be tried again from the sync screen', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    final engine = SyncEngine(db: db, store: LocalStore(db), api: null, onStatus: (_) {});
    const data = '{"id":"t1","title":"Task","goalId":"g1"}';
    await db.into(db.records).insert(RecordsCompanion.insert(entityType: 'TaskItem', id: 't1', data: data, updatedAtMs: 0));
    await db
        .into(db.outbox)
        .insert(
          OutboxCompanion.insert(
            mutationId: 'm1',
            entityType: 'TaskItem',
            entityId: 't1',
            operation: 'upsert',
            payload: const Value(data),
            createdAtMs: 0,
            status: const Value(OutboxStatus.rejected),
            lastError: const Value('Referenced record does not exist.'),
          ),
        );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db), syncEngineProvider.overrideWithValue(engine)],
        child: MaterialApp(theme: AppTheme.light(), home: const SyncScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Rejected: TaskItem'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Rejected: TaskItem'), findsNothing);
    expect(find.text('Pending changes (1)'), findsOneWidget);
    final item = (await db.select(db.outbox).get()).single;
    expect((item.status, item.lastError), (OutboxStatus.pending, null));
    expect(item.mutationId, isNot('m1'));

    engine.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  });
}
