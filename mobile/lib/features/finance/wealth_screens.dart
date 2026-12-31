import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/personal_finance.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/charts.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import '../forms/personal_forms.dart';

final wealthRoutes = <RouteBase>[
  GoRoute(path: '/finance/health', builder: (_, _) => const FinancialOverviewScreen()),
  GoRoute(path: '/finance/salary-plan', builder: (_, _) => const SalaryPlanScreen()),
  GoRoute(path: '/finance/tax', builder: (_, _) => const TaxEstimateScreen()),
  GoRoute(path: '/finance/assets', builder: (_, _) => const AssetsScreen()),
];

/// Unusual expenses the user marked as expected, kept on this device.
class ExpectedExpensesNotifier extends Notifier<Set<String>> {
  static const key = 'finance.expectedExpenses';

  @override
  Set<String> build() {
    _load();
    return const {};
  }

  Future<void> _load() async {
    final raw = await ref.read(databaseProvider).getValue(key);
    if (raw != null) state = (jsonDecode(raw) as List).cast<String>().toSet();
  }

  Future<void> add(String id) async {
    // Only recent expenses are ever checked, so older marks can go.
    final next = {...state, id}.toList();
    state = next.skip(next.length > 200 ? next.length - 200 : 0).toSet();
    await ref.read(databaseProvider).setValue(key, jsonEncode(state.toList()));
  }
}

final expectedExpensesProvider = NotifierProvider<ExpectedExpensesNotifier, Set<String>>(ExpectedExpensesNotifier.new);

/// Net worth, the three indicators with their calculation, and unusual expenses.
class FinancialOverviewScreen extends ConsumerWidget {
  const FinancialOverviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expected = ref.watch(expectedExpensesProvider);
    final c = context.accentOf(AppModule.finance);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Net worth & health')),
      body: AsyncBody(
        value: ref.watch(snapshotProvider),
        builder: (s) {
          final today = AppTime.today();
          final n = FinanceView.netWorth(s, today);
          final h = FinanceView.health(s, today);
          final target = s[EntityType.investmentProfile].firstOrNull?.intOrNull('emergencyFundMonths') ?? 6;
          final unusual = FinanceView.anomalies(s, AppTime.nowUtc()).where((a) => !expected.contains(a.transaction.id)).toList();
          final owned = <RankedBar>[
            for (final (label, value, route) in [
              ('Accounts and cash', n.accounts, '/finance/accounts'),
              ('Invest360 portfolio', n.portfolio, '/invest'),
              ('Other investments', n.investments, '/finance/investments'),
              ('Property and other assets', n.assets, '/finance/assets'),
              ('Money lent', n.receivables, '/finance/loans'),
            ])
              if (value != 0) (label: label, value: value, text: MoneyFmt.format(value, compact: true), onTap: () => context.push(route)),
          ]..sort((a, b) => b.value.compareTo(a.value));
          return ListView(padding: pagePadding(context), children: [
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Net worth today', style: text.labelLarge?.copyWith(color: context.mutedText)),
                FittedBox(fit: BoxFit.scaleDown, child: Text(MoneyFmt.format(n.total), style: text.displaySmall?.copyWith(fontWeight: FontWeight.w700))),
                Text('What you own minus what you owe, from your own records.', style: text.bodySmall),
                const SizedBox(height: Spacing.md),
                if (owned.isEmpty)
                  Text('Add an account, an investment or an asset to start.', style: text.bodyMedium)
                else
                  RankedBars(rows: owned, color: c),
                if (n.liabilities > 0) ...[
                  const Divider(height: Spacing.xl),
                  RankedBars(
                    rows: [(label: 'Loans and other debts', value: n.liabilities, text: '−${MoneyFmt.format(n.liabilities, compact: true)}', onTap: () => context.push('/finance/loans'))],
                    color: context.mutedText,
                  ),
                ],
                Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => context.push('/finance/assets'), icon: const Icon(Icons.home_work_outlined, size: 18), label: const Text('Assets and other debts'))),
              ]),
            ),
            if (s[EntityType.financialAccount].isNotEmpty) ...[
              const SectionHeader('Accounts at month end'),
              AppCard(
                child: PeriodBars(
                  name: 'Account balance at month end',
                  points: [
                    for (var i = 11; i >= 0; i--)
                      if (DateTime(today.year, today.month - i) case final month)
                        (
                          label: DateFmt.month(month).substring(0, 3),
                          title: i == 0 ? 'Today' : DateFmt.month(month),
                          value: _hasDataBefore(s, DateTime(month.year, month.month + 1)) ? FinanceView.accountsAt(s, i == 0 ? DateTime(today.year, today.month, today.day + 1) : DateTime(month.year, month.month + 1)) : null,
                        ),
                  ],
                  format: (v) => MoneyFmt.format(v.round(), compact: true),
                  color: c,
                  scale: ChartScale.money,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Accounts only, worked out from opening balances and transactions. Earlier values of investments and assets are not stored.', style: text.bodySmall),
              ),
            ],
            const SectionHeader('Indicators'),
            if (h.months == 0)
              const AppCard(child: Text('These need at least one complete month of transactions.'))
            else
              AppCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  MeterRow(
                    label: 'Emergency fund',
                    value: h.emergencyMonths == null ? '—' : '${h.emergencyMonths!.toStringAsFixed(1)} of $target months',
                    fraction: h.emergencyMonths == null ? null : h.emergencyMonths! / target,
                    color: c,
                    note: 'Cash and bank balances (${MoneyFmt.format(h.liquid, compact: true)}) ÷ average monthly spending (${MoneyFmt.format(h.expense, compact: true)}). '
                        '${FinancialHealth.emergencyGap(h.liquid, h.expense, target) == 0 ? 'Your target is reached.' : '${MoneyFmt.format(FinancialHealth.emergencyGap(h.liquid, h.expense, target), compact: true)} to go.'}',
                  ),
                  MeterRow(
                    label: 'Savings rate',
                    value: h.savingsRateBps == null ? 'No income recorded' : '${(h.savingsRateBps! / 100).round()}%',
                    fraction: h.savingsRateBps == null ? null : h.savingsRateBps! / 10000,
                    color: c,
                    note: '(Income − spending) ÷ income: ${MoneyFmt.format(h.income - h.expense, compact: true)} of ${MoneyFmt.format(h.income, compact: true)} a month.',
                  ),
                  MeterRow(
                    label: 'EMI share of income',
                    value: h.emiShareBps == null ? 'No income recorded' : '${(h.emiShareBps! / 100).round()}%',
                    fraction: h.emiShareBps == null ? null : h.emiShareBps! / 10000,
                    color: context.mutedText,
                    note: 'Monthly EMIs of your active loans (${MoneyFmt.format(h.emi, compact: true)}) ÷ average monthly income.',
                  ),
                  const Divider(height: Spacing.xl),
                  Text('Averages of the last ${h.months} complete month${h.months == 1 ? '' : 's'}. They describe your records and are not financial advice.', style: text.bodySmall),
                  TextButton(onPressed: () => openEditor(context, EntityType.investmentProfile, id: s[EntityType.investmentProfile].firstOrNull?.id), child: const Text('Change the emergency fund target')),
                ]),
              ),
            const SectionHeader('Unusual expenses, last 30 days'),
            if (unusual.isEmpty) Text('None. An expense is listed when it is far above the usual amount of its category, once the category has five earlier expenses.', style: text.bodySmall),
            for (final a in unusual)
              Padding(
                padding: const EdgeInsets.only(bottom: Spacing.sm),
                child: RecordTile(
                  leading: Icon(Icons.priority_high_rounded, color: context.readable(AppColors.warning)),
                  title: '${MoneyFmt.format(a.transaction.integer('amountMinor'))} · ${a.transaction.strOrNull('merchant') ?? a.category}',
                  subtitle: '${DateFmt.shortDate(AppTime.local(a.transaction.utc('occurredAtUtc')!))} · usual for ${a.category}: ${MoneyFmt.format(a.usualMinor)}',
                  trailing: TextButton(onPressed: () => ref.read(expectedExpensesProvider.notifier).add(a.transaction.id), child: const Text('Expected')),
                  onTap: () => openEditor(context, EntityType.transaction, id: a.transaction.id),
                ),
              ),
            const SectionHeader('Plan'),
            StatGrid(children: [
              HubTile(icon: Icons.payments_outlined, label: 'Salary plan', caption: 'Split this month\'s salary', color: c, onTap: () => context.push('/finance/salary-plan')),
              HubTile(icon: Icons.account_balance_outlined, label: 'Tax estimate', caption: 'Tax year ${IndiaTax.taxYear}', color: c, onTap: () => context.push('/finance/tax')),
              HubTile(icon: Icons.savings_outlined, label: 'Savings goals', caption: '${s[EntityType.savingsGoal].where((g) => g['status'] == 'active').length} active', color: c, onTap: () => context.push('/finance/savings')),
              HubTile(icon: Icons.query_stats_rounded, label: 'Analytics', caption: 'Compare periods', color: c, onTap: () => context.push('/analytics')),
            ]),
            const SizedBox(height: Spacing.xxl),
          ]);
        },
      ),
    );
  }

  bool _hasDataBefore(DataSnapshot s, DateTime day) {
    final before = AppTime.startOfDayUtc(day);
    return s[EntityType.transaction].any((t) => t.utc('occurredAtUtc')?.isBefore(before) ?? false);
  }
}

class AssetsScreen extends StatelessWidget {
  const AssetsScreen({super.key});

  @override
  Widget build(BuildContext context) => EntityListScreen(
        type: EntityType.assetItem,
        title: 'Assets & other debts',
        emptyIcon: Icons.home_work_outlined,
        emptyTitle: 'No assets yet',
        emptyMessage: 'Property, vehicles, gold, deposits or money you owe someone. The value is your own estimate and shows the date you made it.',
        filters: [
          ListFilter('Current', (a) => !a.flag('isClosed')),
          ListFilter('Owed by me', (a) => a['kind'] == 'otherLiability' && !a.flag('isClosed')),
          ListFilter('Sold or settled', (a) => a.flag('isClosed')),
        ],
        sort: (a, b) => b.integer('valueMinor').compareTo(a.integer('valueMinor')),
        tileBuilder: (context, a) {
          final valued = a.date('valuedOn');
          final old = valued != null && AppTime.today().difference(valued).inDays > 365;
          return RecordTile(
            leading: Icon(
              switch (a['kind']) {
                'property' => Icons.home_outlined,
                'vehicle' => Icons.directions_car_outlined,
                'gold' => Icons.diamond_outlined,
                'electronics' => Icons.devices_other_outlined,
                'otherLiability' => Icons.money_off_rounded,
                _ => Icons.inventory_2_outlined,
              },
              color: context.accentOf(AppModule.finance),
            ),
            title: a.str('name'),
            subtitle: [
              assetKindLabels[a['kind']] ?? a.str('kind').humanized,
              if (valued != null) 'valued ${DateFmt.date(valued)}${old ? ' – check it' : ''}',
              if (a['includeInNetWorth'] == false) 'not in net worth',
            ].join(' · '),
            trailing: Text('${a['kind'] == 'otherLiability' ? '−' : ''}${MoneyFmt.format(a.integer('valueMinor'), compact: true)}', style: Theme.of(context).textTheme.titleSmall),
            onTap: () => openEditor(context, EntityType.assetItem, id: a.id),
          );
        },
      );
}

/// Splits the salary of the month in seven visible steps. The user can change every amount and has to confirm; nothing is
/// paid and no transaction is created.
class SalaryPlanScreen extends ConsumerStatefulWidget {
  const SalaryPlanScreen({super.key});

  @override
  ConsumerState<SalaryPlanScreen> createState() => _SalaryPlanScreenState();
}

class _SalaryPlanScreenState extends ConsumerState<SalaryPlanScreen> {
  static const _parts = ['commitments', 'essentials', 'emergency', 'goals', 'investments'];
  final _salary = TextEditingController();
  final _amounts = {for (final p in _parts) p: TextEditingController()};
  bool _ready = false;
  bool _editing = false;
  bool _saving = false;

  @override
  void dispose() {
    _salary.dispose();
    for (final c in _amounts.values) {
      c.dispose();
    }
    super.dispose();
  }

  int get _total => MoneyFmt.parse(_salary.text) ?? 0;

  int _part(String key) => MoneyFmt.parse(_amounts[key]!.text) ?? 0;

  int get _flexible => _total - _parts.fold(0, (a, p) => a + _part(p));

  void _suggest(SalaryPlanBasis b) {
    final r = b.suggest(_total);
    for (final (key, value) in [('commitments', r.commitments), ('essentials', r.essentials), ('emergency', r.emergency), ('goals', r.goals), ('investments', r.investments)]) {
      _amounts[key]!.text = MoneyFmt.toInput(value);
    }
  }

  void _start(SalaryPlanBasis b, Json? plan) {
    if (_ready) return;
    _ready = true;
    if (plan == null) {
      if (b.salary > 0) {
        _salary.text = MoneyFmt.toInput(b.salary);
        _suggest(b);
      }
      return;
    }
    _salary.text = MoneyFmt.toInput(plan.integer('salaryMinor'));
    for (final p in _parts) {
      _amounts[p]!.text = MoneyFmt.toInput(plan.integer('${p}Minor'));
    }
  }

  Future<void> _confirm(SalaryPlanBasis b, Json? plan) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Confirm the plan for ${DateFmt.month(b.month)}?'),
        content: Text('${MoneyFmt.format(_total)} is split as shown, with ${MoneyFmt.format(_flexible)} left to spend freely. This is a plan: no money is moved and no transaction is created.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Back')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Confirm plan')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _saving = true);
    final store = ref.read(localStoreProvider);
    try {
      await store.save(EntityType.salaryAllocation, {
        ...?plan,
        'id': plan?.id ?? await store.scopedId('salary-plan:${AppTime.isoDate(b.month)}'),
        'month': AppTime.isoDate(b.month),
        'salaryMinor': _total,
        for (final p in _parts) '${p}Minor': _part(p),
        'flexibleMinor': _flexible,
        'transactionId': b.transaction?.id ?? plan?['transactionId'],
        'confirmedAtUtc': AppTime.isoUtc(AppTime.nowUtc()),
      });
      if (!mounted) return;
      setState(() => _editing = false);
      showSnack(context, 'Plan saved');
    } catch (e) {
      if (mounted) showSnack(context, 'Not saved: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Salary plan')),
        body: AsyncBody(
          value: ref.watch(snapshotProvider),
          builder: (s) {
            final basis = SalaryPlanBasis.of(s, AppTime.today());
            final plan = s[EntityType.salaryAllocation].where((a) => a.date('month') == basis.month).firstOrNull;
            _start(basis, plan);
            return ListView(padding: pagePadding(context, maxWidth: 640), children: [
              Text(DateFmt.month(basis.month), style: Theme.of(context).textTheme.headlineSmall),
              Text('Pay cycle ${DateFmt.shortDate(basis.cycleStart)} to ${DateFmt.shortDate(DateTime(basis.nextPayday.year, basis.nextPayday.month, basis.nextPayday.day - 1))}', style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: Spacing.md),
              if (plan != null && !_editing) ..._saved(context, s, basis, plan) else ..._form(context, basis, plan),
              ..._history(context, s, basis),
              const SizedBox(height: Spacing.xxl),
            ]);
          },
        ),
      );

  List<Widget> _saved(BuildContext context, DataSnapshot s, SalaryPlanBasis b, Json plan) {
    final text = Theme.of(context).textTheme;
    final (_, spent) = FinanceView.totals(s, b.cycleStart, b.nextPayday);
    final toSpend = plan.integer('commitmentsMinor') + plan.integer('essentialsMinor') + plan.integer('flexibleMinor');
    return [
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Expanded(child: Text(MoneyFmt.format(plan.integer('salaryMinor')), style: text.headlineSmall)), const Pill('Confirmed', icon: Icons.check_rounded, color: AppColors.success)]),
          const SizedBox(height: Spacing.sm),
          RankedBars(
            rows: [
              for (final (label, key) in const [
                ('Bills and EMIs', 'commitmentsMinor'),
                ('Everyday spending', 'essentialsMinor'),
                ('Emergency fund', 'emergencyMinor'),
                ('Savings goals', 'goalsMinor'),
                ('Investments', 'investmentsMinor'),
                ('Free to spend', 'flexibleMinor'),
              ])
                if (plan.integer(key) > 0) (label: label, value: plan.integer(key), text: MoneyFmt.format(plan.integer(key)), onTap: null),
            ],
            color: context.accentOf(AppModule.finance),
          ),
          const SizedBox(height: Spacing.sm),
          MeterRow(
            label: 'Spent so far in this cycle',
            value: '${MoneyFmt.format(spent, compact: true)} of ${MoneyFmt.format(toSpend, compact: true)}',
            fraction: toSpend == 0 ? null : spent / toSpend,
            color: spent > toSpend ? AppColors.danger : context.accentOf(AppModule.finance),
            note: 'Recorded expenses against bills, everyday and free money of the plan.',
          ),
          Wrap(spacing: Spacing.sm, children: [
            OutlinedButton(onPressed: () => setState(() => _editing = true), child: const Text('Change plan')),
            TextButton(onPressed: () => context.push('/finance/safe-to-spend'), child: const Text('Safe to spend')),
          ]),
        ]),
      ),
    ];
  }

  List<Widget> _form(BuildContext context, SalaryPlanBasis b, Json? plan) {
    final text = Theme.of(context).textTheme;
    final r = b.suggest(_total);
    final from = b.cycleStart.isAfter(AppTime.today()) ? b.cycleStart : AppTime.today();
    final days = DateTime.utc(b.nextPayday.year, b.nextPayday.month, b.nextPayday.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays.clamp(1, 62);
    Widget list(List<CashLine> lines, String none) => lines.isEmpty
        ? Text(none, style: text.bodySmall)
        : Column(children: [
            for (final (name, detail, minor) in lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  Expanded(child: Text(detail.isEmpty ? name : '$name · $detail', style: text.bodyMedium)),
                  Text(MoneyFmt.format(minor), style: text.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                ]),
              ),
          ]);
    Widget step(int n, String title, List<Widget> children) => Padding(
          padding: const EdgeInsets.only(bottom: Spacing.md),
          child: AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                CircleAvatar(radius: 13, backgroundColor: context.accentOf(AppModule.finance), child: Text('$n', style: text.labelMedium?.copyWith(color: context.onAccent, fontWeight: FontWeight.w700))),
                const SizedBox(width: Spacing.sm),
                Expanded(child: Text(title, style: text.titleSmall)),
              ]),
              const SizedBox(height: Spacing.sm),
              ...children,
            ]),
          ),
        );
    TextField amount(String key, String label, {String? helper}) => TextField(
          controller: _amounts[key],
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
          decoration: InputDecoration(labelText: label, prefixText: '₹ ', helperText: helper, helperMaxLines: 3),
          onChanged: (_) => setState(() {}),
        );
    return [
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: _salary,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            decoration: InputDecoration(
              labelText: 'Salary this month',
              prefixText: '₹ ',
              helperText: b.transaction == null ? 'No salary is recorded for this pay cycle yet. You can plan with the expected amount.' : 'From the salary recorded on ${DateFmt.date(AppTime.local(b.transaction!.utc('occurredAtUtc')!))}.',
              helperMaxLines: 3,
            ),
            onChanged: (_) => setState(() => _suggest(b)),
          ),
        ]),
      ),
      const SizedBox(height: Spacing.md),
      if (_total > 0) ...[
        step(1, 'Recurring expenses', [list([for (final i in b.bills) (i.name, DateFmt.shortDate(i.date), i.amountMinor)], 'No bills, subscriptions or recurring expenses in this cycle.')]),
        step(2, 'EMIs', [
          list([for (final i in b.emis) (i.name, DateFmt.shortDate(i.date), i.amountMinor)], 'No loan instalments in this cycle.'),
          const SizedBox(height: Spacing.md),
          amount('commitments', 'Bills and EMIs'),
        ]),
        step(3, 'Planned savings', [
          Text(
            b.emergencyGap == 0
                ? 'Your emergency fund covers ${b.emergencyTarget} months of spending.'
                : b.emergencyMonths == null
                    ? 'There is no complete month of spending yet, so no emergency fund amount is suggested.'
                    : 'Your emergency fund covers ${b.emergencyMonths!.toStringAsFixed(1)} of ${b.emergencyTarget} months. ${MoneyFmt.format(b.emergencyGap, compact: true)} is missing.',
            style: text.bodySmall,
          ),
          const SizedBox(height: Spacing.sm),
          amount('emergency', 'Emergency fund', helper: r.emergency > 0 ? 'Suggestion: at most half of what is left after bills and everyday spending.' : null),
          const SizedBox(height: Spacing.md),
          list([for (final g in b.goals) (g.name, 'to reach it in time', g.minor)], 'No savings goal with a target date.'),
          const SizedBox(height: Spacing.sm),
          amount('goals', 'Savings goals'),
        ]),
        step(4, 'Investments', [
          list([for (final i in b.sips) (i.name, DateFmt.shortDate(i.date), i.amountMinor)], 'No SIP in this cycle.'),
          const SizedBox(height: Spacing.sm),
          amount(
            'investments',
            'Investments',
            helper: b.emergencyGap > 0 ? 'Your SIPs are included. The emergency fund is not full yet, so nothing more is suggested.' : 'Your SIPs are included. Raise this to invest more; Core360 does not recommend products.',
          ),
          Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: () => context.push('/invest'), child: const Text('See your allocation in Invest360'))),
        ]),
        step(5, 'Everyday spending', [
          Text(b.historyMonths == 0 ? 'No complete month to learn from yet. Enter what you usually need.' : 'Your average of the last ${b.historyMonths} month${b.historyMonths == 1 ? '' : 's'}, without the bills and EMIs above.', style: text.bodySmall),
          const SizedBox(height: Spacing.sm),
          amount('essentials', 'Everyday spending'),
        ]),
        step(6, 'What is left', [
          Text(MoneyFmt.format(_flexible), style: text.headlineSmall?.copyWith(color: _flexible < 0 ? context.dangerText : null)),
          Text(
            _flexible < 0
                ? 'The plan is ${MoneyFmt.format(-_flexible)} more than the salary. Lower one of the amounts.'
                : 'Free to spend: about ${MoneyFmt.format(_flexible ~/ days)} a day for the $days days until payday.',
            style: text.bodySmall?.copyWith(color: _flexible < 0 ? context.dangerText : null),
          ),
          if (r.shortfall > 0)
            Padding(
              padding: const EdgeInsets.only(top: Spacing.sm),
              child: Text('Bills, EMIs, SIPs and everyday spending are ${MoneyFmt.format(r.shortfall)} above this salary.', style: text.bodySmall?.copyWith(color: context.dangerText)),
            ),
          Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: () => setState(() => _suggest(b)), child: const Text('Use the suggestion again'))),
        ]),
        step(7, 'Confirm', [
          FilledButton(onPressed: _saving || _flexible < 0 ? null : () => _confirm(b, plan), child: Text(plan == null ? 'Confirm plan' : 'Save changes')),
          if (plan != null) TextButton(onPressed: () => setState(() => (_ready = false, _editing = false)), child: const Text('Keep the current plan')),
        ]),
      ],
    ];
  }

  List<Widget> _history(BuildContext context, DataSnapshot s, SalaryPlanBasis b) {
    final old = s[EntityType.salaryAllocation].where((a) => a.date('month')?.isBefore(b.month) ?? false).toList()..sort((x, y) => y.str('month').compareTo(x.str('month')));
    return [
      if (old.isNotEmpty) const SectionHeader('Earlier plans'),
      for (final a in old.take(12))
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: RecordTile(
            title: DateFmt.month(a.date('month')!),
            subtitle: 'Saved and invested ${MoneyFmt.format(a.integer('emergencyMinor') + a.integer('goalsMinor') + a.integer('investmentsMinor'), compact: true)}',
            trailing: Text(MoneyFmt.format(a.integer('salaryMinor'), compact: true)),
          ),
        ),
    ];
  }
}

typedef CashLine = (String name, String detail, int minor);

/// Compares both Indian income tax regimes for a salary. An estimate with its limits stated on the screen.
class TaxEstimateScreen extends ConsumerStatefulWidget {
  const TaxEstimateScreen({super.key});

  @override
  ConsumerState<TaxEstimateScreen> createState() => _TaxEstimateScreenState();
}

class _TaxEstimateScreenState extends ConsumerState<TaxEstimateScreen> {
  final _fields = {for (final k in const ['gross', '80c', '80d', 'home', 'hra', 'other']) k: TextEditingController()};
  bool _prefilled = false;

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  int _v(String key) => MoneyFmt.parse(_fields[key]!.text) ?? 0;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(snapshotProvider).value;
    if (!_prefilled && s != null) {
      _prefilled = true;
      final salary = s[EntityType.salaryRecord].where((r) => r.integer('annualCtcMinor') > 0).toList()..sort((a, b) => b.str('effectiveDate').compareTo(a.str('effectiveDate')));
      if (salary.isNotEmpty) _fields['gross']!.text = MoneyFmt.toInput(salary.first.integer('annualCtcMinor'));
    }
    final text = Theme.of(context).textTheme;
    final gross = _v('gross');
    final fresh = IndiaTax.newRegime(gross);
    final old = IndiaTax.oldRegime(gross, section80C: _v('80c'), section80D: _v('80d'), homeLoanInterest: _v('home'), hraExempt: _v('hra'), other: _v('other'));
    final difference = (fresh.totalMinor - old.totalMinor).abs();
    Widget field(String key, String label, {String? helper}) => Padding(
          padding: const EdgeInsets.only(bottom: Spacing.md),
          child: TextField(
            controller: _fields[key],
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            decoration: InputDecoration(labelText: label, prefixText: '₹ ', helperText: helper, helperMaxLines: 3),
            onChanged: (_) => setState(() {}),
          ),
        );
    Widget result(String title, TaxResult r, bool lower) => AppCard(
          accent: lower ? context.accentOf(AppModule.finance) : null,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Expanded(child: Text(title, style: text.titleSmall)), if (lower) const Pill('Lower tax', color: AppColors.success, icon: Icons.check_rounded)]),
            Text(MoneyFmt.format(r.totalMinor), style: text.headlineSmall),
            Text('${MoneyFmt.format(r.totalMinor ~/ 12)} a month', style: text.bodySmall),
            const SizedBox(height: Spacing.sm),
            for (final (label, value) in [('Taxable income', r.taxableMinor), ('Tax by slab', r.slabTaxMinor), if (r.rebateMinor > 0) ('Rebate', -r.rebateMinor), ('Cess 4%', r.cessMinor)])
              Row(children: [Expanded(child: Text(label, style: text.bodyMedium)), Text(MoneyFmt.format(value), style: text.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]))]),
            if (r.surchargeApplies) Padding(padding: const EdgeInsets.only(top: Spacing.sm), child: Text('Above ₹50 lakh a surcharge is added. It is not included here.', style: text.bodySmall?.copyWith(color: context.dangerText))),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Tax estimate')),
      body: ListView(padding: pagePadding(context, maxWidth: 640), children: [
        Text('Tax year ${IndiaTax.taxYear}, resident salaried person below 60', style: text.bodySmall),
        const SizedBox(height: Spacing.md),
        field('gross', 'Gross salary for the year', helper: 'Before deductions. CTC usually also contains employer PF and gratuity, which are not part of the salary.'),
        if (gross > 0) ...[
          result('New regime', fresh, fresh.totalMinor < old.totalMinor),
          const SizedBox(height: Spacing.md),
          result('Old regime', old, old.totalMinor < fresh.totalMinor),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Spacing.md),
            child: Text(
              difference == 0
                  ? 'Both regimes give the same tax with these figures.'
                  : 'With these figures the ${fresh.totalMinor < old.totalMinor ? 'new' : 'old'} regime is ${MoneyFmt.format(difference)} lower for the year.',
              style: text.titleSmall,
            ),
          ),
        ],
        const SectionHeader('Deductions for the old regime'),
        field('80c', 'Section 80C', helper: 'EPF, PPF, ELSS, insurance, home loan principal. Counted up to ₹1,50,000.'),
        field('80d', 'Health insurance (80D)'),
        field('home', 'Home loan interest', helper: 'Self-occupied home, counted up to ₹2,00,000.'),
        field('hra', 'Exempt HRA', helper: 'The exempt part, not the whole allowance.'),
        field('other', 'Other deductions'),
        AppCard(
          child: Text(
            'This is an estimate, not tax advice. It uses the slabs, standard deduction, rebate and cess of the tax year ${IndiaTax.taxYear}. '
            'Capital gains, other income, surcharge, professional tax and special cases are left out. The amounts you type here are not saved.',
            style: text.bodySmall,
          ),
        ),
        const SizedBox(height: Spacing.xxl),
      ]),
    );
  }
}
