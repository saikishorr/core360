import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:drift/drift.dart' show BooleanExpressionOperators;

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import 'encrypted_backup.dart';

final class RestoreReport {
  RestoreReport(this.added, this.skipped, this.unknownTypes, [this.verified = 0]);

  final int added;
  final int skipped;
  final Set<String> unknownTypes;

  /// Added records that were read back from this device with the content of the backup.
  final int verified;
}

/// What a restore would do, before anything is written.
final class RestorePreview {
  const RestorePreview({required this.missing, required this.deleted, required this.same, required this.different, required this.unknownTypes, this.invalid = 0});

  /// Records that are not on this device, by type.
  final Map<EntityType, int> missing;

  /// Records that were deleted on this device after the backup.
  final int deleted;
  final int same;

  /// Records that were changed since; this device keeps its version.
  final int different;
  final Set<String> unknownTypes;

  /// Records with an id that Core360 never makes, e.g. in a file changed by hand. They are left out, because the server would refuse them.
  final int invalid;

  int get missingCount => missing.values.fold(0, (a, b) => a + b);
}

/// The last backup made on this device, shown in the settings.
typedef LastBackup = ({DateTime atUtc, int records, int files});

/// Device-side backup: every local record in an encrypted file or as readable JSON, and restore from both (or from a server export).
abstract final class BackupService {
  static const format = 'core360-export';
  static const _lastKey = 'backup.last';

  static Future<String> exportJson(LocalStore store) async {
    final data = <String, List<Json>>{};
    for (final type in EntityType.values) {
      final rows = await store.all(type);
      if (rows.isNotEmpty) data[type.typeName] = rows;
    }
    return const JsonEncoder.withIndent('  ').convert({'format': format, 'formatVersion': 1, 'source': 'device', 'exportedAtUtc': AppTime.isoUtc(AppTime.nowUtc()), 'data': data});
  }

  /// Writes every record (and [files]) into an encrypted file and proves that it can be read again.
  static Future<BackupInfo> exportEncrypted(LocalStore store, String path, String password, {List<BackupFileSource> files = const []}) async {
    final rows = await (store.db.select(store.db.records)..where((r) => r.isDeleted.equals(false))).get();
    final now = AppTime.nowUtc();
    final info = await EncryptedBackup.write(path, password, rows: [for (final r in rows) if (EntityType.fromName(r.entityType) != null) (r.entityType, r.id, r.data)], files: files, nowUtc: now);
    await store.db.setValue(_lastKey, jsonEncode({'atUtc': AppTime.isoUtc(now), 'records': info.records, 'files': info.files.length}));
    return info;
  }

  static Future<LastBackup?> last(LocalStore store) async {
    final raw = await store.db.getValue(_lastKey);
    if (raw == null) return null;
    final v = jsonDecode(raw) as Map;
    return (atUtc: DateTime.parse(v['atUtc'] as String), records: v['records'] as int, files: v['files'] as int);
  }

  /// Records of a readable backup or server export, by type name.
  static Map<String, List<Json>> parse(String json) {
    final Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException {
      throw const FormatException('This is not a Core360 backup file.');
    }
    if (decoded is! Map || decoded['format'] != format || decoded['data'] is! Map) throw const FormatException('This is not a Core360 backup file.');
    return {
      for (final MapEntry(:key, :value) in (decoded['data'] as Map).entries)
        if (value is List) '$key': [for (final r in value.whereType<Map>()) r.cast<String, dynamic>()],
    };
  }

  /// Records of an encrypted backup, by type name.
  static Map<String, List<Json>> decodeRows(List<BackupRow> rows) {
    final out = <String, List<Json>>{};
    for (final (type, id, data) in rows) {
      final record = jsonDecode(data);
      if (record is Map) (out[type] ??= []).add({...record.cast<String, dynamic>(), 'id': id});
    }
    return out;
  }

  static Future<RestorePreview> preview(LocalStore store, Map<String, List<Json>> data) async {
    final missing = <EntityType, int>{};
    var deleted = 0, same = 0, different = 0, invalid = 0;
    for (final type in EntityType.values) {
      final rows = data[type.typeName];
      if (rows == null || rows.isEmpty) continue;
      final here = {for (final r in await store.all(type)) r['id'] as String: r};
      final gone = await _deletedIds(store, type);
      for (final r in rows) {
        final mine = here[r['id']];
        if (mine != null) {
          _sameContent(mine, r) ? same++ : different++;
        } else if (gone.contains(r['id'])) {
          deleted++;
        } else if (isRecordId(r['id'])) {
          missing[type] = (missing[type] ?? 0) + 1;
        } else {
          invalid++;
        }
      }
    }
    return RestorePreview(missing: missing, deleted: deleted, same: same, different: different, unknownTypes: _unknown(data), invalid: invalid);
  }

  /// Restores records that do not exist yet (ids are preserved, existing records are never overwritten).
  /// Restored records are queued for sync; automation hooks are not re-run, so nothing is duplicated.
  static Future<RestoreReport> restore(LocalStore store, String json) => restoreRecords(store, parse(json));

  /// [includeDeleted] also brings back records that were deleted on this device. Either everything is written or nothing.
  static Future<RestoreReport> restoreRecords(LocalStore store, Map<String, List<Json>> data, {bool includeDeleted = true}) async {
    var added = 0, skipped = 0, verified = 0;
    await store.db.transaction(() async {
      // Registry order puts parents before children, which keeps foreign keys valid on the server.
      for (final type in EntityType.values) {
        final rows = data[type.typeName];
        if (rows == null || rows.isEmpty) continue;
        final gone = await _deletedIds(store, type);
        final seen = {for (final r in await store.all(type)) r['id'] as String, if (!includeDeleted) ...gone};
        final fresh = <Json>[], again = <Json>[];
        for (final record in rows) {
          final id = record['id'];
          if (id is! String || !isRecordId(id) || !seen.add(id)) {
            skipped++;
          } else {
            // A deployment takes its environment kind from another record, which only save() looks up.
            (gone.contains(id) || type == EntityType.deployment ? again : fresh).add(record);
          }
        }
        if (fresh.isNotEmpty) await store.addAll(type, fresh);
        for (final record in again) {
          await store.save(type, {...record}..remove('version')..remove('userId'), runHooks: false);
        }
        if (fresh.isEmpty && again.isEmpty) continue;
        final now = {for (final r in await store.all(type)) r['id'] as String: r};
        for (final record in fresh.followedBy(again)) {
          final stored = now[record['id']];
          if (stored == null) throw StateError('A restored record could not be read back. Nothing was changed.');
          added++;
          if (_sameContent(stored, record)) verified++;
        }
      }
    });
    return RestoreReport(added, skipped, _unknown(data), verified);
  }

  static Set<String> _unknown(Map<String, List<Json>> data) => {for (final key in data.keys) if (EntityType.fromName(key) == null) key};

  static Future<Set<String>> _deletedIds(LocalStore store, EntityType type) async {
    final r = store.db.records;
    final rows = await (store.db.selectOnly(r)..addColumns([r.id])..where(r.entityType.equals(type.typeName) & r.isDeleted.equals(true))).get();
    return {for (final row in rows) row.read(r.id)!};
  }

  static const _serverFields = {'version', 'userId', 'isDeleted', 'deletedAtUtc', 'createdAtUtc', 'updatedAtUtc'};

  /// Compares what the user entered; fields without a value count as missing.
  static bool _sameContent(Json a, Json b) => const DeepCollectionEquality().equals(_content(a), _content(b));

  static Json _content(Json r) => {for (final MapEntry(:key, :value) in r.entries) if (value != null && !_serverFields.contains(key)) key: value};
}
