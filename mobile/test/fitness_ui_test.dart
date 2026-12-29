import 'dart:convert';

import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/fitness.dart';
import 'package:core360/core/domain/fitness_data.dart';
import 'package:core360/core/domain/fitness_seed.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:core360/features/fitness/diet_screens.dart';
import 'package:core360/features/fitness/fitness_screens.dart';
import 'package:core360/features/fitness/player_screen.dart';
import 'package:core360/features/home_widgets/home_widget_sync.dart';
import 'package:core360/features/onboarding/starter_import.dart';
import 'package:core360/features/reports/report_exports.dart';
import 'package:core360/features/reports/reports_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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

  Future<DataSnapshot> snapshot() async => DataSnapshot({for (final t in EntityType.values) t: await store.all(t)});

  Future<void> setUpFitness() async {
    await FitnessSeed.run(store, 'ui');
    await store.save(EntityType.planningProfile, {
      'fitnessGoal': 'gain',
      'sleepTargetMinutes': 480,
      'sex': 'male',
      'birthYear': 2001,
      'heightCm': 170,
      'activityLevel': 'moderate',
      'calorieSurplusKcal': 400,
      'proteinPerKg': 1.8,
      'fatPercent': 25,
      'fitnessSafetyAcknowledgedAtUtc': '2026-11-01T00:00:00Z',
    });
    await store.save(EntityType.healthRecord, {'date': AppTime.isoDate(AppTime.today().subtract(const Duration(days: 1))), 'metric': 'weight', 'value': 60, 'unit': 'kg'});
  }

  Widget app(Widget home, {bool dark = false}) => ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
    child: MaterialApp(theme: dark ? AppTheme.dark() : AppTheme.light(), home: home),
  );

  Future<void> settle(WidgetTester tester, [int rounds = 3]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  for (final reduced in [false, true]) {
    testWidgets('player illustrations, rest preview, instructions pause and resume (reduced=$reduced)', (tester) async {
      if (reduced) {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
      }
      await tester.runAsync(setUpFitness);
      final snap = (await tester.runAsync(snapshot))!;
      final routine = snap[EntityType.workoutRoutine].firstWhere((r) => r['name'] == 'Burn 100 Calories');
      final summary = RoutineSummary.of(snap, routine);
      final now = AppTime.nowUtc();
      final st = PlayerClock.next(PlayerClock.start(summary.timeline, now), summary.timeline, now);
      await tester.runAsync(() => PlayerStore.save(db, {'routineId': routine.id, 'startedAtUtc': AppTime.isoUtc(now), 'state': st.toJson(), 'results': {}}));
      await tester.pumpWidget(
        app(
          MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: const WorkoutPlayerScreen(),
          ),
        ),
      );
      await settle(tester);
      expect(find.byType(ExerciseIllustration), findsOneWidget);
      expect(find.textContaining('Drive knees to hip height'), findsOneWidget);
      expect(find.byKey(ValueKey(reduced ? 'exercise-static-pair' : 'exercise-motion')), findsOneWidget);
      await tester.ensureVisible(find.text('How to do it'));
      await tester.tap(find.text('How to do it'));
      await settle(tester);
      expect(find.text('1. Drive knees to hip height'), findsOneWidget);
      final saved = (await tester.runAsync(() => PlayerStore.load(db)))!;
      expect((saved['state'] as Map)['paused'], isTrue);
      await tester.tap(find.byTooltip('Close instructions'));
      await settle(tester);
      expect(find.byTooltip('Resume'), findsOneWidget);
      await tester.tap(find.byTooltip('Resume'));
      await settle(tester);
      final resumed = (await tester.runAsync(() => PlayerStore.load(db)))!;
      expect((resumed['state'] as Map)['paused'], isFalse);
      await tester.tap(find.byTooltip('Skip'));
      await settle(tester);
      expect(find.textContaining('Up next: Jumping Jacks'), findsOneWidget);
      final picture = tester.widget<ExerciseIllustration>(find.byType(ExerciseIllustration));
      expect(picture.illustrationKey, 'exercise:jumping-jacks');
      expect(picture.animate, isFalse);
      expect(find.text('Arms overhead as feet go wide'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('timed per-side picture follows the existing midpoint switch', (tester) async {
    await tester.runAsync(setUpFitness);
    final snap = (await tester.runAsync(snapshot))!;
    final routine = snap[EntityType.workoutRoutine].firstWhere((r) => r['name'] == 'Burn 100 Calories');
    final summary = RoutineSummary.of(snap, routine);
    await tester.runAsync(() => store.save(EntityType.routineStep, {...summary.steps.first, 'isPerSide': true}));
    final now = AppTime.nowUtc();
    final st = PlayerClock.next(PlayerClock.start(summary.timeline, now), summary.timeline, now.subtract(const Duration(seconds: 20)));
    await tester.runAsync(() => PlayerStore.save(db, {'routineId': routine.id, 'startedAtUtc': AppTime.isoUtc(now), 'state': st.toJson(), 'results': {}}));
    await tester.pumpWidget(app(const WorkoutPlayerScreen()));
    await settle(tester);
    expect(find.text('Right side - switch sides'), findsOneWidget);
    expect(tester.widget<ExerciseIllustration>(find.byType(ExerciseIllustration)).mirrored, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('first fitness launch asks for a goal', (tester) async {
    await tester.pumpWidget(app(const FitnessHubScreen()));
    await settle(tester);
    expect(find.text('Increase weight'), findsOneWidget);
    expect(find.text('Decrease weight'), findsOneWidget);
    expect(await store.all(EntityType.planningProfile), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('changing an existing goal requires confirmation and cancel preserves it', (tester) async {
    await tester.runAsync(setUpFitness);
    await tester.pumpWidget(app(const FitnessSetupScreen()));
    await settle(tester);
    await tester.ensureVisible(find.text('Decrease weight'));
    await tester.tap(find.text('Decrease weight'));
    await tester.pump();
    await tester.scrollUntilVisible(find.text('Save and plan my week'), 350, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Save and plan my week'));
    await tester.pumpAndSettle();
    expect(find.text('Change fitness goal?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    final profile = (await tester.runAsync(() => store.all(EntityType.planningProfile)))!.single;
    expect(profile['fitnessGoal'], 'gain');
    await tester.pumpWidget(const SizedBox());
  });

  for (final dark in [false, true]) {
    testWidgets('fitness and diet screens meet tap-target, label and contrast guidelines (${dark ? 'dark' : 'light'})', (tester) async {
      await tester.runAsync(setUpFitness);
      final s = (await tester.runAsync(snapshot))!;
      final burn = s[EntityType.workoutRoutine].firstWhere((r) => r['name'] == 'Burn 100 Calories');
      final copy = (await tester.runAsync(() => duplicateRoutine(store, s, s[EntityType.workoutRoutine].firstWhere((r) => r['name'] == 'Full Body A'))))!;
      final handle = tester.ensureSemantics();
      final screens = <Widget>[
        const FitnessHubScreen(),
        const FitnessSetupScreen(),
        RoutineDetailScreen(id: burn.id),
        RoutineBuilderScreen(id: copy),
        const TrainingScheduleScreen(),
        const EquipmentScreen(),
        const ExerciseLibraryScreen(),
        const WorkoutSessionsScreen(),
        const TodayPlateScreen(),
        const MealPlanScreen(),
        const GroceryScreen(),
        const FoodsScreen(),
        const LogFoodScreen(),
        WorkoutPlayerScreen(routineId: burn.id),
      ];
      for (final screen in screens) {
        await tester.pumpWidget(app(screen, dark: dark));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: '${screen.runtimeType} threw');
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: '${screen.runtimeType} tap targets');
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: '${screen.runtimeType} labels');
        await expectLater(tester, meetsGuideline(textContrastGuideline), reason: '${screen.runtimeType} contrast');
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(() => db.removeValue(PlayerStore.key));
      handle.dispose();
    });
  }

  testWidgets('routine card shows 10:15 + 10 s get ready and a kcal estimate, not a fixed 100', (tester) async {
    await tester.runAsync(setUpFitness);
    await tester.pumpWidget(app(const FitnessHubScreen()));
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Burn 100 Calories'), 250, scrollable: find.byType(Scrollable).first);
    expect(find.text('10:15 + 10 s get ready'), findsOneWidget);
    expect(find.textContaining('kcal estimate'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the player restores a killed session from the wall clock and saves it with a workout log', (tester) async {
    await tester.runAsync(setUpFitness);
    final s = (await tester.runAsync(snapshot))!;
    final burn = s[EntityType.workoutRoutine].firstWhere((r) => r['name'] == 'Burn 100 Calories');
    final summary = RoutineSummary.of(s, burn);
    // Started 190 s ago with a 70 s pause in the first rest, then the process was killed.
    final now = AppTime.nowUtc();
    final t0 = now.subtract(const Duration(seconds: 190));
    var st = PlayerClock.start(summary.timeline, t0);
    st = PlayerClock.pause(st, summary.timeline, t0.add(const Duration(seconds: 50)));
    st = PlayerClock.resume(st, t0.add(const Duration(seconds: 120)));
    await tester.runAsync(
      () => PlayerStore.save(db, {
        'routineId': burn.id,
        'routineName': 'Burn 100 Calories',
        'startedAtUtc': AppTime.isoUtc(t0),
        'setsDelta': 0,
        'state': st.toJson(),
        'results': {
          '1': {'actualSeconds': 30},
        },
      }),
    );

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('home')),
          routes: [GoRoute(path: 'player', builder: (_, _) => const WorkoutPlayerScreen())],
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
        child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
      ),
    );
    router.push('/player');
    await settle(tester);
    // Jumping Jacks 125–155, rest 155–170, Mountain Climber 170–200 → Mountain Climber with ~10 s left.
    expect(find.text('Mountain Climber'), findsOneWidget);
    expect(find.textContaining('Drive knees to chest'), findsOneWidget);

    await tester.tap(find.byTooltip('Pause'));
    await settle(tester, 1);
    expect(find.text('Paused'), findsOneWidget);

    await tester.tap(find.text('End workout'));
    await settle(tester, 1);
    await tester.tap(find.text('End'));
    await settle(tester);
    expect(find.text('Workout ended'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Save session'), 300, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Save session'));
    await settle(tester);

    final sessions = (await tester.runAsync(() => store.all(EntityType.workoutSession)))!;
    expect(sessions, hasLength(1));
    final session = sessions.single;
    expect(session['status'], 'partial');
    expect(session['rpe'], 7);
    expect(session.integer('activeSeconds'), greaterThanOrEqualTo(60)); // High Stepping + Jumping Jacks (+ part of Mountain Climber)
    expect(session.integer('estimatedKcal'), greaterThan(0));
    final results = (jsonDecode(session.str('results')) as List).cast<Map<String, dynamic>>();
    expect(results, hasLength(14));
    expect(results.first['skipped'], isFalse);
    expect(results.last['skipped'], isTrue);
    final log = (await tester.runAsync(() => store.get(EntityType.healthRecord, FitnessIds.sessionLog(session.id))))!;
    expect(log['metric'], 'workout');
    expect((await tester.runAsync(() => db.getValue(PlayerStore.key))), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('today’s plate warns before logging a forbidden food on a veg day', (tester) async {
    await tester.runAsync(setUpFitness);
    final s = (await tester.runAsync(snapshot))!;
    final chicken = s[EntityType.foodItem].firstWhere((f) => f['name'] == 'Chicken curry');
    final saturday = DateTime(2026, 11, 28);
    expect(forbiddenOn(s, chicken, saturday), isTrue);
    expect(forbiddenOn(s, s[EntityType.foodItem].firstWhere((f) => f['name'] == 'Boiled egg'), saturday), isTrue);
    expect(forbiddenOn(s, chicken, DateTime(2026, 11, 27)), isFalse);
    expect(plateLogId(saturday, 'x'), plateLogId(saturday, 'x'));
  });

  test('reviews, exports, widget line and starter import include the fitness data without duplicates', () async {
    await setUpFitness();
    final today = AppTime.today();
    final burn = (await store.all(EntityType.workoutRoutine)).firstWhere((r) => r['name'] == 'Burn 100 Calories');
    await store.save(EntityType.workoutSession, {
      'workoutRoutineId': burn['id'],
      'routineName': 'Burn 100 Calories',
      'date': AppTime.isoDate(today),
      'status': 'completed',
      'startedAtUtc': AppTime.isoUtc(AppTime.toUtc(DateTime(today.year, today.month, today.day, 6))),
      'endedAtUtc': AppTime.isoUtc(AppTime.toUtc(DateTime(today.year, today.month, today.day, 6, 11))),
      'activeSeconds': 420,
      'estimatedKcal': 56,
      'results': '[]',
    });
    var s = await snapshot();
    final (from, to) = periodRange(ReportPeriod.week, today);
    final review = PersonalReview(s, from, to);
    expect(review.fitness, isNotNull);
    expect(review.fitness!.rows().map((r) => r.$1), containsAll(['Workouts done / planned', 'Training time', 'Progression events', 'Average kcal vs target', 'Weight change']));
    expect(reviewRows(review, s).where((r) => r.$1 == 'Fitness & diet'), isNotEmpty);
    expect(review.fitness!.trainingMinutes, 11);
    // The conditioning session's kcal are added back to today's target.
    expect(DayPlate.of(s, today).target!.conditioningKcal, 56);

    final csv = fitnessCsv(s);
    for (final t in fitnessExportTypes) {
      expect(csv, contains(t.typeName), reason: t.typeName);
    }
    expect(buildExcel(review, s), isNotEmpty);

    // Widget line for a planned strength day.
    await reconcileFitnessDays(store, [today]);
    s = await snapshot();
    final w = todaysWorkout(s, AppTime.nowUtc());
    final line = HomeWidgetSummary.compute(s, AppTime.now())['workout_line'];
    if (w == null) {
      expect(line, '');
    } else if (w.$2 != null && w.$2!.id != burn['id']) {
      expect(line, matches(RegExp(r'^Workout: Full Body [AB] · \d+ min$')));
    }

    // Starter import after setup: nothing duplicated; twice: nothing new.
    final countsBefore = {for (final t in fitnessExportTypes) t: (await store.all(t)).length};
    final json = jsonEncode({
      'format': 'core360-starter',
      'equipment': [
        {'name': 'Dumbbell 10 kg', 'type': 'dumbbell', 'weightKg': 10, 'quantity': 1},
        {'name': 'Resistance band', 'type': 'band'},
      ],
      'exercises': [
        {'name': 'Wall sit', 'kind': 'timed', 'seconds': 40, 'met': 3.5},
      ],
      'routines': [
        {
          'name': 'Quick legs',
          'goal': 'strength',
          'steps': [
            {'exercise': 'Goblet squat', 'sets': 3, 'repMin': 10, 'repMax': 15, 'loadCount': 1, 'loadKg': 10},
            {'exercise': 'Wall sit', 'sets': 2, 'seconds': 40},
          ],
        },
      ],
      'foods': [
        {'name': 'Idli', 'serving': '2 idlis', 'servingSize': 100, 'kcal': 140, 'protein': 4, 'dietClass': 'veg'},
      ],
      'dietRules': [
        {'day': 'saturday', 'avoid': 'nonVeg'},
      ],
      'mealPlan': {
        'name': 'Weight gain – Indian home food',
        'days': [
          {
            'day': 'monday',
            'slots': [
              {
                'name': 'Breakfast',
                'items': [
                  {'food': 'Idli', 'servings': 2},
                ],
              },
            ],
          },
        ],
      },
    });
    final first = await StarterImport.run(store, json);
    expect(first.problems, isEmpty);
    expect(first.added['Equipment'], 1);
    expect(first.added['Routine step'], 2);
    final again = await StarterImport.run(store, json);
    expect(again.addedTotal, 0);
    expect((await store.all(EntityType.dietRule)).length, countsBefore[EntityType.dietRule]);
    expect((await store.all(EntityType.mealPlan)).length, 2);
    expect(await FitnessSeed.run(store, 'ui'), 0);
  });
}
