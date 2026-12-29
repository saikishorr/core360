import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/domain/exercise_guidance.dart';
import '../../../core/domain/fitness_seed.dart';
import '../../../core/theme/tokens.dart';
import 'exercise_poses.dart';

/// Offline vector art. Resolving current/next eagerly warms the immutable pose
/// catalog; there are no images to decode or asynchronous assets to fetch.
class ExerciseIllustration extends StatefulWidget {
  const ExerciseIllustration({
    super.key,
    this.illustrationKey,
    this.size = 56,
    this.color,
    this.muscleGroups,
    this.equipment,
    this.label,
    this.animate = false,
    this.paused = false,
    this.mirrored = false,
    this.goblet = false,
  });

  final String? illustrationKey, muscleGroups, equipment, label;
  final double size;
  final Color? color;
  final bool animate, paused, mirrored, goblet;

  static String? resolve(String? key) {
    if (key == null || !key.startsWith('exercise:')) return null;
    final base = ExerciseGuidance.baseKey(key);
    return ExercisePoses.poses.containsKey(base) ? base : null;
  }

  static void precache(Iterable<String?> keys) {
    for (final key in keys) {
      resolve(key);
    }
  }

  static IconData iconFor(String? key) => switch ((key ?? '').replaceFirst('muscle:', '')) {
    'cardio' => Icons.directions_run,
    'core' || 'abs' => Icons.self_improvement,
    'quads' || 'glutes' || 'hamstrings' || 'calves' => Icons.directions_walk,
    'chest' || 'shoulders' || 'triceps' || 'back' || 'biceps' => Icons.fitness_center,
    _ => Icons.accessibility_new,
  };

  @override
  State<ExerciseIllustration> createState() => _ExerciseIllustrationState();
}

class _ExerciseIllustrationState extends State<ExerciseIllustration> with WidgetsBindingObserver {
  Timer? _timer;
  int _frame = 0;
  bool _animated = false;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _configure() {
    _animated = widget.animate && !MediaQuery.disableAnimationsOf(context) && TickerMode.valuesOf(context).enabled && ExerciseIllustration.resolve(widget.illustrationKey) != null;
    if (_animated && !widget.paused && _foreground) {
      _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _frame = 1 - _frame));
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _configure();
  }

  @override
  void didUpdateWidget(covariant ExerciseIllustration oldWidget) {
    super.didUpdateWidget(oldWidget);
    _configure();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _configure();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final key = ExerciseIllustration.resolve(widget.illustrationKey);
    final accent = widget.color ?? context.accentOf(AppModule.life);
    final seed = FitnessSeed.exercises.where((e) => e.$1 == key).firstOrNull;
    final description = widget.label ?? (seed == null ? 'Exercise illustration' : '${seed.$2}: ${seed.$10.replaceAll('\n', ', ')}');
    final muscles = widget.muscleGroups ?? seed?.$4 ?? '';
    final equipment = widget.equipment ?? seed?.$5 ?? '';
    return Semantics(
      label: description,
      image: true,
      child: ExcludeSemantics(
        child: SizedBox(
          width: widget.size,
          height: widget.size > 100 ? widget.size * 0.67 : widget.size,
          child: key == null
              ? Icon(
                  ExerciseIllustration.iconFor(widget.illustrationKey?.startsWith('muscle:') == true ? widget.illustrationKey : 'muscle:${muscles.split(',').first}'),
                  color: accent,
                  size: widget.size * 0.5,
                )
              : RepaintBoundary(
                  child: Builder(
                    builder: (context) => Column(
                      children: [
                        Expanded(
                          child: CustomPaint(
                            key: ValueKey(_animated ? 'exercise-motion' : 'exercise-static-pair'),
                            size: Size.infinite,
                            painter: ExerciseFigurePainter(
                              movement: key,
                              frame: _animated ? _frame : null,
                              foreground: Theme.of(context).colorScheme.onSurface,
                              accent: accent,
                              surface: Theme.of(context).colorScheme.surfaceContainerHighest,
                              muscles: muscles,
                              equipment: equipment,
                              mirrored: widget.mirrored,
                              goblet: widget.goblet,
                              thumbnail: widget.size <= 100,
                            ),
                          ),
                        ),
                        if (widget.size > 100) Text(_animated ? (_frame == 0 ? 'Start' : 'End') : 'Start  \u2192  End', style: Theme.of(context).textTheme.labelMedium),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class ExerciseFigurePainter extends CustomPainter {
  ExerciseFigurePainter({
    required this.movement,
    required this.frame,
    required this.foreground,
    required this.accent,
    required this.surface,
    required this.muscles,
    required this.equipment,
    required this.mirrored,
    required this.goblet,
    required this.thumbnail,
  });
  final String movement, muscles, equipment;
  final int? frame;
  final Color foreground, accent, surface;
  final bool mirrored, goblet, thumbnail;

  @override
  void paint(Canvas canvas, Size size) {
    final pair = ExercisePoses.poses[movement]!;
    final paired = frame == null && !thumbnail;
    final width = paired ? 240.0 : 120.0;
    final scale = math.min(size.width / width, size.height / 124);
    canvas.save();
    canvas.translate((size.width - width * scale) / 2, (size.height - 124 * scale) / 2);
    canvas.scale(scale);
    if (paired) {
      _figure(canvas, pair.$1);
      canvas.save();
      canvas.translate(140, 0);
      _figure(canvas, pair.$2);
      canvas.restore();
      _directionArrow(canvas, const Offset(120, 60));
    } else {
      _figure(canvas, frame == 0 ? pair.$1 : pair.$2);
      if (!thumbnail) {
        _directionArrow(canvas, const Offset(108, 60));
      }
    }
    canvas.restore();
  }

  void _directionArrow(Canvas canvas, Offset center) {
    final delta = ExercisePoses.motionDelta(movement);
    final distance = delta.distance;
    if (distance < 1) {
      // Isometric (plank, Kegel): a two-ended horizontal marker means hold position.
      _arrow(canvas, center - const Offset(9, 0), center + const Offset(9, 0));
      _arrow(canvas, center + const Offset(9, 0), center - const Offset(9, 0));
      return;
    }
    final direction = Offset(mirrored ? -delta.dx : delta.dx, delta.dy) / distance * 18;
    _arrow(canvas, center - direction / 2, center + direction / 2);
  }

  void _arrow(Canvas c, Offset a, Offset b) {
    final p = Paint()
      ..color = accent
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    c.drawLine(a, b, p);
    final angle = math.atan2(b.dy - a.dy, b.dx - a.dx);
    for (final turn in [-0.6, 0.6]) {
      c.drawLine(b, b - Offset(math.cos(angle + turn), math.sin(angle + turn)) * 6, p);
    }
  }

  void _figure(Canvas c, ExercisePose pose) {
    c.save();
    if (mirrored) {
      c.translate(100, 0);
      c.scale(-1, 1);
    }
    final j = [...pose.joints];
    if (goblet && movement == 'bulgarian-split-squat') {
      j[3] = j[1] + const Offset(-12, 16);
      j[4] = j[1] + const Offset(0, 6);
      j[5] = j[1] + const Offset(12, 16);
      j[6] = j[1] + const Offset(0, 6);
    }
    final base = Paint()
      ..color = foreground
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final highlight = Paint()
      ..color = accent
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    final prop = Paint()
      ..color = surface
      ..style = PaintingStyle.fill;
    final floor = Paint()
      ..color = foreground.withValues(alpha: 0.45)
      ..strokeWidth = 1.5;
    final mat =
        equipment.contains('mat') ||
        {'plank', 'push-ups-timed', 'feet-elevated-push-ups', 'crunches', 'leg-raises', 'glute-bridge', 'mountain-climber', 'floor-press'}.contains(movement);
    if (mat) {
      c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(3, 112, 94, 5), const Radius.circular(2)), prop);
      c.drawLine(const Offset(3, 117), const Offset(97, 117), floor);
    } else {
      c.drawLine(const Offset(6, 113), const Offset(94, 113), floor);
    }
    if (movement == 'bulgarian-split-squat' || movement == 'feet-elevated-push-ups' || movement == 'one-arm-row') {
      final x = movement == 'one-arm-row' ? 14.0 : 78.0;
      final supportWidth = movement == 'one-arm-row' ? 75.0 : 21.0;
      final y = movement == 'feet-elevated-push-ups'
          ? 68.0
          : movement == 'one-arm-row'
          ? 90.0
          : 84.0;
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, supportWidth, 5), const Radius.circular(2)), prop);
      c.drawLine(Offset(x + 3, y + 5), Offset(x + 3, 111), floor);
      c.drawLine(Offset(x + supportWidth - 3, y + 5), Offset(x + supportWidth - 3, 111), floor);
    }
    bool has(List<String> values) => values.any(muscles.contains);
    void bone(int a, int b, bool active) {
      c.drawLine(j[a], j[b], base);
      if (active) c.drawLine(Offset.lerp(j[a], j[b], 0.18)!, Offset.lerp(j[a], j[b], 0.78)!, highlight);
    }

    bone(1, 2, has(['core', 'pelvic floor', 'abs', 'chest', 'back', 'hip flexors', 'cardio']));
    for (final arm in [(3, 4), (5, 6)]) {
      bone(1, arm.$1, has(['shoulders', 'biceps', 'triceps', 'chest', 'back']));
      bone(arm.$1, arm.$2, false);
    }
    for (final leg in [(7, 8), (9, 10)]) {
      bone(2, leg.$1, has(['quads', 'glutes', 'hamstrings', 'cardio']));
      bone(leg.$1, leg.$2, has(['calves', 'cardio']));
      c.drawLine(j[leg.$2], j[leg.$2] + Offset(5, movement == 'calf-raise' && j[leg.$2].dy < 110 ? 6 : 0), base);
    }
    c.drawLine(j[0], j[1], base);
    c.drawCircle(j[0], 7, Paint()..color = foreground);
    // A nose indicates facing and makes mirrored sides visible.
    c.drawCircle(j[0] + const Offset(7, 1), 2, Paint()..color = foreground);
    if (equipment.contains('dumbbell')) {
      void dumbbell(Offset at) {
        c.save();
        c.translate(at.dx, at.dy);
        if (movement == 'hammer-curl') c.rotate(math.pi / 2);
        at = Offset.zero;
        final p = Paint()
          ..color = foreground
          ..strokeWidth = 2.5;
        c.drawLine(at - const Offset(6, 0), at + const Offset(6, 0), p);
        for (final dx in [-7.0, 4.0]) {
          c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(at.dx + dx, at.dy - 5, 3, 10), const Radius.circular(1)), Paint()..color = foreground);
        }
        c.restore();
      }

      if (movement == 'glute-bridge') {
        dumbbell(j[2]);
      } else if (goblet || movement == 'goblet-squat' || movement == 'overhead-triceps-extension') {
        dumbbell((j[4] + j[6]) / 2);
      } else if (movement == 'one-arm-row' || movement == 'single-arm-press' || movement == 'single-leg-rdl' || movement == 'calf-raise') {
        dumbbell(j[4]);
      } else {
        dumbbell(j[4]);
        dumbbell(j[6]);
      }
    }
    c.restore();
  }

  @override
  bool shouldRepaint(covariant ExerciseFigurePainter old) =>
      movement != old.movement ||
      frame != old.frame ||
      foreground != old.foreground ||
      accent != old.accent ||
      surface != old.surface ||
      muscles != old.muscles ||
      equipment != old.equipment ||
      mirrored != old.mirrored ||
      goblet != old.goblet ||
      thumbnail != old.thumbnail;
}
