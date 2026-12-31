import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../theme/tokens.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'calculators.dart';
import 'forecast.dart';
import 'learning.dart';
import 'personal_finance.dart';
import 'snapshot.dart';
import 'time_tracking.dart';

enum PeriodKind {
  day('Day'),
  week('Week'),
  month('Month'),
  quarter('Quarter'),
  year('Year');

  const PeriodKind(this.label);

  final String label;

  /// Local calendar period containing [d]: `[from, until)`. Weeks start on Monday.
  (DateTime, DateTime) range(DateTime d) => switch (this) {
        day => (DateTime(d.year, d.month, d.day), DateTime(d.year, d.month, d.day + 1)),
        week => (DateTime(d.year, d.month, d.day - d.weekday + 1), DateTime(d.year, d.month, d.day - d.weekday + 8)),
        month => (DateTime(d.year, d.month), DateTime(d.year, d.month + 1)),
        quarter => (DateTime(d.year, (d.month - 1) ~/ 3 * 3 + 1), DateTime(d.year, (d.month - 1) ~/ 3 * 3 + 4)),
        year => (DateTime(d.year), DateTime(d.year + 1)),
      };

  /// The period [n] steps before the one starting at [from].
  (DateTime, DateTime) back(DateTime from, int n) => range(switch (this) {
        day => DateTime(from.year, from.month, from.day - n),
        week => DateTime(from.year, from.month, from.day - 7 * n),
        month => DateTime(from.year, from.month - n),
        quarter => DateTime(from.year, from.month - 3 * n),
        year => DateTime(from.year - n),
      });

  String title(DateTime from) => switch (this) {
        day => DateFmt.date(from),
        week => 'Week of ${DateFmt.shortDate(from)}',
        month => DateFmt.month(from),
        quarter => 'Q${(from.month - 1) ~/ 3 + 1} ${from.year}',
        year => '${from.year}',
      };

  String shortTitle(DateTime from) => switch (this) {
        day || week => DateFmt.shortDate(from),
        month => DateFmt.month(from).substring(0, 3),
        quarter => 'Q${(from.month - 1) ~/ 3 + 1}',
        year => '${from.year}',
      };
}

enum MetricUnit { count, minutes, money, percent }

/// The figures the analytics can show. [definition] is always displayed with the figure. A metric is null when there is
/// nothing to measure, which is not the same as zero.
enum Metric {
  tasksDone('Tasks completed', 'Tasks marked done in the period.', AppModule.life, MetricUnit.count, better: 1),
  tasksOnTime('Finished on time', 'Tasks with a due time that were completed by it ÷ all completed tasks with a due time.', AppModule.life, MetricUnit.percent, better: 1),
  habits('Habit consistency', 'Scheduled habit days on which the target was reached ÷ scheduled habit days up to today.', AppModule.life, MetricUnit.percent, better: 1),
  sleep('Average sleep', 'Recorded sleep minutes ÷ days with a sleep record. Days without a record are not counted.', AppModule.life, MetricUnit.minutes),
  workouts('Workouts', 'Completed workout sessions.', AppModule.life, MetricUnit.count, better: 1),
  goals('Goals reached', 'Goals and goal milestones completed in the period.', AppModule.life, MetricUnit.count, better: 1),
  work('Shift hours', 'Worked time of recorded shifts, without leave and days off.', AppModule.life, MetricUnit.minutes),
  income('Income', 'Recorded income. Transfers and expected entries are not counted.', AppModule.finance, MetricUnit.money, better: 1),
  expense('Spending', 'Recorded expenses. Transfers, investments and expected entries are not counted.', AppModule.finance, MetricUnit.money, better: -1),
  savingsRate('Savings rate', '(Income − spending) ÷ income. Shown only when income was recorded.', AppModule.finance, MetricUnit.percent, better: 1),
  learning('Learning time', 'Recorded study sessions.', AppModule.career, MetricUnit.minutes, better: 1),
  learningDays('Learning days', 'Days with at least one study session or "What I learned" entry.', AppModule.career, MetricUnit.count, better: 1),
  practical('Topics practised', 'Learning topics whose hands-on step was done in the period.', AppModule.career, MetricUnit.count, better: 1),
  applications('Applications sent', 'Job applications that moved to "applied".', AppModule.career, MetricUnit.count),
  development('Development time', 'Tracked development sessions.', AppModule.dev, MetricUnit.minutes),
  projectTasks('Project tasks completed', 'Completed tasks that belong to a project.', AppModule.dev, MetricUnit.count, better: 1),
  bugsFixed('Bugs resolved', 'Bugs whose resolution was recorded in the period.', AppModule.dev, MetricUnit.count, better: 1);

  const Metric(this.label, this.definition, this.module, this.unit, {this.better = 0});

  final String label;
  final String definition;
  final AppModule module;
  final MetricUnit unit;

  /// 1: more is better, -1: less is better, 0: neither, so a change is not coloured.
  final int better;

  String format(num v) => switch (unit) {
        MetricUnit.count => '${v.round()}',
        MetricUnit.minutes => DateFmt.duration(v.round()),
        MetricUnit.money => MoneyFmt.format(v.round(), compact: v.abs() >= 10000000),
        MetricUnit.percent => '${(v * 100).round()}%',
      };
}

typedef MetricValue = ({Metric metric, num? value, num? previous});

abstract final class Analytics {
  static bool _dateIn(DateTime? d, DateTime from, DateTime until) => d != null && !d.isBefore(from) && d.isBefore(until);

  /// The value of [m] in the local days `[from, until)`; null when there is nothing to measure.
  static num? value(DataSnapshot s, Metric m, DateTime from, DateTime until, DateTime today) {
    int? some(int n, EntityType type) => s[type].isEmpty ? null : n;
    final (start, end) = (AppTime.startOfDayUtc(from), AppTime.startOfDayUtc(until));
    bool within(DateTime? utc) => utc != null && !utc.isBefore(start) && utc.isBefore(end);
    Iterable<Json> done() => s[EntityType.taskItem].where((t) => t['status'] == 'done' && within(t.utc('completedAtUtc')));
    switch (m) {
      case Metric.tasksDone:
        return some(done().length, EntityType.taskItem);
      case Metric.tasksOnTime:
        final due = done().where((t) => t.utc('dueAtUtc') != null).toList();
        return due.isEmpty ? null : due.where((t) => !t.utc('completedAtUtc')!.isAfter(t.utc('dueAtUtc')!)).length / due.length;
      case Metric.habits:
        final logs = <String, List<Json>>{};
        for (final l in s[EntityType.habitLog]) {
          if (_dateIn(l.date('date'), from, until)) (logs[l.str('habitId')] ??= []).add(l);
        }
        var scheduled = 0;
        var met = 0;
        for (final h in s[EntityType.habit].where((h) => h['isArchived'] != true)) {
          final start = h.date('startDate');
          for (var d = from; d.isBefore(until) && !d.isAfter(today); d = DateTime(d.year, d.month, d.day + 1)) {
            if ((start != null && d.isBefore(start)) || !HabitCalc.isScheduled(h, d)) continue;
            scheduled++;
            if (HabitCalc.countOn(logs[h.id] ?? const [], d) >= h.integer('targetCount', 1)) met++;
          }
        }
        return scheduled == 0 ? null : met / scheduled;
      case Metric.sleep:
        final byDay = <DateTime, int>{};
        for (final (date, minutes) in SleepDebt.entries(s[EntityType.healthRecord].where((r) => r['metric'] == 'sleep'))) {
          if (_dateIn(date, from, until)) byDay.update(date, (v) => v + minutes, ifAbsent: () => minutes);
        }
        return byDay.isEmpty ? null : byDay.values.fold(0, (a, b) => a + b) / byDay.length;
      case Metric.workouts:
        return some(s[EntityType.workoutSession].where((w) => w['status'] == 'completed' && _dateIn(w.date('date'), from, until)).length, EntityType.workoutSession);
      case Metric.goals:
        return s[EntityType.goal].isEmpty ? null : [...s[EntityType.goal], ...s[EntityType.goalMilestone]].where((g) => within(g.utc('completedAtUtc'))).length;
      case Metric.work:
        return some(s[EntityType.workShift].where((x) => _dateIn(x.date('shiftDate'), from, until) && !(x.utc('startUtc')?.isAfter(AppTime.nowUtc()) ?? true)).fold(0, (a, x) => a + ShiftCalc.workedMinutes(x)), EntityType.workShift);
      case Metric.income:
        return some(FinanceView.totals(s, from, until).$1, EntityType.transaction);
      case Metric.expense:
        return some(FinanceView.totals(s, from, until).$2, EntityType.transaction);
      case Metric.savingsRate:
        final (income, expense) = FinanceView.totals(s, from, until);
        return income <= 0 ? null : (income - expense) / income;
      case Metric.learning:
        return some(Learning.minutesOn(s, '', from: from, until: until), EntityType.studySession);
      case Metric.learningDays:
        if (s[EntityType.studySession].isEmpty && s[EntityType.learningEntry].isEmpty) return null;
        return {
          for (final x in s[EntityType.studySession])
            if (within(x.utc('startUtc'))) AppTime.isoDate(AppTime.local(x.utc('startUtc')!)),
          for (final x in s[EntityType.learningEntry])
            if (_dateIn(x.date('learnedOn'), from, until)) x.str('learnedOn').substring(0, 10),
        }.length;
      case Metric.practical:
        return some(s[EntityType.learningTopic].where((t) => _dateIn(t.date('implementedOn'), from, until)).length, EntityType.learningTopic);
      case Metric.applications:
        return some(s[EntityType.applicationStageChange].where((c) => c['toStage'] == 'applied' && within(c.utc('changedAtUtc'))).length, EntityType.jobApplication);
      case Metric.development:
        final sessions = s[EntityType.devTimeEntry].where((e) => within(e.utc('startedAtUtc')));
        return s[EntityType.devTimeEntry].isEmpty ? null : sessions.isEmpty ? 0 : TimeTracking.summarize(sessions, AppTime.nowUtc()).totalMinutes;
      case Metric.projectTasks:
        return s[EntityType.project].isEmpty ? null : done().where((t) => t['projectId'] != null).length;
      case Metric.bugsFixed:
        return some(s[EntityType.devIssue].where((i) => within(i.utc('resolvedAtUtc'))).length, EntityType.devIssue);
    }
  }

  /// The range the previous value is measured in: the whole previous period, or only its first days while the current
  /// period is still running, so a half-finished month is not compared with a full one.
  static (DateTime, DateTime) comparable(PeriodKind kind, DateTime from, DateTime today) {
    final (_, until) = kind.range(from);
    final (prevFrom, prevUntil) = kind.back(from, 1);
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    if (!tomorrow.isBefore(until)) return (prevFrom, prevUntil);
    final elapsed = DateTime.utc(tomorrow.year, tomorrow.month, tomorrow.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays;
    final cut = DateTime(prevFrom.year, prevFrom.month, prevFrom.day + elapsed);
    return (prevFrom, cut.isAfter(prevUntil) ? prevUntil : cut);
  }

  static List<MetricValue> compare(DataSnapshot s, PeriodKind kind, DateTime from, DateTime today, {Iterable<Metric> metrics = Metric.values}) {
    final (_, until) = kind.range(from);
    final (pf, pu) = comparable(kind, from, today);
    return [for (final m in metrics) (metric: m, value: value(s, m, from, until, today), previous: value(s, m, pf, pu, today))];
  }

  /// The last [count] periods up to the one starting at [from], oldest first.
  static List<(DateTime, num?)> series(DataSnapshot s, Metric m, PeriodKind kind, DateTime from, DateTime today, {int count = 6}) => [
        for (var i = count - 1; i >= 0; i--)
          () {
            final (a, b) = kind.back(from, i);
            return (a, value(s, m, a, b, today));
          }(),
      ];

  /// Observations for a review, each naming the figures behind it.
  static ({List<String> improved, List<String> declined, List<String> unfinished}) observations(DataSnapshot s, PeriodKind kind, DateTime from, DateTime today) {
    final improved = <String>[];
    final declined = <String>[];
    for (final v in compare(s, kind, from, today)) {
      final (now, before) = (v.value, v.previous);
      if (now == null || before == null || now == before || v.metric.better == 0) continue;
      // Small movements are noise: at least 10 % of the earlier value (or 5 points for a percentage).
      if ((now - before).abs() < (v.metric.unit == MetricUnit.percent ? 0.05 : before.abs() * 0.1)) continue;
      final line = '${v.metric.label}: ${v.metric.format(now)} (before: ${v.metric.format(before)})';
      ((now > before) == (v.metric.better > 0) ? improved : declined).add(line);
    }
    final (_, until) = kind.range(from);
    final start = AppTime.startOfDayUtc(from), end = AppTime.startOfDayUtc(until), nowUtc = AppTime.nowUtc();
    final passed = end.isBefore(nowUtc) ? end : nowUtc;
    bool missed(DateTime? due) => due != null && !due.isBefore(start) && due.isBefore(passed);
    final open = s[EntityType.taskItem].where((t) => TaskCalc.isOpen(t) && missed(t.utc('dueAtUtc'))).toList()..sort(TaskCalc.compare);
    return (improved: improved, declined: declined, unfinished: [for (final t in open) t.str('title')]);
  }
}
