import 'package:core360/core/platform/signals.dart';
import 'package:core360/features/signals/signals_screens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _LiteSignals extends SignalsNotifier {
  @override
  SignalsState build() => const SignalsState(
    supported: true,
    // A full -> lite update can retain enabled choices and stale OS access.
    settings: SignalSettings(payments: true, interruptions: true),
    status: {'flavor': 'lite', 'notificationCapture': false, 'notificationAccess': true},
  );

  @override
  Future<void> refreshStatus() async {}
}

void main() {
  testWidgets('lite disables payment and interruption capture despite saved full settings', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SignalsNotifier.channel, (call) async {
      calls.add(call.method);
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SignalsNotifier.channel, null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [signalsProvider.overrideWith(_LiteSignals.new)],
        child: const MaterialApp(home: SignalsScreen()),
      ),
    );
    for (final title in ['Payment capture', 'Interruption counts']) {
      final tile = find.ancestor(of: find.text(title), matching: find.byType(ListTile)).first;
      expect(find.descendant(of: tile, matching: find.textContaining('Not available in this build')), findsOneWidget);
      expect(find.descendant(of: tile, matching: find.textContaining('manual transaction entry')), findsOneWidget);
      expect(tester.widget<ListTile>(tile).onTap, isNull);
      await tester.tap(find.text(title));
    }
    expect(find.byType(SwitchListTile), findsNWidgets(4)); // Three other signals + sync.
    expect(find.text('Ask right after each payment'), findsNothing);
    expect(calls, isEmpty);
  });

  for (final kind in [SignalKind.payments, SignalKind.interruptions]) {
    testWidgets('lite ${kind.name} direct route has no permission or activation prompt', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [signalsProvider.overrideWith(_LiteSignals.new)],
          child: MaterialApp(home: SignalExplainScreen(kind: kind)),
        ),
      );
      expect(find.text('Not available in this build'), findsOneWidget);
      expect(find.textContaining('manual transaction entry'), findsOneWidget);
      expect(find.text('Grant permission'), findsNothing);
      expect(find.text('Turn on'), findsNothing);
    });
  }
}
