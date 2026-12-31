import 'dart:convert';
import 'dart:typed_data';

import 'package:core360/core/assistant/ai_context.dart';
import 'package:core360/core/assistant/ai_provider.dart';
import 'package:core360/core/assistant/local_answers.dart';
import 'package:core360/core/auth/token_storage.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _Fake implements HttpClientAdapter {
  _Fake(this.status, this.body, [this.headers = const {}]);

  final int status;
  final Object body;
  final Map<String, List<String>> headers;
  RequestOptions? sent;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    sent = options;
    return ResponseBody.fromString(jsonEncode(body), status, headers: {'content-type': ['application/json'], ...headers});
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUpAll(AppTime.init);

  final now = DateTime.utc(2026, 3, 11, 6); // Wednesday
  final empty = DataSnapshot(const {});
  final data = DataSnapshot({
    EntityType.taskItem: [
      {'id': '1', 'title': 'Fix login', 'status': 'todo', 'priority': 'low', 'dueAtUtc': '2026-03-10T06:00:00Z', 'projectId': 'p'},
      {'id': '2', 'title': 'Someday', 'status': 'todo', 'priority': 'low'},
      {'id': '3', 'title': 'Shipped it', 'status': 'done', 'priority': 'high', 'completedAtUtc': '2026-03-10T06:00:00Z'},
      {'id': '4', 'title': 'Waiting', 'status': 'blocked', 'priority': 'urgent'},
    ],
    EntityType.project: [{'id': 'p', 'name': 'Shop', 'status': 'active'}, {'id': 'q', 'name': 'Calm', 'status': 'active'}],
    EntityType.skill: [{'id': 'k', 'name': 'AWS', 'proficiency': 1, 'targetProficiency': 4}],
    EntityType.studySession: [{'id': 's', 'skillId': 'k', 'startUtc': '2026-03-10T06:00:00Z', 'durationMinutes': 90}],
    EntityType.financialCategory: [{'id': 'f', 'name': 'Food'}],
    EntityType.transaction: [{'id': 't', 'transactionType': 'expense', 'amountMinor': 123400, 'categoryId': 'f', 'merchant': 'Secret Cafe', 'status': 'cleared', 'occurredAtUtc': '2026-03-05T06:00:00Z'}],
    EntityType.note: [{'id': 'n', 'kind': 'journal', 'title': 'Diary', 'content': 'Feeling fine. password=hunter2secret', 'entryDate': '2026-03-10', 'updatedAtUtc': '2026-03-10T06:00:00Z'}],
  });

  group('answers on the phone', () {
    test('without data nothing is made up', () {
      for (final q in suggestedQuestions) {
        final a = LocalAssistant.answer(q, empty, now);
        expect(a.understood, isTrue, reason: q);
        expect(a.actions, isEmpty, reason: q);
        expect(a.text, isNot(matches(RegExp(r'₹[1-9]'))), reason: q);
      }
    });

    test('the example questions use the records', () {
      String ask(String q) => LocalAssistant.answer(q, data, now).text;
      expect(ask('What should I focus on today?'), allOf(contains('Fix login – overdue since 10 Mar'), isNot(contains('Waiting')), isNot(contains('Someday'))));
      expect(ask('What did I accomplish this week?'), allOf(contains('Shipped it'), contains('Tasks completed: 1')));
      expect(ask('What did I accomplish last week?'), 'Nothing is recorded for last week.');
      expect(ask('Give me a summary of last week'), contains('Spending: ₹1,234'));
      expect(ask('How much time did I spend learning AWS?'), contains('**1h 30m**'));
      expect(ask('How much time did I spend learning Linux?'), contains('No study session'));
      expect(ask('Which projects need my attention?'), allOf(contains('Shop: 1 overdue task'), isNot(contains('Calm'))));
      expect(ask('Explain my spending patterns.'), contains('Food: ₹1,234'));
      expect(ask('What technical skills should I improve next?'), contains('AWS (level 1 of 4): 3 levels below target'));
      expect(ask('How much can I safely spend until payday?'), contains('payday'));
      expect(ask("Plan my day around tomorrow's shift"), contains('Thu, 12 Mar'));
    });

    test('a task from chat is only proposed', () {
      final a = LocalAssistant.answer('Add a task to call the bank on Friday', data, now);
      expect(a.actions.single.type, EntityType.taskItem);
      expect(a.actions.single.record['title'], 'Call the bank');
      expect(AppTime.isoDate(AppTime.local(DateTime.parse(a.actions.single.record['dueAtUtc'] as String))), '2026-03-13');
      expect(LocalAssistant.answer('remind me to pay rent on wednesday', data, now).actions.single.record['dueAtUtc'], startsWith('2026-03-18'));
      expect(LocalAssistant.answer('create a task today', data, now).actions.single.record['title'], 'Today');
    });

    test('anything else searches the records and says so', () {
      final a = LocalAssistant.answer('where is the login thing', data, now);
      expect(a.understood, isFalse);
      expect(LocalAssistant.answer('login', data, now).text, contains('Task: Fix login'));
      expect(LocalAssistant.answer('zebra', data, now).links, isEmpty);
    });
  });

  group('what leaves the phone', () {
    test('nothing without permission, only allowed areas with it, and secrets are masked', () {
      expect(AiContext.records(data, const {}, now), isEmpty);
      final tasks = AiContext.records(data, const {AiArea.tasks}, now);
      expect(tasks, contains('Fix login'));
      expect(tasks, isNot(contains('Food')));
      expect(tasks, isNot(contains('Diary')));
      final all = AiContext.records(data, AiArea.values.toSet(), now);
      expect(all, contains('Food'));
      expect(all, isNot(contains('Secret Cafe')));
      expect(all, isNot(contains('hunter2secret')));
      expect(AiContext.message('my api_key=abcdef123456', ''), isNot(contains('abcdef123456')));
    });

    test('settings never contain the key and default to everything off', () async {
      const s = AiSettings();
      expect((s.provider, s.areas.length, s.askBeforeSending), (AiProviderKind.off, 0, true));
      FlutterSecureStorage.setMockInitialValues({});
      final store = SecureStore();
      await AiKeys.write(store, AiProviderKind.claude, ' sk-test ');
      expect(await AiKeys.read(store, AiProviderKind.claude), 'sk-test');
      expect(await AiKeys.read(store, AiProviderKind.compatible), isNull);
      expect(s.copyWith(provider: AiProviderKind.claude).encode(), isNot(contains('sk-test')));
      await AiKeys.clear(store);
      expect(await AiKeys.read(store, AiProviderKind.claude), isNull);
      final round = AiSettings.decode(s.copyWith(provider: AiProviderKind.compatible, areas: {AiArea.goals}, askBeforeSending: false).encode());
      expect((round.provider, round.areas.single, round.askBeforeSending), (AiProviderKind.compatible, AiArea.goals, false));
    });

    test('plain http is limited to private networks', () {
      for (final ok in ['https://api.example.com/v1', 'http://localhost:11434/v1', 'http://192.168.1.5:1234/v1', 'http://10.0.2.2:80', 'http://172.20.0.1']) {
        expect(modelUrlError(ok), isNull, reason: ok);
      }
      for (final bad in ['http://example.com/v1', 'http://10.evil.com', 'http://172.32.0.1', 'ftp://x', 'x', '', 'https://user:pw@host/v1']) {
        expect(modelUrlError(bad), isNotNull, reason: bad);
      }
    });
  });

  group('model requests', () {
    AiClient client(_Fake f) => AiClient(Dio()..httpClientAdapter = f);
    const claude = AiSettings(provider: AiProviderKind.claude);
    const other = AiSettings(provider: AiProviderKind.compatible, model: 'llama', baseUrl: 'http://localhost:11434/v1/');
    const turns = [(user: true, text: 'Hi')];

    test('Claude request and answer', () async {
      final f = _Fake(200, {
        'model': 'claude-opus-5-6',
        'stop_reason': 'end_turn',
        'content': [{'type': 'thinking', 'thinking': ''}, {'type': 'text', 'text': 'Hello'}],
        'usage': {'input_tokens': 12, 'output_tokens': 3},
      });
      final r = await client(f).ask(claude, 'k', system: 'S', turns: turns);
      expect((r.text, r.inputTokens, r.outputTokens, r.cutOff), ('Hello', 12, 3, false));
      expect(f.sent!.uri.toString(), 'https://api.anthropic.com/v1/messages');
      expect(f.sent!.headers['x-api-key'], 'k');
      expect(f.sent!.headers['anthropic-version'], '2026-10-21');
      expect(f.sent!.followRedirects, isFalse);
      final body = f.sent!.data as Map;
      expect(body.keys.toSet(), {'model', 'max_tokens', 'system', 'output_config', 'fallbacks', 'messages'});
      final haiku = _Fake(200, {'stop_reason': 'end_turn', 'content': [{'type': 'text', 'text': 'x'}]});
      await client(haiku).ask(claude.copyWith(claudeModel: 'claude-haiku-5-5'), 'k', system: 'S', turns: turns);
      expect((haiku.sent!.data as Map).containsKey('fallbacks'), isFalse);
      expect(haiku.sent!.headers.containsKey('anthropic-beta'), isFalse);
    });

    test('compatible request and answer', () async {
      final f = _Fake(200, {'choices': [{'message': {'content': 'Hey'}, 'finish_reason': 'length'}], 'usage': {'prompt_tokens': 5, 'completion_tokens': 2}});
      final r = await client(f).ask(other, null, system: 'S', turns: turns);
      expect((r.text, r.cutOff, r.inputTokens), ('Hey', true, 5));
      expect(f.sent!.uri.toString(), 'http://localhost:11434/v1/chat/completions');
      expect(f.sent!.headers.containsKey('Authorization'), isFalse);
    });

    test('failures become clear messages without the key', () async {
      Future<String> fail(_Fake f, {AiSettings s = claude, String? key = 'sk-secret'}) async {
        try {
          await client(f).ask(s, key, system: 'S', turns: turns);
        } on AiException catch (e) {
          expect(e.message, isNot(contains('sk-secret')));
          return e.message;
        }
        return 'no failure';
      }

      expect(await fail(_Fake(401, {})), contains('not accepted'));
      expect(await fail(_Fake(429, {}, {'retry-after': ['20']})), contains('20 seconds'));
      expect(await fail(_Fake(302, {}, {'location': ['https://evil.example']})), contains('redirects'));
      expect(await fail(_Fake(529, {})), contains('not available'));
      expect(await fail(_Fake(400, {'error': {'message': 'api_key=sk-secret is bad'}})), contains('refused'));
      expect(await fail(_Fake(200, {'stop_reason': 'refusal', 'content': <Object>[]})), contains('declined'));
      expect(await fail(_Fake(200, {'unexpected': true})), contains('no answer'));
      expect(await fail(_Fake(200, {}), key: null), contains('API key'));
      expect(await fail(_Fake(200, {}), s: other.copyWith(baseUrl: 'http://example.com')), contains('https'));
    });
  });

  test('proposed records are whitelisted', () {
    final (text, actions) = AiContext.parseActions('''
Here is a plan.

```core360-actions
[{"type":"task","title":"Read VPC docs","due":"2026-03-12","priority":"urgent!!","minutes":45,"id":"1","projectId":"x"},
 {"type":"learningTopic","title":"VPC","area":"magic","exercises":["Create a subnet"]},
 {"type":"reminder","title":"No time"},
 {"type":"transaction","title":"Pay","amountMinor":100},
 {"type":"task"}]
```''', DateTime(2026, 3, 11));
    expect(text, 'Here is a plan.');
    expect(actions.map((a) => a.type), [EntityType.taskItem, EntityType.learningTopic]);
    expect(actions.first.record.keys, unorderedEquals(['title', 'status', 'priority', 'kind', 'sortOrder', 'dueAtUtc', 'estimatedMinutes']));
    expect(actions.first.record['priority'], 'medium');
    expect((actions.last.record['area'], actions.last.record['exercises']), ('other', '[ ] Create a subnet'));
    expect(AiContext.parseActions('```core360-actions\nnot json\n```', DateTime(2026)).$2, isEmpty);
  });
}
