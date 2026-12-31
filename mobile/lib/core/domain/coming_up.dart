import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'billing.dart';
import 'snapshot.dart';
import 'timeline.dart';

/// [title] and what happens on [date]; [route] opens the record or its list.
typedef DatedItem = ({DateTime date, String title, String what, EntityType type, String route});

/// Dates of the next [days] days from all modules, soonest first. What is already late is left to the recommendations.
List<DatedItem> comingUp(DataSnapshot s, DateTime today, {int days = 14}) {
  final until = DateTime(today.year, today.month, today.day + days);
  final loans = s.index(EntityType.loan);
  final goals = s.index(EntityType.goal);
  final projects = s.index(EntityType.project);
  final out = <DatedItem>[];
  void add(DateTime? date, String title, String what, EntityType type, String route) {
    if (date != null && !date.isBefore(today) && !date.isAfter(until)) out.add((date: date, title: title, what: what, type: type, route: route));
  }

  for (final e in upcomingLifeEvents(s, today, days: days)) {
    add(e.date, e.event.str('title'), (e.years ?? 0) > 0 ? '${e.years} year${e.years == 1 ? '' : 's'}' : e.event.str('kind').humanized, EntityType.lifeEvent, '/life/timeline');
  }
  for (final a in s[EntityType.infraAsset]) {
    if ((a['status'] ?? 'active') == 'active') add(a.date('renewalDate'), a.str('name'), a['kind'] == 'sslCertificate' ? 'Certificate expires' : a.flag('autoRenew') ? 'Renews by itself' : 'Renewal', EntityType.infraAsset, '/dev/infra/${a.id}');
  }
  for (final x in s[EntityType.subscription]) {
    if ((x['status'] ?? 'active') == 'active') add(x.date('nextRenewalDate'), x.str('name'), MoneyFmt.format(x.integer('amountMinor')), EntityType.subscription, '/finance/subscriptions');
  }
  for (final p in s[EntityType.loanPayment]) {
    if (p['status'] == 'due') add(p.date('dueDate'), loans[p['loanId']]?.str('name') ?? 'Loan', 'EMI ${MoneyFmt.format(p.integer('amountMinor'))}', EntityType.loanPayment, '/finance/loans');
  }
  for (final i in s[EntityType.invoice]) {
    // Paid is not a status; it follows from the payments.
    if (i['status'] == 'sent' && InvoiceView(i, s, today).isOpen) add(i.date('dueOn'), 'Invoice ${i.str('number')}', 'Payment expected', EntityType.invoice, '/dev/invoices/${i.id}');
  }
  for (final e in s[EntityType.exam]) {
    if ((e['status'] ?? 'preparing') == 'preparing') add(e.date('examDate'), e.str('name'), 'Exam', EntityType.exam, '/career/revision/exam/${e.id}');
  }
  for (final c in s[EntityType.certification]) {
    add(c.date('expiresOn'), c.str('name'), 'Certificate expires', EntityType.certification, '/career/certifications');
  }
  for (final g in s[EntityType.goal]) {
    if (const {'inProgress', 'notStarted'}.contains(g['status'])) add(g.date('targetDate'), g.str('title'), 'Goal date', EntityType.goal, '/life/goals/${g.id}');
  }
  for (final m in s[EntityType.goalMilestone]) {
    final goal = goals[m['goalId']];
    if (!m.flag('isCompleted') && goal != null) add(m.date('dueDate'), m.str('title'), 'Milestone of ${goal.str('title')}', EntityType.goalMilestone, '/life/goals/${goal.id}');
  }
  for (final p in s[EntityType.project]) {
    if (!const {'completed', 'archived'}.contains(p['status'])) add(p.date('targetDate'), p.str('name'), 'Project date', EntityType.project, '/dev/projects/${p.id}');
  }
  for (final m in s[EntityType.projectMilestone]) {
    final project = projects[m['projectId']];
    if (!m.flag('isCompleted') && project != null) add(m.date('dueDate'), m.str('title'), 'Milestone of ${project.str('name')}', EntityType.projectMilestone, '/dev/projects/${project.id}');
  }
  for (final d in s[EntityType.decisionEntry]) {
    if (d.strOrNull('actualOutcome') == null) add(d.date('reviewOn'), d.str('title'), 'Look back on this decision', EntityType.decisionEntry, '/life/decisions/${d.id}');
  }
  for (final h in s[EntityType.holiday]) {
    add(h.date('date'), h.str('name'), h.flag('isOptional') ? 'Optional holiday' : 'Holiday', EntityType.holiday, '/life/shifts');
  }
  return out..sort((a, b) => a.date == b.date ? a.title.compareTo(b.title) : a.date.compareTo(b.date));
}

/// "today", "tomorrow" or "in 5 days".
String inDays(DateTime date, DateTime today) => switch (DateTime.utc(date.year, date.month, date.day).difference(DateTime.utc(today.year, today.month, today.day)).inDays) { 0 => 'today', 1 => 'tomorrow', final n => 'in $n days' };
