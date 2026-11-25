import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/devdesk.dart';
import 'package:core360/core/domain/secrets.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/domain/snippets.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shared vectors with backend/tests/Core360.UnitTests/DevDeskTests.cs.
void main() {
  setUpAll(() => AppTime.init());

  test('workflow keeps stage and status consistent', () {
    const vectors = [
      (null, null, 'testing', 'todo', 'testing', 'inProgress'),
      ('planned', 'todo', 'planned', 'done', 'completed', 'done'),
      ('completed', 'done', 'completed', 'todo', 'planned', 'todo'),
      ('codeReview', 'inProgress', 'codeReview', 'todo', 'planned', 'todo'),
      ('backlog', 'todo', 'backlog', 'inProgress', 'inProgress', 'inProgress'),
      ('testing', 'inProgress', 'testing', 'blocked', 'testing', 'blocked'),
      ('testing', 'blocked', 'completed', 'blocked', 'completed', 'done'),
      ('testing', 'blocked', 'codeReview', 'blocked', 'codeReview', 'blocked'),
      (null, null, null, 'todo', null, 'todo'),
      ('planned', 'todo', 'completed', 'archived', 'completed', 'archived'),
      ('planned', 'done', 'planned', 'done', 'planned', 'todo'),
      (null, 'todo', 'backlog', 'todo', 'backlog', 'todo'),
    ];
    for (final (ps, pst, s, st, es, est) in vectors) {
      expect(DevWorkflow.normalize(ps, pst, s, st), (es, est), reason: '$ps/$pst → $s/$st');
    }
  });

  test('issue timestamps follow status', () {
    final now = DateTime.utc(2026, 3, 11, 10);
    final e = <String, dynamic>{'status': 'resolved'};
    IssueRules.normalize(e, now);
    expect((e['reportedAtUtc'], e['resolvedAtUtc'], e['closedAtUtc']), (AppTime.isoUtc(now), AppTime.isoUtc(now), null));
    e['status'] = 'closed';
    IssueRules.normalize(e, now.add(const Duration(hours: 1)));
    expect((e['resolvedAtUtc'], e['closedAtUtc']), (AppTime.isoUtc(now), AppTime.isoUtc(now.add(const Duration(hours: 1)))));
    e['status'] = 'reopened';
    IssueRules.normalize(e, now.add(const Duration(hours: 2)));
    expect((e['resolvedAtUtc'], e['closedAtUtc']), (null, null));
    e['status'] = 'verified';
    IssueRules.normalize(e, now.add(const Duration(hours: 3)));
    expect((e['resolvedAtUtc'], e['closedAtUtc']), (AppTime.isoUtc(now.add(const Duration(hours: 3))), null));
  });

  test('bug statistics', () {
    final issues = [
      {'severity': 'critical', 'status': 'open', 'reportedAtUtc': '2026-03-01T00:00:00Z'},
      {'severity': 'high', 'status': 'inProgress', 'reportedAtUtc': '2026-03-02T00:00:00Z'},
      {'severity': 'medium', 'status': 'resolved', 'reportedAtUtc': '2026-03-10T10:00:00Z', 'resolvedAtUtc': '2026-03-11T10:31:00Z'},
      {'severity': 'low', 'status': 'closed', 'reportedAtUtc': '2026-02-01T00:00:00Z', 'resolvedAtUtc': '2026-02-02T00:00:00Z', 'closedAtUtc': '2026-02-03T00:00:00Z'},
      {'severity': 'critical', 'status': 'reopened', 'reportedAtUtc': '2026-03-05T00:00:00Z'},
      {'severity': 'critical', 'status': 'open', 'reportedAtUtc': '2026-03-05T00:00:00Z', 'isDeleted': true},
    ];
    final r = BugStats.compute(issues, DateTime.utc(2026, 3, 31));
    expect((r.total, r.open, r.criticalOpen, r.resolvedInWindow, r.averageResolutionMinutes, r.reopened), (5, 3, 2, 1, 1455, 1));
    expect([for (final s in issueSeverities) r.openBySeverity[s]], [0, 0, 1, 2]);
    expect(BugStats.compute([issues[0]], DateTime.utc(2026, 3, 31)).averageResolutionMinutes, isNull);
  });

  test('progress excludes epics and archived and is null without tasks', () {
    final tasks = [
      {'kind': 'feature', 'status': 'done'},
      {'kind': 'task', 'status': 'todo'},
      {'kind': 'task', 'status': 'archived'},
      {'kind': 'epic', 'status': 'todo'},
      {'kind': 'bug', 'status': 'inProgress'},
    ];
    expect(DevDeskMath.progressPercent(tasks), 33);
    expect(DevDeskMath.progressPercent(const []), isNull);
  });

  test('deadlines include overdue and sort by date then title', () {
    final items = [
      DeadlineItem('task', '1', 'B', null, DateTime(2026, 3, 12)),
      DeadlineItem('milestone', '2', 'A', null, DateTime(2026, 3, 12)),
      DeadlineItem('project', '3', 'Z', null, DateTime(2026, 3, 5)),
      DeadlineItem('task', '4', 'Far', null, DateTime(2026, 3, 30)),
      DeadlineItem('task', '5', 'Edge', null, DateTime(2026, 3, 24)),
    ];
    expect(DevDeskMath.deadlines(items, DateTime(2026, 3, 10)).map((d) => d.title), ['Z', 'A', 'B', 'Edge']);
  });

  group('device store', () {
    late AppDatabase db;
    late LocalStore store;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = LocalStore(db);
    });
    tearDown(() => db.close());

    test('saving a dev task applies the workflow, a planner tick completes the stage, and the summary counts it', () async {
      final project = await store.save(EntityType.project, {'name': 'ChitLAN', 'status': 'active', 'targetDate': AppTime.isoDate(AppTime.today().add(const Duration(days: 3)))});
      final t = await store.save(EntityType.taskItem, {'title': 'Peer discovery', 'projectId': project['id'], 'status': 'todo', 'devStage': 'testing', 'kind': 'feature'});
      expect((t['status'], t['devStage']), ('inProgress', 'testing'));
      final ticked = await store.save(EntityType.taskItem, {...t, 'status': 'done'});
      expect((ticked['devStage'], ticked['completedAtUtc'] != null), ('completed', true));
      final personal = await store.save(EntityType.taskItem, {'title': 'Groceries', 'status': 'todo'});
      expect(personal['devStage'], isNull);

      final bug = await store.save(EntityType.devIssue, {'projectId': project['id'], 'title': 'Crash', 'severity': 'critical', 'status': 'open'});
      expect(bug['reportedAtUtc'], isNotNull);
      await store.save(EntityType.devIssue, {...bug, 'status': 'resolved'});
      await store.save(EntityType.taskItem, {'title': 'Handshake', 'projectId': project['id'], 'status': 'todo', 'devStage': 'backlog'});

      final s = DataSnapshot({for (final type in EntityType.values) type: await store.all(type)});
      final sum = DevDeskMath.summary(s, AppTime.today(), AppTime.nowUtc());
      expect((sum.counts.total, sum.counts.active, sum.pendingTasks, sum.tasksByStage['backlog']), (1, 1, 1, 1));
      expect((sum.bugs.total, sum.bugs.open, sum.bugs.resolvedInWindow), (1, 0, 1));
      expect(sum.deadlines.single.kind, 'project');
      expect(DevDeskMath.progressPercent(s[EntityType.taskItem].where((x) => x['projectId'] == project['id'])), 50);
    });

    test('changing a snippet file keeps the previous version once', () async {
      final snippet = await store.save(EntityType.codeSnippet, {'title': 'Retry', 'language': 'csharp'});
      final f = await store.save(EntityType.snippetFile, {'snippetId': snippet['id'], 'fileName': 'Retry.cs', 'content': 'v1'});
      final f2 = await store.save(EntityType.snippetFile, {...f, 'content': 'v2'});
      await store.save(EntityType.snippetFile, {...f2, 'fileName': 'Retry2.cs'}); // same content: no new version
      final revisions = await store.all(EntityType.snippetRevision);
      expect(revisions.map((r) => (r['content'], r['fileName'], r['snippetFileId'])), [('v1', 'Retry.cs', f['id'])]);
    });
  });

  test('syntax highlighter tokenises keywords, strings, comments and numbers', () {
    String kinds(String code, String lang) => highlight(code, lang).where((t) => t.kind != TokenKind.plain).join(' ');
    expect(kinds('var x = "a\\"b"; // done', 'csharp'), 'keyword:var string:"a\\"b" comment:// done');
    expect(kinds('SELECT id FROM users WHERE n > 10 -- top', 'sql'), 'keyword:SELECT keyword:FROM keyword:WHERE number:10 comment:-- top');
    expect(kinds('final List<int> xs = [0x1F];', 'dart'), 'keyword:final type:List keyword:int number:0x1F');
    expect(kinds('def f(): return None # hi', 'python'), 'keyword:def keyword:return keyword:None comment:# hi');
    expect(kinds(r'echo "$HOME" $PATH', 'bash'), r'keyword:echo string:"$HOME" type:$PATH');
    expect(kinds('<div class="a"><!-- c --></div>', 'html'), 'keyword:<div string:"a" comment:<!-- c --> keyword:</div');
    expect(kinds('a1 = 2', 'python'), 'number:2', reason: 'digits inside identifiers are not numbers');
    expect(highlight('x', 'brainfuck').single.kind, TokenKind.plain);
    expect(highlight('"unterminated\nnext', 'javascript').first.text, '"unterminated');
    expect(highlight('a/* never closed', 'css').last.kind, TokenKind.comment);
    expect([languageFor('Retry.cs'), languageFor('ts'), languageFor('ps1'), languageFor('weird')], ['csharp', 'typescript', 'powershell', 'text']);
    final code = 'int a = 1; /* x */ "s"';
    expect(highlight(code, 'java').map((t) => t.text).join(), code, reason: 'tokens cover the input exactly');
  });

  test('secret scanner finds and masks credentials but not ordinary text', () {
    const text = 'Server=db;User Id=app;Password=Sup3rS3cret!;\nAuthorization: Bearer abcdefghijklmnop1234\nkey AKIAABCDEFGHIJKLMNOP and api_key: "zz9988776655"';
    expect(SecretScanner.kinds(text), ['Connection string password', 'Bearer token', 'AWS access key', 'Password or key assignment']);
    final masked = SecretScanner.mask(text);
    expect(masked, isNot(contains('Sup3rS3cret')));
    expect(masked, contains('Password=Su••••••'));
    expect(masked, isNot(contains('AKIAABCDEFGHIJKLMNOP')));
    expect(SecretScanner.hasSecrets('postgres://admin:hunter22@localhost/db'), isTrue);
    expect(SecretScanner.hasSecrets('-----BEGIN OPENSSH PRIVATE KEY-----\nabc\n-----END OPENSSH PRIVATE KEY-----'), isTrue);
    expect(SecretScanner.hasSecrets('The password field must be at least 8 characters.'), isFalse);
    expect(SecretScanner.hasSecrets('SELECT * FROM users WHERE token_count > 5'), isFalse);
  });
}
