import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/fitness.dart';
import '../../core/domain/fitness_data.dart';
import '../../core/domain/fitness_seed.dart';
import '../../core/domain/gain_program.dart';
import '../../core/domain/snapshot.dart';
import '../../core/domain/timed_splits.dart';
import '../../core/domain/wellbeing.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import 'diet_screens.dart';
import 'fitness_forms.dart';
import 'gain_plan_screen.dart';
import 'player_screen.dart';
import 'illustrations/exercise_illustration.dart';
export 'illustrations/exercise_illustration.dart';

final fitnessRoutes = <RouteBase>[
  GoRoute(path: '/life/fitness', builder: (_, _) => const FitnessHubScreen()),
  GoRoute(path: '/life/fitness/gain', builder: (_, _) => const GainPlanScreen()),
  GoRoute(path: '/life/fitness/setup', builder: (_, _) => const FitnessSetupScreen()),
  GoRoute(path: '/life/fitness/schedule', builder: (_, _) => const TrainingScheduleScreen()),
  GoRoute(path: '/life/fitness/equipment', builder: (_, _) => const EquipmentScreen()),
  GoRoute(path: '/life/fitness/exercises', builder: (_, _) => const ExerciseLibraryScreen()),
  GoRoute(path: '/life/fitness/sessions', builder: (_, _) => const WorkoutSessionsScreen()),
  GoRoute(
    path: '/life/fitness/routines/:id',
    builder: (_, s) => RoutineDetailScreen(id: s.pathParameters['id']!),
  ),
  GoRoute(
    path: '/life/fitness/routines/:id/edit',
    builder: (_, s) => RoutineBuilderScreen(id: s.pathParameters['id']!),
  ),
  GoRoute(
    path: '/life/fitness/play/:id',
    builder: (_, s) => WorkoutPlayerScreen(routineId: s.pathParameters['id']!, light: s.uri.queryParameters['light'] == '1'),
  ),
  GoRoute(path: '/life/fitness/player', builder: (_, _) => const WorkoutPlayerScreen()),
  ...dietRoutes,
];

const safetyNote = 'Stop if you feel pain; check with a doctor if you have a medical condition.';

/// Namespace for built-in ids: the account id when signed in, otherwise a random id kept on this device.
Future<String> fitnessSeedNamespace(WidgetRef ref) async {
  final userId = ref.read(sessionProvider).user['id'] as String?;
  if (userId != null) return userId;
  final db = ref.read(databaseProvider);
  final existing = await db.getValue('fitness.seedNamespace');
  if (existing != null) return existing;
  final ns = const Uuid().v4();
  await db.setValue('fitness.seedNamespace', ns);
  return ns;
}

String goalLabel(String? goal) => switch (goal) {
  'hypertrophy' => 'Muscle gain',
  'strength' => 'Strength',
  'mobility' => 'Mobility',
  _ => 'Conditioning',
};

class FitnessHubScreen extends ConsumerWidget {
  const FitnessHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    final c = context.accentOf(AppModule.life);
    if (snap.value case final s? when FitnessData.profile(s)?['fitnessGoal'] == null) return const FitnessSetupScreen();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Home fitness'),
        actions: [IconButton(tooltip: 'Fitness and diet setup', icon: const Icon(Icons.tune), onPressed: () => context.push('/life/fitness/setup'))],
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final timed = [
            for (final name in [for (final t in FitnessSeed.timedRoutines) t.$2, FitnessSeed.kegelRoutine]) ...s[EntityType.workoutRoutine].where((r) => _isTimedSplit(r) && r.str('name') == name),
          ];
          final routines =
              [
                ...s[EntityType.workoutRoutine].where(
                  (r) =>
                      !_isTimedSplit(r) &&
                      (
                      !r.flag('isBuiltIn') ||
                      r['goal'] == 'conditioning' ||
                      (FitnessData.profile(s)?['fitnessGoal'] == 'lose' ? r.str('tags').contains('weight loss') : !r.str('tags').contains('weight loss'))),
                ),
              ]..sort(
                (a, b) => (a.flag('isBuiltIn') ? 0 : 1).compareTo(b.flag('isBuiltIn') ? 0 : 1) != 0
                    ? (a.flag('isBuiltIn') ? 0 : 1).compareTo(b.flag('isBuiltIn') ? 0 : 1)
                    : a.str('name').compareTo(b.str('name')),
              );
          final equipment = s[EntityType.equipmentItem];
          final today = todaysWorkout(s, AppTime.nowUtc());
          return ListView(
            padding: pagePadding(context),
            children: [
              const ModuleHeader(module: AppModule.life, title: 'Train at home', subtitle: 'Goal-aware workouts and home-food diet'),
              const SizedBox(height: Spacing.md),
              const ResumeWorkoutBanner(),
              if (routines.isEmpty)
                EmptyState(
                  icon: Icons.fitness_center,
                  title: 'Set up home fitness',
                  message: 'Adds your equipment (1 × 10 kg, 2 × 5 kg dumbbells), "Burn 100 Calories", Full Body A/B, a weekly plan and an Indian home-food diet. $safetyNote',
                  actionLabel: 'Set up',
                  onAction: () => context.push('/life/fitness/setup'),
                )
              else ...[
                if (today != null) TodayWorkoutCard(snapshot: s),
                StatGrid(
                  children: [
                    if (FitnessData.profile(s)?['fitnessGoal'] != 'lose')
                      HubTile(icon: Icons.trending_up, label: 'Weight-gain plan', caption: 'Progress & targets', color: c, onTap: () => context.push('/life/fitness/gain')),
                    HubTile(icon: Icons.restaurant_menu, label: 'Today’s plate', caption: 'Diet & hydration', color: c, onTap: () => context.push('/life/diet')),
                    HubTile(
                      icon: Icons.calendar_view_week,
                      label: 'Weekly plan',
                      caption: '${s[EntityType.workoutScheduleSlot].where((x) => x['isActive'] != false).length} training days',
                      color: c,
                      onTap: () => context.push('/life/fitness/schedule'),
                    ),
                    HubTile(icon: Icons.fitness_center, label: 'Equipment', caption: '${equipment.length} item(s)', color: c, onTap: () => context.push('/life/fitness/equipment')),
                    HubTile(
                      icon: Icons.menu_book_outlined,
                      label: 'Exercises',
                      caption: '${s[EntityType.exerciseDefinition].length} in library',
                      color: c,
                      onTap: () => context.push('/life/fitness/exercises'),
                    ),
                    HubTile(
                      icon: Icons.history,
                      label: 'Sessions',
                      caption: '${s[EntityType.workoutSession].length} logged',
                      color: c,
                      onTap: () => context.push('/life/fitness/sessions'),
                    ),
                  ],
                ),
                if (timed.isNotEmpty) ...[
                  const SectionHeader('Timed workouts'),
                  Padding(
                    padding: const EdgeInsets.only(bottom: Spacing.sm),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Follow the timer, no counting reps. Pick one a day, or let a weekly plan choose it for you.'),
                        TextButton.icon(
                          icon: const Icon(Icons.calendar_view_week),
                          label: const Text('Plan one workout a day'),
                          onPressed: () => showTimedSplits(context, ref),
                        ),
                      ],
                    ),
                  ),
                  for (final r in timed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Spacing.sm),
                      child: RoutineCard(snapshot: s, routine: r),
                    ),
                ],
                const SectionHeader('Routines'),
                for (final r in routines)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Spacing.sm),
                    child: RoutineCard(snapshot: s, routine: r),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Spacing.sm),
                  child: Text('Calories are estimates from your logged body weight (MET × kg × active time). $safetyNote', style: Theme.of(context).textTheme.bodySmall),
                ),
              ],
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: c,
        foregroundColor: context.onAccent,
        onPressed: () async {
          final id = newId();
          await ref.read(localStoreProvider).save(EntityType.workoutRoutine, {...?fitnessForms[EntityType.workoutRoutine]!.defaults?.call(), 'id': id, 'name': 'My routine'});
          if (context.mounted) context.push('/life/fitness/routines/$id/edit');
        },
        icon: const Icon(Icons.add),
        label: const Text('Routine'),
      ),
    );
  }
}

bool _isTimedSplit(Json r) => r.flag('isBuiltIn') && r.str('tags').split(',').contains(FitnessSeed.timedTag);

/// Lets the user switch the weekly plan to one timed workout a day, or back to the plan from before.
Future<void> showTimedSplits(BuildContext context, WidgetRef ref) async {
  final s = ref.read(snapshotProvider).value;
  final active = s == null ? null : TimedSplits.active(s);
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text('One workout a day', style: Theme.of(c).textTheme.titleLarge),
              subtitle: const Text('Replaces your training days until you switch back. Meals, history and days you edited in the planner stay.'),
            ),
            for (final (key, name, summary, _) in TimedSplits.all)
              ListTile(
                leading: Icon(key == active ? Icons.radio_button_checked : Icons.radio_button_off),
                title: Text(name),
                subtitle: Text(summary),
                selected: key == active,
                onTap: () => Navigator.pop(c, key),
              ),
            if (active != null)
              ListTile(leading: const Icon(Icons.undo), title: const Text('Back to my previous plan'), onTap: () => Navigator.pop(c, 'previous')),
            const SizedBox(height: Spacing.md),
          ],
        ),
      ),
    ),
  );
  if (choice == null || choice == active) return;
  final store = ref.read(localStoreProvider);
  try {
    final ns = await fitnessSeedNamespace(ref);
    choice == 'previous' ? await TimedSplits.restore(store, ns) : await TimedSplits.apply(store, ns, choice);
    if (context.mounted) showSnack(context, 'Weekly plan updated. Your workouts are in the planner.');
  } on Object {
    if (context.mounted) showSnack(context, 'Could not change the weekly plan. Run the fitness setup and try again.', error: true);
  }
}

class ResumeWorkoutBanner extends ConsumerWidget {
  const ResumeWorkoutBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => FutureBuilder<String?>(
    future: ref.read(databaseProvider).getValue(PlayerStore.key),
    builder: (context, snap) {
      final raw = snap.data;
      if (raw == null) return const SizedBox.shrink();
      final name = (jsonDecode(raw) as Map)['routineName'] as String? ?? 'workout';
      return Padding(
        padding: const EdgeInsets.only(bottom: Spacing.md),
        child: AppCard(
          accent: context.accentOf(AppModule.life),
          onTap: () => context.push('/life/fitness/player'),
          child: Row(
            children: [
              const Icon(Icons.play_circle_outline),
              const SizedBox(width: Spacing.md),
              Expanded(child: Text('Resume $name – the timer kept running while the app was closed')),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      );
    },
  );
}

class RoutineCard extends StatelessWidget {
  const RoutineCard({super.key, required this.snapshot, required this.routine});

  final DataSnapshot snapshot;
  final Json routine;

  @override
  Widget build(BuildContext context) {
    final r = RoutineSummary.of(snapshot, routine);
    final missing = EquipmentCheck.missingFor(r, snapshot[EntityType.equipmentItem]);
    final t = Theme.of(context).textTheme;
    return AppCard(
      accent: context.accentOf(AppModule.life),
      onTap: () => context.push('/life/fitness/routines/${routine.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(routine.str('name'), style: t.titleMedium)),
              if (routine.flag('isBuiltIn')) const Pill('Built-in', icon: Icons.lock_outline),
            ],
          ),
          const SizedBox(height: Spacing.xs),
          Wrap(
            spacing: Spacing.sm,
            runSpacing: Spacing.xs,
            children: [
              Pill(goalLabel(routine.strOrNull('goal'))),
              Pill('${secondsLabel(r.durationSeconds)} + ${r.getReadySeconds} s get ready', icon: Icons.timer_outlined),
              Pill('${r.steps.length} exercises'),
              Pill(r.kcal == null ? 'Log your weight for a kcal estimate' : '≈ ${r.kcal} kcal estimate', icon: Icons.local_fire_department_outlined),
            ],
          ),
          if (missing.isNotEmpty) ...[
            const SizedBox(height: Spacing.sm),
            Text('Needs equipment you do not have: ${missing.join(' · ')}', style: t.bodySmall?.copyWith(color: context.dangerText)),
          ],
        ],
      ),
    );
  }
}

class TodayWorkoutCard extends StatelessWidget {
  const TodayWorkoutCard({super.key, required this.snapshot});

  final DataSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final w = todaysWorkout(snapshot, AppTime.nowUtc());
    if (w == null) return const SizedBox.shrink();
    final (block, routine) = w;
    final summary = routine == null ? null : RoutineSummary.of(snapshot, routine);
    final iso = block.str('routineDate');
    final done = snapshot[EntityType.workoutSession].any((x) => x['date'] == iso && x['workoutRoutineId'] == routine?.id && x['status'] == 'completed');
    final start = AppTime.local(block.utc('startUtc')!);
    final tired = done || routine == null ? null : FitnessData.lowReadiness(snapshot, AppTime.nowUtc());
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.md),
      child: AppCard(
        accent: context.accentOf(AppModule.life),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(
          children: [
            const Icon(Icons.fitness_center),
            const SizedBox(width: Spacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(block.str('title'), style: Theme.of(context).textTheme.titleMedium),
                  Text(
                    [
                      'Planned ${DateFmt.time(start)}',
                      if (summary != null) '${summary.blockMinutes} min',
                      if (summary?.kcal != null) '≈ ${summary!.kcal} kcal (estimate)',
                      if (done) 'Done today',
                    ].join(' · '),
                  ),
                ],
              ),
            ),
            if (routine != null && !done)
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => context.push('/life/fitness/play/${routine.id}'),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Start'),
              ),
          ],
        ),
          if (tired != null) ...[
            const SizedBox(height: Spacing.sm),
            Text('Recovery looks low today: $tired.'),
            TextButton(onPressed: () => context.push('/life/fitness/play/${routine!.id}?light=1'), child: const Text('Start a lighter session (1 set fewer)')),
          ],
        ]),
      ),
    );
  }
}

// =====================================================================================================  Setup

class FitnessSetupScreen extends ConsumerStatefulWidget {
  const FitnessSetupScreen({super.key});

  @override
  ConsumerState<FitnessSetupScreen> createState() => _FitnessSetupScreenState();
}

class _FitnessSetupScreenState extends ConsumerState<FitnessSetupScreen> {
  String? _goal;
  String _sex = 'male';
  final _birthYear = TextEditingController();
  final _height = TextEditingController();
  final _weight = TextEditingController();
  final _target = TextEditingController();
  final _surplus = TextEditingController();
  final _protein = TextEditingController();
  final _fat = TextEditingController();
  bool _program = false;
  String _activity = 'moderate';
  int _gainMin = 250;
  int _gainMax = 500;
  bool _eggsNonVeg = true;
  bool _acknowledged = false;
  bool _loaded = false;
  bool _saving = false;

  @override
  void dispose() {
    _birthYear.dispose();
    _height.dispose();
    _weight.dispose();
    for (final c in [_target, _surplus, _protein, _fat]) {
      c.dispose();
    }
    super.dispose();
  }

  void _load(DataSnapshot s) {
    if (_loaded) return;
    _loaded = true;
    final p = FitnessData.profile(s);
    _goal = p?.strOrNull('fitnessGoal');
    _sex = p?.strOrNull('sex') ?? 'male';
    _birthYear.text = p?.intOrNull('birthYear')?.toString() ?? '';
    _height.text = p?.intOrNull('heightCm')?.toString() ?? '';
    _weight.text = FitnessData.latestWeightKg(s[EntityType.healthRecord])?.toStringAsFixed(1) ?? '';
    _activity = p?.strOrNull('activityLevel') ?? 'moderate';
    _gainMin = p?.integer('gainRateMinGramsPerWeek', 250) ?? 250;
    _gainMax = p?.integer('gainRateMaxGramsPerWeek', 500) ?? 500;
    final target = (WeightTrend.activeGoal(s)?['targetValue'] as num?)?.toDouble();
    _target.text = target == null ? '' : target.toStringAsFixed(target == target.roundToDouble() ? 0 : 1);
    _surplus.text = '${p?.integer('calorieSurplusKcal', 400) ?? 400}';
    _protein.text = '${_goal == 'lose' ? 1.8 : p?.dbl('proteinPerKg', 1.8) ?? 1.8}';
    _fat.text = '${p?.integer('fatPercent', 25) ?? 25}';
    // New setups start on the program; an existing schedule is only replaced when the user asks for it.
    _program = _goal == null || GainProgram.isActive(s);
    _acknowledged = p?['fitnessSafetyAcknowledgedAtUtc'] != null;
    final rule = s[EntityType.dietRule].where((r) => r['dayOfWeek'] == 'saturday').firstOrNull;
    _eggsNonVeg = rule == null || rule['treatEggAsNonVeg'] != false;
  }

  Future<void> _save(DataSnapshot s) async {
    final year = int.tryParse(_birthYear.text.trim());
    final height = int.tryParse(_height.text.trim());
    final weight = double.tryParse(_weight.text.trim().replaceAll(',', '.'));
    final now = AppTime.today();
    String? error;
    if (_goal == null) error = 'Choose increase or decrease weight';
    if (!_acknowledged) error = 'Please read and accept the safety note';
    if (year == null || year < 1920 || year > now.year - 13) error ??= 'Enter a valid birth year';
    if (height == null || height < 120 || height > 230) error ??= 'Height must be between 120 and 230 cm';
    if (weight == null || weight < 20 || weight > 400) error ??= 'Enter your current weight in kg';
    if (_gainMin >= _gainMax) error ??= 'The weekly gain range must be low to high';
    final gaining = _goal == 'gain';
    double? number(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.'));
    final target = number(_target);
    final surplus = int.tryParse(_surplus.text.trim());
    final protein = number(_protein);
    final fat = int.tryParse(_fat.text.trim());
    if (gaining) {
      if (_target.text.trim().isNotEmpty && target == null) error ??= 'Enter the target weight in kg';
      if (target != null && weight != null && target <= weight) error ??= 'The target weight must be above your current weight';
      if (target != null && height != null && target * 10000 / (height * height) > 30) error ??= 'That target is above a healthy range for your height';
      if (surplus == null || surplus < 250 || surplus > 500) error ??= 'The surplus must be between 250 and 500 kcal';
      if (protein == null || protein < 1.6 || protein > 2.2) error ??= 'Protein must be between 1.6 and 2.2 g per kg';
      if (fat == null || fat < 25 || fat > 30) error ??= 'Fat must be 25–30 % of calories';
    }
    if (error != null) {
      showSnack(context, error, error: true);
      return;
    }
    final previousGoal = FitnessData.profile(s)?.strOrNull('fitnessGoal');
    if (previousGoal != null && previousGoal != _goal) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Change fitness goal?'),
          content: const Text('Recalculate targets and switch your meal plan and weekly program. Logged sessions and history are kept.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Change goal')),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() => _saving = true);
    final store = ref.read(localStoreProvider);
    try {
      final ns = await fitnessSeedNamespace(ref);
      await store.db.transaction(() async {
        await FitnessSeed.run(store, ns);
        final profile = FitnessData.profile(s);
        await store.save(EntityType.planningProfile, {
          if (profile != null) ...profile else 'sleepTargetMinutes': 480,
          'fitnessGoal': _goal,
          'calorieAdjustmentKcal': previousGoal != _goal ? 0 : profile?.integer('calorieAdjustmentKcal') ?? 0,
          'sex': _sex,
          'birthYear': year,
          'heightCm': height,
          'activityLevel': _activity,
          'calorieSurplusKcal': gaining ? surplus : profile?.integer('calorieSurplusKcal', 400) ?? 400,
          'proteinPerKg': gaining ? protein : 2.0,
          'fatPercent': gaining ? fat : profile?.integer('fatPercent', 25) ?? 25,
          'gainRateMinGramsPerWeek': _gainMin,
          'gainRateMaxGramsPerWeek': _gainMax,
          'fitnessSafetyAcknowledgedAtUtc': profile?['fitnessSafetyAcknowledgedAtUtc'] ?? AppTime.isoUtc(AppTime.nowUtc()),
        });
        final wanted = gaining && _program;
        var restored = true;
        if (GainProgram.isActive(s) && !wanted) restored = await GainProgram.remove(store, ns);
        // Re-saving the same goal keeps the plan and training days the user has now.
        if (previousGoal != _goal || !restored || activeMealPlan(await store.all(EntityType.mealPlan)) == null) await FitnessSeed.selectGoal(store, ns, _goal!);
        if (wanted) await GainProgram.apply(store, ns);
        if (gaining && target != null) {
          final goal = WeightTrend.activeGoal(s);
          if ((goal?['targetValue'] as num?)?.toDouble() != target) {
            await store.save(EntityType.goal, {
              if (goal != null) ...goal else ...{'title': 'Reach target weight', 'horizon': 'longTerm', 'area': 'health', 'status': 'inProgress', 'targetMetric': 'weight'},
              'targetValue': target,
            });
          }
        }
        final latest = FitnessData.latestWeightKg(s[EntityType.healthRecord]);
        if (latest == null || (latest - weight!).abs() >= 0.05) {
          await store.save(EntityType.healthRecord, {
            'date': AppTime.isoDate(now),
            'metric': 'weight',
            'value': weight,
            'unit': 'kg',
            'source': 'manual',
            'notes': 'From fitness setup',
          });
        }
        final rule = (await store.all(EntityType.dietRule)).where((r) => r['dayOfWeek'] == 'saturday').firstOrNull;
        if (rule != null && (rule['treatEggAsNonVeg'] != false) != _eggsNonVeg) await store.save(EntityType.dietRule, {...rule, 'treatEggAsNonVeg': _eggsNonVeg});
      });
      if (!mounted) return;
      setState(() => _saving = false);
      showSnack(context, 'Saved. Your training days and meals are in the planner.');
      if (context.canPop()) context.pop();
    } catch (_) {
      if (mounted) showSnack(context, 'Could not save fitness setup. Please try again.', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Fitness & diet setup')),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          _load(s);
          final t = Theme.of(context).textTheme;
          return ListView(
            padding: pagePadding(context),
            children: [
              AppCard(
                accent: AppColors.warning,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.health_and_safety_outlined, color: AppColors.warning),
                        const SizedBox(width: Spacing.sm),
                        Expanded(child: Text('Before you start', style: t.titleMedium)),
                      ],
                    ),
                    const SizedBox(height: Spacing.sm),
                    const Text('$safetyNote Calorie and nutrition figures are estimates, not medical advice.'),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _acknowledged,
                      onChanged: (v) => setState(() => _acknowledged = v ?? false),
                      title: const Text('I have read this'),
                    ),
                  ],
                ),
              ),
              const SectionHeader('Choose your fitness goal'),
              for (final goal in ['gain', 'lose'])
                Padding(
                  padding: const EdgeInsets.only(bottom: Spacing.md),
                  child: AppCard(
                    onTap: () => setState(() => _goal = goal),
                    child: Padding(
                      padding: const EdgeInsets.all(Spacing.md),
                      child: Row(
                        children: [
                          Icon(_goal == goal ? Icons.radio_button_checked : Icons.radio_button_off),
                          const SizedBox(width: Spacing.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(goal == 'gain' ? 'Increase weight' : 'Decrease weight', style: t.titleLarge),
                                Text(goal == 'gain' ? 'Lean muscle - dumbbell strength training' : 'Fat loss - Bodyweight circuit'),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              const SectionHeader('About you (used for the calorie target)'),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'male', label: Text('Male')),
                  ButtonSegment(value: 'female', label: Text('Female')),
                ],
                selected: {_sex},
                onSelectionChanged: (v) => setState(() => _sex = v.first),
              ),
              const SizedBox(height: Spacing.md),
              TextField(
                controller: _birthYear,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Birth year', helperText: 'Age = this year − birth year'),
              ),
              const SizedBox(height: Spacing.md),
              TextField(
                controller: _height,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Height', suffixText: 'cm'),
              ),
              const SizedBox(height: Spacing.md),
              TextField(
                controller: _weight,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Current weight', suffixText: 'kg', helperText: 'From your latest weight log – a change is saved as a new log'),
              ),
              const SizedBox(height: Spacing.md),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _activity,
                decoration: const InputDecoration(labelText: 'Activity level'),
                items: [for (final a in DietMath.activityLevels) DropdownMenuItem(value: a, child: Text(DietMath.activityLabels[a]!))],
                onChanged: (v) => setState(() => _activity = v ?? 'moderate'),
              ),
              if (_goal == 'lose') ...[
                const SectionHeader('Target loss'),
                const Text('0.25-1 kg per week. Calories never fall below BMR.'),
              ] else ...[
                const SectionHeader('Target gain'),
                TextField(
                  controller: _target,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Target weight', suffixText: 'kg', helperText: 'Saved as your weight goal'),
                ),
                const SizedBox(height: Spacing.sm),
                Text('Gain per week: ${(_gainMin / 1000).toStringAsFixed(2)}–${(_gainMax / 1000).toStringAsFixed(2)} kg'),
                RangeSlider(
                  values: RangeValues(_gainMin.clamp(100, 700).toDouble(), _gainMax.clamp(100, 700).toDouble()),
                  min: 100,
                  max: 700,
                  divisions: 12,
                  labels: RangeLabels('$_gainMin g', '$_gainMax g'),
                  semanticFormatterCallback: (v) => '${v.round()} grams per week',
                  onChanged: (v) => setState(() {
                    _gainMin = v.start.round();
                    _gainMax = v.end.round();
                  }),
                ),
                TextField(
                  controller: _surplus,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Calorie surplus', suffixText: 'kcal', helperText: '250–500 above maintenance; less surplus means less fat gain'),
                ),
                const SizedBox(height: Spacing.md),
                TextField(
                  controller: _protein,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Protein', suffixText: 'g per kg', helperText: '1.6–2.2'),
                ),
                const SizedBox(height: Spacing.md),
                TextField(
                  controller: _fat,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Fat', suffixText: '% of calories', helperText: '25–30; carbohydrates are the rest'),
                ),
                const SectionHeader('Program'),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _program,
                  onChanged: (v) => setState(() => _program = v),
                  title: const Text('4-day upper/lower split and budget meal plan'),
                  subtitle: const Text('Mon and Thu upper body, Tue and Sat lower body, six Indian meals a day. Replaces your current training days and meal plan until you turn it off.'),
                ),
              ],
              const SectionHeader('Saturday'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _eggsNonVeg,
                onChanged: (v) => setState(() => _eggsNonVeg = v),
                title: const Text('Treat eggs as non-veg on Saturday'),
                subtitle: const Text('Saturday plans and quick logs then skip eggs too'),
              ),
              const SizedBox(height: Spacing.lg),
              FilledButton(onPressed: _saving ? null : () => _save(s), child: Text(_saving ? 'Saving…' : 'Save and plan my week')),
              const SizedBox(height: Spacing.sm),
              Text('Seeds only what is missing – running setup again never duplicates anything.', style: t.bodySmall),
              const SizedBox(height: 48),
            ],
          );
        },
      ),
    );
  }
}

// =====================================================================================================  Routines

String stepTarget(Json step, Json? exercise) {
  final sets = step.integer('sets', 1);
  final perSide = step.flag('isPerSide') ? ' per side' : '';
  if ((exercise?['kind'] ?? 'reps') == 'timed') return '$sets × ${step.integer('durationSeconds')} s$perSide';
  final lo = step.intOrNull('repMin');
  final hi = step.intOrNull('repMax');
  return '$sets × ${lo ?? ''}${hi == null ? '+' : '–$hi'}$perSide';
}

Future<String> duplicateRoutine(LocalStore store, DataSnapshot s, Json routine) async {
  final id = newId();
  await store.save(EntityType.workoutRoutine, {
    for (final e in routine.entries)
      if (!const {'id', 'createdAtUtc', 'updatedAtUtc', 'version'}.contains(e.key)) e.key: e.value,
    'id': id,
    'name': '${routine.str('name')} (copy)',
    'isBuiltIn': false,
  }, runHooks: false);
  for (final st in FitnessData.stepsOf(s[EntityType.routineStep], routine.id)) {
    await store.save(EntityType.routineStep, {
      for (final e in st.entries)
        if (!const {'id', 'createdAtUtc', 'updatedAtUtc', 'version'}.contains(e.key)) e.key: e.value,
      'workoutRoutineId': id,
    }, runHooks: false);
  }
  return id;
}

class RoutineDetailScreen extends ConsumerWidget {
  const RoutineDetailScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return AsyncBody(
      value: snap,
      builder: (s) {
        final routine = s.byId(EntityType.workoutRoutine, id);
        if (routine == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const EmptyState(icon: Icons.search_off, title: 'Routine not found'),
          );
        }
        final r = RoutineSummary.of(s, routine);
        final missing = EquipmentCheck.missingFor(r, s[EntityType.equipmentItem]);
        final builtIn = routine.flag('isBuiltIn');
        final deload = FitnessData.setsDelta(FitnessData.profile(s), AppTime.today()) != 0;
        final t = Theme.of(context).textTheme;
        return Scaffold(
          appBar: AppBar(
            title: Text(routine.str('name')),
            actions: [
              IconButton(
                tooltip: 'Duplicate',
                icon: const Icon(Icons.copy_all_outlined),
                onPressed: () async {
                  final copy = await duplicateRoutine(ref.read(localStoreProvider), s, routine);
                  if (context.mounted) context.pushReplacement('/life/fitness/routines/$copy/edit');
                },
              ),
              if (!builtIn) IconButton(tooltip: 'Edit routine', icon: const Icon(Icons.edit_outlined), onPressed: () => context.push('/life/fitness/routines/$id/edit')),
              if (!builtIn)
                IconButton(
                  tooltip: 'Delete routine',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    if (!await confirmDestructive(context, title: 'Delete routine?', message: 'Logged sessions stay in your history.')) return;
                    final store = ref.read(localStoreProvider);
                    for (final st in r.steps) {
                      await store.remove(EntityType.routineStep, st.id, runHooks: false);
                    }
                    await store.remove(EntityType.workoutRoutine, id);
                    if (context.mounted) context.pop();
                  },
                ),
            ],
          ),
          floatingActionButton: r.steps.isEmpty
              ? null
              : FloatingActionButton.extended(
                  backgroundColor: context.accentOf(AppModule.life),
                  foregroundColor: context.onAccent,
                  onPressed: () => context.push('/life/fitness/play/$id'),
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Start'),
                ),
          body: ListView(
            padding: pagePadding(context),
            children: [
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: _Kv('Total', secondsLabel(r.durationSeconds))),
                        Expanded(child: _Kv('Get ready', '${r.getReadySeconds} s')),
                        Expanded(child: _Kv('Calories', r.kcal == null ? '—' : '≈ ${r.kcal}')),
                      ],
                    ),
                    const SizedBox(height: Spacing.sm),
                    Text(
                      'Rest ${routine.integer('restBetweenExercisesSeconds', 15)} s between exercises · ${routine.integer('restBetweenSetsSeconds', 75)} s between sets'
                      '${routine.integer('rounds', 1) > 1 ? ' · ${routine.integer('rounds')} rounds' : ''}',
                      style: t.bodySmall,
                    ),
                    if (routine.str('goal') != 'conditioning')
                      Text('Strength sets rest longer than the cardio circuit so your muscles recover enough to keep the reps high.', style: t.bodySmall),
                    Text(
                      r.kcal == null ? 'Log your body weight to see a calorie estimate.' : 'Calories are an estimate from your latest weight (rest not counted).',
                      style: t.bodySmall,
                    ),
                    if (deload) Text('Deload week: one fewer set per exercise.', style: t.bodySmall?.copyWith(color: AppColors.info)),
                    if (builtIn) Text('Built-in routine – duplicate it to change exercises, time or rest.', style: t.bodySmall),
                  ],
                ),
              ),
              if (missing.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: Spacing.sm),
                  child: AppCard(accent: AppColors.warning, child: Text('Needs equipment you do not own:\n${missing.join('\n')}')),
                ),
              const SectionHeader('Exercises'),
              if (r.steps.isEmpty) const EmptyState(icon: Icons.playlist_add, title: 'No exercises yet', message: 'Edit the routine to add exercises.'),
              for (var i = 0; i < r.steps.length; i++)
                RecordTile(
                  leading: ExerciseIllustration(
                    illustrationKey: FitnessSeed.illustrationKeyFor(r.exercises[i]),
                    muscleGroups: r.exercises[i]?.strOrNull('muscleGroups'),
                    equipment: r.exercises[i]?.strOrNull('requiredEquipment'),
                    label: '${r.exercises[i]?.str('name') ?? 'Exercise'}: ${r.exercises[i]?.str('cues').replaceAll('\n', ', ') ?? ''}',
                    goblet: r.exercises[i]?.str('name').contains('goblet') ?? false,
                    size: 40,
                  ),
                  title: '${i + 1}. ${r.exerciseName(i)}',
                  subtitle: [
                    stepTarget(r.steps[i], r.exercises[i]),
                    loadLabel(r.steps[i].intOrNull('loadCount'), r.steps[i].intOrNull('loadGrams')),
                    if (r.steps[i].flag('slowTempo')) 'Tempo 3-1-1',
                    if (r.steps[i].strOrNull('notes') != null) r.steps[i].str('notes'),
                  ].join(' · '),
                ),
              const SizedBox(height: 96),
            ],
          ),
        );
      },
    );
  }
}

class _Kv extends StatelessWidget {
  const _Kv(this.k, this.v);

  final String k;
  final String v;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(k, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: context.mutedText)),
      Text(v, style: Theme.of(context).textTheme.titleMedium),
    ],
  );
}

/// Drag to reorder, set time or reps, sets, load and rest. Only exercises the user's equipment allows are offered first.
class RoutineBuilderScreen extends ConsumerWidget {
  const RoutineBuilderScreen({super.key, required this.id});

  final String id;

  Future<void> _addStep(BuildContext context, WidgetRef ref, DataSnapshot s, int count) async {
    final equipment = s[EntityType.equipmentItem];
    final all = [...s[EntityType.exerciseDefinition]]..sort((a, b) => a.str('name').compareTo(b.str('name')));
    final picked = await showModalBottomSheet<Json>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => _ExercisePicker(exercises: all, equipment: equipment),
    );
    if (picked == null) return;
    final timed = picked['kind'] == 'timed';
    await ref.read(localStoreProvider).save(EntityType.routineStep, {
      'workoutRoutineId': id,
      'exerciseId': picked.id,
      'sortOrder': count,
      'sets': timed ? 1 : 3,
      'durationSeconds': timed ? picked.integer('defaultDurationSeconds', 30) : null,
      'repMin': timed ? null : picked.intOrNull('repMin'),
      'repMax': timed ? null : picked.intOrNull('repMax'),
      'loadCount': picked.intOrNull('defaultLoadCount'),
      'loadGrams': picked.intOrNull('defaultLoadGrams'),
      'isPerSide': picked.flag('isPerSide'),
    });
    if (context.mounted && !EquipmentCheck.canDo(picked, equipment)) showSnack(context, '${picked.str('name')} needs equipment you do not own', error: true);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return AsyncBody(
      value: snap,
      builder: (s) {
        final routine = s.byId(EntityType.workoutRoutine, id);
        if (routine == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const EmptyState(icon: Icons.search_off, title: 'Routine not found'),
          );
        }
        if (routine.flag('isBuiltIn')) {
          return Scaffold(
            appBar: AppBar(title: Text(routine.str('name'))),
            body: EmptyState(
              icon: Icons.lock_outline,
              title: 'Built-in routines are read-only',
              message: 'Duplicate it to make an editable copy.',
              actionLabel: 'Duplicate',
              onAction: () async {
                final copy = await duplicateRoutine(ref.read(localStoreProvider), s, routine);
                if (context.mounted) context.pushReplacement('/life/fitness/routines/$copy/edit');
              },
            ),
          );
        }
        final r = RoutineSummary.of(s, routine);
        final missing = EquipmentCheck.missingFor(r, s[EntityType.equipmentItem]);
        return Scaffold(
          appBar: AppBar(
            title: Text('Edit ${routine.str('name')}'),
            actions: [
              IconButton(
                tooltip: 'Routine settings',
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => openEditor(context, EntityType.workoutRoutine, id: id),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            backgroundColor: context.accentOf(AppModule.life),
            foregroundColor: context.onAccent,
            onPressed: () => _addStep(context, ref, s, r.steps.length),
            icon: const Icon(Icons.add),
            label: const Text('Exercise'),
          ),
          body: Column(
            children: [
              Padding(
                padding: pagePadding(context),
                child: AppCard(
                  accent: missing.isEmpty ? null : AppColors.warning,
                  child: Text(
                    'Total ${secondsLabel(r.durationSeconds)} + ${r.getReadySeconds} s get ready · drag to reorder · tap to set time or reps, sets, load and rest'
                    '${missing.isEmpty ? '' : '\nNeeds equipment you do not own: ${missing.join(' · ')}'}',
                  ),
                ),
              ),
              Expanded(
                child: r.steps.isEmpty
                    ? const EmptyState(icon: Icons.playlist_add, title: 'Add your first exercise', message: 'Only exercises your equipment allows are shown first.')
                    : ReorderableListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                        itemCount: r.steps.length,
                        onReorderItem: (from, to) async {
                          final ordered = [...r.steps];
                          final moved = ordered.removeAt(from);
                          ordered.insert(to, moved);
                          final store = ref.read(localStoreProvider);
                          for (var i = 0; i < ordered.length; i++) {
                            if (ordered[i].integer('sortOrder') != i) await store.save(EntityType.routineStep, {...ordered[i], 'sortOrder': i}, runHooks: i == ordered.length - 1);
                          }
                        },
                        itemBuilder: (context, i) => Padding(
                          key: ValueKey(r.steps[i].id),
                          padding: const EdgeInsets.only(bottom: Spacing.sm),
                          child: RecordTile(
                            leading: ExerciseIllustration(
                              illustrationKey: FitnessSeed.illustrationKeyFor(r.exercises[i]),
                              muscleGroups: r.exercises[i]?.strOrNull('muscleGroups'),
                              equipment: r.exercises[i]?.strOrNull('requiredEquipment'),
                              label: '${r.exercises[i]?.str('name') ?? 'Exercise'}: ${r.exercises[i]?.str('cues').replaceAll('\n', ', ') ?? ''}',
                              goblet: r.exercises[i]?.str('name').contains('goblet') ?? false,
                              size: 40,
                            ),
                            title: '${i + 1}. ${r.exerciseName(i)}',
                            subtitle:
                                '${stepTarget(r.steps[i], r.exercises[i])} · ${loadLabel(r.steps[i].intOrNull('loadCount'), r.steps[i].intOrNull('loadGrams'))}'
                                '${r.steps[i].intOrNull('restSecondsOverride') == null ? '' : ' · rest ${r.steps[i].integer('restSecondsOverride')} s'}',
                            trailing: const Icon(Icons.drag_handle),
                            onTap: () => openEditor(context, EntityType.routineStep, id: r.steps[i].id),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ExercisePicker extends StatefulWidget {
  const _ExercisePicker({required this.exercises, required this.equipment});

  final List<Json> exercises;
  final List<Json> equipment;

  @override
  State<_ExercisePicker> createState() => _ExercisePickerState();
}

class _ExercisePickerState extends State<_ExercisePicker> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final list = widget.exercises.where((x) => _all || EquipmentCheck.canDo(x, widget.equipment)).toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.75,
        child: Column(
          children: [
            ListTile(
              title: Text('Add exercise', style: Theme.of(context).textTheme.titleLarge),
              subtitle: Text(_all ? 'Showing everything – some need equipment you do not own' : 'Only exercises you can do with your equipment'),
              trailing: TextButton(onPressed: () => setState(() => _all = !_all), child: Text(_all ? 'Mine only' : 'Show all')),
            ),
            Expanded(
              child: ListView(
                children: [
                  for (final x in list)
                    ListTile(
                      leading: ExerciseIllustration(
                        illustrationKey: FitnessSeed.illustrationKeyFor(x),
                        muscleGroups: x.strOrNull('muscleGroups'),
                        equipment: x.strOrNull('requiredEquipment'),
                        label: '${x.str('name')}: ${x.str('cues').replaceAll('\n', ', ')}',
                        goblet: x.str('name').contains('goblet'),
                        size: 40,
                      ),
                      title: Text(x.str('name')),
                      subtitle: Text(
                        [
                          x['kind'] == 'timed' ? '${x.integer('defaultDurationSeconds')} s' : '${x.intOrNull('repMin') ?? ''}–${x.intOrNull('repMax') ?? 'max'} reps',
                          loadLabel(x.intOrNull('defaultLoadCount'), x.intOrNull('defaultLoadGrams')),
                          if (!EquipmentCheck.canDo(x, widget.equipment)) 'needs equipment you do not own',
                        ].join(' · '),
                      ),
                      onTap: () => Navigator.pop(context, x),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =====================================================================================================  Lists

class TrainingScheduleScreen extends ConsumerWidget {
  const TrainingScheduleScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(snapshotProvider).value;
    final routines = s?.index(EntityType.workoutRoutine) ?? const <String, Json>{};
    return EntityListScreen(
      type: EntityType.workoutScheduleSlot,
      title: 'Weekly training plan',
      emptyIcon: Icons.calendar_view_week,
      emptyMessage: 'Run the fitness setup to add strength days and optional conditioning.',
      header: (context, _) => Padding(
        padding: const EdgeInsets.only(bottom: Spacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'This week is week ${TrainingWeek.parity(AppTime.today()) == 1 ? 'A' : 'B'}. Strength follows your selected goal; "Burn 100 Calories" stays optional and at most twice a week. '
              'Workouts are placed in shift-free time, never during cab travel, inside a shift or within an hour of your sleep block.',
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.swap_horiz),
                label: const Text('Choose a weekly split'),
                onPressed: () => showTimedSplits(context, ref),
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.refresh),
                label: const Text('Re-plan the next 14 days'),
                onPressed: () async {
                  await refreshUpcomingFitness(ref.read(localStoreProvider), days: 14);
                  if (context.mounted) showSnack(context, 'Planner updated. Blocks you edited were left alone.');
                },
              ),
            ),
          ],
        ),
      ),
      sort: (a, b) {
        final c = weekdays.indexOf(a.str('dayOfWeek')).compareTo(weekdays.indexOf(b.str('dayOfWeek')));
        return c != 0 ? c : a.integer('weekParity').compareTo(b.integer('weekParity'));
      },
      groupBy: (r) => weekdayLabels[r['dayOfWeek']] ?? r.str('dayOfWeek'),
      tileBuilder: (context, r) => RecordTile(
        leading: Icon(
          r['kind'] == 'walk'
              ? Icons.directions_walk
              : r['kind'] == 'conditioning'
              ? Icons.local_fire_department_outlined
              : Icons.fitness_center,
        ),
        title: r['kind'] == 'walk' ? 'Light walk · ${r.integer('durationMinutes', 30)} min' : routines[r['workoutRoutineId']]?.str('name') ?? 'Routine',
        subtitle: [
          const {0: 'Every week', 1: 'Week A', 2: 'Week B'}[r.integer('weekParity')] ?? '',
          if (r.flag('isOptional')) 'optional',
          if (r['isActive'] == false) 'paused',
        ].join(' · '),
        onTap: () => openEditor(context, EntityType.workoutScheduleSlot, id: r.id),
      ),
    );
  }
}

class EquipmentScreen extends StatelessWidget {
  const EquipmentScreen({super.key});

  @override
  Widget build(BuildContext context) => EntityListScreen(
    type: EntityType.equipmentItem,
    title: 'Equipment',
    emptyIcon: Icons.fitness_center,
    emptyMessage: 'A mat and your body weight are always available. Add dumbbells, bands or a bench you own.',
    header: (context, _) => const Padding(
      padding: EdgeInsets.only(bottom: Spacing.sm),
      child: Text('The routine builder only offers exercises you can do with this equipment (a mat and body weight are always available).'),
    ),
    tileBuilder: (context, r) => RecordTile(
      leading: const Icon(Icons.fitness_center),
      title: r.str('name'),
      subtitle: '${r.integer('quantity', 1)} × ${r.intOrNull('loadGrams') == null ? r.str('type') : loadLabel(1, r.intOrNull('loadGrams')).replaceFirst('1 × ', '')}',
      onTap: () => openEditor(context, EntityType.equipmentItem, id: r.id),
    ),
  );
}

class ExerciseLibraryScreen extends ConsumerWidget {
  const ExerciseLibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final equipment = ref.watch(snapshotProvider).value?[EntityType.equipmentItem] ?? const <Json>[];
    return EntityListScreen(
      type: EntityType.exerciseDefinition,
      title: 'Exercise library',
      emptyIcon: Icons.menu_book_outlined,
      filters: [
        ListFilter('I can do', (x) => EquipmentCheck.canDo(x, equipment)),
        const ListFilter('All', _all),
        const ListFilter('Timed', _timed),
        const ListFilter('Reps', _reps),
        for (final area in BodyArea.values) ListFilter(area.label, area.matches),
      ],
      tileBuilder: (context, x) => RecordTile(
        leading: ExerciseIllustration(
          illustrationKey: FitnessSeed.illustrationKeyFor(x),
          muscleGroups: x.strOrNull('muscleGroups'),
          equipment: x.strOrNull('requiredEquipment'),
          label: '${x.str('name')}: ${x.str('cues').replaceAll('\n', ', ')}',
          goblet: x.str('name').contains('goblet'),
          size: 40,
        ),
        title: x.str('name'),
        subtitle: [
          x['kind'] == 'timed' ? '${x.integer('defaultDurationSeconds')} s' : '${x.intOrNull('repMin') ?? ''}–${x.intOrNull('repMax') ?? 'max'} reps',
          x.str('muscleGroups').replaceAll(',', ', '),
          if (!EquipmentCheck.canDo(x, equipment)) 'needs equipment you do not own',
        ].where((p) => p.isNotEmpty).join(' · '),
        onTap: () => openEditor(context, EntityType.exerciseDefinition, id: x.id),
      ),
    );
  }
}

bool _all(Json _) => true;
bool _timed(Json x) => x['kind'] == 'timed';
bool _reps(Json x) => x['kind'] == 'reps';

/// Exercise library filters. Push and pull look at the main (first) muscle only, so a deadlift does not count as a pull.
enum BodyArea {
  chest('Chest', {'chest'}),
  back('Back', {'back'}),
  legs('Legs', {'quads', 'glutes', 'hamstrings', 'calves'}),
  arms('Arms', {'biceps', 'triceps', 'forearms'}),
  push('Push', {'chest', 'shoulders', 'triceps'}, mainOnly: true),
  pull('Pull', {'back', 'biceps', 'forearms'}, mainOnly: true),
  pelvicFloor('Pelvic floor', {'pelvic floor'});

  const BodyArea(this.label, this.muscles, {this.mainOnly = false});

  final String label;
  final Set<String> muscles;
  final bool mainOnly;

  bool matches(Json x) {
    final all = x.str('muscleGroups').toLowerCase().split(',').map((m) => m.trim()).where((m) => m.isNotEmpty);
    return (mainOnly ? all.take(1) : all).any(muscles.contains);
  }
}

class WorkoutSessionsScreen extends StatelessWidget {
  const WorkoutSessionsScreen({super.key});

  @override
  Widget build(BuildContext context) => EntityListScreen(
    type: EntityType.workoutSession,
    title: 'Workout sessions',
    emptyIcon: Icons.history,
    emptyMessage: 'Finish a workout in the player to log it here and in your health history.',
    sort: (a, b) => b.str('startedAtUtc').compareTo(a.str('startedAtUtc')),
    groupBy: (r) => r.date('date') == null ? '' : DateFmt.day(r.date('date')!),
    tileBuilder: (context, r) {
      final minutes = (r.utc('endedAtUtc') ?? DateTime(0)).difference(r.utc('startedAtUtc') ?? DateTime(0)).inMinutes;
      return RecordTile(
        leading: Icon(r['status'] == 'completed' ? Icons.check_circle_outline : Icons.timelapse),
        title: r.str('routineName'),
        subtitle:
            '${r.str('status').capitalized} · $minutes min · ≈ ${r.integer('estimatedKcal')} kcal (estimate)${r.intOrNull('rpe') == null ? '' : ' · RPE ${r.integer('rpe')}'}',
        onTap: () => openEditor(context, EntityType.workoutSession, id: r.id),
      );
    },
  );
}
