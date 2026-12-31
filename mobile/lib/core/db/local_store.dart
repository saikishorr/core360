import '../domain/shiftsync.dart';
import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../domain/devdesk.dart';
import '../domain/local_hooks.dart';
import '../domain/release.dart';
import '../entities/entity_types.dart';
import '../theme/tokens.dart';
import '../utils/formatters.dart';
import 'app_database.dart';

typedef Json = Map<String, dynamic>;

const _uuid = Uuid();

String newId() => _uuid.v4();

final _recordId = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

/// Whether [id] looks like the ids made here. The server refuses every change that is sent together with another kind of id.
bool isRecordId(Object? id) => id is String && _recordId.hasMatch(id);

/// Field that links a child record to its parent, indexed as `parentId` for fast lookups.
const Map<EntityType, String> _parentField = {
  EntityType.taskItem: 'parentTaskId',
  EntityType.taskChecklistItem: 'taskId',
  EntityType.taskDependency: 'taskId',
  EntityType.goalMilestone: 'goalId',
  EntityType.habitLog: 'habitId',
  EntityType.transaction: 'accountId',
  EntityType.savingsContribution: 'savingsGoalId',
  EntityType.loanPayment: 'loanId',
  EntityType.interview: 'jobApplicationId',
  EntityType.applicationStageChange: 'jobApplicationId',
  EntityType.roadmapTopic: 'roadmapId',
  EntityType.projectMilestone: 'projectId',
  EntityType.projectRelease: 'projectId',
  EntityType.skillProgressLog: 'skillId',
  EntityType.salaryRecord: 'employmentId',
  EntityType.workShift: 'shiftTemplateId',
  EntityType.routineItem: 'routineTemplateId',
  EntityType.routineStep: 'workoutRoutineId',
  EntityType.workoutSession: 'workoutRoutineId',
  EntityType.mealPlanDay: 'mealPlanId',
  EntityType.mealSlot: 'mealPlanDayId',
  EntityType.mealSlotItem: 'mealSlotId',
  EntityType.syllabusTopic: 'examId',
  EntityType.mockTest: 'examId',
  EntityType.reviewCard: 'deckId',
  EntityType.cardReview: 'cardId',
  EntityType.projectEnvironment: 'projectId',
  EntityType.devIssue: 'projectId',
  EntityType.deployment: 'projectId',
  EntityType.devTimeEntry: 'projectId',
  EntityType.apiEnvironment: 'collectionId',
  EntityType.apiRequest: 'collectionId',
  EntityType.apiRequestRun: 'requestId',
  EntityType.dbTable: 'databaseId',
  EntityType.dbColumn: 'tableId',
  EntityType.dbChangeRecord: 'databaseId',
  EntityType.dnsRecord: 'domainAssetId',
  EntityType.invoicePayment: 'invoiceId',
  EntityType.pricePoint: 'instrumentId',
  EntityType.watchlistItem: 'watchlistId',
  EntityType.priceAlert: 'instrumentId',
  EntityType.researchNote: 'instrumentId',
  EntityType.researchNoteRevision: 'researchNoteId',
  EntityType.paperTrade: 'paperPortfolioId',
  EntityType.sipPlan: 'instrumentId',
  EntityType.investmentTransaction: 'instrumentId',
  EntityType.paymentMilestone: 'clientId',
  EntityType.monitorResult: 'endpointId',
  EntityType.monitorIncident: 'endpointId',
  EntityType.snippetFile: 'snippetId',
  EntityType.snippetRevision: 'snippetFileId',
  EntityType.learningEntry: 'learningTopicId',
  EntityType.clientInteraction: 'clientId',
  EntityType.serviceIncident: 'projectId',
  EntityType.architectureDiagram: 'projectId',
  EntityType.assistantMessage: 'chatId',
};

final class SearchResult {
  const SearchResult(this.type, this.record, this.title, this.snippet);

  final EntityType type;
  final Json record;
  final String title;
  final String? snippet;
}

/// Local-first repository for every entity. All writes land here first and are queued for synchronisation;
/// all reads come from the encrypted on-device database so the app works fully offline.
class LocalStore {
  LocalStore(this.db, {this.onLocalChange});

  final AppDatabase db;

  /// Called after each local write so the sync engine can schedule a push.
  void Function()? onLocalChange;

  /// Types kept on this device only: written locally but never queued for sync. Passive-signal aggregates are
  /// device-only until the user turns on "Sync signal data" (see [setDeviceOnly]).
  static const defaultDeviceOnly = {EntityType.signalDay, EntityType.transactionDraft, ...neverSynced};

  /// Unknown to the server, so they cannot be switched to sync.
  static const neverSynced = {EntityType.apiRequestRun, EntityType.automationRun, EntityType.assistantChat, EntityType.assistantMessage};
  Set<EntityType> deviceOnly = {...defaultDeviceOnly};

  /// Switches [type] between device-only and synced. Turning sync on queues the records not yet on the server.
  Future<void> setDeviceOnly(EntityType type, bool localOnly) async {
    if (localOnly) {
      deviceOnly = {...deviceOnly, type};
      return;
    }
    deviceOnly = {...deviceOnly}..remove(type);
    final rows = await (db.select(db.records)..where((r) => r.entityType.equals(type.typeName) & r.isDeleted.equals(false))).get();
    for (final row in rows) {
      final queued = await (db.select(db.outbox)..where((o) => o.entityType.equals(type.typeName) & o.entityId.equals(row.id))).get();
      if (queued.isNotEmpty || (row.version > 0 && !row.dirty)) continue;
      await (db.update(db.records)..where((r) => r.entityType.equals(type.typeName) & r.id.equals(row.id))).write(const RecordsCompanion(dirty: Value(true)));
      await _enqueue(type, row.id, 'upsert', _decode(row), row.version);
    }
    onLocalChange?.call();
  }

  // ---------------------------------------------------------------- reads

  Stream<List<Json>> watch(EntityType type, {String? parentId, bool descending = false, int? limit}) =>
      _query(type, parentId: parentId, descending: descending, limit: limit).watch().map(_decodeAll);

  Future<List<Json>> all(EntityType type, {String? parentId, bool descending = false, int? limit}) async =>
      _decodeAll(await _query(type, parentId: parentId, descending: descending, limit: limit).get());

  Stream<Json?> watchOne(EntityType type, String id) =>
      (db.select(db.records)..where((r) => r.entityType.equals(type.typeName) & r.id.equals(id) & r.isDeleted.equals(false)))
          .watchSingleOrNull()
          .map((r) => r == null ? null : _decode(r));

  Future<Json?> get(EntityType type, String? id) async {
    if (id == null) return null;
    final row = await (db.select(db.records)..where((r) => r.entityType.equals(type.typeName) & r.id.equals(id))).getSingleOrNull();
    return row == null || row.isDeleted ? null : _decode(row);
  }

  /// Like [get] but also returns soft-deleted rows (with their last data), e.g. to respect a user's deletion of a generated record.
  Future<(Json, bool)?> getWithDeleted(EntityType type, String id) async {
    final row = await (db.select(db.records)..where((r) => r.entityType.equals(type.typeName) & r.id.equals(id))).getSingleOrNull();
    return row == null ? null : (_decode(row), row.isDeleted);
  }

  SimpleSelectStatement<$RecordsTable, Record> _query(EntityType type, {String? parentId, bool descending = false, int? limit}) {
    final q = db.select(db.records)..where((r) => r.entityType.equals(type.typeName) & r.isDeleted.equals(false));
    if (parentId != null) q.where((r) => r.parentId.equals(parentId));
    q.orderBy([(r) => OrderingTerm(expression: r.sortKey, mode: descending ? OrderingMode.desc : OrderingMode.asc, nulls: NullsOrder.last)]);
    if (limit != null) q.limit(limit);
    return q;
  }

  /// Global offline search across all modules (search text is indexed per record).
  Future<List<SearchResult>> search(String term, {Set<AppModule>? modules, int perType = 8}) async {
    final needle = term.trim().toLowerCase();
    if (needle.length < 2) return const [];
    final types = EntityType.values.where((t) => t.searchFields.isNotEmpty && (modules == null || modules.contains(t.module))).map((t) => t.typeName).toList();
    final rows = await (db.select(db.records)
          ..where((r) => r.isDeleted.equals(false) & r.entityType.isIn(types) & r.searchText.like('%${_escapeLike(needle)}%', escapeChar: r'\'))
          ..orderBy([(r) => OrderingTerm.desc(r.updatedAtMs)])
          ..limit(200))
        .get();

    final counts = <String, int>{};
    final results = <SearchResult>[];
    for (final row in rows) {
      final n = counts.update(row.entityType, (v) => v + 1, ifAbsent: () => 1);
      if (n > perType) continue;
      final type = EntityType.fromName(row.entityType)!;
      final data = _decode(row);
      final texts = type.searchFields.map((f) => data[f]).whereType<String>().where((s) => s.isNotEmpty).toList();
      final title = texts.isEmpty ? type.label : texts.first;
      final snippet = texts.skip(1).where((s) => s.toLowerCase().contains(needle)).firstOrNull;
      results.add(SearchResult(type, data, title, snippet));
    }
    return results;
  }

  /// Settings key holding the account the records on this device belong to; missing without an account.
  static const ownerKey = 'session.dataOwner';
  static const _scopeKey = 'ids.scope';

  /// An id that every device of the same account derives from [key], and no other account does. Without an account it is
  /// unique to this installation. The server refuses an id that another account already uses, so a [key] made only of a
  /// date, a month or a name must never be turned into an id directly.
  Future<String> scopedId(String key) async {
    var scope = await db.getValue(ownerKey) ?? await db.getValue(_scopeKey);
    if (scope == null) await db.setValue(_scopeKey, scope = newId());
    return _scoped(scope, key);
  }

  static String _scoped(String scope, String key) => _uuid.v5(Namespace.url.value, 'core360:$scope:$key');

  /// [scopedId] for something that may be on this device already: from a version before 0.16.0 under [earlierId], an id made
  /// of the key alone, or from the time before signing in. Such a record keeps its id.
  Future<String> recordId(EntityType type, String key, {required String earlierId}) async {
    final installation = await db.getValue(_scopeKey);
    for (final id in [earlierId, if (installation != null) _scoped(installation, key)]) {
      final row = await (db.select(db.records)..where((r) => r.entityType.equals(type.typeName) & r.id.equals(id))).getSingleOrNull();
      // A deleted record that no server accepted may have been refused because of this id, so it is not used again.
      if (row != null && !(row.isDeleted && row.version == 0)) return id;
    }
    return scopedId(key);
  }

  // ---------------------------------------------------------------- writes

  /// Creates or updates a record locally and queues it for sync. Returns the stored record.
  Future<Json> save(EntityType type, Json input, {bool runHooks = true}) async {
    final data = Json.of(input);
    if (type == EntityType.habitLog && runHooks) data['autoWorkoutSources'] = null;
    final id = (data['id'] as String?) ?? newId();
    if (type == EntityType.deployment && data['environmentId'] != null) {
      // Same as DeploymentValidator: the environment's kind wins when it belongs to the same project.
      final env = await get(EntityType.projectEnvironment, data['environmentId'] as String);
      if (env != null && env['projectId'] == data['projectId']) data['environmentKind'] = env['kind'];
    }
    final now = AppTime.nowUtc();
    data['id'] = id;
    Json? previous;

    await db.transaction(() async {
      final existing = await (db.select(db.records)..where((r) => r.entityType.equals(type.typeName) & r.id.equals(id))).getSingleOrNull();
      previous = existing == null || existing.isDeleted ? null : _decode(existing);
      data['createdAtUtc'] ??= existing == null ? AppTime.isoUtc(now) : (_decode(existing)['createdAtUtc'] ?? AppTime.isoUtc(now));
      data['updatedAtUtc'] = AppTime.isoUtc(now);
      data['version'] = existing?.version ?? 0;
      data['isDeleted'] = false;
      _derive(type, previous, data, now);

      if (existing != null && existing.isDeleted) {
        // Restoring a deleted record: an unsent delete is simply cancelled.
        await (db.delete(db.outbox)
              ..where((o) => o.entityType.equals(type.typeName) & o.entityId.equals(id) & o.status.equalsValue(OutboxStatus.pending) & o.operation.equals('delete')))
            .go();
      }
      final localOnly = deviceOnly.contains(type);
      await _writeRow(type, id, data, version: existing?.version ?? 0, isDeleted: false, dirty: !localOnly, updatedAtMs: now.millisecondsSinceEpoch);
      if (!localOnly) await _enqueue(type, id, 'upsert', data, existing?.version);
    });

    if (runHooks) {
      await runLocalHooks(this, type, previous, data);
      await autoShiftPlan(this, type);
    }
    onLocalChange?.call();
    return data;
  }

  /// Same derivations as the server validators (TaskItemValidator, DevIssueValidator), so offline edits match.
  static void _derive(EntityType type, Json? previous, Json data, DateTime now) {
    if (type == EntityType.taskItem) DevWorkflow.apply(previous, data);
    if (type == EntityType.devIssue) IssueRules.normalize(data, now);
    if (type == EntityType.projectRelease) ReleaseRules.normalize(data, now);
    if (type == EntityType.deployment) DeploymentRules.normalize(data, now);
  }

  /// Adds many records whose ids are new on this device, e.g. from a backup. Like [save] without hooks, but in one step.
  Future<void> addAll(EntityType type, List<Json> records) async {
    final now = AppTime.nowUtc();
    final at = AppTime.isoUtc(now);
    final localOnly = deviceOnly.contains(type);
    final added = [
      for (final r in records)
        <String, dynamic>{...r, 'createdAtUtc': r['createdAtUtc'] ?? at, 'updatedAtUtc': at, 'version': 0, 'isDeleted': false}..remove('userId'),
    ];
    for (final data in added) {
      _derive(type, null, data, now);
    }
    await db.batch((b) {
      b.insertAll(db.records, [for (final d in added) _row(type, d['id'] as String, d, version: 0, isDeleted: false, dirty: !localOnly, updatedAtMs: now.millisecondsSinceEpoch)]);
      if (!localOnly) b.insertAll(db.outbox, [for (final d in added) _mutation(type, d['id'] as String, 'upsert', d, null, now)]);
    });
    onLocalChange?.call();
  }

  /// Soft-deletes locally. A record that was never sent to the server is simply dropped from the outbox.
  Future<void> remove(EntityType type, String id, {bool runHooks = true}) async {
    Json? removed;
    await db.transaction(() async {
      final existing = await (db.select(db.records)..where((r) => r.entityType.equals(type.typeName) & r.id.equals(id))).getSingleOrNull();
      if (existing == null || existing.isDeleted) return;
      removed = _decode(existing);
      final now = AppTime.nowUtc();
      if (existing.version == 0) {
        final queued = await (db.select(db.outbox)..where((o) => o.entityType.equals(type.typeName) & o.entityId.equals(id))).get();
        await (db.delete(db.outbox)..where((o) => o.entityType.equals(type.typeName) & o.entityId.equals(id))).go();
        if (queued.any((o) => o.attempts > 0)) {
          // Its first upload is in flight or got no answer, so the server may have it: delete it there too, or the next pull brings it back.
          await (db.update(db.records)..where((r) => r.entityType.equals(type.typeName) & r.id.equals(id)))
              .write(RecordsCompanion(isDeleted: const Value(true), dirty: const Value(true), updatedAtMs: Value(now.millisecondsSinceEpoch)));
          await _enqueue(type, id, 'delete', null, null);
          return;
        }
        if (type == EntityType.workoutSession || type == EntityType.habitLog || removed!['routineItemId'] != null || removed!['isBuiltIn'] == true) {
          // Generated and built-in records keep a local tombstone so the routine generator and the seeder respect the deletion.
          await (db.update(db.records)..where((r) => r.entityType.equals(type.typeName) & r.id.equals(id)))
              .write(RecordsCompanion(isDeleted: const Value(true), dirty: const Value(false), updatedAtMs: Value(now.millisecondsSinceEpoch)));
        } else {
          await (db.delete(db.records)..where((r) => r.entityType.equals(type.typeName) & r.id.equals(id))).go();
        }
        return;
      }
      await (db.update(db.records)..where((r) => r.entityType.equals(type.typeName) & r.id.equals(id)))
          .write(RecordsCompanion(isDeleted: const Value(true), dirty: const Value(true), updatedAtMs: Value(now.millisecondsSinceEpoch)));
      await _enqueue(type, id, 'delete', null, existing.version);
    });
    final before = removed;
    if (before == null) return;
    // Hooks see deletions too (e.g. deleting a shift removes its generated routine blocks).
    if (runHooks) {
      await runLocalHooks(this, type, before, {...before, 'isDeleted': true});
      await autoShiftPlan(this,type);
    }
    onLocalChange?.call();
  }

  /// Writes the local default categories and cash account for a local-only profile.
  Future<void> seedDefaults() async {
    if ((await all(EntityType.financialCategory)).isNotEmpty) return;
    for (final (name, kind, icon, color) in defaultCategories) {
      await save(EntityType.financialCategory, {'name': name, 'kind': kind, 'icon': icon, 'colorHex': color});
    }
    await save(EntityType.financialAccount, {
      'name': 'Cash',
      'accountType': 'cash',
      'currency': 'INR',
      'openingBalanceMinor': 0,
      'openingDate': AppTime.isoDate(AppTime.today()),
      'icon': 'payments',
      'colorHex': '#10B981',
      'includeInNetWorth': true,
      'sortOrder': 0,
    });
  }

  // ---------------------------------------------------------------- sync support

  /// Applies a record pulled from the server unless the user has unsynchronised local edits to it.
  Future<bool> applyRemote(EntityType type, String id, int version, bool isDeleted, Json? record) async {
    final existing = await (db.select(db.records)..where((r) => r.entityType.equals(type.typeName) & r.id.equals(id))).getSingleOrNull();
    if (existing != null && existing.dirty) return false;
    if (existing != null && existing.version >= version) return false;
    final data = record ?? (existing == null ? <String, dynamic>{'id': id} : _decode(existing));
    await _writeRow(type, id, data, version: version, isDeleted: isDeleted, dirty: false, updatedAtMs: AppTime.nowUtc().millisecondsSinceEpoch);
    return true;
  }

  /// Marks a record as acknowledged by the server at [version].
  Future<void> markSynced(EntityType type, String id, int version, {bool stillDirty = false}) async {
    final row = await (db.select(db.records)..where((r) => r.entityType.equals(type.typeName) & r.id.equals(id))).getSingleOrNull();
    if (row == null) return;
    final data = _decode(row)..['version'] = version;
    await (db.update(db.records)..where((r) => r.entityType.equals(type.typeName) & r.id.equals(id)))
        .write(RecordsCompanion(version: Value(version), dirty: Value(stillDirty), data: Value(jsonEncode(data))));
  }

  /// Replaces the local copy with the server copy (conflict resolved as "keep server").
  Future<void> overwriteWithServer(EntityType type, String id, Json server, int version) async {
    await _writeRow(type, id, server, version: version, isDeleted: server['isDeleted'] == true, dirty: false, updatedAtMs: AppTime.nowUtc().millisecondsSinceEpoch);
  }

  Future<void> _writeRow(EntityType type, String id, Json data, {required int version, required bool isDeleted, required bool dirty, required int updatedAtMs}) =>
      db.into(db.records).insertOnConflictUpdate(_row(type, id, data, version: version, isDeleted: isDeleted, dirty: dirty, updatedAtMs: updatedAtMs));

  static RecordsCompanion _row(EntityType type, String id, Json data, {required int version, required bool isDeleted, required bool dirty, required int updatedAtMs}) {
    final sortValue = data[type.sortField];
    final parentField = _parentField[type];
    return RecordsCompanion.insert(
      entityType: type.typeName,
      id: id,
      data: jsonEncode(data),
      version: Value(version),
      isDeleted: Value(isDeleted),
      dirty: Value(dirty),
      sortKey: Value(sortValue == null ? null : sortValue is num ? sortValue.toStringAsFixed(6).padLeft(20, '0') : '$sortValue'),
      searchText: Value(type.searchFields.map((f) => data[f]).whereType<String>().join(' ').toLowerCase()),
      parentId: Value(parentField == null ? null : data[parentField] as String?),
      updatedAtMs: updatedAtMs,
    );
  }

  static OutboxCompanion _mutation(EntityType type, String id, String op, Json? payload, int? version, DateTime now) => OutboxCompanion.insert(
        mutationId: newId(),
        entityType: type.typeName,
        entityId: id,
        operation: op,
        baseVersion: Value(version == null || version == 0 ? null : version),
        payload: Value(payload == null ? null : jsonEncode(payload)),
        createdAtMs: now.millisecondsSinceEpoch,
      );

  /// Queues a mutation, coalescing with a not-yet-sent upsert of the same record so the base version is kept.
  Future<void> _enqueue(EntityType type, String id, String op, Json? payload, int? version) async {
    final pending = await (db.select(db.outbox)
          ..where((o) => o.entityType.equals(type.typeName) & o.entityId.equals(id) & o.status.equalsValue(OutboxStatus.pending) & o.operation.equals('upsert'))
          ..orderBy([(o) => OrderingTerm.desc(o.seq)])
          ..limit(1))
        .getSingleOrNull();

    if (pending != null && op == 'upsert') {
      await (db.update(db.outbox)..where((o) => o.seq.equals(pending.seq)))
          .write(OutboxCompanion(payload: Value(jsonEncode(payload)), mutationId: Value(newId())));
      return;
    }

    await db.into(db.outbox).insert(_mutation(type, id, op, payload, version, AppTime.nowUtc()));
  }

  static List<Json> _decodeAll(List<Record> rows) => rows.map(_decode).toList();

  static Json _decode(Record row) => jsonDecode(row.data) as Json;

  static String _escapeLike(String s) => s.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');
}

/// Same defaults the server seeds on registration (editable by the user).
const defaultCategories = [
  ('Salary', 'income', 'work', '#10B981'),
  ('Freelance', 'income', 'laptop', '#14B8A6'),
  ('Bonus & Incentives', 'income', 'star', '#22C55E'),
  ('Interest', 'income', 'percent', '#84CC16'),
  ('Other Income', 'income', 'add', '#06B6D4'),
  ('Food & Dining', 'expense', 'restaurant', '#F97316'),
  ('Groceries', 'expense', 'shopping_cart', '#F59E0B'),
  ('Rent & Housing', 'expense', 'home', '#EF4444'),
  ('Utilities & Bills', 'expense', 'bolt', '#EAB308'),
  ('Transport & Fuel', 'expense', 'directions_car', '#3B82F6'),
  ('Shopping', 'expense', 'shopping_bag', '#EC4899'),
  ('Health', 'expense', 'favorite', '#F43F5E'),
  ('Education & Learning', 'expense', 'school', '#8B5CF6'),
  ('Entertainment', 'expense', 'movie', '#A855F7'),
  ('Subscriptions', 'expense', 'autorenew', '#6366F1'),
  ('EMI & Loans', 'expense', 'account_balance', '#64748B'),
  ('Insurance', 'expense', 'shield', '#0EA5E9'),
  ('Travel', 'expense', 'flight', '#06B6D4'),
  ('Family & Gifts', 'expense', 'redeem', '#D946EF'),
  ('Other Expenses', 'expense', 'more_horiz', '#94A3B8'),
];
