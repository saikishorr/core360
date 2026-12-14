import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/domain/time_tracking.dart';
import '../../core/domain/adherence.dart';
import '../../core/domain/capacity.dart';
import '../../core/domain/calculators.dart';
import '../../core/domain/fitness_data.dart';
import '../../core/domain/invest.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/providers.dart';
import '../../core/widgets/widgets.dart';
import 'report_exports.dart';

enum ReportPeriod { day, week, month, quarter, year }

/// Period boundaries in the user's local calendar.
(DateTime, DateTime) periodRange(ReportPeriod period, DateTime today) => switch (period) {
      ReportPeriod.day => (today, today.add(const Duration(days: 1))),
      ReportPeriod.week => (today.subtract(Duration(days: today.weekday - 1)), today.subtract(Duration(days: today.weekday - 1)).add(const Duration(days: 7))),
      ReportPeriod.month => (DateTime(today.year, today.month), DateTime(today.year, today.month + 1)),
      ReportPeriod.quarter => (DateTime(today.year, ((today.month - 1) ~/ 3) * 3 + 1), DateTime(today.year, ((today.month - 1) ~/ 3) * 3 + 4)),
      ReportPeriod.year => (DateTime(today.year), DateTime(today.year + 1)),
    };

/// Cross-module review for a period: productivity, habits, work, learning, career, projects, money and goals.
final class PersonalReview {
  PersonalReview(DataSnapshot s, this.from, this.to) {
    final fromUtc = AppTime.startOfDayUtc(from);
    final toUtc = AppTime.startOfDayUtc(to);
    bool inRange(DateTime? utc) => utc != null && !utc.isBefore(fromUtc) && utc.isBefore(toUtc);
    bool dateIn(DateTime? d) => d != null && !d.isBefore(from) && d.isBefore(to);

    final last = to.subtract(const Duration(days: 1));
    final today = AppTime.today();
    adherence = Adherence.fromSnapshot(s, from, last.isAfter(today) ? today : last);
    // Weekly review only: allocated vs actual per commitment (capacity planner).
    final isWeek = from.weekday == DateTime.monday && to.difference(from).inDays == 7;
    commitments = isWeek ? Capacity.forWeek(s, from).$2 : const [];

    final tasks = s[EntityType.taskItem];
    tasksCompleted = tasks.where((t) => inRange(t.utc('completedAtUtc'))).length;
    tasksDue = tasks.where((t) => inRange(t.utc('dueAtUtc'))).length;
    tasksOverdue = tasks.where((t) => TaskCalc.isOpen(t) && (t.utc('dueAtUtc')?.isBefore(AppTime.nowUtc()) ?? false)).length;

    final habits = s[EntityType.habit].where((h) => h['isArchived'] != true).toList();
    var scheduled = 0;
    var met = 0;
    for (var d = from; d.isBefore(to) && !d.isAfter(AppTime.today()); d = d.add(const Duration(days: 1))) {
      for (final h in habits) {
        if (!HabitCalc.isScheduled(h, d) || d.isBefore(h.date('startDate') ?? d)) continue;
        scheduled++;
        if (HabitCalc.countOn(s[EntityType.habitLog].where((l) => l['habitId'] == h.id), d) >= h.integer('targetCount', 1)) met++;
      }
    }
    habitConsistency = scheduled == 0 ? 0 : met / scheduled;

    final shifts = s[EntityType.workShift].where((x) => dateIn(x.date('shiftDate'))).toList();
    workMinutes = shifts.fold(0, (a, x) => a + ShiftCalc.workedMinutes(x));
    overtimeMinutes = shifts.fold(0, (a, x) => a + x.integer('overtimeMinutes'));
    learningMinutes = s[EntityType.studySession].where((x) => inRange(x.utc('startUtc'))).fold(0, (a, x) => a + x.integer('durationMinutes'));

    final changes = s[EntityType.applicationStageChange].where((c) => inRange(c.utc('changedAtUtc'))).toList();
    applicationsSent = changes.where((c) => c['toStage'] == 'applied').length;
    interviewsReached = changes.where((c) => c['toStage'] == 'interviewScheduled').map((c) => c['jobApplicationId']).toSet().length;
    offers = changes.where((c) => c['toStage'] == 'offerReceived').length;
    projectTasksDone = tasks.where((t) => t['projectId'] != null && inRange(t.utc('completedAtUtc'))).length;
    final sessions = s[EntityType.devTimeEntry].where((e) => inRange(e.utc('startedAtUtc')));
    devMinutes = sessions.isEmpty ? null : TimeTracking.summarize(sessions, AppTime.nowUtc()).totalMinutes;
    releases = s[EntityType.projectRelease].where((r) => dateIn(r.date('releasedOn'))).length;
    achievements = s[EntityType.workJournalEntry].where((e) => e['entryType'] == 'achievement' && dateIn(e.date('date'))).map((e) => e.str('title')).toList();

    for (final t in s[EntityType.transaction]) {
      if (t['status'] == 'expected' || !inRange(t.utc('occurredAtUtc'))) continue;
      if (t['transactionType'] == 'income') income += t.integer('amountMinor');
      if (t['transactionType'] == 'expense') {
        expense += t.integer('amountMinor');
        byCategory.update(t['categoryId'] as String?, (v) => v + t.integer('amountMinor'), ifAbsent: () => t.integer('amountMinor'));
      }
    }
    goalsCompleted = s[EntityType.goal].where((g) => inRange(g.utc('completedAtUtc'))).length;
    milestonesCompleted = s[EntityType.goalMilestone].where((m) => inRange(m.utc('completedAtUtc'))).length;
    invest = InvestReview.of(s, from, to, today);
    fitness = FitnessReview.of(s, from, to);
    pendingResponsibilities = [
      ...tasks.where((t) => TaskCalc.isOpen(t) && TaskCalc.priorityRank(t) >= 3).map((t) => t.str('title')),
      ...s[EntityType.interview].where((i) => i['outcome'] == 'pending' && (i.utc('scheduledAtUtc')?.isAfter(AppTime.nowUtc()) ?? false)).map((i) => 'Interview: ${i.str('roundName')}'),
    ].take(8).toList();
  }

  final DateTime from;
  final DateTime to;
  late final AdherenceSummary adherence;
  late final List<CommitmentWeek> commitments;
  late final int tasksCompleted;
  late final int tasksDue;
  late final int tasksOverdue;
  late final double habitConsistency;
  late final int workMinutes;
  late final int overtimeMinutes;
  late final int learningMinutes;
  late final int applicationsSent;
  late final int interviewsReached;
  late final int offers;
  late final int projectTasksDone;

  /// Tracked development time; null when nothing was tracked (no data, not zero).
  late final int? devMinutes;
  late final int releases;
  late final List<String> achievements;
  int income = 0;
  int expense = 0;
  final Map<String?, int> byCategory = {};
  late final int goalsCompleted;
  late final int milestonesCompleted;
  late final List<String> pendingResponsibilities;

  /// Invest360 summary; null without investment records.
  late final InvestReview? invest;

  /// Home fitness and diet summary; null without fitness data in the period.
  late final FitnessReview? fitness;

  double get savingsRate => income == 0 ? 0 : (income - expense) / income;

  List<String> attentionAreas() => [
        if (tasksOverdue > 0) '$tasksOverdue overdue task(s): review estimates and let ShiftSync allocate the next available slots.',
        if (habitConsistency < 0.5 && habitConsistency > 0) 'Habit consistency below 50%',
        if (income > 0 && savingsRate < 0.1) 'Savings rate below 10%',
        if (expense > income && income > 0) 'Spending exceeded income',
        if (applicationsSent > 0 && interviewsReached == 0) 'Applications are not converting to interviews – revisit your resume',
        if (overtimeMinutes > 120) 'Overtime exceeded two hours: protect recovery sleep and reduce optional commitments next week.',
        if (learningMinutes == 0) 'No learning recorded: reserve one short study block in an available high-energy period.',
        if (projectTasksDone == 0 && pendingResponsibilities.isNotEmpty) 'Review project blockers and choose one deliverable for the coming week.',
        ...?invest?.attention(),
        ...?fitness?.attention(),
      ];
}

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  ReportPeriod _period = ReportPeriod.week;

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Reports & reviews'), actions: [
        PopupMenuButton<String>(
          tooltip: 'Export',
          icon: const Icon(Icons.file_download_outlined),
          onSelected: (v) => _export(v, snap.value),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'pdf', child: ListTile(leading: Icon(Icons.picture_as_pdf_outlined), title: Text('Review as PDF'))),
            PopupMenuItem(value: 'xlsx', child: ListTile(leading: Icon(Icons.table_chart_outlined), title: Text('Review + transactions (Excel)'))),
            PopupMenuItem(value: 'csv', child: ListTile(leading: Icon(Icons.description_outlined), title: Text('Transactions (CSV)'))),
            PopupMenuItem(value: 'fitness-csv', child: ListTile(leading: Icon(Icons.fitness_center), title: Text('Fitness & diet data (CSV)'))),
          ],
        ),
      ]),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final (from, to) = periodRange(_period, AppTime.today());
          final r = PersonalReview(s, from, to);
          final categories = s.index(EntityType.financialCategory);
          final top = (r.byCategory.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(5);
          final attention = r.attentionAreas();
          return ListView(padding: Spacing.page, children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<ReportPeriod>(
                segments: [for (final p in ReportPeriod.values) ButtonSegment(value: p, label: Text(p.name.capitalized))],
                selected: {_period},
                onSelectionChanged: (v) => setState(() => _period = v.first),
              ),
            ),
            const SizedBox(height: Spacing.sm),
            Text('${DateFmt.date(from)} – ${DateFmt.date(to.subtract(const Duration(days: 1)))}', style: Theme.of(context).textTheme.bodySmall),
            _section(context, 'Productivity', AppModule.life, [
              ('Tasks completed', '${r.tasksCompleted}'),
              ('Completion vs due', r.tasksDue == 0 ? '—' : '${(r.tasksCompleted / r.tasksDue * 100).clamp(0, 999).round()}%'),
              ('Habit consistency', '${(r.habitConsistency * 100).round()}%'),
              ('Working hours', DateFmt.duration(r.workMinutes)),
              ('Overtime', DateFmt.duration(r.overtimeMinutes)),
              ('Goals / milestones done', '${r.goalsCompleted} / ${r.milestonesCompleted}'),
            ]),
            if (r.adherence.hasData)
              _section(context, 'Plan adherence', AppModule.life, [
                ('Routine items completed', r.adherence.completedPercent == null ? '—' : '${r.adherence.completedPercent}% (${r.adherence.done} done, ${r.adherence.partial} partly, ${r.adherence.skipped} skipped)'),
                ('Study planned vs actual', '${DateFmt.duration(r.adherence.studyPlannedMinutes)} / ${DateFmt.duration(r.adherence.studyActualMinutes)}'),
                ('Meals completed', '${r.adherence.mealsCompleted} of ${r.adherence.mealsPlanned}'),
                ('Days with spending logged', '${r.adherence.daysWithSpending} of ${r.adherence.days}'),
                ('Close-out streak', '${r.adherence.closeOutStreak} day(s)'),
              ]),
            if (r.fitness case final f?) _section(context, 'Fitness & diet (estimates)', AppModule.life, f.rows()),
            if (r.commitments.isNotEmpty)
              _section(context, 'Commitments (actual / allocated)', AppModule.life, [
                for (final c in r.commitments) (c.name, '${DateFmt.duration(c.actualMinutes)} / ${DateFmt.duration(c.allocatedMinutes)}'),
              ]),
            _section(context, 'Career', AppModule.career, [
              ('Learning hours', DateFmt.duration(r.learningMinutes)),
              ('Applications sent', '${r.applicationsSent}'),
              ('Reached interview', r.applicationsSent == 0 ? '${r.interviewsReached}' : '${r.interviewsReached} (${(r.interviewsReached / r.applicationsSent * 100).round()}%)'),
              ('Offers', '${r.offers}'),
              ('Project tasks done', '${r.projectTasksDone}'),
              ('Development hours', r.devMinutes == null ? 'Not tracked' : DateFmt.duration(r.devMinutes!)),
              ('Releases', '${r.releases}'),
            ]),
            _section(context, 'Finance', AppModule.finance, [
              ('Income', MoneyFmt.format(r.income)),
              ('Expenses', MoneyFmt.format(r.expense)),
              ('Net savings', MoneyFmt.format(r.income - r.expense)),
              ('Savings rate', '${(r.savingsRate * 100).round()}%'),
              for (final e in top) ('  ${categories[e.key]?.str('name') ?? 'Uncategorised'}', MoneyFmt.format(e.value)),
            ]),
            if (r.invest case final inv?) ...[
              _section(context, 'Investments', AppModule.finance, inv.rows()),
              if (inv.decisions.isNotEmpty || inv.alertsTriggered.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: Spacing.sm),
                  child: Text([...inv.decisions.map((d) => 'Decision – $d'), ...inv.alertsTriggered.map((a) => 'Alert – $a')].join('\n'), style: Theme.of(context).textTheme.bodySmall),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Period figures come from transactions dated in the period; the portfolio value is today\'s. Not investment advice.', style: Theme.of(context).textTheme.bodySmall),
              ),
            ],
            if (r.achievements.isNotEmpty) ...[const SectionHeader('Achievements'), for (final a in r.achievements) ListTile(dense: true, leading: const Icon(Icons.emoji_events_outlined), title: Text(a))],
            if (r.pendingResponsibilities.isNotEmpty) ...[const SectionHeader('Pending responsibilities'), for (final a in r.pendingResponsibilities) ListTile(dense: true, leading: const Icon(Icons.pending_actions), title: Text(a))],
            const SectionHeader('Needs attention'),
            if (attention.isEmpty) const ListTile(dense: true, leading: Icon(Icons.check_circle_outline, color: AppColors.success), title: Text('Nothing flagged for this period'))
            else for (final a in attention) ListTile(dense: true, leading: const Icon(Icons.warning_amber_rounded, color: AppColors.warning), title: Text(a)),
            const SizedBox(height: 32),
          ]);
        },
      ),
    );
  }

  Widget _section(BuildContext context, String title, AppModule module, List<(String, String)> rows) => Padding(
        padding: const EdgeInsets.only(top: Spacing.lg),
        child: AppCard(
          accent: context.accentOf(module),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: Spacing.sm),
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [Expanded(child: Text(r.$1, style: Theme.of(context).textTheme.bodyMedium)), Text(r.$2, style: Theme.of(context).textTheme.titleSmall)]),
              ),
          ]),
        ),
      );

  Future<void> _export(String kind, DataSnapshot? s) async {
    if (s == null) return;
    final (from, to) = periodRange(_period, AppTime.today());
    final review = PersonalReview(s, from, to);
    final stamp = AppTime.isoDate(AppTime.today());
    try {
      final file = switch (kind) {
        'pdf' => await saveAndShare(await buildPdf(review, s, ref.read(sessionProvider).displayName), 'core360-review-${_period.name}-$stamp.pdf', 'application/pdf'),
        'xlsx' => await saveAndShare(buildExcel(review, s), 'core360-report-${_period.name}-$stamp.xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'),
        'fitness-csv' => await saveAndShare(Uint8List.fromList(utf8.encode(fitnessCsv(s))), 'core360-fitness-$stamp.csv', 'text/csv'),
        _ => await exportTransactionsCsv(s),
      };
      if (mounted) showSnack(context, 'Saved ${p.basename(file.path)}');
    } catch (e) {
      if (mounted) showSnack(context, 'Export failed: $e', error: true);
    }
  }
}

/// Writes all transactions to a CSV file in the app documents folder. Amounts use exact decimal formatting.
Future<File> exportTransactionsCsv(DataSnapshot s) =>
    saveAndShare(Uint8List.fromList(utf8.encode(transactionsCsv(s))), 'core360-transactions-${AppTime.isoDate(AppTime.today())}.csv', 'text/csv');

String transactionsCsv(DataSnapshot s) {
  final accounts = s.index(EntityType.financialAccount);
  final categories = s.index(EntityType.financialCategory);
  String esc(Object? v) {
    final text = '${v ?? ''}';
    // Neutralise spreadsheet formula injection and quote special characters.
    final safe = RegExp(r'^[=+\-@]').hasMatch(text) && v is! num ? "'$text" : text;
    return safe.contains(RegExp(r'[",\n]')) ? '"${safe.replaceAll('"', '""')}"' : safe;
  }

  final rows = [...s[EntityType.transaction]]..sort((a, b) => a.str('occurredAtUtc').compareTo(b.str('occurredAtUtc')));
  final buffer = StringBuffer('Date,Type,Amount (INR),Account,To account,Category,Merchant,Payment method,Status,Notes,Tags\n');
  for (final t in rows) {
    buffer.writeln([
      DateFmt.dateTime(AppTime.local(t.utc('occurredAtUtc')!)),
      t['transactionType'],
      MoneyFmt.toInput(t.integer('amountMinor')),
      accounts[t['accountId']]?.str('name'),
      accounts[t['toAccountId']]?.str('name'),
      categories[t['categoryId']]?.str('name'),
      t['merchant'],
      t['paymentMethod'],
      t['status'],
      t['notes'],
      t['tags'],
    ].map(esc).join(','));
  }
  return buffer.toString();
}
