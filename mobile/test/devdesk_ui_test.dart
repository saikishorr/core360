import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/knowledge.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/widgets/code_view.dart';
import 'package:core360/features/devdesk/bug_screens.dart';
import 'package:core360/features/devdesk/devdesk_hub.dart';
import 'package:core360/features/devdesk/knowledge_screens.dart';
import 'package:core360/features/devdesk/project_workspace.dart';
import 'package:core360/features/devdesk/snippet_screens.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() => AppTime.init());
  late AppDatabase db;
  late LocalStore store;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  Widget app(Widget home) => ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
        child: MaterialApp(theme: AppTheme.light(), home: home),
      );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  Future<Json> seedProject() async {
    final p = await store.save(EntityType.project, {'name': 'Cinebook', 'status': 'active', 'projectType': 'saas', 'currentVersion': '2.1.0', 'targetDate': AppTime.isoDate(AppTime.today().add(const Duration(days: 2)))});
    await store.save(EntityType.taskItem, {'title': 'Seat map', 'projectId': p['id'], 'kind': 'feature', 'status': 'todo', 'devStage': 'codeReview'});
    await store.save(EntityType.taskItem, {'title': 'Payment retry', 'projectId': p['id'], 'kind': 'task', 'status': 'done', 'devStage': 'completed'});
    await store.save(EntityType.devIssue, {'projectId': p['id'], 'title': 'Double booking', 'severity': 'critical', 'status': 'open'});
    return p;
  }

  testWidgets('DevDesk dashboard shows real counts, bugs and deadlines, and sections can be hidden', (tester) async {
    await tester.runAsync(seedProject);
    late WidgetRef captured;
    await tester.pumpWidget(app(Consumer(builder: (context, ref, _) {
      captured = ref;
      return const DevDeskHubScreen();
    })));
    await settle(tester);
    expect(find.text('Developer workspace'), findsOneWidget);
    expect(find.text('1 critical'), findsOneWidget);
    expect(find.text('1 active · 0 paused · 0 done · 0 archived'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('50%'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('50%'), findsOneWidget);

    await tester.runAsync(() => captured.read(devLayoutProvider.notifier).save([for (final s in DevSection.values) (s, s != DevSection.bugs)]));
    await tester.pump();
    expect(find.text('All bugs'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  });

  testWidgets('task board groups project tasks by workflow stage', (tester) async {
    await tester.runAsync(seedProject);
    final s = await tester.runAsync(() async => DataSnapshot({for (final t in EntityType.values) t: await store.all(t)}));
    await tester.pumpWidget(app(Scaffold(body: DevTaskBoard(snapshot: s!))));
    await tester.pump();
    expect(find.text('Backlog · 0'), findsOneWidget); // Kanban columns scroll sideways
    await tester.tap(find.byTooltip('List'));
    await tester.pump();
    expect(find.text('Code review · 1'), findsOneWidget);
    expect(find.text('Completed · 1'), findsOneWidget);
    expect(find.text('Payment retry'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  });

  testWidgets('bug detail plans exactly one fix task and links it', (tester) async {
    await tester.runAsync(seedProject);
    final bug = (await tester.runAsync(() => store.all(EntityType.devIssue)))!.single;
    await tester.pumpWidget(app(BugDetailScreen(id: bug['id'] as String)));
    await settle(tester);
    expect(find.text('Double booking'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Plan a fix task'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Plan a fix task'));
    await settle(tester);
    await settle(tester);
    final linked = (await tester.runAsync(() => store.get(EntityType.devIssue, bug['id'] as String)))!;
    final task = (await tester.runAsync(() => store.get(EntityType.taskItem, linked['taskItemId'] as String)))!;
    expect((task['title'], task['priority'], task['devStage'], task['projectId']), ('Fix: Double booking', 'urgent', 'planned', bug['projectId']));
    expect(find.text('Plan a fix task'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  });

  testWidgets('snippet detail highlights code, masks secrets and keeps version history', (tester) async {
    final snippet = await tester.runAsync(() => store.save(EntityType.codeSnippet, {'title': 'DB connect', 'language': 'csharp'}));
    final file = await tester.runAsync(() => store.save(EntityType.snippetFile, {'snippetId': snippet!['id'], 'fileName': 'Db.cs', 'content': 'var cs = "Host=x;Password=Hunter2Hunter2";'}));
    await tester.runAsync(() => store.save(EntityType.snippetFile, {...file!, 'content': 'var cs = Environment.GetEnvironmentVariable("DB");'}));
    final revisions = await tester.runAsync(() => store.all(EntityType.snippetRevision));
    expect(revisions!.single['content'], contains('Hunter2'));

    await tester.pumpWidget(app(SnippetDetailScreen(id: snippet!['id'] as String)));
    await settle(tester);
    expect(find.text('Db.cs'), findsWidgets);
    expect(find.byType(CodeBlock), findsOneWidget);
    await tester.tap(find.byTooltip('Version history'));
    await settle(tester);
    expect(find.text('Secrets hidden'), findsOneWidget); // the old version contained a password
    expect(find.textContaining('Hunter2Hunter2'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  });

  testWidgets('knowledge entry resolves [[links]], lists backlinks and offers missing notes', (tester) async {
    final a = await tester.runAsync(() => store.save(EntityType.note, {'kind': 'knowledge', 'knowledgeType': 'errorSolution', 'title': 'CORS 405', 'content': 'Allow OPTIONS. See [[Nginx config]] and [[Missing page]].', 'entryDate': '2026-03-01'}));
    await tester.runAsync(() => store.save(EntityType.note, {'kind': 'knowledge', 'knowledgeType': 'serverConfig', 'title': 'Nginx config', 'content': '```nginx\nlocation / {}\n```', 'entryDate': '2026-03-01'}));
    await tester.runAsync(() => store.save(EntityType.note, {'kind': 'knowledge', 'title': 'Deploy checklist', 'content': 'Watch for [[cors 405]] after deploys.', 'entryDate': '2026-03-01'}));
    await tester.pumpWidget(app(KnowledgeDetailScreen(id: a!['id'] as String)));
    await settle(tester);
    expect(find.text('Error & fix'), findsOneWidget);
    expect(find.text('Missing linked notes'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'Missing page'), findsOneWidget);
    expect(find.text('Deploy checklist'), findsOneWidget); // backlink (case-insensitive)
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  });

  test('markdown and wiki-link parsing', () {
    final blocks = parseMarkdown('# Fix\n\nRun `npm ci` then:\n- step **one**\n2. two\n> note\n```sql\nSELECT 1;\n```\n---\ntail line\nmore');
    expect(blocks.map((b) => '$b'), ['heading1:Fix', 'paragraph:Run `npm ci` then:', 'bullet:step **one**', 'numbered2:two', 'quote:note', 'code[sql]:SELECT 1;', 'rule:', 'paragraph:tail line more']);
    expect(parseInline('a `x` [[B]] [c](http://d) **e** *f*').map((s) => '$s'), ['text:a ', 'code:x', 'text: ', 'wiki:B→B', 'text: ', 'link:c→http://d', 'text: ', 'bold:e', 'text: ', 'italic:f']);
    expect(Knowledge.links('[[A]] and [[a]] and [[ B ]]'), ['A', 'B']);
    final notes = [
      {'id': '1', 'title': 'A', 'content': '[[b]]', 'updatedAtUtc': '2026-01-01T00:00:00Z'},
      {'id': '2', 'title': 'B', 'content': '', 'updatedAtUtc': '2026-01-01T00:00:00Z'},
    ];
    expect(Knowledge.backlinks(notes, notes[1]).map((n) => n['id']), ['1']);
    expect(Knowledge.resolve(notes, ' a ')?['id'], '1');
  });

  test('snippet search matches title, tags and code; favourites sort first', () {
    final s = DataSnapshot({
      EntityType.codeSnippet: [
        {'id': 'a', 'title': 'Zip folder', 'language': 'powershell', 'tags': 'files'},
        {'id': 'b', 'title': 'Upsert', 'language': 'sql', 'isFavorite': true},
      ],
      EntityType.snippetFile: [
        {'id': 'f', 'snippetId': 'b', 'fileName': 'upsert.sql', 'content': 'INSERT ... ON CONFLICT DO UPDATE'},
      ],
    });
    expect(filterSnippets(s).map((x) => x['id']), ['b', 'a']);
    expect(filterSnippets(s, query: 'on conflict').map((x) => x['id']), ['b']);
    expect(filterSnippets(s, query: 'files zip').map((x) => x['id']), ['a']);
    expect(filterSnippets(s, language: 'sql', favouritesOnly: true).map((x) => x['id']), ['b']);
    expect(fileLanguage({'fileName': 'x.py'}, {'language': 'sql'}), 'python');
    expect(fileLanguage({'fileName': 'README'}, {'language': 'sql'}), 'sql');
  });
}
