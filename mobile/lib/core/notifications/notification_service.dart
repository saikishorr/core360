import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest_10y.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../db/app_database.dart';
import '../db/local_store.dart';
import '../providers.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'notification_planner.dart';

const _channelId = 'core360_reminders';
const _workoutChannelId = 'core360_workout';
const _workoutOngoingId = 0x3600;
const _workoutCueBase = 0x3610;
const _maxWorkoutCues = 40;
const _snoozeAction = 'snooze_10';

NotificationDetails _details(NotifyCategory category) => NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        'Reminders',
        channelDescription: 'Tasks, shifts, bills, interviews and other reminders',
        importance: Importance.high,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
        actions: const [AndroidNotificationAction(_snoozeAction, 'Snooze 10 min')],
      ),
      iOS: const DarwinNotificationDetails(),
    );

/// Snooze handler for notification actions when the app is in the background.
@pragma('vm:entry-point')
Future<void> onBackgroundNotificationAction(NotificationResponse response) async {
  if (response.actionId != _snoozeAction || response.payload == null) return;
  tzdata.initializeTimeZones();
  await _snooze(FlutterLocalNotificationsPlugin(), response);
}

Future<void> _snooze(FlutterLocalNotificationsPlugin plugin, NotificationResponse response) async {
  final p = jsonDecodeSafe(response.payload!);
  await plugin.zonedSchedule(
    id: (response.id ?? 0) ^ 0x55,
    scheduledDate: tz.TZDateTime.now(tz.UTC).add(const Duration(minutes: 10)),
    notificationDetails: _details(NotifyCategory.parse(p['category'] as String?)),
    androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    title: p['title'] as String?,
    body: p['category'] == 'cab' ? 'Check your scheduled cab pickup time in ShiftSync.' : p['body'] as String?,
    payload: response.payload,
  );
}

/// Schedules device-local notifications from local data, so reminders fire even when offline.
/// Re-plans (debounced) whenever local records change.
class NotificationService {
  NotificationService(this._db, this._store);

  static const prefsKey = 'notify.prefs';

  /// Event key → time a price-alert notification was scheduled (see [planNotifications]).
  static const alertTimesKey = 'notify.investAlerts';

  final AppDatabase _db;
  final LocalStore _store;
  final _plugin = FlutterLocalNotificationsPlugin();
  StreamSubscription<void>? _sub;
  Timer? _debounce;
  bool _ready = false;
  Future<void>? _replanInFlight;
  bool _replanAgain = false;

  Future<void> start() async {
    try {
      _ready = await _plugin.initialize(
            settings: const InitializationSettings(
              android: AndroidInitializationSettings('@mipmap/ic_launcher'),
              iOS: DarwinInitializationSettings(),
            ),
            onDidReceiveNotificationResponse: (r) {
              if (r.actionId == _snoozeAction && r.payload != null) {
                _snooze(_plugin, r);
              } else {
                _openRoute(r.payload);
              }
            },
            onDidReceiveBackgroundNotificationResponse: onBackgroundNotificationAction,
          ) ??
          false;
      await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
      // Cold start from a notification tap (e.g. an energy prompt): open its screen.
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true) _openRoute(launch!.notificationResponse?.payload);
    } on Object {
      _ready = false; // e.g. unsupported platform in tests
    }
    if (!_ready) return;
    _sub = _db.tableUpdates(TableUpdateQuery.onTable(_db.records)).listen((_) => _scheduleReplan());
    await replan();
  }

  void _scheduleReplan() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 3), replan);
  }

  Future<NotificationPrefs> prefs() async => NotificationPrefs.fromJson(jsonDecodeSafe(await _db.getValue(prefsKey) ?? '{}'));

  Future<void> savePrefs(NotificationPrefs prefs) async {
    await _db.setValue(prefsKey, jsonEncode(prefs.toJson()));
    await replan();
  }

  Future<void> replan() async {
    if (!_ready) return;
    if (_replanInFlight != null) { _replanAgain = true; return _replanInFlight; }
    final work = () async {
      do { _replanAgain = false; await _replanOnce(); } while (_replanAgain && _ready);
    }();
    _replanInFlight = work;
    try { await work; } finally { _replanInFlight = null; }
  }

  Future<void> _replanOnce() async {
    final data = {for (final t in plannerInputTypes) t: await _store.all(t)};
    final now = AppTime.nowUtc();
    // Price alerts fire once per triggering price: remember when each was scheduled (pruned after 60 days).
    final times = <String, DateTime>{
      for (final e in jsonDecodeSafe(await _db.getValue(alertTimesKey) ?? '{}').entries)
        if (DateTime.tryParse('${e.value}') case final t? when now.difference(t).inDays < 60) e.key: t,
    };
    final planned = planNotifications(data, await prefs(), now, alertTimes: times);
    await _db.setValue(alertTimesKey, jsonEncode({for (final e in times.entries) e.key: e.value.toIso8601String()}));

    await _plugin.cancelAllPendingNotifications();
    await _scheduleWorkoutCues();
    for (final n in planned) {
      await _plugin.zonedSchedule(
        id: n.id,
        scheduledDate: tz.TZDateTime.from(n.whenUtc, tz.UTC),
        notificationDetails: _details(n.category),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: n.title,
        body: n.body,
        payload: jsonEncode({'title': n.title, 'body': n.body, 'category': n.category.name, 'route': ?n.route}),
      );
    }
  }

  // ------------------------------------------------------------------ workout player

  List<(DateTime, String, String)> _workoutCues = const [];

  static const _workoutDetails = AndroidNotificationDetails(
    _workoutChannelId,
    'Workout player',
    channelDescription: 'Current step and time left while a workout runs',
    importance: Importance.high,
    priority: Priority.high,
    category: AndroidNotificationCategory.workout,
  );

  /// Ongoing notification with the current step and a system-drawn countdown to [endsAtUtc] (exact even when the app is frozen).
  Future<void> showWorkoutOngoing(String title, String body, {DateTime? endsAtUtc}) async {
    if (!_ready) return;
    try {
      await _plugin.show(
        id: _workoutOngoingId,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _workoutChannelId,
            'Workout player',
            channelDescription: 'Current step and time left while a workout runs',
            importance: Importance.low,
            priority: Priority.low,
            ongoing: true,
            autoCancel: false,
            onlyAlertOnce: true,
            showWhen: endsAtUtc != null,
            usesChronometer: endsAtUtc != null,
            chronometerCountDown: endsAtUtc != null,
            when: endsAtUtc?.millisecondsSinceEpoch,
            category: AndroidNotificationCategory.workout,
          ),
        ),
        payload: jsonEncode({'route': '/life/fitness/player'}),
      );
    } on Object {
      // Notifications unavailable – the player keeps working.
    }
  }

  /// Background fallback: one alert per upcoming transition, so cues still arrive if Android freezes the app. Replaced on every change.
  Future<void> setWorkoutCues(List<(DateTime, String, String)> cues) async {
    _workoutCues = cues.take(_maxWorkoutCues).toList();
    if (!_ready) return;
    for (var i = 0; i < _maxWorkoutCues; i++) {
      await _plugin.cancel(id: _workoutCueBase + i);
    }
    await _scheduleWorkoutCues();
  }

  Future<void> _scheduleWorkoutCues() async {
    final now = AppTime.nowUtc();
    for (final (i, (at, title, body)) in _workoutCues.indexed) {
      if (!at.isAfter(now)) continue;
      await _plugin.zonedSchedule(
        id: _workoutCueBase + i,
        scheduledDate: tz.TZDateTime.from(at, tz.UTC),
        notificationDetails: const NotificationDetails(android: _workoutDetails),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: title,
        body: body,
        payload: jsonEncode({'route': '/life/fitness/player'}),
      );
    }
  }

  Future<void> clearWorkout() async {
    _workoutCues = const [];
    if (!_ready) return;
    await _plugin.cancel(id: _workoutOngoingId);
    for (var i = 0; i < _maxWorkoutCues; i++) {
      await _plugin.cancel(id: _workoutCueBase + i);
    }
  }

  /// Set by the app to navigate when a notification with a route is tapped.
  static void Function(String route)? onOpenRoute;

  static void _openRoute(String? payload) {
    final route = payload == null ? null : jsonDecodeSafe(payload)['route'];
    if (route is String && route.startsWith('/')) onOpenRoute?.call(route);
  }

  void dispose() {
    _debounce?.cancel();
    _sub?.cancel();
  }
}

final notificationServiceProvider = Provider<NotificationService>((ref) {
  final service = NotificationService(ref.watch(databaseProvider), ref.watch(localStoreProvider));
  ref.onDispose(service.dispose);
  return service;
});
