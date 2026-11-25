import 'dart:convert';
import 'dart:typed_data';

import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/api_workspace.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/network/api_runner.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/devdesk/api_screens.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Answers every request with a fixed response and remembers what was sent.
class _FakeAdapter implements HttpClientAdapter {
  final sent = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    sent.add(options);
    return ResponseBody.fromString('{"ok":true,"echo":"${options.headers['Authorization'] ?? ''}"}', 201, headers: {
      'content-type': ['application/json'],
      'set-cookie': ['session=abc'],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUpAll(() => AppTime.init());

  test('variables, substitution and request resolution with auth and bodies', () {
    expect(parseVariables('baseUrl=https://api.x\n token = t=1 \nbad'), {'baseUrl': 'https://api.x', 'token': 't=1'});
    final (sub, missing) = substitute('{{baseUrl}}/a/{{ id }}/{{missing}}', {'baseUrl': 'https://h', 'id': '7'});
    expect(sub, 'https://h/a/7/{{missing}}');
    expect(missing, {'missing'});

    final r = resolveRequest({
      'method': 'post',
      'endpoint': '{{baseUrl}}/shows',
      'queryParams': 'q={{term}}\n# comment\npage=1',
      'headers': 'Accept: application/json',
      'bodyType': 'json',
      'body': '{"name":"{{term}}"}',
    }, {'authType': 'bearer', 'authValue': '{{token}}'}, {'baseUrl': 'https://api.example.com', 'term': 'a b', 'token': 'SECRET123'});
    expect((r.method, r.url, r.body, r.missing.isEmpty), ('POST', 'https://api.example.com/shows?q=a+b&page=1', '{"name":"a b"}', true));
    expect(r.headers, [('Accept', 'application/json'), ('Authorization', 'Bearer SECRET123'), ('Content-Type', 'application/json')]);

    final basic = resolveRequest({'endpoint': 'https://h', 'authType': 'basic', 'authValue': '{{cred}}'}, null, {'cred': 'u:p'});
    expect(basic.headers.single, ('Authorization', 'Basic ${base64.encode(utf8.encode('u:p'))}'));
    final key = resolveRequest({'endpoint': 'https://h', 'authType': 'apiKey', 'authKeyName': 'X-Key', 'authValue': '{{k}}', 'bodyType': 'form', 'body': 'a=1\nb=x y'}, null, {'k': 'kk'});
    expect(key.headers, [('X-Key', 'kk'), ('Content-Type', 'application/x-www-form-urlencoded')]);
    expect(key.body, 'a=1&b=x+y');
    expect(resolveRequest({'endpoint': '{{baseUrl}}/x', 'authType': 'none'}, {'authType': 'bearer', 'authValue': '{{token}}'}, const {}).missing, {'baseUrl'});
    expect([isSafeMethod('get'), isSafeMethod('DELETE'), isSafeMethod('PATCH')], [true, false, false]);
  });

  test('masking hides secret values in plain, base64 and URL-encoded form and sensitive headers', () {
    const secret = 'p@ss word!';
    final text = 'url?k=${Uri.encodeQueryComponent(secret)} raw=$secret b64=${base64.encode(utf8.encode(secret))}';
    expect(maskSecrets(text, [secret]), 'url?k=•••• raw=•••• b64=••••');
    expect(maskSecrets('no secrets here', ['ab']), 'no secrets here', reason: 'very short values are not masked');
    expect(maskHeaders([('Authorization', 'Bearer x'), ('X-Trace', 'id-$secret')], [secret]), [('Authorization', '••••'), ('X-Trace', 'id-••••')]);
    expect(prettyBody('{"a":1}'), '{\n  "a": 1\n}');
    expect(prettyBody('not json'), 'not json');
  });

  test('Postman import flattens folders and drops secret values; export keeps secrets out', () {
    final postman = jsonEncode({
      'info': {'name': 'Cinebook', 'schema': 'https://schema.getpostman.com/json/collection/v2.1.0/collection.json'},
      'auth': {'type': 'bearer'},
      'item': [
        {
          'name': 'Shows',
          'item': [
            {
              'name': 'List',
              'request': {'method': 'GET', 'url': {'raw': '{{baseUrl}}/shows?page=1&sort'}, 'header': [{'key': 'Accept', 'value': 'application/json'}, {'key': 'X-Old', 'value': '1', 'disabled': true}]},
            },
            {
              'name': 'Create',
              'request': {'method': 'post', 'url': '{{baseUrl}}/shows', 'body': {'mode': 'raw', 'raw': '{"t":1}', 'options': {'raw': {'language': 'json'}}}},
            },
          ],
        },
        {'name': 'Login', 'request': {'method': 'POST', 'url': '{{baseUrl}}/login', 'body': {'mode': 'urlencoded', 'urlencoded': [{'key': 'user', 'value': 'me'}]}}},
        {'name': 'Broken'},
      ],
      'variable': [{'key': 'baseUrl', 'value': 'https://api.example.com'}, {'key': 'apiToken', 'value': 'leaked-value'}],
    });
    final imp = parsePostman(postman);
    expect((imp.collection['name'], imp.collection['authType'], imp.skipped), ('Cinebook', 'bearer', 1));
    expect(imp.requests.map((r) => '${r['folder']}|${r['method']}|${r['endpoint']}|${r['queryParams']}|${r['bodyType']}'),
        ['Shows|GET|{{baseUrl}}/shows|page=1\nsort=|none', 'Shows|POST|{{baseUrl}}/shows|null|json', 'null|POST|{{baseUrl}}/login|null|form']);
    expect(imp.requests.first['headers'], 'Accept: application/json');
    expect(imp.variables, {'baseUrl': 'https://api.example.com', 'apiToken': ''});
    expect(() => parsePostman('{"name":"x"}'), throwsFormatException);

    final out = exportPostman(imp.collection, imp.requests, environment: {'variables': 'baseUrl=https://api.example.com', 'secretNames': 'token'});
    final json = jsonEncode(out);
    expect(json, isNot(contains('leaked-value')));
    expect((out['variable'] as List).map((v) => (v as Map)['key']), ['baseUrl', 'token']);
    expect(((out['variable'] as List)[1] as Map)['value'], '');
    final again = parsePostman(json);
    expect(again.requests.map((r) => '${r['folder']}|${r['name']}'), ['null|Login', 'Shows|List', 'Shows|Create']); // round trip
  });

  group('device', () {
    late AppDatabase db;
    late LocalStore store;
    late _FakeAdapter adapter;
    late ApiRunner runner;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = LocalStore(db);
      adapter = _FakeAdapter();
      runner = ApiRunner(Dio(BaseOptions(responseType: ResponseType.plain, validateStatus: (_) => true))..httpClientAdapter = adapter);
    });
    tearDown(() => db.close());

    test('runner sends, records a masked history entry on this device only, and trims history', () async {
      final req = await store.save(EntityType.apiRequest, {'collectionId': 'c', 'name': 'Me', 'method': 'GET', 'endpoint': 'https://api.example.com/me', 'authType': 'bearer', 'authValue': '{{token}}'});
      final resolved = resolveRequest(req, null, {'token': 'SECRET-TOKEN-1'});
      final result = await runner.send(resolved);
      expect((result.statusCode, result.body.contains('SECRET-TOKEN-1')), (201, true));
      await ApiRunner.record(store, req, 'env', resolved, result, ['SECRET-TOKEN-1']);
      final run = (await store.all(EntityType.apiRequestRun)).single;
      expect(jsonEncode(run), isNot(contains('SECRET-TOKEN-1')));
      expect(run['requestHeaders'], 'Authorization: ••••');
      expect(run['responseHeaders'], contains('set-cookie: ••••'));
      final outbox = await (db.select(db.outbox)..where((o) => o.entityType.equals('ApiRequestRun'))).get();
      expect(outbox, isEmpty, reason: 'history never syncs');

      for (var i = 0; i < ApiRunner.historyPerRequest + 2; i++) {
        await ApiRunner.record(store, req, null, resolved, result, const []);
      }
      expect((await store.all(EntityType.apiRequestRun)).length, ApiRunner.historyPerRequest);
      expect((await runner.send(const ResolvedRequest('GET', '{{baseUrl}}/x', [], null, {}))).error, contains('not a valid'));
      expect(adapter.sent.length, 1);
    });

    testWidgets('a DELETE asks before sending; cancelling sends nothing', (tester) async {
      final col = await tester.runAsync(() => store.save(EntityType.apiCollection, {'name': 'Admin', 'authType': 'none'}));
      final req = await tester.runAsync(() => store.save(EntityType.apiRequest, {'collectionId': col!['id'], 'name': 'Remove show', 'method': 'DELETE', 'endpoint': 'https://api.example.com/shows/1'}));
      await tester.pumpWidget(ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          localStoreProvider.overrideWithValue(store),
          apiRunnerProvider.overrideWithValue(runner),
          apiSecretsProvider.overrideWithValue(ApiSecrets.memory()),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: ApiRequestScreen(id: req!['id'] as String)),
      ));
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump(const Duration(milliseconds: 500));
      }
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(find.text('Send DELETE request?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(adapter.sent, isEmpty);

      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Send').last);
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(adapter.sent.single.method, 'DELETE');
      expect(find.text('201'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
    });
  });
}
