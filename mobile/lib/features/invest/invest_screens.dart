import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/invest.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import 'invest_history_screen.dart';
import 'invest_import_screen.dart';
import 'invest_journal_screens.dart';
import 'invest_paper_screens.dart';
import 'invest_watch_screens.dart';

final investRoutes = <RouteBase>[
  GoRoute(path: '/invest', builder: (_, _) => const InvestHubScreen()),
  GoRoute(path: '/invest/holdings', builder: (_, _) => const HoldingsScreen()),
  GoRoute(path: '/invest/holding/:account/:instrument', builder: (_, s) => HoldingScreen(accountId: s.pathParameters['account']!, instrumentId: s.pathParameters['instrument']!)),
  GoRoute(path: '/invest/instruments', builder: (_, _) => const InstrumentsScreen()),
  GoRoute(path: '/invest/instruments/:id', builder: (_, s) => InstrumentScreen(id: s.pathParameters['id']!)),
  GoRoute(path: '/invest/accounts', builder: (_, _) => const InvestmentAccountsScreen()),
  GoRoute(path: '/invest/transactions', builder: (_, _) => const InvestmentTransactionsScreen()),
  GoRoute(path: '/invest/sips', builder: (_, _) => const SipsScreen()),
  GoRoute(path: '/invest/sip-calculator', builder: (_, _) => const SipCalculatorScreen()),
  GoRoute(path: '/invest/paper', builder: (_, _) => const PaperPortfoliosScreen()),
  GoRoute(path: '/invest/paper/:id', builder: (_, s) => PaperPortfolioScreen(id: s.pathParameters['id']!)),
  GoRoute(path: '/invest/history', builder: (_, _) => const ValueHistoryScreen()),
  GoRoute(path: '/invest/data-sources', builder: (_, _) => const DataSourcesScreen()),
  GoRoute(path: '/invest/import', builder: (_, _) => const InvestImportScreen()),
  GoRoute(path: '/invest/watchlists', builder: (_, _) => const WatchlistsScreen()),
  GoRoute(path: '/invest/alerts', builder: (_, _) => const PriceAlertsScreen()),
  GoRoute(path: '/invest/journal', builder: (_, _) => const JournalScreen()),
  GoRoute(path: '/invest/journal/:id', builder: (_, s) => ResearchNoteScreen(id: s.pathParameters['id']!)),
];

/// Shown on every Invest360 screen that presents figures.
const investDisclaimer = 'Personal tracking and research tool. Figures come from your records and the sources shown; nothing here is investment advice or a promise of returns.';

const _freshnessLabels = {
  PriceFreshness.current: 'Current',
  PriceFreshness.stale: 'Stale',
  PriceFreshness.outdated: 'Outdated',
  PriceFreshness.unavailable: 'No price',
};

const _basisLabels = {'manual': 'manual price', 'nav': 'published NAV', 'endOfDay': 'end of day', 'delayed': 'delayed', 'realTime': 'real-time'};

const assetClassLabels = {'equity': 'Stocks', 'etf': 'ETFs', 'mutualFund': 'Mutual funds', 'bond': 'Bonds', 'reit': 'REITs / InvITs', 'other': 'Other'};

const txTypeLabels = {'buy': 'Buy', 'sell': 'Sell', 'dividend': 'Dividend', 'split': 'Split', 'bonus': 'Bonus'};

Color freshnessColor(PriceFreshness f) => switch (f) {
      PriceFreshness.current => AppColors.success,
      PriceFreshness.stale => AppColors.warning,
      _ => AppColors.danger,
    };

/// "Gain ₹1,080 (+17.65 %)" – colour is never the only signal.
String gainText(int minor, int? bps) => '${minor >= 0 ? 'Gain' : 'Loss'} ${MoneyFmt.format(minor.abs())}${bps == null ? '' : ' (${InvestMath.formatBps(bps, signed: true)})'}';

String priceCaption(Json? price) {
  if (price == null) return 'No price recorded – valued at cost';
  return '${InvestMath.formatPrice(price.integer('priceE4'))} · ${_basisLabels[price['basis']] ?? price.str('basis')} · ${price.str('source')} · ${DateFmt.date(price.date('priceDate')!)}';
}

class InvestHubScreen extends ConsumerWidget {
  const InvestHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    final c = context.accentOf(AppModule.finance);
    return Scaffold(
      appBar: AppBar(title: const Text('Invest360'), actions: [
        IconButton(tooltip: 'Data sources', icon: const Icon(Icons.dataset_outlined), onPressed: () => context.push('/invest/data-sources')),
        IconButton(tooltip: 'Investment profile', icon: const Icon(Icons.tune_rounded), onPressed: () => _openProfile(context, snap.value)),
      ]),
      floatingActionButton: snap.value == null ? null : FloatingActionButton.extended(
        onPressed: () => _newTransaction(context, snap.value!),
        backgroundColor: c,
        foregroundColor: context.onAccent,
        icon: const Icon(Icons.add),
        label: const Text('Transaction'),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          if (s[EntityType.investmentAccount].isEmpty && s[EntityType.investmentTransaction].isEmpty) {
            return EmptyState(
              icon: Icons.candlestick_chart_outlined,
              title: 'Invest360',
              message: 'Track stocks, ETFs, mutual funds and SIPs from Groww, NJ Wealth or any platform. Start with the account or folio that holds them – holdings, '
                  'returns and allocation are calculated from the transactions you record.',
              actionLabel: 'Add investment account',
              onAction: () => openEditor(context, EntityType.investmentAccount),
            );
          }
          final v = PortfolioView.of(s, AppTime.today());
          final t = v.totals;
          return RefreshIndicator(
            onRefresh: () => ref.read(syncEngineProvider).sync(force: true),
            child: ListView(padding: Spacing.page, children: [
              Text(investDisclaimer, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: Spacing.md),
              StatGrid(children: [
                StatTile(
                  label: 'Current value',
                  value: MoneyFmt.format(t.valueMinor, compact: true),
                  icon: Icons.account_balance_wallet_outlined,
                  color: c,
                  caption: t.unpricedHoldings > 0 ? '${t.unpricedHoldings} at cost (no price)' : '${t.openHoldings} holding(s)',
                ),
                StatTile(label: 'Invested (cost)', value: MoneyFmt.format(t.costMinor, compact: true), icon: Icons.input_rounded, color: context.accentOf(AppModule.platform), caption: 'Charges ${MoneyFmt.format(t.chargesMinor, compact: true)}'),
                StatTile(
                  label: 'Unrealised',
                  value: MoneyFmt.format(t.unrealizedMinor, compact: true, signed: true),
                  icon: t.unrealizedMinor >= 0 ? Icons.trending_up_rounded : Icons.trending_down_rounded,
                  color: t.unrealizedMinor >= 0 ? AppColors.success : AppColors.danger,
                  caption: gainText(t.unrealizedMinor, v.unrealizedBps()),
                ),
                StatTile(
                  label: 'Realised + dividends',
                  value: MoneyFmt.format(t.realizedMinor + t.dividendsMinor, compact: true, signed: true),
                  icon: Icons.savings_outlined,
                  color: t.realizedMinor + t.dividendsMinor >= 0 ? AppColors.success : AppColors.danger,
                  caption: 'Dividends ${MoneyFmt.format(t.dividendsMinor, compact: true)}',
                ),
                StatTile(
                  label: 'Since previous price',
                  value: MoneyFmt.format(t.changeMinor, compact: true, signed: true),
                  icon: Icons.swap_vert_rounded,
                  color: t.changeMinor >= 0 ? AppColors.success : AppColors.danger,
                  caption: 'Not a live market move',
                ),
                StatTile(
                  label: 'XIRR (annualised)',
                  value: t.xirr == null ? '—' : InvestMath.formatBps((t.xirr! * 10000).round(), signed: true),
                  icon: Icons.percent_rounded,
                  color: AppColors.info,
                  caption: t.xirr == null ? 'Not available' : 'Money-weighted, from your cash flows',
                ),
              ]),
              _DataNotes(view: v),
              if (v.alerts.isNotEmpty) ...[
                const SectionHeader('Exposure alerts', icon: Icons.warning_amber_rounded),
                for (final a in v.alerts)
                  AppCard(
                    accent: AppColors.warning,
                    child: Text('${a.kind == 'sector' ? 'Sector' : 'Holding'} “${a.key}” is ${InvestMath.formatBps(a.weightBps)} of the portfolio – above your ${InvestMath.formatBps(a.limitBps)} limit.'),
                  ),
              ],
              SectionHeader('Holdings', action: 'All', onAction: () => context.push('/invest/holdings')),
              if (v.open.isEmpty) Text('No open holdings yet – record a purchase.', style: Theme.of(context).textTheme.bodySmall),
              for (final h in v.open.take(8)) HoldingTile(view: v, holding: h),
              if (v.open.isNotEmpty) ...[
                const SectionHeader('Asset allocation'),
                AllocationCard(rows: [for (final a in v.byAssetClass) (assetClassLabels[a.$1] ?? a.$1, a.$2, a.$3)]),
                const SectionHeader('Sector allocation'),
                AllocationCard(rows: v.bySector),
                const SectionHeader('Market cap'),
                AllocationCard(rows: [for (final a in v.byMarketCap) (a.$1 == 'unknown' ? 'Not set' : '${a.$1[0].toUpperCase()}${a.$1.substring(1)} cap', a.$2, a.$3)]),
              ],
              SectionHeader('SIPs', action: 'Manage', onAction: () => context.push('/invest/sips')),
              _SipSummary(view: v),
              const SectionHeader('Market indices'),
              AppCard(
                child: Text('NIFTY 50, SENSEX, NIFTY Midcap and Smallcap: unavailable – no licensed exchange data source is connected. Core360 does not scrape or estimate index values.',
                    style: Theme.of(context).textTheme.bodySmall),
              ),
              const SectionHeader('Manage'),
              StatGrid(children: [
                HubTile(icon: Icons.pie_chart_outline_rounded, label: 'Holdings', caption: '${t.openHoldings} open', color: c, onTap: () => context.push('/invest/holdings')),
                HubTile(icon: Icons.show_chart_rounded, label: 'Value history', caption: 'Month-end values', color: c, onTap: () => context.push('/invest/history')),
                HubTile(icon: Icons.receipt_long_outlined, label: 'Transactions', caption: '${s[EntityType.investmentTransaction].length} recorded', color: c, onTap: () => context.push('/invest/transactions')),
                HubTile(icon: Icons.category_outlined, label: 'Instruments', caption: '${s[EntityType.instrument].length} saved', color: c, onTap: () => context.push('/invest/instruments')),
                HubTile(icon: Icons.account_balance_outlined, label: 'Accounts & folios', caption: '${s[EntityType.investmentAccount].length}', color: c, onTap: () => context.push('/invest/accounts')),
                HubTile(icon: Icons.event_repeat_rounded, label: 'SIPs', caption: '${MoneyFmt.format(v.sipMonthlyCommitment, compact: true)}/mo', color: c, onTap: () => context.push('/invest/sips')),
                HubTile(icon: Icons.calculate_outlined, label: 'SIP calculator', caption: 'Assumption-based', color: c, onTap: () => context.push('/invest/sip-calculator')),
                HubTile(
                  icon: Icons.menu_book_outlined,
                  label: 'Research journal',
                  caption: switch (s[EntityType.researchNote].where((n) => JournalMath.reviewDue(n, AppTime.today())).length) { 0 => '${s[EntityType.researchNote].length} note(s)', final n => '$n review(s) due' },
                  color: c,
                  onTap: () => context.push('/invest/journal'),
                ),
                HubTile(icon: Icons.science_outlined, label: 'Paper portfolios', caption: '${s[EntityType.paperPortfolio].length} · notional', color: c, onTap: () => context.push('/invest/paper')),
                HubTile(icon: Icons.visibility_outlined, label: 'Watchlists', caption: '${s[EntityType.watchlistItem].length} followed', color: c, onTap: () => context.push('/invest/watchlists')),
                HubTile(
                  icon: Icons.notifications_active_outlined,
                  label: 'Price alerts',
                  caption: switch (AlertMath.states(s[EntityType.priceAlert], s[EntityType.pricePoint]).where((x) => x.$2.fired).length) { 0 => '${s[EntityType.priceAlert].length} set', final n => '$n triggered' },
                  color: c,
                  onTap: () => context.push('/invest/alerts'),
                ),
                HubTile(icon: Icons.upload_file_outlined, label: 'Import & reconcile', caption: 'CSV / Excel', color: c, onTap: () => context.push('/invest/import')),
                HubTile(icon: Icons.dataset_outlined, label: 'Data sources', caption: 'NAV refresh', color: c, onTap: () => context.push('/invest/data-sources')),
              ]),
              const SizedBox(height: 88),
            ]),
          );
        },
      ),
    );
  }
}

void _openProfile(BuildContext context, DataSnapshot? s) {
  final existing = s?[EntityType.investmentProfile].firstOrNull;
  openEditor(context, EntityType.investmentProfile, id: existing?.id);
}

void _newTransaction(BuildContext context, DataSnapshot s, {String? accountId, String? instrumentId, String? txType}) {
  final accounts = s[EntityType.investmentAccount].where((a) => a['isArchived'] != true).toList();
  final account = accountId ?? (accounts.length == 1 ? accounts.first.id : null);
  final cash = account == null ? null : s.byId(EntityType.investmentAccount, account)?['cashAccountId'];
  openEditor(context, EntityType.investmentTransaction, initial: {
    'investmentAccountId': ?account,
    'instrumentId': ?instrumentId,
    'txType': ?txType,
    'cashAccountId': ?cash,
  });
}

class _DataNotes extends StatelessWidget {
  const _DataNotes({required this.view});

  final PortfolioView view;

  @override
  Widget build(BuildContext context) {
    final t = view.totals;
    final notes = [
      if (t.unpricedHoldings > 0) '${t.unpricedHoldings} holding(s) have no recorded price and are shown at cost.',
      if (t.staleHoldings > 0) '${t.staleHoldings} holding(s) use a price older than 4 days.',
      ?t.xirrNote,
    ];
    if (notes.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.md),
      child: AppCard(
        accent: AppColors.info,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final n in notes) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text('• $n', style: Theme.of(context).textTheme.bodySmall)),
        ]),
      ),
    );
  }
}

class HoldingTile extends StatelessWidget {
  const HoldingTile({super.key, required this.view, required this.holding});

  final PortfolioView view;
  final HoldingView holding;

  @override
  Widget build(BuildContext context) {
    final h = holding;
    final inst = view.instruments[h.instrumentId];
    final bps = h.unrealizedMinor == null ? null : InvestMath.returnBps(h.unrealizedMinor!, h.position.costMinor);
    return RecordTile(
      leading: Icon(inst?['assetClass'] == 'mutualFund' ? Icons.pie_chart_outline_rounded : Icons.show_chart_rounded, color: freshnessColor(h.freshness)),
      title: view.name(h.instrumentId),
      subtitle: [
        '${InvestMath.formatQuantity(h.position.quantityE4)} units',
        view.accounts[h.accountId]?.str('name') ?? 'Account',
        if (h.isOpen) '${InvestMath.formatBps(view.weightBps(h))} of portfolio',
        _freshnessLabels[h.freshness]!,
        if (h.position.issues.isNotEmpty) 'Needs review',
      ].join(' · '),
      trailing: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
        AmountText(h.isOpen ? h.valueMinor : h.position.realizedMinor),
        if (h.unrealizedMinor != null)
          Text(gainText(h.unrealizedMinor!, bps), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: h.unrealizedMinor! >= 0 ? AppColors.success : AppColors.danger))
        else if (h.isOpen)
          Text('at cost', style: Theme.of(context).textTheme.bodySmall),
      ]),
      onTap: () => context.push('/invest/holding/${h.accountId}/${h.instrumentId}'),
    );
  }
}

class AllocationCard extends StatelessWidget {
  const AllocationCard({super.key, required this.rows});

  final List<(String, int, int)> rows;

  @override
  Widget build(BuildContext context) => AppCard(
        child: Column(children: [
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(r.$1, style: Theme.of(context).textTheme.bodyMedium)),
                  Text('${InvestMath.formatBps(r.$3)} · ${MoneyFmt.format(r.$2, compact: true)}', style: Theme.of(context).textTheme.bodySmall),
                ]),
                const SizedBox(height: 4),
                ProgressLine(value: r.$3 / 10000, color: context.accentOf(AppModule.finance)),
              ]),
            ),
        ]),
      );
}

class _SipSummary extends StatelessWidget {
  const _SipSummary({required this.view});

  final PortfolioView view;

  @override
  Widget build(BuildContext context) {
    final rows = view.sipRows.where((r) => r.next != null).take(4).toList();
    final missed = view.sipRows.fold(0, (a, r) => a + r.notRecorded);
    return AppCard(
      onTap: () => context.push('/invest/sips'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${MoneyFmt.format(view.sipMonthlyCommitment)} committed per month', style: Theme.of(context).textTheme.titleSmall),
        if (missed > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('$missed instalment(s) in the last year have no recorded purchase – check for failed debits.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.warning)),
          ),
        if (rows.isEmpty) Text('No active SIPs.', style: Theme.of(context).textTheme.bodySmall),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('${DateFmt.day(r.next!)} · ${view.name(r.plan.str('instrumentId'))} · ${MoneyFmt.format(r.amount ?? 0)}', style: Theme.of(context).textTheme.bodySmall),
          ),
      ]),
    );
  }
}

class HoldingsScreen extends ConsumerStatefulWidget {
  const HoldingsScreen({super.key});

  @override
  ConsumerState<HoldingsScreen> createState() => _HoldingsScreenState();
}

class _HoldingsScreenState extends ConsumerState<HoldingsScreen> {
  bool _closed = false;

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Holdings')),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final v = PortfolioView.of(s, AppTime.today());
          final list = _closed ? v.result.holdings.where((h) => !h.isOpen).toList() : v.open;
          return ListView(padding: Spacing.page, children: [
            SegmentedButton<bool>(
              segments: const [ButtonSegment(value: false, label: Text('Open')), ButtonSegment(value: true, label: Text('Closed'))],
              selected: {_closed},
              onSelectionChanged: (x) => setState(() => _closed = x.first),
            ),
            const SizedBox(height: Spacing.md),
            if (list.isEmpty) EmptyState(icon: Icons.pie_chart_outline_rounded, title: _closed ? 'No closed holdings' : 'No open holdings', message: 'Holdings appear when you record transactions.'),
            for (final h in list) HoldingTile(view: v, holding: h),
          ]);
        },
      ),
    );
  }
}

class HoldingScreen extends ConsumerWidget {
  const HoldingScreen({super.key, required this.accountId, required this.instrumentId});

  final String accountId;
  final String instrumentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: Text(snap.value?.byId(EntityType.instrument, instrumentId)?.str('name') ?? 'Holding'), actions: [
        IconButton(tooltip: 'Instrument details', icon: const Icon(Icons.info_outline), onPressed: () => context.push('/invest/instruments/$instrumentId')),
      ]),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final v = PortfolioView.of(s, AppTime.today());
          final h = v.result.holdings.where((x) => x.accountId == accountId && x.instrumentId == instrumentId).firstOrNull;
          if (h == null) return const EmptyState(icon: Icons.search_off_rounded, title: 'No transactions', message: 'This holding has no transactions.');
          final p = h.position;
          final text = Theme.of(context).textTheme;
          final txs = InvestMath.ordered(h.transactions).reversed.toList();
          return ListView(padding: Spacing.page, children: [
            AppCard(
              accent: freshnessColor(h.freshness),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(priceCaption(h.price), style: text.bodySmall)),
                  Pill(_freshnessLabels[h.freshness]!, color: freshnessColor(h.freshness)),
                ]),
                if (h.freshness != PriceFreshness.current)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(h.isPriced ? 'This price is not current – values below may be out of date.' : 'Add a price to see its market value; until then it is shown at cost.', style: text.bodySmall),
                  ),
              ]),
            ),
            const SizedBox(height: Spacing.md),
            StatGrid(children: [
              StatTile(label: 'Units', value: InvestMath.formatQuantity(p.quantityE4), icon: Icons.numbers_rounded),
              StatTile(label: 'Average cost', value: p.averageCostE4 == null ? '—' : InvestMath.formatPrice(p.averageCostE4!), icon: Icons.price_change_outlined, caption: 'FIFO, charges included'),
              StatTile(label: 'Cost', value: MoneyFmt.format(p.costMinor), icon: Icons.input_rounded),
              StatTile(label: 'Value', value: MoneyFmt.format(h.valueMinor), icon: Icons.account_balance_wallet_outlined, caption: h.isPriced ? null : 'At cost'),
              if (h.unrealizedMinor != null)
                StatTile(
                  label: 'Unrealised',
                  value: MoneyFmt.format(h.unrealizedMinor!, signed: true),
                  icon: h.unrealizedMinor! >= 0 ? Icons.trending_up_rounded : Icons.trending_down_rounded,
                  color: h.unrealizedMinor! >= 0 ? AppColors.success : AppColors.danger,
                  caption: gainText(h.unrealizedMinor!, InvestMath.returnBps(h.unrealizedMinor!, p.costMinor)),
                ),
              StatTile(label: 'Realised', value: MoneyFmt.format(p.realizedMinor, signed: true), icon: Icons.done_all_rounded, color: p.realizedMinor >= 0 ? AppColors.success : AppColors.danger),
              StatTile(label: 'Dividends', value: MoneyFmt.format(p.dividendsMinor), icon: Icons.payments_outlined, caption: 'Net of tax deducted'),
              StatTile(label: 'Charges paid', value: MoneyFmt.format(p.chargesMinor), icon: Icons.receipt_outlined),
            ]),
            if (p.issues.isNotEmpty) ...[
              const SectionHeader('Needs review', icon: Icons.error_outline),
              for (final i in p.issues) AppCard(accent: AppColors.danger, child: Text(i)),
            ],
            const SectionHeader('Actions'),
            Wrap(spacing: Spacing.sm, runSpacing: Spacing.sm, children: [
              for (final type in const ['buy', 'sell', 'dividend', 'split', 'bonus'])
                OutlinedButton(onPressed: () => _newTransaction(context, s, accountId: accountId, instrumentId: instrumentId, txType: type), child: Text(txTypeLabels[type]!)),
              OutlinedButton.icon(onPressed: () => openEditor(context, EntityType.pricePoint, initial: {'instrumentId': instrumentId}), icon: const Icon(Icons.add, size: 18), label: const Text('Price')),
              OutlinedButton.icon(onPressed: () => openEditor(context, EntityType.priceAlert, initial: {'instrumentId': instrumentId}), icon: const Icon(Icons.add_alert_outlined, size: 18), label: const Text('Alert')),
              OutlinedButton.icon(onPressed: () => openEditor(context, EntityType.researchNote, initial: newResearchNote(s, instrumentId)), icon: const Icon(Icons.edit_note_rounded, size: 18), label: const Text('Journal')),
            ]),
            if (p.lots.isNotEmpty) ...[
              const SectionHeader('Open lots (FIFO)'),
              for (final l in p.lots)
                RecordTile(title: '${InvestMath.formatQuantity(l.quantityE4)} units from ${DateFmt.date(l.acquired)}', subtitle: l.costMinor == 0 ? 'Bonus units (zero cost)' : 'Cost ${MoneyFmt.format(l.costMinor)}'),
            ],
            const SectionHeader('Transactions'),
            for (final t in txs) InvestmentTxTile(tx: t, snapshot: s),
            const SizedBox(height: 24),
          ]);
        },
      ),
    );
  }
}

class InvestmentTxTile extends StatelessWidget {
  const InvestmentTxTile({super.key, required this.tx, required this.snapshot});

  final Json tx;
  final DataSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final type = tx.str('txType');
    final date = tx.date('tradeDate');
    final instrument = snapshot.byId(EntityType.instrument, tx['instrumentId'] as String?);
    final detail = switch (type) {
      'buy' || 'sell' => '${InvestMath.formatQuantity(tx.integer('quantityE4'))} units${tx.integer('chargesMinor') > 0 ? ' · charges ${MoneyFmt.format(tx.integer('chargesMinor'))}' : ''}',
      'dividend' => tx.integer('chargesMinor') > 0 ? 'TDS ${MoneyFmt.format(tx.integer('chargesMinor'))}' : 'Dividend',
      _ => '${tx.integer('ratioNew')} for ${tx.integer('ratioOld')}',
    };
    return RecordTile(
      leading: Icon(switch (type) { 'buy' => Icons.south_east_rounded, 'sell' => Icons.north_east_rounded, 'dividend' => Icons.payments_outlined, _ => Icons.call_split_rounded }),
      title: '${txTypeLabels[type] ?? type} · ${instrument?.str('name') ?? 'Instrument'}',
      subtitle: [if (date != null) DateFmt.date(date), detail, if (tx['sipPlanId'] != null) 'SIP', if (tx['cashAccountId'] != null) 'in FinTrack'].join(' · '),
      trailing: type == 'split' || type == 'bonus' ? null : AmountText(tx.integer('amountMinor')),
      onTap: () => openEditor(context, EntityType.investmentTransaction, id: tx.id),
    );
  }
}

class InvestmentTransactionsScreen extends ConsumerWidget {
  const InvestmentTransactionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(snapshotProvider).value;
    return EntityListScreen(
      type: EntityType.investmentTransaction,
      title: 'Investment transactions',
      emptyIcon: Icons.receipt_long_outlined,
      emptyMessage: 'Buys, sells, dividends, splits and bonus issues. Holdings and returns are calculated from these.',
      filters: [for (final e in txTypeLabels.entries) ListFilter(e.value, (t) => t['txType'] == e.key)],
      sort: (a, b) => b.str('tradeDate').compareTo(a.str('tradeDate')),
      tileBuilder: (context, t) => s == null ? const SizedBox.shrink() : InvestmentTxTile(tx: t, snapshot: s),
    );
  }
}

class InvestmentAccountsScreen extends StatelessWidget {
  const InvestmentAccountsScreen({super.key});

  @override
  Widget build(BuildContext context) => EntityListScreen(
        type: EntityType.investmentAccount,
        title: 'Accounts & folios',
        emptyIcon: Icons.account_balance_outlined,
        emptyMessage: 'A demat / broking account (e.g. Groww) or a mutual fund platform or folio (e.g. NJ Wealth, CAMS). Only the last 4 characters of a client code are stored.',
        filters: [ListFilter('Active', (a) => a['isArchived'] != true), ListFilter('Archived', (a) => a['isArchived'] == true)],
        tileBuilder: (context, a) => RecordTile(
          leading: const Icon(Icons.account_balance_outlined),
          title: a.str('name'),
          subtitle: [a.strOrNull('platform'), a.str('kind').humanized, if (a.strOrNull('referenceLast4') != null) '…${a.str('referenceLast4')}'].whereType<String>().join(' · '),
          onTap: () => openEditor(context, EntityType.investmentAccount, id: a.id),
        ),
      );
}

class InstrumentsScreen extends StatelessWidget {
  const InstrumentsScreen({super.key});

  @override
  Widget build(BuildContext context) => EntityListScreen(
        type: EntityType.instrument,
        title: 'Instruments',
        emptyIcon: Icons.category_outlined,
        emptyMessage: 'Stocks, ETFs and fund schemes you hold or follow. Add the AMFI scheme code to a fund to fetch its published NAV.',
        filters: [for (final e in assetClassLabels.entries) ListFilter(e.value, (i) => i['assetClass'] == e.key)],
        tileBuilder: (context, i) => RecordTile(
          leading: Icon(i['assetClass'] == 'mutualFund' ? Icons.pie_chart_outline_rounded : Icons.show_chart_rounded),
          title: i.str('name'),
          subtitle: [
            assetClassLabels[i['assetClass']] ?? i.str('assetClass'),
            if (i.strOrNull('symbol') != null) '${i.str('exchange').toUpperCase()}: ${i.str('symbol')}',
            ?i.strOrNull('isin'),
            if (i.strOrNull('schemeCode') != null) 'AMFI ${i.str('schemeCode')}',
          ].join(' · '),
          onTap: () => context.push('/invest/instruments/${i.id}'),
        ),
      );
}

class InstrumentScreen extends ConsumerWidget {
  const InstrumentScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: Text(snap.value?.byId(EntityType.instrument, id)?.str('name') ?? 'Instrument'), actions: [
        IconButton(tooltip: 'Add to watchlist', icon: const Icon(Icons.visibility_outlined), onPressed: snap.value == null ? null : () => addToWatchlist(context, ref.read(localStoreProvider), snap.value!, id)),
        IconButton(tooltip: 'Price alert', icon: const Icon(Icons.add_alert_outlined), onPressed: () => openEditor(context, EntityType.priceAlert, initial: {'instrumentId': id})),
        IconButton(tooltip: 'New research note', icon: const Icon(Icons.edit_note_rounded), onPressed: snap.value == null ? null : () => openEditor(context, EntityType.researchNote, initial: newResearchNote(snap.value!, id))),
        IconButton(tooltip: 'Edit instrument', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.instrument, id: id)),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => openEditor(context, EntityType.pricePoint, initial: {'instrumentId': id}),
        backgroundColor: context.accentOf(AppModule.finance),
        foregroundColor: context.onAccent,
        icon: const Icon(Icons.add),
        label: const Text('Price'),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final inst = s.byId(EntityType.instrument, id);
          if (inst == null) return const EmptyState(icon: Icons.search_off_rounded, title: 'Not found');
          final prices = s[EntityType.pricePoint].where((p) => p['instrumentId'] == id).toList()..sort((a, b) => b.str('priceDate').compareTo(a.str('priceDate')));
          final text = Theme.of(context).textTheme;
          final ter = inst.intOrNull('expenseRatioBps');
          return ListView(padding: Spacing.page, children: [
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final line in [
                  assetClassLabels[inst['assetClass']] ?? inst.str('assetClass'),
                  if (inst.strOrNull('symbol') != null) '${inst.str('exchange').toUpperCase()} symbol: ${inst.str('symbol')}',
                  if (inst.strOrNull('isin') != null) 'ISIN: ${inst.str('isin')}',
                  if (inst.strOrNull('sector') != null) 'Sector: ${inst.str('sector')}${inst.strOrNull('industry') == null ? '' : ' / ${inst.str('industry')}'}',
                  if (inst.strOrNull('amc') != null) 'AMC: ${inst.str('amc')}',
                  if (inst.strOrNull('schemeCode') != null) 'AMFI scheme code: ${inst.str('schemeCode')}',
                  if (inst.strOrNull('fundPlan') != null) 'Plan: ${inst.str('fundPlan').humanized}${inst.strOrNull('fundOption') == null ? '' : ' · ${inst.str('fundOption').toUpperCase()}'}',
                  if (ter != null) 'Expense ratio: ${InvestMath.formatBps(ter)}',
                  if (inst.strOrNull('exitLoad') != null) 'Exit load: ${inst.str('exitLoad')}',
                ])
                  Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text(line, style: text.bodyMedium)),
              ]),
            ),
            if (inst['assetClass'] == 'mutualFund' && inst.strOrNull('schemeCode') == null)
              Padding(
                padding: const EdgeInsets.only(top: Spacing.sm),
                child: Text('Add the AMFI scheme code to fetch published NAVs automatically.', style: text.bodySmall),
              ),
            const SectionHeader('Price history'),
            if (prices.isEmpty) Text('No prices recorded. Live exchange prices are not connected; add a price from your broker app or contract note.', style: text.bodySmall),
            for (final p in prices.take(60))
              RecordTile(
                title: InvestMath.formatPrice(p.integer('priceE4')),
                subtitle: '${DateFmt.date(p.date('priceDate')!)} · ${_basisLabels[p['basis']] ?? p.str('basis')} · ${p.str('source')}',
                onTap: p['source'] == 'manual' || p['source'] == 'import' ? () => openEditor(context, EntityType.pricePoint, id: p.id) : null,
              ),
            const SizedBox(height: 88),
          ]);
        },
      ),
    );
  }
}

class SipsScreen extends ConsumerWidget {
  const SipsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('SIPs'), actions: [
        IconButton(tooltip: 'SIP calculator', icon: const Icon(Icons.calculate_outlined), onPressed: () => context.push('/invest/sip-calculator')),
      ]),
      floatingActionButton: FloatingActionButton(
        tooltip: 'New SIP',
        onPressed: () => openEditor(context, EntityType.sipPlan),
        backgroundColor: context.accentOf(AppModule.finance),
        foregroundColor: context.onAccent,
        child: const Icon(Icons.add),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          if (s[EntityType.sipPlan].isEmpty) {
            return EmptyState(
              icon: Icons.event_repeat_rounded,
              title: 'No SIPs yet',
              message: 'Add each SIP with its amount and instalment day. Record each debit as a SIP purchase so missed or failed instalments are visible. Your safe-to-spend keeps SIP instalments reserved.',
              actionLabel: 'Add SIP',
              onAction: () => openEditor(context, EntityType.sipPlan),
            );
          }
          final v = PortfolioView.of(s, AppTime.today());
          final text = Theme.of(context).textTheme;
          return ListView(padding: Spacing.page, children: [
            StatGrid(children: [
              StatTile(label: 'Monthly commitment', value: MoneyFmt.format(v.sipMonthlyCommitment), icon: Icons.event_repeat_rounded, color: context.accentOf(AppModule.finance)),
              StatTile(label: 'Active SIPs', value: '${s[EntityType.sipPlan].where((p) => (p['status'] ?? 'active') == 'active').length}', icon: Icons.play_circle_outline),
            ]),
            const SizedBox(height: Spacing.md),
            for (final r in v.sipRows)
              AppCard(
                accent: r.notRecorded > 0 ? AppColors.warning : null,
                onTap: () => openEditor(context, EntityType.sipPlan, id: r.plan.id),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(v.name(r.plan.str('instrumentId')), style: text.titleSmall)),
                    Pill(r.plan.str('status', 'active').humanized),
                  ]),
                  const SizedBox(height: 4),
                  Text(
                    [
                      '${MoneyFmt.format(r.plan.integer('amountMinor'))} ${r.plan.str('frequency')}',
                      if (r.plan.integer('stepUpBps') > 0) 'step-up ${InvestMath.formatBps(r.plan.integer('stepUpBps'))}/yr',
                      if (r.next != null) 'next ${DateFmt.day(r.next!)} (${MoneyFmt.format(r.amount ?? 0)})',
                    ].join(' · '),
                    style: text.bodySmall,
                  ),
                  if (r.notRecorded > 0)
                    Text('${r.notRecorded} instalment(s) in the last 12 months have no recorded purchase.', style: text.bodySmall?.copyWith(color: AppColors.warning)),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () => openEditor(context, EntityType.investmentTransaction, initial: {
                        'investmentAccountId': r.plan['investmentAccountId'],
                        'instrumentId': r.plan['instrumentId'],
                        'txType': 'buy',
                        'sipPlanId': r.plan.id,
                        'amountMinor': r.amount ?? r.plan.integer('amountMinor'),
                        'cashAccountId': r.plan['cashAccountId'],
                      }),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Record instalment'),
                    ),
                  ),
                ]),
              ),
            const SizedBox(height: 88),
          ]);
        },
      ),
    );
  }
}

class SipCalculatorScreen extends StatefulWidget {
  const SipCalculatorScreen({super.key});

  @override
  State<SipCalculatorScreen> createState() => _SipCalculatorScreenState();
}

class _SipCalculatorScreenState extends State<SipCalculatorScreen> {
  final _monthly = TextEditingController(text: '10000');
  final _years = TextEditingController(text: '10');
  final _stepUp = TextEditingController(text: '0');
  final _inflation = TextEditingController(text: '6');
  final _target = TextEditingController();
  final _rates = [TextEditingController(text: '8'), TextEditingController(text: '11'), TextEditingController(text: '14')];

  @override
  void dispose() {
    for (final c in [_monthly, _years, _stepUp, _inflation, _target, ..._rates]) {
      c.dispose();
    }
    super.dispose();
  }

  int? _bps(TextEditingController c) => switch (InvestMath.parseScaled(c.text, decimals: 2)) { final v? => v, null => null };

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final monthly = MoneyFmt.parse(_monthly.text);
    final years = int.tryParse(_years.text.trim());
    final stepUp = _bps(_stepUp);
    final inflation = _bps(_inflation);
    final target = _target.text.trim().isEmpty ? null : MoneyFmt.parse(_target.text);
    final valid = monthly != null && monthly >= 0 && years != null && years >= 1 && years <= 50 && stepUp != null && stepUp <= 10000 && inflation != null && inflation <= 5000;
    Widget field(TextEditingController c, String label, {String? suffix}) => Padding(
          padding: const EdgeInsets.only(bottom: Spacing.sm),
          child: TextField(controller: c, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: label, suffixText: suffix), onChanged: (_) => setState(() {})),
        );
    const names = ['Conservative', 'Moderate', 'Optimistic'];
    return Scaffold(
      appBar: AppBar(title: const Text('SIP calculator')),
      body: ListView(padding: Spacing.page, children: [
        field(_monthly, 'Monthly SIP', suffix: '₹'),
        field(_years, 'Duration', suffix: 'years'),
        field(_stepUp, 'Annual step-up', suffix: '%'),
        field(_inflation, 'Assumed inflation', suffix: '% a year'),
        field(_target, 'Target amount (optional)', suffix: '₹'),
        Text('Assumed annual returns', style: text.titleSmall),
        const SizedBox(height: Spacing.sm),
        Row(children: [
          for (var i = 0; i < 3; i++) ...[
            Expanded(child: field(_rates[i], names[i], suffix: '%')),
            if (i < 2) const SizedBox(width: Spacing.sm),
          ],
        ]),
        if (!valid) Text('Enter an amount, 1–50 years and percentages between 0 and 100.', style: text.bodySmall?.copyWith(color: AppColors.danger)),
        if (valid)
          for (var i = 0; i < 3; i++)
            if (_bps(_rates[i]) case final rate? when rate <= 5000) ...[
              () {
                final p = InvestMath.projectSip(monthly, years * 12, rate, stepUp, inflation);
                final need = target != null && target > 0 ? InvestMath.requiredMonthlySip(target, years * 12, rate, stepUp) : null;
                return AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${names[i]} · assumed ${InvestMath.formatBps(rate)} a year', style: text.titleSmall),
                    const SizedBox(height: Spacing.sm),
                    Text('You invest ${MoneyFmt.format(p.investedMinor)}', style: text.bodyMedium),
                    Text('Estimated growth ${MoneyFmt.format(p.gainMinor, signed: true)}', style: text.bodyMedium),
                    Text('Estimated value ${MoneyFmt.format(p.valueMinor)} (≈ ${MoneyFmt.format(p.realValueMinor)} in today’s money)', style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                    if (p.investedMinor + p.gainMinor > 0) ...[
                      const SizedBox(height: Spacing.sm),
                      ProgressLine(value: p.valueMinor == 0 ? 0 : p.investedMinor / p.valueMinor, color: context.accentOf(AppModule.platform), label: 'Principal share'),
                    ],
                    if (need != null) Text('To reach ${MoneyFmt.format(target!)}: about ${MoneyFmt.format(need)} a month', style: text.bodySmall),
                  ]),
                );
              }(),
              const SizedBox(height: Spacing.sm),
            ],
        const SizedBox(height: Spacing.md),
        Text(
          'Projections assume a constant return, monthly compounding and instalments at the start of each month. Markets do not move in straight lines – '
          'these are assumptions, not expected or guaranteed outcomes. Past returns do not predict future ones.',
          style: text.bodySmall,
        ),
      ]),
    );
  }
}

/// Sources Invest360 can use, with their status. Mirrors `GET /invest/data-sources`.
const deviceDataSources = [
  (id: 'manual', name: 'Manual entry', available: true, status: 'Prices you record, always labelled “manual” with their market date.'),
  (id: 'amfi', name: 'AMFI published NAV', available: true, status: 'End-of-day NAV for each valuation date, fetched by the Core360 server (needs sign-in). Not intraday prices.'),
  (id: 'groww', name: 'Groww Trading API (read-only)', available: false, status: 'Not connected – needs your Groww API subscription and access token. Planned for a later phase; orders are never placed.'),
  (id: 'exchange-vendor', name: 'Licensed NSE/BSE data vendor', available: false, status: 'Not connected – live prices, indices and announcements need a licensed vendor. Unofficial scraping is not used.'),
  (id: 'fundamentals', name: 'Company financial statements', available: false, status: 'Not connected – research scores are not available yet.'),
  (id: 'ipo', name: 'SEBI / exchange IPO filings', available: false, status: 'Not connected – IPO tracking is planned for a later phase.'),
];

class DataSourcesScreen extends ConsumerStatefulWidget {
  const DataSourcesScreen({super.key});

  @override
  ConsumerState<DataSourcesScreen> createState() => _DataSourcesScreenState();
}

class _DataSourcesScreenState extends ConsumerState<DataSourcesScreen> {
  bool _busy = false;
  String? _result;

  Future<void> _refresh() async {
    final api = ref.read(apiClientProvider);
    if (api == null) {
      showSnack(context, 'Sign in to fetch NAVs – they are downloaded by the Core360 server', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final r = (await api.post('/api/v1/invest/nav/refresh', null) as Map).cast<String, dynamic>();
      await ref.read(syncEngineProvider).sync(force: true);
      final problems = [
        for (final i in (r['items'] as List? ?? const []).cast<Map>())
          if (i['outcome'] != 'Updated' && i['outcome'] != 'Already up to date') '${i['name']}: ${i['outcome']}',
      ];
      setState(() => _result = ['${r['updated']} updated, ${r['unchanged']} already current.', ...problems].join('\n'));
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.fieldError('amfi') ?? e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Data sources')),
      body: ListView(padding: Spacing.page, children: [
        Text('Every price shows its source and date. If a source is unavailable Core360 shows the last recorded value with its date – it never substitutes invented prices.', style: text.bodySmall),
        const SizedBox(height: Spacing.md),
        for (final d in deviceDataSources)
          AppCard(
            accent: d.available ? AppColors.success : AppColors.mutedLight,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(d.name, style: text.titleSmall)),
                Pill(d.available ? 'Available' : 'Not connected', color: d.available ? AppColors.success : AppColors.mutedLight),
              ]),
              const SizedBox(height: 4),
              Text(d.status, style: text.bodySmall),
            ]),
          ),
        const SizedBox(height: Spacing.md),
        FilledButton.icon(onPressed: _busy ? null : _refresh, icon: const Icon(Icons.refresh_rounded), label: Text(_busy ? 'Fetching…' : 'Fetch latest published NAVs')),
        if (_result != null) Padding(padding: const EdgeInsets.only(top: Spacing.md), child: Text(_result!, style: text.bodySmall)),
      ]),
    );
  }
}
