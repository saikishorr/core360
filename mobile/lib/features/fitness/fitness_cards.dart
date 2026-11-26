import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/fitness.dart';
import '../../core/domain/fitness_data.dart';
import '../../core/domain/snapshot.dart';
import '../../core/domain/wellbeing.dart';
import '../../core/entities/entity_types.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import 'diet_screens.dart';

/// Dashboard: kcal and protein rings for today (hidden until the diet setup is done).
class TodayPlateCard extends StatelessWidget {
  const TodayPlateCard({super.key, required this.snapshot});

  final DataSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final plate = DayPlate.of(snapshot, AppTime.today());
    final target = plate.target;
    if (target == null) return const SizedBox.shrink();
    final next = plate.slots.where((s) => s.block?.utc('startUtc')?.isAfter(AppTime.nowUtc()) ?? false).firstOrNull;
    return AppCard(
      accent: context.accentOf(AppModule.life),
      onTap: () => context.push('/life/diet'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Today’s plate', style: Theme.of(context).textTheme.titleMedium)),
          TextButton(onPressed: () => context.push('/life/diet'), child: const Text('Open')),
        ]),
        Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          NutritionRing(label: 'kcal', value: plate.loggedKcal, target: target.targetKcal, unit: 'kcal', color: context.accentOf(AppModule.life), size: 88),
          NutritionRing(label: 'Protein', value: plate.loggedProtein, target: target.proteinG, unit: 'g', color: AppColors.success, size: 88),
        ]),
        if (next != null)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.sm),
            child: Text('Next: ${next.slot.str('name')} at ${DateFmt.time(AppTime.local(next.block!.utc('startUtc')!))}', style: Theme.of(context).textTheme.bodySmall),
          ),
      ]),
    );
  }
}

/// Dashboard: 7-day average, weekly rate (moving averages) and the weight-goal date (hidden without weigh-ins).
class WeightTrendCard extends StatelessWidget {
  const WeightTrendCard({super.key, required this.snapshot});

  final DataSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final readings = WeightTrend.readings(snapshot[EntityType.healthRecord]);
    if (readings.length < 2) return const SizedBox.shrink();
    final today = AppTime.today();
    final profile = FitnessData.profile(snapshot);
    final check = GainFeedback.evaluate(readings, today,
        minKgPerWeek: (profile?.integer('gainRateMinGramsPerWeek', 250) ?? 250) / 1000, maxKgPerWeek: (profile?.integer('gainRateMaxGramsPerWeek', 500) ?? 500) / 1000);
    final goal = WeightTrend.activeGoal(snapshot);
    final trend = WeightTrend.compute(readings, today, (goal?['targetValue'] as num?)?.toDouble());
    final t = Theme.of(context).textTheme;
    return AppCard(
      accent: context.accentOf(AppModule.life),
      onTap: () => context.push('/life/health'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Weight trend', style: t.titleMedium),
        const SizedBox(height: Spacing.xs),
        Row(children: [
          Expanded(child: _kv(context, '7-day average', check.movingAverage == null ? '—' : '${check.movingAverage!.toStringAsFixed(2)} kg')),
          Expanded(child: _kv(context, 'Weekly rate', check.ratePerWeek == null ? 'Need 2 weeks' : '${check.ratePerWeek! >= 0 ? '+' : ''}${check.ratePerWeek!.toStringAsFixed(2)} kg')),
          Expanded(child: _kv(context, 'Goal date', trend?.projectedDate == null ? (trend?.reached == true ? 'Reached' : '—') : DateFmt.shortDate(trend!.projectedDate!))),
        ]),
        const SizedBox(height: Spacing.xs),
        Text(
          switch (check.advice) {
            GainAdvice.weighIn => '${check.weighIns14} weigh-in(s) in 14 days – weigh in at least 4 times to check the rate.',
            GainAdvice.increaseKcal => 'Below your target gain two weeks running – see Recommendations.',
            GainAdvice.decreaseKcal => 'Faster than your target gain – see Recommendations.',
            GainAdvice.none => 'Rate compares this week’s average with two weeks ago.',
          },
          style: t.bodySmall,
        ),
      ]),
    );
  }

  Widget _kv(BuildContext context, String k, String v) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(k, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: context.mutedText)),
        Text(v, style: Theme.of(context).textTheme.titleSmall),
      ]);
}
