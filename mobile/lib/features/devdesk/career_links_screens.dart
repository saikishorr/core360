import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/career_links.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/markdown_view.dart';
import '../../core/widgets/widgets.dart';
import '../reports/report_exports.dart';

final careerLinkRoutes = <RouteBase>[
  GoRoute(path: '/career/portfolio', builder: (_, _) => const PortfolioScreen()),
];

/// Career suggestions for a project (project overview). Each one is applied only when the user taps it.
class CareerSuggestionsSection extends ConsumerWidget {
  const CareerSuggestionsSection({super.key, required this.project, required this.snapshot});

  final Json project;
  final DataSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final suggestions = careerSuggestions(snapshot, project);
    final c = context.accentOf(AppModule.career);
    final store = ref.read(localStoreProvider);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader('Career', action: project['showInPortfolio'] == true ? 'In portfolio' : 'Add to portfolio', onAction: () async {
        await store.save(EntityType.project, {...project, 'showInPortfolio': project['showInPortfolio'] != true});
      }),
      if (suggestions.isEmpty) Text('Complete the project, a milestone or a release to get achievement and resume suggestions.', style: Theme.of(context).textTheme.bodySmall),
      for (final sgt in suggestions)
        AppCard(
          accent: c,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(sgt.title, style: Theme.of(context).textTheme.titleSmall),
            Text(sgt.explanation, style: Theme.of(context).textTheme.bodySmall),
            if (sgt.resumeLine != null) Padding(padding: const EdgeInsets.only(top: Spacing.sm), child: SelectableText(sgt.resumeLine!)),
            Align(
              alignment: Alignment.centerRight,
              child: sgt.kind == CareerSuggestionKind.resumeLine
                  ? TextButton.icon(
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: const Text('Copy'),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: sgt.resumeLine!));
                        if (context.mounted) showSnack(context, 'Resume line copied');
                      },
                    )
                  : FilledButton.tonal(
                      onPressed: () async {
                        final msg = await applyCareerSuggestion(store, project, sgt);
                        if (context.mounted) showSnack(context, msg);
                      },
                      child: const Text('Approve'),
                    ),
            ),
          ]),
        ),
    ]);
  }
}

class PortfolioScreen extends ConsumerWidget {
  const PortfolioScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Portfolio'), actions: [
        if (snap.value != null && portfolioProjects(snap.value!).isNotEmpty)
          IconButton(
            tooltip: 'Share portfolio (Markdown)',
            icon: const Icon(Icons.ios_share_rounded),
            onPressed: () => saveAndShare(Uint8List.fromList(utf8.encode(portfolioMarkdown(snap.value!))), 'portfolio.md', 'text/markdown'),
          ),
      ]),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final list = portfolioProjects(s);
          if (list.isEmpty) {
            return const EmptyState(
              icon: Icons.collections_bookmark_outlined,
              title: 'Your portfolio is empty',
              message: 'Open a DevDesk project and tap "Add to portfolio". Completed and released projects suggest resume lines and work-journal achievements.',
            );
          }
          return ListView(padding: Spacing.page, children: [
            MarkdownView(text: portfolioMarkdown(s)),
            const SizedBox(height: Spacing.md),
            for (final p in list) TextButton(onPressed: () => context.push('/dev/projects/${p.id}'), child: Text('Open ${p.str('name')}')),
          ]);
        },
      ),
    );
  }
}
