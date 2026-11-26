import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/invest.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';

List<Json> _trades(DataSnapshot s, String portfolioId) => s[EntityType.paperTrade].where((t) => t['paperPortfolioId'] == portfolioId && t['isDeleted'] != true).toList();

/// Paper portfolios: practice portfolios with notional cash for testing your own ideas.
class PaperPortfoliosScreen extends ConsumerWidget {
  const PaperPortfoliosScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    final c = context.accentOf(AppModule.finance);
    return Scaffold(
      appBar: AppBar(title: const Text('Paper portfolios')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'New paper portfolio',
        onPressed: () => openEditor(context, EntityType.paperPortfolio),
        backgroundColor: c,
        foregroundColor: context.onAccent,
        child: const Icon(Icons.add),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final portfolios = s[EntityType.paperPortfolio].where((p) => p['isDeleted'] != true).toList()
            ..sort((a, b) => a['isClosed'] == b['isClosed'] ? a.str('name').compareTo(b.str('name')) : (a['isClosed'] == true ? 1 : -1));
          if (portfolios.isEmpty) {
            return EmptyState(
              icon: Icons.science_outlined,
              title: 'Test an idea without real money',
              message: 'A paper portfolio starts with notional cash. Each trade is entered at today\'s price and cannot be backdated or edited later, so the results show how your idea really did. '
                  'Nothing here touches FinTrack, net worth or your real portfolio.',
              actionLabel: 'New paper portfolio',
              onAction: () => openEditor(context, EntityType.paperPortfolio),
            );
          }
          final today = AppTime.today();
          final text = Theme.of(context).textTheme;
          return ListView(padding: Spacing.page, children: [
            for (final p in portfolios)
              Builder(builder: (context) {
                final r = PaperMath.evaluate(p, _trades(s, p.id), s[EntityType.pricePoint], today);
                return AppCard(
                  accent: r.issues.isNotEmpty ? AppColors.warning : null,
                  onTap: () => context.push('/invest/paper/${p.id}'),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.str('name'), style: text.titleSmall),
                        Text(
                          [
                            '${MoneyFmt.format(r.totalMinor)} from ${MoneyFmt.format(r.startingCashMinor)}',
                            '${r.openPositions} position(s)',
                            if (p['isClosed'] == true) 'closed',
                          ].join(' · '),
                          style: text.bodySmall,
                        ),
                      ]),
                    ),
                    Text(InvestMath.formatBps(r.returnBps, signed: true), style: text.titleSmall),
                  ]),
                );
              }),
            const SizedBox(height: Spacing.sm),
            Text(PaperMath.disclaimer, style: text.bodySmall),
            const SizedBox(height: 88),
          ]);
        },
      ),
    );
  }
}

class PaperPortfolioScreen extends ConsumerWidget {
  const PaperPortfolioScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    final c = context.accentOf(AppModule.finance);
    final portfolio = snap.value?[EntityType.paperPortfolio].where((p) => p.id == id).firstOrNull;
    final open = portfolio != null && portfolio['isClosed'] != true;
    return Scaffold(
      appBar: AppBar(title: Text(portfolio?.str('name') ?? 'Paper portfolio'), actions: [
        if (portfolio != null) IconButton(tooltip: 'Edit portfolio', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.paperPortfolio, id: id)),
      ]),
      floatingActionButton: !open
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _pickInstrument(context, snap.value!),
              backgroundColor: c,
              foregroundColor: context.onAccent,
              icon: const Icon(Icons.add),
              label: const Text('Paper trade'),
            ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          if (portfolio == null) return const EmptyState(icon: Icons.science_outlined, title: 'Not found', message: 'This paper portfolio was deleted.');
          final r = PaperMath.evaluate(portfolio, _trades(s, id), s[EntityType.pricePoint], AppTime.today());
          final names = s.index(EntityType.instrument);
          final latest = PortfolioMath.latestPrices(s[EntityType.pricePoint]);
          final text = Theme.of(context).textTheme;
          final trades = _trades(s, id)..sort((a, b) => b.str('tradeDate').compareTo(a.str('tradeDate')));
          String name(String? i) => names[i]?.str('name') ?? 'Instrument';
          return ListView(padding: Spacing.page, children: [
            StatGrid(children: [
              StatTile(label: 'Total (cash + holdings)', value: MoneyFmt.format(r.totalMinor), icon: Icons.account_balance_wallet_outlined, color: c,
                  caption: r.unpricedPositions > 0 ? '${r.unpricedPositions} at cost' : null),
              StatTile(label: 'Gain since start', value: MoneyFmt.format(r.gainMinor, signed: true), icon: Icons.trending_up_rounded, caption: InvestMath.formatBps(r.returnBps, signed: true)),
              StatTile(label: 'Notional cash', value: MoneyFmt.format(r.cashMinor), icon: Icons.savings_outlined, caption: 'of ${MoneyFmt.format(r.startingCashMinor)}'),
            ]),
            if (portfolio.strOrNull('strategy') case final st?) ...[
              const SectionHeader('Idea being tested'),
              Text(st, style: text.bodyMedium),
            ],
            if (r.issues.isNotEmpty) ...[
              const SizedBox(height: Spacing.md),
              AppCard(accent: AppColors.warning, child: Text(r.issues.join('\n'), style: text.bodySmall)),
            ],
            const SectionHeader('Positions'),
            if (r.holdings.every((h) => !h.isOpen)) Text('No open positions.', style: text.bodySmall),
            for (final h in r.holdings.where((h) => h.isOpen))
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(name(h.instrumentId)),
                subtitle: Text('${InvestMath.formatQuantity(h.position.quantityE4)} units · cost ${MoneyFmt.format(h.position.costMinor)}${h.isPriced ? '' : ' · no recorded price (at cost)'}', style: text.bodySmall),
                trailing: Text(h.unrealizedMinor == null ? MoneyFmt.format(h.valueMinor) : MoneyFmt.format(h.unrealizedMinor!, signed: true), style: text.titleSmall),
              ),
            const SectionHeader('Trades'),
            if (trades.isEmpty) Text('No paper trades yet.', style: text.bodySmall),
            for (final t in trades)
              ListTile(
                contentPadding: EdgeInsets.zero,
                onTap: () => openEditor(context, EntityType.paperTrade, id: t.id),
                title: Text('${t.str('side') == 'sell' ? 'Sell' : 'Buy'} ${InvestMath.formatQuantity(t.integer('quantityE4'))} ${name(t.strOrNull('instrumentId'))}'),
                subtitle: Text(
                  [
                    '${DateFmt.date(t.date('tradeDate')!)} at ₹${InvestMath.formatPrice(t.integer('priceE4'))}${t['priceDate'] == null ? ' (typed)' : ' (recorded price)'}',
                    ?t.strOrNull('rationale'),
                  ].join(' · '),
                  style: text.bodySmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Text(switch (PaperMath.sinceEntryBps(t, latest[t['instrumentId']]?.$1)) { null => '—', final b => InvestMath.formatBps(b, signed: true) }, style: text.titleSmall),
              ),
            const SizedBox(height: Spacing.md),
            Text('${PaperMath.disclaimer} Prices are the ones you or the NAV refresh recorded. Not investment advice.', style: text.bodySmall),
            const SizedBox(height: 88),
          ]);
        },
      ),
    );
  }

  Future<void> _pickInstrument(BuildContext context, DataSnapshot s) async {
    final instruments = s[EntityType.instrument].where((i) => i['isDeleted'] != true).toList()..sort((a, b) => a.str('name').compareTo(b.str('name')));
    if (instruments.isEmpty) {
      await openEditor(context, EntityType.instrument);
      return;
    }
    final latest = PortfolioMath.latestPrices(s[EntityType.pricePoint]);
    final picked = await showModalBottomSheet<Json>(
      context: context,
      showDragHandle: true,
      builder: (context) => ListView(shrinkWrap: true, children: [
        for (final i in instruments)
          ListTile(
            title: Text(i.str('name')),
            subtitle: Text(switch (latest[i.id]?.$1) { null => 'No recorded price – you will type one', final p => '₹${InvestMath.formatPrice(p.integer('priceE4'))} on ${DateFmt.date(p.date('priceDate')!)}' }),
            onTap: () => Navigator.of(context).pop(i),
          ),
      ]),
    );
    if (picked == null || !context.mounted) return;
    final p = latest[picked.id]?.$1;
    final recent = p != null && !p.date('priceDate')!.isBefore(AppTime.today().subtract(const Duration(days: 10)));
    await openEditor(context, EntityType.paperTrade, initial: {
      'paperPortfolioId': id,
      'instrumentId': picked.id,
      if (recent) '_price': InvestMath.formatQuantity(p.integer('priceE4')),
      if (recent) '_recordedPriceE4': p.integer('priceE4'),
      if (recent) 'priceDate': p.str('priceDate'),
    });
  }
}
