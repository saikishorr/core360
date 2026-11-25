import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/db_docs.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/devdesk/db_screens.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _ddl = '''
-- PostgreSQL
CREATE TABLE IF NOT EXISTS public.users (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  email varchar(254) NOT NULL UNIQUE,
  "display name" text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  CHECK (email <> '')
);
/* MySQL */
CREATE TABLE `bookings` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `user_id` CHAR(36) NOT NULL,
  `amount` DECIMAL(10,2) DEFAULT '0.00',
  PRIMARY KEY (`id`),
  KEY `ix_user` (`user_id`),
  CONSTRAINT `fk_user` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`)
);
CREATE TABLE [dbo].[audit] ([id] INT NOT NULL, [booking_id] BIGINT REFERENCES bookings(id), [note] NVARCHAR(MAX), UNIQUE ([note]));
CREATE TABLE seats (show_id int, seat text, PRIMARY KEY (show_id, seat), FOREIGN KEY (show_id) REFERENCES shows(id));
''';

void main() {
  setUpAll(() => AppTime.init());

  test('parses CREATE TABLE across dialects', () {
    final t = parseCreateTables(_ddl);
    expect(t.map((x) => '${x.schema}.${x.name}'), ['public.users', 'null.bookings', 'dbo.audit', 'null.seats']);
    expect(t[0].columns.map((c) => '$c'), [
      'id uuid PK NN =gen_random_uuid()',
      'email varchar(254) NN UQ',
      'display name text',
      'created_at timestamp with time zone NN =now()',
    ]);
    expect(t[1].columns.map((c) => '$c'), ['id BIGINT UNSIGNED PK NN', 'user_id CHAR(36) NN →users.id', "amount DECIMAL(10,2) ='0.00'"]);
    expect(t[2].columns.map((c) => '$c'), ['id INT NN', 'booking_id BIGINT →bookings.id', 'note NVARCHAR(MAX) UQ']);
    expect(t[3].columns.map((c) => '$c'), ['show_id int PK NN →shows.id', 'seat text PK NN']);
    expect(parseCreateTables('SELECT 1; DROP TABLE x;'), isEmpty);
  });

  group('device', () {
    late AppDatabase db;
    late LocalStore store;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = LocalStore(db);
    });
    tearDown(() => db.close());

    test('import links references, skips documented tables, exports Markdown', () async {
      final d = await store.save(EntityType.databaseInstance, {'name': 'cinebook', 'engine': 'postgreSql', 'engineVersion': '17', 'environmentKind': 'production'});
      final report = await importSchema(store, d['id'] as String, _ddl);
      expect((report.tables, report.columns, report.skippedTables.length), (4, 12, 0));
      expect(report.unresolvedReferences, ['seats.show_id → shows']);
      final again = await importSchema(store, d['id'] as String, _ddl);
      expect((again.tables, again.skippedTables.length), (0, 4));

      final tables = await store.all(EntityType.dbTable);
      final columns = await store.all(EntityType.dbColumn);
      final users = tables.singleWhere((t) => t['name'] == 'users');
      expect(columns.singleWhere((c) => c['name'] == 'user_id')['referencesTableId'], users['id']);
      final md = schemaMarkdown(d, tables, columns);
      expect(md, startsWith('# cinebook\n\nPostgreSQL 17 · production\n'));
      expect(md, contains('## public.users'));
      expect(md, contains('| user_id | CHAR(36) | no | FK |  | users.id |  |'));
      expect(md, contains('| id | uuid | no | PK | gen_random_uuid() |  |  |'));
    });

    test('days since the last successful backup', () {
      final now = DateTime.utc(2026, 3, 10, 6);
      expect(daysSinceBackup(const [], now), isNull);
      expect(
          daysSinceBackup([
            {'kind': 'backup', 'status': 'failed', 'occurredAtUtc': '2026-03-09T20:00:00Z'},
            {'kind': 'backup', 'status': 'succeeded', 'occurredAtUtc': '2026-03-07T20:00:00Z'},
            {'kind': 'migration', 'status': 'succeeded', 'occurredAtUtc': '2026-03-10T01:00:00Z'},
          ], now),
          2);
    });

    testWidgets('database screen shows the schema with relationships and backup status', (tester) async {
      final d = await tester.runAsync(() => store.save(EntityType.databaseInstance, {'name': 'cinebook', 'engine': 'postgreSql'}));
      await tester.runAsync(() => importSchema(store, d!['id'] as String, _ddl));
      await tester.pumpWidget(ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
        child: MaterialApp(theme: AppTheme.light(), home: DatabaseScreen(id: d!['id'] as String)),
      ));
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(find.text('Tables · 4'), findsOneWidget);
      expect(find.text('public.users'), findsOneWidget);
      expect(find.textContaining('referenced by bookings'), findsOneWidget);
      await tester.tap(find.text('Changes & backups'));
      await tester.pumpAndSettle();
      expect(find.text('No backup recorded for this database.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
    });
  });
}
