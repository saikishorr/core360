import 'dart:convert';
import 'dart:io';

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

  /// The server's request limit (SyncController.Push); a proxy in front of it may allow less.
  int maxBytes = 5 * 1024 * 1024;
  int largestPush = 0;

  /// When set, references in these fields must point to a live record, as EntityWriteService.ValidateCommonAsync requires.
  Set<String> checkedLinks = const {};
  final deleted = <String>{};

  /// Runs after the changes are applied but before the reply reaches the device.
  Future<void> Function()? beforeReply;

  @override
  Future<dynamic> post(String path, Object? body, {bool auth = true}) async {
    if (offline) throw ApiException('offline');
    pushCalls++;
    final mutations = ((body as Map)['mutations'] as List).cast<Map>();
    final bytes = utf8.encode(jsonEncode(body)).length;
    if (bytes > maxBytes) throw ApiException('The request is too large.', code: 'too_large', status: 413);
    if (bytes > largestPush) largestPush = bytes;
    final results = <Map<String, dynamic>>[];
    for (final m in mutations) {
      final key = '${m['entityType']}/${m['entityId']}';
      if (!seenMutations.add(m['mutationId'] as String)) {
        results.add({'status': 'duplicate', 'version': versions[key]});
        continue;
      }
      final current = versions[key];
      // Like the server, a delete without a base version is not checked; a save without one is.
      final unchecked = m['operation'] == 'delete' && m['baseVersion'] == null;
      if (current != null && !unchecked && m['baseVersion'] != current) {
        results.add({'status': 'conflict', 'version': current, 'serverRecord': records[key], 'message': 'changed'});
        continue;
      }
      if ((m['payload'] as Map?)?['title'] == 'INVALID') {
        results.add({'status': 'rejected', 'errors': {'title': ['Bad title']}});
        continue;
      }
      if (m['operation'] == 'delete') {
        if (current == null) {
          results.add({'status': 'rejected', 'message': 'Record not found.'});
          continue;
        }
        versions[key] = current + 1;
        deleted.add(key);
        changes.add((changes.length + 1, m['entityType'] as String, m['entityId'] as String));
        results.add({'status': 'applied', 'version': versions[key]});
        continue;
      }
      final missing = checkedLinks.where((f) {
        final ref = (m['payload'] as Map)[f];
        return ref != null && !versions.keys.any((k) => k.endsWith('/$ref') && !deleted.contains(k));
      });
      if (missing.isNotEmpty) {
        results.add({'status': 'rejected', 'errors': {for (final f in missing) f: ['Referenced record does not exist.']}});
        continue;
      }
      deleted.remove(key);
      final v = (current ?? 0) + 1;
      versions[key] = v;
      records[key] = {...?(m['payload'] as Map?)?.cast<String, dynamic>(), 'id': m['entityId'], 'version': v};
      changes.add((changes.length + 1, m['entityType'] as String, m['entityId'] as String));
      results.add({'status': 'applied', 'version': v});
    }
    final hook = beforeReply;
    beforeReply = null;
    await hook?.call();
    return {'results': results, 'cursor': changes.length};
  }

  /// The position every pull started from.
  final pulledFrom = <int>[];

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (offline) throw ApiException('offline');
    final cursor = query!['cursor'] as int;
    pulledFrom.add(cursor);
    final out = changes.where((c) => c.$1 > cursor).map((c) {
      final key = '${c.$2}/${c.$3}';
      return {'entityType': c.$2, 'entityId': c.$3, 'version': versions[key], 'isDeleted': deleted.contains(key), 'record': records[key]};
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

  group('push order', () {
    late FakeServer server;
    late SyncEngine engine;

    setUp(() {
      server = FakeServer()..checkedLinks = {'goalId', 'parentTaskId', 'transactionId'};
      engine = SyncEngine(db: db, store: store, api: server, onStatus: (_) {});
      addTearDown(engine.dispose);
    });

    Future<Map<String, dynamic>> edit(EntityType type, Map<String, dynamic> r, Map<String, dynamic> patch) async =>
        store.save(type, {...(await store.get(type, r['id'] as String))!, ...patch}, runHooks: false);

    test('a record linked to one created later is pushed after it', () async {
      final parent = await store.save(EntityType.taskItem, {'title': 'Parent'});
      final child = await store.save(EntityType.taskItem, {'title': 'Child', 'parentTaskId': parent['id']});
      final goal = await store.save(EntityType.goal, {'title': 'Goal'});
      await edit(EntityType.taskItem, parent, {'goalId': goal['id']});

      await engine.sync(force: true);
      expect(await db.select(db.outbox).get(), isEmpty);
      expect(server.changes.map((c) => c.$3), [goal['id'], parent['id'], child['id']]);
      expect(server.pushCalls, 1);
    });

    test('a parent far behind in a large first upload is still sent first', () async {
      final task = await store.save(EntityType.taskItem, {'title': 'First'});
      for (var i = 0; i < SyncEngine.pushBatch + 20; i++) {
        await store.save(EntityType.note, {'title': 'Note $i', 'entryDate': '2026-01-01'});
      }
      final goal = await store.save(EntityType.goal, {'title': 'Last'});
      await edit(EntityType.taskItem, task, {'goalId': goal['id']});

      await engine.sync(force: true);
      expect(await db.select(db.outbox).get(), isEmpty);
      expect(server.changes, hasLength(SyncEngine.pushBatch + 22));
      expect(server.changes.map((c) => c.$3).toSet(), hasLength(SyncEngine.pushBatch + 22), reason: 'nothing is sent twice');
      expect(server.pushCalls, 2);
    });

    test('a payment and its transaction point at each other: the foreign key decides', () async {
      final tx = await store.save(EntityType.transaction, {'amountMinor': 100, 'transactionType': 'expense'}, runHooks: false);
      final payment = await store.save(EntityType.loanPayment, {'amountMinor': 100, 'transactionId': tx['id']}, runHooks: false);
      await edit(EntityType.transaction, tx, {'sourceType': 'LoanPayment', 'sourceId': payment['id']});

      await engine.sync(force: true);
      expect(await db.select(db.outbox).get(), isEmpty);
      expect(server.changes.map((c) => c.$3), [tx['id'], payment['id']]);
    });

    test('records that reference each other do not block the queue', () async {
      final a = await store.save(EntityType.taskItem, {'title': 'A'});
      final b = await store.save(EntityType.taskItem, {'title': 'B', 'parentTaskId': a['id']});
      await edit(EntityType.taskItem, a, {'parentTaskId': b['id']});
      await store.save(EntityType.note, {'title': 'Other', 'entryDate': '2026-01-01'});

      await engine.sync(force: true);
      expect(server.records.values.map((r) => r['title']), contains('Other'));
      expect((await db.select(db.outbox).get()).where((o) => o.status == OutboxStatus.pending), isEmpty);
    });

    test('every link without a foreign key is left out of the ordering', () {
      final schema = File('../docs/sql/initial_schema.sql').readAsStringSync();
      final foreignKeys = RegExp(r'FOREIGN KEY \("(\w+)"\)').allMatches(schema).map((m) => m[1]!).toSet();
      const serverOnly = {'UserId', 'EntityId', 'ClientMutationId', 'FamilyId', 'ReplacedByTokenId'};
      final loose = RegExp(r'"(\w+Id)" uuid').allMatches(schema).map((m) => m[1]!).toSet().difference(foreignKeys).difference(serverOnly);
      expect(SyncEngine.looseLinks, loose.map((c) => c[0].toLowerCase() + c.substring(1)).toSet());
    });
  });

  group('edit then delete', () {
    late FakeServer server;
    late SyncEngine engine;
    late String id;

    setUp(() async {
      server = FakeServer();
      engine = SyncEngine(db: db, store: store, api: server, onStatus: (_) {});
      addTearDown(engine.dispose);
      id = (await store.save(EntityType.note, {'title': 'v1', 'entryDate': '2026-01-01'}))['id'] as String;
      await engine.sync(force: true);
    });

    Future<void> edit(String title) async => store.save(EntityType.note, {...(await store.get(EntityType.note, id))!, 'title': title});
    Future<void> expectDeletedEverywhere() async {
      expect(await db.select(db.outbox).get(), isEmpty);
      expect(server.deleted, {'Note/$id'});
      expect(await store.get(EntityType.note, id), isNull);
      expect((await db.select(db.records).get()).single.dirty, isFalse);
    }

    test('offline edit followed by a delete does not conflict with itself', () async {
      await edit('v2');
      await store.remove(EntityType.note, id);
      await engine.sync(force: true);
      await expectDeletedEverywhere();
    });

    test('deleting while the edit is being sent does not conflict', () async {
      await edit('v2');
      server.beforeReply = () => store.remove(EntityType.note, id);
      await engine.sync(force: true);
      await expectDeletedEverywhere();
    });

    test('deleting after the reply to the edit was lost does not conflict', () async {
      await edit('v2');
      server.beforeReply = () async => throw ApiException('connection reset');
      await engine.sync(force: true);
      await store.remove(EntityType.note, id);
      await engine.sync(force: true);
      await expectDeletedEverywhere();
    });

    test('an edit the server rejects does not outlive the delete', () async {
      await edit('INVALID');
      await store.remove(EntityType.note, id);
      await engine.sync(force: true);
      await expectDeletedEverywhere();
    });

    test('undoing the delete keeps the edit', () async {
      await edit('v2');
      await store.remove(EntityType.note, id);
      final (data, _) = (await store.getWithDeleted(EntityType.note, id))!;
      await store.save(EntityType.note, data);
      await engine.sync(force: true);
      expect(await db.select(db.outbox).get(), isEmpty);
      expect(server.deleted, isEmpty);
      expect(server.records['Note/$id']!['title'], 'v2');
    });

    test('a change made on another device is still a conflict, shown once', () async {
      server.editElsewhere('Note', id, {'title': 'laptop'});
      await edit('v2');
      await store.remove(EntityType.note, id);
      await engine.sync(force: true);
      final item = (await db.select(db.outbox).get()).single;
      expect((item.operation, item.status), ('delete', OutboxStatus.conflict));
      expect(server.deleted, isEmpty, reason: 'the other device\'s edit is not lost silently');

      await engine.keepMine(item);
      await engine.sync(force: true);
      await expectDeletedEverywhere();
    });
  });

  test('after an update, records of types the earlier version did not know arrive', () async {
    final server = FakeServer();
    final engine = SyncEngine(db: db, store: store, api: server, onStatus: (_) {});
    addTearDown(engine.dispose);
    final note = (await store.save(EntityType.note, {'title': 'x', 'entryDate': '2026-01-01'}, runHooks: false))['id'] as String;
    await engine.sync(force: true);

    // Another device adds a decision. The earlier version skips it, moves on and keeps no list of types.
    server.records['DecisionEntry/d'] = {'id': 'd', 'title': 'Buy or rent', 'version': 1};
    server.versions['DecisionEntry/d'] = 1;
    server.changes.add((server.changes.length + 1, 'DecisionEntry', 'd'));
    await db.setValue('sync.cursor', '${server.changes.length}');
    await db.removeValue('sync.types');
    await store.save(EntityType.note, {'id': note, 'title': 'changed offline', 'entryDate': '2026-01-01'}, runHooks: false);

    server.pulledFrom.clear();
    await engine.sync(force: true);
    expect((await store.get(EntityType.decisionEntry, 'd'))?['title'], 'Buy or rent');
    expect((await store.get(EntityType.note, note))?['title'], 'changed offline');
    await engine.sync(force: true);
    expect(server.pulledFrom, [0, server.changes.length], reason: 'only once, then from the stored position');
  });

  group('deleting a new record around its first upload', () {
    late FakeServer server;
    late SyncEngine engine;

    setUp(() {
      server = FakeServer();
      engine = SyncEngine(db: db, store: store, api: server, onStatus: (_) {});
      addTearDown(engine.dispose);
    });

    Future<String> create(EntityType type, Map<String, dynamic> data) async => (await store.save(type, data, runHooks: false))['id'] as String;
    Future<void> expectGone(EntityType type, String id) async {
      await engine.sync(force: true);
      await engine.resetCursor();
      await engine.sync(force: true);
      expect(await store.get(type, id), isNull, reason: 'a full pull must not bring it back');
      expect(await db.select(db.outbox).get(), isEmpty);
      expect((await db.select(db.records).get()).where((r) => r.dirty), isEmpty);
    }

    for (final (type, data) in [
      (EntityType.note, {'title': 'x', 'entryDate': '2026-01-01'}),
      (EntityType.habitLog, {'habitId': 'h', 'date': '2026-01-01'}),
    ]) {
      test('${type.typeName} deleted while it is being sent stays deleted', () async {
        final id = await create(type, data);
        server.beforeReply = () => store.remove(type, id);
        await engine.sync(force: true);
        expect(server.deleted, {'${type.typeName}/$id'});
        await expectGone(type, id);
      });
    }

    test('deleted after the reply was lost stays deleted', () async {
      final id = await create(EntityType.note, {'title': 'x', 'entryDate': '2026-01-01'});
      server.beforeReply = () async => throw ApiException('connection reset');
      await engine.sync(force: true);
      await store.remove(EntityType.note, id);
      await expectGone(EntityType.note, id);
      expect(server.deleted, {'Note/$id'});
    });

    test('deleted after a failed attempt that never arrived: nothing is uploaded or left to decide', () async {
      final id = await create(EntityType.note, {'title': 'x', 'entryDate': '2026-01-01'});
      server.offline = true;
      await engine.sync(force: true);
      await store.remove(EntityType.note, id);
      server.offline = false;
      await expectGone(EntityType.note, id);
      expect(server.records, isEmpty);
    });

    test('undoing the delete while the upload is in flight keeps the record', () async {
      final id = await create(EntityType.note, {'title': 'x', 'entryDate': '2026-01-01'});
      server.beforeReply = () async {
        final data = (await store.get(EntityType.note, id))!;
        await store.remove(EntityType.note, id);
        await store.save(EntityType.note, data);
      };
      await engine.sync(force: true);
      expect(await db.select(db.outbox).get(), isEmpty);
      expect(server.deleted, isEmpty);
      expect((await store.get(EntityType.note, id))!['title'], 'x');
    });

    test('erasing the device during a sync deletes nothing on the server', () async {
      for (var i = 0; i < 3; i++) {
        await create(EntityType.note, {'title': 'n$i', 'entryDate': '2026-01-01'});
      }
      server.beforeReply = db.wipe;
      await engine.sync(force: true);
      await engine.sync(force: true);
      expect(server.records, hasLength(3));
      expect(server.deleted, isEmpty);
    });
  });

  group('large changes', () {
    late FakeServer server;
    late SyncEngine engine;

    setUp(() {
      server = FakeServer();
      engine = SyncEngine(db: db, store: store, api: server, onStatus: (_) {});
      addTearDown(engine.dispose);
    });

    // Three bytes per character, as in most Indian scripts.
    Future<Map<String, dynamic>> note(String title, int characters) =>
        store.save(EntityType.note, {'title': title, 'entryDate': '2026-01-01', 'content': 'अ' * characters}, runHooks: false);

    test('are split so that no request exceeds the server limit', () async {
      for (var i = 0; i < 12; i++) {
        await note('n$i', 200000);
      }
      await engine.sync(force: true);
      expect(engine.status.phase, SyncPhase.idle, reason: engine.status.message);
      expect(server.records, hasLength(12));
      expect(server.pushCalls, 2);
    });

    test('shrink further when a proxy allows less', () async {
      server.maxBytes = 1024 * 1024;
      for (var i = 0; i < 10; i++) {
        await note('n$i', 100000);
      }
      await engine.sync(force: true);
      expect(engine.status.phase, SyncPhase.idle, reason: engine.status.message);
      expect(server.records, hasLength(10));
    });

    test('a single record that can never fit is set aside and does not block the rest', () async {
      server.maxBytes = 1024 * 1024;
      await note('before', 10);
      final huge = await note('huge', 400000);
      await note('after', 10);
      await engine.sync(force: true);
      expect(engine.status.phase, SyncPhase.idle, reason: engine.status.message);
      expect(server.records.values.map((r) => r['title']), unorderedEquals(['before', 'after']));
      final item = (await db.select(db.outbox).get()).single;
      expect((item.entityId, item.status), (huge['id'], OutboxStatus.rejected));
      expect(item.lastError, contains('too large'));
    });
  });

  test('fixing a rejected change also clears it, so other devices\' edits arrive again', () async {
    final server = FakeServer();
    final engine = SyncEngine(db: db, store: store, api: server, onStatus: (_) {});
    addTearDown(engine.dispose);
    final t = await store.save(EntityType.taskItem, {'title': 'INVALID'});
    final id = t['id'] as String;
    await engine.sync(force: true);
    await store.save(EntityType.taskItem, {...t, 'title': 'Fixed'});
    await engine.sync(force: true);
    expect(await db.select(db.outbox).get(), isEmpty);

    server.editElsewhere('TaskItem', id, {'title': 'laptop'});
    await engine.sync(force: true);
    expect((await store.get(EntityType.taskItem, id))!['title'], 'laptop');
  });

  group('trying a rejected change again', () {
    late FakeServer server;
    late SyncEngine engine;

    setUp(() {
      server = FakeServer()..checkedLinks = {'goalId'};
      engine = SyncEngine(db: db, store: store, api: server, onStatus: (_) {});
      addTearDown(engine.dispose);
    });

    test('sends it once the missing record exists', () async {
      final goal = await store.save(EntityType.goal, {'title': 'INVALID'});
      final task = await store.save(EntityType.taskItem, {'title': 'Task', 'goalId': goal['id']});
      await engine.sync(force: true);
      final rejected = await db.select(db.outbox).get();
      expect(rejected.map((o) => o.status), everyElement(OutboxStatus.rejected));

      await store.save(EntityType.goal, {...goal, 'title': 'Fixed'});
      for (final o in rejected) {
        await engine.retry(o);
      }
      await engine.sync(force: true);
      expect(await db.select(db.outbox).get(), isEmpty);
      expect(server.records['Goal/${goal['id']}']!['title'], 'Fixed');
      expect(server.records['TaskItem/${task['id']}']!['goalId'], goal['id']);
    });

    test('sends the current record, not the old rejected copy', () async {
      final task = await store.save(EntityType.taskItem, {'title': 'INVALID'});
      await engine.sync(force: true);
      final rejected = (await db.select(db.outbox).get()).single;
      await store.save(EntityType.taskItem, {...task, 'title': 'Good'});
      await engine.sync(force: true);

      await engine.retry(rejected);
      await engine.sync(force: true);
      expect(await db.select(db.outbox).get(), isEmpty);
      expect(server.records['TaskItem/${task['id']}']!['title'], 'Good');
    });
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

  // Shared vectors with Repeating_tasks_follow_the_users_own_time_zone in backend/tests/Core360.IntegrationTests/ApiTests.cs.
  for (final (zone, rule, due, expected) in [
    ('Asia/Kolkata', 'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR', '2026-01-09T20:00:00Z', '2026-01-11T20:00:00Z'), // Saturday 01:30 in India, still Friday in UTC
    ('Asia/Kolkata', 'FREQ=MONTHLY', '2026-01-30T20:00:00Z', '2026-02-27T20:00:00Z'), // 31 January to 28 February
    ('Asia/Kolkata', 'FREQ=YEARLY', '2028-02-29T04:30:00Z', '2029-02-28T04:30:00Z'), // leap day
    ('America/New_York', 'FREQ=DAILY', '2026-03-07T14:00:00Z', '2026-03-08T13:00:00Z'), // 09:00 stays 09:00 when the clocks change
    ('America/New_York', 'FREQ=DAILY', '2026-03-07T07:30:00Z', '2026-03-08T07:30:00Z'), // 02:30 does not exist that day: 03:30
  ]) {
    test('repeats follow the calendar in $zone: $rule from $due', () async {
      AppTime.setZone(zone);
      addTearDown(() => AppTime.setZone('Asia/Kolkata'));
      final t = await store.save(EntityType.taskItem, {'title': 'Repeat', 'status': 'todo', 'recurrenceRule': rule, 'dueAtUtc': due});
      await store.save(EntityType.taskItem, {...t, 'status': 'done'});
      final next = (await store.all(EntityType.taskItem)).singleWhere((x) => x['status'] == 'todo');
      expect(DateTime.parse(next['dueAtUtc'] as String), DateTime.parse(expected));
    });
  }

  test('local-only mode seeds default categories once', () async {
    await store.seedDefaults();
    await store.seedDefaults();
    expect(await store.all(EntityType.financialCategory), hasLength(defaultCategories.length));
    expect(await store.all(EntityType.financialAccount), hasLength(1));
  });
}
