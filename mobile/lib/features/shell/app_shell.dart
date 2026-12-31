import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/sync/sync_engine.dart';
import '../../core/theme/tokens.dart';
import '../quick_add/quick_add_sheet.dart';

/// Home · Life · Finance · Career · Dev: a bottom bar on phones and a side rail on wide screens, with Quick add one tap
/// away. Keyboard shortcuts are in AppShortcuts.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  /// From this width on (tablets, foldables, landscape) the rail replaces the bottom bar.
  static const railWidth = 720.0;
  static const extendedRailWidth = 1200.0;

  static const _items = [
    ('Home', Icons.home_outlined, Icons.home_rounded, AppModule.platform),
    ('Life', Icons.self_improvement_outlined, Icons.self_improvement_rounded, AppModule.life),
    ('Finance', Icons.account_balance_wallet_outlined, Icons.account_balance_wallet_rounded, AppModule.finance),
    ('Career', Icons.work_outline_rounded, Icons.work_rounded, AppModule.career),
    ('Dev', Icons.terminal_outlined, Icons.terminal_rounded, AppModule.dev),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = Theme.of(context).brightness;
    final width = MediaQuery.sizeOf(context).width;
    void go(int i) => shell.goBranch(i, initialLocation: i == shell.currentIndex);
    void add() => showQuickAdd(context, shell.currentIndex);
    if (width < railWidth) {
      return Scaffold(
        body: shell,
        floatingActionButton: FloatingActionButton(heroTag: 'quick-add', tooltip: 'Quick add', onPressed: add, child: const Icon(Icons.add_rounded)),
        bottomNavigationBar: NavigationBar(
          selectedIndex: shell.currentIndex,
          onDestinationSelected: go,
          destinations: [
            for (final (label, icon, selected, module) in _items) NavigationDestination(icon: Icon(icon), selectedIcon: Icon(selected, color: module.accent(b)), label: label),
          ],
        ),
      );
    }
    final extended = width >= extendedRailWidth;
    final rail = NavigationRail(
      extended: extended,
      labelType: extended ? null : NavigationRailLabelType.all,
      selectedIndex: shell.currentIndex,
      onDestinationSelected: go,
      leading: Padding(
        padding: const EdgeInsets.symmetric(vertical: Spacing.sm),
        child: FloatingActionButton.small(heroTag: 'quick-add', tooltip: 'Quick add', onPressed: add, child: const Icon(Icons.add_rounded)),
      ),
      destinations: [
        for (final (label, icon, selected, module) in _items) NavigationRailDestination(icon: Icon(icon), selectedIcon: Icon(selected, color: module.accent(b)), label: Text(label)),
      ],
    );
    return Scaffold(
      body: Row(children: [
        SafeArea(
          right: false,
          // Scrolls when the screen is too low for all destinations (a phone held sideways).
          child: LayoutBuilder(
            builder: (_, box) => SingleChildScrollView(child: ConstrainedBox(constraints: BoxConstraints(minHeight: box.maxHeight), child: IntrinsicHeight(child: rail))),
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(child: shell),
      ]),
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
          PopupMenuItem(value: '/assistant', child: ListTile(leading: Icon(Icons.auto_awesome_outlined), title: Text('Assistant'))),
          PopupMenuItem(value: '/analytics', child: ListTile(leading: Icon(Icons.query_stats_rounded), title: Text('Analytics & review'))),
          PopupMenuItem(value: '/automation', child: ListTile(leading: Icon(Icons.bolt_outlined), title: Text('Automation'))),
          PopupMenuItem(value: '/reports', child: ListTile(leading: Icon(Icons.insights_outlined), title: Text('Reports'))),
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
