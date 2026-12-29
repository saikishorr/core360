import 'dart:io';
import 'dart:ui' as ui;

import 'package:core360/features/fitness/illustrations/exercise_poses.dart';

import 'package:core360/core/theme/tokens.dart';
import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/exercise_guidance.dart';
import 'package:core360/core/domain/fitness_seed.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:core360/features/fitness/illustrations/exercise_illustration.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(AppTime.init);
  test('all built-ins and generated variants resolve with common mistakes', () {
    final rows = FitnessSeed.records('art').where((r) => r.$1 == EntityType.exerciseDefinition).map((r) => r.$2);
    expect(rows.length, greaterThan(FitnessSeed.exercises.length));
    for (final row in rows) {
      final key = row.str('illustrationKey');
      expect(ExerciseIllustration.resolve(key), isNotNull, reason: row.str('name'));
      expect(ExerciseGuidance.mistakes[ExerciseGuidance.baseKey(key)], isNotEmpty);
      expect(row.str('notes'), startsWith('Common mistakes: '));
    }
    expect(ExerciseIllustration.resolve('exercise:floor-press-1-5'), 'floor-press');
    expect(ExerciseIllustration.resolve('exercise:bodyweight-push-ups-slow-harder'), 'push-ups-timed');
  });

  test('arrows follow the working joint: hips rise for bridges, knees descend for squats', () {
    expect(ExercisePoses.motionDelta('glute-bridge').dy, isNegative);
    expect(ExercisePoses.motionDelta('squats').dy, isPositive);
    expect(ExercisePoses.motionDelta('floor-press').dy, isNegative);
    expect(ExercisePoses.motionDelta('push-ups-timed').dy, isPositive);
    expect(ExercisePoses.motionDelta('plank'), Offset.zero);
    for (final key in ExercisePoses.poses.keys.where((key) => key != 'plank' && key != 'kegel-hold')) {
      expect(ExercisePoses.motionDelta(key).distance, greaterThan(0), reason: key);
    }
  });

  test('legacy upgrade is scoped, synced, preserves edits and is idempotent', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final store = LocalStore(db);
    addTearDown(db.close);
    final seed = FitnessSeed.records('upgrade').firstWhere((r) => r.$1 == EntityType.exerciseDefinition).$2;
    await store.save(EntityType.exerciseDefinition, {
      ...seed,
      'illustrationKey': 'muscle:${seed.str('muscleGroups').split(',').first}',
      'cues': 'My edited cue',
      'name': 'Renamed exercise',
    });
    final custom = await store.save(EntityType.exerciseDefinition, {'name': 'Custom', 'isBuiltIn': false, 'illustrationKey': 'muscle:quads'});
    final changedMuscle = await store.save(EntityType.exerciseDefinition, {...seed, 'id': 'changed-muscle', 'illustrationKey': 'muscle:changed'});
    final chosen = await store.save(EntityType.exerciseDefinition, {...seed, 'id': 'chosen', 'illustrationKey': 'exercise:squats'});
    final unknown = await store.save(EntityType.exerciseDefinition, {'name': 'Unknown', 'isBuiltIn': true, 'illustrationKey': 'muscle:quads'});
    final noKey = await store.save(EntityType.exerciseDefinition, {...seed, 'id': 'no-key', 'illustrationKey': null});
    await db.setValue('session.user', '{"id":"upgrade"}');
    await db.delete(db.outbox).go();
    expect(await FitnessSeed.upgradeIllustrations(store, 'different-device'), 1);
    final updated = (await store.get(EntityType.exerciseDefinition, seed.id))!;
    expect(updated['illustrationKey'], seed['illustrationKey']);
    expect(updated['cues'], 'My edited cue');
    expect((await db.select(db.outbox).get()), hasLength(1));
    for (final row in [custom, chosen, unknown, noKey, changedMuscle]) {
      expect((await store.get(EntityType.exerciseDefinition, row.id))!['illustrationKey'], row['illustrationKey']);
    }
    expect(await FitnessSeed.upgradeIllustrations(store, 'different-device'), 0);
    expect((await db.select(db.outbox).get()), hasLength(1));
  });

  testWidgets('unknown and muscle keys show a safe icon', (tester) async {
    for (final key in [null, 'exercise:missing', 'muscle:quads']) {
      await tester.pumpWidget(MaterialApp(home: ExerciseIllustration(illustrationKey: key)));
      expect(find.byType(Icon), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  for (final dark in [false, true]) {
    testWidgets('all original poses render in ${dark ? 'dark' : 'light'} theme', (tester) async {
      for (final ex in FitnessSeed.exercises) {
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? AppTheme.dark() : AppTheme.light(),
            home: Scaffold(
              body: Center(child: ExerciseIllustration(illustrationKey: 'exercise:${ex.$1}', size: 320)),
            ),
          ),
        );
        expect(find.byKey(const ValueKey('exercise-static-pair')), findsOneWidget);
        expect(tester.takeException(), isNull, reason: ex.$1);
      }
    });
  }

  testWidgets('render original art contact sheets for review', (tester) async {
    for (final dark in [false, true]) {
      final theme = dark ? AppTheme.dark() : AppTheme.light();
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final entries = FitnessSeed.exercises.where((e) => !ExerciseGuidance.aliases.containsKey(e.$1)).toList();
      final rows = (entries.length / 4).ceil();
      canvas.drawColor(theme.colorScheme.surface, BlendMode.src);
      for (final (i, e) in entries.indexed) {
        canvas.save();
        canvas.translate((i % 4) * 260.0, (i ~/ 4) * 180.0);
        ExerciseFigurePainter(
          movement: e.$1,
          frame: null,
          foreground: theme.colorScheme.onSurface,
          accent: AppModule.life.accent(theme.brightness),
          surface: theme.colorScheme.surfaceContainerHighest,
          muscles: e.$4,
          equipment: e.$5,
          mirrored: false,
          goblet: false,
          thumbnail: false,
        ).paint(canvas, const Size(250, 150));
        final label = TextPainter(
          text: TextSpan(
            text: e.$2,
            style: TextStyle(color: theme.colorScheme.onSurface, fontSize: 12),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: 250);
        label.paint(canvas, const Offset(5, 155));
        canvas.restore();
      }
      final picture = recorder.endRecording();
      final image = await tester.runAsync(() => picture.toImage(1040, rows * 180));
      final bytes = await tester.runAsync(() => image!.toByteData(format: ui.ImageByteFormat.png));
      await tester.runAsync(() => File('build/exercise-contact-${dark ? 'dark' : 'light'}.png').writeAsBytes(bytes!.buffer.asUint8List()));
      image!.dispose();
      picture.dispose();
    }
  });

  testWidgets('motion alternates frames, freezes on pause, reduced motion uses static pair', (tester) async {
    Widget app({bool paused = false, bool reduced = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: ExerciseIllustration(illustrationKey: 'exercise:goblet-squat', size: 320, animate: true, paused: paused),
      ),
    );
    await tester.pumpWidget(app());
    expect(find.text('Start'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1100));
    expect(find.text('End'), findsOneWidget);
    await tester.pumpWidget(app(paused: true));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('End'), findsOneWidget);
    await tester.pumpWidget(app(reduced: true));
    expect(find.byKey(const ValueKey('exercise-static-pair')), findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pump(const Duration(seconds: 3));
    expect(find.textContaining('Start'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
