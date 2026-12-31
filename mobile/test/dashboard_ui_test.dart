import 'package:core360/core/assistant/local_answers.dart';
import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/coming_up.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:core360/core/widgets/card_columns.dart';
import 'package:core360/features/career/career_screens.dart';
import 'package:core360/features/dashboard/dashboard_screen.dart';
import 'package:core360/features/life/life_screens.dart';
import 'package:core360/features/search/search_screen.dart';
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

  Future<DataSnapshot> snapshot() async => DataSnapshot({for (final t in EntityType.values) t: await store.all(t)});

  group('coming up', () {
    final today = DateTime(2026, 3, 10);
    List<String> titles(Map<EntityType, List<Json>> data, {int days = 14}) => [for (final d in comingUp(DataSnapshot(data), today, days: days)) '${AppTime.isoDate(d.date)} ${d.title} (${d.what})'];

    test('collects dates of all modules in order and leaves out what is late, far away, finished or paid', () {
      expect(
        titles({
          EntityType.lifeEvent: [{'id': 'l', 'title': 'Anniversary', 'kind': 'personal', 'eventDate': '2020-03-15', 'repeatsYearly': true}],
          EntityType.infraAsset: [
            {'id': 'a', 'name': 'example.com', 'kind': 'domain', 'status': 'active', 'renewalDate': '2026-03-24'},
            {'id': 'b', 'name': 'old.com', 'kind': 'domain', 'status': 'cancelled', 'renewalDate': '2026-03-12'},
            {'id': 'c', 'name': 'late.com', 'kind': 'domain', 'status': 'active', 'renewalDate': '2026-03-09'},
          ],
          EntityType.loan: [{'id': 'o', 'name': 'Bike'}],
          EntityType.loanPayment: [
            {'id': 'p1', 'loanId': 'o', 'status': 'due', 'dueDate': '2026-03-10', 'amountMinor': 250000},
            {'id': 'p2', 'loanId': 'o', 'status': 'paid', 'dueDate': '2026-03-11', 'amountMinor': 250000},
          ],
          EntityType.exam: [
            {'id': 'e1', 'name': 'AZ-204', 'status': 'preparing', 'examDate': '2026-03-20'},
            {'id': 'e2', 'name': 'Old exam', 'status': 'dropped', 'examDate': '2026-03-20'},
          ],
          EntityType.goal: [
            {'id': 'g', 'title': 'Run 5 km', 'status': 'inProgress', 'targetDate': '2026-03-25'},
            {'id': 'g2', 'title': 'Stopped', 'status': 'abandoned', 'targetDate': '2026-03-12'},
          ],
          EntityType.goalMilestone: [
            {'id': 'm', 'goalId': 'g', 'title': 'Run 3 km', 'isCompleted': false, 'dueDate': '2026-03-12'},
            {'id': 'm2', 'goalId': 'g', 'title': 'Run 1 km', 'isCompleted': true, 'dueDate': '2026-03-12'},
          ],
        }),
        [
          startsWith('2026-03-10 Bike (EMI '),
          '2026-03-12 Run 3 km (Milestone of Run 5 km)',
          '2026-03-15 Anniversary (6 years)',
          '2026-03-20 AZ-204 (Exam)',
          '2026-03-24 example.com (Renewal)',
        ],
      );
    });

    test('an invoice counts until it is paid', () {
      Map<EntityType, List<Json>> data(String status, List<Json> payments) => {
            EntityType.invoice: [{'id': 'i', 'number': 'INV-1', 'status': status, 'dueOn': '2026-03-12'}],
            EntityType.billingLine: [{'id': 'b', 'invoiceId': 'i', 'quantityMilli': 1000, 'unitPriceMinor': 10000, 'amountMinor': 10000, 'taxMinor': 0}],
            EntityType.invoicePayment: payments,
          };
      expect(titles(data('sent', const [])), ['2026-03-12 Invoice INV-1 (Payment expected)']);
      expect(titles(data('draft', const [])), isEmpty);
      expect(titles(data('sent', [{'id': 'p', 'invoiceId': 'i', 'amountMinor': 10000, 'receivedOn': '2026-03-09'}])), isEmpty);
    });

    test('says how far a date is away', () {
      expect([for (final d in [10, 11, 15]) inDays(DateTime(2026, 3, d), today)], ['today', 'tomorrow', 'in 5 days']);
    });
  });

  test('the briefing names open incidents and follow-ups', () async {
    await seedPersonal(store);
    final client = (await store.all(EntityType.client)).first;
    await store.save(EntityType.clientInteraction, {'clientId': client.id, 'channel': 'call', 'occurredAtUtc': AppTime.isoUtc(AppTime.nowUtc()), 'summary': 'Asked for an offer', 'followUpOn': AppTime.isoDate(AppTime.today()), 'followUpDone': false});
    final text = LocalAssistant.briefing(await snapshot(), AppTime.nowUtc()).text;
    expect(text, allOf(contains('**Open incidents:**'), contains('**Follow up:** ${client.str('name')}')));
  });

  for (final (name, size) in [('phone', const Size(360, 740)), ('small phone', const Size(320, 568)), ('tablet', const Size(1100, 800))]) {
    for (final dark in [false, true]) {
      testWidgets('dashboard on a $name (${dark ? 'dark' : 'light'})', (tester) async {
        await tester.runAsync(() async {
          await store.seedDefaults();
          await seedPersonal(store);
        });
        await checkScreens(tester, db, store, {'dashboard': const DashboardScreen()}, dark: dark, size: size);
      });
    }
  }

  for (final dark in [false, true]) {
    testWidgets('goal, task and other pages with checkboxes (${dark ? 'dark' : 'light'})', (tester) async {
      final ids = (await tester.runAsync(() async {
        final ids = await seedPersonal(store);
        await store.save(EntityType.recordLink, {'fromType': EntityType.goal.typeName, 'fromId': ids['goal'], 'toType': EntityType.decisionEntry.typeName, 'toId': ids['decision']});
        await store.save(EntityType.reminder, {'title': 'Renew the insurance', 'category': 'personal', 'remindAtUtc': AppTime.isoUtc(AppTime.nowUtc().add(const Duration(hours: 5))), 'isCompleted': false});
        final roadmap = (await store.all(EntityType.learningRoadmap)).first;
        await store.save(EntityType.roadmapTopic, {'roadmapId': roadmap.id, 'title': 'Services', 'status': 'inProgress', 'sortOrder': 0});
        return {...ids, 'roadmap': roadmap.id};
      }))!;
      await checkScreens(
        tester,
        db,
        store,
        {
          'goal': GoalDetailScreen(id: ids['goal']!),
          'task': TaskDetailScreen(id: ids['task']!),
          'tasks': const TasksScreen(),
          'reminders': const RemindersScreen(),
          'roadmap': RoadmapDetailScreen(id: ids['roadmap']!),
        },
        dark: dark,
        size: const Size(360, 740),
      );
    });
  }

  testWidgets('a goal lists the records linked to it', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ids = (await tester.runAsync(() async {
      final ids = await seedPersonal(store);
      await store.save(EntityType.recordLink, {'fromType': EntityType.decisionEntry.typeName, 'fromId': ids['decision'], 'toType': EntityType.goal.typeName, 'toId': ids['goal']});
      return ids;
    }))!;
    await showScreen(tester, db, store, GoalDetailScreen(id: ids['goal']!));
    await tester.tap(find.text('Move the portal to containers'));
    await settle(tester);
    expect(find.text('opened /life/decisions/${ids['decision']}'), findsOneWidget);
    await closeScreen(tester);
  });

  testWidgets('dashboard without any record', (tester) async => checkScreens(tester, db, store, {'dashboard': const DashboardScreen()}, dark: true, size: const Size(360, 740)));

  testWidgets('cards share two columns, the next one goes to the shorter side and empty ones leave no gap', (tester) async {
    tester.view.physicalSize = const Size(212, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final taps = <int>[];
    Widget card(int i, double height) => GestureDetector(key: ValueKey(i), onTap: () => taps.add(i), child: Container(height: height, color: const Color(0xFF445566)));
    Future<void> show(int columns) => tester.pumpWidget(Directionality(
          textDirection: TextDirection.ltr,
          child: ListView(children: [CardColumns(columns: columns, children: [card(0, 100), const SizedBox.shrink(), card(1, 30), card(2, 40), card(3, 20)])]),
        ));
    List<Rect> places() => [for (var i = 0; i < 4; i++) tester.getRect(find.byKey(ValueKey(i)))];

    await show(2);
    expect(places(), const [Rect.fromLTWH(0, 12, 100, 100), Rect.fromLTWH(112, 12, 100, 30), Rect.fromLTWH(112, 54, 100, 40), Rect.fromLTWH(112, 106, 100, 20)]);
    await tester.tap(find.byKey(const ValueKey(2)));
    expect(taps, [2]);

    await show(1);
    expect(places(), const [Rect.fromLTWH(0, 12, 212, 100), Rect.fromLTWH(0, 124, 212, 30), Rect.fromLTWH(0, 166, 212, 40), Rect.fromLTWH(0, 218, 212, 20)]);
  });

  testWidgets('new cards show the current state and open the right page', (tester) async {
    tester.view.physicalSize = const Size(1200, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => seedPersonal(store));
    await showScreen(tester, db, store, const DashboardScreen());
    for (final label in ['Coming up', 'Net worth', 'Websites and incidents', 'Weekly review', 'Revise what you learned']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    // Resolved incidents are history and do not belong on the dashboard.
    final incidents = (await tester.runAsync(() => store.all(EntityType.serviceIncident)))!;
    final open = incidents.singleWhere((i) => i['status'] != 'resolved');
    expect(find.text(incidents.firstWhere((i) => i['status'] == 'resolved').str('title')), findsNothing);
    await tester.tap(find.text(open.str('title')));
    await settle(tester);
    expect(find.text('opened /dev/incidents/${open.id}'), findsOneWidget);
    await closeScreen(tester);
  });

  testWidgets('search can be limited to development records and opens them', (tester) async {
    final ids = (await tester.runAsync(() => seedPersonal(store)))!;
    await showScreen(tester, db, store, const SearchScreen());
    await tester.tap(find.widgetWithText(ChoiceChip, 'DevDesk'));
    await tester.enterText(find.byType(TextField).first, 'web server');
    await settle(tester);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle(tester);
    await tester.tap(find.text('Web server').last);
    await settle(tester);
    expect(find.text('opened /dev/infra/${ids['server']}'), findsOneWidget);
    await closeScreen(tester);
  });
}
