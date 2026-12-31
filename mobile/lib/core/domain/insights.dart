import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../theme/tokens.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'calculators.dart';
import 'dev_insights.dart';
import 'fitness_insights.dart';
import 'personal_insights.dart';
import 'shift_insights.dart';
import 'snapshot.dart';

enum InsightLevel { info, suggestion, warning }

/// A change the user can approve. Nothing is created or modified without approval.
final class SuggestedAction {
  const SuggestedAction(this.label, this.type, this.record);

  final String label;
  final EntityType type;
  final Json record;
}

final class LocalInsight {
  const LocalInsight({required this.key, required this.module, required this.title, required this.explanation, this.level = InsightLevel.info, this.route, this.action});

  /// Stable key, used to remember dismissals.
  final String key;
  final AppModule module;
  final String title;

  /// Why this insight was produced (always shown – recommendations must be explainable).
  final String explanation;
  final InsightLevel level;
  final String? route;
  final SuggestedAction? action;
}

/// Deterministic, rule-based Personal Intelligence Engine running on-device (offline).
/// Mirrors the server rules in backend/src/Core360.Application/Intelligence.
List<LocalInsight> computeInsights(DataSnapshot s, DateTime nowUtc) {
  final out = <LocalInsight>[];
  final now = AppTime.local(nowUtc);
  final today = AppTime.dateOnly(now);
  final categories = s.index(EntityType.financialCategory);

  // FinTrack: budgets near/over limit, with contributing categories.
  final totals = FinanceCalc.month(s[EntityType.transaction], now.year, now.month);
  for (final b in FinanceCalc.budgets(s[EntityType.budget], totals, now)) {
    if (!b.alert) continue;
    final top = (totals.byCategory.entries.toList()..sort((a, c) => c.value.compareTo(a.value))).take(3).map((e) => '${categories[e.key]?.str('name') ?? 'Uncategorised'} ${MoneyFmt.format(e.value)}');
    out.add(LocalInsight(
      key: 'budget-${b.budget.id}-${now.year}-${now.month}-${b.exceeded}',
      module: AppModule.finance,
      level: b.exceeded ? InsightLevel.warning : InsightLevel.suggestion,
      title: b.exceeded ? 'Budget exceeded: ${b.budget.str('name')}' : 'Budget nearly used: ${b.budget.str('name')}',
      explanation: 'Spent ${MoneyFmt.format(b.spent)} of ${MoneyFmt.format(b.limit)} (${(b.used * 100).toStringAsFixed(0)}%).'
          '${b.budget['categoryId'] == null && top.isNotEmpty ? ' Largest: ${top.join(', ')}.' : ''}',
      route: '/finance/budgets',
    ));
  }

  // FinTrack: salary recorded this month -> savings allocation suggestion.
  final salaryCats = categories.values.where((c) => c['kind'] == 'income' && c['name'] == 'Salary').map((c) => c.id).toSet();
  final salary = s[EntityType.transaction].where((t) => t['transactionType'] == 'income' && salaryCats.contains(t['categoryId']) && FinanceCalc.inMonth(t, now.year, now.month)).firstOrNull;
  if (salary != null) {
    final planned = s[EntityType.budget].where((b) => b['isActive'] != false).fold(0, (sum, b) => sum + b.integer('limitMinor'));
    final available = totals.income - planned;
    final suggestion = available > 0 ? available : totals.income ~/ 5;
    final goal = s[EntityType.savingsGoal].where((g) => g['status'] == 'active').firstOrNull;
    out.add(LocalInsight(
      key: 'salary-${now.year}-${now.month}',
      module: AppModule.finance,
      level: InsightLevel.suggestion,
      title: 'Allocate this month\'s salary',
      explanation: 'Income this month is ${MoneyFmt.format(totals.income)}'
          '${planned > 0 ? ' against budgets of ${MoneyFmt.format(planned)}' : ' and no budgets are set (20% rule)'}. '
          'Consider saving ${MoneyFmt.format(suggestion)}${goal == null ? '.' : ' towards "${goal.str('name')}".'}',
      route: '/finance/savings',
      action: goal == null
          ? null
          : SuggestedAction('Add ${MoneyFmt.format(suggestion)} to ${goal.str('name')}', EntityType.savingsContribution,
              {'savingsGoalId': goal.id, 'amountMinor': suggestion, 'date': AppTime.isoDate(today), 'notes': 'Salary allocation'}),
    ));
  }

  // FinTrack: subscription renewals and their impact on upcoming expenses.
  final subs = s[EntityType.subscription].where((x) => x['status'] == 'active').toList();
  final next30 = subs.where((x) {
    final d = x.date('nextRenewalDate')?.difference(today).inDays;
    return d != null && d >= 0 && d <= 30;
  }).fold(0, (sum, x) => sum + x.integer('amountMinor'));
  for (final sub in subs) {
    final days = sub.date('nextRenewalDate')?.difference(today).inDays;
    if (days == null || days < 0 || days > sub.integer('reminderDaysBefore', 3)) continue;
    out.add(LocalInsight(
      key: 'sub-${sub.id}-${sub['nextRenewalDate']}',
      module: AppModule.finance,
      title: '${sub.str('name')} renews in $days day(s)',
      explanation: 'It will charge ${MoneyFmt.format(sub.integer('amountMinor'))}. Renewals in the next 30 days total ${MoneyFmt.format(next30)}.',
      route: '/finance/subscriptions',
    ));
  }

  // CareerOS: certifications approaching expiry.
  for (final c in s[EntityType.certification]) {
    final days = c.date('expiresOn')?.difference(today).inDays;
    if (days == null || days > c.integer('reminderDaysBefore', 30) || days < -30) continue;
    out.add(LocalInsight(
      key: 'cert-${c.id}-${c['expiresOn']}',
      module: AppModule.career,
      level: days < 0 ? InsightLevel.warning : InsightLevel.suggestion,
      title: days < 0 ? '${c.str('name')} has expired' : 'Renew ${c.str('name')} ($days days left)',
      explanation: 'Issued by ${c.str('issuingOrganization')}, expires ${DateFmt.date(c.date('expiresOn')!)}.',
      route: '/career/certifications',
      action: SuggestedAction('Create renewal reminder', EntityType.reminder, {
        'title': 'Renew ${c.str('name')}',
        'category': 'certification',
        'remindAtUtc': AppTime.isoUtc(AppTime.toUtc(DateTime(today.year, today.month, today.day + 1, 10))),
        'isCompleted': false,
      }),
    ));
  }

  // CareerOS -> LifeOS: upcoming interviews, open prep tasks and free (shift-less) days.
  final shiftDays = s[EntityType.workShift].where((x) => x['status'] == 'scheduled').map((x) => x['shiftDate']).toSet();
  for (final i in s[EntityType.interview]) {
    final at = i.utc('scheduledAtUtc');
    if (i['outcome'] != 'pending' || at == null || at.isBefore(nowUtc) || at.difference(nowUtc).inDays > 3) continue;
    final openPrep = s[EntityType.taskItem].where((t) => t['interviewId'] == i.id && TaskCalc.isOpen(t)).length;
    final freeDays = [for (var d = today; d.isBefore(AppTime.dateOnly(AppTime.local(at))); d = d.add(const Duration(days: 1))) d].where((d) => !shiftDays.contains(AppTime.isoDate(d))).toList();
    final app = s.byId(EntityType.jobApplication, i['jobApplicationId'] as String?);
    out.add(LocalInsight(
      key: 'interview-${i.id}',
      module: AppModule.career,
      level: InsightLevel.warning,
      title: 'Prepare for ${i.str('roundName')} · ${DateFmt.relative(at)}',
      explanation: '${app == null ? '' : '${app.str('jobTitle')}. '}$openPrep preparation task(s) open. '
          '${freeDays.isEmpty ? 'No shift-free days before the interview; plan a short session.' : 'Shift-free days: ${freeDays.map(DateFmt.shortDate).join(', ')}.'}',
      route: '/career/interviews',
      action: SuggestedAction('Plan a 60-min study session', EntityType.studySession, {
        'startUtc': AppTime.isoUtc(AppTime.toUtc(DateTime((freeDays.firstOrNull ?? today).year, (freeDays.firstOrNull ?? today).month, (freeDays.firstOrNull ?? today).day, 19))),
        'durationMinutes': 60,
        'notes': 'Interview preparation: ${i.str('roundName')}',
      }),
    ));
  }

  // CareerOS: project deadlines with pending tasks.
  for (final p in s[EntityType.project]) {
    final target = p.date('targetDate');
    if (target == null || !(p['status'] == 'active' || p['status'] == 'planning')) continue;
    final days = target.difference(today).inDays;
    if (days > 7) continue;
    final open = s[EntityType.taskItem].where((t) => t['projectId'] == p.id && TaskCalc.isOpen(t)).length;
    if (open == 0) continue;
    out.add(LocalInsight(
      key: 'project-${p.id}-${p['targetDate']}',
      module: AppModule.career,
      level: days < 0 ? InsightLevel.warning : InsightLevel.suggestion,
      title: days < 0 ? '${p.str('name')} is past its target date' : '${p.str('name')} is due in $days day(s)',
      explanation: '$open task(s) are still open for this project.',
      route: '/career/projects/${p.id}',
    ));
  }

  // CareerOS: learning delays.
  for (final r in s[EntityType.learningRoadmap]) {
    final overdue = s[EntityType.roadmapTopic].where((t) => t['roadmapId'] == r.id && t['status'] != 'completed' && (t.date('dueDate')?.isBefore(today) ?? false)).toList();
    if (overdue.isEmpty) continue;
    final hours = overdue.fold<num>(0, (sum, t) => sum + ((t['estimatedHours'] as num?) ?? 0));
    out.add(LocalInsight(
      key: 'roadmap-${r.id}-${overdue.length}',
      module: AppModule.career,
      level: InsightLevel.suggestion,
      title: '"${r.str('title')}" is behind schedule',
      explanation: '${overdue.length} topic(s), ${hours.toStringAsFixed(1)} h, are past due. Two weeks at ${(hours / 2).ceil()} h/week would catch up.',
      route: '/career/roadmaps/${r.id}',
    ));
  }

  // LifeOS: shift timing changes -> routine adjustments.
  final tomorrow = today.add(const Duration(days: 1));
  Json? shiftOn(DateTime d) => s[EntityType.workShift].where((x) => x['shiftDate'] == AppTime.isoDate(d) && x['status'] == 'scheduled').firstOrNull;
  final next = shiftOn(tomorrow);
  if (next != null) {
    final nextStart = AppTime.local(next.utc('startUtc')!);
    final cur = shiftOn(today);
    final curStart = cur == null ? null : AppTime.local(cur.utc('startUtc')!);
    final changed = curStart == null || ((nextStart.hour * 60 + nextStart.minute) - (curStart.hour * 60 + curStart.minute)).abs() >= 240;
    if (changed || next['shiftType'] == 'night') {
      final sleepBy = nextStart.subtract(const Duration(hours: 9));
      out.add(LocalInsight(
        key: 'shift-${next.id}-${next['startUtc']}',
        module: AppModule.life,
        level: InsightLevel.suggestion,
        title: next['shiftType'] == 'night' ? 'Night shift tomorrow' : 'Shift timing changes tomorrow',
        explanation: 'Starts at ${DateFmt.time(nextStart)}${curStart == null ? '' : ' (today ${DateFmt.time(curStart)})'}. '
            'Aim to sleep by ${DateFmt.time(sleepBy)} and keep study sessions clear of your shift.',
        route: '/life/shifts',
      ));
    }
  }

  // LifeOS: goals due soon.
  for (final g in s[EntityType.goal]) {
    final target = g.date('targetDate');
    if (target == null || g['status'] == 'completed' || g['status'] == 'abandoned') continue;
    final days = target.difference(today).inDays;
    if (days > 14) continue;
    final ms = s[EntityType.goalMilestone].where((m) => m['goalId'] == g.id).toList();
    out.add(LocalInsight(
      key: 'goal-${g.id}-${g['targetDate']}',
      module: AppModule.life,
      level: days < 0 ? InsightLevel.warning : InsightLevel.info,
      title: days < 0 ? 'Goal overdue: ${g.str('title')}' : 'Goal due in $days day(s): ${g.str('title')}',
      explanation: ms.isEmpty ? 'Add milestones to make progress measurable.' : '${ms.where((m) => m.flag('isCompleted')).length} of ${ms.length} milestones complete.',
      route: '/life/goals/${g.id}',
    ));
  }

  // LifeOS: overdue tasks.
  final startOfToday = AppTime.startOfDayUtc(today);
  final overdue = s[EntityType.taskItem].where((t) => TaskCalc.isOpen(t) && (t.utc('dueAtUtc')?.isBefore(startOfToday) ?? false)).length;
  if (overdue > 0) {
    out.add(LocalInsight(
      key: 'overdue-${AppTime.isoDate(today)}-$overdue',
      module: AppModule.life,
      level: InsightLevel.suggestion,
      title: '$overdue overdue task(s)',
      explanation: 'Reschedule or complete them to keep today\'s plan realistic.',
      route: '/life/tasks',
    ));
  }

  // CareerOS: salary goal connected to skills and applications.
  for (final g in s[EntityType.goal].where((g) => g['area'] == 'career' && g['targetAmountMinor'] != null && g['status'] != 'completed')) {
    final target = g.integer('targetAmountMinor');
    final apps = s[EntityType.jobApplication].where((a) => a.integer('expectedSalaryMinor') >= target && !const {'rejected', 'withdrawn'}.contains(a['stage'])).length;
    final gaps = (s[EntityType.skill].where((k) => k.integer('targetProficiency') > k.integer('proficiency')).toList()
          ..sort((a, b) => (b.integer('targetProficiency') - b.integer('proficiency')).compareTo(a.integer('targetProficiency') - a.integer('proficiency'))))
        .take(3)
        .map((k) => k.str('name'));
    out.add(LocalInsight(
      key: 'salary-goal-${g.id}',
      module: AppModule.career,
      title: 'Path to ${MoneyFmt.format(target, compact: true)}: ${g.str('title')}',
      explanation: '$apps active application(s) meet this target. ${gaps.isEmpty ? 'Set target levels on your skills to see gaps.' : 'Biggest skill gaps: ${gaps.join(', ')}.'}',
      route: '/career/skills',
    ));
  }

  // Shift-worker rules (energy, sleep drift, screen time, study, weight, food pace, interruptions, subscriptions).
  out.addAll(shiftWorkInsights(s, nowUtc));
  out.addAll(devInsights(s, nowUtc));
  out.addAll(fitnessInsights(s, nowUtc));
  out.addAll(personalInsights(s, nowUtc));

  const order = {InsightLevel.warning: 0, InsightLevel.suggestion: 1, InsightLevel.info: 2};
  out.sort((a, b) => order[a.level]!.compareTo(order[b.level]!));
  return out;
}
