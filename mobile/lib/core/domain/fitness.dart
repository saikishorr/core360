import 'package:uuid/uuid.dart';

import '../utils/formatters.dart';

/// Home workout player, weight-gain program and diet maths. Mirrors backend Domain/Common/FitnessServices.cs – same test vectors
/// (test/fitness_test.dart ⇔ tests/Core360.UnitTests/FitnessTests.cs). Calorie and nutrition figures are estimates.

const weekdays = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];

/// `DateTime.weekday` (1 = Monday) → camelCase weekday name used in JSON.
String weekdayOf(DateTime date) => weekdays[date.weekday - 1];

const equipmentTypes = ['dumbbell', 'kettlebell', 'band', 'mat', 'bench', 'pullUpBar', 'other'];
const dietClasses = ['veg', 'egg', 'nonVeg'];
const dietClassLabels = {'veg': 'Veg', 'egg': 'Egg', 'nonVeg': 'Non-veg'};

/// Half-up (away from zero) integer division – identical to the server's FitRound.Div.
int _div(int n, int d) => n >= 0 ? (n + d ~/ 2) ~/ d : -((-n + d ~/ 2) ~/ d);

int _dayNo(DateTime d) => DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(1970)).inDays;

abstract final class FitnessIds {
  /// Id of the workout log (HealthRecord) a session writes – same as the server's FitnessIds.SessionLog.
  static String sessionLog(String sessionId) => const Uuid().v5(Namespace.url.value, 'core360:fitness:session-log:$sessionId');
}

enum SegmentKind { getReady, work, rest }

/// One timed (or open, for rep sets) segment. [seconds] null = ends when the user taps "Done set".
final class WorkoutSegment {
  const WorkoutSegment(this.kind, this.stepIndex, this.set, this.round, this.seconds);

  final SegmentKind kind;
  final int stepIndex;
  final int set;
  final int round;
  final int? seconds;
}

/// What the timeline needs to know about a routine step.
final class StepPlan {
  const StepPlan({
    required this.timed,
    required this.sets,
    this.durationSeconds,
    this.repMax,
    this.restSecondsOverride,
    this.isPerSide = false,
    this.slowTempo = false,
    this.met = 3.5,
  });

  final bool timed;
  final int sets;
  final int? durationSeconds;
  final int? repMax;
  final int? restSecondsOverride;
  final bool isPerSide;
  final bool slowTempo;
  final double met;

  StepPlan copyWith({int? sets}) => StepPlan(
    timed: timed,
    sets: sets ?? this.sets,
    durationSeconds: durationSeconds,
    repMax: repMax,
    restSecondsOverride: restSecondsOverride,
    isPerSide: isPerSide,
    slowTempo: slowTempo,
    met: met,
  );
}

abstract final class WorkoutMath {
  static const repSeconds = 3;
  static const slowTempoRepSeconds = 5;
  static const openSetReps = 12;

  /// Exact play order: get ready, then per round/step/set a work segment and a rest (step override or rest between sets within a
  /// step, rest between exercises after a step's last set, nothing after the very last set). [setsDelta] = −1 in a deload week.
  static List<WorkoutSegment> timeline(List<StepPlan> steps, int getReadySeconds, int restBetweenExercises, int restBetweenSets, int rounds, {int setsDelta = 0}) {
    final list = <WorkoutSegment>[];
    if (steps.isEmpty) return list;
    if (getReadySeconds > 0) list.add(WorkoutSegment(SegmentKind.getReady, 0, 0, 0, getReadySeconds));
    final totalRounds = rounds < 1 ? 1 : rounds;
    for (var r = 0; r < totalRounds; r++) {
      for (var i = 0; i < steps.length; i++) {
        final step = steps[i];
        final sets = (step.sets + setsDelta) < 1 ? 1 : step.sets + setsDelta;
        for (var set = 1; set <= sets; set++) {
          list.add(WorkoutSegment(SegmentKind.work, i, set, r, step.timed ? step.durationSeconds : null));
          final lastStep = r == totalRounds - 1 && i == steps.length - 1;
          final rest = set < sets ? (step.restSecondsOverride ?? restBetweenSets) : (lastStep ? 0 : restBetweenExercises);
          if (rest > 0) list.add(WorkoutSegment(SegmentKind.rest, i, set, r, rest));
        }
      }
    }
    return list;
  }

  static int plannedSeconds(WorkoutSegment segment, StepPlan step) {
    if (segment.seconds != null) return segment.seconds!;
    final reps = step.repMax ?? openSetReps;
    return reps * (step.slowTempo ? slowTempoRepSeconds : repSeconds) * (step.isPerSide ? 2 : 1);
  }

  /// Total planned time excluding the get-ready countdown.
  static int durationSeconds(List<WorkoutSegment> timeline, List<StepPlan> steps) =>
      timeline.where((s) => s.kind != SegmentKind.getReady).fold(0, (sum, s) => sum + (s.kind == SegmentKind.work ? plannedSeconds(s, steps[s.stepIndex]) : (s.seconds ?? 0)));

  /// MET × body kg × active seconds / 3600, rounded half up. Rest is not counted.
  static int kcal(double met, double bodyKg, int activeSeconds) => activeSeconds <= 0 || bodyKg <= 0 ? 0 : (met * bodyKg * activeSeconds / 3600 + 1e-9).round();

  static int plannedKcal(List<WorkoutSegment> timeline, List<StepPlan> steps, double bodyKg) {
    if (bodyKg <= 0) return 0;
    final sum = timeline.where((s) => s.kind == SegmentKind.work).fold(0.0, (a, s) => a + steps[s.stepIndex].met * bodyKg * plannedSeconds(s, steps[s.stepIndex]));
    return (sum / 3600 + 1e-9).round();
  }

  /// Planner block length in whole minutes (get ready included), rounded up; at least 5.
  static int blockMinutes(List<WorkoutSegment> timeline, List<StepPlan> steps, int getReadySeconds) {
    final m = ((durationSeconds(timeline, steps) + getReadySeconds) / 60).ceil();
    return m < 5 ? 5 : m;
  }
}

/// Wall-clock player state (target end stored, not ticks), persisted so a killed process can resume.
final class PlayerState {
  const PlayerState(this.index, this.segmentStartUtc, this.targetEndUtc, this.paused, this.pausedRemainingMs, this.done);

  final int index;
  final DateTime segmentStartUtc;
  final DateTime? targetEndUtc;
  final bool paused;

  /// Time left while paused (null for an open rep set).
  final int? pausedRemainingMs;
  final bool done;

  PlayerState copyWith({DateTime? targetEndUtc, bool clearTarget = false, bool? paused, int? pausedRemainingMs, bool clearRemaining = false}) => PlayerState(
    index,
    segmentStartUtc,
    clearTarget ? null : (targetEndUtc ?? this.targetEndUtc),
    paused ?? this.paused,
    clearRemaining ? null : (pausedRemainingMs ?? this.pausedRemainingMs),
    done,
  );

  Map<String, dynamic> toJson() => {
    'index': index,
    'segmentStartUtc': AppTime.isoUtc(segmentStartUtc),
    'targetEndUtc': targetEndUtc == null ? null : AppTime.isoUtc(targetEndUtc!),
    'paused': paused,
    'pausedRemainingMs': pausedRemainingMs,
    'done': done,
  };

  static PlayerState fromJson(Map<String, dynamic> j) => PlayerState(
    (j['index'] as num).toInt(),
    AppTime.parseUtc(j['segmentStartUtc'])!,
    AppTime.parseUtc(j['targetEndUtc']),
    j['paused'] == true,
    (j['pausedRemainingMs'] as num?)?.toInt(),
    j['done'] == true,
  );
}

abstract final class PlayerClock {
  static PlayerState start(List<WorkoutSegment> timeline, DateTime nowUtc) => _enter(timeline, 0, nowUtc, false);

  static PlayerState _enter(List<WorkoutSegment> timeline, int index, DateTime startUtc, bool paused) {
    if (index >= timeline.length) return PlayerState(timeline.length, startUtc, null, false, null, true);
    final seconds = timeline[index].seconds;
    return paused
        ? PlayerState(index, startUtc, null, true, seconds == null ? null : seconds * 1000, false)
        : PlayerState(index, startUtc, seconds == null ? null : startUtc.add(Duration(seconds: seconds)), false, null, false);
  }

  /// Catches up on segments whose end has passed (each next one starts at the previous target end).
  static PlayerState advance(PlayerState state, List<WorkoutSegment> timeline, DateTime nowUtc) {
    var s = state;
    while (!s.done && !s.paused && s.targetEndUtc != null && !nowUtc.isBefore(s.targetEndUtc!)) {
      s = _enter(timeline, s.index + 1, s.targetEndUtc!, false);
    }
    return s;
  }

  static PlayerState pause(PlayerState state, List<WorkoutSegment> timeline, DateTime nowUtc) {
    final s = advance(state, timeline, nowUtc);
    if (s.done || s.paused) return s;
    final end = s.targetEndUtc;
    final remaining = end == null ? null : (end.difference(nowUtc).inMilliseconds < 0 ? 0 : end.difference(nowUtc).inMilliseconds);
    return PlayerState(s.index, s.segmentStartUtc, null, true, remaining, false);
  }

  static PlayerState resume(PlayerState state, DateTime nowUtc) => !state.paused
      ? state
      : PlayerState(state.index, state.segmentStartUtc, state.pausedRemainingMs == null ? null : nowUtc.add(Duration(milliseconds: state.pausedRemainingMs!)), false, null, false);

  /// Ends the current segment now ("Skip" or "Done set"). A paused player stays paused.
  static PlayerState next(PlayerState state, List<WorkoutSegment> timeline, DateTime nowUtc) => state.done ? state : _enter(timeline, state.index + 1, nowUtc, state.paused);

  /// Restarts the previous work segment (or the current one when none is before it).
  static PlayerState previous(PlayerState state, List<WorkoutSegment> timeline, DateTime nowUtc) {
    final i = state.index < timeline.length - 1 ? state.index : timeline.length - 1;
    var target = timeline[i].kind == SegmentKind.work ? i : -1;
    for (var j = i - 1; j >= 0; j--) {
      if (timeline[j].kind == SegmentKind.work) {
        target = j;
        break;
      }
    }
    return _enter(timeline, target < 0 ? 0 : target, nowUtc, state.paused);
  }

  /// "+10 s rest": extends the running (or paused) rest segment.
  static PlayerState addRest(PlayerState state, List<WorkoutSegment> timeline, int seconds) {
    if (state.done || timeline[state.index].kind != SegmentKind.rest) return state;
    return state.paused
        ? state.copyWith(pausedRemainingMs: (state.pausedRemainingMs ?? 0) + seconds * 1000)
        : state.copyWith(targetEndUtc: state.targetEndUtc?.add(Duration(seconds: seconds)));
  }

  /// Whole seconds left (rounded up); null for an open rep set.
  static int? remainingSeconds(PlayerState state, DateTime nowUtc) {
    if (state.done) return 0;
    if (state.paused) return state.pausedRemainingMs == null ? null : (state.pausedRemainingMs! / 1000).ceil();
    final end = state.targetEndUtc;
    if (end == null) return null;
    final ms = end.difference(nowUtc).inMilliseconds;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }
}

final class DietTarget {
  const DietTarget(
    this.bmr,
    this.activityFactor,
    this.maintenance,
    this.surplusKcal,
    this.adjustmentKcal,
    this.conditioningKcal,
    this.targetKcal,
    this.proteinG,
    this.fatG,
    this.carbsG,
    this.proteinPerKg,
    this.fatPercent,
  );

  final double bmr;
  final double activityFactor;
  final int maintenance;
  final int surplusKcal;
  final int adjustmentKcal;
  final int conditioningKcal;
  final int targetKcal;
  final int proteinG;
  final int fatG;
  final int carbsG;
  final double proteinPerKg;
  final int fatPercent;
}

abstract final class DietMath {
  static const activityLevels = ['sedentary', 'light', 'moderate', 'active'];
  static const activityLabels = {'sedentary': 'Sedentary (1.2)', 'light': 'Light (1.375)', 'moderate': 'Moderate (1.55)', 'active': 'Active (1.725)'};

  static int factorMilli(String? level) => switch (level) {
    'sedentary' => 1200,
    'light' => 1375,
    'active' => 1725,
    _ => 1550,
  };

  /// Mifflin–St Jeor (male +5, female −161) × activity = maintenance (half up); + surplus + approved adjustment + logged conditioning.
  /// Protein = g/kg × kg, fat = fat % / 9, carbs = rest / 4. Integer arithmetic, same as the server.
  static DietTarget compute({
    required String sex,
    required double weightKg,
    required int heightCm,
    required int age,
    String? activity,
    String fitnessGoal = 'gain',
    int surplusKcal = 400,
    int adjustmentKcal = 0,
    double proteinPerKg = 1.8,
    int fatPercent = 25,
    int conditioningKcal = 0,
  }) {
    final grams = (weightKg * 1000).round();
    final bmrMilli = 10 * grams + 6250 * heightCm - 5000 * age + (sex == 'male' ? 5000 : -161000);
    final factor = factorMilli(activity);
    final maintenance = _div(bmrMilli * factor, 1000000);
    if (fitnessGoal == 'lose') {
      surplusKcal = -500;
      proteinPerKg = 2.0;
      conditioningKcal = 0;
    }
    final rawTarget = maintenance + surplusKcal + adjustmentKcal + conditioningKcal;
    final floor = (bmrMilli / 1000).ceil();
    final target = rawTarget < floor ? floor : rawTarget;
    final tenths = (proteinPerKg * 10).round();
    final protein = _div(tenths * grams, 10000);
    final fat = _div(target * fatPercent, 900);
    final carbsRaw = _div(target - protein * 4 - fat * 9, 4);
    return DietTarget(
      bmrMilli / 1000,
      factor / 1000,
      maintenance,
      surplusKcal,
      adjustmentKcal,
      conditioningKcal,
      target,
      protein,
      fat,
      carbsRaw < 0 ? 0 : carbsRaw,
      tenths / 10,
      fatPercent,
    );
  }

  /// Portion scale for scalable foods: (target − fixed kcal) / scalable kcal, clamped 0.5–2, rounded to 0.05.
  static double scaleFactor(double planKcal, double scalableKcal, int targetKcal) {
    if (scalableKcal <= 0 || planKcal <= 0) return 1;
    var f = (targetKcal - (planKcal - scalableKcal)) / scalableKcal;
    f = f.clamp(0.5, 2.0).toDouble();
    return (f * 20 + 1e-9).round() / 20;
  }

  /// Scaled servings rounded to the nearest half (at least half a serving).
  static double scaleServings(double servings, double factor) {
    final v = (servings * factor * 2 + 1e-9).round() / 2;
    return v < 0.5 ? 0.5 : v;
  }
}

abstract final class DietRules {
  /// Listed classes are forbidden; eggs also when non-veg is listed and the rule treats eggs as non-veg.
  static bool isForbidden(String dietClass, String? forbiddenClasses, bool treatEggAsNonVeg) {
    final list = (forbiddenClasses ?? '').split(',').map((s) => s.trim().toLowerCase()).where((s) => s.isNotEmpty).toSet();
    if (list.contains(dietClass.toLowerCase())) return true;
    return dietClass == 'egg' && treatEggAsNonVeg && list.contains('nonveg');
  }

  static bool isForbiddenOn(String dietClass, String weekday, Iterable<Map<String, dynamic>> rules) => rules.any(
    (r) =>
        r['isActive'] != false && r['isDeleted'] != true && r['dayOfWeek'] == weekday && isForbidden(dietClass, r['forbiddenClasses'] as String?, r['treatEggAsNonVeg'] != false),
  );
}

enum ProgressionRung { none, addSet, slowTempo, harderVariation }

abstract final class Progression {
  static const maxSets = 4;
  static const deloadAfterDays = 42;
  static const deloadRpe = 9;

  static bool hitTop(List<int> reps, int plannedSets, int repMax) => reps.isNotEmpty && reps.length >= plannedSets && reps.every((r) => r >= repMax);

  static bool shouldProgress(List<List<int>> newestFirst, int plannedSets, int? repMax) =>
      repMax != null && newestFirst.length >= 2 && hitTop(newestFirst[0], plannedSets, repMax) && hitTop(newestFirst[1], plannedSets, repMax);

  static ProgressionRung next(int sets, bool slowTempo, bool hasHarderVariation) => sets < maxSets
      ? ProgressionRung.addSet
      : !slowTempo
      ? ProgressionRung.slowTempo
      : hasHarderVariation
      ? ProgressionRung.harderVariation
      : ProgressionRung.none;

  /// Deload after 6 weeks of training since the last deload, or RPE averaging 9+ over the last 3 rated sessions.
  static String? deloadReason(Iterable<(DateTime, int?)> sessions, DateTime today, DateTime? lastDeloadEnd) {
    final since = sessions.where((s) => lastDeloadEnd == null || _dayNo(s.$1) > _dayNo(lastDeloadEnd)).toList()..sort((a, b) => a.$1.compareTo(b.$1));
    if (since.isNotEmpty && _dayNo(today) - _dayNo(since.first.$1) >= deloadAfterDays) {
      return '${(_dayNo(today) - _dayNo(since.first.$1)) ~/ 7} weeks of training since ${DateFmt.shortDate(since.first.$1)}';
    }
    final rated = since.where((s) => s.$2 != null).toList()..sort((a, b) => b.$1.compareTo(a.$1));
    final last3 = rated.take(3).toList();
    if (last3.length == 3) {
      final avg = last3.fold(0, (a, s) => a + s.$2!) / 3;
      if (avg >= deloadRpe) return 'RPE averaged ${avg.toStringAsFixed(1).replaceAll('.0', '')} over your last 3 sessions';
    }
    return null;
  }
}

enum GainAdvice { none, weighIn, increaseKcal, decreaseKcal }

final class GainCheck {
  const GainCheck(this.movingAverage, this.ratePerWeek, this.previousRatePerWeek, this.weighIns14, this.advice, this.kcalChange);

  final double? movingAverage;

  /// (7-day average now − 7-day average 14 days ago) / 2 in kg/week, rounded to 0.01.
  final double? ratePerWeek;
  final double? previousRatePerWeek;
  final int weighIns14;
  final GainAdvice advice;
  final int kcalChange;
}

abstract final class GainFeedback {
  static const increaseKcal = 150;
  static const decreaseKcal = 100;
  static const minWeighIns = 4;

  static double _round2(double v) => (v * 100 + (v >= 0 ? 1e-9 : -1e-9)).round() / 100;

  static double? movingAverage(Iterable<(DateTime, double)> readings, DateTime end) {
    final e = _dayNo(end);
    final window = readings.where((r) => _dayNo(r.$1) <= e && _dayNo(r.$1) > e - 7).map((r) => r.$2).toList();
    return window.isEmpty ? null : _round2(window.reduce((a, b) => a + b) / window.length);
  }

  static double? weeklyRate(Iterable<(DateTime, double)> readings, DateTime asOf) {
    final now = movingAverage(readings, asOf);
    final then = movingAverage(readings, asOf.subtract(const Duration(days: 14)));
    return now == null || then == null ? null : _round2((now - then) / 2);
  }

  static GainAdvice decide(double rate, double? previousRate, double minKgPerWeek, double maxKgPerWeek) => rate > maxKgPerWeek
      ? GainAdvice.decreaseKcal
      : rate < minKgPerWeek && previousRate != null && previousRate < minKgPerWeek
      ? GainAdvice.increaseKcal
      : GainAdvice.none;

  static GainCheck evaluate(List<(DateTime, double)> readings, DateTime today, {double minKgPerWeek = 0.25, double maxKgPerWeek = 0.5}) {
    final t = _dayNo(today);
    final weighIns = readings.where((r) => _dayNo(r.$1) <= t && _dayNo(r.$1) > t - 14).map((r) => _dayNo(r.$1)).toSet().length;
    final avg = movingAverage(readings, today);
    final rate = weeklyRate(readings, today);
    final prev = weeklyRate(readings, today.subtract(const Duration(days: 7)));
    if (weighIns < minWeighIns || rate == null) return GainCheck(avg, rate, prev, weighIns, GainAdvice.weighIn, 0);
    final advice = decide(rate, prev, minKgPerWeek, maxKgPerWeek);
    return GainCheck(avg, rate, prev, weighIns, advice, switch (advice) {
      GainAdvice.increaseKcal => increaseKcal,
      GainAdvice.decreaseKcal => -decreaseKcal,
      _ => 0,
    });
  }
}

/// A/B weeks counted from Monday 2024-01-01 (week A).
abstract final class TrainingWeek {
  static int parity(DateTime date) {
    final weeks = ((_dayNo(date) - _dayNo(DateTime(2024))) / 7).floor();
    return ((weeks % 2) + 2) % 2 == 0 ? 1 : 2;
  }

  static bool applies(int slotParity, DateTime date) => slotParity == 0 || slotParity == parity(date);
}

typedef TimeSpanUtc = (DateTime, DateTime);

final class FitnessBlock {
  const FitnessBlock(this.id, this.sourceId, this.sourceType, this.routineId, this.kind, this.title, this.startUtc, this.endUtc, this.reminderMinutesBefore);

  final String id;
  final String sourceId;
  final String sourceType;
  final String? routineId;

  /// routineKind: workout or meal.
  final String kind;
  final String title;
  final DateTime startUtc;
  final DateTime endUtc;
  final int? reminderMinutesBefore;
}

final class ScheduledWorkout {
  const ScheduledWorkout(this.slotId, this.day, this.weekParity, this.kind, this.routineId, this.title, this.minutes, this.isOptional, this.sortOrder);

  final String slotId;
  final String day;
  final int weekParity;
  final String kind;
  final String? routineId;
  final String title;
  final int minutes;
  final bool isOptional;
  final double sortOrder;

  ScheduledWorkout withMinutes(int m) => ScheduledWorkout(slotId, day, weekParity, kind, routineId, title, m, isOptional, sortOrder);
}

final class PlannedMealSlot {
  const PlannedMealSlot(this.slotId, this.name, this.anchor, this.offsetMinutes, this.durationMinutes, this.reminderEnabled, this.sortOrder);

  final String slotId;
  final String name;
  final String anchor;
  final int offsetMinutes;
  final int durationMinutes;
  final bool reminderEnabled;
  final double sortOrder;
}

/// Workouts in shift-free windows; meals anchored to waking, sleep, the workout and the shift. Same as the server's FitnessPlanner.
abstract final class FitnessPlanner {
  static const sleepBufferMinutes = 60;
  static const shiftBufferMinutes = 30;
  static const workoutReminderMinutes = 15;
  static const earliestAfterWakeMinutes = 120;
  static const preferredAfterWakeMinutes = 420;
  static const workoutSource = 'WorkoutScheduleSlot';
  static const mealSource = 'MealSlot';

  static String workoutBlockId(DateTime date, String slotId) => const Uuid().v5(Namespace.url.value, 'core360:fitness:workout:${AppTime.isoDate(date)}:$slotId');

  static String mealBlockId(DateTime date, String mealSlotId) => const Uuid().v5(Namespace.url.value, 'core360:fitness:meal:${AppTime.isoDate(date)}:$mealSlotId');

  /// Wake = end of the latest sleep block ending on [date] (default 07:00); sleep = next sleep start (default wake + 16 h, or 23:00).
  static (DateTime, DateTime) dayFrame(DateTime date, List<TimeSpanUtc> sleepBlocks) {
    final dayStart = AppTime.startOfDayUtc(date);
    final dayEnd = AppTime.startOfDayUtc(date.add(const Duration(days: 1)));
    final blocks = [...sleepBlocks]..sort((a, b) => a.$1.compareTo(b.$1));
    final ending = blocks.where((b) => !b.$2.isBefore(dayStart) && b.$2.isBefore(dayEnd)).toList()..sort((a, b) => b.$2.compareTo(a.$2));
    final wakeBlock = ending.firstOrNull;
    final wake = wakeBlock?.$2 ?? dayStart.add(const Duration(hours: 7));
    final next = blocks.where((b) => b.$1.isAfter(wake) && b.$1.isBefore(wake.add(const Duration(hours: 24)))).firstOrNull;
    final sleep = next?.$1 ?? (wakeBlock == null ? dayStart.add(const Duration(hours: 23)) : wake.add(const Duration(hours: 16)));
    return (wake, sleep);
  }

  static DateTime _align(DateTime utc) {
    const q = 15 * 60 * 1000000;
    final us = utc.microsecondsSinceEpoch;
    final rem = us % q;
    return rem == 0 ? utc : DateTime.fromMicrosecondsSinceEpoch(us - rem + q, isUtc: true);
  }

  /// Start nearest to wake + 7 h (ties: earlier) in [wake + 2 h, sleep − 60 min − length] avoiding shifts ± 30 min, sleep ± 60 min and [taken].
  /// [notBefore] (device only, for make-up sessions) rules out times that have already passed.
  static DateTime? placeWorkout(
    int minutes,
    DateTime wakeUtc,
    DateTime sleepStartUtc,
    List<TimeSpanUtc> shifts,
    List<TimeSpanUtc> sleepBlocks,
    List<TimeSpanUtc> taken, {
    DateTime? notBefore,
  }) {
    final busy = <TimeSpanUtc>[
      for (final s in shifts) (s.$1.subtract(const Duration(minutes: shiftBufferMinutes)), s.$2.add(const Duration(minutes: shiftBufferMinutes))),
      for (final s in sleepBlocks) (s.$1.subtract(const Duration(minutes: sleepBufferMinutes)), s.$2.add(const Duration(minutes: sleepBufferMinutes))),
      ...taken,
    ];
    final latest = sleepStartUtc.subtract(Duration(minutes: sleepBufferMinutes + minutes));
    final preferred = wakeUtc.add(const Duration(minutes: preferredAfterWakeMinutes));
    DateTime? best;
    for (var c = _align(wakeUtc.add(const Duration(minutes: earliestAfterWakeMinutes))); !c.isAfter(latest); c = c.add(const Duration(minutes: 15))) {
      final end = c.add(Duration(minutes: minutes));
      if (notBefore != null && c.isBefore(notBefore)) continue;
      if (busy.any((b) => c.isBefore(b.$2) && end.isAfter(b.$1))) continue;
      if (best == null || c.difference(preferred).abs() < best.difference(preferred).abs()) best = c;
    }
    return best;
  }

  static bool _free(DateTime start, int minutes, Iterable<TimeSpanUtc> busy) {
    final end = start.add(Duration(minutes: minutes));
    return !busy.any((b) => start.isBefore(b.$2) && end.isAfter(b.$1));
  }

  static const mealMaxMoveMinutes = 90;

  /// Keeps a meal at its anchored time unless something is in the way. It then moves in 5-minute steps (nearest first, ties earlier,
  /// at most 90 min, inside the waking day) clear of [hard] (cab, travel, sleep, workout) and [soft] (the shift, other meals). When only
  /// the shift cannot be avoided the meal is eaten at work; with no free time at all the anchored time is kept.
  static DateTime placeMeal(DateTime start, int minutes, DateTime wakeUtc, DateTime sleepStartUtc, List<TimeSpanUtc> hard, List<TimeSpanUtc> soft) {
    final all = [...hard, ...soft];
    if (_free(start, minutes, all)) return start;
    for (final busy in [all, hard]) {
      if (_free(start, minutes, busy)) return start;
      for (var d = 5; d <= mealMaxMoveMinutes; d += 5) {
        for (final c in [start.subtract(Duration(minutes: d)), start.add(Duration(minutes: d))]) {
          if (c.isBefore(wakeUtc) || c.add(Duration(minutes: minutes)).isAfter(sleepStartUtc)) continue;
          if (_free(c, minutes, busy)) return c;
        }
      }
    }
    return start;
  }

  static const windDownMinutes = 60;

  /// Adds an estimated sleep window for late, night and early shifts that have no planned sleep block, so meals and workouts keep
  /// clear of recovery time even without a shift routine. Late/night: [sleepMinutes] from an hour after getting home. Early start
  /// (leaving before 08:00): [sleepMinutes] ending 30 min before preparation. [shifts] = (start, first protected start, home).
  static List<TimeSpanUtc> withShiftSleep(List<TimeSpanUtc> sleepBlocks, Iterable<(DateTime, DateTime, DateTime)> shifts, int sleepMinutes) {
    final out = [...sleepBlocks];
    for (final (start, first, home) in shifts) {
      final local = AppTime.local(start);
      final dayStart = AppTime.startOfDayUtc(local);
      if (!home.isBefore(dayStart.add(const Duration(hours: 22))) || local.hour < 4) {
        if (sleepBlocks.any((b) => !b.$1.isBefore(home.subtract(const Duration(hours: 1))) && b.$1.isBefore(home.add(const Duration(hours: 8))))) continue;
        final s = home.add(const Duration(minutes: windDownMinutes));
        out.add((s, s.add(Duration(minutes: sleepMinutes))));
      } else if (AppTime.local(first).hour < 8) {
        if (sleepBlocks.any((b) => b.$2.isAfter(first.subtract(const Duration(hours: 6))) && !b.$2.isAfter(first.add(const Duration(hours: 1))))) continue;
        final e = first.subtract(const Duration(minutes: 30));
        out.add((e.subtract(Duration(minutes: sleepMinutes)), e));
      }
    }
    return out;
  }

  /// [travel]: cab preparation and travel (never overlapped). [pinned]: blocks the user moved (id → time), kept where they are and
  /// planned around. [movedAway]: ids of blocks moved to another date. [otherWorkouts]: workouts moved onto this date.
  static List<FitnessBlock> planDay(
    DateTime date,
    Iterable<ScheduledWorkout> workouts,
    Iterable<PlannedMealSlot> mealSlots,
    List<TimeSpanUtc> shifts,
    List<TimeSpanUtc> sleepBlocks, {
    List<TimeSpanUtc> travel = const [],
    Map<String, TimeSpanUtc> pinned = const {},
    Set<String> movedAway = const {},
    List<TimeSpanUtc> otherWorkouts = const [],
  }) {
    final (wake, sleep) = dayFrame(date, sleepBlocks);
    final day = weekdayOf(date);
    final list = <FitnessBlock>[];
    final taken = <TimeSpanUtc>[...otherWorkouts, ...travel];
    final todays = workouts.where((w) => w.day == day && TrainingWeek.applies(w.weekParity, date)).toList()
      ..sort((a, b) {
        final c = a.sortOrder.compareTo(b.sortOrder);
        return c != 0 ? c : a.slotId.compareTo(b.slotId);
      });
    for (final w in todays) {
      if (pinned[workoutBlockId(date, w.slotId)] case final p?) taken.add(p);
    }
    for (final w in todays) {
      final id = workoutBlockId(date, w.slotId);
      if (movedAway.contains(id)) continue;
      final fixed = pinned[id];
      final start = fixed?.$1 ?? placeWorkout(w.minutes, wake, sleep, shifts, sleepBlocks, taken);
      if (start == null) continue;
      final end = fixed?.$2 ?? start.add(Duration(minutes: w.minutes));
      if (fixed == null) taken.add((start, end));
      list.add(FitnessBlock(id, w.slotId, workoutSource, w.routineId, 'workout', w.title, start, end, workoutReminderMinutes));
    }
    final workout = list.where((b) => b.routineId != null).firstOrNull ?? list.firstOrNull;
    final dayStart = AppTime.startOfDayUtc(date);
    final dayEnd = AppTime.startOfDayUtc(date.add(const Duration(days: 1)));
    final shift = (shifts.where((s) => !s.$1.isBefore(dayStart) && s.$1.isBefore(dayEnd)).toList()..sort((a, b) => a.$1.compareTo(b.$1))).firstOrNull;
    final meals = mealSlots.toList()
      ..sort((a, b) {
        final c = a.sortOrder.compareTo(b.sortOrder);
        return c != 0 ? c : a.slotId.compareTo(b.slotId);
      });
    final hard = [...taken, ...sleepBlocks];
    final soft = [
      ...shifts,
      for (final m in meals) ?pinned[mealBlockId(date, m.slotId)],
    ];
    final moved = otherWorkouts.firstOrNull;
    for (final m in meals) {
      final id = mealBlockId(date, m.slotId);
      if (movedAway.contains(id)) continue;
      final workoutStart = workout?.startUtc ?? moved?.$1 ?? wake.add(const Duration(hours: 9));
      final anchor = switch (m.anchor) {
        'wake' => wake,
        'sleepStart' => sleep,
        'workoutStart' => workoutStart,
        'workoutEnd' => workout?.endUtc ?? moved?.$2 ?? workoutStart.add(const Duration(minutes: 45)),
        'shiftStart' => shift?.$1 ?? wake.add(const Duration(hours: 4)),
        'shiftEnd' => shift?.$2 ?? wake.add(const Duration(hours: 13)),
        _ => dayStart,
      };
      final fixed = pinned[id];
      final start = fixed?.$1 ?? placeMeal(anchor.add(Duration(minutes: m.offsetMinutes)), m.durationMinutes, wake, sleep, hard, soft);
      final end = fixed?.$2 ?? start.add(Duration(minutes: m.durationMinutes));
      if (fixed == null) soft.add((start, end));
      list.add(FitnessBlock(id, m.slotId, mealSource, null, 'meal', m.name, start, end, m.reminderEnabled ? 0 : null));
    }
    return list;
  }
}

/// Goal-aware feedback. Boundary values are inclusive, matching the product test vectors.
abstract final class FitnessFeedback {
  /// The user's weekly gain range (kg) replaces the 0.18 / 0.60 defaults when given; rates inside the range change nothing.
  static int adjustment(String goal, double rate, {double? minKg, double? maxKg}) => goal != 'lose' && minKg != null && maxKg != null
      ? (rate < minKg
            ? 150
            : rate > maxKg
            ? -100
            : 0)
      : goal == 'lose'
      ? (-rate >= 1.0
            ? 150
            : -rate <= 0.25
            ? -100
            : 0)
      : (rate <= 0.18
            ? 150
            : rate >= 0.6
            ? -100
            : 0);

  static GainCheck evaluate(List<(DateTime, double)> readings, DateTime today, String goal, {double? minKg, double? maxKg}) {
    final check = GainFeedback.evaluate(readings, today);
    if (check.advice == GainAdvice.weighIn) return check;
    final change = adjustment(goal, check.ratePerWeek!, minKg: minKg, maxKg: maxKg);
    return GainCheck(
      check.movingAverage,
      check.ratePerWeek,
      check.previousRatePerWeek,
      check.weighIns14,
      change > 0
          ? GainAdvice.increaseKcal
          : change < 0
          ? GainAdvice.decreaseKcal
          : GainAdvice.none,
      change,
    );
  }
}

/// Estimated time to a target weight. Weeks are whole weeks, rounded up; null when the rate does not lead there.
final class GainTimeline {
  const GainTimeline(this.expectedKgPerWeek, this.expectedWeeks, this.fastestWeeks, this.slowestWeeks);

  final double expectedKgPerWeek;
  final int? expectedWeeks;
  final int? fastestWeeks;
  final int? slowestWeeks;
}

final class IntakeCheck {
  const IntakeCheck(this.days, this.avgKcal, this.avgProteinG, this.lowKcal, this.lowProtein);

  final int days;
  final int avgKcal;
  final int avgProteinG;
  final bool lowKcal;
  final bool lowProtein;
}

/// Target-weight timeline, progress and adherence checks. Everything here is an estimate. Mirrors the server's GainPlanMath.
abstract final class GainPlanMath {
  /// Conventional energy equivalent of 1 kg of body weight; real responses vary, so actual weigh-ins replace it as soon as they exist.
  static const kcalPerKg = 7700;
  static const minLoggedDays = 3;
  static const intakePercent = 90;
  static const consistencyPercent = 75;
  static const minPlannedSessions = 4;

  static double expectedKgPerWeek(int surplusKcal) => _div(surplusKcal * 7 * 100, kcalPerKg) / 100;

  static int? weeksTo(double remainingKg, double kgPerWeek) {
    final remaining = (remainingKg * 1000).round();
    final rate = (kgPerWeek * 1000).round();
    if (remaining <= 0) return 0;
    return rate <= 0 ? null : (remaining + rate - 1) ~/ rate;
  }

  static GainTimeline timeline(double currentKg, double targetKg, int surplusKcal, int minGramsPerWeek, int maxGramsPerWeek) {
    final left = targetKg - currentKg;
    final expected = expectedKgPerWeek(surplusKcal);
    return GainTimeline(expected, weeksTo(left, expected), weeksTo(left, maxGramsPerWeek / 1000), weeksTo(left, minGramsPerWeek / 1000));
  }

  /// Date the target is reached at an observed weekly rate; null when the rate does not lead there.
  static DateTime? projectedDate(double currentKg, double targetKg, double kgPerWeek, DateTime today) {
    final remaining = ((targetKg - currentKg) * 1000).round();
    final rate = (kgPerWeek * 1000).round();
    if (remaining <= 0) return AppTime.dateOnly(today);
    if (rate <= 0) return null;
    final days = (remaining * 7 + rate - 1) ~/ rate;
    return DateTime(today.year, today.month, today.day + days);
  }

  static double progress(double startKg, double currentKg, double targetKg) =>
      targetKg <= startKg ? (currentKg >= targetKg ? 1 : 0) : ((currentKg - startKg) / (targetKg - startKg)).clamp(0, 1).toDouble();

  /// [days] = (kcal, protein g) of finished days with at least one logged meal; null with fewer than 3.
  static IntakeCheck? intake(List<(double, double)> days, int targetKcal, int targetProteinG) {
    if (days.length < minLoggedDays) return null;
    final kcal = (days.fold(0.0, (a, d) => a + d.$1) / days.length + 1e-9).round();
    final protein = (days.fold(0.0, (a, d) => a + d.$2) / days.length + 1e-9).round();
    return IntakeCheck(days.length, kcal, protein, kcal * 100 < targetKcal * intakePercent, protein * 100 < targetProteinG * intakePercent);
  }

  static bool isInconsistent(int planned, int done) => planned >= minPlannedSessions && done * 100 < planned * consistencyPercent;
}
