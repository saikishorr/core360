import '../db/local_store.dart';
import '../domain/analytics.dart';
import '../domain/calculators.dart';
import '../domain/infra.dart';
import '../domain/insights.dart';
import '../domain/learning.dart';
import '../domain/personal_finance.dart';
import '../domain/safe_to_spend.dart';
import '../domain/shiftsync.dart';
import '../domain/snapshot.dart';
import '../domain/timeline.dart';
import '../entities/entity_types.dart';
import '../theme/tokens.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';

/// An answer computed on the device from the user's own records.
final class LocalAnswer {
  const LocalAnswer(this.text, {this.links = const [], this.actions = const [], this.understood = true});

  /// Markdown.
  final String text;

  /// (label, route) of the screens the answer came from.
  final List<(String, String)> links;

  /// Records the user may add after confirming.
  final List<SuggestedAction> actions;

  /// False when no known question matched and only a text search was done.
  final bool understood;
}

const suggestedQuestions = [
  'What should I focus on today?',
  'How much can I safely spend until payday?',
  'What did I accomplish this week?',
  'Which projects need attention?',
  'Plan my day around tomorrow\'s shift',
  'Explain my spending patterns',
  'Which skills should I improve next?',
];

/// Answers questions without any network or model: it recognises a fixed set of questions, computes the figures and says
/// where they come from. Anything else becomes a search over the records.
abstract final class LocalAssistant {
  static LocalAnswer answer(String question, DataSnapshot s, DateTime nowUtc) {
    final q = question.trim().toLowerCase();
    final now = AppTime.local(nowUtc);
    final today = AppTime.dateOnly(now);
    bool has(String pattern) => RegExp(pattern).hasMatch(q);

    final create = RegExp(r'^(?:please\s+)?(?:(?:add|create)\s+(?:a\s+|new\s+)*(?:task|todo|to-do)|remind me)\s*(?:to|:|for|about)?\s+(.+)$', caseSensitive: false).firstMatch(question.trim());
    if (create != null) return _createTask(create[1]!, today);
    if (has(r'\bbriefing\b|\bbrief me\b|morning summary')) return briefing(s, nowUtc);
    if (has(r'\bplan (my|the|our) (day|tomorrow)|plan .*\b(shift|today|tomorrow)\b')) return _planDay(s, nowUtc, has('tomorrow') ? DateTime(today.year, today.month, today.day + 1) : today);
    if (has(r'safe(ly)? (to )?spend|can i (safely )?spend|until payday|before payday')) return _safeToSpend(s, today);
    if (has(r'net ?worth')) return _netWorth(s, today);
    if (has(r'time .*(learn|study)|(learn|study)\w* .*(time|hours|long)|how (much|long) .*(learn|study)')) return _learningTime(q, s, today);
    if (has(r'(skill|learn|study).*(next|improve|focus|gap|priorit)|(improve|gap).*skill')) return _skills(s, today);
    if (has(r'project.*(attention|risk|behind|stuck|status)|which project')) return _projects(s, nowUtc);
    if (has(r'spending|spend on|expenses|where .*money')) return _spending(s, nowUtc);
    if (has(r'accomplish|achieve|get done|got done|did i (do|finish|complete)|summary|review|how was')) return _accomplished(q, s, today);
    if (has(r'\bgoals?\b')) return _goals(s, today);
    if (has(r'focus|priorit|what should i do|what now|most important|next task')) return _focus(s, nowUtc);
    return _search(question, s);
  }

  static String _bullets(Iterable<String> lines) => lines.map((l) => '- $l').join('\n');

  static LocalAnswer _createTask(String raw, DateTime today) {
    var title = raw.trim().replaceFirst(RegExp(r'[.!]+$'), '');
    DateTime? due;
    final when = RegExp(r'\s*\b(?:(?:on|by|for|next)\s+)?(today|tomorrow|monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b', caseSensitive: false).firstMatch(title);
    if (when != null) {
      final word = when[1]!.toLowerCase();
      const week = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];
      final add = switch (word) { 'today' => 0, 'tomorrow' => 1, _ => (week.indexOf(word) + 1 - today.weekday + 6) % 7 + 1 };
      due = DateTime(today.year, today.month, today.day + add, 18);
      final rest = (title.substring(0, when.start) + title.substring(when.end)).trim();
      if (rest.isNotEmpty) title = rest;
    }
    title = title[0].toUpperCase() + title.substring(1);
    return LocalAnswer('I can add this task${due == null ? '' : ' for ${DateFmt.day(due)}'}. Nothing is saved until you confirm.', actions: [
      SuggestedAction('Add task "$title"', EntityType.taskItem, {'title': title, 'status': 'todo', 'priority': 'medium', 'kind': 'task', 'sortOrder': 0, if (due != null) 'dueAtUtc': AppTime.isoUtc(AppTime.toUtc(due))}),
    ]);
  }

  /// Open tasks by urgency: overdue first, then due today, then priority.
  static List<(Json, String)> focusTasks(DataSnapshot s, DateTime nowUtc) {
    final today = AppTime.dateOnly(AppTime.local(nowUtc));
    final rows = <(int, Json, String)>[];
    for (final t in s[EntityType.taskItem]) {
      if (!TaskCalc.isOpen(t) || t['status'] == 'blocked') continue;
      final due = t.utc('dueAtUtc');
      final day = due == null ? null : AppTime.dateOnly(AppTime.local(due));
      final rank = TaskCalc.priorityRank(t);
      if (due != null && due.isBefore(nowUtc)) {
        rows.add((100 + rank, t, 'overdue since ${DateFmt.shortDate(day!)}'));
      } else if (day != null && !day.isAfter(today)) {
        rows.add((50 + rank, t, 'due today ${DateFmt.time(AppTime.local(due!))}'));
      } else if (t['status'] == 'inProgress') {
        rows.add((20 + rank, t, 'in progress'));
      } else if (rank >= 3) {
        rows.add((10 + rank, t, '${t.str('priority')} priority'));
      }
    }
    rows.sort((a, b) => a.$1 != b.$1 ? b.$1.compareTo(a.$1) : TaskCalc.compare(a.$2, b.$2));
    return [for (final r in rows) (r.$2, r.$3)];
  }

  static Json? _shiftOn(DataSnapshot s, DateTime day) =>
      s[EntityType.workShift].where((x) => x.date('shiftDate') == day && const {'scheduled', 'worked'}.contains(x['status']) && x.utc('startUtc') != null && x.utc('endUtc') != null).firstOrNull;

  static String _shiftText(Json x) => '${x.str('shiftType').humanized} shift ${DateFmt.time(AppTime.local(x.utc('startUtc')!))}–${DateFmt.time(AppTime.local(x.utc('endUtc')!))}';

  static LocalAnswer _focus(DataSnapshot s, DateTime nowUtc) {
    final today = AppTime.dateOnly(AppTime.local(nowUtc));
    final tasks = focusTasks(s, nowUtc);
    final due = Learning.dueForRevision(s, today);
    final shift = _shiftOn(s, today);
    if (tasks.isEmpty && due.isEmpty) {
      return LocalAnswer('Nothing is overdue, due today or marked high priority.${shift == null ? '' : ' You have a ${_shiftText(shift)}.'}', links: const [('Tasks', '/life/tasks')]);
    }
    return LocalAnswer(
      [
        if (shift != null) 'Today: ${_shiftText(shift)}.\n',
        if (tasks.isNotEmpty) '**Start with**\n${_bullets(tasks.take(3).map((t) => '${t.$1.str('title')} – ${t.$2}'))}',
        if (tasks.length > 3) '\n${tasks.length - 3} more need attention after that.',
        if (due.isNotEmpty) '\n**Revise**\n${_bullets(due.take(3).map((r) => r.$2.strOrNull('title') ?? r.$2.str('topic')))}',
        '\nOrder: overdue, due today, in progress, then high priority. Blocked tasks are left out.',
      ].join('\n'),
      links: const [('Tasks', '/life/tasks'), ('Planner', '/life/planner')],
    );
  }

  /// Today at a glance. Sections without data are left out.
  static LocalAnswer briefing(DataSnapshot s, DateTime nowUtc) {
    final today = AppTime.dateOnly(AppTime.local(nowUtc));
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    final shift = _shiftOn(s, today) ?? _shiftOn(s, tomorrow);
    final events = s[EntityType.calendarEvent].where((e) {
      final at = e.utc('startUtc');
      return e['routineItemId'] == null && e['description'] != 'ShiftSync plan' && at != null && AppTime.dateOnly(AppTime.local(at)) == today;
    }).toList()
      ..sort((a, b) => a.str('startUtc').compareTo(b.str('startUtc')));
    final spend = SafeToSpend.of(s, today);
    final soon = DateTime(today.year, today.month, today.day + 3);
    final renewals = upcomingRenewals(s[EntityType.infraAsset], today);
    final decisions = s[EntityType.decisionEntry].where((d) => d.strOrNull('actualOutcome') == null && d.date('reviewOn') != null && !d.date('reviewOn')!.isAfter(today)).toList();
    final tasks = focusTasks(s, nowUtc);
    final revise = Learning.dueForRevision(s, today);
    final life = upcomingLifeEvents(s, today, days: 7);
    final incidents = s[EntityType.serviceIncident].where((i) => i['status'] != 'resolved').toList();
    final clients = s.index(EntityType.client);
    final followUps = [
      for (final i in s[EntityType.clientInteraction])
        if (!i.flag('followUpDone') && i.date('followUpOn') != null && !i.date('followUpOn')!.isAfter(today)) clients[i['clientId']]?.str('name') ?? 'a client',
      for (final a in s[EntityType.jobApplication])
        if (!const {'accepted', 'rejected', 'withdrawn'}.contains(a['stage']) && a.utc('followUpAtUtc') != null && AppTime.local(a.utc('followUpAtUtc')!).isBefore(tomorrow)) a.str('jobTitle'),
    ];
    final lines = [
      if (incidents.isNotEmpty) '**Open incidents:** ${incidents.map((i) => i.str('title')).join(', ')}',
      if (shift != null) '**${shift.date('shiftDate') == today ? 'Today' : 'Tomorrow'}:** ${_shiftText(shift)}',
      if (events.isNotEmpty) '**Events:** ${events.take(4).map((e) => '${e.flag('allDay') ? 'all day' : DateFmt.time(AppTime.local(e.utc('startUtc')!))} ${e.str('title')}').join(', ')}',
      if (tasks.isNotEmpty) '**Focus:** ${tasks.take(3).map((t) => '${t.$1.str('title')} (${t.$2})').join(', ')}',
      if (spend != null) '**Money:** ${spend.safeTodayMinor < 0 ? 'over today\'s limit by ${MoneyFmt.format(-spend.safeTodayMinor)}' : 'safe to spend today ${MoneyFmt.format(spend.safeTodayMinor)}'}, payday in ${spend.daysLeft} days',
      if (spend != null && spend.upcoming.any((i) => i.kind != 'income' && i.kind != 'savings' && !i.date.isBefore(today) && !i.date.isAfter(soon)))
        '**Due soon:** ${spend.upcoming.where((i) => i.kind != 'income' && i.kind != 'savings' && !i.date.isBefore(today) && !i.date.isAfter(soon)).map((i) => '${i.name} ${MoneyFmt.format(i.amountMinor)} on ${DateFmt.shortDate(i.date)}').join(', ')}',
      if (renewals.isNotEmpty) '**Renewals:** ${renewals.take(3).map((r) => '${r.$1.str('name')} ${r.$2 < 0 ? 'overdue' : 'in ${r.$2} days'}').join(', ')}',
      if (followUps.isNotEmpty) '**Follow up:** ${followUps.join(', ')}',
      if (revise.isNotEmpty) '**Revise:** ${revise.take(3).map((r) => r.$2.strOrNull('title') ?? r.$2.str('topic')).join(', ')}',
      if (decisions.isNotEmpty) '**Decisions to review:** ${decisions.map((d) => d.str('title')).join(', ')}',
      if (life.isNotEmpty) '**Coming up:** ${life.map((e) => '${e.event.str('title')} on ${DateFmt.shortDate(e.date)}').join(', ')}',
    ];
    return LocalAnswer(lines.isEmpty ? 'Nothing is planned or due today.' : lines.map((l) => '- $l').join('\n'), links: const [('Planner', '/life/planner')]);
  }

  static LocalAnswer _safeToSpend(DataSnapshot s, DateTime today) {
    final r = SafeToSpend.of(s, today);
    if (r == null) return const LocalAnswer('Set your payday in the planning profile first. Without it there is no pay cycle to calculate.', links: [('Safe to spend', '/finance/safe-to-spend')]);
    if (r.incomeMinor + r.upcomingIncomeMinor == 0) {
      return LocalAnswer('No income is recorded for the pay cycle that started on ${DateFmt.date(r.cycleStart)}, so there is no reliable figure. Record your salary first.', links: const [('Safe to spend', '/finance/safe-to-spend')]);
    }
    return LocalAnswer(
      '${r.availableMinor < 0 ? 'You are over by **${MoneyFmt.format(-r.availableMinor)}** for this pay cycle.' : 'You can spend **${MoneyFmt.format(r.availableMinor - r.spentTodayMinor)}** until payday on ${DateFmt.date(r.nextPayday)}, or about **${MoneyFmt.format(r.dailyAllowanceMinor)}** a day.'}\n\n'
      '- Income this cycle: ${MoneyFmt.format(r.incomeMinor + r.upcomingIncomeMinor)}\n- Already spent: ${MoneyFmt.format(r.spentMinor)}\n- Reserved for bills, EMIs, SIPs and goals: ${MoneyFmt.format(r.committedMinor)}\n\n'
      'Only what is recorded in the app is counted.',
      links: const [('Safe to spend', '/finance/safe-to-spend')],
    );
  }

  static LocalAnswer _netWorth(DataSnapshot s, DateTime today) {
    final n = FinanceView.netWorth(s, today);
    return LocalAnswer(
      'Your recorded net worth is **${MoneyFmt.format(n.total)}**.\n\n${_bullets([
            'Accounts: ${MoneyFmt.format(n.accounts)}',
            if (n.investments != 0) 'Investments: ${MoneyFmt.format(n.investments)}',
            if (n.portfolio != 0) 'Invest360 at the last recorded prices: ${MoneyFmt.format(n.portfolio)}',
            if (n.assets != 0) 'Other assets (your estimates): ${MoneyFmt.format(n.assets)}',
            if (n.receivables != 0) 'Money lent: ${MoneyFmt.format(n.receivables)}',
            if (n.liabilities != 0) 'Loans and other liabilities: −${MoneyFmt.format(n.liabilities)}',
          ])}',
      links: const [('Money health', '/finance/health')],
    );
  }

  static (PeriodKind, DateTime, String) _period(String q, DateTime today, {PeriodKind fallback = PeriodKind.week}) {
    final last = q.contains('last ') || q.contains('previous');
    final kind = q.contains('yesterday') || q.contains('today')
        ? PeriodKind.day
        : PeriodKind.values.where((k) => k != PeriodKind.day && q.contains(k.name)).firstOrNull ?? fallback;
    final from = kind.range(today).$1;
    final start = last || q.contains('yesterday') ? kind.back(from, 1).$1 : from;
    return (kind, start, kind == PeriodKind.day ? (start == today ? 'today' : 'yesterday') : '${last ? 'last' : 'this'} ${kind.name}');
  }

  static LocalAnswer _accomplished(String q, DataSnapshot s, DateTime today) {
    final (kind, from, name) = _period(q, today);
    final (_, until) = kind.range(from);
    // Money and shift hours belong to a summary, but they are not accomplishments.
    final all = RegExp('summary|review|how was').hasMatch(q);
    final values = Analytics.compare(s, kind, from, today, metrics: Metric.values.where((m) => all || (m.better == 1 && m.module != AppModule.finance))).where((v) => v.value != null && v.value != 0).toList();
    if (values.isEmpty) return LocalAnswer('Nothing is recorded for $name.', links: const [('Reports', '/reports')]);
    final done = s[EntityType.taskItem].where((t) {
      final at = t.utc('completedAtUtc');
      return t['status'] == 'done' && at != null && !AppTime.dateOnly(AppTime.local(at)).isBefore(from) && AppTime.dateOnly(AppTime.local(at)).isBefore(until);
    }).toList()
      ..sort((a, b) => TaskCalc.priorityRank(b).compareTo(TaskCalc.priorityRank(a)));
    return LocalAnswer(
      '**${name[0].toUpperCase()}${name.substring(1)}**\n${_bullets(values.map((v) => '${v.metric.label}: ${v.metric.format(v.value!)}${v.previous == null ? '' : ' (before: ${v.metric.format(v.previous!)})'}'))}'
      '${done.isEmpty ? '' : '\n\n**Completed**\n${_bullets(done.take(6).map((t) => t.str('title')))}${done.length > 6 ? '\n- and ${done.length - 6} more' : ''}'}',
      links: const [('Analytics', '/analytics')],
    );
  }

  static LocalAnswer _learningTime(String q, DataSnapshot s, DateTime today) {
    final term = RegExp(r'\b(?:learn(?:ing)?|study(?:ing)?|on|about)\s+(?!time\b)([a-z0-9#+./ -]+?)(?:\s+(?:this|last|previous|today|yesterday|so far|in total)\b.*)?\??$').firstMatch(q)?[1]?.trim() ?? '';
    final bounded = RegExp(r'\b(week|month|quarter|year|today|yesterday)\b').hasMatch(q);
    final subject = RegExp(r'^(this|last|previous)?\s*(week|month|quarter|year)$').hasMatch(term) ? '' : term;
    final (kind, from, name) = _period(q, today);
    final minutes = bounded ? Learning.minutesOn(s, subject, from: from, until: kind.range(from).$2) : Learning.minutesOn(s, subject);
    final what = subject.isEmpty ? 'learning' : 'learning **$subject**';
    if (minutes == 0) {
      return LocalAnswer('No study session about ${subject.isEmpty ? 'anything' : '**$subject**'} is recorded${bounded ? ' $name' : ''}. Sessions count when their skill, roadmap, topic or notes contain the word.', links: const [('Learning', '/learning')]);
    }
    return LocalAnswer('You spent **${DateFmt.duration(minutes)}** $what${bounded ? ' $name' : ' in total'}, from your recorded study sessions.', links: const [('Learning', '/learning')]);
  }

  static LocalAnswer _skills(DataSnapshot s, DateTime today) {
    final rows = SkillMatrix.rows(s, today).where((r) => r.reasons.isNotEmpty).toList();
    if (rows.isEmpty) return LocalAnswer(s[EntityType.skill].isEmpty ? 'Add your skills with a current and a target level first.' : 'No skill is below its target.', links: const [('Skill matrix', '/career/skill-matrix')]);
    return LocalAnswer(
      '**Next to improve**\n${_bullets(rows.take(3).map((r) => '${r.skill.str('name')} (level ${r.skill.integer('proficiency')} of ${r.skill.integer('targetProficiency')}): ${r.reasons.join(', ')}'))}\n\nOrder: distance to your target level, demand in your open applications, then time since the last practice.',
      links: const [('Skill matrix', '/career/skill-matrix')],
    );
  }

  static LocalAnswer _projects(DataSnapshot s, DateTime nowUtc) {
    final today = AppTime.dateOnly(AppTime.local(nowUtc));
    final rows = <(int, Json, List<String>)>[];
    for (final p in s[EntityType.project].where((p) => const {'active', 'planning'}.contains(p['status']))) {
      final target = p.date('targetDate');
      final open = s[EntityType.taskItem].where((t) => t['projectId'] == p.id && TaskCalc.isOpen(t)).toList();
      final overdue = open.where((t) => t.utc('dueAtUtc')?.isBefore(nowUtc) ?? false).length;
      final blocked = open.where((t) => t['status'] == 'blocked').length;
      final bugs = s[EntityType.devIssue].where((i) => i['projectId'] == p.id && const {'critical', 'high'}.contains(i['severity']) && !const {'resolved', 'verified', 'closed'}.contains(i['status'])).length;
      final incidents = s[EntityType.serviceIncident].where((i) => i['projectId'] == p.id && i['status'] != 'resolved').length;
      final late = target != null && target.isBefore(today);
      final near = target != null && !late && !target.isAfter(DateTime(today.year, today.month, today.day + 14)) && open.isNotEmpty;
      final reasons = [
        if (incidents > 0) '$incidents open incident${incidents == 1 ? '' : 's'}',
        if (late) 'target date ${DateFmt.date(target)} has passed',
        if (near) 'due ${DateFmt.date(target)} with ${open.length} open task${open.length == 1 ? '' : 's'}',
        if (bugs > 0) '$bugs serious bug${bugs == 1 ? '' : 's'}',
        if (overdue > 0) '$overdue overdue task${overdue == 1 ? '' : 's'}',
        if (blocked > 0) '$blocked blocked',
      ];
      if (reasons.isNotEmpty) rows.add((incidents * 100 + (late ? 50 : 0) + bugs * 20 + (near ? 10 : 0) + overdue * 5 + blocked, p, reasons));
    }
    rows.sort((a, b) => b.$1.compareTo(a.$1));
    return LocalAnswer(
      rows.isEmpty ? 'No active project has an open incident, a missed date, a serious bug or an overdue task.' : '**Need attention**\n${_bullets(rows.take(5).map((r) => '${r.$2.str('name')}: ${r.$3.join(', ')}'))}',
      links: [for (final r in rows.take(3)) (r.$2.str('name'), '/dev/projects/${r.$2.id}'), if (rows.isEmpty) ('Projects', '/dev/projects')],
    );
  }

  static LocalAnswer _spending(DataSnapshot s, DateTime nowUtc) {
    final today = AppTime.dateOnly(AppTime.local(nowUtc));
    final month = DateTime(today.year, today.month);
    final (pf, pu) = Analytics.comparable(PeriodKind.month, month, today);
    Map<String?, int> by(DateTime from, DateTime until) {
      final out = <String?, int>{};
      for (final t in s[EntityType.transaction]) {
        final at = t.utc('occurredAtUtc');
        if (t['transactionType'] != 'expense' || t['status'] == 'expected' || at == null) continue;
        final d = AppTime.dateOnly(AppTime.local(at));
        if (!d.isBefore(from) && d.isBefore(until)) out.update(t['categoryId'] as String?, (v) => v + t.integer('amountMinor'), ifAbsent: () => t.integer('amountMinor'));
      }
      return out;
    }

    final now = by(month, DateTime(today.year, today.month + 1));
    final before = by(pf, pu);
    if (now.isEmpty) return const LocalAnswer('No spending is recorded this month.', links: [('Transactions', '/finance/transactions')]);
    final names = {for (final c in s[EntityType.financialCategory]) c.id: c.str('name')};
    int sum(Map<String?, int> m) => m.values.fold(0, (a, b) => a + b);
    final total = sum(now);
    final top = now.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final odd = FinanceView.anomalies(s, nowUtc);
    return LocalAnswer(
      'You spent **${MoneyFmt.format(total)}** this month${before.isEmpty ? '' : ', against ${MoneyFmt.format(sum(before))} in the same days of last month'}.\n\n'
      '**Largest categories**\n${_bullets(top.take(5).map((e) => '${names[e.key] ?? 'Uncategorised'}: ${MoneyFmt.format(e.value)} (${(e.value * 100 / total).round()}%)${before[e.key] == null ? '' : ', before ${MoneyFmt.format(before[e.key]!)}'}'))}'
      '${odd.isEmpty ? '' : '\n\n**Unusually high in the last 30 days**\n${_bullets(odd.take(3).map((a) => '${a.transaction.strOrNull('merchant') ?? a.category}: ${MoneyFmt.format(a.transaction.integer('amountMinor'))}, usually about ${MoneyFmt.format(a.usualMinor)} for ${a.category}'))}'}',
      links: const [('Money health', '/finance/health')],
    );
  }

  static LocalAnswer _goals(DataSnapshot s, DateTime today) {
    final open = s[EntityType.goal].where((g) => const {'inProgress', 'notStarted'}.contains(g['status'])).toList()..sort((a, b) => (a.strOrNull('targetDate') ?? '9').compareTo(b.strOrNull('targetDate') ?? '9'));
    if (open.isEmpty) return const LocalAnswer('You have no open goals.', links: [('Goals', '/life/goals')]);
    return LocalAnswer(
      _bullets(open.take(8).map((g) {
        final m = s[EntityType.goalMilestone].where((m) => m['goalId'] == g.id).toList();
        final date = g.date('targetDate');
        return [
          g.str('title'),
          if (m.isNotEmpty) '${m.where((x) => x['isCompleted'] == true || x['completedAtUtc'] != null).length} of ${m.length} milestones',
          if (date != null) date.isBefore(today) ? 'target ${DateFmt.date(date)} has passed' : 'target ${DateFmt.date(date)}',
        ].join(' – ');
      })),
      links: const [('Goals', '/life/goals')],
    );
  }

  static LocalAnswer _planDay(DataSnapshot s, DateTime nowUtc, DateTime day) {
    final today = AppTime.dateOnly(AppTime.local(nowUtc));
    final from = day == today ? nowUtc : AppTime.startOfDayUtc(day);
    final p = proposeShiftDay(s[EntityType.workShift], s[EntityType.calendarEvent], s[EntityType.taskItem], from);
    final shift = _shiftOn(s, day);
    final titles = {for (final t in s[EntityType.taskItem]) t.id: t.str('title')};
    final blocks = p.plan.blocks.where((b) => b.endUtc.isAfter(from)).toList();
    if (blocks.isEmpty) {
      return LocalAnswer('There is no shift, event or estimated task for ${DateFmt.day(day)}. Give tasks an estimated duration so they can be placed.', links: const [('Planner', '/life/planner')]);
    }
    String clock(DateTime utc) => DateFmt.time(AppTime.local(utc));
    return LocalAnswer(
      [
        '**${DateFmt.day(day)}**${shift == null ? ' – no shift' : ' – ${_shiftText(shift)}'}',
        _bullets(blocks.map((b) => '${clock(b.startUtc)}–${clock(b.endUtc)} ${b.title}${p.taskIds.contains(b.id) ? ' (suggested)' : ''}')),
        if (p.plan.conflicts.isNotEmpty) '\n**Conflicts**\n${_bullets(p.plan.conflicts)}',
        if (p.plan.unscheduled.isNotEmpty) '\n**No room for**\n${_bullets(p.plan.unscheduled.map((id) => titles[id] ?? id))}',
        if (!p.hasSleep) '\nNo sleep block is planned for this day.',
        '\nThis is a suggestion. Your events and shifts stay where they are; use the planner to apply it.',
      ].join('\n'),
      links: const [('Planner', '/life/planner')],
    );
  }

  static const _stop = {'what', 'when', 'where', 'which', 'show', 'find', 'search', 'about', 'have', 'with', 'from', 'that', 'this', 'the', 'and', 'for', 'did', 'does', 'how', 'all', 'any', 'are', 'was', 'were', 'you', 'my', 'me', 'tell', 'list', 'give', 'open'};

  /// Records containing every word of the question that is not a filler word.
  static LocalAnswer _search(String question, DataSnapshot s) {
    final words = question.toLowerCase().split(RegExp(r'[^a-z0-9#+.]+')).where((w) => w.length > 1 && !_stop.contains(w)).toSet();
    final hits = <(EntityType, Json)>[];
    if (words.isNotEmpty) {
      for (final type in EntityType.values) {
        for (final r in s[type]) {
          final text = type.searchFields.map((f) => r[f]).whereType<String>().join(' ').toLowerCase();
          if (text.isNotEmpty && words.every(text.contains)) hits.add((type, r));
        }
      }
    }
    hits.sort((a, b) => b.$2.str('updatedAtUtc').compareTo(a.$2.str('updatedAtUtc')));
    return LocalAnswer(
      hits.isEmpty
          ? 'I did not find a record about that, and it is not one of the questions I can calculate on this device.'
          : 'I found ${hits.length} record${hits.length == 1 ? '' : 's'}:\n\n${_bullets(hits.take(8).map((h) => '${h.$1.label}: ${h.$1.searchFields.map((f) => h.$2[f]).whereType<String>().where((x) => x.isNotEmpty).firstOrNull?.split('\n').first ?? ''}'))}',
      links: hits.isEmpty ? const [] : const [('Search', '/search')],
      understood: false,
    );
  }
}
