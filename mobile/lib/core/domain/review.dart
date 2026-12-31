import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'adherence.dart';
import 'analytics.dart';
import 'calculators.dart';
import 'forecast.dart';
import 'learning.dart';
import 'personal_finance.dart';
import 'snapshot.dart';
import 'time_tracking.dart';

typedef TimeUse = ({String label, int minutes});
typedef CategorySpend = ({String? categoryId, String name, int minor, int previousMinor});
typedef ProjectActivity = ({Json project, int tasksDone, int minutes, int bugsFixed});

/// What the records say about one period. It lists facts for the user to judge; it does not grade the period.
final class ReviewFacts {
  ReviewFacts._({
    required this.completed,
    required this.unfinished,
    required this.improved,
    required this.declined,
    required this.timeLost,
    required this.income,
    required this.expense,
    required this.learningMinutes,
    required this.learned,
    required this.projects,
    required this.next,
  });

  final List<String> completed;
  final List<String> unfinished;
  final List<String> improved;
  final List<String> declined;

  /// Facts that help answer "where was time wasted": distracting apps, skipped plans, study that did not happen.
  final List<String> timeLost;
  final int income;
  final int expense;
  final int learningMinutes;

  /// Topics of the "What I learned" entries.
  final List<String> learned;
  final List<ProjectActivity> projects;

  /// Open commitments of the next period: tasks due, project and goal dates, interviews.
  final List<String> next;

  static ReviewFacts of(DataSnapshot s, PeriodKind kind, DateTime from, DateTime today) {
    final (_, until) = kind.range(from);
    final (_, nextUntil) = kind.range(until);
    final (start, end, nextEnd) = (AppTime.startOfDayUtc(from), AppTime.startOfDayUtc(until), AppTime.startOfDayUtc(nextUntil));
    bool inPeriod(DateTime? utc) => utc != null && !utc.isBefore(start) && utc.isBefore(end);
    bool inNext(DateTime? utc) => utc != null && !utc.isBefore(end) && utc.isBefore(nextEnd);
    bool dayInNext(DateTime? d) => d != null && !d.isBefore(until) && d.isBefore(nextUntil);

    final done = s[EntityType.taskItem].where((t) => t['status'] == 'done' && inPeriod(t.utc('completedAtUtc'))).toList()
      ..sort((a, b) => TaskCalc.priorityRank(b).compareTo(TaskCalc.priorityRank(a)));
    final seen = Analytics.observations(s, kind, from, today);
    final (income, expense) = FinanceView.totals(s, from, until);

    final projects = <ProjectActivity>[];
    for (final p in s[EntityType.project]) {
      final tasks = done.where((t) => t['projectId'] == p.id).length;
      final sessions = s[EntityType.devTimeEntry].where((e) => e['projectId'] == p.id && inPeriod(e.utc('startedAtUtc')));
      final minutes = sessions.isEmpty ? 0 : TimeTracking.summarize(sessions, AppTime.nowUtc()).totalMinutes;
      final bugs = s[EntityType.devIssue].where((i) => i['projectId'] == p.id && inPeriod(i.utc('resolvedAtUtc'))).length;
      if (tasks + minutes + bugs > 0) projects.add((project: p, tasksDone: tasks, minutes: minutes, bugsFixed: bugs));
    }
    projects.sort((a, b) => (b.tasksDone + b.bugsFixed).compareTo(a.tasksDone + a.bugsFixed));

    return ReviewFacts._(
      completed: [
        for (final g in s[EntityType.goal]) if (g['status'] == 'completed' && inPeriod(g.utc('completedAtUtc'))) 'Goal: ${g.str('title')}',
        for (final t in done) t.str('title'),
      ],
      unfinished: seen.unfinished,
      improved: seen.improved,
      declined: seen.declined,
      timeLost: _timeLost(s, from, until, today),
      income: income,
      expense: expense,
      learningMinutes: Learning.minutesOn(s, '', from: from, until: until),
      learned: [
        for (final e in s[EntityType.learningEntry])
          if (e.date('learnedOn') case final d? when !d.isBefore(from) && d.isBefore(until)) e.str('topic'),
      ],
      projects: projects,
      next: [
        for (final p in s[EntityType.project])
          if (const {'active', 'planning'}.contains(p['status']) && dayInNext(p.date('targetDate'))) 'Project ${p.str('name')} is due on ${DateFmt.shortDate(p.date('targetDate')!)}',
        for (final g in s[EntityType.goal])
          if (g['status'] == 'inProgress' && dayInNext(g.date('targetDate'))) 'Goal ${g.str('title')} is due on ${DateFmt.shortDate(g.date('targetDate')!)}',
        for (final i in s[EntityType.interview])
          if (i['outcome'] == 'pending' && inNext(i.utc('scheduledAtUtc'))) 'Interview: ${i.str('roundName')} on ${DateFmt.dateTime(AppTime.local(i.utc('scheduledAtUtc')!))}',
        for (final t in (s[EntityType.taskItem].where((t) => TaskCalc.isOpen(t) && inNext(t.utc('dueAtUtc'))).toList()..sort(TaskCalc.compare)).take(8)) t.str('title'),
      ],
    );
  }

  static List<String> _timeLost(DataSnapshot s, DateTime from, DateTime until, DateTime today) {
    final last = DateTime(until.year, until.month, until.day - 1);
    final plan = Adherence.fromSnapshot(s, from, last.isAfter(today) ? today : last);
    var distraction = 0;
    var days = 0;
    for (final d in s[EntityType.signalDay]) {
      final date = d.date('date');
      final minutes = d.intOrNull('distractionMinutes');
      if (date == null || minutes == null || date.isBefore(from) || !date.isBefore(until)) continue;
      distraction += minutes;
      days++;
    }
    return [
      if (days > 0) '${DateFmt.duration(distraction)} in the apps you marked as distracting, on $days recorded day${days == 1 ? '' : 's'}',
      if (plan.skipped > 0) '${plan.skipped} of ${plan.plannedItems} planned routine items were skipped',
      if (plan.studyPlannedMinutes > plan.studyActualMinutes) '${DateFmt.duration(plan.studyPlannedMinutes - plan.studyActualMinutes)} of planned study did not happen',
    ];
  }

  /// Recorded time by activity in `[from, until)`, longest first. Activities can overlap (studying during a shift), so the
  /// parts are not a share of the whole period.
  static List<TimeUse> timeUse(DataSnapshot s, DateTime from, DateTime until, DateTime today) {
    int minutes(Metric m) => (Analytics.value(s, m, from, until, today) ?? 0).round();
    var sleep = 0;
    for (final (date, value) in SleepDebt.entries(s[EntityType.healthRecord].where((r) => r['metric'] == 'sleep'))) {
      if (!date.isBefore(from) && date.isBefore(until)) sleep += value;
    }
    var workouts = 0;
    for (final w in s[EntityType.workoutSession].where((w) => w['status'] == 'completed')) {
      final date = w.date('date');
      if (date != null && !date.isBefore(from) && date.isBefore(until)) workouts += w.integer('activeSeconds');
    }
    return [
      (label: 'Sleep', minutes: sleep),
      (label: 'Shifts', minutes: minutes(Metric.work)),
      (label: 'Study', minutes: minutes(Metric.learning)),
      (label: 'Development', minutes: minutes(Metric.development)),
      (label: 'Workouts', minutes: workouts ~/ 60),
    ].where((t) => t.minutes > 0).toList()
      ..sort((a, b) => b.minutes.compareTo(a.minutes));
  }

  /// Recorded expenses by category, largest first, next to the same part of the period before.
  static List<CategorySpend> spending(DataSnapshot s, PeriodKind kind, DateTime from, DateTime today) {
    final (_, until) = kind.range(from);
    final (pf, pu) = Analytics.comparable(kind, from, today);
    final names = {for (final c in s[EntityType.financialCategory]) c.id: c.str('name')};
    final now = <String?, int>{}, before = <String?, int>{};
    final (start, end) = (AppTime.startOfDayUtc(from), AppTime.startOfDayUtc(until));
    final (previousStart, previousEnd) = (AppTime.startOfDayUtc(pf), AppTime.startOfDayUtc(pu));
    for (final t in s[EntityType.transaction]) {
      final at = t.utc('occurredAtUtc');
      if (at == null || t['transactionType'] != 'expense' || t['status'] == 'expected') continue;
      final target = !at.isBefore(start) && at.isBefore(end) ? now : !at.isBefore(previousStart) && at.isBefore(previousEnd) ? before : null;
      target?.update(t.strOrNull('categoryId'), (v) => v + t.integer('amountMinor'), ifAbsent: () => t.integer('amountMinor'));
    }
    return [
      for (final e in now.entries) (categoryId: e.key, name: names[e.key] ?? 'Uncategorised', minor: e.value, previousMinor: before[e.key] ?? 0),
    ]..sort((a, b) => b.minor.compareTo(a.minor));
  }
}
