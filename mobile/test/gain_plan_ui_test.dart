import 'dart:io';
import 'dart:ui' as ui;

import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/fitness_data.dart';
import 'package:core360/core/domain/fitness_seed.dart';
import 'package:core360/core/domain/gain_program.dart';
import 'package:core360/core/domain/wellbeing.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:core360/features/fitness/diet_screens.dart';
import 'package:core360/features/fitness/fitness_screens.dart';
import 'package:core360/features/fitness/gain_plan_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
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

  final shot = GlobalKey();
  Widget routed(Widget home) => ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
    child: RepaintBoundary(
      key: shot,
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => home)])),
    ),
  );

  Widget app(Widget home, {bool dark = false}) => ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
    child: RepaintBoundary(
      key: shot,
      child: MaterialApp(debugShowCheckedModeBanner: false, theme: dark ? AppTheme.dark() : AppTheme.light(), home: home),
    ),
  );

  Future<void> settle(WidgetTester tester, [int rounds = 3]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  /// Saving runs hundreds of small writes; wait until the button is back instead of guessing a duration.
  Future<void> saveSetup(WidgetTester tester) async {
    await tester.tap(find.text('Save and plan my week'));
    await tester.pump();
    for (var i = 0; i < 1500 && find.text('Saving…').evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
      await tester.pump(const Duration(milliseconds: 2));
    }
    final messages = tester.widgetList<Text>(find.descendant(of: find.byType(SnackBar), matching: find.byType(Text))).map((t) => t.data);
    expect(messages, contains('Saved. Your training days and meals are in the planner.'));
    await settle(tester);
  }

  void size(WidgetTester tester, Size s) {
    tester.view.physicalSize = s;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  /// Set GAIN_SHOTS=1 to write screenshots to build/gain-*.png.
  Future<void> capture(WidgetTester tester, String name) async {
    if (Platform.environment['GAIN_SHOTS'] != '1') return;
    await tester.runAsync(() async {
      final image = await (shot.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('build/gain-$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  Future<void> seed() async {
    final today = AppTime.today();
    await FitnessSeed.run(store, 'ui');
    await store.save(EntityType.planningProfile, {
      'fitnessGoal': 'gain',
      'sleepTargetMinutes': 480,
      'sex': 'male',
      'birthYear': 2001,
      'heightCm': 165,
      'activityLevel': 'sedentary',
      'calorieSurplusKcal': 400,
      'proteinPerKg': 1.8,
      'fatPercent': 25,
      'gainRateMinGramsPerWeek': 250,
      'gainRateMaxGramsPerWeek': 500,
      'fitnessSafetyAcknowledgedAtUtc': '2026-11-01T00:00:00Z',
    });
    await GainProgram.apply(store, 'ui');
    await store.save(EntityType.goal, {
      'title': 'Reach target weight',
      'area': 'health',
      'horizon': 'longTerm',
      'status': 'inProgress',
      'targetMetric': 'weight',
      'targetValue': 60,
      'createdAtUtc': AppTime.isoUtc(AppTime.nowUtc().subtract(const Duration(days: 27))),
    });
    for (var i = 0; i < 28; i++) {
      await store.save(EntityType.healthRecord, {
        'date': AppTime.isoDate(DateTime(today.year, today.month, today.day - i)),
        'metric': 'weight',
        'value': 53.2 - i * 0.045 + (i.isEven ? 0.2 : -0.2),
        'unit': 'kg',
      });
      if (i < 6) {
        await store.save(EntityType.healthRecord, {
          'date': AppTime.isoDate(DateTime(today.year, today.month, today.day - i)),
          'metric': 'meal',
          'value': 1500 + i * 120,
          'unit': 'kcal',
          'notes': 'Lunch · ${70 + i * 4}.0 g protein (estimate)',
        });
      }
    }
  }

  setUpAll(() async {
    if (Platform.environment['GAIN_SHOTS'] != '1') return;
    for (final (family, file) in [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
      final f = File('/Saikishor/tools/flutter/bin/cache/artifacts/material_fonts/$file');
      if (f.existsSync()) await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())))).load();
    }
  });

  for (final (name, dims, dark) in [('phone', const Size(390, 4200), false), ('phone-dark', const Size(390, 4200), true), ('desktop', const Size(1280, 1700), false), ('small', const Size(320, 640), false)]) {
    testWidgets('weight-gain plan and today’s plate lay out and stay accessible ($name)', (tester) async {
      size(tester, dims);
      await tester.runAsync(seed);
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(app(const GainPlanScreen(), dark: dark));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.textContaining('of 60.0 kg'), findsOneWidget);
      if (name != 'small') {
        expect(find.textContaining('Actual pace'), findsOneWidget);
        expect(find.text('Recommendations'), findsOneWidget);
        // Two columns only on wide screens.
        final a = tester.getTopLeft(find.text('Daily targets')), b = tester.getTopLeft(find.text('Today'));
        expect(b.dx > a.dx + 300, name == 'desktop');
      }
      await capture(tester, 'plan-$name');
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      for (final range in ['Weekly', 'Monthly']) {
        await tester.ensureVisible(find.text(range));
        await tester.pump();
        await tester.tap(find.text(range), warnIfMissed: name != 'small');
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);
      }

      await tester.pumpWidget(app(const TodayPlateScreen(), dark: dark));
      await settle(tester);
      expect(tester.takeException(), isNull);
      if (name != 'small') {
        final tips = find.text('Preparation and swaps').first;
        await tester.ensureVisible(tips);
        await tester.tap(tips);
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.textContaining('· carbs'), findsWidgets);
      }
      await capture(tester, 'plate-$name');
      // The "Log food" button floats over the list. Text that happens to lie under it is not what this checks. Later in the
      // day more missed meals are listed first, and a list only builds what is near the screen.
      final ateAll = find.text('Ate all');
      for (var i = 0; i < 20 && ateAll.evaluate().isEmpty; i++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -200));
        await tester.pump();
      }
      await tester.ensureVisible(ateAll.first);
      await tester.pump();
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('setup creates the plan, goal and first weigh-in, validates input and keeps settings on a second save', (tester) async {
    size(tester, const Size(500, 2600));
    await tester.pumpWidget(routed(const FitnessSetupScreen()));
    await settle(tester);
    await tester.tap(find.text('I have read this'));
    await tester.tap(find.text('Increase weight'));
    await tester.pump();
    Future<void> enter(String label, String value) => tester.enterText(find.widgetWithText(TextField, label), value);
    await enter('Birth year', '2001');
    await enter('Height', '165');
    await enter('Current weight', '52');
    await enter('Target weight', '50');
    await enter('Calorie surplus', '350');
    await tester.tap(find.text('Save and plan my week'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('The target weight must be above your current weight'), findsOneWidget);
    expect((await tester.runAsync(() => store.all(EntityType.planningProfile)))!, isEmpty);
    await enter('Target weight', '60');
    await capture(tester, 'setup');
    await saveSetup(tester);
    var s = (await tester.runAsync(snapshot))!;
    expect(GainProgram.isActive(s), isTrue);
    expect(FitnessData.profile(s)!['calorieSurplusKcal'], 350);
    expect(WeightTrend.activeGoal(s)!['targetValue'], 60);
    expect(FitnessData.latestWeightKg(s[EntityType.healthRecord]), 52);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(routed(const FitnessSetupScreen()));
    await settle(tester);
    expect(tester.widget<TextField>(find.widgetWithText(TextField, 'Calorie surplus')).controller!.text, '350');
    await saveSetup(tester);
    s = (await tester.runAsync(snapshot))!;
    expect(activeMealPlan(s[EntityType.mealPlan])!['name'], GainProgram.planName);
    expect(s[EntityType.goal], hasLength(1));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('weight dialog rejects impossible values and replaces today’s entry', (tester) async {
    await tester.pumpWidget(app(const Scaffold(body: LogWeightDialog())));
    await tester.enterText(find.byType(TextField), '5');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('Enter a weight between 20 and 400 kg'), findsOneWidget);
    await tester.runAsync(() => store.save(EntityType.healthRecord, {'date': AppTime.isoDate(AppTime.today()), 'metric': 'weight', 'value': 52, 'unit': 'kg'}));
    await tester.enterText(find.byType(TextField), '52,4');
    await tester.tap(find.text('Save'));
    await settle(tester);
    final rows = (await tester.runAsync(() => store.all(EntityType.healthRecord)))!;
    expect(rows.single.dbl('value'), 52.4);
    await tester.pumpWidget(const SizedBox());
  });
}
