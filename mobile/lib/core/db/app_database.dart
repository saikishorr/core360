import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

/// Every synchronisable record, stored as JSON alongside indexed columns for filtering, sorting and search.
/// This mirrors the server's generic entity pipeline and keeps the schema stable as entities evolve.
@TableIndex(
  name: 'idx_records_type_sort',
  columns: {#entityType, #isDeleted, #sortKey},
)
@TableIndex(name: 'idx_records_dirty', columns: {#dirty})
@TableIndex(name: 'idx_records_type_parent', columns: {#entityType, #parentId})
class Records extends Table {
  TextColumn get entityType => text()();

  TextColumn get id => text()();

  /// Full record as JSON (camelCase, server format).
  TextColumn get data => text()();

  /// Last version acknowledged by the server; 0 = never synchronised.
  IntColumn get version => integer().withDefault(const Constant(0))();

  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();

  /// True while local changes are waiting in the outbox.
  BoolColumn get dirty => boolean().withDefault(const Constant(false))();

  /// Sortable string derived from the type's sort field (ISO dates sort lexicographically).
  TextColumn get sortKey => text().nullable()();

  /// Lower-cased concatenation of searchable text.
  TextColumn get searchText => text().withDefault(const Constant(''))();

  /// Optional parent/foreign id used for fast child lookups (e.g. taskId, accountId, goalId).
  TextColumn get parentId => text().nullable()();

  IntColumn get updatedAtMs => integer()();

  @override
  Set<Column> get primaryKey => {entityType, id};
}

enum OutboxStatus { pending, rejected, conflict }

/// Pending offline mutations, pushed in order of [seq]. Every save looks for a pending change of the same record.
@TableIndex(name: 'idx_outbox_entity', columns: {#entityType, #entityId})
class Outbox extends Table {
  IntColumn get seq => integer().autoIncrement()();

  TextColumn get mutationId => text()();

  TextColumn get entityType => text()();

  TextColumn get entityId => text()();

  /// "upsert" or "delete"
  TextColumn get operation => text()();

  IntColumn get baseVersion => integer().nullable()();

  TextColumn get payload => text().nullable()();

  IntColumn get createdAtMs => integer()();

  /// Times this change was sent. Above 0 the server may have it, even if no answer arrived.
  IntColumn get attempts => integer().withDefault(const Constant(0))();

  TextColumn get status => textEnum<OutboxStatus>().withDefault(
    Constant(OutboxStatus.pending.name),
  )();

  TextColumn get lastError => text().nullable()();

  /// Server copy returned with a conflict, for side-by-side resolution.
  TextColumn get serverPayload => text().nullable()();

  IntColumn get serverVersion => integer().nullable()();
}

/// Small key/value store: sync cursor, dashboard layout, search history, settings.
class KeyValues extends Table {
  TextColumn get key => text()();

  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Device-only media history. No metadata or paths; never registered as entities.
class MediaDays extends Table {
  TextColumn get day => text()();
  TextColumn get kind => text()();
  TextColumn get mediaId => text()();
  IntColumn get milliseconds => integer()();
  @override
  Set<Column> get primaryKey => {day, kind, mediaId};
}

@DriftDatabase(tables: [Records, Outbox, KeyValues, MediaDays])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  /// Opens the on-device database encrypted with SQLite3MultipleCiphers using [hexKey].
  factory AppDatabase.encrypted(String hexKey) => AppDatabase(
    driftDatabase(
      name: 'core360',
      native: DriftNativeOptions(
        // Widgets and WorkManager can write while the foreground UI is alive.
        shareAcrossIsolates: true,
        setup: (db) {
          db.execute("PRAGMA hexkey = '$hexKey';");
          db.execute('PRAGMA foreign_keys = ON;');
          db.execute('PRAGMA busy_timeout = 10000;');
        },
      ),
    ),
  );

  @override
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      // v2 (home fitness): child lookups by parent (routine steps, meal-plan days/slots/items). Additive – no data is touched.
      if (from < 2) await _addIndex(idxRecordsTypeParent);
      // v3: fitnessGoal is optional in profile JSON. Missing means the user must choose.
      // No backfill guesses a goal or bypasses LocalStore/outbox versioning.
      if (from < 3) await setValue('fitness.goalSchema', '3');
      if (from < 4) await m.createTable(mediaDays);
      // v5: saving got slower with every unsent change. Additive – no data is touched.
      if (from < 5) await _addIndex(idxOutboxEntity);
    },
    beforeOpen: (details) async {
      // Fails fast if the key is wrong (encrypted file cannot be read).
      await customSelect('SELECT count(*) FROM sqlite_master').get();
    },
  );

  /// Can run again, in case the app was stopped in the middle of an update.
  Future<void> _addIndex(Index index) => customStatement(
    index.createStatementsByDialect[SqlDialect.sqlite]!.replaceFirst(
      'CREATE INDEX',
      'CREATE INDEX IF NOT EXISTS',
    ),
  );

  Future<String?> getValue(String key) async => (await (select(
    keyValues,
  )..where((t) => t.key.equals(key))).getSingleOrNull())?.value;

  Future<void> setValue(String key, String value) => into(
    keyValues,
  ).insertOnConflictUpdate(KeyValuesCompanion.insert(key: key, value: value));

  Future<void> removeValue(String key) =>
      (delete(keyValues)..where((t) => t.key.equals(key))).go();

  /// Wipes all local data (sign-out / account deletion).
  Future<void> wipe() => transaction(() async {
    await delete(records).go();
    await delete(outbox).go();
    await delete(keyValues).go();
    await delete(mediaDays).go();
  });
}
