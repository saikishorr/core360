import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/analytics/analytics_screens.dart';
import '../../features/assistant/assistant_screens.dart';
import '../../features/auth/auth_screens.dart';
import '../../features/automation/automation_screens.dart';
import '../../features/career/career_screens.dart';
import '../../features/dashboard/dashboard_screen.dart';
import '../../features/devdesk/devdesk_hub.dart';
import '../../features/invest/invest_screens.dart';
import '../../features/finance/finance_screens.dart';
import '../../features/fitness/fitness_screens.dart';
import '../../features/forms/entity_forms.dart';
import '../../features/insights/insights_screen.dart';
import '../../features/knowledge/knowledge_hub.dart';
import '../../features/life/life_screens.dart';
import '../../features/media/media_screens.dart';
import '../../features/recovery/recovery_screens.dart';
import '../../features/reports/reports_screen.dart';
import '../../features/search/search_screen.dart';
import '../../features/settings/settings_screens.dart';
import '../../features/signals/drafts_screens.dart';
import '../../features/signals/signals_screens.dart';
import '../../features/shell/app_shell.dart';
import '../../features/shiftwork/closeout_screen.dart';
import '../../features/shiftwork/routine_screens.dart';
import '../../features/finance/safe_to_spend_screens.dart';
import '../../features/finance/wealth_screens.dart';
import '../../features/planning/capacity_screens.dart';
import '../../features/revision/revision_screens.dart';
import '../../features/shiftwork/forecast_screens.dart';
import '../../features/shiftwork/wellbeing_widgets.dart';
import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../forms/form_engine.dart';
import '../providers.dart';
import '../security/app_lock.dart';

/// Bridges Riverpod state to GoRouter's refreshListenable so redirects re-run on session / lock changes.
class _RouterRefresh extends ChangeNotifier {
  _RouterRefresh(Ref ref) {
    ref.listen(sessionProvider, (_, _) => notifyListeners());
    ref.listen(appLockProvider.select((s) => (s.ready, s.locked)), (_, _) => notifyListeners());
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = _RouterRefresh(ref);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/home',
    refreshListenable: refresh,
    redirect: (context, state) {
      final session = ref.read(sessionProvider);
      final lock = ref.read(appLockProvider);
      final loc = state.matchedLocation;
      if (session.mode == SessionMode.unknown) return loc == '/splash' ? null : '/splash';
      if (session.mode == SessionMode.signedOut) return loc.startsWith('/welcome') ? null : '/welcome';
      if (!lock.ready) return loc == '/splash' ? null : '/splash';
      if (lock.locked) return loc == '/lock' ? null : '/lock';
      if (loc == '/splash' || loc == '/lock' || (loc.startsWith('/welcome') && session.mode == SessionMode.signedIn)) return '/home';
      if (loc == '/welcome') return '/home';
      return null;
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const _Splash()),
      GoRoute(path: '/lock', builder: (_, _) => const LockScreen()),
      GoRoute(path: '/welcome', builder: (_, _) => const WelcomeScreen(), routes: [
        GoRoute(path: 'login', builder: (_, _) => const AuthFormScreen(register: false)),
        GoRoute(path: 'register', builder: (_, _) => const AuthFormScreen(register: true)),
      ]),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/home', builder: (_, _) => const DashboardScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/life', builder: (_, _) => const LifeHubScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/finance', builder: (_, _) => const FinanceHubScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/career', builder: (_, _) => const CareerHubScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/dev', builder: (_, _) => const DevDeskHubScreen())]),
        ],
      ),
      GoRoute(
        path: '/edit/:type',
        builder: (context, state) {
          final type = EntityType.fromName(state.pathParameters['type']!)!;
          return EntityFormScreen(
            type: type,
            id: state.uri.queryParameters['id'],
            definition: entityForms[type] ?? FormDefinition(title: type.label.toLowerCase(), fields: const []),
            initial: (state.extra as Json?) ?? const {},
          );
        },
      ),
      ...lifeRoutes,
      ...mediaRoutes,
      ...fitnessRoutes,
      ...routineRoutes,
      ...wellbeingRoutes,
      ...forecastRoutes,
      ...capacityRoutes,
      ...revisionRoutes,
      ...safeToSpendRoutes,
      ...closeOutRoutes,
      ...financeRoutes,
      ...wealthRoutes,
      ...investRoutes,
      ...careerRoutes,
      ...devDeskRoutes,
      ...recoveryRoutes,
      ...personalAnalyticsRoutes,
      ...knowledgeHubRoutes,
      GoRoute(path: '/search', builder: (_, _) => const SearchScreen()),
      GoRoute(path: '/insights', builder: (_, _) => const InsightsScreen()),
      GoRoute(path: '/reports', builder: (_, _) => const ReportsScreen()),
      ...settingsRoutes,
      ...automationRoutes,
      ...assistantRoutes,
      ...signalsRoutes,
      ...draftRoutes,
    ],
  );
});

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) => const Scaffold(body: Center(child: CircularProgressIndicator()));
}
