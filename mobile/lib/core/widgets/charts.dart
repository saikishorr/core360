import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';
import '../utils/formatters.dart';
import 'widgets.dart';

/// How the axis of a chart is divided and labelled.
enum ChartScale {
  plain,
  minutes,
  money,
  percent;

  /// A round step that gives about four grid lines for values up to [range].
  double step(double range) {
    if (range <= 0) return 1;
    final raw = range / 4;
    double pick(List<double> steps) => steps.firstWhere((s) => s >= raw, orElse: () => _nice(raw));
    return switch (this) {
      plain => math.max(1, _nice(raw)),
      minutes => pick(const [10, 15, 30, 60, 120, 180, 300, 600, 1200, 1800, 3000, 6000, 12000]),
      money => math.max(100, _nice(raw)),
      percent => pick(const [0.05, 0.1, 0.2, 0.25, 0.5, 1]),
    };
  }

  static double _nice(double v) {
    final base = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
    final m = v / base;
    return base * (m <= 1 ? 1 : m <= 2 ? 2 : m <= 5 ? 5 : 10);
  }

  static final _rupees = NumberFormat.compactCurrency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);

  String tick(double v) => switch (this) {
        plain => NumberFormat.compact().format(v),
        minutes => DateFmt.duration(v.round()),
        money => _rupees.format(v / 100),
        percent => '${(v * 100).round()}%',
      };
}

/// One value of a series. [label] is the short axis label, [title] the full name of the period. A null [value] means
/// there was nothing to measure; it is drawn as a gap, never as zero.
typedef ChartPoint = ({String label, String title, num? value});

/// One measure over time as columns, with tap tooltips and the exact values on request.
class PeriodBars extends StatefulWidget {
  const PeriodBars({super.key, required this.name, required this.points, required this.format, required this.color, required this.scale, this.running = false, this.height = 180});

  /// What is measured; used by screen readers.
  final String name;
  final List<ChartPoint> points;
  final String Function(num value) format;
  final Color color;
  final ChartScale scale;

  /// The last period is not over yet; its column is lighter.
  final bool running;
  final double height;

  @override
  State<PeriodBars> createState() => _PeriodBarsState();
}

class _PeriodBarsState extends State<PeriodBars> {
  bool _table = false;

  @override
  Widget build(BuildContext context) {
    final points = widget.points;
    final values = points.map((p) => p.value).whereType<num>().toList();
    final text = Theme.of(context).textTheme;
    if (values.isEmpty) return Padding(padding: const EdgeInsets.symmetric(vertical: Spacing.lg), child: Text('Nothing recorded in these periods.', style: text.bodySmall));
    final top = math.max(0, values.reduce(math.max)).toDouble();
    final bottom = math.min(0, values.reduce(math.min)).toDouble();
    final step = widget.scale.step(top - bottom);
    final hi = top == 0 ? (bottom == 0 ? step : 0.0) : (top / step).ceil() * step;
    final lo = (bottom / step).floor() * step;
    final axis = text.labelSmall?.copyWith(color: context.mutedText);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(
        label: '${widget.name}. ${[for (final p in points) '${p.title}: ${p.value == null ? 'no data' : widget.format(p.value!)}'].join(', ')}',
        child: ExcludeSemantics(
          child: SizedBox(
            height: widget.height,
            child: LayoutBuilder(builder: (context, box) {
              const axisWidth = 46.0;
              final slot = (box.maxWidth - axisWidth) / points.length;
              // Only as many labels as fit side by side, counted from the newest.
              final every = math.max(1, (44 / slot).ceil());
              return BarChart(
                duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : Motion.normal,
                BarChartData(
                  minY: lo,
                  maxY: hi,
                  gridData: FlGridData(drawVerticalLine: false, horizontalInterval: step, getDrawingHorizontalLine: (_) => FlLine(color: context.borderColor, strokeWidth: 1)),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: axisWidth,
                        interval: step,
                        getTitlesWidget: (v, meta) => SideTitleWidget(meta: meta, child: Text(widget.scale.tick(v), style: axis, maxLines: 1)),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 24,
                        getTitlesWidget: (v, meta) {
                          final i = v.toInt();
                          if (i < 0 || i >= points.length || (points.length - 1 - i) % every != 0) return const SizedBox.shrink();
                          return SideTitleWidget(meta: meta, child: Text(points[i].label, style: axis, maxLines: 1));
                        },
                      ),
                    ),
                  ),
                  barTouchData: BarTouchData(
                    touchExtraThreshold: EdgeInsets.symmetric(horizontal: slot / 2, vertical: widget.height),
                    touchTooltipData: BarTouchTooltipData(
                      fitInsideHorizontally: true,
                      fitInsideVertically: true,
                      getTooltipColor: (_) => Theme.of(context).colorScheme.inverseSurface,
                      getTooltipItem: (group, _, _, _) {
                        final p = points[group.x];
                        final on = Theme.of(context).colorScheme.onInverseSurface;
                        return p.value == null
                            ? null
                            : BarTooltipItem(widget.format(p.value!), text.titleSmall!.copyWith(color: on), children: [TextSpan(text: '\n${p.title}', style: text.bodySmall?.copyWith(color: on))]);
                      },
                    ),
                  ),
                  barGroups: [
                    for (final (i, p) in points.indexed)
                      BarChartGroupData(x: i, barRods: [
                        BarChartRodData(
                          toY: p.value?.toDouble() ?? 0,
                          width: math.min(24, slot * 0.6),
                          color: p.value == null
                              ? Colors.transparent
                              : widget.running && i == points.length - 1
                                  ? widget.color.withValues(alpha: 0.5)
                                  : widget.color,
                          borderRadius: (p.value ?? 0) < 0 ? const BorderRadius.vertical(bottom: Radius.circular(4)) : const BorderRadius.vertical(top: Radius.circular(4)),
                        ),
                      ]),
                  ],
                ),
              );
            }),
          ),
        ),
      ),
      Row(children: [
        TextButton(onPressed: () => setState(() => _table = !_table), child: Text(_table ? 'Hide values' : 'Show values')),
        if (widget.running) Expanded(child: Text('Lighter: not over yet', textAlign: TextAlign.end, style: text.bodySmall)),
      ]),
      if (_table)
        for (final p in points.reversed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              Expanded(child: Text(p.title, style: text.bodyMedium)),
              Text(p.value == null ? 'No data' : widget.format(p.value!), style: text.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
            ]),
          ),
    ]);
  }
}

typedef RankedBar = ({String label, num value, String text, VoidCallback? onTap});

/// Compares the parts of something: one bar per part on a common baseline, with its figure beside the name.
class RankedBars extends StatelessWidget {
  const RankedBars({super.key, required this.rows, required this.color});

  final List<RankedBar> rows;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final longest = rows.fold<num>(0, (a, r) => math.max(a, r.value.abs()));
    return Column(children: [
      for (final r in rows)
        InkWell(
          onTap: r.onTap,
          borderRadius: BorderRadius.circular(Radii.sm),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(r.label, style: text.bodyMedium, maxLines: 1, overflow: TextOverflow.ellipsis)),
                const SizedBox(width: Spacing.sm),
                Text(r.text, style: text.titleSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
              ]),
              const SizedBox(height: 6),
              FractionallySizedBox(
                widthFactor: longest == 0 ? 0 : (r.value.abs() / longest).clamp(0.0, 1.0).toDouble(),
                child: Container(height: 8, decoration: BoxDecoration(color: color, borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)))),
              ),
            ]),
          ),
        ),
    ]);
  }
}

/// A ratio against a limit: name, figure, bar and what the limit means.
class MeterRow extends StatelessWidget {
  const MeterRow({super.key, required this.label, required this.value, required this.fraction, required this.color, this.note});

  final String label;
  final String value;

  /// Filled part of the bar, 0 to 1; null when it cannot be calculated.
  final double? fraction;
  final Color color;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.sm),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: Text(label, style: text.bodyMedium)), Text(value, style: text.titleSmall)]),
        const SizedBox(height: 6),
        ProgressLine(value: (fraction ?? 0).clamp(0.0, 1.0), color: color, label: label),
        if (note != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(note!, style: text.bodySmall)),
      ]),
    );
  }
}

/// Income and expenses side by side. Emerald and amber stay apart for red-green colour blindness, red and green do not.
Color incomeColor(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? const Color(0xFF10B981) : AppColors.financeGreen;
Color expenseColor(BuildContext context) => AppColors.warning;

/// Names the series of a chart with two or more of them.
class ChartLegend extends StatelessWidget {
  const ChartLegend(this.series, {super.key});

  final List<(Color, String)> series;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: Wrap(spacing: Spacing.lg, runSpacing: 4, children: [
          for (final (color, label) in series)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
              const SizedBox(width: 6),
              Text(label, style: Theme.of(context).textTheme.labelMedium),
            ]),
        ]),
      );
}
