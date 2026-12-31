import 'dart:convert';

import 'package:core360/core/auth/token_storage.dart';
import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/integrations/github.dart';
import 'package:core360/core/integrations/ics.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:core360/features/devdesk/github_section.dart';
import 'package:core360/features/settings/integrations_screen.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'support/screen_checks.dart';

class _MemoryStore extends SecureStore {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

typedef _Answer = (int, Object, Map<String, String>);

/// Answers like api.github.com. [answers] replaces the answer for a path.
class _FakeGitHub implements HttpClientAdapter {
  final sent = <RequestOptions>[];
  final answers = <String, _Answer>{};
  bool offline = false;

  static final _normal = <String, _Answer>{
    '/repos/acme/portal': (200, {'default_branch': 'main', 'private': true, 'archived': false, 'open_issues_count': 9, 'pushed_at': '2026-12-30T10:00:00Z'}, {'github-authentication-token-expiration': '2027-03-01 10:00:00 UTC'}),
    '/repos/acme/portal/commits': (
      200,
      [
        {
          'sha': 'abc',
          'commit': {
            'message': 'Fix login\n\nlong text',
            'committer': {'date': '2026-12-30T09:00:00Z'},
          },
        },
      ],
      const {},
    ),
    '/repos/acme/portal/issues': (
      200,
      [
        {'number': 12, 'title': 'Slow start'},
        {'number': 13, 'title': 'A pull request', 'pull_request': <String, dynamic>{}},
      ],
      const {},
    ),
    '/repos/acme/portal/pulls': (200, [<String, dynamic>{}], {'link': '<https://api.github.com/repositories/1/pulls?state=open&per_page=1&page=2>; rel="next", <https://api.github.com/repositories/1/pulls?state=open&per_page=1&page=3>; rel="last"'}),
    '/repos/acme/portal/releases/latest': (200, {'tag_name': 'v1.4', 'published_at': '2026-12-01T00:00:00Z'}, const {}),
  };

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    sent.add(options);
    if (offline) throw DioException.connectionError(requestOptions: options, reason: 'offline');
    final (status, body, headers) = answers[options.uri.path] ?? _normal[options.uri.path] ?? (404, const {'message': 'Not Found'}, const <String, String>{});
    return ResponseBody.fromString(jsonEncode(body), status, headers: {'content-type': ['application/json'], for (final e in headers.entries) e.key: [e.value]});
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUpAll(AppTime.init);
  late AppDatabase db;
  late LocalStore store;
  late _MemoryStore secure;
  late _FakeGitHub server;
  late GitHubService github;
  const repo = (owner: 'acme', name: 'portal');

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    store = LocalStore(db);
    secure = _MemoryStore();
    server = _FakeGitHub();
    github = GitHubService(db, secure, Dio()..httpClientAdapter = server);
  });
  tearDown(() => db.close());

  Matcher fails(String part) => throwsA(isA<GitHubException>().having((e) => e.message, 'message', contains(part)));

  group('GitHub', () {
    test('only repositories on github.com are accepted', () {
      for (final ok in ['https://github.com/acme/portal', 'https://www.github.com/acme/portal.git', 'git@github.com:acme/portal.git', 'acme/portal', 'https://github.com/acme/portal/tree/main/src']) {
        expect(gitHubRepoOf(ok), repo, reason: ok);
      }
      for (final bad in [null, '', 'portal', 'https://gitlab.com/acme/portal', 'https://github.com.evil.example/acme/portal', 'https://evil.example/?x=github.com/acme/portal', 'https://github.com/acme/..', 'https://user:pass@github.com/acme/portal', 'https://github.com/acme/por tal']) {
        expect(gitHubRepoOf(bad), isNull, reason: '$bad');
      }
    });

    test('nothing is sent until it is switched on', () async {
      await expectLater(github.refresh(repo), fails('switched off'));
      expect(server.sent, isEmpty);
    });

    test('a refresh reads the repository, sends nothing personal and is saved with its time', () async {
      await github.setEnabled(true);
      await github.setToken(' github_pat_secret ');
      final r = await github.refresh(repo);
      expect((r.branch, r.openIssues, r.openPullRequests, r.release, r.isPrivate), ('main', 6, 3, 'v1.4', true));
      expect(r.commits.single.message, 'Fix login');
      expect(r.issues.map((i) => i.title), ['Slow start'], reason: 'pull requests are not listed as issues');
      expect(r.pushedAtUtc, DateTime.utc(2026, 12, 30, 10));

      for (final o in server.sent) {
        expect((o.uri.scheme, o.uri.host, o.method), ('https', 'api.github.com', 'GET'));
        expect(o.uri.path, startsWith('/repos/acme/portal'));
        expect(o.headers['Authorization'], 'Bearer github_pat_secret');
        expect(o.headers['User-Agent'], 'mobile-client');
      }
      final saved = (await github.saved(repo))!;
      expect(saved.toJson(), r.toJson());
      final status = await github.status();
      expect((status.lastError, status.hasToken, status.tokenExpiresUtc), (null, true, DateTime.utc(2027, 3, 1, 10)));
      final everything = (await db.select(db.keyValues).get()).map((k) => k.value).join();
      expect(everything, isNot(contains('github_pat_secret')), reason: 'the token is only in secure storage');
    });

    test('an expired token, missing access, a missing repository and an outage are explained and keep the saved result', () async {
      await github.setEnabled(true);
      await github.refresh(repo);
      for (final (answer, text) in <(_Answer, String)>[
        ((401, const {'message': 'Bad credentials'}, const {}), 'expired'),
        ((403, const <String, dynamic>{}, const {}), 'no access'),
        ((404, const <String, dynamic>{}, const {}), 'A private one needs a token'),
        ((503, const <String, dynamic>{}, const {}), 'not available right now'),
      ]) {
        server.answers['/repos/acme/portal'] = answer;
        await expectLater(github.refresh(repo), fails(text));
        expect((await github.status()).lastError, contains(text));
      }
      server.offline = true;
      await expectLater(github.refresh(repo), fails('cannot be reached'));
      expect((await github.saved(repo))!.release, 'v1.4');
    });

    test('the request limit is respected until it is over', () async {
      await github.setEnabled(true);
      final reset = AppTime.nowUtc().add(const Duration(minutes: 20)).millisecondsSinceEpoch ~/ 1000;
      server.answers['/repos/acme/portal'] = (403, const <String, dynamic>{}, {'x-ratelimit-remaining': '0', 'x-ratelimit-reset': '$reset'});
      await expectLater(github.refresh(repo), fails('request limit'));
      final calls = server.sent.length;
      server.answers.clear();
      await expectLater(github.refresh(repo), fails('request limit'));
      expect(server.sent, hasLength(calls), reason: 'no request while blocked');
      await github.setToken('new');
      expect((await github.refresh(repo)).branch, 'main', reason: 'another token has its own limit');
    });

    test('a renamed repository is followed, but never to another host', () async {
      await github.setEnabled(true);
      await github.setToken('secret');
      server.answers['/repos/acme/old'] = (301, const <String, dynamic>{}, {'location': 'https://api.github.com/repos/acme/portal'});
      for (final sub in ['commits', 'issues', 'pulls', 'releases/latest']) {
        server.answers['/repos/acme/old/$sub'] = (301, const <String, dynamic>{}, {'location': 'https://api.github.com/repos/acme/portal/$sub'});
      }
      expect((await github.refresh((owner: 'acme', name: 'old'))).release, 'v1.4');
      server.sent.clear();
      server.answers['/repos/acme/portal'] = (301, const <String, dynamic>{}, {'location': 'https://evil.example/repos/acme/portal'});
      await expectLater(github.refresh(repo), fails('refused'));
      expect(server.sent.map((o) => o.uri.host).toSet(), {'api.github.com'});
    });

    test('an empty repository and switched off issues are normal answers', () async {
      await github.setEnabled(true);
      server.answers['/repos/acme/portal/commits'] = (409, const <String, dynamic>{}, const {});
      server.answers['/repos/acme/portal/issues'] = (410, const <String, dynamic>{}, const {});
      server.answers['/repos/acme/portal/releases/latest'] = (404, const <String, dynamic>{}, const {});
      server.answers['/repos/acme/portal/pulls'] = (200, const <Object>[], const {});
      final r = await github.refresh(repo);
      expect((r.commits.length, r.issues.length, r.release, r.openPullRequests), (0, 0, null, 0));
    });

    test('disconnecting removes the token and every saved result', () async {
      await github.setEnabled(true);
      await github.setToken('secret');
      await github.refresh(repo);
      await db.setValue('other', 'stays');
      await github.clear();
      expect(secure.values, isEmpty);
      expect((await db.select(db.keyValues).get()).map((k) => k.key), ['other']);
    });
  });

  group('calendar file', () {
    final now = DateTime.utc(2026, 12, 31, 6);
    Json event(String id, String title, String from, String to, [Json extra = const {}]) => {'id': id, 'title': title, 'startUtc': from, 'endUtc': to, ...extra};

    test('has the format calendars expect and only the chosen details', () {
      final events = [
        event('1', 'Dentist; bring papers, card', '2027-01-04T04:30:00Z', '2027-01-04T05:00:00Z', {'location': 'Main street', 'description': 'Private\nreason'}),
        event('2', 'Holiday', '2027-01-04T18:30:00Z', '2027-01-06T18:30:00Z', {'allDay': true}),
        event('3', 'Stand-up', '2027-01-04T04:30:00Z', '2027-01-04T04:45:00Z', {'recurrenceRule': 'FREQ=WEEKLY;BYDAY=MO,TU'}),
        event('4', 'Odd rule', '2027-01-04T04:30:00Z', '2027-01-04T04:45:00Z', {'recurrenceRule': 'FREQ=DAILY\r\nATTACH:http://evil.example'}),
        event('5', 'Birthday', '2027-01-09T18:30:00Z', '2027-01-09T18:30:00Z', {'allDay': true}),
      ];
      final shifts = [
        {'id': 's1', 'startUtc': '2027-01-05T03:30:00Z', 'endUtc': '2027-01-05T12:30:00Z', 'status': 'scheduled'},
        {'id': 's2', 'startUtc': '2027-01-06T03:30:00Z', 'endUtc': '2027-01-06T12:30:00Z', 'status': 'leave'},
      ];
      final text = icsCalendar(events: events, shifts: shifts, nowUtc: now);
      final lines = text.split('\r\n');
      expect((lines.first, lines[lines.length - 2], lines.last), ('BEGIN:VCALENDAR', 'END:VCALENDAR', ''));
      expect(lines, containsAll([r'SUMMARY:Dentist\; bring papers\, card', 'DTSTART:20270104T043000Z', 'DTEND:20270104T050000Z', 'RRULE:FREQ=WEEKLY;BYDAY=MO,TU', 'SUMMARY:Work shift', 'SUMMARY:Leave', 'UID:1@core360', 'DTSTAMP:20261231T060000Z']));
      // In India the holiday runs from 5 to 6 January; the end date is the day after.
      expect(lines, containsAllInOrder(['DTSTART;VALUE=DATE:20270105', 'DTEND;VALUE=DATE:20270107', 'SUMMARY:Holiday']));
      expect(lines, containsAllInOrder(['DTSTART;VALUE=DATE:20270110', 'DTEND;VALUE=DATE:20270111', 'SUMMARY:Birthday']));
      expect(text, isNot(anyOf(contains('Main street'), contains('Private'), contains('evil'))));
      expect(icsCalendar(events: events, nowUtc: now, details: true), allOf(contains('LOCATION:Main street'), contains(r'DESCRIPTION:Private\nreason')));
    });

    test('long and non-Latin titles are folded at 75 bytes without breaking a character', () {
      final title = 'తెలుగు పాఠం – ${'x' * 120}';
      final text = icsCalendar(events: [event('1', title, '2027-01-04T04:30:00Z', '2027-01-04T05:00:00Z')], nowUtc: now);
      expect(text.split('\r\n').every((l) => utf8.encode(l).length <= 75), isTrue);
      expect(text.replaceAll('\r\n ', ''), contains('SUMMARY:$title'));
    });

    test('exports what lies ahead, and recurring events', () {
      final picked = icsSelection([
        event('past', 'a', '2026-12-01T04:30:00Z', '2026-12-01T05:00:00Z'),
        event('running', 'b', '2026-12-31T05:30:00Z', '2026-12-31T07:00:00Z'),
        event('far', 'c', '2027-06-01T04:30:00Z', '2027-06-01T05:00:00Z'),
        event('weekly', 'd', '2026-01-01T04:30:00Z', '2026-01-01T05:00:00Z', {'recurrenceRule': 'FREQ=WEEKLY'}),
      ], const [], now);
      expect(picked.events.map((e) => e.id), ['running', 'weekly']);
    });
  });

  group('screens', () {
    Future<void> show(WidgetTester tester, Widget screen, {bool dark = false}) async {
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store), secureStoreProvider.overrideWithValue(secure), gitHubProvider.overrideWithValue(github)],
        child: MaterialApp.router(
          theme: dark ? AppTheme.dark() : AppTheme.light(),
          routerConfig: GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => screen)], errorBuilder: (_, s) => Scaffold(body: Text('opened ${s.uri}'))),
        ),
      ));
      await settle(tester);
    }

    for (final dark in [false, true]) {
      testWidgets('the integrations screen is accessible and honest (${dark ? 'dark' : 'light'})', (tester) async {
        await checkScreens(tester, db, store, {'integrations': const IntegrationsScreen()}, dark: dark, size: const Size(320, 700));
        tester.view.physicalSize = const Size(700, 3200);
        await show(tester, const IntegrationsScreen(), dark: dark);
        expect(find.text('Not available'), findsNWidgets(4), reason: 'the heading and three services');
        expect(find.text('Google Calendar sync'), findsOneWidget);
        await closeScreen(tester);
      });
    }

    testWidgets('GitHub is switched on, gets a token and can be disconnected', (tester) async {
      tester.view.physicalSize = const Size(700, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await show(tester, const IntegrationsScreen());
      expect(find.text('Add token'), findsNothing);
      await tester.tap(find.text('Use GitHub'));
      await settle(tester);
      await tester.tap(find.text('Add token'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byType(TextField)).obscureText, isTrue);
      await tester.enterText(find.byType(TextField), 'my-token');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await settle(tester);
      expect(secure.values.values, ['my-token']);
      expect(find.textContaining('secure storage'), findsOneWidget);
      await tester.tap(find.text('Disconnect'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Disconnect'));
      await settle(tester);
      expect(secure.values, isEmpty);
      await closeScreen(tester);
    });

    testWidgets('a project shows fresh data with its time, and says when only a saved result is left', (tester) async {
      Future<void> project() => show(tester, const Scaffold(body: SingleChildScrollView(child: GitHubSection(repo: repo))));
      await project();
      expect(find.text('Show commits and issues from GitHub'), findsOneWidget);
      expect(server.sent, isEmpty);

      await tester.runAsync(() => github.setEnabled(true));
      await project();
      expect(find.textContaining('As of '), findsOneWidget);
      expect(find.text('6 open issues'), findsOneWidget);
      expect(find.text('#12 Slow start'), findsOneWidget);
      final calls = server.sent.length;
      await project();
      expect(server.sent, hasLength(calls), reason: 'a fresh result is not fetched again');

      server.offline = true;
      await tester.tap(find.byTooltip('Refresh GitHub data'));
      await settle(tester);
      expect(find.textContaining('Saved result from '), findsOneWidget);
      expect(find.textContaining('cannot be reached. Check your connection. The data below is the saved result.'), findsOneWidget);
      await closeScreen(tester);
    });
  });
}
