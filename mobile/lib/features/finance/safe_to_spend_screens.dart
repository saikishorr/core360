import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/safe_to_spend.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import '../shiftwork/forecast_screens.dart';

final safeToSpendRoutes = <RouteBase>[
  GoRoute(path: '/finance/safe-to-spend', builder: (_, _) => const SafeToSpendScreen()),
];

const _kindLabels = {
  'income': 'Income',
  'bill': 'Bill',
  'subscription': 'Subscription',
  'recharge': 'Recharge',
  'emi': 'EMI',
  'sip': 'SIP',
  'savings': 'Savings goal',
};

String _payday(SafeToSpendResult r) => r.daysLeft == 1 ? 'Payday tomorrow' : 'Payday in ${r.daysLeft} days';

/// Records a prepaid recharge today: the next due date follows from the plan validity.
Future<void> markRecharged(LocalStore store, Json subscription) {
  final today = AppTime.today();
  final next = RechargePredictor.next(today, subscription.intOrNull('validityDays'));
  return store.save(EntityType.subscription, {
    ...subscription,
    'lastPaidOn': AppTime.isoDate(today),
    if (next != null) 'nextRenewalDate': AppTime.isoDate(next),
  });
}

/// Dashboard card: today's safe-to-spend and days until payday. Hidden until a payday is set.
class SafeToSpendCard extends StatelessWidget {
  const SafeToSpendCard({super.key, required this.snapshot, required this.today});

  final DataSnapshot snapshot;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final r = SafeToSpend.of(snapshot, today);
    if (r == null) return const SizedBox.shrink();
    final over = r.safeTodayMinor < 0;
    final color = over ? AppColors.danger : context.accentOf(AppModule.finance);
    return AppCard(
      accent: color,
      onTap: () => context.push('/finance/safe-to-spend'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(over ? 'Over today\'s allowance' : 'Safe to spend today', style: Theme.of(context).textTheme.titleSmall)),
          Pill(_payday(r), icon: Icons.event_available_outlined),
        ]),
        const SizedBox(height: Spacing.xs),
        Text(MoneyFmt.format(over ? -r.safeTodayMinor : r.safeTodayMinor), style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: color, fontWeight: FontWeight.w700)),
        Text(
          r.dailyAllowanceMinor < 0
              ? 'Committed and spent are more than this cycle\'s income by ${MoneyFmt.format(-r.availableMinor)}'
              : 'Daily allowance ${MoneyFmt.format(r.dailyAllowanceMinor)} · spent today ${MoneyFmt.format(r.spentTodayMinor)}',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.mutedText),
        ),
      ]),
    );
  }
}

class SafeToSpendScreen extends ConsumerWidget {
  const SafeToSpendScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Safe to spend'), actions: [
        if (snap.value != null) IconButton(tooltip: 'Payday and planning settings', icon: const Icon(Icons.tune), onPressed: () => openPlanningSettings(context, snap.value!)),
      ]),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final r = SafeToSpend.of(s, AppTime.today());
          if (r == null) {
            return EmptyState(
              icon: Icons.event_available_outlined,
              title: 'Set your payday',
              message: 'Safe-to-spend divides what is left of this pay cycle – after bills, subscriptions, recharges, EMIs, SIPs and savings goals – by the days until payday.',
              actionLabel: 'Set payday',
              onAction: () => openPlanningSettings(context, s),
            );
          }
          final over = r.safeTodayMinor < 0;
          return ListView(padding: Spacing.page, children: [
            SafeToSpendCard(snapshot: s, today: AppTime.today()),
            const SectionHeader('How it is worked out'),
            AppCard(
              child: Column(children: [
                for (final (label, minor) in [
                  ('Income this cycle (since ${DateFmt.shortDate(r.cycleStart)})', r.incomeMinor),
                  ('Recurring income still due', r.upcomingIncomeMinor),
                  ('Spent before today', -(r.spentMinor - r.spentTodayMinor)),
                  ('Still due before payday', -r.committedMinor),
                  ('Left for ${r.daysLeft} day(s)', r.availableMinor),
                  ('Per day', r.dailyAllowanceMinor),
                  ('Spent today', -r.spentTodayMinor),
                  (over ? 'Over today' : 'Safe to spend today', r.safeTodayMinor),
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(children: [
                      Expanded(child: Text(label)),
                      AmountText(minor, signed: true, colored: true),
                    ]),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.only(top: Spacing.sm),
              child: Text('Transfers between your accounts are not spending. SIPs and savings-goal amounts are set aside in full each cycle. Per day is rounded down.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.mutedText)),
            ),
            SectionHeader('Due before ${DateFmt.shortDate(r.nextPayday)}'),
            if (r.upcoming.isEmpty) const EmptyState(icon: Icons.check_circle_outline, title: 'Nothing else due this cycle'),
            for (final i in r.upcoming)
              Card(
                child: ListTile(
                  leading: Icon(switch (i.kind) {
                    'income' => Icons.south_west_rounded,
                    'recharge' => Icons.sim_card_outlined,
                    'emi' => Icons.account_balance_outlined,
                    'sip' => Icons.trending_up_rounded,
                    'savings' => Icons.savings_outlined,
                    _ => Icons.receipt_outlined,
                  }),
                  title: Text(i.name),
                  subtitle: Text('${_kindLabels[i.kind] ?? i.kind} · ${i.kind == 'sip' || i.kind == 'savings' ? 'this cycle' : DateFmt.day(i.date)}'),
                  trailing: i.kind == 'recharge' && i.record != null
                      ? TextButton(
                          onPressed: () async {
                            await markRecharged(ref.read(localStoreProvider), i.record!);
                            if (context.mounted) showSnack(context, '${i.name}: next recharge predicted from the plan validity');
                          },
                          child: Text('Recharged · ${MoneyFmt.format(i.amountMinor)}'),
                        )
                      : AmountText(i.kind == 'income' ? i.amountMinor : -i.amountMinor, signed: true, colored: true),
                  onTap: i.record == null ? null : () => openEditor(context, EntityType.subscription, id: i.record!.id),
                ),
              ),
          ]);
        },
      ),
    );
  }
}
