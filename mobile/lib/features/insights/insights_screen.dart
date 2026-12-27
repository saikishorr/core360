import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/insights.dart';
import '../../core/domain/snapshot.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/widgets.dart';

/// Keys of insights the user dismissed (stored locally; they are not shown again).
class DismissedInsights extends Notifier<Set<String>> {
  static const key = 'insights.dismissed';

  @override
  Set<String> build() {
    ref.read(databaseProvider).getValue(key).then((v) {
      if (v != null) state = (jsonDecode(v) as List).cast<String>().toSet();
    });
    return {};
  }

  Future<void> dismiss(String k) async {
    state = {...state, k};
    await ref.read(databaseProvider).setValue(key, jsonEncode(state.toList()));
  }
}

final dismissedInsightsProvider = NotifierProvider<DismissedInsights, Set<String>>(DismissedInsights.new);

class InsightsScreen extends ConsumerWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    final dismissed = ref.watch(dismissedInsightsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Insights & alerts')),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final insights = computeInsights(s, AppTime.nowUtc()).where((i) => !dismissed.contains(i.key)).toList();
          if (insights.isEmpty) {
            return const EmptyState(icon: Icons.lightbulb_outline, title: 'You are all caught up', message: 'Core360 connects your life, finances and career and will surface what needs attention here.');
          }
          return ListView(padding: Spacing.page, children: [
            Text('Rule-based recommendations. Each one explains why it appears; nothing changes unless you approve it.', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: Spacing.md),
            for (final i in insights) Padding(padding: const EdgeInsets.only(bottom: Spacing.sm), child: InsightCard(insight: i)),
          ]);
        },
      ),
    );
  }
}

class InsightCard extends ConsumerWidget {
  const InsightCard({super.key, required this.insight});

  final LocalInsight insight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = switch (insight.level) { InsightLevel.warning => AppColors.warning, InsightLevel.suggestion => context.accentOf(insight.module), InsightLevel.info => AppColors.info };
    return AppCard(
      accent: color,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(insight.level == InsightLevel.warning ? Icons.warning_amber_rounded : Icons.lightbulb_outline, color: color, size: 20),
          const SizedBox(width: Spacing.sm),
          Expanded(child: Text(insight.title, style: Theme.of(context).textTheme.titleSmall)),
          Pill(insight.module.label, color: context.accentOf(insight.module)),
        ]),
        const SizedBox(height: Spacing.sm),
        Text(insight.explanation),
        const SizedBox(height: Spacing.sm),
        Wrap(spacing: 8, children: [
          if (insight.action != null)
            FilledButton.tonal(
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('Apply suggestion?'),
                    content: Text(insight.action!.record['id'] != null
                        ? '${insight.action!.label}.\n\nThis changes the existing ${insight.action!.type.label.toLowerCase()}; you can edit it again later.'
                        : '${insight.action!.label}.\n\nThis creates a new ${insight.action!.type.label.toLowerCase()}; you can edit or delete it later.'),
                    actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Apply'))],
                  ),
                );
                if (ok != true) return;
                await ref.read(localStoreProvider).save(insight.action!.type, insight.action!.record);
                await ref.read(dismissedInsightsProvider.notifier).dismiss(insight.key);
                if (context.mounted) showSnack(context, 'Done');
              },
              child: Text(insight.action!.label),
            ),
          if (insight.route != null) OutlinedButton(onPressed: () => context.push(insight.route!), child: const Text('Open')),
          TextButton(onPressed: () => ref.read(dismissedInsightsProvider.notifier).dismiss(insight.key), child: const Text('Dismiss')),
        ]),
      ]),
    );
  }
}
