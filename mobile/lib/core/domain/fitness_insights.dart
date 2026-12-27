import 'dart:convert';

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../theme/tokens.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'fitness.dart';
import 'fitness_data.dart';
import 'gain_program.dart';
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
    final check = FitnessFeedback.evaluate(readings, today, goal, minKg: gainRangeKg(profile)?.$1, maxKg: gainRangeKg(profile)?.$2);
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
          title: '${goal == 'lose' ? 'Loss' : change > 0 && check.ratePerWeek! < 0.05 ? 'Weight gain has stalled' : 'Gain'}${goal != 'lose' && change > 0 && check.ratePerWeek! < 0.05 ? '' : ' trend'}: ${change > 0 ? '+' : ''}$change kcal',
          explanation:
              '7-day averages give ${check.ratePerWeek!.toStringAsFixed(2)} kg/week. '
              '${goal == 'lose' ? 'Target loss: 0.25-1 kg/week. Targets never fall below BMR.' : 'Target gain: ${_range(gainRangeKg(profile))} kg/week.'} Changes need your approval.',
          route: '/life/diet',
          action: proposed < -500 || proposed > 500 ? null : SuggestedAction('Adjust by $change kcal', EntityType.planningProfile, {...profile, 'calorieAdjustmentKcal': proposed}),
        ),
      );
    }
  }
  if (profile != null && profile.str('fitnessGoal', 'gain') == 'gain') out.addAll(_adherence(s, today, week));
  return out;
}

String _range((double, double)? r) => r == null ? '0.18-0.60' : '${r.$1.toStringAsFixed(2)}-${r.$2.toStringAsFixed(2)}';

/// Meals logged on each of the last 7 finished days (days without a log are unknown, not zero).
List<(double, double)> loggedDays(DataSnapshot s, DateTime today) {
  final from = AppTime.isoDate(DateTime(today.year, today.month, today.day - 7));
  final to = AppTime.isoDate(today);
  final byDay = <String, (double, double)>{};
  for (final r in s[EntityType.healthRecord].where((r) => r['metric'] == 'meal')) {
    final d = r.str('date');
    if (d.compareTo(from) < 0 || d.compareTo(to) >= 0) continue;
    final p = byDay[d] ?? (0, 0);
    byDay[d] = (p.$1 + r.dbl('value'), p.$2 + loggedProteinG(r));
  }
  return byDay.values.toList();
}

/// (planned, done) strength sessions on the last 14 finished days; optional sessions are not counted.
(int, int) recentSessions(DataSnapshot s, DateTime today) {
  final from = AppTime.isoDate(DateTime(today.year, today.month, today.day - 14));
  final to = AppTime.isoDate(today);
  bool inside(String d) => d.compareTo(from) >= 0 && d.compareTo(to) < 0;
  final planned = s[EntityType.calendarEvent]
      .where((e) => e['routineKind'] == 'workout' && e['linkedEntityType'] == 'WorkoutRoutine' && inside(e.str('routineDate')) && !e.str('title').endsWith('(optional)'))
      .length;
  final routines = s.index(EntityType.workoutRoutine);
  final done = s[EntityType.workoutSession]
      .where((w) => w['status'] != 'abandoned' && inside(w.str('date')) && routines[w['workoutRoutineId']]?['goal'] != 'conditioning')
      .length;
  return (planned, done);
}

/// Low intake, low protein and irregular training (gain goal). Mirrors the server's GainIntakeRule and TrainingConsistencyRule.
List<LocalInsight> _adherence(DataSnapshot s, DateTime today, String week) {
  final out = <LocalInsight>[];
  final target = DayPlate.of(s, today).target;
  final day = weekdayOf(today);
  if (target != null) {
    // Conditioning calories of today do not belong in a weekly comparison.
    final kcalTarget = target.targetKcal - target.conditioningKcal;
    final check = GainPlanMath.intake(loggedDays(s, today), kcalTarget, target.proteinG);
    if (check != null && check.lowKcal) {
      final foods = MealGuidance.calorieDense(s, day);
      out.add(
        LocalInsight(
          key: 'intake-kcal-$week',
          module: AppModule.life,
          level: InsightLevel.warning,
          title: 'Eating about ${kcalTarget - check.avgKcal} kcal a day below target',
          explanation:
              'Average ≈ ${check.avgKcal} of $kcalTarget kcal over ${check.days} logged days (estimates).'
              '${foods.isEmpty ? '' : ' Affordable additions: ${foods.map((f) => '${f.str('name')} (≈ ${f.dbl('kcal').round()} kcal)').join(', ')}.'}'
              ' If meals were eaten but not logged, log them first.',
          route: '/life/diet',
        ),
      );
    }
    if (check != null && check.lowProtein) {
      final foods = MealGuidance.proteinRich(s, day);
      out.add(
        LocalInsight(
          key: 'intake-protein-$week',
          module: AppModule.life,
          level: InsightLevel.suggestion,
          title: 'Protein is about ${target.proteinG - check.avgProteinG} g a day short',
          explanation:
              'Average ≈ ${check.avgProteinG} of ${target.proteinG} g over ${check.days} logged days (estimates).'
              '${foods.isEmpty ? '' : ' Budget options: ${foods.map((f) => '${f.str('name')} (${f.dbl('proteinG').toStringAsFixed(0)} g)').join(', ')}.'}',
          route: '/life/diet',
        ),
      );
    }
  }
  final (planned, done) = recentSessions(s, today);
  if (GainPlanMath.isInconsistent(planned, done)) {
    out.add(
      LocalInsight(
        key: 'training-consistency-$week',
        module: AppModule.life,
        level: InsightLevel.suggestion,
        title: 'Workouts are irregular: $done of $planned done',
        explanation: 'In the last 14 days. Muscle gain depends on regular training – move sessions to days that suit your shifts, or plan fewer and complete them.',
        route: '/life/fitness/schedule',
      ),
    );
  }
  return out;
}
