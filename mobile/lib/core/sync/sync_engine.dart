import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';

import '../db/app_database.dart';
import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../domain/fitness_seed.dart';
import '../network/api_client.dart';

enum SyncPhase { idle, syncing, offline, error, disabled }

final class SyncStatus {
  const SyncStatus({this.phase = SyncPhase.idle, this.pending = 0, this.conflicts = 0, this.rejected = 0, this.lastSyncedAt, this.message});

  final SyncPhase phase;
  final int pending;
  final int conflicts;
  final int rejected;
  final DateTime? lastSyncedAt;
  final String? message;

  bool get needsAttention => conflicts > 0 || rejected > 0;

  SyncStatus copyWith({SyncPhase? phase, int? pending, int? conflicts, int? rejected, DateTime? lastSyncedAt, String? message}) => SyncStatus(
    phase: phase ?? this.phase,
    pending: pending ?? this.pending,
    conflicts: conflicts ?? this.conflicts,
    rejected: rejected ?? this.rejected,
    lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
    message: message,
  );
}

/// Offline-first synchronisation:
///  1. push the outbox in order, records before those that reference them (idempotent via mutation ids),
///  2. pull server changes after the stored cursor,
///  3. keep conflicts for explicit user resolution – nothing is silently overwritten.
/// Failures back off exponentially; local work is never blocked by the network.
class SyncEngine {
  SyncEngine({required this.db, required this.store, required this.api, required this.onStatus, this.afterPush});

  final AppDatabase db;
  final LocalStore store;
  final ApiClient? api;
  final void Function(SyncStatus) onStatus;

  /// Runs after a successful push (e.g. uploading document binaries whose records now exist on the server).
  final Future<void> Function()? afterPush;

  static const _cursorKey = 'sync.cursor';
  static const _typesKey = 'sync.types';
  static const _lastSyncKey = 'sync.lastAt';
  static const pushBatch = 100;

  /// Largest request in bytes, with room to spare below the server's 5 MB limit (SyncController.Push).
  static const pushBytes = 4 * 1024 * 1024;

  /// Id fields the server does not enforce as foreign keys. They must not affect the push order: a payment names its
  /// transaction by foreign key while that transaction names the payment as its source.
  static const looseLinks = {'calendarEventId', 'fromId', 'healthRecordId', 'linkedEntityId', 'routineItemId', 'routineShiftId', 'sourceId', 'toId', 'workShiftId'};

  SyncStatus _status = const SyncStatus();
  Future<void>? _running;
  Timer? _debounce;
  int _failures = 0;
  bool _disposed = false;
  DateTime? _nextAllowed;

  SyncStatus get status => _status;

  /// Debounced trigger after local edits.
  void schedule([Duration delay = const Duration(seconds: 2)]) {
    if (_disposed) return;
    _debounce?.cancel();
    _debounce = Timer(delay, () => sync());
  }

  Future<void> sync({bool force = false}) {
    if (_disposed) return Future.value();
    if (api == null) {
      _emit(_status.copyWith(phase: SyncPhase.disabled));
      return refreshCounts();
    }
    if (!force && _nextAllowed != null && DateTime.now().isBefore(_nextAllowed!)) return Future.value();
    return _running ??= _run().whenComplete(() => _running = null);
  }

  Future<void> _run() async {
    _emit(_status.copyWith(phase: SyncPhase.syncing));
    try {
      await _push();
      await afterPush?.call();
      await _pull();
      await FitnessSeed.upgradeIllustrations(store, await db.getValue('fitness.seedNamespace') ?? '');
      await FitnessSeed.addTimedRoutines(store);
      _failures = 0;
      _nextAllowed = null;
      final now = DateTime.now();
      await db.setValue(_lastSyncKey, now.toIso8601String());
      await refreshCounts(phase: SyncPhase.idle, lastSyncedAt: now);
    } on ApiException catch (e) {
      _failures++;
      _nextAllowed = DateTime.now().add(Duration(seconds: min(300, pow(2, _failures).toInt() * 5)));
      await refreshCounts(phase: e.isNetwork ? SyncPhase.offline : SyncPhase.error, message: e.message);
    }
  }

  Future<void> refreshCounts({SyncPhase? phase, DateTime? lastSyncedAt, String? message}) async {
    final rows = await db.select(db.outbox).get();
    final last = lastSyncedAt ?? _status.lastSyncedAt ?? DateTime.tryParse(await db.getValue(_lastSyncKey) ?? '');
    _emit(
      SyncStatus(
        phase: phase ?? (api == null ? SyncPhase.disabled : _status.phase),
        pending: rows.where((r) => r.status == OutboxStatus.pending).length,
        conflicts: rows.where((r) => r.status == OutboxStatus.conflict).length,
        rejected: rows.where((r) => r.status == OutboxStatus.rejected).length,
        lastSyncedAt: last,
        message: message,
      ),
    );
  }

  Future<void> _push() async {
    var maxBytes = pushBytes;
    while (true) {
      // One transaction, so a record deleted meanwhile is either left out of the batch or seen as sent (LocalStore.remove).
      final batch = await db.transaction(() async {
        final next = await _nextBatch(maxBytes);
        await (db.update(db.outbox)..where((o) => o.seq.isIn([for (final m in next) m.seq]))).write(OutboxCompanion.custom(attempts: db.outbox.attempts + const Constant(1)));
        return next;
      });
      if (batch.isEmpty) return;

      final Map response;
      try {
        response = await api!.post('/api/v1/sync/push', {
          'deviceId': 'mobile',
          'mutations': [
            for (final m in batch)
              {
                'mutationId': m.mutationId,
                'entityType': m.entityType,
                'entityId': m.entityId,
                'operation': m.operation,
                'baseVersion': m.baseVersion,
                'payload': m.payload == null ? null : jsonDecode(m.payload!),
              },
          ],
        }) as Map;
      } on ApiException catch (e) {
        if (e.status != 413) rethrow;
        if (batch.length == 1) {
          // It can never be sent as it is: ask the user, and let everything else through.
          await _applyResult(batch.single, const {'status': 'rejected', 'message': 'This record is too large to sync. Shorten it, then try again.'});
        } else {
          maxBytes = batch.fold(0, (sum, m) => sum + _size(m)) ~/ 2; // a proxy may allow less than the server
        }
        continue;
      }

      final results = (response['results'] as List).cast<Map>();
      for (var i = 0; i < results.length; i++) {
        await _applyResult(batch[i], results[i]);
      }
      if (results.length < batch.length) return;
    }
  }

  /// Bytes [m] adds to a request, including its ids and field names.
  static int _size(OutboxData m) => 300 + (m.payload == null ? 0 : utf8.encode(m.payload!).length);

  /// The next pending changes, up to [maxBytes] but at least one, in the order they were made, except that a queued record is sent before any record that
  /// references it: an edit keeps its place in the queue, so it can link to something created later.
  /// A second change to the same record waits for the next batch, because it builds on the version the first one returns.
  Future<List<OutboxData>> _nextBatch(int maxBytes) async {
    final o = db.outbox;
    final pending = await (db.selectOnly(o)
          ..addColumns([o.seq, o.entityId, o.operation])
          ..where(o.status.equalsValue(OutboxStatus.pending))
          ..orderBy([OrderingTerm.asc(o.seq)]))
        .get();
    if (pending.isEmpty) return const [];
    final seqs = [for (final p in pending) p.read(o.seq)!];
    final saves = <String, int>{};
    for (final p in pending) {
      if (p.read(o.operation) == 'upsert') saves.putIfAbsent(p.read(o.entityId)!, () => p.read(o.seq)!);
    }
    final loaded = {for (final row in await (db.select(o)..where((r) => r.seq.isIn(seqs.take(pushBatch)))).get()) row.seq: row};

    final batch = <OutboxData>[];
    var bytes = 0;
    final visited = <int>{};
    final records = <(String, String)>{};

    /// Adds the change after the ones it depends on. False when it must wait: the batch is full or already has a change to its record.
    Future<bool> add(int seq) async {
      if (!visited.add(seq)) return true;
      final row = loaded[seq] ?? await (db.select(o)..where((r) => r.seq.equals(seq))).getSingleOrNull();
      if (row == null) return true;
      if (records.contains((row.entityType, row.entityId))) return false;
      final data = row.payload == null ? const <String, dynamic>{} : jsonDecode(row.payload!) as Map;
      for (final MapEntry(:key, :value) in data.entries) {
        if (key == 'id' || value is! String || looseLinks.contains(key)) continue;
        final parent = saves[value];
        if (parent != null && !await add(parent)) return false;
      }
      bytes += _size(row);
      if (batch.isNotEmpty && bytes > maxBytes) return false;
      records.add((row.entityType, row.entityId));
      batch.add(row);
      return true;
    }

    for (final seq in seqs) {
      if (batch.length >= pushBatch || !await add(seq)) break;
    }
    return batch;
  }

  Future<void> _applyResult(OutboxData sent, Map result) async {
    final type = EntityType.fromName(sent.entityType);
    final status = result['status'] as String;
    final version = (result['version'] as num?)?.toInt();
    final current = await (db.select(db.outbox)..where((o) => o.seq.equals(sent.seq))).getSingleOrNull();
    final editedDuringFlight = current != null && current.mutationId != sent.mutationId;
    final queued = db.select(db.outbox)
      ..where((o) => o.entityType.equals(sent.entityType) & o.entityId.equals(sent.entityId) & o.status.equalsValue(OutboxStatus.pending) & o.seq.isBiggerThanValue(sent.seq));

    if (status != 'applied' && status != 'duplicate' && (await queued.get()).isNotEmpty) {
      // A later change to the same record (such as deleting it) replaces this one and gets its own answer from the server.
      await (db.delete(db.outbox)..where((o) => o.seq.equals(sent.seq))).go();
      return;
    }

    if (status == 'rejected' && sent.operation == 'delete' && sent.baseVersion == null) {
      // A new record was deleted before its upload was confirmed, and the server never received it: nothing left to do.
      await (db.delete(db.outbox)..where((o) => o.seq.equals(sent.seq))).go();
      await (db.update(db.records)..where((r) => r.entityType.equals(sent.entityType) & r.id.equals(sent.entityId) & r.isDeleted.equals(true))).write(const RecordsCompanion(dirty: Value(false)));
      return;
    }

    switch (status) {
      case 'applied' || 'duplicate':
        if (!editedDuringFlight) await (db.delete(db.outbox)..where((o) => o.seq.equals(sent.seq))).go();
        // The server now has a newer edit than any it rejected before; a leftover would keep other devices' changes out.
        await (db.delete(db.outbox)..where(
              (o) => o.entityType.equals(sent.entityType) & o.entityId.equals(sent.entityId) & o.status.equalsValue(OutboxStatus.rejected) & o.seq.isSmallerThanValue(sent.seq),
            ))
            .go();
        if (type != null && version != null) {
          final more = await (db.select(db.outbox)..where((o) => o.entityType.equals(sent.entityType) & o.entityId.equals(sent.entityId))).get();
          final waiting = [for (final o in more) if (o.status == OutboxStatus.pending) o.seq];
          if (waiting.isNotEmpty) {
            // Changes still queued for this record (edited or deleted since) build on the version the server just confirmed.
            await (db.update(db.outbox)..where((o) => o.seq.isIn(waiting))).write(OutboxCompanion(baseVersion: Value(version)));
          }
          await store.markSynced(type, sent.entityId, version, stillDirty: more.isNotEmpty);
        }
      case 'conflict':
        final server = result['serverRecord'];
        await (db.update(db.outbox)..where((o) => o.seq.equals(sent.seq))).write(
          OutboxCompanion(
            status: const Value(OutboxStatus.conflict),
            lastError: Value(result['message'] as String?),
            serverPayload: Value(server == null ? null : jsonEncode(server)),
            serverVersion: Value(version),
            attempts: Value(sent.attempts + 1),
          ),
        );
      default:
        final errors = result['errors'];
        final detail = errors is Map ? errors.values.expand((v) => v as List).join(' ') : null;
        await (db.update(db.outbox)..where((o) => o.seq.equals(sent.seq))).write(
          OutboxCompanion(
            status: const Value(OutboxStatus.rejected),
            lastError: Value(detail ?? result['message'] as String? ?? 'Rejected by server'),
            attempts: Value(sent.attempts + 1),
          ),
        );
    }
  }

  /// An app skips record types it does not know yet and moves on. After an update that adds types, everything is pulled
  /// once more so that those records arrive; records that are already up to date are left alone.
  Future<int> _startCursor() => db.transaction(() async {
    final known = (await db.getValue(_typesKey))?.split(',').toSet() ?? const <String>{};
    if (!EntityType.values.every((t) => known.contains(t.typeName))) {
      await db.removeValue(_cursorKey);
      await db.setValue(_typesKey, EntityType.values.map((t) => t.typeName).join(','));
    }
    return int.tryParse(await db.getValue(_cursorKey) ?? '') ?? 0;
  });

  Future<void> _pull() async {
    var cursor = await _startCursor();
    while (true) {
      final response = await api!.get('/api/v1/sync/pull', query: {'cursor': cursor, 'limit': 500}) as Map;
      final changes = (response['changes'] as List).cast<Map>();
      await db.transaction(() async {
        for (final c in changes) {
          final type = EntityType.fromName(c['entityType'] as String);
          if (type == null) continue;
          final record = (c['record'] as Map?)?.cast<String, dynamic>();
          await store.applyRemote(type, c['entityId'] as String, (c['version'] as num).toInt(), c['isDeleted'] == true, record);
        }
        cursor = (response['nextCursor'] as num).toInt();
        await db.setValue(_cursorKey, '$cursor');
      });
      if (response['hasMore'] != true) return;
    }
  }

  // ---------------------------------------------------------------- conflict resolution (user driven)

  /// Discards the local change and adopts the server copy.
  Future<void> keepServer(OutboxData item) async {
    final type = EntityType.fromName(item.entityType);
    if (type != null && item.serverPayload != null) {
      await store.overwriteWithServer(type, item.entityId, (jsonDecode(item.serverPayload!) as Map).cast<String, dynamic>(), item.serverVersion ?? 0);
    }
    await (db.delete(db.outbox)..where((o) => o.seq.equals(item.seq))).go();
    await refreshCounts();
  }

  /// Re-applies the local change on top of the latest server version.
  Future<void> keepMine(OutboxData item) async {
    await (db.update(db.outbox)..where((o) => o.seq.equals(item.seq))).write(
      OutboxCompanion(
        status: const Value(OutboxStatus.pending),
        baseVersion: Value(item.serverVersion),
        mutationId: Value(newId()),
        lastError: const Value(null),
        serverPayload: const Value(null),
      ),
    );
    await refreshCounts();
    schedule(Duration.zero);
  }

  /// Sends a rejected change again, e.g. after the record it links to was fixed. Uses the record as it is now.
  Future<void> retry(OutboxData item) async {
    await db.transaction(() async {
      final newer = await (db.select(db.outbox)..where(
            (o) => o.entityType.equals(item.entityType) & o.entityId.equals(item.entityId) & o.status.equalsValue(OutboxStatus.pending),
          ))
          .get();
      final record = await (db.select(db.records)..where((r) => r.entityType.equals(item.entityType) & r.id.equals(item.entityId))).getSingleOrNull();
      if (newer.isNotEmpty || record == null) {
        // Nothing to resend: a newer change already carries the current record, or the record is gone from this device.
        await (db.delete(db.outbox)..where((o) => o.seq.equals(item.seq))).go();
        return;
      }
      await (db.update(db.outbox)..where((o) => o.seq.equals(item.seq))).write(
        OutboxCompanion(
          status: const Value(OutboxStatus.pending),
          operation: Value(record.isDeleted ? 'delete' : 'upsert'),
          payload: Value(record.isDeleted ? null : record.data),
          baseVersion: Value(record.version == 0 ? null : record.version),
          mutationId: Value(newId()),
          lastError: const Value(null),
        ),
      );
      await (db.update(db.records)..where((r) => r.entityType.equals(item.entityType) & r.id.equals(item.entityId))).write(const RecordsCompanion(dirty: Value(true)));
    });
    await refreshCounts();
    schedule(Duration.zero);
  }

  /// Drops a rejected change. The record is restored from the server on the next pull.
  Future<void> discard(OutboxData item) async {
    await (db.delete(db.outbox)..where((o) => o.seq.equals(item.seq))).go();
    final type = EntityType.fromName(item.entityType);
    if (type != null) {
      await (db.update(
        db.records,
      )..where((r) => r.entityType.equals(item.entityType) & r.id.equals(item.entityId))).write(const RecordsCompanion(dirty: Value(false), version: Value(0)));
    }
    await db.removeValue(_cursorKey); // forces a full re-pull to restore server state
    await refreshCounts();
  }

  Future<void> resetCursor() => db.removeValue(_cursorKey);

  void _emit(SyncStatus s) {
    _status = s;
    onStatus(s);
  }

  void dispose() {
    _disposed = true;
    _debounce?.cancel();
  }
}
