import 'dart:convert';

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../theme/tokens.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'fitness.dart';
import 'fitness_data.dart';
import 'insights.dart';
import 'snapshot.dart';
import 'wellbeing.dart';

/// Weight-gain program insights: progressive overload, deload and the weight-gain feedback loop. Each explains its data and changes
/// a routine or the calorie target only when the user approves the action. Mirrors backend Intelligence/FitnessInsightRules.cs.

/// Per-step results of a session (`results` JSON).
List<Json> sessionResults(Json session) {
  try {
    final v = jsonDecode(session.str('results', '[]'));
    return v is List ? [for (final e in v) if (e is Map) e.cast<String, dynamic>()] : const [];
  } on FormatException {
    return const [];
  }
}

List<int> _reps(Json r) => [for (final x in (r['reps'] as List? ?? const [])) (x as num).toInt()];

String rungLabel(ProgressionRung rung, Json step, Json? harder) => switch (rung) {
      ProgressionRung.addSet => 'Add a set (${step.integer('sets') + 1} sets)',
      ProgressionRung.slowTempo => 'Slow tempo: 3 s down, 1 s pause',
      ProgressionRung.harderVariation => 'Switch to ${harder?.str('name') ?? 'the harder variation'}',
      ProgressionRung.none => '',
    };

/// The step after approving [rung].
Json progressedStep(Json step, ProgressionRung rung, Json? harder) => switch (rung) {
      ProgressionRung.addSet => {...step, 'sets': step.integer('sets') + 1},
      ProgressionRung.slowTempo => {...step, 'slowTempo': true, 'notes': [step.strOrNull('notes'), 'Tempo 3-1-1'].whereType<String>().join(' · ')},
      ProgressionRung.harderVariation when harder != null => {
          ...step,
          'exerciseId': harder.id,
          'sets': 3,
          'slowTempo': false,
          'repMin': harder.intOrNull('repMin'),
          'repMax': harder.intOrNull('repMax'),
          'loadCount': harder.intOrNull('defaultLoadCount'),
          'loadGrams': harder.intOrNull('defaultLoadGrams'),
          'isPerSide': harder.flag('isPerSide'),
        },
      _ => step,
    };

List<LocalInsight> fitnessInsights(DataSnapshot s, DateTime nowUtc) {
  final out = <LocalInsight>[];
  final today = AppTime.dateOnly(AppTime.local(nowUtc));
  final week = '${today.year}-w${(today.difference(DateTime(today.year)).inDays ~/ 7) + 1}';
  final exercises = s.index(EntityType.exerciseDefinition);
  final sessions = s[EntityType.workoutSession].where((w) => w['status'] != 'abandoned' && w['workoutRoutineId'] != null).toList()
    ..sort((a, b) => b.str('startedAtUtc').compareTo(a.str('startedAtUtc')));

  // Double progression: top of the rep range on every set in the last two sessions of the step.
  final parsed = [for (final w in sessions) (w, {for (final r in sessionResults(w)) r.str('stepId'): r})];
  for (final step in s[EntityType.routineStep].where((st) => st['repMax'] != null)) {
    final history = [
      for (final (w, results) in parsed)
        if (w['workoutRoutineId'] == step['workoutRoutineId'] && results[step.id] != null && results[step.id]!['skipped'] != true) (w, results[step.id]!),
    ].take(2).toList();
    if (!Progression.shouldProgress([for (final h in history) _reps(h.$2)], step.integer('sets', 1), step.intOrNull('repMax'))) continue;
    final exercise = exercises[step['exerciseId']];
    final harder = exercises[exercise?['harderVariationId']];
    final rung = Progression.next(step.integer('sets', 1), step.flag('slowTempo'), harder != null);
    if (rung == ProgressionRung.none) continue;
    final routine = s.byId(EntityType.workoutRoutine, step.str('workoutRoutineId'));
    final why = history.map((h) => '${_reps(h.$2).join('/')} on ${DateFmt.shortDate(h.$1.date('date') ?? today)}').join(' and ');
    out.add(LocalInsight(
      key: 'progress-${step.id}-${rung.name}-${history.first.$1.id}',
      module: AppModule.life,
      level: InsightLevel.suggestion,
      title: 'Ready to progress: ${exercise?.str('name') ?? 'exercise'}',
      explanation: 'You reached the top of the range (${step.integer('repMax')}) on every set: $why. '
          'Next step: ${rungLabel(rung, step, harder).toLowerCase()} in ${routine?.str('name') ?? 'the routine'}. Nothing changes until you approve.',
      route: routine == null ? '/life/fitness' : '/life/fitness/routines/${routine.id}',
      action: SuggestedAction(rungLabel(rung, step, harder), EntityType.routineStep, progressedStep(step, rung, harder)),
    ));
  }

  final profile = FitnessData.profile(s);
  // Deload: after 6 weeks of training or RPE 9+ on average over 3 sessions.
  final deloadUntil = profile?.date('deloadUntil');
  if (profile != null && (deloadUntil == null || deloadUntil.isBefore(today))) {
    final reason = Progression.deloadReason([for (final w in sessions) if (w.date('date') != null) (w.date('date')!, w.intOrNull('rpe'))], today, deloadUntil);
    if (reason != null) {
      final until = today.add(const Duration(days: 6));
      out.add(LocalInsight(
        key: 'deload-$week',
        module: AppModule.life,
        level: InsightLevel.suggestion,
        title: 'Time for a deload week',
        explanation: '$reason. For the next 7 days every exercise gets one fewer set so you recover; the routines themselves stay the same.',
        route: '/life/fitness',
        action: SuggestedAction('Deload until ${DateFmt.shortDate(until)}', EntityType.planningProfile, {...profile, 'deloadUntil': AppTime.isoDate(until)}),
      ));
    }
  }

  // Weight-gain feedback loop (needs the diet setup).
  if (profile != null && profile['sex'] != null && profile['heightCm'] != null) {
    final readings = WeightTrend.readings(s[EntityType.healthRecord]);
    final check = GainFeedback.evaluate(readings, today,
        minKgPerWeek: profile.integer('gainRateMinGramsPerWeek', 250) / 1000, maxKgPerWeek: profile.integer('gainRateMaxGramsPerWeek', 500) / 1000);
    String kg(double? v) => v == null ? '—' : v.toStringAsFixed(2);
    final adjustment = profile.integer('calorieAdjustmentKcal');
    switch (check.advice) {
      case GainAdvice.weighIn:
        out.add(LocalInsight(
          key: 'weighin-$week',
          module: AppModule.life,
          title: 'Weigh in to check your gain rate',
          explanation: '${check.weighIns14} weigh-in(s) in the last 14 days – at least ${GainFeedback.minWeighIns} are needed to compare 7-day averages. No calorie change is suggested.',
          route: '/life/health',
        ));
      case GainAdvice.increaseKcal:
        final (slot, food) = _suggestAddition(s, today);
        out.add(LocalInsight(
          key: 'gain-slow-$week',
          module: AppModule.life,
          level: InsightLevel.suggestion,
          title: 'Gaining slower than planned: +${GainFeedback.increaseKcal} kcal',
          explanation: '7-day average ${kg(check.movingAverage)} kg. Rate ${kg(check.ratePerWeek)} kg/week now and ${kg(check.previousRatePerWeek)} last week – both below '
              '${kg(profile.integer('gainRateMinGramsPerWeek', 250) / 1000)}. ${food == null ? '' : 'For example add $food at $slot. '}Portions on your plate scale automatically. Estimate, not medical advice.',
          route: '/life/diet',
          action: adjustment + GainFeedback.increaseKcal > 500
              ? null
              : SuggestedAction('Raise target by ${GainFeedback.increaseKcal} kcal', EntityType.planningProfile, {...profile, 'calorieAdjustmentKcal': adjustment + GainFeedback.increaseKcal}),
        ));
      case GainAdvice.decreaseKcal:
        out.add(LocalInsight(
          key: 'gain-fast-$week',
          module: AppModule.life,
          level: InsightLevel.suggestion,
          title: 'Gaining faster than planned: −${GainFeedback.decreaseKcal} kcal',
          explanation: '7-day average ${kg(check.movingAverage)} kg; rate ${kg(check.ratePerWeek)} kg/week is above ${kg(profile.integer('gainRateMaxGramsPerWeek', 500) / 1000)}. '
              'A slower gain keeps it lean (e.g. one roti less at dinner). Estimate, not medical advice.',
          route: '/life/diet',
          action: adjustment - GainFeedback.decreaseKcal < -500
              ? null
              : SuggestedAction('Lower target by ${GainFeedback.decreaseKcal} kcal', EntityType.planningProfile, {...profile, 'calorieAdjustmentKcal': adjustment - GainFeedback.decreaseKcal}),
        ));
      case GainAdvice.none:
        break;
    }
  }
  return out;
}

/// The slot and scalable food whose serving is nearest to +150 kcal on today's plan (e.g. "30 g peanuts (≈170 kcal)", "Mid-morning").
(String, String?) _suggestAddition(DataSnapshot s, DateTime today) {
  final plate = DayPlate.of(s, today);
  PlateItem? best;
  String slotName = '';
  for (final slot in plate.slots) {
    for (final i in slot.items.where((i) => i.food.flag('isScalable'))) {
      if (best == null || (i.food.dbl('kcal') - GainFeedback.increaseKcal).abs() < (best.food.dbl('kcal') - GainFeedback.increaseKcal).abs()) {
        best = i;
        slotName = slot.slot.str('name');
      }
    }
  }
  if (best == null) return ('', null);
  return (slotName, '${best.food.str('servingDescription', '1 serving')} ${best.food.str('name').toLowerCase()} (≈${best.food.dbl('kcal').round()} kcal)');
}
