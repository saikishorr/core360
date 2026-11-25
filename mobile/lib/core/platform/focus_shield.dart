import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';

/// State of the on-device content filter (Android VpnService, see FocusShieldVpnService.kt).
final class ShieldState {
  const ShieldState({this.supported = false, this.active = false, this.blockSocial = true, this.customDomains = '', this.offRequestedAt});

  final bool supported;
  final bool active;
  final bool blockSocial;
  final String customDomains;

  /// When the user asked to turn the shield off. Turning off is only allowed after [coolingOff].
  final DateTime? offRequestedAt;

  static const coolingOff = Duration(minutes: 15);
  static const requestValidFor = Duration(hours: 2);

  /// Time left before the shield may be switched off, or null when no request is pending/valid.
  Duration? waitLeft(DateTime now) {
    final at = offRequestedAt;
    if (at == null || now.difference(at) > requestValidFor) return null;
    final left = coolingOff - now.difference(at);
    return left.isNegative ? Duration.zero : left;
  }

  ShieldState copyWith({bool? active, bool? blockSocial, String? customDomains, DateTime? offRequestedAt, bool clearRequest = false}) => ShieldState(
        supported: supported,
        active: active ?? this.active,
        blockSocial: blockSocial ?? this.blockSocial,
        customDomains: customDomains ?? this.customDomains,
        offRequestedAt: clearRequest ? null : offRequestedAt ?? this.offRequestedAt,
      );
}

class FocusShieldNotifier extends Notifier<ShieldState> {
  static const _channel = MethodChannel('core360/focus_shield');
  static const _offKey = 'shield.offRequestedAt';

  @override
  ShieldState build() {
    if (!Platform.isAndroid) return const ShieldState();
    unawaited(refresh());
    return const ShieldState(supported: true);
  }

  Future<void> refresh() async {
    if (!state.supported) return;
    try {
      final s = (await _channel.invokeMapMethod<String, Object?>('status')) ?? const {};
      final off = await ref.read(databaseProvider).getValue(_offKey);
      state = ShieldState(
        supported: true,
        active: s['active'] == true,
        blockSocial: s['blockSocial'] != false,
        customDomains: s['customDomains'] as String? ?? '',
        offRequestedAt: off == null || off.isEmpty ? null : DateTime.tryParse(off),
      );
    } on PlatformException {
      // Keep the last known state.
    } on MissingPluginException {
      state = const ShieldState();
    }
  }

  /// Starts (or restarts with new settings). Returns false when the user declined the VPN permission.
  Future<bool> start({bool? blockSocial, String? customDomains}) async {
    final ok = await _channel.invokeMethod<bool>('start', {
          'blockSocial': blockSocial ?? state.blockSocial,
          'customDomains': customDomains ?? state.customDomains,
        }) ??
        false;
    await ref.read(databaseProvider).setValue(_offKey, '');
    state = state.copyWith(active: ok || state.active, blockSocial: blockSocial, customDomains: customDomains, clearRequest: true);
    unawaited(Future<void>.delayed(const Duration(seconds: 1), refresh));
    return ok;
  }

  /// Changes settings while the shield is off (they are applied on the next start).
  void configure({bool? blockSocial, String? customDomains}) => state = state.copyWith(blockSocial: blockSocial, customDomains: customDomains);

  /// First step of turning off: starts the cooling-off timer.
  Future<void> requestOff() async {
    final now = DateTime.now();
    await ref.read(databaseProvider).setValue(_offKey, now.toIso8601String());
    state = state.copyWith(offRequestedAt: now);
  }

  Future<void> cancelOffRequest() async {
    await ref.read(databaseProvider).setValue(_offKey, '');
    state = state.copyWith(clearRequest: true);
  }

  /// Turns the shield off; only allowed once the cooling-off period has passed.
  Future<bool> stop() async {
    if (state.waitLeft(DateTime.now()) != Duration.zero) return false;
    await _channel.invokeMethod<bool>('stop');
    await ref.read(databaseProvider).setValue(_offKey, '');
    state = state.copyWith(active: false, clearRequest: true);
    return true;
  }

  Future<void> openVpnSettings() => _channel.invokeMethod<bool>('openVpnSettings');
}

final focusShieldProvider = NotifierProvider<FocusShieldNotifier, ShieldState>(FocusShieldNotifier.new);
