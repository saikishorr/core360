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
///  1. push the outbox in order (idempotent via mutation ids),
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
  static const _lastSyncKey = 'sync.lastAt';
  static const pushBatch = 100;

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
    while (true) {
      final batch =
          await (db.select(db.outbox)
                ..where((o) => o.status.equalsValue(OutboxStatus.pending))
                ..orderBy([(o) => OrderingTerm.asc(o.seq)])
                ..limit(pushBatch))
              .get();
      if (batch.isEmpty) return;

      final response = await api!.post('/api/v1/sync/push', {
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

      final results = (response['results'] as List).cast<Map>();
      for (var i = 0; i < results.length; i++) {
        await _applyResult(batch[i], results[i]);
      }
      if (batch.length < pushBatch) return;
    }
  }

  Future<void> _applyResult(OutboxData sent, Map result) async {
    final type = EntityType.fromName(sent.entityType);
    final status = result['status'] as String;
    final version = (result['version'] as num?)?.toInt();
    final current = await (db.select(db.outbox)..where((o) => o.seq.equals(sent.seq))).getSingleOrNull();
    final editedDuringFlight = current != null && current.mutationId != sent.mutationId;

    switch (status) {
      case 'applied' || 'duplicate':
        if (editedDuringFlight) {
          // The user changed the record while the push was in flight: keep the newer edit queued on top of the new version.
          await (db.update(db.outbox)..where((o) => o.seq.equals(sent.seq))).write(OutboxCompanion(baseVersion: Value(version)));
        } else {
          await (db.delete(db.outbox)..where((o) => o.seq.equals(sent.seq))).go();
        }
        if (type != null && version != null) {
          final more = await (db.select(db.outbox)..where((o) => o.entityType.equals(sent.entityType) & o.entityId.equals(sent.entityId))).get();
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

  Future<void> _pull() async {
    var cursor = int.tryParse(await db.getValue(_cursorKey) ?? '') ?? 0;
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
