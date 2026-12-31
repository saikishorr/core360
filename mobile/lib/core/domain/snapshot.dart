import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/app_database.dart';
import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../providers.dart';
import '../utils/json.dart';

/// Immutable view over all local records, used by dashboards, reports and the intelligence engine.
final class DataSnapshot {
  DataSnapshot(this._data);

  final Map<EntityType, List<Json>> _data;

  List<Json> operator [](EntityType t) => _data[t] ?? const [];

  Json? byId(EntityType t, String? id) => id == null ? null : this[t].where((r) => r['id'] == id).firstOrNull;

  Map<String, Json> index(EntityType t) => {for (final r in this[t]) r.id: r};

  Map<EntityType, List<Json>> get raw => _data;
}

/// Above this number the records are decoded beside the UI, which would otherwise stand still for a moment after every change.
const _decodeApartAbove = 1500;

/// Reads every record that is not deleted.
Future<DataSnapshot> loadSnapshot(AppDatabase db) async {
  final (type, data) = (db.records.entityType, db.records.data);
  final rows = await (db.selectOnly(db.records)
        ..addColumns([type, data])
        ..where(db.records.isDeleted.equals(false)))
      .map((r) => (r.read(type)!, r.read(data)!))
      .get();
  return DataSnapshot(rows.length > _decodeApartAbove ? await Isolate.run(() => _decodeRows(rows)) : _decodeRows(rows));
}

Map<EntityType, List<Json>> _decodeRows(List<(String, String)> rows) {
  final map = <EntityType, List<Json>>{};
  for (final (name, data) in rows) {
    final type = EntityType.fromName(name);
    if (type != null) (map[type] ??= []).add(jsonDecode(data) as Json);
  }
  return map;
}

/// Emits a fresh snapshot whenever any record changes (debounced).
final snapshotProvider = StreamProvider<DataSnapshot>((ref) {
  final db = ref.watch(databaseProvider);
  final controller = StreamController<DataSnapshot>();
  Timer? debounce;

  Future<void> load() async {
    final snapshot = await loadSnapshot(db);
    if (!controller.isClosed) controller.add(snapshot);
  }

  final sub = db.tableUpdates(TableUpdateQuery.onTable(db.records)).listen((_) {
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 250), load);
  });
  unawaited(load());
  ref.onDispose(() {
    debounce?.cancel();
    sub.cancel();
    controller.close();
  });
  return controller.stream;
});
