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
    return v is List
        ? [
            for (final e in v)
              if (e is Map) e.cast<String, dynamic>(),
          ]
        : const [];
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
  ProgressionRung.slowTempo => {
    ...step,
    'slowTempo': true,
    'notes': [step.strOrNull('notes'), 'Tempo 3-1-1'].whereType<String>().join(' · '),
  },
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
  final parsed = [
    for (final w in sessions) (w, {for (final r in sessionResults(w)) r.str('stepId'): r}),
  ];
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
    out.add(
      LocalInsight(
        key: 'progress-${step.id}-${rung.name}-${history.first.$1.id}',
        module: AppModule.life,
        level: InsightLevel.suggestion,
        title: 'Ready to progress: ${exercise?.str('name') ?? 'exercise'}',
        explanation:
            'You reached the top of the range (${step.integer('repMax')}) on every set: $why. '
            'Next step: ${rungLabel(rung, step, harder).toLowerCase()} in ${routine?.str('name') ?? 'the routine'}. Nothing changes until you approve.',
        route: routine == null ? '/life/fitness' : '/life/fitness/routines/${routine.id}',
        action: SuggestedAction(rungLabel(rung, step, harder), EntityType.routineStep, progressedStep(step, rung, harder)),
      ),
    );
  }

  final profile = FitnessData.profile(s);
  // Deload: after 6 weeks of training or RPE 9+ on average over 3 sessions.
  final deloadUntil = profile?.date('deloadUntil');
  if (profile != null && (deloadUntil == null || deloadUntil.isBefore(today))) {
    final reason = Progression.deloadReason(
      [
        for (final w in sessions)
          if (w.date('date') != null) (w.date('date')!, w.intOrNull('rpe')),
      ],
      today,
      deloadUntil,
    );
    if (reason != null) {
      final until = today.add(const Duration(days: 6));
      out.add(
        LocalInsight(
          key: 'deload-$week',
          module: AppModule.life,
          level: InsightLevel.suggestion,
          title: 'Time for a deload week',
          explanation: '$reason. For the next 7 days every exercise gets one fewer set so you recover; the routines themselves stay the same.',
          route: '/life/fitness',
          action: SuggestedAction('Deload until ${DateFmt.shortDate(until)}', EntityType.planningProfile, {...profile, 'deloadUntil': AppTime.isoDate(until)}),
        ),
      );
    }
  }

  // Weight-gain feedback loop (needs the diet setup).
  if (profile != null && profile['sex'] != null && profile['heightCm'] != null) {
    final readings = WeightTrend.readings(s[EntityType.healthRecord]);
    final goal = profile.str('fitnessGoal', 'gain');
    final check = FitnessFeedback.evaluate(readings, today, goal);
    final change = check.kcalChange;
    final adjustment = profile.integer('calorieAdjustmentKcal');
    if (check.advice == GainAdvice.weighIn) {
      out.add(
        LocalInsight(
          key: 'weighin-$week',
          module: AppModule.life,
          title: 'Weigh in to check your trend',
          explanation: '${check.weighIns14} weigh-ins in 14 days. At least 4 are needed; no target change suggested.',
          route: '/life/health',
        ),
      );
    } else if (change != 0) {
      final proposed = adjustment + change;
      out.add(
        LocalInsight(
          key: 'fitness-$goal-$week-$change',
          module: AppModule.life,
          level: InsightLevel.suggestion,
          title: '${goal == 'lose' ? 'Loss' : 'Gain'} trend: ${change > 0 ? '+' : ''}$change kcal',
          explanation:
              '7-day averages give ${check.ratePerWeek!.toStringAsFixed(2)} kg/week. '
              '${goal == 'lose' ? 'Target loss: 0.25-1 kg/week. Targets never fall below BMR.' : 'Target gain: 0.18-0.60 kg/week.'} Changes need your approval.',
          route: '/life/diet',
          action: proposed < -500 || proposed > 500 ? null : SuggestedAction('Adjust by $change kcal', EntityType.planningProfile, {...profile, 'calorieAdjustmentKcal': proposed}),
        ),
      );
    }
  }
  return out;
}
