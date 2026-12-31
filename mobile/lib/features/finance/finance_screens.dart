import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/calculators.dart';
import '../../core/domain/invest.dart';
import '../../core/domain/personal_finance.dart';
import '../../core/domain/safe_to_spend.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/charts.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import '../shell/app_shell.dart';

final financeRoutes = <RouteBase>[
  GoRoute(path: '/finance/accounts', builder: (_, _) => const AccountsScreen()),
  GoRoute(path: '/finance/accounts/:id', builder: (_, s) => TransactionsScreen(accountId: s.pathParameters['id'])),
  GoRoute(path: '/finance/transactions', builder: (_, _) => const TransactionsScreen()),
  GoRoute(path: '/finance/budgets', builder: (_, _) => const BudgetsScreen()),
  GoRoute(path: '/finance/savings', builder: (_, _) => const SavingsScreen()),
  GoRoute(path: '/finance/investments', builder: (_, _) => const InvestmentsScreen()),
  GoRoute(path: '/finance/loans', builder: (_, _) => const LoansScreen()),
  GoRoute(path: '/finance/subscriptions', builder: (_, _) => const SubscriptionsScreen()),
  GoRoute(path: '/finance/categories', builder: (_, _) => const CategoriesScreen()),
  GoRoute(path: '/finance/recurring', builder: (_, _) => const RecurringScreen()),
];

/// Records every due occurrence of active recurring transactions marked "auto post".
/// Ids are derived deterministically from (template, date) so an occurrence can never be recorded twice,
/// even if two devices post it offline.
Future<int> postDueRecurring(LocalStore store, {bool onlyAuto = true}) async {
  final today = AppTime.today();
  var posted = 0;
  for (final r in await store.all(EntityType.recurringTransaction)) {
    if (r['isActive'] == false || (onlyAuto && !r.flag('autoPost'))) continue;
    var due = r.date('nextDueDate');
    final end = r.date('endDate');
    var guard = 0;
    while (due != null && !due.isAfter(today) && (end == null || !due.isAfter(end)) && guard++ < 36) {
      final id = const Uuid().v5(Namespace.url.value, 'core360:recurring:${r.id}:${AppTime.isoDate(due)}');
      if (await store.get(EntityType.transaction, id) == null) {
        await store.save(EntityType.transaction, {
          'id': id,
          'transactionType': r['transactionType'],
          'status': 'cleared',
          'amountMinor': r['amountMinor'],
          'currency': r['currency'] ?? 'INR',
          'accountId': r['accountId'],
          'toAccountId': r['transactionType'] == 'transfer' ? r['toAccountId'] : null,
          'categoryId': r['transactionType'] == 'transfer' ? null : r['categoryId'],
          'occurredAtUtc': AppTime.isoUtc(AppTime.toUtc(DateTime(due.year, due.month, due.day, 9))),
          'merchant': r['merchant'] ?? r['name'],
          'notes': 'Recurring: ${r.str('name')}',
          'recurringTransactionId': r.id,
        });
        posted++;
      }
      due = SafeToSpend.recurrenceNext(due, r.strOrNull('frequency'), r.integer('interval', 1), anchorDay: r.date('startDate')?.day);
      await store.save(EntityType.recurringTransaction, {...r, 'nextDueDate': AppTime.isoDate(due)});
      r['nextDueDate'] = AppTime.isoDate(due);
    }
  }
  return posted;
}

Color _hex(String? hex, Color fallback) {
  if (hex == null || hex.length < 7) return fallback;
  return Color(int.parse(hex.length == 7 ? 'FF${hex.substring(1)}' : hex.substring(1), radix: 16));
}

class FinanceHubScreen extends ConsumerStatefulWidget {
  const FinanceHubScreen({super.key});

  @override
  ConsumerState<FinanceHubScreen> createState() => _FinanceHubScreenState();
}

class _FinanceHubScreenState extends ConsumerState<FinanceHubScreen> {
  DateTime _month = DateTime(AppTime.today().year, AppTime.today().month);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => postDueRecurring(ref.read(localStoreProvider)));
  }

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    final c = context.accentOf(AppModule.finance);
    return Scaffold(
      appBar: AppBar(title: const Text('FinTrack'), actions: const [TopActions()]),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final txs = s[EntityType.transaction];
          final m = FinanceCalc.month(txs, _month.year, _month.month);
          final prev = FinanceCalc.month(txs, DateTime(_month.year, _month.month - 1).year, DateTime(_month.year, _month.month - 1).month);
          final accounts = s[EntityType.financialAccount].where((a) => a['isArchived'] != true).toList();
          final cash = accounts.where((a) => a['includeInNetWorth'] != false).fold(0, (sum, a) => sum + FinanceCalc.balance(a, txs));
          final portfolio = PortfolioMath.build(s[EntityType.investmentTransaction], s[EntityType.pricePoint], AppTime.today()).totals;
          final worth = FinanceView.netWorth(s, AppTime.today());
          final categories = s.index(EntityType.financialCategory);
          final budgets = FinanceCalc.budgets(s[EntityType.budget], m, _month);

          return RefreshIndicator(
            onRefresh: () => ref.read(syncEngineProvider).sync(force: true),
            child: ListView(padding: Spacing.page, children: [
              Row(children: [
                IconButton(tooltip: 'Previous month', icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1))),
                Expanded(child: Center(child: Text(DateFmt.month(_month), style: Theme.of(context).textTheme.titleMedium))),
                IconButton(tooltip: 'Next month', icon: const Icon(Icons.chevron_right), onPressed: () => setState(() => _month = DateTime(_month.year, _month.month + 1))),
              ]),
              StatGrid(children: [
                StatTile(label: 'Income', value: MoneyFmt.format(m.income, compact: true), icon: Icons.south_west_rounded, color: AppColors.success, caption: _delta(m.income, prev.income)),
                StatTile(label: 'Expenses', value: MoneyFmt.format(m.expense, compact: true), icon: Icons.north_east_rounded, color: AppColors.danger, caption: _delta(m.expense, prev.expense)),
                StatTile(label: 'Savings', value: MoneyFmt.format(m.savings, compact: true), icon: Icons.savings_outlined, color: c, caption: 'Rate ${(m.savingsRate * 100).toStringAsFixed(0)}%'),
                StatTile(
                  label: 'Net worth',
                  value: MoneyFmt.format(worth.total, compact: true),
                  icon: Icons.account_balance_outlined,
                  color: context.accentOf(AppModule.platform),
                  caption: worth.liabilities > 0 ? 'Debts ${MoneyFmt.format(worth.liabilities, compact: true)}' : 'What you own',
                  onTap: () => context.push('/finance/health'),
                ),
              ]),
              if (m.byCategory.isNotEmpty) ...[
                const SectionHeader('Spending by category'),
                AppCard(child: _CategoryDonut(totals: m, categories: categories)),
              ],
              const SectionHeader('Cash flow – last 6 months'),
              AppCard(
                child: Column(children: [
                  ChartLegend([(incomeColor(context), 'Income'), (expenseColor(context), 'Expenses')]),
                  const SizedBox(height: Spacing.sm),
                  SizedBox(height: 180, child: _CashFlowChart(txs: txs, end: _month)),
                ]),
              ),
              if (budgets.isNotEmpty) ...[
                SectionHeader('Budgets', action: 'Manage', onAction: () => context.push('/finance/budgets')),
                for (final b in budgets.take(4)) Padding(padding: const EdgeInsets.only(bottom: 6), child: BudgetTile(status: b, categories: categories)),
              ],
              const SectionHeader('Manage'),
              StatGrid(children: [
                HubTile(
                  icon: Icons.event_available_outlined,
                  label: 'Safe to spend',
                  caption: switch (SafeToSpend.of(s, AppTime.today())) {
                    final r? => '${MoneyFmt.format(r.safeTodayMinor, compact: true)} today',
                    null => 'Set your payday',
                  },
                  color: c,
                  onTap: () => context.push('/finance/safe-to-spend'),
                ),
                HubTile(
                  icon: Icons.payments_outlined,
                  label: 'Salary plan',
                  caption: s[EntityType.salaryAllocation].any((a) => a.date('month') == SalaryCycle.of(s, AppTime.today()).month) ? 'Planned' : 'Split your salary',
                  color: c,
                  onTap: () => context.push('/finance/salary-plan'),
                ),
                HubTile(icon: Icons.monitor_heart_outlined, label: 'Net worth & health', caption: 'Emergency fund, savings rate', color: c, onTap: () => context.push('/finance/health')),
                HubTile(icon: Icons.account_balance_wallet_outlined, label: 'Accounts', caption: MoneyFmt.format(cash, compact: true), color: c, onTap: () => context.push('/finance/accounts')),
                HubTile(icon: Icons.receipt_long_outlined, label: 'Transactions', caption: '${txs.length} recorded', color: c, onTap: () => context.push('/finance/transactions')),
                HubTile(icon: Icons.pie_chart_outline, label: 'Budgets', caption: '${budgets.length} active', color: c, onTap: () => context.push('/finance/budgets')),
                HubTile(icon: Icons.savings_outlined, label: 'Savings goals', caption: '${s[EntityType.savingsGoal].length} goals', color: c, onTap: () => context.push('/finance/savings')),
                HubTile(
                  icon: Icons.candlestick_chart_outlined,
                  label: 'Invest360',
                  caption: portfolio.openHoldings == 0 ? 'Stocks, funds & SIPs' : '${MoneyFmt.format(portfolio.valueMinor, compact: true)}${portfolio.unpricedHoldings > 0 ? ' · ${portfolio.unpricedHoldings} at cost' : ''}',
                  color: c,
                  onTap: () => context.push('/invest'),
                ),
                HubTile(icon: Icons.trending_up_rounded, label: 'Other investments', caption: MoneyFmt.format(worth.investments, compact: true), color: c, onTap: () => context.push('/finance/investments')),
                HubTile(icon: Icons.account_balance_outlined, label: 'Loans & EMI', caption: MoneyFmt.format(s[EntityType.loan].where((l) => l['status'] == 'active' && l['direction'] == 'borrowed').fold(0, (sum, l) => sum + FinanceCalc.loanOutstanding(l, s[EntityType.loanPayment])), compact: true), color: c, onTap: () => context.push('/finance/loans')),
                HubTile(icon: Icons.autorenew_rounded, label: 'Subscriptions', caption: '${MoneyFmt.format(s[EntityType.subscription].where((x) => x['status'] == 'active').fold(0, (a, x) => a + FinanceCalc.monthlyCost(x)), compact: true)}/mo', color: c, onTap: () => context.push('/finance/subscriptions')),
                HubTile(icon: Icons.event_repeat_outlined, label: 'Recurring', caption: '${s[EntityType.recurringTransaction].length} templates', color: c, onTap: () => context.push('/finance/recurring')),
                HubTile(icon: Icons.home_work_outlined, label: 'Assets', caption: MoneyFmt.format(worth.assets, compact: true), color: c, onTap: () => context.push('/finance/assets')),
                HubTile(icon: Icons.calculate_outlined, label: 'Tax estimate', caption: 'Old and new regime', color: c, onTap: () => context.push('/finance/tax')),
                HubTile(icon: Icons.category_outlined, label: 'Categories', color: c, onTap: () => context.push('/finance/categories')),
                HubTile(icon: Icons.insights_outlined, label: 'Reports', color: c, onTap: () => context.push('/reports')),
              ]),
              const SizedBox(height: 24),
            ]),
          );
        },
      ),
    );
  }

  String _delta(int now, int before) {
    if (before == 0) return 'vs last month: —';
    final pct = ((now - before) / before * 100).round();
    return 'vs last month: ${pct >= 0 ? '+' : ''}$pct%';
  }
}

class _CategoryDonut extends StatelessWidget {
  const _CategoryDonut({required this.totals, required this.categories});

  final MonthTotals totals;
  final Map<String, Json> categories;

  @override
  Widget build(BuildContext context) {
    final entries = totals.byCategory.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final top = entries.take(6).toList();
    final other = entries.skip(6).fold(0, (s, e) => s + e.value);
    final palette = [AppColors.financeGreen, AppColors.lifeBlue, AppColors.careerPurple, AppColors.warning, AppColors.danger, AppColors.info, AppColors.mutedLight];
    Color colorFor(int i, String? id) => _hex(categories[id]?.strOrNull('colorHex'), palette[i % palette.length]);

    return Row(children: [
      SizedBox(
        width: 130,
        height: 130,
        child: PieChart(PieChartData(
          sectionsSpace: 2,
          centerSpaceRadius: 36,
          sections: [
            for (final (i, e) in top.indexed) PieChartSectionData(value: e.value.toDouble(), color: colorFor(i, e.key), radius: 24, showTitle: false),
            if (other > 0) PieChartSectionData(value: other.toDouble(), color: AppColors.mutedLight, radius: 24, showTitle: false),
          ],
        )),
      ),
      const SizedBox(width: Spacing.lg),
      Expanded(
        child: Column(children: [
          for (final (i, e) in top.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Container(width: 10, height: 10, decoration: BoxDecoration(color: colorFor(i, e.key), shape: BoxShape.circle)),
                const SizedBox(width: 8),
                Expanded(child: Text(categories[e.key]?.str('name') ?? 'Uncategorised', maxLines: 1, overflow: TextOverflow.ellipsis)),
                Text('${(e.value / totals.expense * 100).round()}%', style: Theme.of(context).textTheme.labelMedium),
              ]),
            ),
        ]),
      ),
    ]);
  }
}

class _CashFlowChart extends StatelessWidget {
  const _CashFlowChart({required this.txs, required this.end});

  final List<Json> txs;
  final DateTime end;

  @override
  Widget build(BuildContext context) {
    final months = [for (var i = 5; i >= 0; i--) DateTime(end.year, end.month - i)];
    final data = [for (final m in months) FinanceCalc.month(txs, m.year, m.month)];
    final maxY = data.fold(0, (a, d) => [a, d.income, d.expense].reduce((x, y) => x > y ? x : y)) / 100;
    return BarChart(BarChartData(
      maxY: maxY == 0 ? 100 : maxY * 1.15,
      gridData: const FlGridData(show: false),
      borderData: FlBorderData(show: false),
      barTouchData: BarTouchData(
        touchTooltipData: BarTouchTooltipData(getTooltipItem: (group, _, rod, rodIndex) => BarTooltipItem('${rodIndex == 0 ? 'Income' : 'Expenses'} ${MoneyFmt.format((rod.toY * 100).round(), compact: true)}', const TextStyle(color: Colors.white, fontSize: 12))),
      ),
      titlesData: FlTitlesData(
        leftTitles: const AxisTitles(),
        rightTitles: const AxisTitles(),
        topTitles: const AxisTitles(),
        bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, getTitlesWidget: (v, _) => Text(DateFmt.month(months[v.toInt()]).substring(0, 3), style: Theme.of(context).textTheme.labelSmall))),
      ),
      barGroups: [
        for (final (i, d) in data.indexed)
          BarChartGroupData(x: i, barsSpace: 3, barRods: [
            BarChartRodData(toY: d.income / 100, color: incomeColor(context), width: 9, borderRadius: const BorderRadius.vertical(top: Radius.circular(4))),
            BarChartRodData(toY: d.expense / 100, color: expenseColor(context), width: 9, borderRadius: const BorderRadius.vertical(top: Radius.circular(4))),
          ]),
      ],
    ));
  }
}

class BudgetTile extends StatelessWidget {
  const BudgetTile({super.key, required this.status, required this.categories});

  final BudgetStatus status;
  final Map<String, Json> categories;

  @override
  Widget build(BuildContext context) {
    final color = status.exceeded ? AppColors.danger : status.alert ? AppColors.warning : context.accentOf(AppModule.finance);
    return AppCard(
      onTap: () => openEditor(context, EntityType.budget, id: status.budget.id),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(status.budget.str('name'), style: Theme.of(context).textTheme.titleSmall)),
          Text('${MoneyFmt.format(status.spent, compact: true)} / ${MoneyFmt.format(status.limit, compact: true)}'),
        ]),
        const SizedBox(height: Spacing.sm),
        ProgressLine(value: status.used, color: color, label: 'Budget used'),
        const SizedBox(height: 4),
        Text(
          status.exceeded ? 'Over by ${MoneyFmt.format(-status.remaining)}' : '${MoneyFmt.format(status.remaining)} left · ${categories[status.budget['categoryId']]?.str('name') ?? 'All spending'}',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: status.exceeded ? AppColors.danger : null),
        ),
      ]),
    );
  }
}

// ----------------------------------------------------------------------------------------------- accounts

class AccountsScreen extends ConsumerWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final txs = ref.watch(entityListProvider(EntityType.transaction)).value ?? [];
    return EntityListScreen(
      type: EntityType.financialAccount,
      title: 'Accounts',
      emptyIcon: Icons.account_balance_wallet_outlined,
      filters: [ListFilter('Active', (a) => a['isArchived'] != true), ListFilter('Archived', (a) => a['isArchived'] == true)],
      header: (context, all) {
        final total = all.where((a) => a['isArchived'] != true && a['includeInNetWorth'] != false).fold(0, (s, a) => s + FinanceCalc.balance(a, txs));
        return Padding(
          padding: const EdgeInsets.only(bottom: Spacing.md),
          child: StatTile(label: 'Total across accounts', value: MoneyFmt.format(total), icon: Icons.account_balance_wallet_outlined, color: context.accentOf(AppModule.finance)),
        );
      },
      tileBuilder: (context, a) {
        final bal = FinanceCalc.balance(a, txs);
        return RecordTile(
          accent: _hex(a.strOrNull('colorHex'), context.accentOf(AppModule.finance)),
          leading: Icon(switch (a['accountType']) {
            'cash' => Icons.payments_outlined,
            'creditCard' => Icons.credit_card,
            'digitalWallet' => Icons.account_balance_wallet_outlined,
            'investment' => Icons.trending_up,
            _ => Icons.account_balance_outlined,
          }),
          title: a.str('name'),
          subtitle: [a.str('accountType').humanized, if (a.strOrNull('institution') != null) a.str('institution'), if (a.strOrNull('accountNumberLast4') != null) '•••• ${a.str('accountNumberLast4')}'].join(' · '),
          trailing: AmountText(bal, colored: bal < 0, style: Theme.of(context).textTheme.titleSmall),
          onTap: () => context.push('/finance/accounts/${a.id}'),
        );
      },
    );
  }
}

/// Transaction history with type filters, month grouping and search. Scoped to an account when [accountId] is set.
class TransactionsScreen extends ConsumerWidget {
  const TransactionsScreen({super.key, this.accountId});

  final String? accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(snapshotProvider).value;
    final categories = s?.index(EntityType.financialCategory) ?? {};
    final accounts = s?.index(EntityType.financialAccount) ?? {};
    final account = accountId == null ? null : accounts[accountId];
    bool inScope(Json t) => accountId == null || t['accountId'] == accountId || t['toAccountId'] == accountId;

    return EntityListScreen(
      type: EntityType.transaction,
      title: account?.str('name') ?? 'Transactions',
      emptyIcon: Icons.receipt_long_outlined,
      emptyMessage: 'Record income, expenses and transfers – even offline.',
      initialValues: accountId == null ? null : {'accountId': accountId},
      actions: [
        if (account != null) IconButton(tooltip: 'Edit account', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.financialAccount, id: accountId)),
      ],
      header: account == null
          ? null
          : (context, all) => Padding(
                padding: const EdgeInsets.only(bottom: Spacing.md),
                child: StatTile(label: 'Current balance', value: MoneyFmt.format(FinanceCalc.balance(account, all)), icon: Icons.account_balance_wallet_outlined, color: context.accentOf(AppModule.finance)),
              ),
      filters: [
        ListFilter('All', inScope),
        ListFilter('Expenses', (t) => inScope(t) && t['transactionType'] == 'expense'),
        ListFilter('Income', (t) => inScope(t) && t['transactionType'] == 'income'),
        ListFilter('Transfers', (t) => inScope(t) && t['transactionType'] == 'transfer'),
        ListFilter('Investments', (t) => inScope(t) && t['sourceType'] == 'InvestmentTransaction'),
        ListFilter('Expected', (t) => inScope(t) && t['status'] == 'expected'),
      ],
      sort: (a, b) => b.str('occurredAtUtc').compareTo(a.str('occurredAtUtc')),
      groupBy: (t) => DateFmt.day(AppTime.local(t.utc('occurredAtUtc')!)),
      tileBuilder: (context, t) {
        final type = t['transactionType'];
        final signed = accountId != null ? FinanceCalc.effectOn(t, accountId!) : (type == 'income' ? t.integer('amountMinor') : type == 'expense' ? -t.integer('amountMinor') : t.integer('amountMinor'));
        final cat = categories[t['categoryId']];
        final title = switch (type) {
          'transfer' => '${accounts[t['accountId']]?.str('name') ?? '?'} → ${accounts[t['toAccountId']]?.str('name') ?? '?'}',
          'adjustment' => 'Balance adjustment',
          'investment' => '${(t.integer('amountMinor') < 0 ? 'Invested in' : 'From')} ${t.strOrNull('merchant') ?? 'investments'}',
          _ => t.strOrNull('merchant') ?? cat?.str('name') ?? type.toString().capitalized,
        };
        return RecordTile(
          leading: CircleAvatar(
            radius: 18,
            backgroundColor: _hex(cat?.strOrNull('colorHex'), type == 'transfer' ? AppColors.info : AppColors.mutedLight).withValues(alpha: 0.15),
            child: Icon(type == 'transfer' ? Icons.swap_horiz : type == 'income' ? Icons.south_west : Icons.north_east, size: 18, color: _hex(cat?.strOrNull('colorHex'), AppColors.info)),
          ),
          title: title,
          subtitle: [if (cat != null && t.strOrNull('merchant') != null) cat.str('name'), if (accountId == null && type != 'transfer') accounts[t['accountId']]?.str('name') ?? '', if (t['status'] != 'cleared') t.str('status').humanized, if (t.strOrNull('notes') != null) t.str('notes')]
              .where((x) => x.isNotEmpty)
              .join(' · '),
          trailing: AmountText(type == 'transfer' && accountId == null ? t.integer('amountMinor') : signed, colored: type != 'transfer' || accountId != null, signed: true, style: Theme.of(context).textTheme.titleSmall),
          // Invest360 cash movements are edited through their investment transaction (single source of truth).
          onTap: () => t['sourceType'] == 'InvestmentTransaction' && t['sourceId'] != null
              ? openEditor(context, EntityType.investmentTransaction, id: t['sourceId'] as String)
              : openEditor(context, EntityType.transaction, id: t.id),
        );
      },
    );
  }
}

// ----------------------------------------------------------------------------------------------- budgets & savings

class BudgetsScreen extends ConsumerWidget {
  const BudgetsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(snapshotProvider).value;
    final now = AppTime.now();
    final categories = s?.index(EntityType.financialCategory) ?? {};
    final totals = FinanceCalc.month(s?[EntityType.transaction] ?? [], now.year, now.month);
    final statuses = FinanceCalc.budgets(s?[EntityType.budget] ?? [], totals, now);
    // Previous 3 months performance for history.
    final history = [
      for (var i = 1; i <= 3; i++)
        () {
          final m = DateTime(now.year, now.month - i);
          final t = FinanceCalc.month(s?[EntityType.transaction] ?? [], m.year, m.month);
          final st = FinanceCalc.budgets(s?[EntityType.budget] ?? [], t, m);
          return (m, st.where((b) => !b.exceeded).length, st.length);
        }(),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Budgets')),
      floatingActionButton: FloatingActionButton(tooltip: 'Add budget', backgroundColor: context.accentOf(AppModule.finance), foregroundColor: context.onAccent, onPressed: () => openEditor(context, EntityType.budget), child: const Icon(Icons.add)),
      body: statuses.isEmpty
          ? EmptyState(icon: Icons.pie_chart_outline, title: 'No budgets', message: 'Set monthly limits overall or per category and get alerts before you overspend.', actionLabel: 'Add budget', onAction: () => openEditor(context, EntityType.budget))
          : ListView(padding: Spacing.page, children: [
              SectionHeader(DateFmt.month(now)),
              for (final b in statuses) Padding(padding: const EdgeInsets.only(bottom: 6), child: BudgetTile(status: b, categories: categories)),
              const SectionHeader('History'),
              for (final h in history) ListTile(contentPadding: EdgeInsets.zero, title: Text(DateFmt.month(h.$1)), trailing: Text(h.$3 == 0 ? '—' : '${h.$2}/${h.$3} within limit')),
            ]),
    );
  }
}

class SavingsScreen extends ConsumerWidget {
  const SavingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contributions = ref.watch(entityListProvider(EntityType.savingsContribution)).value ?? [];
    return EntityListScreen(
      type: EntityType.savingsGoal,
      title: 'Savings goals',
      emptyIcon: Icons.savings_outlined,
      emptyMessage: 'Emergency fund, travel, education, a vehicle – save with a target.',
      filters: [ListFilter('Active', (g) => g['status'] == 'active'), ListFilter('All', (g) => true)],
      tileBuilder: (context, g) {
        final saved = FinanceCalc.savingsProgress(g.id, contributions);
        final target = g.integer('targetAmountMinor', 1);
        final date = g.date('targetDate');
        final pace = date == null ? null : SavingsPace.of(target - saved, AppTime.today(), date);
        return AppCard(
          accent: context.accentOf(AppModule.finance),
          onTap: () => openEditor(context, EntityType.savingsGoal, id: g.id),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(g.str('name'), style: Theme.of(context).textTheme.titleSmall)),
              TextButton.icon(onPressed: () => openEditor(context, EntityType.savingsContribution, initial: {'savingsGoalId': g.id}), icon: const Icon(Icons.add, size: 16), label: const Text('Add')),
            ]),
            ProgressLine(value: saved / target, color: context.accentOf(AppModule.finance), label: 'Savings progress'),
            const SizedBox(height: 6),
            Text(
              '${MoneyFmt.format(saved)} of ${MoneyFmt.format(target)} · ${MoneyFmt.format((target - saved).clamp(0, target))} to go',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (pace != null) ...[
              const SizedBox(height: 4),
              Text(
                'Save ${MoneyFmt.format(pace.perDayMinor)}/day · ${MoneyFmt.format(pace.perWeekMinor)}/week · ${MoneyFmt.format(pace.perMonthMinor)}/month · ${pace.daysLeft} days left',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
              ),
            ] else if (date != null && saved < target && !date.isAfter(AppTime.today()))
              Text('Target date has passed', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.danger)),
          ]),
        );
      },
    );
  }
}

class InvestmentsScreen extends StatelessWidget {
  const InvestmentsScreen({super.key});

  @override
  Widget build(BuildContext context) => EntityListScreen(
        type: EntityType.investment,
        title: 'Investments',
        emptyIcon: Icons.trending_up_rounded,
        emptyMessage: 'FDs, RDs, gold, PPF, NPS and other manually valued investments. Track stocks, ETFs, mutual funds and SIPs in Invest360 instead – entering them in both counts them twice in net worth.',
        filters: [ListFilter('Open', (i) => !i.flag('isClosed')), ListFilter('Closed', (i) => i.flag('isClosed'))],
        header: (context, all) {
          final open = all.where((i) => !i.flag('isClosed'));
          final invested = open.fold(0, (s, i) => s + i.integer('investedAmountMinor'));
          final current = open.fold(0, (s, i) => s + i.integer('currentValueMinor'));
          return Padding(
            padding: const EdgeInsets.only(bottom: Spacing.md),
            child: StatGrid(children: [
              StatTile(label: 'Invested', value: MoneyFmt.format(invested, compact: true), icon: Icons.input, color: context.accentOf(AppModule.finance)),
              StatTile(label: 'Current value', value: MoneyFmt.format(current, compact: true), icon: Icons.trending_up, color: current >= invested ? AppColors.success : AppColors.danger,
                  caption: invested == 0 ? null : 'Return ${((current - invested) / invested * 100).toStringAsFixed(1)}%'),
            ]),
          );
        },
        tileBuilder: (context, i) {
          final gain = i.integer('currentValueMinor') - i.integer('investedAmountMinor');
          return RecordTile(
            title: i.str('name'),
            subtitle: '${i.str('investmentType').humanized} · invested ${MoneyFmt.format(i.integer('investedAmountMinor'), compact: true)}${i.date('valuationDate') == null ? '' : ' · valued ${DateFmt.shortDate(i.date('valuationDate')!)}'}',
            trailing: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [AmountText(i.integer('currentValueMinor')), AmountText(gain, colored: true, signed: true, style: Theme.of(context).textTheme.bodySmall)]),
            onTap: () => openEditor(context, EntityType.investment, id: i.id),
          );
        },
      );
}

class LoansScreen extends ConsumerWidget {
  const LoansScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final payments = ref.watch(entityListProvider(EntityType.loanPayment)).value ?? [];
    return EntityListScreen(
      type: EntityType.loan,
      title: 'Loans & EMI',
      emptyIcon: Icons.account_balance_outlined,
      emptyMessage: 'Track loans, EMIs, money borrowed and lent.',
      filters: [ListFilter('Active', (l) => l['status'] == 'active'), ListFilter('Borrowed', (l) => l['direction'] == 'borrowed'), ListFilter('Lent', (l) => l['direction'] == 'lent'), ListFilter('Closed', (l) => l['status'] == 'closed')],
      tileBuilder: (context, l) {
        final outstanding = FinanceCalc.loanOutstanding(l, payments);
        final principal = l.integer('principalMinor', 1);
        final mine = payments.where((p) => p['loanId'] == l.id).toList()..sort((a, b) => b.str('dueDate').compareTo(a.str('dueDate')));
        return AppCard(
          accent: l['direction'] == 'lent' ? AppColors.success : AppColors.warning,
          onTap: () => _details(context, l, mine),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(l.str('name'), style: Theme.of(context).textTheme.titleSmall)),
              Pill(l['direction'] == 'lent' ? 'Lent' : 'Borrowed', color: l['direction'] == 'lent' ? AppColors.success : AppColors.warning),
            ]),
            const SizedBox(height: Spacing.sm),
            ProgressLine(value: 1 - outstanding / principal, color: context.accentOf(AppModule.finance), label: 'Repaid'),
            const SizedBox(height: 4),
            Text(
              '${MoneyFmt.format(outstanding)} outstanding of ${MoneyFmt.format(principal)}'
              '${l['emiAmountMinor'] == null ? '' : ' · EMI ${MoneyFmt.format(l.integer('emiAmountMinor'))}${l['emiDayOfMonth'] == null ? '' : ' on day ${l['emiDayOfMonth']}'}'}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ]),
        );
      },
    );
  }

  void _details(BuildContext context, Json loan, List<Json> payments) {
    final tenure = loan.intOrNull('tenureMonths');
    final rate = loan.integer('interestRateBps');
    final principal = loan.integer('principalMinor');
    final emi = loan.intOrNull('emiAmountMinor') ?? (tenure == null ? null : FinanceCalc.emi(principal, rate, tenure));
    final totalInterest = emi == null || tenure == null ? null : emi * tenure - principal;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (c, scroll) => ListView(controller: scroll, padding: const EdgeInsets.all(16), children: [
          Text(loan.str('name'), style: Theme.of(c).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text('Rate ${(rate / 100).toStringAsFixed(2)}% p.a.${tenure == null ? '' : ' · $tenure months'}${emi == null ? '' : ' · EMI ${MoneyFmt.format(emi)}'}'),
          if (totalInterest != null) Text('Total interest over tenure: ${MoneyFmt.format(totalInterest)}', style: Theme.of(c).textTheme.bodySmall),
          if (emi != null && loan['status'] == 'active') _Payoff(outstanding: FinanceCalc.loanOutstanding(loan, payments), rate: rate, emi: emi),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => openEditor(context, EntityType.loan, id: loan.id), child: const Text('Edit loan'))),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                onPressed: () {
                  // Pre-split the payment into principal and interest using the reducing balance.
                  final outstanding = FinanceCalc.loanOutstanding(loan, payments);
                  final interest = (outstanding * rate / 10000 / 12).round();
                  final amount = emi ?? outstanding;
                  openEditor(context, EntityType.loanPayment, initial: {
                    'loanId': loan.id,
                    'amountMinor': amount,
                    'interestComponentMinor': interest.clamp(0, amount),
                    'principalComponentMinor': (amount - interest).clamp(0, outstanding),
                  });
                },
                child: const Text('Record payment'),
              ),
            ),
          ]),
          const SectionHeader('Repayment history'),
          if (payments.isEmpty) const Text('No payments recorded yet.'),
          for (final p in payments)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(MoneyFmt.format(p.integer('amountMinor'))),
              subtitle: Text('${DateFmt.date(p.date('paidDate') ?? p.date('dueDate')!)} · principal ${MoneyFmt.format(p.integer('principalComponentMinor'))} · interest ${MoneyFmt.format(p.integer('interestComponentMinor'))}'),
              trailing: Pill(p.str('status').humanized, color: p['status'] == 'paid' ? AppColors.success : AppColors.warning),
              onTap: () => openEditor(context, EntityType.loanPayment, id: p.id),
            ),
        ]),
      ),
    );
  }
}

/// What is left at the current EMI, and what an extra amount every month would change.
class _Payoff extends StatefulWidget {
  const _Payoff({required this.outstanding, required this.rate, required this.emi});

  final int outstanding;
  final int rate;
  final int emi;

  @override
  State<_Payoff> createState() => _PayoffState();
}

class _PayoffState extends State<_Payoff> {
  int _extra = 0;

  String _time(int months) => months < 12 ? '$months month${months == 1 ? '' : 's'}' : '${months ~/ 12} y${months % 12 == 0 ? '' : ' ${months % 12} m'}';

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    if (widget.outstanding <= 0) return const SizedBox.shrink();
    final base = LoanPayoff.of(outstandingMinor: widget.outstanding, annualRateBps: widget.rate, paymentMinor: widget.emi);
    final faster = _extra == 0 ? null : LoanPayoff.of(outstandingMinor: widget.outstanding, annualRateBps: widget.rate, paymentMinor: widget.emi + _extra);
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.md),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('If you keep paying ${MoneyFmt.format(widget.emi)} a month', style: text.titleSmall),
          Text(
            base == null
                ? 'The EMI does not cover the monthly interest, so the loan would never be repaid. Check the rate and the EMI.'
                : 'Repaid in ${_time(base.months)}, with about ${MoneyFmt.format(base.interestMinor)} interest still to pay.',
            style: text.bodyMedium,
          ),
          const SizedBox(height: Spacing.md),
          TextField(
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Extra payment each month', prefixText: '₹ '),
            onChanged: (v) => setState(() => _extra = MoneyFmt.parse(v) ?? 0),
          ),
          if (faster != null && base != null)
            Padding(
              padding: const EdgeInsets.only(top: Spacing.sm),
              child: Text(
                'Repaid ${_time(base.months - faster.months)} earlier and about ${MoneyFmt.format(base.interestMinor - faster.interestMinor)} less interest.',
                style: text.titleSmall,
              ),
            ),
          const SizedBox(height: 4),
          Text('Calculated on the reducing balance from your recorded payments. Your bank may round differently or charge for prepayments.', style: text.bodySmall),
        ]),
      ),
    );
  }
}

class SubscriptionsScreen extends StatelessWidget {
  const SubscriptionsScreen({super.key});

  @override
  Widget build(BuildContext context) => EntityListScreen(
        type: EntityType.subscription,
        title: 'Subscriptions',
        emptyIcon: Icons.autorenew_rounded,
        emptyMessage: 'Track streaming, cloud and software subscriptions and get renewal reminders.',
        filters: [ListFilter('Active', (x) => x['status'] == 'active'), ListFilter('Paused', (x) => x['status'] == 'paused'), ListFilter('Cancelled', (x) => x['status'] == 'cancelled')],
        sort: (a, b) => a.str('nextRenewalDate').compareTo(b.str('nextRenewalDate')),
        header: (context, all) {
          final active = all.where((x) => x['status'] == 'active');
          final monthly = active.fold(0, (s, x) => s + FinanceCalc.monthlyCost(x));
          return Padding(
            padding: const EdgeInsets.only(bottom: Spacing.md),
            child: StatGrid(children: [
              StatTile(label: 'Monthly commitment', value: MoneyFmt.format(monthly), icon: Icons.calendar_view_month, color: context.accentOf(AppModule.finance)),
              StatTile(label: 'Annual commitment', value: MoneyFmt.format(monthly * 12, compact: true), icon: Icons.calendar_today, color: context.accentOf(AppModule.finance)),
            ]),
          );
        },
        tileBuilder: (context, x) {
          final renewal = x.date('nextRenewalDate')!;
          final days = renewal.difference(AppTime.today()).inDays;
          return RecordTile(
            title: x.str('name'),
            subtitle: '${MoneyFmt.format(x.integer('amountMinor'))} ${x.str('billingCycle').humanized.toLowerCase()} · renews ${DateFmt.date(renewal)}',
            trailing: x['status'] == 'active' && days >= 0 && days <= x.integer('reminderDaysBefore', 3) ? Pill('in $days d', color: AppColors.warning) : (x['status'] != 'active' ? Pill(x.str('status').humanized) : null),
            onTap: () => openEditor(context, EntityType.subscription, id: x.id),
          );
        },
      );
}

class CategoriesScreen extends StatelessWidget {
  const CategoriesScreen({super.key});

  @override
  Widget build(BuildContext context) => EntityListScreen(
        type: EntityType.financialCategory,
        title: 'Categories',
        filters: [ListFilter('Expense', (c) => c['kind'] == 'expense'), ListFilter('Income', (c) => c['kind'] == 'income')],
        sort: (a, b) => a.str('name').compareTo(b.str('name')),
        tileBuilder: (context, c) => RecordTile(
          leading: CircleAvatar(radius: 8, backgroundColor: _hex(c.strOrNull('colorHex'), AppColors.mutedLight)),
          title: c.str('name'),
          subtitle: c['parentCategoryId'] == null ? null : 'Subcategory',
          onTap: () => openEditor(context, EntityType.financialCategory, id: c.id),
        ),
      );
}

class RecurringScreen extends ConsumerWidget {
  const RecurringScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => EntityListScreen(
        type: EntityType.recurringTransaction,
        title: 'Recurring',
        emptyIcon: Icons.event_repeat_outlined,
        emptyMessage: 'Salary, rent and other regular payments. Enable "record automatically" to post them when due.',
        actions: [
          IconButton(
            tooltip: 'Record all due items now',
            icon: const Icon(Icons.playlist_add_check),
            onPressed: () async {
              final n = await postDueRecurring(ref.read(localStoreProvider), onlyAuto: false);
              if (context.mounted) showSnack(context, n == 0 ? 'Nothing due' : 'Recorded $n transaction(s)');
            },
          ),
        ],
        sort: (a, b) => a.str('nextDueDate').compareTo(b.str('nextDueDate')),
        tileBuilder: (context, r) => RecordTile(
          title: r.str('name'),
          subtitle: '${MoneyFmt.format(r.integer('amountMinor'))} · ${r.str('transactionType')} · every ${r.integer('interval', 1) == 1 ? '' : '${r['interval']} '}${r.str('frequency')} · next ${DateFmt.date(r.date('nextDueDate')!)}',
          trailing: r.flag('autoPost') ? const Pill('Auto', icon: Icons.bolt) : null,
          onTap: () => openEditor(context, EntityType.recurringTransaction, id: r.id),
        ),
      );
}
