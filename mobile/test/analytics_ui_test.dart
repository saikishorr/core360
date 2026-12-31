import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:core360/features/analytics/analytics_screens.dart';
import 'package:core360/features/analytics/review_screens.dart';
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

  const screens = <String, Widget>{'analytics': AnalyticsScreen(), 'review': ReviewScreen(), 'reviews': ReviewListScreen()};
  for (final dark in [false, true]) {
    testWidgets('analytics and review are accessible with data (${dark ? 'dark' : 'light'})', (tester) async {
      await tester.runAsync(() => seedPersonal(store));
      await checkScreens(tester, db, store, screens, dark: dark, size: const Size(360, 760));
    });
  }

  testWidgets('analytics and review work without any record', (tester) async => checkScreens(tester, db, store, screens, dark: true, size: const Size(320, 640)));

  testWidgets('a review is saved once per period and its changes can become tasks', (tester) async {
    tester.view.physicalSize = const Size(600, 5200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => seedPersonal(store));
    final tasksBefore = (await tester.runAsync(() => store.all(EntityType.taskItem)))!.length;
    await showScreen(tester, db, store, const ReviewScreen());
    expect(find.text('Completed'), findsOneWidget);

    // Facts are only copied into the answer when the user asks for it.
    final answers = find.byType(TextField);
    expect(answers, findsNWidgets(6));
    expect(tester.widget<TextField>(answers.first).controller!.text, isEmpty);
    await tester.tap(find.text('Add these to my answer').first);
    await tester.pump();
    expect(tester.widget<TextField>(answers.first).controller!.text, contains('- Finished task'));

    await tester.enterText(answers.last, '- Plan the evening before\n- Fewer meetings');
    await tester.tap(find.widgetWithText(ChoiceChip, '4'));
    await tester.pump();
    await tester.tap(find.text('Save review'));
    await settle(tester);
    final (monday, sunday) = (AppTime.today().subtract(Duration(days: AppTime.today().weekday - 1)), AppTime.today().add(Duration(days: 7 - AppTime.today().weekday)));
    Json stored() => {'kind': 'week', 'startDate': AppTime.isoDate(monday), 'endDate': AppTime.isoDate(sunday), 'rating': 4};
    var reviews = (await tester.runAsync(() => store.all(EntityType.periodReview)))!;
    expect(reviews, hasLength(1));
    for (final e in stored().entries) {
      expect(reviews.single[e.key], e.value, reason: e.key);
    }

    await tester.enterText(answers.last, 'Plan the evening before');
    await tester.tap(find.text('Save review'));
    await settle(tester);
    reviews = (await tester.runAsync(() => store.all(EntityType.periodReview)))!;
    expect(reviews, hasLength(1), reason: 'saving again changes the same review');
    expect(reviews.single.str('nextChanges'), 'Plan the evening before');

    await tester.tap(find.text('Turn into tasks'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await settle(tester);
    final tasks = (await tester.runAsync(() => store.all(EntityType.taskItem)))!;
    expect(tasks, hasLength(tasksBefore + 1));
    expect(tasks.where((t) => t['category'] == 'Review').single['title'], 'Plan the evening before');
    await closeScreen(tester);
  });
}
