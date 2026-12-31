import '../shiftwork/shiftsync_panel.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/adherence.dart';
import '../../core/domain/analytics.dart';
import '../../core/domain/calculators.dart';
import '../../core/domain/coming_up.dart';
import '../../core/domain/insights.dart';
import '../../core/domain/learning.dart';
import '../../core/domain/monitoring.dart';
import '../../core/domain/personal_finance.dart';
import '../../core/domain/routine.dart';
import '../../core/domain/shiftwork_summary.dart';
import '../../core/domain/wellbeing.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/card_columns.dart';
import '../../core/widgets/widgets.dart';
import '../analytics/review_screens.dart';
import '../common/entity_list_screen.dart';
import '../devdesk/incident_screens.dart';
import '../knowledge/knowledge_hub.dart';
import '../search/search_screen.dart';
import '../quick_add/quick_add_sheet.dart';
import '../finance/safe_to_spend_screens.dart';
import '../fitness/fitness_cards.dart';
import '../fitness/fitness_screens.dart';
import '../../core/domain/fitness_data.dart';
import '../planning/capacity_screens.dart';
import '../revision/revision_screens.dart';
import '../shiftwork/forecast_screens.dart';
import '../shiftwork/routine_screens.dart';
import '../shiftwork/wellbeing_widgets.dart';
import '../signals/drafts_screens.dart';
import '../shell/app_shell.dart';

enum DashWidget {
  priorities('Daily priorities', Icons.flag_outlined),
  tasks('Tasks today', Icons.check_circle_outline),
  schedule('Schedule & shift', Icons.schedule_outlined),
  comingUp('Coming up', Icons.event_note_outlined),
  recovery('Recovery windows', Icons.bedtime_outlined),
  forecast('Energy forecast', Icons.battery_charging_full_outlined),
  capacity('Weekly capacity', Icons.donut_large_outlined),
  reviews('Reviews due', Icons.style_outlined),
  revision('Revise what you learned', Icons.psychology_alt_outlined),
  adherence('Plan adherence', Icons.checklist_rtl),
  sleep('Last night\'s sleep', Icons.bedtime_outlined),
  phoneFree('Phone-free stretch', Icons.phonelink_erase_outlined),
  energy('Energy trend', Icons.bolt_outlined),
  weightGoal('Weight goal', Icons.monitor_weight_outlined),
  todayWorkout('Today’s workout', Icons.fitness_center),
  todayPlate('Today’s plate', Icons.restaurant_menu),
  weightTrend('Weight trend', Icons.trending_up),
  foodBudget('Food vs budget', Icons.restaurant_outlined),
  drafts('Payments to confirm', Icons.receipt_long_outlined),
  safeToSpend('Safe to spend', Icons.event_available_outlined),
  finance('This month', Icons.account_balance_wallet_outlined),
  accounts('Account balances', Icons.account_balance_outlined),
  netWorth('Net worth', Icons.savings_outlined),
  goals('Goals', Icons.emoji_events_outlined),
  career('Career pipeline', Icons.work_outline),
  interviews('Upcoming interviews', Icons.record_voice_over_outlined),
  projects('Active projects', Icons.code_rounded),
  systems('Websites and incidents', Icons.monitor_heart_outlined),
  learning('Learning progress', Icons.school_outlined),
  habits('Habits', Icons.repeat_rounded),
  insights('Recommendations', Icons.lightbulb_outline),
  lookBack('Weekly review', Icons.rate_review_outlined),
  quickActions('Quick actions', Icons.bolt_outlined);

  const DashWidget(this.label, this.icon);

  final String label;
  final IconData icon;
}

final class DashItem {
  const DashItem(this.widget, this.visible);

  final DashWidget widget;
  final bool visible;
}

/// Dashboard layout (order + visibility), persisted locally.
class DashboardLayoutNotifier extends Notifier<List<DashItem>> {
  static const key = 'dashboard.layout';

  @override
  List<DashItem> build() {
    unawaited(_load());
    return [for (final w in DashWidget.values) DashItem(w, true)];
  }

  Future<void> _load() async {
    final raw = await ref.read(databaseProvider).getValue(key);
    if (raw == null) return;
    final saved = (jsonDecode(raw) as List).cast<Map>();
    final byName = DashWidget.values.asNameMap();
    final items = [
      for (final s in saved)
        if (byName[s['id']] != null) DashItem(byName[s['id']]!, s['visible'] != false),
    ];
    for (final w in DashWidget.values) {
      if (!items.any((i) => i.widget == w)) items.add(DashItem(w, true));
    }
    state = items;
  }

  Future<void> save(List<DashItem> items) async {
    state = items;
    await ref.read(databaseProvider).setValue(key, jsonEncode([for (final i in items) {'id': i.widget.name, 'visible': i.visible}]));
  }
}

final dashboardLayoutProvider = NotifierProvider<DashboardLayoutNotifier, List<DashItem>>(DashboardLayoutNotifier.new);

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final snapshot = ref.watch(snapshotProvider);
    final layout = ref.watch(dashboardLayoutProvider);
    final now = AppTime.now();

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FittedBox(fit: BoxFit.scaleDown, child: Text('${greeting(now.hour)}, ${session.displayName.split(' ').first}', style: Theme.of(context).textTheme.titleLarge)),
          Text(DateFmt.weekday(now) == '' ? '' : '${DateFmt.weekday(now)}, ${DateFmt.date(now)}', style: Theme.of(context).textTheme.bodySmall),
        ]),
        actions: const [TopActions()],
      ),
      body: AsyncBody(
        value: snapshot,
        builder: (s) {
          // Shared by five cards and only worked out when one of them is visible.
          ShiftWorkSummary? shared;
          ShiftWorkSummary work() => shared ??= ShiftWorkSummary(s, now.toUtc());
          return RefreshIndicator(
          onRefresh: () => ref.read(syncEngineProvider).sync(force: true),
          child: LayoutBuilder(builder: (context, box) => ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              // On phones every card is a list child of its own, so cards further down are only built when scrolled to.
              if (box.maxWidth < 840)
                for (final item in layout.where((i) => i.visible)) CardColumns(children: [_section(context, ref, item.widget, s, work)])
              else
                CardColumns(columns: 2, children: [for (final item in layout.where((i) => i.visible)) _section(context, ref, item.widget, s, work)]),
              const SizedBox(height: Spacing.md),
              Center(
                child: TextButton.icon(
                  onPressed: () => context.push('/dashboard/customize'),
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text('Customise dashboard'),
                ),
              ),
            ],
          )),
          );
        },
      ),
    );
  }

  Widget _section(BuildContext context, WidgetRef ref, DashWidget w, DataSnapshot s, ShiftWorkSummary Function() work) {
    final nowUtc = AppTime.nowUtc();
    final today = AppTime.today();
    final dayStart = AppTime.startOfDayUtc(today);
    final dayEnd = AppTime.startOfDayUtc(today.add(const Duration(days: 1)));
    final tasks = s[EntityType.taskItem];

    switch (w) {
      case DashWidget.priorities:
        final list = tasks.where((t) => TaskCalc.isOpen(t) && ((t.utc('dueAtUtc')?.isBefore(dayEnd) ?? false) || TaskCalc.priorityRank(t) >= 3)).toList()..sort(TaskCalc.compare);
        return _Block(
          w,
          action: 'All tasks',
          route: '/life/tasks',
          child: list.isEmpty
              ? const _Muted('Nothing urgent. Plan your day from the Life tab.')
              : Column(children: [for (final t in list.take(5)) _TaskRow(task: t)]),
        );
      case DashWidget.tasks:
        final dueToday = tasks.where((t) => (t.utc('dueAtUtc')?.isAfter(dayStart) ?? false) && t.utc('dueAtUtc')!.isBefore(dayEnd)).toList();
        final done = tasks.where((t) => t.utc('completedAtUtc') != null && t.utc('completedAtUtc')!.isAfter(dayStart)).length;
        final overdue = tasks.where((t) => TaskCalc.isOpen(t) && (t.utc('dueAtUtc')?.isBefore(dayStart) ?? false)).length;
        final open = dueToday.where(TaskCalc.isOpen).length;
        final progress = (done + open) == 0 ? 0.0 : done / (done + open);
        return _Block(w, route: '/life/planner', action: 'Planner', child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('$done done · $open left${overdue > 0 ? ' · $overdue overdue' : ''}')),
            Text('${(progress * 100).round()}%', style: Theme.of(context).textTheme.titleMedium),
          ]),
          const SizedBox(height: Spacing.sm),
          ProgressLine(value: progress, color: context.accentOf(AppModule.life), label: 'Task completion today'),
        ]));
      case DashWidget.schedule:
        return _Block(w, route: '/life/calendar', action: 'Calendar', child:
          ShiftSyncPanel(compact: true, energy: s[EntityType.energyCheckIn], health: s[EntityType.healthRecord], sleepTarget: s[EntityType.planningProfile].firstOrNull?.integer('sleepTargetMinutes', 480) ?? 480, shifts: s[EntityType.workShift], events: s[EntityType.calendarEvent], tasks: s[EntityType.taskItem]));
      case DashWidget.comingUp:
        final dates = comingUp(s, today);
        if (dates.isEmpty) return const SizedBox.shrink();
        return _Block(w, route: '/life/timeline', action: 'Timeline', child: Column(children: [
          for (final d in dates.take(5))
            _Line(icon: knowledgeTypeIcon(d.type), color: context.accentOf(d.type.module), title: d.title, subtitle: '${d.what} · ${DateFmt.shortDate(d.date)}, ${inDays(d.date, today)}', onTap: () => context.push(d.route)),
          if (dates.length > 5) _Muted('${dates.length - 5} more in the next 14 days'),
        ]));
      case DashWidget.recovery:
        // Only shown once routines are set up and a short gap is coming up in the next 7 days.
        final gaps = RoutinePlanner.recoveryGaps(s[EntityType.workShift], s[EntityType.routineTemplate])
            .where((g) => g.isShort && g.next.utc('startUtc')!.isAfter(nowUtc) && g.next.utc('startUtc')!.isBefore(nowUtc.add(const Duration(days: 7))))
            .toList();
        if (gaps.isEmpty) return const SizedBox.shrink();
        return RecoveryWarningCard(gaps: gaps);
      case DashWidget.adherence:
        final todaySummary = Adherence.fromSnapshot(s, today, today);
        final week = Adherence.fromSnapshot(s, today.subtract(const Duration(days: 6)), today);
        if (!week.hasData) return const SizedBox.shrink();
        return _Block(w, route: '/closeout', action: 'Close out', child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _ProgressRow(
            title: todaySummary.plannedItems == 0 ? 'Nothing planned today' : 'Today: ${todaySummary.done + todaySummary.partial} of ${todaySummary.plannedItems} items',
            value: (todaySummary.completedPercent ?? 0) / 100,
            color: context.accentOf(AppModule.life),
          ),
          const SizedBox(height: Spacing.xs),
          _Muted('7 days: ${week.completedPercent ?? 0}% done · study ${DateFmt.duration(week.studyActualMinutes)} of ${DateFmt.duration(week.studyPlannedMinutes)}'
              ' · close-out streak ${week.closeOutStreak}'),
        ]));
      // Shift-worker cards: each is hidden until its feature has data.
      case DashWidget.sleep:
        final sleep = work().lastSleep;
        if (sleep == null) return const SizedBox.shrink();
        String t(DateTime? x) => x == null ? '' : DateFmt.time(AppTime.local(x));
        return _Block(w, route: '/life/sleep', action: sleep.estimated ? 'Confirm' : 'Log', child: _Line(
          icon: Icons.bedtime_outlined,
          color: context.accentOf(AppModule.life),
          title: '${DateFmt.duration(sleep.minutes)}${sleep.estimated ? ' (estimated)' : ''}',
          subtitle: [
            if (sleep.startUtc != null) '${t(sleep.startUtc)}–${t(sleep.endUtc)}',
            if (sleep.interruptions != null) '${sleep.interruptions} unlock(s) during sleep',
            if (sleep.estimated) 'From your longest phone-free stretch – tap to confirm',
          ].join(' · '),
          onTap: () => context.push('/life/sleep'),
        ));
      case DashWidget.phoneFree:
        final sw = work();
        if (sw.phoneFreeMinutes == null) return const SizedBox.shrink();
        return _Block(w, route: '/settings/signals/data', action: 'Details', child: _Line(icon: Icons.phonelink_erase_outlined, title: DateFmt.duration(sw.phoneFreeMinutes!), subtitle: sw.phoneFreeLine));
      case DashWidget.energy:
        final days = work().energyLast7;
        if (days == null) return const SizedBox.shrink();
        final known = days.whereType<double>().toList();
        return _Block(w, route: '/checkin', action: 'Check in', child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            height: 48,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final (i, v) in days.indexed)
                Expanded(
                  child: Semantics(
                    label: v == null ? 'No check-in' : 'Energy ${v.toStringAsFixed(1)}',
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      height: v == null ? 4 : 8 + v * 8,
                      decoration: BoxDecoration(
                        color: v == null ? context.mutedText.withValues(alpha: 0.2) : context.accentOf(AppModule.life).withValues(alpha: i == days.length - 1 ? 1 : 0.6),
                        borderRadius: const BorderRadius.all(Radius.circular(4)),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: Spacing.xs),
          _Muted('7-day average ${(known.reduce((a, b) => a + b) / known.length).toStringAsFixed(1)}/5 · ${known.length} day(s) with check-ins'),
        ]));
      case DashWidget.forecast:
        return ForecastCard(snapshot: s, nowUtc: nowUtc);
      case DashWidget.capacity:
        return CapacityCard(snapshot: s, today: AppTime.dateOnly(AppTime.local(nowUtc)));
      case DashWidget.reviews:
        return DueReviewsCard(snapshot: s, day: AppTime.dateOnly(AppTime.local(nowUtc)));
      case DashWidget.revision:
        final due = Learning.dueForRevision(s, today);
        if (due.isEmpty) return const SizedBox.shrink();
        return _Block(w, route: '/knowledge', action: 'Knowledge', child: Column(children: [
          for (final (type, r) in due.take(3))
            _Line(icon: knowledgeTypeIcon(type), color: context.accentOf(AppModule.career), title: r.strOrNull('title') ?? r.str('topic'), subtitle: 'Due ${DateFmt.shortDate(r.date('nextRevisionDate')!)}', onTap: () => openRecord(context, type, r)),
          if (due.length > 3) _Muted('${due.length - 3} more to revise'),
        ]));
      case DashWidget.safeToSpend:
        return SafeToSpendCard(snapshot: s, today: AppTime.dateOnly(AppTime.local(nowUtc)));
      case DashWidget.weightGoal:
        if (WeightTrend.activeGoal(s) == null) return const SizedBox.shrink();
        return WeightGoalCard(snapshot: s);
      case DashWidget.todayWorkout:
        if (todaysWorkout(s, nowUtc) == null) return const SizedBox.shrink();
        return TodayWorkoutCard(snapshot: s);
      case DashWidget.todayPlate:
        return TodayPlateCard(snapshot: s);
      case DashWidget.weightTrend:
        if (WeightTrend.readings(s[EntityType.healthRecord]).length < 2) return const SizedBox.shrink();
        return WeightTrendCard(snapshot: s);
      case DashWidget.foodBudget:
        final food = work().foodBudget;
        if (food == null) return const SizedBox.shrink();
        return _Block(w, route: '/finance/budgets', action: 'Budgets', child: _ProgressRow(
          title: '${MoneyFmt.format(food.spentMinor)} of ${MoneyFmt.format(food.limitMinor)} on food',
          value: food.used.clamp(0, 1).toDouble(),
          color: food.used > 1 ? AppColors.danger : food.used > 0.8 ? AppColors.warning : context.accentOf(AppModule.finance),
        ));
      case DashWidget.drafts:
        final sw = work();
        if (sw.pendingDrafts.isEmpty) return const SizedBox.shrink();
        return _Block(w, route: '/finance/drafts', action: 'Review', child: Column(children: [
          for (final d in sw.pendingDrafts.take(3)) DraftTile(draft: d, snapshot: s),
          if (sw.pendingDrafts.length > 3) _Muted(sw.draftsLine),
        ]));
      case DashWidget.finance:
        final now = AppTime.now();
        final m = FinanceCalc.month(s[EntityType.transaction], now.year, now.month);
        final c = context.accentOf(AppModule.finance);
        return _Block(w, route: '/finance', action: 'FinTrack', child: Column(children: [
          Row(children: [
            Expanded(child: _Metric('Income', MoneyFmt.format(m.income, compact: true), AppColors.success)),
            Expanded(child: _Metric('Expenses', MoneyFmt.format(m.expense, compact: true), AppColors.danger)),
            Expanded(child: _Metric('Saved', MoneyFmt.format(m.savings, compact: true), m.savings < 0 ? AppColors.danger : c)),
          ]),
          const SizedBox(height: Spacing.sm),
          ProgressLine(value: m.income == 0 ? 0 : m.expense / m.income, color: c, label: 'Spent share of income'),
          const SizedBox(height: 4),
          Align(alignment: Alignment.centerLeft, child: Text('Savings rate ${(m.savingsRate * 100).toStringAsFixed(0)}%', style: Theme.of(context).textTheme.bodySmall)),
        ]));
      case DashWidget.accounts:
        final accounts = s[EntityType.financialAccount].where((a) => a['isArchived'] != true).toList();
        final txs = s[EntityType.transaction];
        final total = accounts.where((a) => a['includeInNetWorth'] != false).fold(0, (sum, a) => sum + FinanceCalc.balance(a, txs));
        return _Block(w, route: '/finance/accounts', action: 'Accounts', child: Column(children: [
          _Line(icon: Icons.account_balance_wallet_outlined, title: 'Total balance', trailing: AmountText(total, style: Theme.of(context).textTheme.titleMedium)),
          for (final a in accounts.take(4)) _Line(icon: Icons.circle, iconSize: 10, title: a.str('name'), trailing: AmountText(FinanceCalc.balance(a, txs))),
        ]));
      case DashWidget.netWorth:
        final worth = FinanceView.netWorth(s, today);
        final months = FinanceView.health(s, today).emergencyMonths;
        if (worth.accounts == 0 && worth.total == 0) return const SizedBox.shrink();
        return _Block(w, route: '/finance/health', action: 'Money health', child: Row(children: [
          Expanded(child: _Metric('Net worth', MoneyFmt.format(worth.total, compact: true), context.accentOf(AppModule.finance))),
          Expanded(child: _Metric('Owed', MoneyFmt.format(worth.liabilities, compact: true), context.mutedText)),
          Expanded(child: _Metric('Emergency fund', months == null ? '—' : '${months.toStringAsFixed(1)} months', context.mutedText)),
        ]));
      case DashWidget.goals:
        final savings = s[EntityType.savingsGoal].where((g) => g['status'] == 'active').toList();
        final goals = s[EntityType.goal].where((g) => g['status'] == 'inProgress' || g['status'] == 'notStarted').toList();
        return _Block(w, route: '/life/goals', action: 'Goals', child: Column(children: [
          for (final g in savings.take(3))
            _ProgressRow(
              title: g.str('name'),
              value: FinanceCalc.savingsProgress(g.id, s[EntityType.savingsContribution]) / g.integer('targetAmountMinor', 1),
              caption: '${MoneyFmt.format(FinanceCalc.savingsProgress(g.id, s[EntityType.savingsContribution]), compact: true)} of ${MoneyFmt.format(g.integer('targetAmountMinor'), compact: true)}',
              color: context.accentOf(AppModule.finance),
            ),
          for (final g in goals.take(3))
            _ProgressRow(
              title: g.str('title'),
              value: TaskCalc.progress(s[EntityType.goalMilestone].where((m) => m['goalId'] == g.id)),
              caption: g.date('targetDate') == null ? g.str('area').humanized : 'Due ${DateFmt.shortDate(g.date('targetDate')!)}',
              color: context.accentOf(AppModule.life),
            ),
          if (savings.isEmpty && goals.isEmpty) const _Muted('Set a personal or savings goal to track progress here.'),
        ]));
      case DashWidget.career:
        final apps = s[EntityType.jobApplication];
        int count(Set<String> stages) => apps.where((a) => stages.contains(a['stage'])).length;
        final c = context.accentOf(AppModule.career);
        return _Block(w, route: '/career/applications', action: 'Applications', child: Row(children: [
          Expanded(child: _Metric('Applied', '${count({'applied', 'shortlisted'})}', c)),
          Expanded(child: _Metric('Interviewing', '${count({'interviewScheduled', 'interviewCompleted'})}', c)),
          Expanded(child: _Metric('Offers', '${count({'offerReceived', 'accepted'})}', AppColors.success)),
        ]));
      case DashWidget.interviews:
        final list = s[EntityType.interview].where((i) => i['outcome'] == 'pending' && i.utc('scheduledAtUtc')!.isAfter(nowUtc)).toList()
          ..sort((a, b) => a.utc('scheduledAtUtc')!.compareTo(b.utc('scheduledAtUtc')!));
        final apps = s.index(EntityType.jobApplication);
        return _Block(w, route: '/career/interviews', action: 'All', child: list.isEmpty
            ? const _Muted('No interviews scheduled.')
            : Column(children: [
                for (final i in list.take(3))
                  _Line(icon: Icons.record_voice_over_outlined, color: context.accentOf(AppModule.career), title: '${i.str('roundName')} · ${apps[i['jobApplicationId']]?.str('jobTitle') ?? ''}', subtitle: DateFmt.relative(i.utc('scheduledAtUtc')!)),
              ]));
      case DashWidget.projects:
        final list = s[EntityType.project].where((p) => p['status'] == 'active').toList();
        return _Block(w, route: '/career/projects', action: 'Projects', child: list.isEmpty
            ? const _Muted('No active projects.')
            : Column(children: [
                for (final p in list.take(3))
                  _ProgressRow(
                    title: p.str('name'),
                    value: TaskCalc.progress(tasks.where((t) => t['projectId'] == p.id)),
                    caption: switch (tasks.where((t) => t['projectId'] == p.id && TaskCalc.isOpen(t)).length) { 1 => '1 open task', final n => '$n open tasks' },
                    color: context.accentOf(AppModule.career),
                  ),
              ]));
      case DashWidget.systems:
        final monitors = [for (final m in s[EntityType.monitoredEndpoint]) if (m['isEnabled'] != false) (m, monitorStatus(m, s[EntityType.monitorResult], s[EntityType.monitorIncident], nowUtc))];
        final open = s[EntityType.serviceIncident].where(incidentOpen).toList();
        if (monitors.isEmpty && open.isEmpty) return const SizedBox.shrink();
        int count(Set<MonitorState> states) => monitors.where((m) => states.contains(m.$2.state)).length;
        final down = monitors.where((m) => const {MonitorState.down, MonitorState.failing}.contains(m.$2.state)).toList();
        final unknown = count(const {MonitorState.stale, MonitorState.noData});
        final checked = monitors.map((m) => m.$2.latest?.utc('checkedAtUtc')).whereType<DateTime>().fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
        return _Block(w, route: '/dev/monitors', action: 'Monitoring', child: Column(children: [
          if (monitors.isNotEmpty)
            _Line(
              icon: down.isNotEmpty ? Icons.error_outline : unknown > 0 ? Icons.cloud_off_rounded : Icons.check_circle_outline,
              color: down.isNotEmpty ? AppColors.danger : unknown > 0 ? context.mutedText : AppColors.success,
              title: ['${count(const {MonitorState.up})} up', if (down.isNotEmpty) '${down.length} down: ${down.map((m) => m.$1.str('name')).join(', ')}', if (unknown > 0) '$unknown without a recent check'].join(', '),
              subtitle: checked == null ? 'Checks run on the Core360 server' : 'Newest check ${DateFmt.relative(checked)}',
              onTap: () => context.push('/dev/monitors'),
            ),
          for (final i in open.take(3))
            _Line(icon: Icons.crisis_alert_rounded, color: incidentColor(context, i), title: i.str('title'), subtitle: 'Incident, ${i.str('status').humanized.toLowerCase()}', onTap: () => context.push('/dev/incidents/${i.id}')),
        ]));
      case DashWidget.learning:
        final topics = s[EntityType.roadmapTopic];
        final total = topics.fold<num>(0, (a, t) => a + ((t['estimatedHours'] as num?) ?? 0));
        final done = topics.where((t) => t['status'] == 'completed').fold<num>(0, (a, t) => a + ((t['estimatedHours'] as num?) ?? 0));
        final weekMinutes = s[EntityType.studySession].where((x) => x.utc('startUtc')!.isAfter(nowUtc.subtract(const Duration(days: 7)))).fold(0, (a, x) => a + x.integer('durationMinutes'));
        return _Block(w, route: '/career/roadmaps', action: 'Roadmaps', child: _ProgressRow(
          title: 'Roadmap completion',
          value: total == 0 ? 0 : done / total,
          caption: '${done.toStringAsFixed(0)} of ${total.toStringAsFixed(0)} h · ${DateFmt.duration(weekMinutes)} studied this week',
          color: context.accentOf(AppModule.career),
        ));
      case DashWidget.habits:
        final habits = s[EntityType.habit].where((h) => h['isArchived'] != true && h['frequency'] == 'daily' && HabitCalc.isScheduled(h, today)).toList();
        final logs = s[EntityType.habitLog];
        final done = habits.where((h) => HabitCalc.countOn(logs.where((l) => l['habitId'] == h.id), today) >= h.integer('targetCount', 1)).length;
        return _Block(w, route: '/life/habits', action: 'Habits', child: habits.isEmpty
            ? const _Muted('Build a routine: add your first habit.')
            : _ProgressRow(title: '$done of ${habits.length} habits done today', value: done / habits.length, color: context.accentOf(AppModule.life)));
      case DashWidget.insights:
        final insights = computeInsights(s, nowUtc);
        return _Block(w, route: '/insights', action: 'All', child: insights.isEmpty
            ? const _Muted('All clear. Recommendations appear here as your data grows.')
            : Column(children: [
                for (final i in insights.take(3))
                  _Line(
                    icon: i.level == InsightLevel.warning ? Icons.warning_amber_rounded : Icons.lightbulb_outline,
                    color: i.level == InsightLevel.warning ? AppColors.warning : context.accentOf(i.module),
                    title: i.title,
                    subtitle: i.explanation,
                    onTap: i.route == null ? null : () => context.push(i.route!),
                  ),
              ]));
      case DashWidget.lookBack:
        final last = PeriodKind.week.back(today, 1).$1;
        final review = findReview(s, PeriodKind.week, last);
        return _Block(w, route: '/analytics/reviews', action: 'All reviews', child: _Line(
          icon: review == null ? Icons.edit_note_rounded : Icons.check_circle_outline,
          color: review == null ? context.mutedText : AppColors.success,
          title: review == null ? 'Look back on last week' : 'Last week is reviewed',
          subtitle: review == null ? 'What worked, what did not, and what to change' : review.strOrNull('nextChanges') ?? review.strOrNull('wentWell') ?? 'Open it to add notes',
          onTap: () => context.push('/analytics/review?kind=week&start=${AppTime.isoDate(last)}'),
        ));
      case DashWidget.quickActions:
        return _Block(w, child: Wrap(spacing: Spacing.sm, runSpacing: Spacing.sm, children: [
          for (final a in quickActions.where((a) => const {'Expense', 'Income', 'Task', 'Habit', 'Note', 'Job application', 'Reminder'}.contains(a.label)))
            ActionChip(avatar: Icon(a.icon, size: 18, color: context.accentOf(a.module)), label: Text(a.label), onPressed: () => openEditor(context, a.type, initial: a.initial)),
        ]));
    }
  }
}

class _Block extends StatelessWidget {
  const _Block(this.widget, {required this.child, this.action, this.route});

  final DashWidget widget;
  final Widget child;
  final String? action;
  final String? route;

  @override
  Widget build(BuildContext context) => AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(widget.icon, size: 18, color: context.mutedText),
            const SizedBox(width: Spacing.sm),
            Expanded(child: Text(widget.label, style: Theme.of(context).textTheme.titleSmall)),
            if (action != null && route != null)
              TextButton(
                style: TextButton.styleFrom(padding: const EdgeInsets.only(left: Spacing.md), alignment: Alignment.centerRight),
                onPressed: () => context.push(route!),
                child: Text(action!),
              ),
          ]),
          SizedBox(height: action != null && route != null ? 0 : Spacing.md),
          child,
        ]),
      );
}

class _Muted extends StatelessWidget {
  const _Muted(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(text, style: Theme.of(context).textTheme.bodySmall);
}

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.value, this.color);

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: context.mutedText)),
        const SizedBox(height: 2),
        FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: Theme.of(context).textTheme.titleMedium?.copyWith(color: color, fontWeight: FontWeight.w700))),
      ]);
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.title, this.subtitle, this.trailing, this.color, this.iconSize = 20, this.onTap});

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Color? color;
  final double iconSize;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            SizedBox(width: 24, child: Icon(icon, size: iconSize, color: color ?? context.mutedText)),
            const SizedBox(width: Spacing.md),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                if (subtitle?.isNotEmpty ?? false) Text(subtitle!, style: Theme.of(context).textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
              ]),
            ),
            ?trailing,
          ]),
        ),
      );
}

class _ProgressRow extends StatelessWidget {
  const _ProgressRow({required this.title, required this.value, this.caption, this.color});

  final String title;
  final double value;
  final String? caption;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis)),
            Text('${(value.clamp(0, 1) * 100).round()}%', style: Theme.of(context).textTheme.labelMedium),
          ]),
          const SizedBox(height: 6),
          ProgressLine(value: value, color: color, label: title),
          if (caption != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(caption!, style: Theme.of(context).textTheme.bodySmall)),
        ]),
      );
}

/// Checkbox row that completes a task in place.
class _TaskRow extends ConsumerWidget {
  const _TaskRow({required this.task});

  final Json task;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final due = task.utc('dueAtUtc');
    final overdue = due != null && due.isBefore(AppTime.nowUtc());
    return InkWell(
      onTap: () => context.push('/life/tasks/${task.id}'),
      child: Row(children: [
        Checkbox(
          semanticLabel: 'Done: ${task.str('title')}',
          value: task['status'] == 'done',
          onChanged: (v) => ref.read(localStoreProvider).save(EntityType.taskItem, {...task, 'status': v == true ? 'done' : 'todo', 'completedAtUtc': v == true ? AppTime.isoUtc(AppTime.nowUtc()) : null}),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(task.str('title'), maxLines: 1, overflow: TextOverflow.ellipsis),
            if (due != null) Text(DateFmt.relative(due), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: overdue ? AppColors.danger : null)),
          ]),
        ),
        Icon(Icons.flag_rounded, size: 16, color: priorityColor(task['priority'] as String?)),
      ]),
    );
  }
}

class DashboardCustomizeScreen extends ConsumerWidget {
  const DashboardCustomizeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(dashboardLayoutProvider);
    final notifier = ref.read(dashboardLayoutProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: const Text('Customise dashboard'), actions: [
        TextButton(onPressed: () => notifier.save([for (final w in DashWidget.values) DashItem(w, true)]), child: const Text('Reset')),
      ]),
      body: ReorderableListView(
        padding: Spacing.page,
        onReorderItem: (from, to) {
          final list = [...items];
          final item = list.removeAt(from);
          list.insert(to, item);
          notifier.save(list);
        },
        children: [
          for (final (i, item) in items.indexed)
            SwitchListTile(
              key: ValueKey(item.widget),
              secondary: Icon(item.widget.icon),
              title: Text(item.widget.label),
              subtitle: const Text('Drag to reorder'),
              value: item.visible,
              onChanged: (v) {
                final list = [...items];
                list[i] = DashItem(item.widget, v);
                notifier.save(list);
              },
            ),
        ],
      ),
    );
  }
}
