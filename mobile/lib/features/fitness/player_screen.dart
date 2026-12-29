import '../home_widgets/home_widget_sync.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/app_database.dart';
import '../../core/db/local_store.dart';
import '../../core/domain/fitness.dart';
import '../../core/domain/exercise_guidance.dart';
import '../../core/domain/fitness_seed.dart';
import '../../core/domain/fitness_data.dart';
import '../../core/domain/fitness_insights.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/notifications/notification_service.dart';
import '../../core/platform/workout_cues.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import 'fitness_screens.dart';

/// What the player keeps per work segment.
final class SetResult {
  SetResult({this.actualSeconds = 0, this.reps, this.loadCount, this.loadGrams, this.skipped = false});

  int actualSeconds;
  int? reps;
  int? loadCount;
  int? loadGrams;
  bool skipped;

  Json toJson() => {'actualSeconds': actualSeconds, 'reps': reps, 'loadCount': loadCount, 'loadGrams': loadGrams, 'skipped': skipped};

  static SetResult fromJson(Json j) => SetResult(
    actualSeconds: j.integer('actualSeconds'),
    reps: j.intOrNull('reps'),
    loadCount: j.intOrNull('loadCount'),
    loadGrams: j.intOrNull('loadGrams'),
    skipped: j.flag('skipped'),
  );
}

/// Persisted player session (key/value store), so a killed process resumes where the wall clock says it should be.
abstract final class PlayerStore {
  static const key = 'workout.player';

  static Future<Json?> load(AppDatabase db) async {
    final raw = await db.getValue(key);
    if (raw == null) return null;
    try {
      return (jsonDecode(raw) as Map).cast<String, dynamic>();
    } on FormatException {
      return null;
    }
  }

  static Future<void> save(AppDatabase db, Json data) => db.setValue(key, jsonEncode(data));

  static Future<void> clear(AppDatabase db) => db.removeValue(key);
}

/// Per-step results for the session, aggregated from the set results.
List<Json> sessionStepResults(RoutineSummary r, Map<int, SetResult> results) {
  final out = <Json>[];
  for (var i = 0; i < r.steps.length; i++) {
    final sets = [
      for (final e in results.entries)
        if (r.timeline[e.key].kind == SegmentKind.work && r.timeline[e.key].stepIndex == i) e.value,
    ];
    final done = sets.where((x) => !x.skipped).toList();
    out.add({
      'stepId': r.steps[i].id,
      'exerciseId': r.steps[i]['exerciseId'],
      'name': r.exerciseName(i),
      'actualSeconds': done.fold(0, (a, x) => a + x.actualSeconds),
      'reps': [
        for (final x in done)
          if (x.reps != null) x.reps,
      ],
      'loadCount': done.where((x) => x.loadCount != null).firstOrNull?.loadCount ?? r.steps[i].intOrNull('loadCount'),
      'loadGrams': done.where((x) => x.loadGrams != null).firstOrNull?.loadGrams ?? r.steps[i].intOrNull('loadGrams'),
      'skipped': done.isEmpty,
    });
  }
  return out;
}

/// Full-screen timed player: Get ready → Exercise → Rest → … → Done. Works offline; timing is wall-clock based.
/// One word for intervals of 10 seconds or less, where the full announcement would outlast the interval. Null for longer ones.
String? shortCue(WorkoutSegment segment) => (segment.seconds ?? 60) > 10
    ? null
    : switch (segment.kind) {
        SegmentKind.work => 'Go',
        SegmentKind.rest => 'Relax',
        SegmentKind.getReady => null,
      };

class WorkoutPlayerScreen extends ConsumerStatefulWidget {
  const WorkoutPlayerScreen({super.key, this.routineId, this.light = false});

  /// One set fewer per exercise (a low-recovery day).
  final bool light;

  /// Null = resume the saved session.
  final String? routineId;

  @override
  ConsumerState<WorkoutPlayerScreen> createState() => _WorkoutPlayerScreenState();
}

class _WorkoutPlayerScreenState extends ConsumerState<WorkoutPlayerScreen> with WidgetsBindingObserver {
  RoutineSummary? _r;
  int _setsDelta = 0;
  PlayerState? _state;
  DateTime? _startedAt;
  final Map<int, SetResult> _results = {};
  int _pausedMsInSegment = 0;
  DateTime? _pausedAt;
  Timer? _timer;
  WorkoutCues _cues = WorkoutCues();
  String? _lastCue;
  bool _finished = false;
  String _status = 'completed';
  int _rpe = 7;
  final _notes = TextEditingController();
  String? _error;
  DataSnapshot? _snapshot;
  bool _illustrationMotion = true;

  List<WorkoutSegment> get _t => _r!.timeline;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_init());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _notes.dispose();
    unawaited(_cues.keepScreenOn(false));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _state != null && !_finished) _tick();
  }

  Future<DataSnapshot> _load() async {
    final store = ref.read(localStoreProvider);
    return DataSnapshot({
      for (final t in const [
        EntityType.workoutRoutine,
        EntityType.routineStep,
        EntityType.exerciseDefinition,
        EntityType.healthRecord,
        EntityType.planningProfile,
        EntityType.workoutSession,
        EntityType.equipmentItem,
      ])
        t: await store.all(t),
    });
  }

  Future<void> _init() async {
    final db = ref.read(databaseProvider);
    _cues = WorkoutCues(await CueSettings.load(db));
    _illustrationMotion = await db.getValue('fitness.illustrationMotion') != 'false';
    final s = await _load();
    _snapshot = s;
    final saved = await PlayerStore.load(db);
    final routineId = widget.routineId ?? saved?.strOrNull('routineId');
    final routine = s.byId(EntityType.workoutRoutine, routineId);
    if (routine == null) {
      setState(() => _error = 'Nothing to resume.');
      return;
    }
    final resume = saved != null && saved['routineId'] == routine.id;
    final setsDelta = resume ? saved.integer('setsDelta') : (widget.light ? -1 : FitnessData.setsDelta(FitnessData.profile(s), AppTime.today()));
    _setsDelta = setsDelta;
    final r = RoutineSummary(
      routine,
      FitnessData.stepsOf(s[EntityType.routineStep], routine.id),
      s.index(EntityType.exerciseDefinition),
      bodyKg: FitnessData.latestWeightKg(s[EntityType.healthRecord]),
      setsDelta: setsDelta,
    );
    if (r.timeline.isEmpty) {
      setState(() => _error = 'This routine has no exercises yet.');
      return;
    }
    _r = r;
    ExerciseIllustration.precache(r.exercises.map((e) => FitnessSeed.illustrationKeyFor(e)));
    final now = AppTime.nowUtc();
    if (resume) {
      _startedAt = AppTime.parseUtc(saved['startedAtUtc']);
      _state = PlayerState.fromJson((saved['state'] as Map).cast<String, dynamic>());
      for (final e in ((saved['results'] as Map?) ?? const {}).entries) {
        _results[int.parse('${e.key}')] = SetResult.fromJson((e.value as Map).cast<String, dynamic>());
      }
      _pausedMsInSegment = saved.integer('pausedMsInSegment');
      _pausedAt = AppTime.parseUtc(saved['pausedAt']);
    } else {
      _startedAt = now;
      _state = PlayerClock.start(r.timeline, now);
    }
    await _cues.keepScreenOn(true);
    if (!mounted) return;
    setState(() {});
    if (!resume) await _enter(_state!);
    _tick();
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
  }

  Future<void> _persist() async {
    final s = _state;
    if (s == null || _r == null) return;
    await PlayerStore.save(ref.read(databaseProvider), {
      'routineId': _r!.routine.id,
      'routineName': _r!.routine.str('name'),
      'startedAtUtc': AppTime.isoUtc(_startedAt!),
      'setsDelta': _setsDelta,
      'state': s.toJson(),
      'results': {for (final e in _results.entries) '${e.key}': e.value.toJson()},
      'pausedMsInSegment': _pausedMsInSegment,
      'pausedAt': _pausedAt == null ? null : AppTime.isoUtc(_pausedAt!),
    });
  }

  String _segmentTitle(int i) {
    if (i >= _t.length) return 'Done';
    final seg = _t[i];
    return switch (seg.kind) {
      SegmentKind.getReady => 'Get ready',
      SegmentKind.rest => 'Rest',
      SegmentKind.work => _r!.exerciseName(seg.stepIndex),
    };
  }

  /// Name of the next exercise (for "Next: …").
  String? _nextExercise(int i) {
    for (var j = i + 1; j < _t.length; j++) {
      if (_t[j].kind == SegmentKind.work) {
        final sets = _r!.plans[_t[j].stepIndex].sets;
        return '${_r!.exerciseName(_t[j].stepIndex)}${sets > 1 ? ' (set ${_t[j].set})' : ''}';
      }
    }
    return null;
  }

  int _setsOf(int stepIndex) => _t.where((x) => x.kind == SegmentKind.work && x.stepIndex == stepIndex).length;

  Future<void> _enter(PlayerState s) async {
    _pausedMsInSegment = 0;
    if (s.done) {
      await _cues.vibrate('done');
      await _cues.speak('Workout complete. Great job.');
      _finish('completed');
      return;
    }
    final seg = _t[s.index];
    final next = _nextExercise(s.index);
    switch (seg.kind) {
      case SegmentKind.getReady:
        await _cues.speak('Get ready. First: ${next ?? ''}');
      case SegmentKind.rest:
        await _cues.vibrate('rest');
        await _cues.speak(shortCue(seg) ?? 'Rest ${seg.seconds} seconds.${next == null ? '' : ' Next: $next'}');
      case SegmentKind.work:
        await _cues.vibrate('work');
        final sets = _setsOf(seg.stepIndex);
        final step = _r!.steps[seg.stepIndex];
        final target = seg.seconds != null
            ? '${seg.seconds} seconds'
            : '${step.intOrNull('repMin') ?? ''}${step.intOrNull('repMax') == null ? ' or more' : ' to ${step.integer('repMax')}'} reps';
        await _cues.speak(shortCue(seg) ?? '${_r!.exerciseName(seg.stepIndex)}${sets > 1 ? ', set ${seg.set} of $sets' : ''}. $target.');
    }
    await _notify(s);
    await _persist();
  }

  Future<void> _notify(PlayerState s) async {
    final n = ref.read(notificationServiceProvider);
    final title = '${_segmentTitle(s.index)}${s.paused ? ' (paused)' : ''}';
    final next = _nextExercise(s.index);
    await n.showWorkoutOngoing(title, '${_r!.routine.str('name')}${next == null ? '' : ' · Next: $next'}', endsAtUtc: s.paused ? null : s.targetEndUtc);
    // Background fallback cues for the coming transitions (until the next rep set, which waits for the user).
    final cues = <(DateTime, String, String)>[];
    if (!s.paused && s.targetEndUtc != null) {
      var at = s.targetEndUtc!;
      for (var j = s.index + 1; j <= _t.length; j++) {
        cues.add((at, _segmentTitle(j), j >= _t.length ? 'Workout complete' : (_t[j].kind == SegmentKind.rest ? 'Next: ${_nextExercise(j) ?? ''}' : _r!.routine.str('name'))));
        if (j >= _t.length || _t[j].seconds == null) break;
        at = at.add(Duration(seconds: _t[j].seconds!));
      }
    }
    await n.setWorkoutCues(cues);
  }

  void _closeSegment(int index, DateTime endUtc, {bool skipped = false}) {
    if (index >= _t.length || _t[index].kind != SegmentKind.work) return;
    final start = index == _state!.index ? _state!.segmentStartUtc : null;
    final planned = _t[index].seconds;
    final elapsed = start == null ? (planned ?? 0) : ((endUtc.difference(start).inMilliseconds - _pausedMsInSegment) / 1000).round();
    final step = _r!.steps[_t[index].stepIndex];
    final res = _results.putIfAbsent(index, () => SetResult(loadCount: step.intOrNull('loadCount'), loadGrams: step.intOrNull('loadGrams')));
    res.actualSeconds = elapsed < 0 ? 0 : (planned != null && elapsed > planned ? planned : elapsed);
    res.skipped = skipped;
  }

  void _tick() {
    final s = _state;
    if (s == null || _finished || _r == null) return;
    final now = AppTime.nowUtc();
    final after = PlayerClock.advance(s, _t, now);
    if (after.index != s.index) {
      // Segments that ended on their own (also while the app was in the background) count in full.
      for (var i = s.index; i < after.index && i < _t.length; i++) {
        if (_t[i].kind == SegmentKind.work) {
          final step = _r!.steps[_t[i].stepIndex];
          _results.putIfAbsent(i, () => SetResult(loadCount: step.intOrNull('loadCount'), loadGrams: step.intOrNull('loadGrams'))).actualSeconds = _t[i].seconds ?? 0;
        }
      }
      _state = after;
      unawaited(_enter(after));
    }
    final remaining = PlayerClock.remainingSeconds(_state!, now);
    if (!_state!.paused && !_state!.done && remaining != null) {
      final seg = _t[_state!.index];
      final cueKey = '${_state!.index}:$remaining';
      if (_lastCue != cueKey) {
        if (remaining >= 1 && remaining <= 3) unawaited(_cues.beep(remaining));
        final step = seg.kind == SegmentKind.work ? _r!.plans[seg.stepIndex] : null;
        if (step != null && step.isPerSide && seg.seconds != null && remaining == seg.seconds! ~/ 2) unawaited(_cues.speak('Switch sides'));
        _lastCue = cueKey;
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _pauseResume() async {
    final now = AppTime.nowUtc();
    if (_state!.paused) {
      if (_pausedAt != null) _pausedMsInSegment += now.difference(_pausedAt!).inMilliseconds;
      _pausedAt = null;
      _state = PlayerClock.resume(_state!, now);
      await _cues.speak('Resume');
    } else {
      _state = PlayerClock.pause(_state!, _t, now);
      _pausedAt = now;
    }
    await _notify(_state!);
    await _persist();
    setState(() {});
  }

  Future<void> _skip() async {
    final now = AppTime.nowUtc();
    _closeSegment(_state!.index, now, skipped: _t[_state!.index].kind == SegmentKind.work);
    _state = PlayerClock.next(_state!, _t, now);
    await _enter(_state!);
    setState(() {});
  }

  Future<void> _previous() async {
    final now = AppTime.nowUtc();
    _state = PlayerClock.previous(_state!, _t, now);
    _results.remove(_state!.index);
    await _enter(_state!);
    setState(() {});
  }

  Future<void> _addRest() async {
    _state = PlayerClock.addRest(_state!, _t, 10);
    await _notify(_state!);
    await _persist();
    setState(() {});
  }

  /// Reps and load for a rep set, pre-filled from the last session of this step.
  (int, int?, int?) _prefill(int index) {
    final seg = _t[index];
    final step = _r!.steps[seg.stepIndex];
    final last =
        (_snapshot![EntityType.workoutSession].where((w) => w['workoutRoutineId'] == _r!.routine.id).toList()
              ..sort((a, b) => b.str('startedAtUtc').compareTo(a.str('startedAtUtc'))))
            .map((w) => sessionResults(w).where((x) => x['stepId'] == step.id).firstOrNull)
            .whereType<Json>()
            .firstOrNull;
    final reps = (last?['reps'] as List?)?.cast<num>();
    final prev = reps != null && reps.length >= seg.set ? reps[seg.set - 1].toInt() : null;
    return (
      prev ?? step.intOrNull('repMax') ?? step.intOrNull('repMin') ?? 10,
      last?.intOrNull('loadCount') ?? step.intOrNull('loadCount'),
      last?.intOrNull('loadGrams') ?? step.intOrNull('loadGrams'),
    );
  }

  Future<void> _doneSet() async {
    final index = _state!.index;
    final (reps, count, grams) = _prefill(index);
    final picked = await showModalBottomSheet<int>(
      context: context,
      builder: (c) => _RepsSheet(initial: reps, load: loadLabel(count, grams)),
    );
    if (picked == null || !mounted) return;
    final now = AppTime.nowUtc();
    _closeSegment(index, now);
    _results[index]!
      ..reps = picked
      ..loadCount = count
      ..loadGrams = grams;
    _state = PlayerClock.next(_state!, _t, now);
    await _enter(_state!);
    setState(() {});
  }

  Future<void> _end() async {
    final ok = await confirmDestructive(context, title: 'End workout?', message: 'You can still save what you did as a partial session.', confirm: 'End');
    if (!ok) return;
    final now = AppTime.nowUtc();
    _closeSegment(_state!.index, now);
    _finish(_results.values.any((x) => !x.skipped && x.actualSeconds > 0) ? 'partial' : 'abandoned');
  }

  void _finish(String status) {
    _timer?.cancel();
    _finished = true;
    _status = status;
    unawaited(ref.read(notificationServiceProvider).clearWorkout());
    unawaited(_cues.keepScreenOn(false));
    unawaited(_persist());
    if (mounted) setState(() {});
  }

  int get _activeSeconds => _results.entries.where((e) => !e.value.skipped).fold(0, (a, e) => a + e.value.actualSeconds);

  int? get _kcal {
    final kg = FitnessData.latestWeightKg(_snapshot![EntityType.healthRecord]);
    if (kg == null) return null;
    var sum = 0.0;
    for (final e in _results.entries.where((e) => !e.value.skipped)) {
      sum += _r!.plans[_t[e.key].stepIndex].met * kg * e.value.actualSeconds;
    }
    return (sum / 3600 + 1e-9).round();
  }

  bool _savingSession = false;
  String? _savedSessionId;

  Future<void> _save() async {
    if (_savingSession) return;
    setState(() => _savingSession = true);
    try {
      await _saveSession();
    } catch (_) {
      if (mounted) showSnack(context, 'Could not save workout. Please try again.');
    } finally {
      if (mounted) setState(() => _savingSession = false);
    }
  }

  Future<void> _saveSession() async {
    final end = AppTime.nowUtc();
    final steps = sessionStepResults(_r!, _results);
    final store = ref.read(localStoreProvider);
    final saved = await store.save(EntityType.workoutSession, {
      'id': _savedSessionId ??= newId(),
      'workoutRoutineId': _r!.routine.id,
      'routineName': _r!.routine.str('name'),
      'date': AppTime.isoDate(AppTime.dateOnly(AppTime.local(_startedAt!))),
      'startedAtUtc': AppTime.isoUtc(_startedAt!),
      'endedAtUtc': AppTime.isoUtc(end),
      'status': _status,
      'activeSeconds': _activeSeconds,
      'estimatedKcal': _kcal ?? 0,
      'bodyWeightKg': FitnessData.latestWeightKg(_snapshot![EntityType.healthRecord]),
      'rpe': _rpe,
      'notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      'results': jsonEncode(steps),
    });
    await PlayerStore.clear(ref.read(databaseProvider));
    if (!mounted) return;
    final logs = (await store.all(EntityType.habitLog)).where((l) =>
        l.str('autoWorkoutSources').contains('session:${saved.id}') && l.integer('count') > 0);
    final habits = await store.all(EntityType.habit);
    final feedback = <String>[];
    for (final log in logs) {
      final habit = habits.where((h) => h.id == log['habitId']).firstOrNull;
      if (habit == null) continue;
      final count = log.integer('count');
      final target = habit.integer('targetCount', 1);
      feedback.add(count >= target ? "✓ Habit '${habit.str('name')}' completed" : "Habit '${habit.str('name')}': $count/$target today");
    }
    await pushHomeWidgets(DataSnapshot({for (final type in EntityType.values) type: await store.all(type)}), db: store.db);
    if (!mounted) return;
    if (feedback.isNotEmpty) {
      await showDialog<void>(context: context, builder: (c) => AlertDialog(
        title: const Text('Workout saved'), content: Text(feedback.join('\n')),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Done'))],
      ));
    } else { showSnack(context, 'Workout saved to your health log'); }
    if (mounted) context.pop();
  }

  Future<void> _discard() async {
    if (!await confirmDestructive(context, title: 'Discard this workout?', message: 'Nothing is saved.', confirm: 'Discard')) return;
    await PlayerStore.clear(ref.read(databaseProvider));
    await ref.read(notificationServiceProvider).clearWorkout();
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Scaffold(
        appBar: AppBar(),
        body: EmptyState(icon: Icons.fitness_center, title: _error!),
      );
    }
    if (_r == null || _state == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return _finished ? _finishView(context) : _playerView(context);
  }

  Widget _playerView(BuildContext context) {
    final s = _state!;
    if (s.done) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final now = AppTime.nowUtc();
    final seg = _t[s.index];
    final remaining = PlayerClock.remainingSeconds(s, now);
    final total = seg.seconds;
    final step = seg.kind == SegmentKind.work ? _r!.steps[seg.stepIndex] : null;
    final exercise = seg.kind == SegmentKind.work ? _r!.exercises[seg.stepIndex] : null;
    final next = _nextExercise(s.index);
    final nextSegment = _t.skip(s.index + 1).where((x) => x.kind == SegmentKind.work).firstOrNull;
    final nextExercise = nextSegment == null ? null : _r!.exercises[nextSegment.stepIndex];
    final preview = exercise ?? nextExercise;
    final perSide = seg.kind == SegmentKind.work && _r!.plans[seg.stepIndex].isPerSide;
    final secondSide = perSide && total != null && remaining != null && remaining <= total ~/ 2;
    final showNext = seg.kind != SegmentKind.work || (remaining != null && remaining <= 5);
    final accent = seg.kind == SegmentKind.rest ? AppColors.info : context.accentOf(AppModule.life);
    final t = Theme.of(context).textTheme;
    final cues = (exercise?.str('cues') ?? '').split('\n').where((l) => l.trim().isNotEmpty).take(5).toList();
    final workIndex = _t.take(s.index + 1).where((x) => x.kind == SegmentKind.work).length;
    final workTotal = _t.where((x) => x.kind == SegmentKind.work).length;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_end());
      },
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(Spacing.lg),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(child: Text(_r!.routine.str('name'), style: t.titleMedium)),
                    Text('$workIndex / $workTotal', style: t.labelLarge),
                    IconButton(tooltip: 'Sound, voice and vibration', icon: const Icon(Icons.volume_up_outlined), onPressed: _cueSettings),
                  ],
                ),
                const SizedBox(height: Spacing.sm),
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        Text(_segmentTitle(s.index), style: t.headlineSmall, textAlign: TextAlign.center),
                        if (step != null)
                          Text(
                            [
                              if (seg.seconds == null) stepTarget(step, exercise).replaceFirst(RegExp(r'^\d+ × '), 'Set ${seg.set} · '),
                              if (_setsOf(seg.stepIndex) > 1 && seg.seconds != null) 'Set ${seg.set} of ${_setsOf(seg.stepIndex)}',
                              loadLabel(step.intOrNull('loadCount'), step.intOrNull('loadGrams')),
                              if (step.flag('slowTempo')) '3 s down, 1 s pause',
                            ].join(' · '),
                            style: t.bodyMedium,
                            textAlign: TextAlign.center,
                          ),
                        const SizedBox(height: Spacing.lg),
                        if (exercise == null && next != null) Text('Up next: $next', style: t.titleMedium),
                        if (preview != null) ...[
                          Semantics(
                            button: true,
                            label: 'How to do it: ${preview.str('name')}',
                            child: InkWell(
                              onTap: () => _howTo(preview),
                              child: Center(
                                child: _picture(preview, animate: exercise != null, mirrored: secondSide),
                              ),
                            ),
                          ),
                          TextButton.icon(onPressed: () => _howTo(preview), icon: const Icon(Icons.info_outline), label: const Text('How to do it')),
                          if (exercise == null && preview.str('cues').trim().isNotEmpty) Text(preview.str('cues').split('\n').first, textAlign: TextAlign.center),
                        ],
                        if (perSide)
                          Text(
                            total == null
                                ? 'Left then right - reps per side'
                                : secondSide
                                ? 'Right side - switch sides'
                                : 'Left side',
                            style: t.titleMedium,
                          ),
                        Center(
                          child: _Ring(
                            value: total == null || remaining == null ? null : remaining / total,
                            color: accent,
                            label: remaining == null ? 'Go' : secondsLabel(remaining),
                            semantics: remaining == null ? 'Rep set - tap Done set when finished' : '$remaining seconds left',
                          ),
                        ),
                        const SizedBox(height: Spacing.md),
                        if (cues.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: Spacing.sm),
                            child: Column(
                              children: [for (final c in cues) Text('• $c', style: t.bodyMedium, textAlign: TextAlign.center)],
                            ),
                          ),
                        if (exercise != null && showNext && next != null) Text('Next: $next', style: t.titleMedium?.copyWith(color: accent)),
                        if (s.paused) Text('Paused', style: t.titleMedium?.copyWith(color: AppColors.warning)),
                        const SizedBox(height: Spacing.md),
                      ],
                    ),
                  ),
                ),
                if (seg.kind == SegmentKind.work && seg.seconds == null)
                  SizedBox(
                    width: double.infinity,
                    height: 64,
                    child: FilledButton.icon(onPressed: _doneSet, icon: const Icon(Icons.check), label: const Text('Done set')),
                  ),
                const SizedBox(height: Spacing.md),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _BigButton(icon: Icons.skip_previous, label: 'Previous', onPressed: _previous),
                    _BigButton(icon: s.paused ? Icons.play_arrow : Icons.pause, label: s.paused ? 'Resume' : 'Pause', onPressed: _pauseResume, primary: true),
                    _BigButton(icon: Icons.skip_next, label: 'Skip', onPressed: _skip),
                  ],
                ),
                const SizedBox(height: Spacing.sm),
                Wrap(
                  alignment: WrapAlignment.spaceEvenly,
                  children: [
                    TextButton.icon(
                      style: TextButton.styleFrom(minimumSize: const Size(120, 48)),
                      onPressed: seg.kind == SegmentKind.rest ? _addRest : null,
                      icon: const Icon(Icons.more_time),
                      label: const Text('+10 s rest'),
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(minimumSize: const Size(120, 48), foregroundColor: context.dangerText),
                      onPressed: _end,
                      icon: const Icon(Icons.stop_circle_outlined),
                      label: const Text('End workout'),
                    ),
                  ],
                ),
                const Text(safetyNote, textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _picture(Json exercise, {bool animate = false, bool mirrored = false}) => ExerciseIllustration(
    key: ValueKey('picture:${exercise.id}'),
    illustrationKey: FitnessSeed.illustrationKeyFor(exercise),
    size: 320,
    muscleGroups: exercise.str('muscleGroups'),
    equipment: exercise.str('requiredEquipment'),
    label: '${exercise.str('name')}: ${exercise.str('cues').replaceAll('\n', ', ')}',
    animate: animate && _illustrationMotion,
    paused: _state!.paused,
    mirrored: mirrored,
    goblet: exercise.str('name').contains('goblet'),
  );

  Future<void> _howTo(Json exercise) async {
    if (!_state!.paused) await _pauseResume();
    if (!mounted) return;
    final steps = exercise.str('cues').split('\n').where((c) => c.trim().isNotEmpty).toList();
    final base = ExerciseGuidance.baseKey(FitnessSeed.illustrationKeyFor(exercise) ?? '');
    final mistakes = ExerciseGuidance.mistakes[base];
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(c).height * 0.85,
          child: ListView(
            padding: Spacing.page,
            children: [
              Row(
                children: [
                  Expanded(child: Text('How to do it', style: Theme.of(c).textTheme.titleLarge)),
                  IconButton(tooltip: 'Close instructions', onPressed: () => Navigator.pop(c), icon: const Icon(Icons.close)),
                ],
              ),
              Text(exercise.str('name'), style: Theme.of(c).textTheme.titleMedium),
              Center(child: _picture(exercise)),
              for (final (i, step) in steps.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: Spacing.sm),
                  child: Text('${i + 1}. $step'),
                ),
              const SectionHeader('Muscles worked'),
              Text(exercise.str('muscleGroups').isEmpty ? 'Not specified' : exercise.str('muscleGroups')),
              const SectionHeader('Equipment'),
              Text(exercise.str('requiredEquipment').isEmpty ? 'Bodyweight' : exercise.str('requiredEquipment')),
              const SectionHeader('Common mistakes'),
              if (mistakes != null)
                for (final mistake in mistakes.split('; ')) Text('\u2022 $mistake')
              else
                const Text('No movement-specific guidance added. Ask a qualified trainer to check your form.'),
              const SizedBox(height: Spacing.md),
              const Text(safetyNote),
              const SizedBox(height: Spacing.md),
              FilledButton.icon(onPressed: () => Navigator.pop(c), icon: const Icon(Icons.check), label: const Text('Back to workout')),
            ],
          ),
        ),
      ),
    );
    // Closing never restarts a timer unexpectedly: the player offers Resume.
    if (mounted) setState(() {});
  }

  Future<void> _cueSettings() async {
    final db = ref.read(databaseProvider);
    await showModalBottomSheet<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                title: const Text('Exercise animation'),
                value: _illustrationMotion,
                onChanged: (v) {
                  setState(() => _illustrationMotion = v);
                  set(() {});
                },
              ),
              SwitchListTile(
                title: const Text('3-2-1 beeps'),
                value: _cues.settings.beeps,
                onChanged: (v) => set(() => _cues.settings = _cues.settings.copyWith(beeps: v)),
              ),
              SwitchListTile(
                title: const Text('Voice announcements (on-device)'),
                value: _cues.settings.voice,
                onChanged: (v) => set(() => _cues.settings = _cues.settings.copyWith(voice: v)),
              ),
              SwitchListTile(
                title: const Text('Vibration'),
                value: _cues.settings.vibration,
                onChanged: (v) => set(() => _cues.settings = _cues.settings.copyWith(vibration: v)),
              ),
            ],
          ),
        ),
      ),
    );
    await _cues.settings.save(db);
    await db.setValue('fitness.illustrationMotion', '$_illustrationMotion');
  }

  Widget _finishView(BuildContext context) {
    final r = _r!;
    final steps = sessionStepResults(r, _results);
    final done = steps.where((x) => x['skipped'] != true).length;
    final minutes = AppTime.nowUtc().difference(_startedAt!).inSeconds;
    final kcal = _kcal;
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(_status == 'completed' ? 'Workout complete' : 'Workout ended'), automaticallyImplyLeading: false),
      body: ListView(
        padding: Spacing.page,
        children: [
          StatGrid(
            children: [
              StatTile(label: 'Duration', value: secondsLabel(minutes > 5999 ? 5999 : minutes), icon: Icons.timer_outlined),
              StatTile(label: 'Exercises done', value: '$done', icon: Icons.check_circle_outline),
              StatTile(label: 'Skipped', value: '${steps.length - done}', icon: Icons.skip_next),
              StatTile(label: 'Calories', value: kcal == null ? '—' : '≈ $kcal', caption: 'estimate', icon: Icons.local_fire_department_outlined),
            ],
          ),
          const SizedBox(height: Spacing.sm),
          Text(kcal == null ? 'Log your weight to get a calorie estimate.' : 'Estimate from your body weight and active time (rest not counted).', style: t.bodySmall),
          const SectionHeader('How hard was it? (RPE)'),
          Wrap(
            spacing: Spacing.xs,
            runSpacing: Spacing.xs,
            children: [
              for (var i = 1; i <= 10; i++)
                ChoiceChip(label: Text('$i'), selected: _rpe == i, onSelected: (_) => setState(() => _rpe = i), materialTapTargetSize: MaterialTapTargetSize.padded),
            ],
          ),
          Text('1 = very easy · 7 = hard, 2–3 reps left · 10 = maximal', style: t.bodySmall),
          const SectionHeader('Status'),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'completed', label: Text('Completed')),
              ButtonSegment(value: 'partial', label: Text('Partial')),
              ButtonSegment(value: 'abandoned', label: Text('Abandoned')),
            ],
            selected: {_status},
            onSelectionChanged: (v) => setState(() => _status = v.first),
          ),
          const SizedBox(height: Spacing.md),
          TextField(
            controller: _notes,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Notes (optional)'),
          ),
          const SectionHeader('Exercises'),
          for (final x in steps)
            ListTile(
              dense: true,
              leading: Icon(x['skipped'] == true ? Icons.remove_circle_outline : Icons.check_circle_outline),
              title: Text(x.str('name')),
              subtitle: Text(
                (x['reps'] as List).isEmpty
                    ? '${x.integer('actualSeconds')} s'
                    : '${(x['reps'] as List).join('/')} reps · ${loadLabel(x.intOrNull('loadCount'), x.intOrNull('loadGrams'))}',
              ),
            ),
          const SizedBox(height: Spacing.lg),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
            onPressed: _savingSession ? null : _save,
            child: const Text('Save session'),
          ),
          TextButton(onPressed: _discard, child: const Text('Discard')),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}

class _BigButton extends StatelessWidget {
  const _BigButton({required this.icon, required this.label, required this.onPressed, this.primary = false});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(
        width: primary ? 84 : 72,
        height: primary ? 84 : 72,
        child: primary
            ? IconButton.filled(tooltip: label, iconSize: 40, onPressed: onPressed, icon: Icon(icon))
            : IconButton.outlined(tooltip: label, iconSize: 32, onPressed: onPressed, icon: Icon(icon)),
      ),
      const SizedBox(height: 4),
      ExcludeSemantics(child: Text(label, style: Theme.of(context).textTheme.labelMedium)),
    ],
  );
}

class _Ring extends StatelessWidget {
  const _Ring({required this.value, required this.color, required this.label, required this.semantics});

  final double? value;
  final Color color;
  final String label;
  final String semantics;

  @override
  Widget build(BuildContext context) => Semantics(
    label: semantics,
    liveRegion: true,
    child: SizedBox(
      width: 180,
      height: 180,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: 180,
            height: 180,
            child: CircularProgressIndicator(value: value ?? 1, strokeWidth: 10, color: color, backgroundColor: color.withValues(alpha: 0.15)),
          ),
          ExcludeSemantics(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: Theme.of(context).textTheme.displayMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()], fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _RepsSheet extends StatefulWidget {
  const _RepsSheet({required this.initial, required this.load});

  final int initial;
  final String load;

  @override
  State<_RepsSheet> createState() => _RepsSheetState();
}

class _RepsSheetState extends State<_RepsSheet> {
  late int _reps = widget.initial;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(Spacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Reps this set', style: Theme.of(context).textTheme.titleLarge),
          Text('Load: ${widget.load} · pre-filled from your last session', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: Spacing.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 64,
                height: 64,
                child: IconButton.outlined(tooltip: 'One rep less', iconSize: 32, onPressed: _reps > 0 ? () => setState(() => _reps--) : null, icon: const Icon(Icons.remove)),
              ),
              SizedBox(
                width: 96,
                child: Text('$_reps', textAlign: TextAlign.center, style: Theme.of(context).textTheme.displaySmall),
              ),
              SizedBox(
                width: 64,
                height: 64,
                child: IconButton.outlined(tooltip: 'One rep more', iconSize: 32, onPressed: _reps < 200 ? () => setState(() => _reps++) : null, icon: const Icon(Icons.add)),
              ),
            ],
          ),
          const SizedBox(height: Spacing.lg),
          SizedBox(
            width: double.infinity,
            height: 56,
            child: FilledButton(onPressed: () => Navigator.pop(context, _reps), child: const Text('Save set and rest')),
          ),
        ],
      ),
    ),
  );
}
