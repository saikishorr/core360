import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/router/app_router.dart';
import '../../core/security/app_lock.dart';
import '../quick_add/quick_add_sheet.dart';

/// Keyboard shortcuts for tablets, foldables and Chromebooks: Ctrl+1…5 switches the module, Ctrl+K searches, Ctrl+J opens
/// the assistant and Ctrl+N adds a record. They sit above every screen, so they do not depend on what has the focus.
class AppShortcuts extends ConsumerWidget {
  const AppShortcuts({super.key, required this.child});

  final Widget child;

  static const _modules = ['/home', '/life', '/finance', '/career', '/dev'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);

    /// Runs [action] with the current path, unless the app is locked or nobody is signed in.
    VoidCallback when(void Function(String path) action) => () {
          final lock = ref.read(appLockProvider);
          if (!ref.read(sessionProvider).isReady || !lock.ready || lock.locked) return;
          action(router.state.matchedLocation);
        };
    VoidCallback push(String target) => when((path) {
          if (path != target) router.push(target);
        });

    const digits = [LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3, LogicalKeyboardKey.digit4, LogicalKeyboardKey.digit5];
    return CallbackShortcuts(
      bindings: {
        for (final (i, key) in digits.indexed)
          SingleActivator(key, control: true, includeRepeats: false): when((path) {
            // Only from a module: leaving a form this way would lose what was typed.
            if (_modules.contains(path)) router.go(_modules[i]);
          }),
        const SingleActivator(LogicalKeyboardKey.keyK, control: true, includeRepeats: false): push('/search'),
        const SingleActivator(LogicalKeyboardKey.keyJ, control: true, includeRepeats: false): push('/assistant'),
        const SingleActivator(LogicalKeyboardKey.keyN, control: true, includeRepeats: false): when((path) {
          final top = router.routerDelegate.navigatorKey.currentContext;
          if (top != null) showQuickAdd(top, _modules.indexWhere((m) => path.startsWith(m)));
        }),
      },
      child: child,
    );
  }
}
