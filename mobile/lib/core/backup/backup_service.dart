import 'dart:convert';

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';

final class RestoreReport {
  RestoreReport(this.added, this.skipped, this.unknownTypes);

  final int added;
  final int skipped;
  final Set<String> unknownTypes;
}

/// Device-side backup: every local record as one JSON document, and restore from it (or from a server export).
abstract final class BackupService {
  static const format = 'core360-export';

  static Future<String> exportJson(LocalStore store) async {
    final data = <String, List<Json>>{};
    for (final type in EntityType.values) {
      final rows = await store.all(type);
      if (rows.isNotEmpty) data[type.typeName] = rows;
    }
    return const JsonEncoder.withIndent('  ').convert({'format': format, 'formatVersion': 1, 'source': 'device', 'exportedAtUtc': AppTime.isoUtc(AppTime.nowUtc()), 'data': data});
  }

  /// Restores records that do not exist yet (ids are preserved, existing records are never overwritten).
  /// Restored records are queued for sync; automation hooks are not re-run, so nothing is duplicated.
  static Future<RestoreReport> restore(LocalStore store, String json) async {
    final decoded = jsonDecode(json);
    if (decoded is! Map || decoded['format'] != format || decoded['data'] is! Map) {
      throw const FormatException('This is not a Core360 backup file.');
    }
    final data = (decoded['data'] as Map).cast<String, dynamic>();
    var added = 0;
    var skipped = 0;
    final unknown = <String>{};
    // Registry order puts parents before children, which keeps foreign keys valid on the server.
    for (final type in EntityType.values) {
      final rows = data[type.typeName];
      if (rows is! List) continue;
      for (final raw in rows.whereType<Map>()) {
        final record = raw.cast<String, dynamic>();
        final id = record['id'];
        if (id is! String || await store.get(type, id) != null) {
          skipped++;
          continue;
        }
        record
          ..remove('version')
          ..remove('userId');
        await store.save(type, record, runHooks: false);
        added++;
      }
    }
    for (final key in data.keys) {
      if (EntityType.fromName(key) == null) unknown.add(key);
    }
    return RestoreReport(added, skipped, unknown);
  }
}
