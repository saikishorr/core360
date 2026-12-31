import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/local_store.dart';
import '../domain/signals_model.dart';
import '../domain/snapshot.dart';
import '../entities/entity_types.dart';
import '../providers.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';

/// User choices for the Passive Signals module. Everything is off by default; with everything off the app behaves
/// exactly as before (no permissions requested, no background job).
final class SignalSettings {
  const SignalSettings({
    this.usage = false,
    this.steps = false,
    this.location = false,
    this.payments = false,
    this.interruptions = false,
    this.syncToServer = false,
    this.distractionApps = const {},
    this.studyApps = const {},
    this.doomscrollMinutes = 30,
    this.paymentApps = defaultPaymentApps,
    this.askAfterPayment = true,
  });

  final bool usage;
  final bool steps;
  final bool location;
  final bool payments;
  final bool interruptions;

  /// Sync signal aggregates and payment drafts to the server (device only by default).
  final bool syncToServer;
  final Set<String> distractionApps;
  final Set<String> studyApps;
  final int doomscrollMinutes;
  final Set<String> paymentApps;
  final bool askAfterPayment;

  bool get anyEnabled => usage || steps || location || payments || interruptions;

  /// Common payment, bank, UPI and food-delivery apps in India (editable allow-list).
  static const defaultPaymentApps = {
    'com.google.android.apps.nbu.paisa.user', // Google Pay
    'com.phonepe.app',
    'net.one97.paytm',
    'in.org.npci.upiapp', // BHIM
    'in.amazon.mShop.android.shopping',
    'com.sbi.lotusintouch', // YONO SBI
    'com.csam.icici.bank.imobile',
    'com.snapwork.hdfc',
    'com.axis.mobile',
    'com.msf.kbank.mobile', // Kotak
    'in.swiggy.android',
    'com.application.zomato',
    'com.dreamplug.androidapp', // CRED
  };

  Json toJson() => {
        'usage': usage,
        'steps': steps,
        'location': location,
        'payments': payments,
        'interruptions': interruptions,
        'syncToServer': syncToServer,
        'distractionApps': distractionApps.toList(),
        'studyApps': studyApps.toList(),
        'doomscrollMinutes': doomscrollMinutes,
        'paymentApps': paymentApps.toList(),
        'askAfterPayment': askAfterPayment,
      };

  factory SignalSettings.fromJson(Json j) {
    Set<String> set(String k, Set<String> fallback) => j[k] is List ? (j[k] as List).cast<String>().toSet() : fallback;
    return SignalSettings(
      usage: j['usage'] == true,
      steps: j['steps'] == true,
      location: j['location'] == true,
      payments: j['payments'] == true,
      interruptions: j['interruptions'] == true,
      syncToServer: j['syncToServer'] == true,
      distractionApps: set('distractionApps', const {}),
      studyApps: set('studyApps', const {}),
      doomscrollMinutes: (j['doomscrollMinutes'] as int?) ?? 30,
      paymentApps: set('paymentApps', defaultPaymentApps),
      askAfterPayment: j['askAfterPayment'] != false,
    );
  }

  SignalSettings copyWith({
    bool? usage,
    bool? steps,
    bool? location,
    bool? payments,
    bool? interruptions,
    bool? syncToServer,
    Set<String>? distractionApps,
    Set<String>? studyApps,
    int? doomscrollMinutes,
    Set<String>? paymentApps,
    bool? askAfterPayment,
  }) =>
      SignalSettings(
        usage: usage ?? this.usage,
        steps: steps ?? this.steps,
        location: location ?? this.location,
        payments: payments ?? this.payments,
        interruptions: interruptions ?? this.interruptions,
        syncToServer: syncToServer ?? this.syncToServer,
        distractionApps: distractionApps ?? this.distractionApps,
        studyApps: studyApps ?? this.studyApps,
        doomscrollMinutes: doomscrollMinutes ?? this.doomscrollMinutes,
        paymentApps: paymentApps ?? this.paymentApps,
        askAfterPayment: askAfterPayment ?? this.askAfterPayment,
      );
}

final class SignalsState {
  const SignalsState({this.supported = false, this.settings = const SignalSettings(), this.status = const {}, this.lastImport});

  /// Android only.
  final bool supported;
  final SignalSettings settings;

  /// Permission state from the OS (usageAccess, activityRecognition, fineLocation, backgroundLocation, notificationAccess…).
  final Map<String, Object?> status;
  final DateTime? lastImport;

  bool can(String key) => status[key] == true;

  /// Supplied by the Android distribution source set, independent of Dart defines.
  bool get notificationCaptureAvailable => status['notificationCapture'] != false;

  SignalsState copyWith({SignalSettings? settings, Map<String, Object?>? status, DateTime? lastImport}) =>
      SignalsState(supported: supported, settings: settings ?? this.settings, status: status ?? this.status, lastImport: lastImport ?? this.lastImport);
}

/// Bridges the Kotlin Signals module (`core360/signals`). Only aggregates and parsed, user-confirmable fields arrive here.
class SignalsNotifier extends Notifier<SignalsState> {
  static const channel = MethodChannel('core360/signals');
  static const settingsKey = 'signals.settings';

  /// Extra import steps registered by later features (e.g. payment drafts). Run after daily aggregates are imported.
  static final importHooks = <Future<void> Function(Ref ref)>[];

  @override
  SignalsState build() {
    unawaited(_load());
    return SignalsState(supported: Platform.isAndroid);
  }

  Future<void> _load() async {
    final raw = await ref.read(databaseProvider).getValue(settingsKey);
    final settings = raw == null ? const SignalSettings() : SignalSettings.fromJson(jsonDecodeSafe(raw));
    state = state.copyWith(settings: settings);
    await _applySyncChoice(settings);
    await refreshStatus();
  }

  Future<void> _applySyncChoice(SignalSettings s) async {
    final store = ref.read(localStoreProvider);
    for (final t in LocalStore.defaultDeviceOnly.difference(LocalStore.neverSynced)) {
      await store.setDeviceOnly(t, !s.syncToServer);
    }
  }

  Future<T?> _call<T>(String method, [Object? args]) async {
    if (!state.supported) return null;
    try {
      return await channel.invokeMethod<T>(method, args);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<void> refreshStatus() async {
    final s = await _call<Map<Object?, Object?>>('status');
    if (s != null) state = state.copyWith(status: s.map((k, v) => MapEntry('$k', v)));
  }

  Future<void> update(SignalSettings settings) async {
    final before = state.settings;
    await ref.read(databaseProvider).setValue(settingsKey, jsonEncode(settings.toJson()));
    state = state.copyWith(settings: settings);
    if (before.syncToServer != settings.syncToServer) await _applySyncChoice(settings);
    await _call<bool>('configure', {...settings.toJson(), 'zone': AppTime.zoneName});
    await refreshStatus();
  }

  Future<bool> requestPermission(String name) async {
    final ok = await _call<bool>('requestPermission', {'name': name}) ?? false;
    await refreshStatus();
    return ok;
  }

  Future<void> openUsageAccessSettings() => _call<bool>('openUsageAccessSettings');

  Future<void> openNotificationAccessSettings() => _call<bool>('openNotificationAccessSettings');

  Future<void> openAppSettings() => _call<bool>('openAppSettings');

  Future<bool> setWorkplaceHere() async {
    final ok = await _call<bool>('setWorkplaceHere') ?? false;
    await refreshStatus();
    return ok;
  }

  Future<void> clearWorkplace() async {
    await _call<bool>('clearWorkplace');
    await refreshStatus();
  }

  Future<List<(String, String)>> launcherApps() async {
    final list = await _call<List<Object?>>('listApps') ?? const [];
    return [for (final a in list.cast<Map<Object?, Object?>>()) (a['package'] as String, a['label'] as String)];
  }

  /// Unlocks inside a confirmed sleep period (sleep disruptions); null when usage access is off.
  Future<int?> countUnlocks(DateTime startUtc, DateTime endUtc) async {
    if (!state.settings.usage) return null;
    return _call<int>('countUnlocks', {'start': startUtc.millisecondsSinceEpoch, 'end': endUtc.millisecondsSinceEpoch});
  }

  /// Pushes the plan, lets Kotlin fold in new events, then imports the daily aggregates. Called when the app opens.
  Future<void> refreshAndImport() async {
    if (!state.supported || !state.settings.anyEnabled) return;
    final store = ref.read(localStoreProvider);
    final snapshot = DataSnapshot({
      EntityType.calendarEvent: await store.all(EntityType.calendarEvent),
      EntityType.workShift: await store.all(EntityType.workShift),
    });
    await _call<bool>('configure', {...state.settings.toJson(), 'zone': AppTime.zoneName});
    await _call<bool>('setPlan', SignalModel.plan(snapshot, AppTime.today()));
    await _call<bool>('refresh');
    final days = await _call<List<Object?>>('getDays') ?? const [];
    for (final m in days.cast<Map<Object?, Object?>>()) {
      final id = SignalModel.dayId(m['date'] as String);
      final existing = await store.get(EntityType.signalDay, id);
      final next = SignalModel.record(m, existing: existing);
      if (SignalModel.changed(existing, next)) await store.save(EntityType.signalDay, next);
    }
    for (final hook in importHooks) {
      await hook(ref);
    }
    state = state.copyWith(lastImport: DateTime.now());
    await refreshStatus();
  }

  /// Deletes every signal aggregate on this device (and the server copies, if they were synced) and the Kotlin state.
  Future<void> deleteAll() async {
    await _call<bool>('deleteAll');
    final store = ref.read(localStoreProvider);
    for (final d in await store.all(EntityType.signalDay)) {
      await store.remove(EntityType.signalDay, d.id);
    }
  }
}

final signalsProvider = NotifierProvider<SignalsNotifier, SignalsState>(SignalsNotifier.new);
