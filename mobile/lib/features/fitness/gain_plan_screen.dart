import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/fitness.dart';
import '../../core/domain/fitness_data.dart';
import '../../core/domain/fitness_insights.dart';
import '../../core/domain/fitness_reschedule.dart';
import '../../core/domain/gain_program.dart';
import '../../core/domain/snapshot.dart';
import '../../core/domain/wellbeing.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../insights/insights_screen.dart';

enum WeightRange { daily, weekly, monthly }

typedef WeightPoint = ({DateTime date, double kg});

DateTime _monday(DateTime d) => DateTime(d.year, d.month, d.day - (d.weekday - 1));

/// Chart points: 7-day averages of the last 30 days, weekly averages (12 weeks) or monthly averages (12 months).
List<WeightPoint> weightSeries(List<(DateTime, double)> readings, DateTime today, WeightRange range) {
  if (range == WeightRange.daily) {
    final from = DateTime(today.year, today.month, today.day - 29);
    return [
      for (final r in [...readings]..sort((a, b) => a.$1.compareTo(b.$1)))
        if (!r.$1.isBefore(from) && !r.$1.isAfter(today)) (date: r.$1, kg: GainFeedback.movingAverage(readings, r.$1)!),
    ];
  }
  final weekly = range == WeightRange.weekly;
  final from = weekly ? DateTime(today.year, today.month, today.day - (today.weekday - 1) - 77) : DateTime(today.year, today.month - 11);
  final groups = <DateTime, List<double>>{};
  for (final (date, kg) in readings) {
    if (date.isBefore(from) || date.isAfter(today)) continue;
    (groups[weekly ? _monday(date) : DateTime(date.year, date.month)] ??= []).add(kg);
  }
  return [for (final e in groups.entries) (date: e.key, kg: e.value.reduce((a, b) => a + b) / e.value.length)]..sort((a, b) => a.date.compareTo(b.date));
}

/// First weigh-in on or after the day the weight goal was created (otherwise the last one before it).
double? startWeightKg(DataSnapshot s, Json goal) {
  final readings = WeightTrend.readings(s[EntityType.healthRecord])..sort((a, b) => a.$1.compareTo(b.$1));
  final created = goal.utc('createdAtUtc');
  if (readings.isEmpty || created == null) return readings.firstOrNull?.$2;
  final day = AppTime.dateOnly(AppTime.local(created));
  return (readings.where((r) => !r.$1.isBefore(day)).firstOrNull ?? readings.last).$2;
}

/// Best set work per exercise: first and latest session with that exercise.
final class ExerciseTrend {
  const ExerciseTrend(this.name, this.sessions, this.first, this.last);

  final String name;
  final int sessions;
  final Json first;
  final Json last;

  static List<int> _reps(Json r) => [for (final x in (r['reps'] as List? ?? const [])) (x as num).toInt()];

  static int _total(Json r) => _reps(r).isEmpty ? r.integer('actualSeconds') : _reps(r).fold(0, (a, b) => a + b);

  static String describe(Json r) => _reps(r).isEmpty
      ? '${r.integer('actualSeconds')} s'
      : '${_reps(r).join('/')} reps${r['loadGrams'] == null ? '' : ' at ${loadLabel(r.intOrNull('loadCount'), r.intOrNull('loadGrams'))}'}';

  String get change {
    if (sessions < 2) return 'First session logged';
    int load(Json r) => r.integer('loadGrams') * r.integer('loadCount', 1);
    if (load(last) != load(first)) return load(last) > load(first) ? 'Heavier than the first session' : 'Lighter than the first session';
    final d = _total(last) - _total(first);
    final unit = _reps(last).isEmpty ? 's' : 'reps';
    return d == 0 ? 'Same as the first session' : '${d > 0 ? '+' : ''}$d $unit since the first session';
  }

  static List<ExerciseTrend> of(DataSnapshot s) {
    final byExercise = <String, List<Json>>{};
    final sessions = s[EntityType.workoutSession].where((w) => w['status'] != 'abandoned').toList()..sort((a, b) => a.str('startedAtUtc').compareTo(b.str('startedAtUtc')));
    for (final w in sessions) {
      for (final r in sessionResultsOf(w)) {
        if (r['skipped'] == true || r['exerciseId'] == null || _total(r) == 0) continue;
        (byExercise[r.str('exerciseId')] ??= []).add(r);
      }
    }
    final names = s.index(EntityType.exerciseDefinition);
    return [for (final e in byExercise.entries) ExerciseTrend(names[e.key]?.str('name') ?? e.value.last.str('name', 'Exercise'), e.value.length, e.value.first, e.value.last)]
      ..sort((a, b) => a.name.compareTo(b.name));
  }
}

/// Target-weight progress, calculated targets, today's tracking, weekly summary and recommendations in one place.
class GainPlanScreen extends ConsumerWidget {
  const GainPlanScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Weight-gain plan'),
        actions: [IconButton(tooltip: 'Change targets', icon: const Icon(Icons.tune), onPressed: () => context.push('/life/fitness/setup'))],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: context.accentOf(AppModule.life),
        foregroundColor: context.onAccent,
        onPressed: () => showDialog<void>(context: context, builder: (_) => const LogWeightDialog()),
        icon: const Icon(Icons.monitor_weight_outlined),
        label: const Text('Log weight'),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final today = AppTime.today();
          final plate = DayPlate.of(s, today);
          final target = plate.target;
          if (target == null || FitnessData.profile(s)?['fitnessGoal'] != 'gain') {
            return EmptyState(
              icon: Icons.trending_up,
              title: 'Set up your weight-gain plan',
              message: target == null ? 'Still needed: ${plate.missing.join(', ')}.' : 'Choose “Increase weight” as your goal to use this plan.',
              actionLabel: 'Open setup',
              onAction: () => context.push('/life/fitness/setup'),
            );
          }
          final dismissed = ref.watch(dismissedInsightsProvider);
          final insights = fitnessInsights(s, AppTime.nowUtc()).where((i) => !dismissed.contains(i.key)).toList();
          final left = <Widget>[
            GainProgressCard(snapshot: s),
            _Gap(WeightChartCard(snapshot: s)),
            const SectionHeader('Daily targets', icon: Icons.track_changes),
            _TargetsCard(target: target),
            const SectionHeader('Exercise progress', icon: Icons.fitness_center),
            _ExerciseCard(snapshot: s),
          ];
          final right = <Widget>[
            const SectionHeader('Today', icon: Icons.today_outlined),
            _TodayGrid(snapshot: s, plate: plate),
            MissedWorkoutCard(snapshot: s),
            const SectionHeader('This week', icon: Icons.date_range_outlined),
            _WeekCard(snapshot: s, target: target),
            const SectionHeader('Recommendations', icon: Icons.lightbulb_outline),
            if (insights.isEmpty)
              const AppCard(child: Text('Nothing to change right now. Log meals, workouts and at least 4 weigh-ins every 2 weeks to keep these useful.'))
            else
              for (final i in insights) Padding(padding: const EdgeInsets.only(bottom: Spacing.sm), child: InsightCard(insight: i)),
          ];
          return LayoutBuilder(
            builder: (context, c) => ListView(
              padding: pagePadding(context, maxWidth: 1200),
              children: [
                if (c.maxWidth >= 900)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: left)),
                      const SizedBox(width: Spacing.xl),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: right)),
                    ],
                  )
                else ...[
                  ...left.take(2),
                  ...right,
                  ...left.skip(2),
                ],
                const SizedBox(height: Spacing.lg),
                Text('Calories, nutrition and dates are estimates, not medical advice. Food first: no supplements are needed to reach these targets.', style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 96),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Gap extends StatelessWidget {
  const _Gap(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(top: Spacing.md), child: child);
}

String _kg(double v) => '${v.toStringAsFixed(1)} kg';

class GainProgressCard extends StatelessWidget {
  const GainProgressCard({super.key, required this.snapshot});

  final DataSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final goal = WeightTrend.activeGoal(snapshot);
    final today = AppTime.today();
    final readings = WeightTrend.readings(snapshot[EntityType.healthRecord]);
    final latest = FitnessData.latestWeightKg(snapshot[EntityType.healthRecord])!;
    final current = GainFeedback.movingAverage(readings, today) ?? latest;
    if (goal == null) {
      return AppCard(
        accent: context.accentOf(AppModule.life),
        onTap: () => context.push('/life/fitness/setup'),
        child: Text('Current weight ${_kg(current)}. Add a target weight in the setup to see your timeline.', style: t.titleSmall),
      );
    }
    final target = goal.dbl('targetValue');
    final start = startWeightKg(snapshot, goal) ?? current;
    final profile = FitnessData.profile(snapshot)!;
    final surplus = profile.integer('calorieSurplusKcal', 400) + profile.integer('calorieAdjustmentKcal');
    final plan = GainPlanMath.timeline(current, target, surplus, profile.integer('gainRateMinGramsPerWeek', 250), profile.integer('gainRateMaxGramsPerWeek', 500));
    final rate = GainFeedback.weeklyRate(readings, today);
    final date = rate == null ? null : GainPlanMath.projectedDate(current, target, rate, today);
    final left = target - current;
    final progress = GainPlanMath.progress(start, current, target);
    return AppCard(
      accent: context.accentOf(AppModule.life),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${_kg(current)} of ${_kg(target)}', style: t.headlineSmall),
          Text(GainFeedback.movingAverage(readings, today) == null ? 'Latest weigh-in' : '7-day average · latest ${_kg(latest)}', style: t.bodySmall),
          const SizedBox(height: Spacing.sm),
          ProgressLine(value: progress, color: context.accentOf(AppModule.life), label: 'Progress to target weight'),
          const SizedBox(height: Spacing.xs),
          Text('Started at ${_kg(start)} · ${left <= 0 ? 'target reached' : '${_kg(left)} to go'} · ${(progress * 100).round()}%', style: t.bodySmall),
          const SizedBox(height: Spacing.sm),
          if (left <= 0)
            const Text('You reached your target. Set a new one, or lower the surplus in the setup to hold this weight.')
          else ...[
            Text(
              rate == null
                  ? 'Your actual pace appears after two weeks of weigh-ins.'
                  : date == null
                  ? 'Actual pace: ${rate.toStringAsFixed(2)} kg/week – not moving towards the target yet.'
                  : 'Actual pace: ${rate.toStringAsFixed(2)} kg/week – about ${DateFmt.date(date)} at this pace.',
            ),
            const SizedBox(height: Spacing.xs),
            Text(
              'Plan estimate: ${plan.expectedWeeks == null ? 'no surplus set' : 'about ${plan.expectedWeeks} weeks at +$surplus kcal a day'}'
              '${plan.fastestWeeks == null || plan.slowestWeeks == null ? '' : ' (${plan.fastestWeeks}–${plan.slowestWeeks} weeks across your weekly gain range)'}.',
              style: t.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class WeightChartCard extends StatefulWidget {
  const WeightChartCard({super.key, required this.snapshot});

  final DataSnapshot snapshot;

  @override
  State<WeightChartCard> createState() => _WeightChartCardState();
}

class _WeightChartCardState extends State<WeightChartCard> {
  WeightRange _range = WeightRange.daily;
  bool _table = false;

  String _label(DateTime d) => _range == WeightRange.monthly ? DateFmt.month(d) : DateFmt.shortDate(d);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = context.accentOf(AppModule.life);
    final surface = Theme.of(context).cardTheme.color ?? Theme.of(context).colorScheme.surface;
    final points = weightSeries(WeightTrend.readings(widget.snapshot[EntityType.healthRecord]), AppTime.today(), _range);
    final target = (WeightTrend.activeGoal(widget.snapshot)?['targetValue'] as num?)?.toDouble();
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(switch (_range) {
            WeightRange.daily => 'Weight, 7-day average – last 30 days (kg)',
            WeightRange.weekly => 'Weekly average weight (kg)',
            WeightRange.monthly => 'Monthly average weight (kg)',
          }, style: t.titleSmall),
          const SizedBox(height: Spacing.sm),
          SegmentedButton<WeightRange>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: WeightRange.daily, label: Text('Daily')),
              ButtonSegment(value: WeightRange.weekly, label: Text('Weekly')),
              ButtonSegment(value: WeightRange.monthly, label: Text('Monthly')),
            ],
            selected: {_range},
            onSelectionChanged: (v) => setState(() => _range = v.first),
          ),
          const SizedBox(height: Spacing.md),
          if (points.length < 2)
            const Padding(padding: EdgeInsets.symmetric(vertical: Spacing.lg), child: Text('Two points are needed to draw this chart. Weigh in on most mornings, before breakfast.'))
          else ...[
            SizedBox(height: 200, child: _chart(context, points, target, c, surface)),
            TextButton(onPressed: () => setState(() => _table = !_table), child: Text(_table ? 'Hide values' : 'Show values')),
            if (_table)
              for (final (i, p) in points.indexed.toList().reversed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Expanded(child: Text(_label(p.date))),
                      Text('${p.kg.toStringAsFixed(2)} kg'),
                      SizedBox(
                        width: 72,
                        child: Text(i == 0 ? '' : '${p.kg >= points[i - 1].kg ? '+' : ''}${(p.kg - points[i - 1].kg).toStringAsFixed(2)}', textAlign: TextAlign.end, style: t.bodySmall),
                      ),
                    ],
                  ),
                ),
          ],
        ],
      ),
    );
  }

  Widget _chart(BuildContext context, List<WeightPoint> points, double? target, Color c, Color surface) {
    final muted = Theme.of(context).textTheme.labelSmall?.copyWith(color: context.mutedText);
    final lowest = points.map((p) => p.kg).reduce(math.min);
    final highest = points.map((p) => p.kg).reduce(math.max);
    // The target joins the scale only when it is close; otherwise it would flatten the week-to-week change.
    final showTarget = target != null && target <= highest + 2 && target >= lowest - 2;
    final lo = (math.min(lowest, showTarget ? target : lowest) - 0.5).floorToDouble();
    final hi = (math.max(highest, showTarget ? target : highest) + 0.5).ceilToDouble();
    final first = points.first.date;
    double x(DateTime d) => DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(first.year, first.month, first.day)).inDays.toDouble();
    final span = x(points.last.date);
    final step = math.max(1, (hi - lo) / 4).ceilToDouble();
    return Semantics(
      label: 'Weight chart from ${points.first.kg.toStringAsFixed(1)} to ${points.last.kg.toStringAsFixed(1)} kg',
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: span,
          minY: lo,
          maxY: hi,
          gridData: FlGridData(
            drawVerticalLine: false,
            horizontalInterval: step,
            getDrawingHorizontalLine: (_) => FlLine(color: context.borderColor, strokeWidth: 1),
          ),
          borderData: FlBorderData(show: false),
          extraLinesData: ExtraLinesData(
            horizontalLines: [
              if (showTarget)
                HorizontalLine(
                  y: target,
                  color: context.mutedText,
                  strokeWidth: 1.5,
                  dashArray: [6, 4],
                  label: HorizontalLineLabel(show: true, alignment: Alignment.topLeft, style: muted, labelResolver: (_) => 'Target ${_kg(target)}'),
                ),
            ],
          ),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(showTitles: true, reservedSize: 32, interval: step, getTitlesWidget: (v, _) => Text(v.toStringAsFixed(0), style: muted)),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 24,
                interval: math.max(1, span / 3),
                maxIncluded: false,
                getTitlesWidget: (v, meta) => SideTitleWidget(
                  meta: meta,
                  fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
                  child: Text(DateFmt.shortDate(DateTime(first.year, first.month, first.day + v.round())), style: muted),
                ),
              ),
            ),
          ),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipColor: (_) => Theme.of(context).colorScheme.inverseSurface,
              getTooltipItems: (spots) => [
                for (final sp in spots)
                  LineTooltipItem(
                    '${sp.y.toStringAsFixed(2)} kg\n${_label(points[sp.spotIndex].date)}',
                    Theme.of(context).textTheme.labelMedium!.copyWith(color: Theme.of(context).colorScheme.onInverseSurface),
                  ),
              ],
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: [for (final p in points) FlSpot(x(p.date), p.kg)],
              color: c,
              barWidth: 2,
              isStrokeCapRound: true,
              isStrokeJoinRound: true,
              dotData: FlDotData(
                checkToShowDot: (spot, _) => points.length <= 12 || spot.x == span,
                getDotPainter: (_, _, _, _) => FlDotCirclePainter(radius: 4, color: c, strokeWidth: 2, strokeColor: surface),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TargetsCard extends StatelessWidget {
  const _TargetsCard({required this.target});

  final DietTarget target;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final rows = [
      ('BMR (Mifflin–St Jeor)', '${target.bmr.round()} kcal'),
      ('Maintenance (× ${target.activityFactor} activity)', '${target.maintenance} kcal'),
      ('Surplus', '+${target.surplusKcal} kcal'),
      if (target.adjustmentKcal != 0) ('Adjustment from your progress', '${target.adjustmentKcal > 0 ? '+' : ''}${target.adjustmentKcal} kcal'),
      if (target.conditioningKcal != 0) ('Conditioning today', '+${target.conditioningKcal} kcal'),
      ('Protein (${target.proteinPerKg} g/kg)', '${target.proteinG} g'),
      ('Fat (${target.fatPercent}%)', '${target.fatG} g'),
      ('Carbohydrates (the rest)', '${target.carbsG} g'),
    ];
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${target.targetKcal} kcal a day', style: t.titleLarge),
          Text('Estimated from your profile and latest weigh-in', style: t.bodySmall),
          const SizedBox(height: Spacing.sm),
          for (final (k, v) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [Expanded(child: Text(k)), Text(v, style: t.titleSmall)]),
            ),
          TextButton(onPressed: () => context.push('/life/fitness/setup'), child: const Text('Change targets')),
        ],
      ),
    );
  }
}

class _TodayGrid extends StatelessWidget {
  const _TodayGrid({required this.snapshot, required this.plate});

  final DataSnapshot snapshot;
  final DayPlate plate;

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    final iso = AppTime.isoDate(plate.date);
    final target = plate.target!;
    final water = s[EntityType.healthRecord].where((r) => r['metric'] == 'water' && r['date'] == iso).fold(0.0, (a, r) => a + r.dbl('value'));
    final meals = plate.slots.where((x) => x.items.isNotEmpty).toList();
    final eaten = meals.where((x) => slotEaten(s, x, plate.date)).length;
    final blocks = s[EntityType.calendarEvent].where((e) => e['routineKind'] == 'workout' && e['routineDate'] == iso && e['linkedEntityType'] == 'WorkoutRoutine').toList();
    final trained = s[EntityType.workoutSession].any((w) => w['date'] == iso && w['status'] != 'abandoned');
    final sleep = s[EntityType.healthRecord].where((r) => r['metric'] == 'sleep' && r['date'] == iso).toList();
    final energy = EnergyStats.daily(s[EntityType.energyCheckIn], plate.date, days: 1).first;
    return StatGrid(
      children: [
        StatTile(
          label: 'Calories',
          icon: Icons.local_fire_department_outlined,
          value: '${plate.loggedKcal.round()} kcal',
          caption: 'of ${target.targetKcal} (estimate)',
          onTap: () => context.push('/life/diet'),
        ),
        StatTile(
          label: 'Protein',
          icon: Icons.egg_alt_outlined,
          value: '${plate.loggedProtein.round()} g',
          caption: 'of ${target.proteinG} g (estimate)',
          onTap: () => context.push('/life/diet'),
        ),
        StatTile(
          label: 'Water',
          icon: Icons.water_drop_outlined,
          value: '${(water / 1000).toStringAsFixed(2)} l',
          caption: 'of ${(waterTargetMl(s, plate.date) / 1000).toStringAsFixed(1)} l',
          onTap: () => context.push('/life/diet'),
        ),
        StatTile(label: 'Meals', icon: Icons.restaurant_outlined, value: '$eaten of ${meals.length}', caption: 'logged today', onTap: () => context.push('/life/diet')),
        StatTile(
          label: 'Workout',
          icon: Icons.fitness_center,
          value: trained
              ? 'Done'
              : blocks.isEmpty
              ? 'Rest day'
              : DateFmt.time(AppTime.local(blocks.first.utc('startUtc')!)),
          caption: blocks.isEmpty ? null : blocks.first.str('title').replaceFirst('Workout: ', ''),
          onTap: () => context.push('/life/fitness'),
        ),
        StatTile(
          label: 'Sleep',
          icon: Icons.bedtime_outlined,
          value: sleep.isEmpty ? 'Not logged' : DateFmt.duration(sleep.fold(0, (a, r) => a + r.integer('value'))),
          caption: 'target ${DateFmt.duration(FitnessData.profile(s)?.integer('sleepTargetMinutes', 480) ?? 480)}',
          onTap: () => context.push('/life/sleep'),
        ),
        StatTile(
          label: 'Energy',
          icon: Icons.bolt_outlined,
          value: energy == null ? 'Not logged' : '${energy.toStringAsFixed(energy == energy.roundToDouble() ? 0 : 1)} of 5',
          caption: 'today’s check-ins',
          onTap: () => context.push('/checkin'),
        ),
      ],
    );
  }
}

/// Sessions that were planned but not done, with the time Core360 would move each to.
class MissedWorkoutCard extends ConsumerStatefulWidget {
  const MissedWorkoutCard({super.key, required this.snapshot});

  final DataSnapshot snapshot;

  @override
  ConsumerState<MissedWorkoutCard> createState() => _MissedWorkoutCardState();
}

class _MissedWorkoutCardState extends ConsumerState<MissedWorkoutCard> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) showSnack(context, 'Could not update the schedule. Please try again.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = AppTime.nowUtc();
    final missed = missedWorkouts(widget.snapshot, now);
    if (missed.isEmpty) return const SizedBox.shrink();
    final store = ref.read(localStoreProvider);
    final times = {for (final m in missed) m.id: makeUpTime(widget.snapshot, m, now)};
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.md),
      child: AppCard(
        accent: AppColors.warning,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Missed workout', style: Theme.of(context).textTheme.titleSmall),
            for (final m in missed) ...[
              const SizedBox(height: Spacing.sm),
              Text(
                '${m.str('title').replaceFirst('Workout: ', '')} on ${DateFmt.day(DateTime.parse(m.str('routineDate')))}. '
                '${times[m.id] == null ? 'No free slot in the next two days – continue with your next planned session.' : 'Free slot: ${DateFmt.day(AppTime.local(times[m.id]!))}, ${DateFmt.time(AppTime.local(times[m.id]!))}.'}',
              ),
              TextButton(onPressed: _busy ? null : () => _run(() => skipBlock(store, m)), child: const Text('Skip this session')),
            ],
            if (times.values.any((t) => t != null))
              FilledButton.tonal(onPressed: _busy ? null : () => _run(() => rescheduleMissedWorkouts(store)), child: const Text('Move to the free slot')),
          ],
        ),
      ),
    );
  }
}

class _WeekCard extends StatelessWidget {
  const _WeekCard({required this.snapshot, required this.target});

  final DataSnapshot snapshot;
  final DietTarget target;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final today = AppTime.today();
    final days = [for (var i = 6; i >= 0; i--) DateTime(today.year, today.month, today.day - i)];
    final kcal = <double>[];
    final protein = <double>[];
    for (final d in days) {
      final iso = AppTime.isoDate(d);
      final logs = snapshot[EntityType.healthRecord].where((r) => r['metric'] == 'meal' && r['date'] == iso);
      kcal.add(logs.fold(0, (a, r) => a + r.dbl('value')));
      protein.add(logs.fold(0, (a, r) => a + loggedProteinG(r)));
    }
    final review = FitnessReview.of(snapshot, days.first, DateTime(today.year, today.month, today.day + 1));
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DayBars(title: 'Calories eaten (kcal, estimate)', days: days, values: kcal, target: target.targetKcal.toDouble(), unit: 'kcal'),
          const SizedBox(height: Spacing.lg),
          DayBars(title: 'Protein eaten (g, estimate)', days: days, values: protein, target: target.proteinG.toDouble(), unit: 'g'),
          const SizedBox(height: Spacing.md),
          Text('Last 7 days', style: t.titleSmall),
          if (review == null)
            const Text('Nothing logged yet this week.')
          else ...[
            for (final (k, v) in review.rows())
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(child: Text(k)),
                    const SizedBox(width: Spacing.sm),
                    Flexible(child: Text(v, style: t.titleSmall, textAlign: TextAlign.end)),
                  ],
                ),
              ),
          ],
          TextButton(onPressed: () => context.push('/reports'), child: const Text('Open weekly review')),
        ],
      ),
    );
  }
}

/// Seven daily bars against a dashed target line. Days without a log have no bar.
class DayBars extends StatelessWidget {
  const DayBars({super.key, required this.title, required this.days, required this.values, required this.target, required this.unit});

  final String title;
  final List<DateTime> days;
  final List<double> values;
  final double target;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.labelSmall?.copyWith(color: context.mutedText);
    final top = math.max(target, values.fold(0.0, math.max)) * 1.2;
    return Semantics(
      label: '$title. ${[for (final (i, d) in days.indexed) '${DateFmt.weekday(d)} ${values[i].round()}'].join(', ')}. Target ${target.round()} $unit',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: Spacing.sm),
            SizedBox(
              height: 120,
              child: BarChart(
                BarChartData(
                  maxY: top,
                  gridData: const FlGridData(show: false),
                  borderData: FlBorderData(show: false),
                  extraLinesData: ExtraLinesData(
                    extraLinesOnTop: true,
                    horizontalLines: [
                      HorizontalLine(
                        y: target,
                        color: context.mutedText,
                        strokeWidth: 1.5,
                        dashArray: [6, 4],
                        label: HorizontalLineLabel(show: true, alignment: Alignment.topLeft, style: muted, labelResolver: (_) => 'Target ${target.round()} $unit'),
                      ),
                    ],
                  ),
                  titlesData: FlTitlesData(
                    leftTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    topTitles: const AxisTitles(),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(showTitles: true, reservedSize: 20, getTitlesWidget: (v, _) => Text(DateFmt.weekday(days[v.toInt()]).substring(0, 3), style: muted)),
                    ),
                  ),
                  barTouchData: BarTouchData(
                    touchTooltipData: BarTouchTooltipData(
                      fitInsideHorizontally: true,
                      fitInsideVertically: true,
                      getTooltipColor: (_) => Theme.of(context).colorScheme.inverseSurface,
                      getTooltipItem: (g, _, rod, _) => BarTooltipItem(
                        '${rod.toY.round()} $unit\n${DateFmt.day(days[g.x])}',
                        Theme.of(context).textTheme.labelMedium!.copyWith(color: Theme.of(context).colorScheme.onInverseSurface),
                      ),
                    ),
                  ),
                  barGroups: [
                    for (final (i, v) in values.indexed)
                      BarChartGroupData(
                        x: i,
                        barRods: [BarChartRodData(toY: v, color: context.accentOf(AppModule.life), width: 18, borderRadius: const BorderRadius.vertical(top: Radius.circular(4)))],
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExerciseCard extends ConsumerWidget {
  const _ExerciseCard({required this.snapshot});

  final DataSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final trends = ExerciseTrend.of(snapshot);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (trends.isEmpty) const Text('Complete a workout in the player to track reps and weight per exercise.'),
          for (final x in trends)
            Padding(
              padding: const EdgeInsets.only(bottom: Spacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Text(x.name, style: t.titleSmall), Text('Last: ${ExerciseTrend.describe(x.last)}'), Text(x.change, style: t.bodySmall)],
              ),
            ),
          if (GainProgram.isActive(snapshot))
            TextButton(
              onPressed: () async {
                try {
                  final changed = await GainProgram.refitLoads(ref.read(localStoreProvider));
                  if (context.mounted) showSnack(context, changed == 0 ? 'Loads already match your dumbbells' : 'Updated $changed exercise(s) to your dumbbells');
                } catch (_) {
                  if (context.mounted) showSnack(context, 'Could not update the loads. Please try again.', error: true);
                }
              },
              child: const Text('Match loads to my dumbbells'),
            ),
          TextButton(onPressed: () => context.push('/life/fitness/equipment'), child: const Text('Edit equipment')),
        ],
      ),
    );
  }
}

/// Saves today's weight; a second entry on the same day replaces the first.
class LogWeightDialog extends ConsumerStatefulWidget {
  const LogWeightDialog({super.key});

  @override
  ConsumerState<LogWeightDialog> createState() => _LogWeightDialogState();
}

class _LogWeightDialogState extends ConsumerState<LogWeightDialog> {
  final _kgText = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _kgText.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final kg = double.tryParse(_kgText.text.trim().replaceAll(',', '.'));
    if (kg == null || kg < 20 || kg > 400) {
      setState(() => _error = 'Enter a weight between 20 and 400 kg');
      return;
    }
    setState(() => _saving = true);
    try {
      final store = ref.read(localStoreProvider);
      final iso = AppTime.isoDate(AppTime.today());
      final same = (await store.all(EntityType.healthRecord)).where((r) => r['metric'] == 'weight' && r['date'] == iso).toList()
        ..sort((a, b) => b.str('updatedAtUtc').compareTo(a.str('updatedAtUtc')));
      await store.save(EntityType.healthRecord, {...?same.firstOrNull, 'date': iso, 'metric': 'weight', 'value': kg, 'unit': 'kg', 'source': 'manual'});
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save. Please try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Log weight'),
    content: TextField(
      controller: _kgText,
      autofocus: true,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: 'Weight today', suffixText: 'kg', errorText: _error),
      onSubmitted: (_) => _save(),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _saving ? null : _save, child: const Text('Save')),
    ],
  );
}
