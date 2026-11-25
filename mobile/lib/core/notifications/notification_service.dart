import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest_10y.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../db/app_database.dart';
import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../providers.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'notification_planner.dart';

const _channelId = 'core360_reminders';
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
    body: p['body'] as String?,
    payload: response.payload,
  );
}

/// Schedules device-local notifications from local data, so reminders fire even when offline.
/// Re-plans (debounced) whenever local records change.
class NotificationService {
  NotificationService(this._db, this._store);

  static const prefsKey = 'notify.prefs';

  final AppDatabase _db;
  final LocalStore _store;
  final _plugin = FlutterLocalNotificationsPlugin();
  StreamSubscription<void>? _sub;
  Timer? _debounce;
  bool _ready = false;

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
    const types = [
      EntityType.taskItem, EntityType.reminder, EntityType.calendarEvent, EntityType.workShift, EntityType.interview, EntityType.jobApplication,
      EntityType.subscription, EntityType.loan, EntityType.certification, EntityType.goal, EntityType.habit, EntityType.dayCloseOut,
    ];
    final data = {for (final t in types) t: await _store.all(t)};
    final planned = planNotifications(data, await prefs(), AppTime.nowUtc());

    await _plugin.cancelAllPendingNotifications();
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
