import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/knowledge_search.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:core360/features/devdesk/knowledge_screens.dart';
import 'package:core360/features/knowledge/graph_screen.dart';
import 'package:core360/features/knowledge/knowledge_hub.dart';
import 'package:core360/features/knowledge/learned_screens.dart';
import 'package:core360/features/knowledge/library_screens.dart';
import 'package:core360/features/knowledge/revision_sheet.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/personal_seed.dart';
import 'support/screen_checks.dart';

void main() {
  setUpAll(AppTime.init);
  late AppDatabase db;
  late LocalStore store;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  Future<Json?> stored(WidgetTester tester, EntityType type, String id) => tester.runAsync<Json?>(() => store.get(type, id));

  group('search', () {
    final s = DataSnapshot({
      EntityType.note: [
        {'id': 'n1', 'kind': 'note', 'title': 'Server setup', 'content': 'Install **nginx** and open port 443.', 'tags': 'Linux, web', 'updatedAtUtc': '2026-01-01T00:00:00Z'},
        {'id': 'n2', 'kind': 'knowledge', 'title': 'Nginx cache', 'content': 'Use proxy_cache for the portal. password: hunter2-secret', 'category': 'Linux', 'updatedAtUtc': '2026-01-03T00:00:00Z'},
      ],
      EntityType.learningEntry: [
        {'id': 'l1', 'topic': 'Reverse proxies', 'details': 'nginx forwards the request', 'updatedAtUtc': '2026-02-01T00:00:00Z'},
      ],
      EntityType.taskItem: [
        {'id': 't1', 'title': 'nginx update'},
      ],
    });

    test('finds all words in any field, title matches first, then the newest', () {
      expect([for (final h in KnowledgeSearch.find(s, 'nginx')) h.record.id], ['n2', 'l1', 'n1']);
      expect([for (final h in KnowledgeSearch.find(s, 'port NGINX')) h.record.id], ['n2', 'n1'], reason: '"port" is part of portal');
      expect(KnowledgeSearch.find(s, 'nginx missing'), isEmpty);
      expect([for (final h in KnowledgeSearch.find(s, 'nginx', type: EntityType.learningEntry)) h.title], ['Reverse proxies']);
    });

    test('filters by tag or category without regard to case', () {
      expect([for (final h in KnowledgeSearch.find(s, '', tag: 'linux')) h.record.id], ['n2', 'n1']);
      expect(KnowledgeSearch.tags(s), [('Linux', 2), ('web', 1)]);
    });

    test('the excerpt is plain text around the match and hides secrets', () {
      expect(KnowledgeSearch.find(s, 'install').single.excerpt, 'Install nginx and open port 443.');
      final secret = KnowledgeSearch.find(s, 'proxy_cache').single.excerpt;
      expect(secret, startsWith('Use proxycache for the portal'));
      expect(secret, isNot(contains('hunter2')));
    });
  });

  test('a revision plans the next one from the answer', () {
    final today = DateTime(2026, 3, 10);
    final entry = {'id': 'e', 'topic': 'TLS', 'learnedOn': '2026-03-03', 'nextRevisionDate': '2026-03-10'};
    final forgotten = revised(EntityType.learningEntry, entry, 20, today), known = revised(EntityType.learningEntry, entry, 100, today);
    expect(forgotten['revisedOn'], '2026-03-10');
    expect(forgotten['selfAssessment'], 1);
    expect(forgotten['nextRevisionDate'], '2026-03-13', reason: 'three days after a weak answer');
    expect(known.date('nextRevisionDate')!.isAfter(DateTime(2026, 3, 17)), isTrue, reason: 'longer than the last interval');
    expect(revised(EntityType.learningTopic, {'id': 't', 'title': 'TLS'}, 80, today), containsPair('assessmentScore', 80));
  });

  Map<String, Widget> screens(Map<String, String> ids) => {
        'hub': const KnowledgeHubScreen(),
        'learned': const LearnedScreen(),
        'learned entry': LearnedDetailScreen(id: ids['learned'] ?? 'none'),
        'library': const LibraryScreen(),
        'book': LibraryItemScreen(id: ids['book'] ?? 'none'),
        'note': KnowledgeDetailScreen(id: ids['basics'] ?? 'none'),
        'graph': const GraphScreen(),
        'graph around a note': GraphScreen(focus: ids['basics']),
      };

  for (final dark in [false, true]) {
    testWidgets('knowledge screens are accessible with data (${dark ? 'dark' : 'light'})', (tester) async {
      final ids = (await tester.runAsync(() => seedPersonal(store)))!;
      await checkScreens(tester, db, store, screens(ids), dark: dark, size: const Size(360, 760));
    });
  }

  testWidgets('knowledge screens work without any record', (tester) async => checkScreens(tester, db, store, screens(const {}), dark: true, size: const Size(320, 640)));

  testWidgets('the hub searches everything and filters by tag', (tester) async {
    tester.view.physicalSize = const Size(800, 3600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => seedPersonal(store));
    await showScreen(tester, db, store, const KnowledgeHubScreen());
    expect(find.text('Due for revision · 2'), findsOneWidget);
    expect(find.text('Designing Data-Intensive Applications'), findsWidgets);

    await tester.enterText(find.byType(TextField), 'container');
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Container basics'), findsOneWidget);
    expect(find.text('Move the portal to containers'), findsOneWidget);
    expect(find.text('Shopping list'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Decision'));
    await tester.pump();
    expect(find.text('Container basics'), findsNothing);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    await tester.tap(find.text('docker · 1'));
    await tester.pump();
    expect(find.text('Container basics'), findsOneWidget);
    expect(find.text('Portal ideas'), findsNothing);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    expect(find.text('Collections'), findsOneWidget);
    await closeScreen(tester);
  });

  testWidgets('the note of today is started once and opened after that', (tester) async {
    await showScreen(tester, db, store, const KnowledgeHubScreen());
    expect(find.text('Start today\'s note'), findsOneWidget);
    expect(await tester.runAsync(() => store.all(EntityType.note)), isEmpty, reason: 'nothing is written before the user saves');
    final note = await tester.runAsync(() => store.save(EntityType.note, {'kind': 'journal', 'title': 'Today', 'content': 'Hello', 'entryDate': AppTime.isoDate(AppTime.today())}));
    await settle(tester);
    expect(find.text('Open today\'s note'), findsOneWidget);
    final s = DataSnapshot({EntityType.note: [note!]});
    expect(dailyNote(s, AppTime.today())?.id, note.id);
    expect(dailyNote(s, AppTime.today().add(const Duration(days: 1))), isNull);
    await closeScreen(tester);
  });

  testWidgets('ticking a checklist line in the reading view is saved', (tester) async {
    final note = (await tester.runAsync(() => store.save(EntityType.note, {'kind': 'note', 'title': 'Trip', 'content': '- [x] Tickets\n- [ ] Passport'})))!;
    await showScreen(tester, db, store, KnowledgeDetailScreen(id: note.id));
    await tester.tap(find.text('Passport'));
    await settle(tester);
    expect((await stored(tester, EntityType.note, note.id))!['content'], '- [x] Tickets\n- [x] Passport');
    await closeScreen(tester);
  });

  testWidgets('a wiki link in a plain note opens the reading view of any note', (tester) async {
    final ids = (await tester.runAsync(() => seedPersonal(store)))!;
    await showScreen(tester, db, store, KnowledgeDetailScreen(id: ids['basics']!));
    await tester.scrollUntilVisible(find.text('Portal ideas'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Portal ideas'));
    await settle(tester);
    expect(find.text('opened /knowledge/notes/${ids['note']}'), findsOneWidget);
    await closeScreen(tester);
  });

  testWidgets('reading progress is limited to the total and finishes the book', (tester) async {
    final ids = (await tester.runAsync(() => seedPersonal(store)))!;
    await showScreen(tester, db, store, LibraryItemScreen(id: ids['book']!));
    expect(find.text('210 of 600 pages'), findsOneWidget);
    await tester.tap(find.text('Update progress'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '601');
    await tester.pump();
    expect(find.text('Enter a number up to 600'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save')).onPressed, isNull);
    await tester.enterText(find.byType(TextField), '600');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await settle(tester);
    final book = (await stored(tester, EntityType.libraryItem, ids['book']!))!;
    expect(book, containsPair('status', 'finished'));
    expect(book, containsPair('finishedOn', AppTime.isoDate(AppTime.today())));
    await closeScreen(tester);
  });

  testWidgets('revising an entry asks how well it was recalled', (tester) async {
    final ids = (await tester.runAsync(() => seedPersonal(store)))!;
    await showScreen(tester, db, store, LearnedDetailScreen(id: ids['learned']!));
    await tester.tap(find.widgetWithText(FilledButton, 'Revise'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Well'));
    await settle(tester);
    final entry = (await stored(tester, EntityType.learningEntry, ids['learned']!))!;
    expect(entry, containsPair('selfAssessment', 4));
    expect(entry, containsPair('revisedOn', AppTime.isoDate(AppTime.today())));
    expect(entry.date('nextRevisionDate')!.isAfter(AppTime.today()), isTrue);
    await closeScreen(tester);
  });

  testWidgets('the graph selects a record, shows its neighbours and has a list', (tester) async {
    await tester.runAsync(() => seedPersonal(store));
    final handle = tester.ensureSemantics();
    await showScreen(tester, db, store, const GraphScreen());
    final node = find.bySemanticsLabel(RegExp(r'^Container basics, Note, \d+ connections'));
    expect(node, findsOneWidget);
    await tester.tap(node);
    await tester.pump();
    expect(find.widgetWithText(ActionChip, 'Kubernetes'), findsOneWidget);
    expect(find.text('Only its surroundings'), findsOneWidget);
    await tester.tap(find.byTooltip('Show as list'));
    await tester.pump();
    expect(find.byType(ExpansionTile), findsWidgets);
    await closeScreen(tester);
    handle.dispose();
  });

  testWidgets('a large graph stays responsive', (tester) async {
    await tester.runAsync(() async {
      for (var i = 0; i < 300; i++) {
        await store.save(EntityType.note, {'kind': 'note', 'title': 'Note $i', 'content': 'See [[Note ${(i * 7 + 1) % 300}]] and [[Note ${i ~/ 3}]].'});
      }
    });
    final watch = Stopwatch()..start();
    await showScreen(tester, db, store, const GraphScreen());
    expect(tester.takeException(), isNull);
    expect(find.textContaining('less connected ones are not shown'), findsOneWidget);
    expect(watch.elapsed, lessThan(const Duration(seconds: 8)));
    await closeScreen(tester);
  });
}
