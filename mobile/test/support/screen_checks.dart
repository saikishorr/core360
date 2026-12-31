import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Shows [screen] with the records of [store]. Links open an empty page, so tapping them is safe.
Future<void> showScreen(WidgetTester tester, AppDatabase db, LocalStore store, Widget screen, {bool dark = false, List<RouteBase> routes = const []}) async {
  // An empty page lies underneath, so screens that close themselves work.
  final router = GoRouter(
    initialLocation: '/screen',
    routes: [GoRoute(path: '/', builder: (_, _) => const Scaffold(), routes: [GoRoute(path: 'screen', builder: (_, _) => screen)]), ...routes],
    errorBuilder: (_, state) => Scaffold(body: Text('opened ${state.uri}')),
  );
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
    child: MaterialApp.router(theme: dark ? AppTheme.dark() : AppTheme.light(), routerConfig: router),
  ));
  await settle(tester);
}

/// Lets database reads finish and the resulting frames be drawn.
Future<void> settle(WidgetTester tester, {int rounds = 3}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
    await tester.pump(const Duration(milliseconds: 400));
  }
}

/// Removes the screen, so that no database stream stays open.
Future<void> closeScreen(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(Duration.zero);
}

/// Every screen renders without an exception and meets the tap-target, label and contrast guidelines, also after scrolling down.
Future<void> checkScreens(WidgetTester tester, AppDatabase db, LocalStore store, Map<String, Widget> screens, {required bool dark, Size? size}) async {
  if (size != null) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }
  final handle = tester.ensureSemantics();
  for (final MapEntry(key: name, value: screen) in screens.entries) {
    await showScreen(tester, db, store, screen, dark: dark);
    for (var page = 0; page < 6; page++) {
      final where = '$name, page ${page + 1}${dark ? ', dark' : ''}';
      expect(tester.takeException(), isNull, reason: where);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: '$where: tap targets');
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: '$where: labels');
      await expectLater(tester, meetsGuideline(textContrastGuideline), reason: '$where: contrast');
      final list = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);
      if (list.evaluate().isEmpty) break;
      final position = tester.state<ScrollableState>(list.first).position;
      if (position.pixels >= position.maxScrollExtent) break;
      position.jumpTo((position.pixels + position.viewportDimension * 0.8).clamp(0, position.maxScrollExtent));
      await settle(tester, rounds: 1);
    }
  }
  await closeScreen(tester);
  handle.dispose();
}
