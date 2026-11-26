import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/invest.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/widgets.dart';

/// Month-end portfolio value derived from recorded trades and prices, with per-month returns and the largest drawdown.
class ValueHistoryScreen extends ConsumerStatefulWidget {
  const ValueHistoryScreen({super.key});

  @override
  ConsumerState<ValueHistoryScreen> createState() => _ValueHistoryScreenState();
}

class _ValueHistoryScreenState extends ConsumerState<ValueHistoryScreen> {
  int _months = 12;

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Value history')),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          if (s[EntityType.investmentTransaction].isEmpty) {
            return const EmptyState(
              icon: Icons.show_chart_rounded,
              title: 'No history yet',
              message: 'Record your purchases and prices. Month-end values are worked out from the trades and prices you record – nothing is estimated.',
            );
          }
          return _body(context, s, PortfolioHistory.of(s, AppTime.today(), months: _months));
        },
      ),
    );
  }

  Widget _body(BuildContext context, DataSnapshot s, PortfolioHistoryResult h) {
    final text = Theme.of(context).textTheme;
    final c = context.accentOf(AppModule.finance);
    final known = h.periods.where((p) => p.gainMinor != null).toList();
    final missing = h.points.where((p) => p.unpricedHoldings > 0).toList();
    return ListView(padding: Spacing.page, children: [
      Wrap(spacing: Spacing.sm, children: [
        for (final m in const [12, 24, 60])
          ChoiceChip(label: Text('$m months'), selected: _months == m, onSelected: (_) => setState(() => _months = m)),
      ]),
      const SizedBox(height: Spacing.md),
      StatGrid(children: [
        StatTile(label: 'Value today', value: MoneyFmt.format(h.points.last.valueMinor), icon: Icons.account_balance_wallet_outlined, color: c,
            caption: h.points.last.unpricedHoldings > 0 ? '${h.points.last.unpricedHoldings} at cost' : null),
        StatTile(
          label: 'Market gain (measured months)',
          value: known.isEmpty ? '—' : MoneyFmt.format(known.fold(0, (a, p) => a + p.gainMinor!), signed: true),
          icon: Icons.trending_up_rounded,
          caption: '${known.length} of ${h.periods.length} period(s)',
        ),
        StatTile(
          label: 'Largest drawdown',
          value: h.maxDrawdownBps == null ? '—' : InvestMath.formatBps(h.maxDrawdownBps),
          icon: Icons.trending_down_rounded,
          caption: h.troughDate == null ? (h.maxDrawdownBps == 0 ? 'No fall from a peak' : 'Not measurable') : '${DateFmt.shortDate(h.peakDate!)} → ${DateFmt.shortDate(h.troughDate!)}',
        ),
      ]),
      if (missing.isNotEmpty) ...[
        const SizedBox(height: Spacing.md),
        AppCard(
          accent: AppColors.warning,
          child: Text(
            '${missing.length} date(s) have a holding without a recorded price – those holdings are shown at cost and the affected months are left out of returns and drawdown. '
            'Add a price for the month end (for example from your statement) to include them.',
            style: text.bodySmall,
          ),
        ),
      ],
      const SectionHeader('Month by month'),
      for (final p in h.periods.reversed) _PeriodRow(p, h.points.firstWhere((x) => x.date == p.to)),
      const SizedBox(height: Spacing.md),
      Text('${PortfolioHistory.method} Not investment advice.', style: text.bodySmall),
      const SizedBox(height: Spacing.xl),
    ]);
  }
}

class _PeriodRow extends StatelessWidget {
  const _PeriodRow(this.p, this.end);
  final HistoryPeriod p;
  final ValuationPoint end;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final r = p.returnBps;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text('${DateFmt.date(p.to)} · ${MoneyFmt.format(p.endMinor)}'),
      subtitle: Text(
        [
          if (p.netFlowMinor != 0) '${p.netFlowMinor > 0 ? 'added' : 'withdrawn'} ${MoneyFmt.format(p.netFlowMinor.abs())}',
          if (p.gainMinor != null) 'market ${MoneyFmt.format(p.gainMinor!, signed: true)}' else 'not measurable – holding without a price',
          if (end.staleHoldings > 0) '${end.staleHoldings} stale price(s)',
        ].join(' · '),
        style: text.bodySmall,
      ),
      trailing: Text(r == null ? '—' : InvestMath.formatBps(r, signed: true),
          style: text.titleSmall?.copyWith(color: r == null ? null : (r < 0 ? AppColors.danger : context.accentOf(AppModule.finance)))),
    );
  }
}
