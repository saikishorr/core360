import 'core/domain/shiftsync.dart';
import 'core/entities/entity_types.dart';
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/domain/fitness_data.dart';
import 'core/domain/fitness_reschedule.dart';
import 'core/domain/snapshot.dart';
import 'core/domain/routine.dart';
import 'core/notifications/notification_service.dart';
import 'core/platform/signals.dart';
import 'core/providers.dart';
import 'core/router/app_router.dart';
import 'core/security/app_lock.dart';
import 'core/sync/background_sync.dart';
import 'core/theme/app_theme.dart';
import 'features/automation/automation_screens.dart';
import 'features/home_widgets/home_widget_sync.dart';
import 'features/shell/app_shortcuts.dart';
import 'features/signals/signal_features.dart';

class ThemeModeNotifier extends Notifier<ThemeMode> {
  static const key = 'settings.theme';

  @override
  ThemeMode build() {
    unawaited(_load());
    return ThemeMode.system;
  }

  Future<void> _load() async {
    final v = await ref.read(databaseProvider).getValue(key);
    state = ThemeMode.values.asNameMap()[v] ?? ThemeMode.system;
  }

  Future<void> set(ThemeMode mode) async {
    state = mode;
    await ref.read(databaseProvider).setValue(key, mode.name);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

class Core360App extends ConsumerStatefulWidget {
  const Core360App({super.key});

  @override
  ConsumerState<Core360App> createState() => _Core360AppState();
}

class _Core360AppState extends ConsumerState<Core360App>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    registerSignalFeatures();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(syncEngineProvider).sync();
      // Let the session/lock redirect settle first (same as widget launches).
      NotificationService.onOpenRoute = (route) =>
          Future<void>.delayed(const Duration(milliseconds: 800), () {
            if (!mounted) return;
            final router = ref.read(routerProvider);
            router.go('/home');
            router.push(route);
          });
      ref.read(notificationServiceProvider).start();
      _upkeep();
      _planningTimer = Timer.periodic(const Duration(minutes: 5), (_) => _upkeep());
      registerBackgroundSync();
      // Give the session/lock redirect a moment before opening the screen a widget points to.
      Future<void>.delayed(const Duration(milliseconds: 800), () {
        if (mounted) listenForWidgetLaunches(ref.read(routerProvider));
      });
    });
  }

  DateTime? _lastUpkeep;
  Timer? _planningTimer;

  /// Local, offline work done when the app opens or resumes (at most every 30 minutes):
  /// keeps the coming week's routine blocks in step with shifts and templates.
  void _upkeep() {
    final now = DateTime.now();
    if (_lastUpkeep != null &&
        now.difference(_lastUpkeep!) < const Duration(minutes: 30)) {
      return;
    }
    _lastUpkeep = now;
    if (!ref.read(sessionProvider).isReady) return;
    unawaited(
      () async {
        await refreshUpcomingRoutine(ref.read(localStoreProvider));
        await refreshUpcomingFitness(ref.read(localStoreProvider));
        await autoRescheduleWorkouts(ref.read(localStoreProvider));
        await autoShiftPlan(ref.read(localStoreProvider), EntityType.workShift);
        await runAutomation(ref.read(localStoreProvider));
        // Opt-in passive signals: read once when the app opens (no-op while every signal is off).
        await ref.read(signalsProvider.notifier).refreshAndImport();
      }().catchError((Object _) {}),
    );
  }

  @override
  void dispose() {
    _planningTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final lock = ref.read(appLockProvider.notifier);
    switch (state) {
      case AppLifecycleState.paused || AppLifecycleState.hidden:
        lock.onBackground();
      case AppLifecycleState.resumed:
        lock.onForeground();
        unawaited(ref.read(notificationServiceProvider).replan().catchError((Object _) {}));
        // Headless widget engines have separate Drift stream notifications.
        ref.invalidate(snapshotProvider);
        ref.read(syncEngineProvider).sync();
        _upkeep();
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Rebuild the sync engine when the session changes (sign-in enables syncing).
    ref.listen(sessionProvider, (prev, next) {
      if (prev?.mode != next.mode) {
        ref.read(syncEngineProvider).sync(force: true);
        if (next.mode == SessionMode.signedIn) registerBackgroundSync();
        if (next.mode == SessionMode.signedOut) cancelBackgroundSync();
      }
    });

    ref.watch(homeWidgetSyncProvider);

    return MaterialApp.router(
      title: 'Core360',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ref.watch(themeModeProvider),
      routerConfig: ref.watch(routerProvider),
      builder: (_, child) => AppShortcuts(child: child ?? const SizedBox.shrink()),
    );
  }
}
