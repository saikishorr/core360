import 'package:material_ui/material_ui.dart';

/// Original joint coordinates authored for Core360; no external imagery.
/// Head, neck, hip, left elbow/wrist, right elbow/wrist, left knee/ankle,
/// right knee/ankle. Coordinates occupy a 100 x 120 drawing surface.
class ExercisePose {
  ExercisePose(List<double> xy) : joints = List.unmodifiable([for (var i = 0; i < xy.length; i += 2) Offset(xy[i], xy[i + 1])]);
  final List<Offset> joints;
}

abstract final class ExercisePoses {
  // Track the joint that explains the exercise, rather than incidental setup
  // motion (e.g. arms moving to the floor during a glute bridge).
  static const _motionJoint = {
    'high-stepping': 7,
    'jumping-jacks': 4,
    'mountain-climber': 7,
    'squats': 2,
    'goblet-squat': 2,
    'bulgarian-split-squat': 2,
    'push-ups-timed': 1,
    'feet-elevated-push-ups': 1,
    'crunches': 1,
    'leg-raises': 8,
    'floor-press': 4,
    'one-arm-row': 4,
    'rdl': 4,
    'single-leg-rdl': 4,
    'overhead-press': 4,
    'single-arm-press': 4,
    'biceps-curl': 4,
    'hammer-curl': 4,
    'plank': 2,
    'reverse-lunge': 10,
    'bent-over-row': 4,
    'glute-bridge': 2,
    'lateral-raise': 4,
    'overhead-triceps-extension': 4,
    'calf-raise': 2,
    'superman': 4,
    'kegel-hold': 2,
  };

  static Offset motionDelta(String movement) {
    final pair = poses[movement];
    final joint = _motionJoint[movement];
    return pair == null || joint == null ? Offset.zero : pair.$2.joints[joint] - pair.$1.joints[joint];
  }

  static final standing = ExercisePose([50, 18, 50, 32, 50, 67, 36, 46, 36, 65, 64, 46, 64, 65, 39, 88, 35, 110, 61, 88, 65, 110]);
  static final squat = ExercisePose([55, 40, 52, 54, 35, 80, 64, 65, 56, 49, 68, 65, 60, 49, 61, 86, 65, 110, 42, 89, 35, 110]);
  static final hinge = ExercisePose([72, 51, 61, 57, 30, 70, 66, 76, 66, 95, 54, 76, 54, 95, 43, 89, 45, 110, 25, 89, 25, 110]);
  static final plank = ExercisePose([21, 62, 32, 70, 64, 84, 28, 88, 29, 110, 38, 89, 39, 110, 79, 97, 93, 110, 76, 96, 89, 110]);
  static final pushLow = ExercisePose([19, 82, 30, 88, 64, 98, 13, 99, 29, 110, 46, 101, 39, 110, 79, 104, 93, 110, 76, 103, 89, 110]);
  static final supine = ExercisePose([16, 101, 28, 104, 58, 104, 30, 91, 25, 81, 37, 91, 32, 81, 76, 82, 92, 110, 65, 81, 80, 110]);
  static final lunge = ExercisePose([48, 36, 48, 50, 48, 80, 35, 65, 35, 83, 60, 65, 60, 83, 28, 86, 27, 110, 75, 104, 86, 81]);
  static final pressLow = ExercisePose([50, 26, 50, 40, 50, 72, 27, 49, 28, 30, 73, 49, 72, 30, 40, 91, 36, 110, 60, 91, 64, 110]);
  static final pressHigh = ExercisePose([50, 26, 50, 40, 50, 72, 30, 25, 30, 7, 70, 25, 70, 7, 40, 91, 36, 110, 60, 91, 64, 110]);
  static final poses = <String, (ExercisePose, ExercisePose)>{
    'high-stepping': (standing, ExercisePose([50, 18, 50, 32, 50, 67, 32, 40, 38, 24, 68, 47, 60, 65, 27, 65, 26, 87, 59, 88, 60, 110])),
    'jumping-jacks': (standing, ExercisePose([50, 18, 50, 32, 50, 67, 30, 23, 37, 6, 70, 23, 63, 6, 30, 88, 14, 110, 70, 88, 86, 110])),
    'mountain-climber': (plank, ExercisePose([21, 62, 32, 70, 64, 84, 28, 88, 29, 110, 38, 89, 39, 110, 45, 91, 58, 110, 76, 96, 89, 110])),
    'squats': (standing, squat),
    'goblet-squat': (ExercisePose([50, 18, 50, 32, 50, 67, 35, 47, 48, 37, 65, 47, 52, 37, 39, 88, 35, 110, 61, 88, 65, 110]), squat),
    'bulgarian-split-squat': (ExercisePose([48, 18, 48, 32, 48, 67, 35, 47, 35, 65, 60, 47, 60, 65, 30, 88, 27, 110, 74, 81, 86, 81]), lunge),
    'reverse-lunge': (standing, ExercisePose([48, 36, 48, 50, 48, 80, 35, 65, 35, 83, 60, 65, 60, 83, 28, 86, 27, 110, 75, 104, 91, 110])),
    'push-ups-timed': (plank, pushLow),
    'feet-elevated-push-ups': (
      ExercisePose([21, 54, 32, 62, 64, 64, 28, 85, 29, 110, 38, 85, 39, 110, 79, 65, 93, 66, 76, 64, 89, 66]),
      ExercisePose([19, 77, 30, 83, 64, 75, 13, 96, 29, 110, 46, 98, 39, 110, 79, 71, 93, 66, 76, 70, 89, 66]),
    ),
    'crunches': (supine, ExercisePose([25, 77, 35, 87, 58, 104, 24, 83, 29, 71, 42, 80, 34, 69, 76, 82, 92, 110, 65, 81, 80, 110])),
    'leg-raises': (
      ExercisePose([16, 101, 28, 104, 58, 104, 35, 108, 49, 109, 37, 106, 52, 107, 76, 104, 95, 104, 75, 101, 94, 101]),
      ExercisePose([16, 101, 28, 104, 58, 104, 35, 108, 49, 109, 37, 106, 52, 107, 61, 80, 64, 53, 58, 79, 61, 52]),
    ),
    'floor-press': (supine, ExercisePose([16, 101, 28, 104, 58, 104, 28, 82, 28, 59, 37, 82, 37, 59, 76, 82, 92, 110, 65, 81, 80, 110])),
    'one-arm-row': (
      ExercisePose([70, 45, 60, 52, 30, 66, 60, 69, 65, 88, 67, 65, 70, 82, 35, 88, 20, 88, 29, 89, 28, 110]),
      ExercisePose([70, 45, 60, 52, 30, 66, 37, 43, 38, 66, 67, 65, 70, 82, 35, 88, 20, 88, 29, 89, 28, 110]),
    ),
    'rdl': (standing, hinge),
    'single-leg-rdl': (standing, ExercisePose([72, 51, 61, 57, 30, 70, 66, 76, 66, 95, 54, 76, 54, 95, 43, 89, 45, 110, 15, 67, 3, 64])),
    'overhead-press': (pressLow, pressHigh),
    'single-arm-press': (
      ExercisePose([50, 26, 50, 40, 50, 72, 27, 49, 28, 30, 68, 57, 53, 67, 40, 91, 36, 110, 60, 91, 64, 110]),
      ExercisePose([50, 26, 50, 40, 50, 72, 30, 25, 30, 7, 68, 57, 53, 67, 40, 91, 36, 110, 60, 91, 64, 110]),
    ),
    'hammer-curl': (standing, ExercisePose([50, 18, 50, 32, 50, 67, 36, 48, 39, 29, 64, 48, 61, 29, 39, 88, 35, 110, 61, 88, 65, 110])),
    'biceps-curl': (standing, ExercisePose([50, 18, 50, 32, 50, 67, 36, 48, 39, 29, 64, 48, 61, 29, 39, 88, 35, 110, 61, 88, 65, 110])),
    'plank': (
      ExercisePose([21, 62, 32, 70, 64, 84, 25, 108, 40, 110, 35, 108, 49, 110, 79, 97, 93, 110, 76, 96, 89, 110]),
      ExercisePose([21, 62, 32, 70, 64, 84, 25, 108, 40, 110, 35, 108, 49, 110, 79, 97, 93, 110, 76, 96, 89, 110]),
    ),
    'bent-over-row': (hinge, ExercisePose([72, 51, 61, 57, 30, 70, 34, 46, 39, 69, 26, 49, 31, 72, 43, 89, 45, 110, 25, 89, 25, 110])),
    'glute-bridge': (supine, ExercisePose([16, 101, 28, 104, 58, 78, 35, 108, 49, 109, 37, 106, 52, 107, 76, 82, 92, 110, 65, 81, 80, 110])),
    'lateral-raise': (standing, ExercisePose([50, 18, 50, 32, 50, 67, 28, 34, 8, 34, 72, 34, 92, 34, 39, 88, 35, 110, 61, 88, 65, 110])),
    'overhead-triceps-extension': (
      ExercisePose([50, 26, 50, 40, 50, 72, 36, 13, 47, 35, 64, 13, 53, 35, 40, 91, 36, 110, 60, 91, 64, 110]),
      ExercisePose([50, 26, 50, 40, 50, 72, 36, 13, 47, 2, 64, 13, 53, 2, 40, 91, 36, 110, 60, 91, 64, 110]),
    ),
    'kegel-hold': (supine, supine),
    'superman': (
      ExercisePose([25, 102, 35, 105, 62, 107, 20, 107, 6, 109, 22, 105, 8, 107, 78, 108, 94, 109, 77, 106, 93, 107]),
      ExercisePose([24, 86, 35, 94, 62, 106, 20, 87, 6, 80, 22, 85, 8, 78, 78, 100, 94, 90, 77, 98, 93, 88]),
    ),
    'calf-raise': (standing, ExercisePose([50, 12, 50, 26, 50, 61, 36, 40, 36, 59, 64, 40, 64, 59, 39, 82, 35, 104, 61, 82, 65, 104])),
  };
}
