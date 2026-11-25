import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/dev_analytics.dart';
import '../../core/domain/devdesk.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import 'devdesk_hub.dart';

final analyticsRoutes = <RouteBase>[
  GoRoute(path: '/dev/analytics', builder: (_, s) => DevAnalyticsScreen(projectId: s.uri.queryParameters['project'])),
];

class DevAnalyticsScreen extends ConsumerStatefulWidget {
  const DevAnalyticsScreen({super.key, this.projectId});

  final String? projectId;

  @override
  ConsumerState<DevAnalyticsScreen> createState() => _DevAnalyticsScreenState();
}

class _DevAnalyticsScreenState extends ConsumerState<DevAnalyticsScreen> {
  late String? _projectId = widget.projectId;

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Engineering analytics')),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final projects = s[EntityType.project].toList()..sort((a, b) => a.str('name').compareTo(b.str('name')));
          if (projects.isEmpty) {
            return const EmptyState(icon: Icons.insights_outlined, title: 'No projects yet', message: 'Analytics are calculated from your projects, tasks, bugs, releases, deployments and tracked time.');
          }
          final a = DevAnalytics.compute(s, AppTime.today(), AppTime.nowUtc(), projectId: _projectId);
          final c = context.accentOf(AppModule.dev);
          final text = Theme.of(context).textTheme;
          String noData(String what) => 'No $what recorded yet';

          Widget bars(Map<DateTime, int> data, String Function(int) label) {
            final max = data.values.fold(0, (m, v) => v > m ? v : m);
            return Column(children: [
              for (final e in data.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(children: [
                    SizedBox(width: 64, child: Text(DateFormat('MMM yy').format(e.key), style: text.bodySmall)),
                    Expanded(child: ProgressLine(value: max == 0 ? 0 : e.value / max, color: c, label: label(e.value))),
                    SizedBox(width: 64, child: Text(label(e.value), textAlign: TextAlign.end, style: text.bodySmall)),
                  ]),
                ),
            ]);
          }

          return ListView(padding: Spacing.page, children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: const Text('All projects'), selected: _projectId == null, onSelected: (_) => setState(() => _projectId = null))),
                for (final p in projects.where((p) => p['status'] != 'archived'))
                  Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(p.str('name')), selected: _projectId == p.id, onSelected: (_) => setState(() => _projectId = p.id))),
              ]),
            ),
            const SizedBox(height: Spacing.md),
            StatGrid(children: [
              StatTile(label: 'Tasks completed', value: '${a.tasksDone}', icon: Icons.task_alt_rounded, color: c, caption: '${a.tasksPending} pending'),
              StatTile(
                label: 'Bug fix time (median)',
                value: a.medianResolutionMinutes == null ? '—' : DateFmt.duration(a.medianResolutionMinutes!),
                icon: Icons.timer_outlined,
                color: c,
                caption: a.medianResolutionMinutes == null ? noData('resolved bugs') : 'mean ${DateFmt.duration(a.bugs.averageResolutionMinutes!)}',
              ),
              StatTile(
                label: 'Estimate accuracy',
                value: a.estimates.ratioPercent == null ? '—' : '${a.estimates.ratioPercent}%',
                icon: Icons.straighten_rounded,
                color: (a.estimates.ratioPercent ?? 100) > 120 ? AppColors.warning : c,
                caption: a.estimates.tasks == 0 ? 'Needs completed tasks with estimate and time' : 'actual vs estimate · ${a.estimates.overruns}/${a.estimates.tasks} over',
              ),
              StatTile(
                label: 'Deployment success',
                value: a.deployments.successRatePercent == null ? '—' : '${a.deployments.successRatePercent}%',
                icon: Icons.rocket_launch_outlined,
                color: c,
                caption: a.deployments.successRatePercent == null ? noData('finished deployments') : '${a.deployments.succeeded + a.deployments.failed + a.deployments.rolledBack} finished',
              ),
            ]),
            const SectionHeader('Project progress'),
            for (final p in a.projects)
              Padding(
                padding: const EdgeInsets.only(bottom: Spacing.sm),
                child: AppCard(
                  accent: projectColor(context, p.project),
                  onTap: () => context.push('/dev/projects/${p.project.id}'),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.project.str('name'), style: text.titleSmall),
                    const SizedBox(height: 4),
                    if (p.progressPercent == null) Text('No tasks yet', style: text.bodySmall) else ProgressLine(value: p.progressPercent! / 100, color: projectColor(context, p.project), label: '${p.progressPercent}%'),
                    const SizedBox(height: 4),
                    Text(
                      [
                        '${p.progressPercent == null ? '' : '${p.progressPercent}% · '}${p.done} done · ${p.pending} pending',
                        '${p.openBugs} open bug(s)',
                        p.trackedMinutes == null ? 'no time tracked' : '${DateFmt.duration(p.trackedMinutes!)} tracked',
                        if (p.money != null) '${MoneyFmt.format(p.money!.finance.incomeMinor)} in · ${MoneyFmt.format(p.money!.finance.expenseMinor)} out${p.money!.finance.overBudget ? ' · over budget' : ''}',
                      ].join(' · '),
                      style: text.bodySmall,
                    ),
                  ]),
                ),
              ),
            const SectionHeader('Bugs by severity (all recorded)'),
            AppCard(
              child: a.bugs.total == 0
                  ? Text(noData('bugs'), style: text.bodySmall)
                  : Column(children: [
                      for (final sev in issueSeverities.reversed)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(children: [
                            SizedBox(width: 72, child: Text(sev.capitalized, style: text.bodySmall)),
                            Expanded(child: ProgressLine(value: a.severityAll[sev]! / a.bugs.total, color: severityColor(sev), label: '${a.severityAll[sev]}')),
                            SizedBox(width: 72, child: Text('${a.severityAll[sev]} (${a.bugs.openBySeverity[sev]} open)', textAlign: TextAlign.end, style: text.bodySmall)),
                          ]),
                        ),
                    ]),
            ),
            const SectionHeader('Releases per month'),
            AppCard(child: a.releasesByMonth == null ? Text(noData('releases'), style: text.bodySmall) : bars(a.releasesByMonth!, (v) => '$v')),
            const SectionHeader('Development time per month'),
            AppCard(child: a.minutesByMonth == null ? Text('No time tracked yet', style: text.bodySmall) : bars(a.minutesByMonth!, DateFmt.duration)),
            const SectionHeader('Technical debt'),
            AppCard(
              child: Text(
                a.techDebtOpen == 0
                    ? 'No open technical-debt tasks.'
                    : '${a.techDebtOpen} open technical-debt task(s)${a.techDebtEstimateMinutes == null ? ' (not estimated)' : ' · about ${DateFmt.duration(a.techDebtEstimateMinutes!)} estimated'}.',
                style: text.bodyMedium,
              ),
            ),
            const SectionHeader('This month'),
            AppCard(
              child: a.achievements.isEmpty
                  ? Text('No completed milestones, releases, major bug fixes or shipped features this month yet.', style: text.bodySmall)
                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      for (final (label, items) in [
                        ('Milestones completed', a.achievements.milestones),
                        ('Releases', a.achievements.releases),
                        ('Critical/high bugs fixed', a.achievements.majorBugsFixed),
                        ('Features shipped', a.achievements.featuresShipped),
                      ])
                        if (items.isNotEmpty) ...[
                          Text(label, style: text.titleSmall),
                          for (final i in items.take(8)) Text('• $i', style: text.bodySmall),
                          const SizedBox(height: Spacing.sm),
                        ],
                    ]),
            ),
            Padding(
              padding: const EdgeInsets.only(top: Spacing.md),
              child: Text('Figures come only from your records. Hours and task counts describe activity, not the quality or value of the work.', style: text.bodySmall?.copyWith(color: context.mutedText)),
            ),
            const SizedBox(height: 40),
          ]);
        },
      ),
    );
  }
}
