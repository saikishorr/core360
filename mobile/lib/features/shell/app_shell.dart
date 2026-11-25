import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/sync/sync_engine.dart';
import '../../core/theme/tokens.dart';
import '../quick_add/quick_add_sheet.dart';

/// Bottom navigation: Home · Life · Quick Add · Finance · Career.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  static const _branchForIndex = [0, 1, -1, 2, 3];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = Theme.of(context).brightness;
    final current = switch (shell.currentIndex) { 0 => 0, 1 => 1, 2 => 3, _ => 4 };
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: current,
        onDestinationSelected: (i) {
          if (i == 2) {
            showQuickAdd(context, shell.currentIndex);
            return;
          }
          final branch = _branchForIndex[i];
          shell.goBranch(branch, initialLocation: branch == shell.currentIndex);
        },
        destinations: [
          const NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Home'),
          NavigationDestination(icon: const Icon(Icons.self_improvement_outlined), selectedIcon: Icon(Icons.self_improvement_rounded, color: AppModule.life.accent(b)), label: 'Life'),
          NavigationDestination(
            icon: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary, borderRadius: BorderRadius.circular(Radii.lg)),
              child: Icon(Icons.add_rounded, color: Theme.of(context).colorScheme.onPrimary),
            ),
            label: 'Quick Add',
            tooltip: 'Quick add',
          ),
          NavigationDestination(
              icon: const Icon(Icons.account_balance_wallet_outlined), selectedIcon: Icon(Icons.account_balance_wallet_rounded, color: AppModule.finance.accent(b)), label: 'Finance'),
          NavigationDestination(icon: const Icon(Icons.work_outline_rounded), selectedIcon: Icon(Icons.work_rounded, color: AppModule.career.accent(b)), label: 'Career'),
        ],
      ),
    );
  }
}

/// Secondary navigation (search, notifications, reports, settings) + sync indicator, shown in top-level app bars.
class TopActions extends ConsumerWidget {
  const TopActions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncStatusProvider);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      SyncIndicator(status: sync),
      IconButton(tooltip: 'Search', icon: const Icon(Icons.search_rounded), onPressed: () => context.push('/search')),
      IconButton(tooltip: 'Insights & notifications', icon: const Icon(Icons.notifications_none_rounded), onPressed: () => context.push('/insights')),
      PopupMenuButton<String>(
        tooltip: 'More',
        onSelected: (v) => context.push(v),
        itemBuilder: (_) => const [
          PopupMenuItem(value: '/reports', child: ListTile(leading: Icon(Icons.insights_outlined), title: Text('Reports & reviews'))),
          PopupMenuItem(value: '/settings', child: ListTile(leading: Icon(Icons.settings_outlined), title: Text('Settings & profile'))),
        ],
      ),
    ]);
  }
}

class SyncIndicator extends StatelessWidget {
  const SyncIndicator({super.key, required this.status});

  final SyncStatus status;

  @override
  Widget build(BuildContext context) {
    final (icon, color, tip) = switch (status.phase) {
      SyncPhase.syncing => (Icons.sync_rounded, AppColors.info, 'Syncing…'),
      SyncPhase.offline => (Icons.cloud_off_rounded, AppColors.warning, 'Offline – ${status.pending} change(s) waiting'),
      SyncPhase.error => (Icons.sync_problem_rounded, AppColors.danger, status.message ?? 'Sync error'),
      SyncPhase.disabled => (Icons.phone_android_rounded, context.mutedText, 'Local-only mode'),
      SyncPhase.idle when status.needsAttention => (Icons.sync_problem_rounded, AppColors.warning, '${status.conflicts + status.rejected} change(s) need your attention'),
      SyncPhase.idle when status.pending > 0 => (Icons.cloud_upload_outlined, AppColors.info, '${status.pending} change(s) waiting'),
      SyncPhase.idle => (Icons.cloud_done_outlined, AppColors.success, 'All changes synced'),
    };
    return IconButton(tooltip: tip, onPressed: () => context.push('/settings/sync'), icon: Icon(icon, color: color, size: 22));
  }
}
