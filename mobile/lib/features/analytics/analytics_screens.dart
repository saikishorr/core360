import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/analytics.dart';
import '../../core/domain/review.dart';
import '../../core/domain/snapshot.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/charts.dart';
import '../../core/widgets/widgets.dart';
import 'review_screens.dart';

final personalAnalyticsRoutes = <RouteBase>[
  GoRoute(path: '/analytics', builder: (_, _) => const AnalyticsScreen()),
  ...reviewRoutes,
];

ChartScale chartScale(MetricUnit unit) => switch (unit) {
      MetricUnit.count => ChartScale.plain,
      MetricUnit.minutes => ChartScale.minutes,
      MetricUnit.money => ChartScale.money,
      MetricUnit.percent => ChartScale.percent,
    };

/// Cross-module figures for a day, week, month, quarter or year, each compared with the period before.
class AnalyticsScreen extends ConsumerStatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  ConsumerState<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends ConsumerState<AnalyticsScreen> {
  PeriodKind _kind = PeriodKind.week;
  late DateTime _from = _kind.range(AppTime.today()).$1;
  Metric? _metric;

  // The figures of one period are kept until the data or the period changes; choosing a metric does not recalculate them.
  (DataSnapshot, PeriodKind, DateTime, List<MetricValue>, List<TimeUse>, List<CategorySpend>)? _cache;

  void _show(PeriodKind kind, DateTime day) => setState(() {
        _kind = kind;
        _from = kind.range(day).$1;
      });

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    final today = AppTime.today();
    return Scaffold(
      appBar: AppBar(title: const Text('Analytics'), actions: [
        IconButton(tooltip: 'Past reviews', icon: const Icon(Icons.history_rounded), onPressed: () => context.push('/analytics/reviews')),
      ]),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          var c = _cache;
          if (c == null || !identical(c.$1, s) || c.$2 != _kind || c.$3 != _from) {
            final (_, until) = _kind.range(_from);
            c = _cache = (s, _kind, _from, Analytics.compare(s, _kind, _from, today), ReviewFacts.timeUse(s, _from, until, today), ReviewFacts.spending(s, _kind, _from, today));
          }
          final values = c.$4;
          final measured = values.where((v) => v.value != null).toList();
          final selected = _metric ?? measured.firstOrNull?.metric;
          final (_, until) = _kind.range(_from);
          final running = until.isAfter(today);
          return ListView(padding: pagePadding(context), children: [
            PeriodPicker(kind: _kind, from: _from, kinds: PeriodKind.values, onChanged: _show),
            if (measured.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: Spacing.xxl),
                child: EmptyState(icon: Icons.query_stats_rounded, title: 'Nothing to measure yet', message: 'Figures appear as soon as you record tasks, habits, shifts, money, study sessions or development time.'),
              )
            else ...[
              if (selected != null) _chartCard(context, s, values.firstWhere((v) => v.metric == selected), today, running),
              if (_kind != PeriodKind.day)
                Padding(
                  padding: const EdgeInsets.only(top: Spacing.md),
                  child: FilledButton.icon(
                    onPressed: () => context.push('/analytics/review?kind=${_kind.name}&start=${AppTime.isoDate(_from)}'),
                    icon: const Icon(Icons.rate_review_outlined),
                    label: Text('Review this ${_kind.name}'),
                  ),
                ),
              if (c.$5.isNotEmpty) ...[
                const SectionHeader('Where your time goes'),
                AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    RankedBars(rows: [for (final t in c.$5) (label: t.label, value: t.minutes, text: DateFmt.duration(t.minutes), onTap: null)], color: Theme.of(context).colorScheme.primary),
                    const SizedBox(height: Spacing.sm),
                    Text('Recorded time only. Activities can overlap, for example studying during a shift.', style: Theme.of(context).textTheme.bodySmall),
                  ]),
                ),
              ],
              if (c.$6.isNotEmpty) ...[
                const SectionHeader('Where your money goes'),
                AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    RankedBars(
                      rows: [for (final x in c.$6.take(6)) (label: _spendLabel(x), value: x.minor, text: MoneyFmt.format(x.minor, compact: true), onTap: null)],
                      color: context.accentOf(AppModule.finance),
                    ),
                    if (c.$6.length > 6) Text('and ${c.$6.length - 6} more categories', style: Theme.of(context).textTheme.bodySmall),
                  ]),
                ),
              ],
              for (final module in const [AppModule.life, AppModule.finance, AppModule.career, AppModule.dev])
                if (values.any((v) => v.metric.module == module && v.value != null)) ...[
                  SectionHeader(module.label, icon: module.icon),
                  for (final v in values.where((v) => v.metric.module == module && v.value != null))
                    Padding(
                      padding: const EdgeInsets.only(bottom: Spacing.sm),
                      child: _MetricTile(value: v, selected: v.metric == selected, onTap: () => setState(() => _metric = v.metric)),
                    ),
                ],
              if (measured.length < values.length)
                Padding(
                  padding: const EdgeInsets.only(top: Spacing.md),
                  child: Text('Not measured yet: ${values.where((v) => v.value == null).map((v) => v.metric.label.toLowerCase()).join(', ')}.', style: Theme.of(context).textTheme.bodySmall),
                ),
            ],
            const SizedBox(height: Spacing.xxl),
          ]);
        },
      ),
    );
  }

  String _spendLabel(CategorySpend x) {
    if (x.previousMinor == 0) return x.name;
    final change = x.minor - x.previousMinor;
    return '${x.name} · ${change >= 0 ? '+' : '−'}${MoneyFmt.format(change.abs(), compact: true)}';
  }

  Widget _chartCard(BuildContext context, DataSnapshot s, MetricValue v, DateTime today, bool running) {
    final text = Theme.of(context).textTheme;
    final series = Analytics.series(s, v.metric, _kind, _from, today, count: _kind == PeriodKind.year ? 5 : _kind == PeriodKind.month ? 12 : 8);
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.md),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(v.metric.label, style: text.titleSmall),
          const SizedBox(height: 2),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(v.value == null ? 'No data' : v.metric.format(v.value!), style: text.headlineSmall),
            const SizedBox(width: Spacing.sm),
            Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 4), child: ChangeText(value: v, comparedWith: _comparedWith(today, running)))),
          ]),
          const SizedBox(height: Spacing.md),
          PeriodBars(
            key: ValueKey((v.metric, _kind)),
            name: '${v.metric.label} by ${_kind.name}',
            points: [for (final (from, value) in series) (label: _kind.shortTitle(from), title: _kind.title(from), value: value)],
            format: v.metric.format,
            color: context.accentOf(v.metric.module),
            scale: chartScale(v.metric.unit),
            running: running,
          ),
          Text(v.metric.definition, style: text.bodySmall),
        ]),
      ),
    );
  }

  /// Names the days the comparison uses, because a running period is compared with the same part of the one before.
  String _comparedWith(DateTime today, bool running) {
    final (a, b) = Analytics.comparable(_kind, _from, today);
    if (!running) return _kind.title(a);
    final last = DateTime(b.year, b.month, b.day - 1);
    return a == last ? DateFmt.shortDate(a) : '${DateFmt.shortDate(a)}–${DateFmt.shortDate(last)}';
  }
}

/// Period type and previous/next buttons.
class PeriodPicker extends StatelessWidget {
  const PeriodPicker({super.key, required this.kind, required this.from, required this.kinds, required this.onChanged});

  final PeriodKind kind;
  final DateTime from;
  final List<PeriodKind> kinds;
  final void Function(PeriodKind kind, DateTime day) onChanged;

  @override
  Widget build(BuildContext context) {
    final today = AppTime.today();
    final (_, until) = kind.range(from);
    return Column(children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SegmentedButton<PeriodKind>(
          showSelectedIcon: false,
          segments: [for (final k in kinds) ButtonSegment(value: k, label: Text(k.label))],
          selected: {kind},
          onSelectionChanged: (v) => onChanged(v.first, today.isBefore(until) && !today.isBefore(from) ? today : from),
        ),
      ),
      Row(children: [
        IconButton(tooltip: 'Earlier', icon: const Icon(Icons.chevron_left_rounded), onPressed: () => onChanged(kind, kind.back(from, 1).$1)),
        Expanded(child: Text(kind.title(from), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium)),
        IconButton(tooltip: 'Later', icon: const Icon(Icons.chevron_right_rounded), onPressed: until.isAfter(today) ? null : () => onChanged(kind, until)),
      ]),
    ]);
  }
}

/// The change against an earlier value in words, an arrow and, where a direction is better, a colour.
class ChangeText extends StatelessWidget {
  const ChangeText({super.key, required this.value, required this.comparedWith});

  final MetricValue value;
  final String comparedWith;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    final (now, before) = (value.value, value.previous);
    if (now == null) return const SizedBox.shrink();
    if (before == null) return Text('No figure for $comparedWith', style: style);
    final diff = now - before;
    if (diff == 0) return Text('Same as $comparedWith', style: style);
    final amount = value.metric.unit == MetricUnit.percent ? '${(diff.abs() * 100).round()} points' : value.metric.format(diff.abs());
    final color = value.metric.better == 0 ? null : context.readable((diff > 0) == (value.metric.better > 0) ? AppColors.success : AppColors.danger);
    return Text.rich(TextSpan(children: [
      WidgetSpan(alignment: PlaceholderAlignment.middle, child: Icon(diff > 0 ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 14, color: color ?? context.mutedText)),
      TextSpan(text: ' $amount ', style: style?.copyWith(color: color, fontWeight: FontWeight.w600)),
      TextSpan(text: '${diff > 0 ? 'more' : 'less'} than $comparedWith'),
    ]), style: style);
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.value, required this.selected, required this.onTap});

  final MetricValue value;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      selected: selected,
      child: AppCard(
        onTap: onTap,
        accent: selected ? context.accentOf(value.metric.module) : null,
        padding: const EdgeInsets.all(Spacing.md),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(value.metric.label, style: text.titleSmall),
              ChangeText(value: value, comparedWith: 'before'),
            ]),
          ),
          Text(value.metric.format(value.value!), style: text.titleMedium),
        ]),
      ),
    );
  }
}
