import 'dart:convert';

import 'package:core360/core/auth/token_storage.dart';
import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/network/api_client.dart';
import 'package:core360/core/sync/sync_engine.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// In-process fake of the server sync endpoints, applying the same versioning rules.
class FakeServer extends ApiClient {
  FakeServer() : super(baseUrl: 'http://fake', tokens: TokenStorage(SecureStore()), onSessionExpired: () async {});

  final records = <String, Map<String, dynamic>>{};
  final versions = <String, int>{};
  final changes = <(int, String, String)>[];
  final seenMutations = <String>{};
  bool offline = false;
  int pushCalls = 0;

  @override
  Future<dynamic> post(String path, Object? body, {bool auth = true}) async {
    if (offline) throw ApiException('offline');
    pushCalls++;
    final mutations = ((body as Map)['mutations'] as List).cast<Map>();
    final results = <Map<String, dynamic>>[];
    for (final m in mutations) {
      final key = '${m['entityType']}/${m['entityId']}';
      if (!seenMutations.add(m['mutationId'] as String)) {
        results.add({'status': 'duplicate', 'version': versions[key]});
        continue;
      }
      final current = versions[key];
      if (current != null && m['baseVersion'] != current) {
        results.add({'status': 'conflict', 'version': current, 'serverRecord': records[key], 'message': 'changed'});
        continue;
      }
      if ((m['payload'] as Map?)?['title'] == 'INVALID') {
        results.add({'status': 'rejected', 'errors': {'title': ['Bad title']}});
        continue;
      }
      final v = (current ?? 0) + 1;
      versions[key] = v;
      records[key] = {...?(m['payload'] as Map?)?.cast<String, dynamic>(), 'id': m['entityId'], 'version': v};
      changes.add((changes.length + 1, m['entityType'] as String, m['entityId'] as String));
      results.add({'status': 'applied', 'version': v});
    }
    return {'results': results, 'cursor': changes.length};
  }

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (offline) throw ApiException('offline');
    final cursor = query!['cursor'] as int;
    final out = changes.where((c) => c.$1 > cursor).map((c) {
      final key = '${c.$2}/${c.$3}';
      return {'entityType': c.$2, 'entityId': c.$3, 'version': versions[key], 'isDeleted': false, 'record': records[key]};
    }).toList();
    return {'changes': out, 'nextCursor': changes.length, 'hasMore': false};
  }

  /// Simulates an edit made on another device.
  void editElsewhere(String type, String id, Map<String, dynamic> patch) {
    final key = '$type/$id';
    versions[key] = versions[key]! + 1;
    records[key] = {...records[key]!, ...patch, 'version': versions[key]};
    changes.add((changes.length + 1, type, id));
  }
}

void main() {
  late AppDatabase db;
  late LocalStore store;

  setUpAll(() => AppTime.init());

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    store = LocalStore(db);
  });

  tearDown(() => db.close());

  test('save writes the record and queues one coalesced outbox mutation', () async {
    final t = await store.save(EntityType.taskItem, {'title': 'Buy milk', 'status': 'todo'});
    await store.save(EntityType.taskItem, {...t, 'title': 'Buy oat milk'});

    final outbox = await db.select(db.outbox).get();
    expect(outbox, hasLength(1));
    expect(jsonDecode(outbox.single.payload!)['title'], 'Buy oat milk');
    expect(outbox.single.baseVersion, isNull);
    expect((await store.get(EntityType.taskItem, t['id'] as String))!['title'], 'Buy oat milk');
  });

  test('deleting a never-synced record removes it and its outbox entry', () async {
    final n = await store.save(EntityType.note, {'title': 'temp', 'entryDate': '2026-01-01'});
    await store.remove(EntityType.note, n['id'] as String);
    expect(await db.select(db.outbox).get(), isEmpty);
    expect(await store.get(EntityType.note, n['id'] as String), isNull);
  });

  test('offline search finds records across modules', () async {
    await store.save(EntityType.taskItem, {'title': 'Renew passport'});
    await store.save(EntityType.note, {'title': 'Passport documents', 'entryDate': '2026-01-01'});
    await store.save(EntityType.transaction, {'merchant': 'Grocer', 'amountMinor': 100});
    final results = await store.search('passport');
    expect(results.map((r) => r.type), containsAll([EntityType.taskItem, EntityType.note]));
    expect(await store.search('%'), isEmpty, reason: 'LIKE wildcards are escaped');
  });

  test('sync pushes, acknowledges versions and pulls remote changes', () async {
    final server = FakeServer();
    final engine = SyncEngine(db: db, store: store, api: server, onStatus: (_) {});
    addTearDown(engine.dispose);
    final t = await store.save(EntityType.taskItem, {'title': 'Offline task'});
    final id = t['id'] as String;

    await engine.sync(force: true);
    expect(await db.select(db.outbox).get(), isEmpty);
    expect((await store.get(EntityType.taskItem, id))!['version'], 1);

    server.editElsewhere('TaskItem', id, {'title': 'Edited on laptop'});
    await engine.sync(force: true);
    final local = await store.get(EntityType.taskItem, id);
    expect(local!['title'], 'Edited on laptop');
    expect(engine.status.phase, SyncPhase.idle);
  });

  test('stale offline edit becomes a conflict and is never silently overwritten', () async {
    final server = FakeServer();
    final engine = SyncEngine(db: db, store: store, api: server, onStatus: (_) {});
    addTearDown(engine.dispose);
    final tx = await store.save(EntityType.transaction, {'transactionType': 'expense', 'amountMinor': 50000, 'accountId': 'a'});
    final id = tx['id'] as String;
    await engine.sync(force: true);

    server.editElsewhere('Transaction', id, {'amountMinor': 60000});
    await store.save(EntityType.transaction, {...(await store.get(EntityType.transaction, id))!, 'amountMinor': 70000});
    await engine.sync(force: true);

    final outbox = await db.select(db.outbox).get();
    expect(outbox.single.status, OutboxStatus.conflict);
    expect(server.records['Transaction/$id']!['amountMinor'], 60000, reason: 'server copy untouched');
    expect((await store.get(EntityType.transaction, id))!['amountMinor'], 70000, reason: 'local edit kept until the user decides');

    await engine.keepMine(outbox.single);
    await engine.sync(force: true);
    expect(server.records['Transaction/$id']!['amountMinor'], 70000);
    expect(await db.select(db.outbox).get(), isEmpty);
  });

  test('keep server resolves a conflict by adopting the server copy', () async {
    final server = FakeServer();
    final engine = SyncEngine(db: db, store: store, api: server, onStatus: (_) {});
    addTearDown(engine.dispose);
    final t = await store.save(EntityType.taskItem, {'title': 'v1'});
    final id = t['id'] as String;
    await engine.sync(force: true);
    server.editElsewhere('TaskItem', id, {'title': 'server'});
    await store.save(EntityType.taskItem, {...(await store.get(EntityType.taskItem, id))!, 'title': 'mine'});
    await engine.sync(force: true);

    await engine.keepServer((await db.select(db.outbox).get()).single);
    expect((await store.get(EntityType.taskItem, id))!['title'], 'server');
  });

  test('rejected changes are kept for review and retries are idempotent', () async {
    final server = FakeServer();
    final engine = SyncEngine(db: db, store: store, api: server, onStatus: (_) {});
    addTearDown(engine.dispose);
    await store.save(EntityType.taskItem, {'title': 'INVALID'});
    await engine.sync(force: true);
    final outbox = await db.select(db.outbox).get();
    expect(outbox.single.status, OutboxStatus.rejected);
    expect(outbox.single.lastError, contains('Bad title'));

    final calls = server.pushCalls;
    await engine.sync(force: true);
    expect(server.pushCalls, calls, reason: 'rejected items are not re-sent automatically');
  });

  test('network failure keeps local work and backs off', () async {
    final server = FakeServer()..offline = true;
    SyncStatus? last;
    final engine = SyncEngine(db: db, store: store, api: server, onStatus: (s) => last = s);
    addTearDown(engine.dispose);
    await store.save(EntityType.taskItem, {'title': 'Offline'});
    await engine.sync(force: true);
    expect(last!.phase, SyncPhase.offline);
    expect(last!.pending, 1);
  });

  test('scheduling an interview offline creates the prep task, reminder and stage history', () async {
    final company = await store.save(EntityType.company, {'name': 'Acme'});
    final app = await store.save(EntityType.jobApplication, {'companyId': company['id'], 'jobTitle': 'Flutter Developer', 'stage': 'applied'});
    await store.save(EntityType.interview, {
      'jobApplicationId': app['id'],
      'roundName': 'Technical 1',
      'outcome': 'pending',
      'scheduledAtUtc': AppTime.isoUtc(AppTime.nowUtc().add(const Duration(days: 3))),
    });

    final tasks = await store.all(EntityType.taskItem);
    expect(tasks.single['kind'], 'interviewPrep');
    expect(tasks.single['title'], contains('Flutter Developer'));
    expect(await store.all(EntityType.reminder), hasLength(1));
    expect((await store.get(EntityType.jobApplication, app['id'] as String))!['stage'], 'interviewScheduled');
    final history = await store.all(EntityType.applicationStageChange);
    expect(history.map((h) => h['toStage']), containsAll(['applied', 'interviewScheduled']));
  });

  test('completing a recurring task creates the next occurrence once', () async {
    final t = await store.save(EntityType.taskItem, {'title': 'Pay rent', 'status': 'todo', 'recurrenceRule': 'FREQ=MONTHLY', 'dueAtUtc': '2026-01-31T04:30:00.000Z'});
    await store.save(EntityType.taskItem, {...t, 'status': 'done'});
    await store.save(EntityType.taskItem, {...(await store.get(EntityType.taskItem, t['id'] as String))!, 'title': 'Pay rent (edited)'});

    final open = (await store.all(EntityType.taskItem)).where((x) => x['status'] == 'todo').toList();
    expect(open, hasLength(1));
    expect(open.single['dueAtUtc'], '2026-02-28T04:30:00.000Z', reason: 'month-end clamps to the last day');
  });

  test('local-only mode seeds default categories once', () async {
    await store.seedDefaults();
    await store.seedDefaults();
    expect(await store.all(EntityType.financialCategory), hasLength(defaultCategories.length));
    expect(await store.all(EntityType.financialAccount), hasLength(1));
  });
}
