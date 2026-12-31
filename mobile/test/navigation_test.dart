import 'dart:io';

import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/router/app_router.dart';
import 'package:core360/core/security/app_lock.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/shell/app_shortcuts.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'support/screen_checks.dart';

void main() {
  setUpAll(AppTime.init);
  late AppDatabase db;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  test('every link in the source opens a screen', () async {
    final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    addTearDown(c.dispose);
    final routes = c.read(routerProvider).configuration;
    while (!c.read(appLockProvider).ready || c.read(sessionProvider).mode == SessionMode.unknown) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final links = <String, String>{};
    // Module paths in quotes, also inside maps, records and switch results.
    final pattern = RegExp(r"'(/(?:home|life|finance|invest|career|learning|knowledge|dev|analytics|assistant|automation|integrations|settings|search|insights|reports|forecast|recovery|checkin|closeout|dashboard)(?:/[^'\s]*)?(?:\?[^']*)?)'");
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      for (final m in pattern.allMatches(f.readAsStringSync())) {
        if (!m[1]!.contains('/:') && !m[1]!.endsWith('[')) links[m[1]!] = f.path;
      }
    }
    expect(links.length, greaterThan(150));
    final broken = [
      for (final MapEntry(key: link, value: file) in links.entries)
        // $x and ${x.id} stand for an id; "$q" is a query, and what follows the "?" does not select the screen.
        if (link.replaceAll(r'$q', '').replaceAll(RegExp(r'/tools/\$\w+'), '/tools/WorkLens').replaceAll(RegExp(r'\$\{[^}]*\}|\$\w+'), 'x').split('?').first case final path when routes.findMatch(Uri.parse(path)).isError) '$link in $file',
    ];
    expect(broken, isEmpty);
  });

  Future<GoRouter> open(WidgetTester tester, Size size, {bool dark = false}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => db.setValue('session.mode', SessionMode.localOnly.name));
    final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(LocalStore(db))]);
    addTearDown(c.dispose);
    final router = c.read(routerProvider);
    await tester.pumpWidget(UncontrolledProviderScope(container: c, child: MaterialApp.router(theme: dark ? AppTheme.dark() : AppTheme.light(), routerConfig: router, builder: (_, child) => AppShortcuts(child: child!))));
    await settle(tester);
    expect(c.read(appLockProvider).ready, isTrue);
    return router;
  }

  String place(GoRouter r) => r.state.matchedLocation;

  testWidgets('phones get the bottom bar, wide screens the side rail', (tester) async {
    final router = await open(tester, const Size(360, 740));
    expect(place(router), '/home');
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    for (final (width, extended) in [(800.0, false), (1280.0, true)]) {
      tester.view.physicalSize = Size(width, 800);
      await settle(tester, rounds: 2);
      expect(find.byType(NavigationBar), findsNothing);
      expect(tester.widget<NavigationRail>(find.byType(NavigationRail)).extended, extended);
      expect(find.byTooltip('Quick add'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    // Landscape phone: the rail scrolls and nothing overflows.
    tester.view.physicalSize = const Size(740, 330);
    await settle(tester, rounds: 1);
    expect(tester.takeException(), isNull);
    await closeScreen(tester);
  });

  testWidgets('keyboard shortcuts switch modules and open search, assistant and quick add', (tester) async {
    final router = await open(tester, const Size(1280, 800), dark: true);
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settle(tester, rounds: 2);
    }

    for (final (key, path) in [(LogicalKeyboardKey.digit3, '/finance'), (LogicalKeyboardKey.digit5, '/dev'), (LogicalKeyboardKey.digit2, '/life'), (LogicalKeyboardKey.digit4, '/career'), (LogicalKeyboardKey.digit1, '/home')]) {
      await press(key);
      expect(place(router), path);
    }
    await press(LogicalKeyboardKey.keyN);
    expect(find.byType(BottomSheet), findsOneWidget);
    Navigator.of(tester.element(find.byType(BottomSheet))).pop();
    await settle(tester, rounds: 2);
    for (final (key, path) in [(LogicalKeyboardKey.keyK, '/search'), (LogicalKeyboardKey.keyJ, '/assistant')]) {
      await press(key);
      expect(place(router), path);
      router.pop();
      await settle(tester, rounds: 2);
      expect(place(router), '/home');
    }
    // On a form, switching modules would drop what was typed; searching keeps the form underneath.
    router.push('/edit/Note');
    await settle(tester, rounds: 2);
    await press(LogicalKeyboardKey.digit3);
    expect(place(router), '/edit/Note');
    expect(tester.takeException(), isNull);
    await closeScreen(tester);
  });
}
