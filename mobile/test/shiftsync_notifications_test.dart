import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'dart:convert';

import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/notifications/notification_service.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _AndroidFake extends AndroidFlutterLocalNotificationsPlugin {
  @override
  Future<bool> initialize({
    required AndroidInitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('platform fake: permission denial is safe and replanning replaces pending cab alerts', () async {
    AppTime.init();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    final originalPlatform = FlutterLocalNotificationsPlatform.instance;
    FlutterLocalNotificationsPlatform.instance = _AndroidFake();
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    final scheduled = <int, Map<dynamic, dynamic>>{};
    var permissionAsked = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'initialize') return true;
          if (call.method == 'requestNotificationsPermission') {
            permissionAsked = true;
            return false;
          }
          if (call.method == 'getNotificationAppLaunchDetails') return null;
          if (call.method.startsWith('cancelAll')) scheduled.clear();
          if (call.method == 'zonedSchedule') {
            final args = call.arguments as Map;
            scheduled[args['id'] as int] = args;
          }
          return null;
        });
    final db = AppDatabase(NativeDatabase.memory());
    final store = LocalStore(db);
    final service = NotificationService(db, store);
    addTearDown(() async {
      service.dispose();
      await db.close();
      debugDefaultTargetPlatformOverride = null;
      FlutterLocalNotificationsPlatform.instance = originalPlatform;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });
    final pickup = AppTime.nowUtc().add(const Duration(hours: 3));
    final shift = await store.save(EntityType.workShift, {
      'status': 'scheduled',
      'cabPickupUtc': pickup.toIso8601String(),
      'startUtc': pickup.add(const Duration(hours: 2)).toIso8601String(),
      'endUtc': pickup.add(const Duration(hours: 10)).toIso8601String(),
    }, runHooks: false);
    await service.start();
    expect(permissionAsked, isTrue);
    List<Map<dynamic, dynamic>> cab() => scheduled.values
        .where((n) => jsonDecode(n['payload'] as String)['category'] == 'cab')
        .toList();
    expect(cab(), hasLength(1));
    final id = cab().single['id'];
    await store.save(EntityType.workShift, {
      ...shift,
      'cabPickupUtc': pickup.add(const Duration(minutes: 15)).toIso8601String(),
    }, runHooks: false);
    await Future.wait([service.replan(), service.replan()]);
    expect(cab(), hasLength(1));
    expect(cab().single['id'], id);
    await store.save(EntityType.workShift, {
      ...shift,
      'cabCancelled': true,
    }, runHooks: false);
    await service.replan();
    expect(cab(), isEmpty);
  });
}
