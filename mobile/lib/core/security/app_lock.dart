import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../providers.dart';
import '../theme/tokens.dart';
import '../widgets/widgets.dart';

final class LockState {
  const LockState({this.ready = false, this.pinEnabled = false, this.biometricEnabled = false, this.locked = false, this.autoLockMinutes = AppConfig.defaultAutoLockMinutes});

  /// False until it is known whether a PIN is set; nothing personal may be shown before that.
  final bool ready;
  final bool pinEnabled;
  final bool biometricEnabled;
  final bool locked;
  final int autoLockMinutes;

  LockState copyWith({bool? pinEnabled, bool? biometricEnabled, bool? locked, int? autoLockMinutes}) => LockState(
        ready: ready,
        pinEnabled: pinEnabled ?? this.pinEnabled,
        biometricEnabled: biometricEnabled ?? this.biometricEnabled,
        locked: locked ?? this.locked,
        autoLockMinutes: autoLockMinutes ?? this.autoLockMinutes,
      );
}

/// PIN / biometric application lock with automatic locking after time in the background.
class AppLockNotifier extends Notifier<LockState> {
  static const _bioKey = 'lock.biometric';
  static const _autoKey = 'lock.autoMinutes';
  DateTime? _backgroundedAt;
  int _failedAttempts = 0;
  DateTime? _cooldownUntil;

  @override
  LockState build() {
    // Erasing the device removes the PIN; reload so the lock never asks for one that no longer exists.
    ref.listen(sessionProvider.select((s) => s.mode), (_, mode) {
      if (mode == SessionMode.signedOut) unawaited(_load());
    });
    unawaited(_load());
    return const LockState();
  }

  Future<void> _load() async {
    final db = ref.read(databaseProvider);
    final hasPin = await ref.read(pinStoreProvider).hasPin();
    final (failed, until) = await ref.read(pinStoreProvider).failures();
    _failedAttempts = failed;
    // Never longer than the cool-down itself, should the device clock have been set back.
    final latest = DateTime.now().add(_cooldownFor(failed));
    _cooldownUntil = until != null && until.isAfter(latest) ? latest : until;
    state = LockState(
      ready: true,
      pinEnabled: hasPin,
      biometricEnabled: hasPin && await db.getValue(_bioKey) == 'true',
      autoLockMinutes: int.tryParse(await db.getValue(_autoKey) ?? '') ?? AppConfig.defaultAutoLockMinutes,
      locked: hasPin, // cold start always locks when a PIN exists
    );
  }

  void onBackground() => _backgroundedAt = DateTime.now();

  void onForeground() {
    final since = _backgroundedAt;
    _backgroundedAt = null;
    if (state.pinEnabled && since != null && DateTime.now().difference(since).inMinutes >= state.autoLockMinutes) {
      state = state.copyWith(locked: true);
    }
  }

  void lockNow() {
    if (state.pinEnabled) state = state.copyWith(locked: true);
  }

  Duration? get cooldown {
    final until = _cooldownUntil;
    if (until == null || DateTime.now().isAfter(until)) return null;
    return until.difference(DateTime.now());
  }

  static Duration _cooldownFor(int failed) => Duration(seconds: failed < 5 ? 0 : 30 * (failed - 4));

  /// Verifies the PIN; repeated failures impose an increasing cool-down.
  Future<bool> unlockWithPin(String pin) async {
    if (cooldown != null) return false;
    final ok = await ref.read(pinStoreProvider).verify(pin);
    if (ok) {
      _failedAttempts = 0;
      _cooldownUntil = null;
      await ref.read(pinStoreProvider).saveFailures(0, null);
      state = state.copyWith(locked: false);
    } else {
      _failedAttempts++;
      if (_failedAttempts >= 5) _cooldownUntil = DateTime.now().add(_cooldownFor(_failedAttempts));
      await ref.read(pinStoreProvider).saveFailures(_failedAttempts, _cooldownUntil);
    }
    return ok;
  }

  Future<bool> unlockWithBiometrics() async {
    if (!state.biometricEnabled) return false;
    try {
      final ok = await LocalAuthentication().authenticate(localizedReason: 'Unlock Core360', biometricOnly: true);
      if (ok) state = state.copyWith(locked: false);
      return ok;
    } on Exception {
      return false;
    }
  }

  Future<void> setPin(String pin) async {
    await ref.read(pinStoreProvider).setPin(pin);
    _failedAttempts = 0;
    _cooldownUntil = null;
    state = state.copyWith(pinEnabled: true, locked: false);
  }

  Future<void> disable() async {
    await ref.read(pinStoreProvider).clear();
    await ref.read(databaseProvider).setValue(_bioKey, 'false');
    state = state.copyWith(pinEnabled: false, biometricEnabled: false, locked: false);
  }

  Future<bool> setBiometric(bool enabled) async {
    if (enabled) {
      final auth = LocalAuthentication();
      if (!await auth.isDeviceSupported() || !await auth.canCheckBiometrics) return false;
      if (!await auth.authenticate(localizedReason: 'Enable biometric unlock', biometricOnly: true)) return false;
    }
    await ref.read(databaseProvider).setValue(_bioKey, '$enabled');
    state = state.copyWith(biometricEnabled: enabled);
    return true;
  }

  Future<void> setAutoLock(int minutes) async {
    await ref.read(databaseProvider).setValue(_autoKey, '$minutes');
    state = state.copyWith(autoLockMinutes: minutes);
  }
}

final appLockProvider = NotifierProvider<AppLockNotifier, LockState>(AppLockNotifier.new);

/// Full-screen PIN pad. In [setup] mode it asks for a new PIN twice.
class PinPad extends StatefulWidget {
  const PinPad({super.key, required this.title, required this.onComplete, this.subtitle, this.onBiometric, this.length = 4});

  final String title;
  final String? subtitle;
  final int length;
  final Future<bool> Function(String pin) onComplete;
  final VoidCallback? onBiometric;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _pin = '';
  bool _error = false;

  Future<void> _press(String digit) async {
    if (_pin.length >= widget.length) return;
    setState(() {
      _pin += digit;
      _error = false;
    });
    if (_pin.length == widget.length) {
      final ok = await widget.onComplete(_pin);
      if (!mounted) return;
      setState(() {
        _error = !ok;
        _pin = '';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget key(String label, {VoidCallback? onTap, IconData? icon, String? semantic}) => Padding(
          padding: const EdgeInsets.all(6),
          child: Semantics(
            button: true,
            label: semantic ?? label,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap ?? () => _press(label),
              child: SizedBox(width: 72, height: 72, child: Center(child: icon != null ? Icon(icon) : Text(label, style: Theme.of(context).textTheme.headlineSmall))),
            ),
          ),
        );

    return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Icon(Icons.lock_outline_rounded, size: 40, color: scheme.primary),
      const SizedBox(height: Spacing.lg),
      Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
      if (widget.subtitle != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(widget.subtitle!, style: Theme.of(context).textTheme.bodySmall)),
      const SizedBox(height: Spacing.xl),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < widget.length; i++)
          AnimatedContainer(
            duration: Motion.fast,
            margin: const EdgeInsets.symmetric(horizontal: 8),
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _error ? AppColors.danger : i < _pin.length ? scheme.primary : Colors.transparent,
              border: Border.all(color: _error ? AppColors.danger : scheme.primary, width: 1.5),
            ),
          ),
      ]),
      SizedBox(height: 28, child: _error ? const Center(child: Text('Incorrect PIN', style: TextStyle(color: AppColors.danger))) : null),
      for (final row in const [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9']]) Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (final d in row) key(d)]),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        widget.onBiometric == null ? const SizedBox(width: 84) : key('', icon: Icons.fingerprint_rounded, onTap: widget.onBiometric, semantic: 'Use biometrics'),
        key('0'),
        key('', icon: Icons.backspace_outlined, semantic: 'Delete', onTap: () => setState(() => _pin = _pin.isEmpty ? '' : _pin.substring(0, _pin.length - 1))),
      ]),
    ]);
  }
}

class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(appLockProvider.notifier).unlockWithBiometrics());
  }

  @override
  Widget build(BuildContext context) {
    final lock = ref.watch(appLockProvider);
    final notifier = ref.read(appLockProvider.notifier);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: PinPad(
            title: 'Enter your PIN',
            subtitle: 'Core360 is locked',
            onBiometric: lock.biometricEnabled ? notifier.unlockWithBiometrics : null,
            onComplete: (pin) async {
              final ok = await notifier.unlockWithPin(pin);
              final wait = notifier.cooldown;
              if (!ok && wait != null && context.mounted) showSnack(context, 'Too many attempts. Try again in ${wait.inSeconds}s.', error: true);
              return ok;
            },
          ),
        ),
      ),
    );
  }
}

/// Two-step PIN creation used from Settings.
class SetPinScreen extends ConsumerStatefulWidget {
  const SetPinScreen({super.key});

  @override
  ConsumerState<SetPinScreen> createState() => _SetPinScreenState();
}

class _SetPinScreenState extends ConsumerState<SetPinScreen> {
  String? _first;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Set app PIN')),
        body: Center(
          child: PinPad(
            key: ValueKey(_first == null),
            title: _first == null ? 'Choose a 4-digit PIN' : 'Confirm your PIN',
            onComplete: (pin) async {
              if (_first == null) {
                setState(() => _first = pin);
                return true;
              }
              if (pin != _first) {
                setState(() => _first = null);
                if (context.mounted) showSnack(context, 'PINs did not match. Try again.', error: true);
                return false;
              }
              await ref.read(appLockProvider.notifier).setPin(pin);
              if (context.mounted) Navigator.of(context).pop();
              return true;
            },
          ),
        ),
      );
}
