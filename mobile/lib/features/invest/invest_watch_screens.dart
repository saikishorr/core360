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

/// Latest price on or before [date] (used for "since added" when no price was stored with the item).
Json? priceOnOrBefore(Iterable<Json> prices, String instrumentId, DateTime date) {
  final iso = AppTime.isoDate(date);
  final list = prices.where((p) => p['instrumentId'] == instrumentId && p.str('priceDate').compareTo(iso) <= 0 && p['isDeleted'] != true).toList()
    ..sort((a, b) => b.str('priceDate').compareTo(a.str('priceDate')));
  return list.firstOrNull;
}

/// Plain-language state of an alert at the latest recorded price.
String alertStateText(AlertEvaluation e) {
  if (e.latest == null) return 'No price recorded yet';
  final p = '${InvestMath.formatPrice(e.latest!.integer('priceE4'))} on ${e.latest!.str('priceDate')} (${e.latest!.str('source')})';
  if (e.fired) return 'Triggered by $p';
  if (e.conditionMet) return 'Condition already true at $p – notifies when a new price crosses it again';
  return 'Waiting · latest $p';
}

class WatchlistsScreen extends ConsumerWidget {
  const WatchlistsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    final c = context.accentOf(AppModule.finance);
    return Scaffold(
      appBar: AppBar(title: const Text('Watchlists'), actions: [
        IconButton(tooltip: 'Price alerts', icon: const Icon(Icons.notifications_active_outlined), onPressed: () => context.push('/invest/alerts')),
      ]),
      floatingActionButton: FloatingActionButton(
        tooltip: 'New watchlist',
        onPressed: () => openEditor(context, EntityType.watchlist),
        backgroundColor: c,
        foregroundColor: context.onAccent,
        child: const Icon(Icons.playlist_add_rounded),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final lists = s[EntityType.watchlist].toList()..sort((a, b) => a.str('name').compareTo(b.str('name')));
          if (lists.isEmpty) {
            return EmptyState(
              icon: Icons.visibility_outlined,
              title: 'No watchlists yet',
              message: 'Follow instruments you are researching – with their latest recorded price, its date and how it moved since you added them. Add a price alert to be told when a new price reaches your level.',
              actionLabel: 'New watchlist',
              onAction: () => openEditor(context, EntityType.watchlist),
            );
          }
          final latest = PortfolioMath.latestPrices(s[EntityType.pricePoint]);
          final today = AppTime.today();
          final text = Theme.of(context).textTheme;
          return ListView(padding: Spacing.page, children: [
            for (final w in lists) ...[
              SectionHeader(w.str('name'), action: 'Add', onAction: () => openEditor(context, EntityType.watchlistItem, initial: {'watchlistId': w.id, 'addedOn': AppTime.isoDate(today)})),
              ...() {
                final items = s[EntityType.watchlistItem].where((i) => i['watchlistId'] == w.id).toList()
                  ..sort((a, b) => (s.byId(EntityType.instrument, a['instrumentId'] as String?)?.str('name') ?? '').compareTo(s.byId(EntityType.instrument, b['instrumentId'] as String?)?.str('name') ?? ''));
                if (items.isEmpty) return [Text('Empty – tap Add.', style: text.bodySmall)];
                return [
                  for (final i in items) _WatchTile(item: i, snapshot: s, latest: latest[i['instrumentId']], today: today),
                ];
              }(),
            ],
            const SizedBox(height: 88),
          ]);
        },
      ),
    );
  }
}

class _WatchTile extends StatelessWidget {
  const _WatchTile({required this.item, required this.snapshot, required this.latest, required this.today});

  final Json item;
  final DataSnapshot snapshot;
  final (Json, Json?)? latest;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final id = item.str('instrumentId');
    final inst = snapshot.byId(EntityType.instrument, id);
    final price = latest?.$1;
    final added = item.date('addedOn');
    final base = item.intOrNull('addedPriceE4') ?? (added == null ? null : priceOnOrBefore(snapshot[EntityType.pricePoint], id, added)?.integer('priceE4'));
    final sinceBps = price == null || base == null ? null : InvestMath.returnBps(price.integer('priceE4') - base, base);
    final fresh = InvestMath.freshness(price?.strOrNull('basis'), price?.date('priceDate'), today);
    final alerts = snapshot[EntityType.priceAlert].where((a) => a['instrumentId'] == id && a['isActive'] != false).length;
    return RecordTile(
      leading: Icon(inst?['assetClass'] == 'mutualFund' ? Icons.pie_chart_outline_rounded : Icons.show_chart_rounded),
      title: inst?.str('name') ?? 'Instrument',
      subtitle: [
        if (price == null) 'No price recorded' else '${InvestMath.formatPrice(price.integer('priceE4'))} · ${price.str('priceDate')} · ${switch (fresh) { PriceFreshness.current => 'current', PriceFreshness.stale => 'stale', _ => 'outdated' }}',
        if (sinceBps != null) '${InvestMath.formatBps(sinceBps, signed: true)} since added',
        if (alerts > 0) '$alerts alert(s)',
        if (item.strOrNull('note') != null) item.str('note'),
      ].join(' · '),
      trailing: PopupMenuButton<String>(
        tooltip: 'Actions',
        onSelected: (v) => switch (v) {
          'alert' => openEditor(context, EntityType.priceAlert, initial: {'instrumentId': id}),
          'details' => context.push('/invest/instruments/$id'),
          _ => openEditor(context, EntityType.watchlistItem, id: item.id),
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'alert', child: Text('Add price alert')),
          PopupMenuItem(value: 'details', child: Text('Instrument & prices')),
          PopupMenuItem(value: 'edit', child: Text('Edit / remove')),
        ],
      ),
      onTap: () => context.push('/invest/instruments/$id'),
    );
  }
}

class PriceAlertsScreen extends ConsumerWidget {
  const PriceAlertsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Price alerts')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'New price alert',
        onPressed: () => openEditor(context, EntityType.priceAlert),
        backgroundColor: context.accentOf(AppModule.finance),
        foregroundColor: context.onAccent,
        child: const Icon(Icons.add_alert_outlined),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final states = AlertMath.states(s[EntityType.priceAlert], s[EntityType.pricePoint])
            ..sort((a, b) => a.$2.fired != b.$2.fired ? (a.$2.fired ? -1 : 1) : (s.byId(EntityType.instrument, a.$1['instrumentId'] as String?)?.str('name') ?? '').compareTo(s.byId(EntityType.instrument, b.$1['instrumentId'] as String?)?.str('name') ?? ''));
          final text = Theme.of(context).textTheme;
          if (states.isEmpty) {
            return const EmptyState(
              icon: Icons.notifications_none_rounded,
              title: 'No price alerts',
              message: 'Get a notification when a newly recorded price reaches your level, enters your own research range or moves sharply. Alerts use the prices Core360 has (manual entries and published NAVs) – not live exchange prices.',
            );
          }
          return ListView(padding: Spacing.page, children: [
            Text('Each alert notifies once per new price that makes it true (after sync, within your notification settings and quiet hours). Alerts are research prompts, not buy or sell signals.', style: text.bodySmall),
            const SizedBox(height: Spacing.md),
            for (final (a, e) in states)
              AppCard(
                accent: e.fired ? AppColors.warning : (a['isActive'] == false ? AppColors.mutedLight : null),
                onTap: () => openEditor(context, EntityType.priceAlert, id: a.id),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(s.byId(EntityType.instrument, a['instrumentId'] as String?)?.str('name') ?? 'Instrument', style: text.titleSmall)),
                    Pill(a['isActive'] == false ? 'Paused' : (e.fired ? 'Triggered' : 'Active'), color: e.fired ? AppColors.warning : null),
                  ]),
                  const SizedBox(height: 4),
                  Text('When the price ${AlertMath.describe(a)}', style: text.bodyMedium),
                  Text(alertStateText(e), style: text.bodySmall),
                  if (a.strOrNull('note') != null) Text(a.str('note'), style: text.bodySmall),
                ]),
              ),
            const SizedBox(height: 88),
          ]);
        },
      ),
    );
  }
}

/// Adds [instrumentId] to a watchlist (creating "Watchlist" when there is none) – one tap from an instrument or holding.
Future<void> addToWatchlist(BuildContext context, LocalStore store, DataSnapshot s, String instrumentId) async {
  final lists = s[EntityType.watchlist];
  if (lists.length > 1) {
    await openEditor(context, EntityType.watchlistItem, initial: {'instrumentId': instrumentId, 'addedOn': AppTime.isoDate(AppTime.today())});
    return;
  }
  final list = lists.firstOrNull ?? await store.save(EntityType.watchlist, {'name': 'Watchlist', 'sortOrder': 0});
  if (s[EntityType.watchlistItem].any((i) => i['watchlistId'] == list['id'] && i['instrumentId'] == instrumentId)) {
    if (context.mounted) showSnack(context, 'Already on ${list.str('name')}');
    return;
  }
  await store.save(EntityType.watchlistItem, {'watchlistId': list['id'], 'instrumentId': instrumentId, 'addedOn': AppTime.isoDate(AppTime.today())});
  if (context.mounted) showSnack(context, 'Added to ${list.str('name')}');
}
