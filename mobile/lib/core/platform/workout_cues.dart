import 'dart:convert';

import 'package:flutter/services.dart';

import '../db/app_database.dart';

/// Player cue settings (each can be turned off), kept on this device.
final class CueSettings {
  const CueSettings({this.beeps = true, this.voice = true, this.vibration = true});

  static const key = 'workout.cues';

  final bool beeps;
  final bool voice;
  final bool vibration;

  CueSettings copyWith({bool? beeps, bool? voice, bool? vibration}) => CueSettings(beeps: beeps ?? this.beeps, voice: voice ?? this.voice, vibration: vibration ?? this.vibration);

  Map<String, dynamic> toJson() => {'beeps': beeps, 'voice': voice, 'vibration': vibration};

  static Future<CueSettings> load(AppDatabase db) async {
    final raw = await db.getValue(key);
    if (raw == null) return const CueSettings();
    final j = jsonDecode(raw) as Map<String, dynamic>;
    return CueSettings(beeps: j['beeps'] != false, voice: j['voice'] != false, vibration: j['vibration'] != false);
  }

  Future<void> save(AppDatabase db) => db.setValue(key, jsonEncode(toJson()));
}

/// On-device text-to-speech, 3-2-1 beeps, vibration and keep-screen-on (Android channel `core360/workout`). Nothing leaves the device;
/// on platforms without the channel (tests, iOS for now) every call is a silent no-op.
class WorkoutCues {
  WorkoutCues([this.settings = const CueSettings()]);

  static const _channel = MethodChannel('core360/workout');

  CueSettings settings;

  /// Calls made (for tests and debugging).
  final List<String> log = [];

  Future<void> _call(String method, [Map<String, Object?>? args]) async {
    log.add(args == null ? method : '$method ${args.values.join(' ')}');
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // Not available on this platform.
    } on PlatformException {
      // Engine busy or unavailable – the screen still shows everything.
    }
  }

  Future<void> speak(String text) async {
    if (settings.voice) await _call('speak', {'text': text});
  }

  Future<void> beep(int remainingSeconds) async {
    if (settings.beeps) await _call('beep', {'remaining': remainingSeconds});
  }

  Future<void> vibrate(String kind) async {
    if (settings.vibration) await _call('vibrate', {'kind': kind});
  }

  Future<void> keepScreenOn(bool on) => _call('keepScreenOn', {'on': on});

  Future<void> stop() => _call('stop');
}
