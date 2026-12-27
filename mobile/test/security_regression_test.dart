import 'dart:convert';
import 'dart:typed_data';

import 'package:core360/core/auth/token_storage.dart';
import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/network/api_client.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/router/app_router.dart';
import 'package:core360/core/security/app_lock.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/auth/auth_screens.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;

/// Answers by path; a missing answer is a dropped connection.
class _Server implements HttpClientAdapter {
  _Server(this.answer);

  final (int, Object?)? Function(RequestOptions request) answer;
  final paths = <String>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    paths.add(options.path);
    final a = answer(options);
    if (a == null) throw DioException.connectionError(requestOptions: options, reason: 'offline');
    return ResponseBody.fromString(jsonEncode(a.$2), a.$1, headers: {
      'content-type': ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

(int, Object?) _ok(Object? data) => (200, {'success': true, 'data': data});

Map<String, Object?> _auth(String id, {String suffix = 'new'}) => {
      'accessToken': 'access-$suffix',
      'refreshToken': 'refresh-$suffix',
      'user': {'id': id, 'displayName': id, 'timeZone': 'Asia/Kolkata'},
    };

class _LoadingLock extends AppLockNotifier {
  @override
  LockState build() => const LockState();
}

/// One regression test per app weakness fixed in the 2026-12-28 security assessment.
void main() {
  setUpAll(() => AppTime.init());
  setUp(() => FlutterSecureStorage.setMockInitialValues({'access_token': 'access-old', 'refresh_token': 'refresh-old'}));

  Future<AppDatabase> signedInDb(String userId) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.setValue('session.mode', 'signedIn');
    await db.setValue('session.user', jsonEncode({'id': userId, 'displayName': userId, 'timeZone': 'Asia/Kolkata'}));
    return db;
  }

  ProviderContainer containerFor(AppDatabase db, _Server server) {
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      apiClientProvider.overrideWith((ref) => ApiClient(
            baseUrl: 'http://fake',
            tokens: ref.watch(tokenStorageProvider),
            onSessionExpired: () => ref.read(sessionProvider.notifier).expire(),
          )..dio.httpClientAdapter = server),
    ]);
    addTearDown(container.dispose);
    return container;
  }

  Future<void> settle(ProviderContainer c, bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(done(), isTrue);
  }

  group('session', () {
    for (final (name, reply) in <(String, (int, Object?)?)>[
      ('a dropped connection', null),
      ('HTTP 503', (503, null)),
      ('HTTP 429', (429, null)),
      ('a captive portal page', (200, '<html>')),
    ]) {
      test('$name during the token refresh keeps the login', () async {
        final c = containerFor(await signedInDb('alice'), _Server((r) => r.path.endsWith('/refresh') ? reply : (401, null)));
        c.read(sessionProvider);
        await settle(c, () => c.read(sessionProvider).mode == SessionMode.signedIn);
        await expectLater(
          c.read(apiClientProvider)!.get('/api/v1/tasks'),
          throwsA(isA<ApiException>().having((e) => e.isUnauthorized, 'isUnauthorized', isFalse)),
        );
        expect(await c.read(tokenStorageProvider).refreshToken(), 'refresh-old');
        expect(c.read(sessionProvider).mode, SessionMode.signedIn);
      });
    }

    test('a refused refresh ends the session at once but keeps the data', () async {
      final db = await signedInDb('alice');
      final c = containerFor(db, _Server((r) => (401, null)));
      await c.read(localStoreProvider).save(EntityType.note, {'title': 'Private'});
      c.read(sessionProvider);
      await settle(c, () => c.read(sessionProvider).mode == SessionMode.signedIn);
      await expectLater(c.read(apiClientProvider)!.get('/api/v1/tasks'), throwsA(isA<ApiException>()));
      expect(c.read(sessionProvider).mode, SessionMode.signedOut);
      expect(c.read(sessionProvider).expired, isTrue);
      expect(await c.read(tokenStorageProvider).refreshToken(), isNull);
      expect(await db.select(db.records).get(), hasLength(1));
    });

    test('changing the password stores the new tokens of this device', () async {
      final c = containerFor(await signedInDb('alice'), _Server((r) => _ok(_auth('alice'))));
      await c.read(sessionProvider.notifier).changePassword('old', 'new');
      expect(await c.read(tokenStorageProvider).accessToken(), 'access-new');
      expect(await c.read(tokenStorageProvider).refreshToken(), 'refresh-new');
    });

    test('data of one account can never be signed in to another', () async {
      final c = containerFor(await signedInDb('alice'), _Server((r) => null));
      c.read(sessionProvider);
      await settle(c, () => c.read(sessionProvider).mode == SessionMode.signedIn);
      await c.read(sessionProvider.notifier).expire();
      await expectLater(c.read(sessionProvider.notifier).signIn(_auth('mallory')), throwsStateError);
      expect(await c.read(tokenStorageProvider).refreshToken(), isNull);
      await c.read(sessionProvider.notifier).signIn(_auth('alice'));
      expect(c.read(sessionProvider).mode, SessionMode.signedIn);
    });
  });

  for (final confirm in [false, true]) {
    testWidgets('signing in to another account ${confirm ? 'erases the previous data once confirmed' : 'changes nothing when cancelled'}', (tester) async {
      FlutterSecureStorage.setMockInitialValues({}); // Alice's session has expired
      final db = await signedInDb('alice');
      final server = _Server((r) => r.path.endsWith('/login') ? _ok(_auth('bob')) : null);
      final c = containerFor(db, server);
      await tester.runAsync(() async {
        await c.read(localStoreProvider).save(EntityType.note, {'title': "Alice's note"});
        c.read(sessionProvider);
        await settle(c, () => c.read(sessionProvider).mode == SessionMode.signedOut);
      });
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: AppTheme.light(), home: const AuthFormScreen(register: false)),
      ));
      await tester.enterText(find.widgetWithText(TextFormField, 'Email'), 'bob@example.com');
      await tester.enterText(find.widgetWithText(TextFormField, 'Password'), 'Passw0rd1');
      await tester.enterText(find.widgetWithText(TextFormField, 'Server address'), 'https://api.example.com');

      Future<void> run() async {
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await run();
      expect(find.text('Erase data of the other account?'), findsOneWidget);
      expect(await tester.runAsync(() => db.select(db.records).get()), hasLength(1));

      await tester.tap(find.text(confirm ? 'Erase and continue' : 'Cancel'));
      await run();
      final notes = await tester.runAsync(() async => (await db.select(db.records).get()).where((r) => r.data.contains("Alice's note")).length);
      expect(notes, confirm ? 0 : 1);
      expect(c.read(sessionProvider).mode, confirm ? SessionMode.signedIn : SessionMode.signedOut);
      expect(await tester.runAsync(() => SecureStore().read('refresh_token')), confirm ? 'refresh-new' : isNull);
      expect(server.paths.where((p) => p.contains('/sync')), confirm ? anything : isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('plain http is refused for look-alike LAN host names', (tester) async {
    final c = containerFor(await signedInDb('alice'), _Server((r) => null));
    await tester.pumpWidget(UncontrolledProviderScope(container: c, child: MaterialApp(home: const AuthFormScreen(register: false))));
    for (final (url, error) in [
      ('http://192.168.evil.com', findsOneWidget),
      ('ftp://localhost', findsOneWidget),
      ('http://192.168.1.20:8080', findsNothing),
      ('https://api.example.com', findsNothing),
    ]) {
      await tester.enterText(find.widgetWithText(TextFormField, 'Server address'), url);
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in')); // the empty email always stops the submit
      await tester.pump();
      expect(find.text('Use https:// to protect your data'), error, reason: url);
    }
  });

  group('app lock', () {
    test('the PIN cool-down survives an app restart', () async {
      final db = await signedInDb('alice');
      Future<ProviderContainer> start() async {
        final c = containerFor(db, _Server((r) => null));
        c.read(appLockProvider);
        await settle(c, () => c.read(appLockProvider).locked);
        return c;
      }

      await PinStore(SecureStore()).setPin('1234');
      final first = await start();
      for (var i = 0; i < 5; i++) {
        expect(await first.read(appLockProvider.notifier).unlockWithPin('0000'), isFalse);
      }
      final second = await start();
      expect(second.read(appLockProvider.notifier).cooldown, isNotNull);
      expect(await second.read(appLockProvider.notifier).unlockWithPin('1234'), isFalse, reason: 'still cooling down');

      await SecureStore().write('pin_cooldown_until', '${DateTime.now().millisecondsSinceEpoch - 1}');
      final third = await start();
      expect(await third.read(appLockProvider.notifier).unlockWithPin('0000'), isFalse);
      expect(third.read(appLockProvider.notifier).cooldown!.inSeconds, greaterThan(30), reason: 'the count carries on');

      await SecureStore().write('pin_cooldown_until', '0');
      final fourth = await start();
      expect(await fourth.read(appLockProvider.notifier).unlockWithPin('1234'), isTrue);
      expect(await PinStore(SecureStore()).failures(), (0, null));
    });

    testWidgets('nothing personal is shown while the lock state is still loading', (tester) async {
      final db = await signedInDb('alice');
      final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db), appLockProvider.overrideWith(_LoadingLock.new)]);
      addTearDown(c.dispose);
      await tester.runAsync(() async {
        c.read(sessionProvider);
        await settle(c, () => c.read(sessionProvider).mode == SessionMode.signedIn);
      });
      final router = c.read(routerProvider);
      await tester.pumpWidget(UncontrolledProviderScope(container: c, child: MaterialApp.router(routerConfig: router)));
      await tester.pump();
      expect(router.routerDelegate.currentConfiguration.uri.path, '/splash');
    });
  });
}
