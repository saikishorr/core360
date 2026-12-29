/// Original instructional text and movement aliases shared by the seed and UI.
abstract final class ExerciseGuidance {
  static String baseKey(String key) {
    var k = key.replaceFirst('exercise:', '');
    if (k.startsWith('bodyweight-')) k = k.substring(11);
    if (k.endsWith('-harder')) k = k.substring(0, k.length - 7);
    return aliases[k] ?? k;
  }

  static const aliases = {
    'bulgarian-split-squat-goblet': 'bulgarian-split-squat',
    'floor-press-1-5': 'floor-press',
    'push-ups-slow': 'push-ups-timed',
    'slow-eccentric-curl': 'biceps-curl',
    'kegel-quick': 'kegel-hold',
    'kegel-long-hold': 'kegel-hold',
    'kegel-bridge': 'glute-bridge',
    'wide-push-ups': 'push-ups-timed',
    'close-grip-push-ups': 'push-ups-timed',
    'timed-feet-elevated-push-ups': 'feet-elevated-push-ups',
    'timed-floor-press': 'floor-press',
    'squeeze-press': 'floor-press',
    'timed-bent-over-row': 'bent-over-row',
    'wide-elbow-row': 'bent-over-row',
    'timed-one-arm-row': 'one-arm-row',
    'timed-rdl': 'rdl',
    'timed-goblet-squat': 'goblet-squat',
    'timed-reverse-lunge': 'reverse-lunge',
    'timed-glute-bridge': 'glute-bridge',
    'timed-calf-raise': 'calf-raise',
    'timed-overhead-press': 'overhead-press',
    'timed-lateral-raise': 'lateral-raise',
    'timed-triceps-extension': 'overhead-triceps-extension',
    'timed-biceps-curl': 'biceps-curl',
    'timed-hammer-curl': 'hammer-curl',
  };

  static const mistakes = <String, String>{
    'high-stepping': 'Leaning back to lift the knee; landing heavily.',
    'jumping-jacks': 'Locking the knees on landing; shrugging the shoulders.',
    'mountain-climber': 'Letting the hips bounce; moving hands ahead of shoulders.',
    'squats': 'Letting knees collapse inward; lifting heels off the floor.',
    'push-ups-timed': 'Sagging at the hips; flaring elbows straight out.',
    'crunches': 'Pulling on the neck; using momentum to sit all the way up.',
    'leg-raises': 'Arching the lower back; lowering farther than you can control.',
    'goblet-squat': 'Holding the weight away from the chest; collapsing knees inward.',
    'bulgarian-split-squat': 'Pushing mainly through the rear foot; letting the front knee collapse inward.',
    'floor-press': 'Bouncing upper arms off the floor; bending wrists backward.',
    'one-arm-row': 'Twisting the torso; jerking the weight with a shrug.',
    'rdl': 'Rounding the back; turning the hinge into a deep squat.',
    'single-leg-rdl': 'Opening the hips sideways; rounding the back to reach lower.',
    'overhead-press': 'Arching the lower back; pressing the weights too far forward.',
    'single-arm-press': 'Leaning sideways; flaring the ribs to finish the press.',
    'hammer-curl': 'Swinging the weights; bending wrists instead of keeping a neutral grip.',
    'biceps-curl': 'Swinging the torso; letting elbows drift forward.',
    'plank': 'Sagging or lifting the hips; holding your breath.',
    'reverse-lunge': 'Taking too short a step back; letting the front knee collapse inward.',
    'feet-elevated-push-ups': 'Using unstable foot support; letting the lower back sag.',
    'bent-over-row': 'Rounding the back; swinging the weights with the torso.',
    'glute-bridge': 'Overarching the back at the top; pushing through the toes.',
    'lateral-raise': 'Shrugging the shoulders; swinging weights above shoulder height.',
    'overhead-triceps-extension': 'Flaring elbows wide; arching the lower back.',
    'kegel-hold': 'Holding your breath; tightening the stomach, thighs or buttocks instead; not relaxing fully.',
    'superman': 'Jerking up with momentum; bending the neck back to look ahead.',
    'calf-raise': 'Bouncing through the movement; rolling ankles outward.',
  };
}
