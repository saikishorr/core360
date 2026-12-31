import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/life/decision_screens.dart';
import 'package:core360/features/life/timeline_screen.dart';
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

  test('outcome averages need at least three rated decisions', () {
    Json d(int? rating, int confidence) => {'actualOutcome': 'x', 'outcomeRating': rating, 'confidence': confidence};
    expect(decisionOutcomes([d(3, 5), d(4, 5), d(null, 5)]), isNull);
    final o = decisionOutcomes([d(3, 5), d(4, 4), d(5, 5), d(2, 1), {'outcomeRating': 1}])!;
    expect((o.rated, o.all, o.confident), (4, 3.5, 4.0));
    expect(decisionOutcomes([d(3, 1), d(4, 2), d(5, 5)])!.confident, isNull);
  });

  Map<String, Widget> screens(String decision) => {'decisions': const DecisionsScreen(), 'decision': DecisionScreen(id: decision), 'timeline': const TimelineScreen(), 'career timeline': const TimelineScreen(career: true)};

  for (final dark in [false, true]) {
    testWidgets('decisions and timeline are accessible with data (${dark ? 'dark' : 'light'})', (tester) async {
      final ids = (await tester.runAsync(() => seedPersonal(store)))!;
      // High enough that no year heading reaches under the add button: the contrast check would measure the button.
      await checkScreens(tester, db, store, screens(ids['decision']!), dark: dark, size: const Size(360, 820));
    });
  }

  testWidgets('decisions and timeline work without any record', (tester) async => checkScreens(tester, db, store, screens('none'), dark: true, size: const Size(320, 640)));

  testWidgets('a due decision is reviewed against its expectation', (tester) async {
    final ids = (await tester.runAsync(() => seedPersonal(store)))!;
    await showScreen(tester, db, store, DecisionScreen(id: ids['decision']!));
    expect(find.text('Time to look back'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Review'));
    await tester.pumpAndSettle();
    expect(find.text('Deployments in ten minutes.'), findsWidgets);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save review')).onPressed, isNull, reason: 'an outcome is needed');
    await tester.enterText(find.byType(TextField), 'Deployments take eight minutes.');
    await tester.tap(find.text('Better'));
    await tester.pump();
    await tester.tap(find.text('Save review'));
    await settle(tester);
    final d = (await tester.runAsync<Json?>(() => store.get(EntityType.decisionEntry, ids['decision'])))!;
    expect(d, containsPair('actualOutcome', 'Deployments take eight minutes.'));
    expect(d, containsPair('outcomeRating', 4));
    expect(d, containsPair('reviewedOn', AppTime.isoDate(AppTime.today())));
    expect(find.text('Time to look back'), findsNothing);
    await closeScreen(tester);
  });

  testWidgets('the timeline mixes own events with records of other modules', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => seedPersonal(store));
    await showScreen(tester, db, store, const TimelineScreen());
    expect(find.text('Passed the cloud exam'), findsOneWidget);
    expect(find.text('Joined Example Systems'), findsOneWidget);
    expect(find.text('Cut the deployment time in half'), findsOneWidget);
    expect(find.textContaining('in 12 days'), findsOneWidget);
    expect(find.textContaining('₹'), findsNothing, reason: 'amounts are not shown on the timeline');
    await tester.tap(find.text('Career'));
    await tester.pump();
    expect(find.text('Passed the cloud exam'), findsNothing);
    expect(find.text('Joined Example Systems'), findsOneWidget);
    await closeScreen(tester);
  });
}
