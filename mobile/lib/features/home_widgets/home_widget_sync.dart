import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:flutter/widgets.dart';

import '../../core/auth/token_storage.dart';
import '../../core/db/app_database.dart';
import '../../core/db/local_store.dart';
import 'widget_data.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:home_widget/home_widget.dart';

import '../../core/domain/fitness_data.dart';
import '../../core/domain/calculators.dart';
import '../../core/domain/safe_to_spend.dart';
import '../../core/domain/shiftwork_summary.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../quick_add/quick_add_sheet.dart';
import '../recovery/recovery_screens.dart';

/// Text shown by the Android home-screen widgets (TodayWidgetProvider / StreakWidgetProvider in HomeWidgets.kt).
/// "Workout: Full Body A · 35 min" for today's planned workout; empty (hidden) when none is planned or it is done.
String workoutWidgetLine(DataSnapshot s, DateTime nowUtc) {
  final w = todaysWorkout(s, nowUtc);
  if (w == null) return '';
  final (block, routine) = w;
  if (routine != null &&
      s[EntityType.workoutSession].any(
        (x) =>
            x['date'] == block['routineDate'] &&
            x['workoutRoutineId'] == routine.id &&
            x['status'] == 'completed',
      )) {
    return '';
  }
  final minutes = routine == null
      ? block.utc('endUtc')!.difference(block.utc('startUtc')!).inMinutes
      : RoutineSummary.of(s, routine).blockMinutes;
  return '${routine == null ? block.str('title') : 'Workout: ${routine.str('name')}'} · $minutes min';
}

abstract final class HomeWidgetSummary {
  static Map<String, String> compute(
    DataSnapshot s,
    DateTime today, {
    DateTime? now,
  }) {
    final out = <String, String>{};

    final habit = RecoveryCalc.habit(s);
    if (habit == null) {
      out['streak_days'] = '–';
      out['streak_caption'] = 'start recovery';
      out['streak_line'] = 'Recovery: tap SOS any time you need it';
    } else {
      final streak = RecoveryCalc.currentStreak(s, habit, today);
      final checked = RecoveryCalc.checkedInToday(s, habit, today);
      out['streak_days'] = '$streak';
      out['streak_caption'] = streak == 1 ? 'clean day' : 'clean days';
      out['streak_line'] =
          'Clean streak: $streak day${streak == 1 ? '' : 's'}${checked ? ' · checked in' : ' · check in tonight'}';
    }

    final dueToday = s[EntityType.taskItem].where((t) {
      if (!TaskCalc.isOpen(t)) return false;
      final due = AppTime.parseUtc(t['dueAtUtc']);
      return due != null &&
          !AppTime.dateOnly(AppTime.local(due)).isAfter(today);
    }).toList()..sort(TaskCalc.compare);
    out['tasks_line'] = dueToday.isEmpty
        ? 'No tasks due today'
        : '${dueToday.length} task${dueToday.length == 1 ? '' : 's'} due · ${dueToday.first.str('title')}';

    final contributions = s[EntityType.savingsContribution];
    final goals =
        s[EntityType.savingsGoal]
            .where(
              (g) => g['status'] == 'active' && g.date('targetDate') != null,
            )
            .toList()
          ..sort(
            (a, b) => a.date('targetDate')!.compareTo(b.date('targetDate')!),
          );
    String? savings;
    for (final g in goals) {
      final saved = FinanceCalc.savingsProgress(g.id, contributions);
      final pace = SavingsPace.of(
        g.integer('targetAmountMinor') - saved,
        today,
        g.date('targetDate')!,
      );
      if (pace == null) continue;
      savings =
          'Save ${MoneyFmt.format(pace.perDayMinor)}/day · ${g.str('name')}';
      break;
    }
    out['savings_line'] = savings ?? 'No savings goal with a target date';

    final month = FinanceCalc.month(
      s[EntityType.transaction],
      today.year,
      today.month,
    );
    final overall = s[EntityType.budget]
        .where((b) => b['isActive'] != false && b['categoryId'] == null)
        .firstOrNull;
    out['money_line'] =
        'Spent this month ${MoneyFmt.format(month.expense)}${overall == null ? '' : ' of ${MoneyFmt.format(overall.integer('limitMinor'))}'}';

    // Shift-worker lines; empty (hidden on the widget) until the feature is in use.
    final sw = ShiftWorkSummary(s, (now ?? AppTime.now()).toUtc());
    out['signals_line'] = sw.phoneFreeLine;
    out['drafts_line'] = sw.draftsLine;
    out['safe_line'] = SafeToSpend.widgetLine(
      SafeToSpend.of(s, AppTime.dateOnly(now ?? AppTime.now())),
    );
    out['workout_line'] = workoutWidgetLine(s, (now ?? AppTime.now()).toUtc());

    out['updated_line'] = 'Updated ${DateFmt.time(now ?? AppTime.now())}';
    out.addAll(extraWidgetData(s, today));
    return out;
  }
}

/// Pushes the summary to the home-screen widgets whenever local data changes (Android only).
final homeWidgetSyncProvider = Provider<void>((ref) {
  if (!Platform.isAndroid) return;
  Timer? debounce;
  ref.onDispose(() => debounce?.cancel());
  ref.listen(snapshotProvider, (_, next) {
    final s = next.value;
    if (s == null) return;
    debounce?.cancel();
    debounce = Timer(
      const Duration(seconds: 1),
      () => unawaited(pushHomeWidgets(s)),
    );
  }, fireImmediately: true);
});

Future<void> pushHomeWidgets(DataSnapshot s) async {
  try {
    final values = HomeWidgetSummary.compute(s, AppTime.today());
    for (final e in values.entries) {
      await HomeWidget.saveWidgetData<String>(e.key, e.value);
    }
    for (final provider in [
      'Today',
      'Streak',
      'Tasks',
      'Finance',
      'Habit',
      'Fitness',
      'NowPlaying',
    ]) {
      await HomeWidget.updateWidget(
        qualifiedAndroidName: 'com.core360.core360.${provider}WidgetProvider',
      );
    }
  } catch (_) {
    // Widgets are optional; never let them break the app.
  }
}

/// Opens the screen a widget button points to (core360://recovery/sos, core360://quickadd, …).
void handleWidgetLaunch(GoRouter router, Uri? uri) {
  if (uri == null || uri.scheme != 'core360') return;
  final target = '/${uri.host}${uri.path}';
  switch (target) {
    case '/life/tasks' ||
        '/life/habits' ||
        '/finance' ||
        '/life/media' ||
        '/recovery' ||
        '/recovery/sos' ||
        '/checkin' ||
        '/life/sleep' ||
        '/closeout' ||
        '/finance/drafts' ||
        '/finance/safe-to-spend' ||
        '/life/fitness' ||
        '/life/media/playing':
      router.go('/home');
      router.push(uri.hasQuery ? '$target?${uri.query}' : target);
    case '/quickadd':
      router.go('/home');
      final context = router.routerDelegate.navigatorKey.currentContext;
      if (context != null) unawaited(showQuickAdd(context, 0));
    default:
      router.go('/home');
      if (RegExp(r'^/edit/TaskItem$').hasMatch(target) &&
          uri.queryParameters['id'] != null) {
        router.push('$target?${uri.query}');
      } else if (RegExp(r'^/life/fitness/play/[a-zA-Z0-9-]+$')
          .hasMatch(target)) {
        router.push(uri.hasQuery ? '$target?${uri.query}' : target);
      }
  }
}

/// Listens for widget taps (cold start and while running).
void listenForWidgetLaunches(GoRouter router) {
  if (!Platform.isAndroid) return;
  unawaited(
    HomeWidget.initiallyLaunchedFromHomeWidget()
        .then((uri) => handleWidgetLaunch(router, uri))
        .catchError((_) {}),
  );
  HomeWidget.widgetClicked.listen(
    (uri) => handleWidgetLaunch(router, uri),
    onError: (_) {},
  );
}

/// Runs in home_widget's headless isolate; never starts an activity for check-off.
@pragma('vm:entry-point')
Future<void> widgetInteractivity(Uri? uri) async {
  if (uri == null || uri.scheme != 'core360' || uri.host != 'habit-check') {
    return;
  }
  WidgetsFlutterBinding.ensureInitialized();
  final db = AppDatabase.encrypted(await SecureStore().databaseKey());
  try {
    await initialiseWidgetTime(db);
    final mode = await db.getValue('session.mode');
    if (mode != 'localOnly' && mode != 'signedIn') return;
    final id = uri.queryParameters['id'];
    final date = uri.queryParameters['date'];
    if (id == null || date == null) return;
    await completeWidgetHabit(db, id, date);
    await pushHomeWidgets(await widgetSnapshot(LocalStore(db)));
  } finally {
    await db.close();
  }
}

Future<void> initialiseWidgetTime(AppDatabase db) async {
  final user = jsonDecode(await db.getValue('session.user') ?? '{}') as Map;
  AppTime.init(user['timeZone'] as String? ?? 'Asia/Kolkata');
}
