import '../entities/entity_types.dart';
import '../theme/tokens.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'insights.dart';
import 'learning.dart';
import 'snapshot.dart';
import 'timeline.dart';

/// Dates and open points of the personal records. Mirrors backend `Intelligence/PersonalInsightRules.cs`.
List<LocalInsight> personalInsights(DataSnapshot s, DateTime nowUtc) {
  final today = AppTime.dateOnly(AppTime.local(nowUtc));
  final clients = s.index(EntityType.client);
  final loans = s.index(EntityType.loan);
  final emiUntil = DateTime(today.year, today.month, today.day + 3);
  bool reached(DateTime? d) => d != null && !d.isAfter(today);
  final revise = Learning.dueForRevision(s, today);
  return [
    for (final i in s[EntityType.serviceIncident])
      if (i['status'] != 'resolved')
        LocalInsight(
          key: 'incident-${i.id}',
          module: AppModule.dev,
          level: const {'high', 'critical'}.contains(i['severity']) ? InsightLevel.warning : InsightLevel.suggestion,
          title: 'Open incident: ${i.str('title')}',
          explanation: 'Open since ${DateFmt.date(AppTime.local(i.utc('startedAtUtc') ?? nowUtc))}. Write down the cause and the fix when it is resolved.',
          route: '/dev/incidents/${i.id}',
        ),
    for (final p in s[EntityType.loanPayment])
      if (p['status'] == 'due' && p.date('dueDate') != null && !p.date('dueDate')!.isAfter(emiUntil))
        () {
          final due = p.date('dueDate')!, late = due.isBefore(today), name = loans[p['loanId']]?.str('name') ?? 'loan';
          return LocalInsight(
            key: 'emi-${p.id}',
            module: AppModule.finance,
            level: late ? InsightLevel.warning : InsightLevel.suggestion,
            title: late ? 'EMI not marked as paid: $name' : 'EMI due: $name',
            explanation: '${MoneyFmt.format(p.integer('amountMinor'))} on ${DateFmt.date(due)}. Mark it as paid once the bank has booked it.',
            route: '/finance/loans',
          );
        }(),
    for (final i in s[EntityType.clientInteraction])
      if (!i.flag('followUpDone') && reached(i.date('followUpOn')))
        LocalInsight(
          key: 'followup-${i.id}-${i['followUpOn']}',
          module: AppModule.dev,
          level: i.date('followUpOn')!.isBefore(today) ? InsightLevel.warning : InsightLevel.suggestion,
          title: 'Follow up with ${clients[i['clientId']]?.str('name') ?? 'your client'}',
          explanation: 'Planned for ${DateFmt.date(i.date('followUpOn')!)} after: ${i.str('summary')}',
          route: '/dev/clients/${i['clientId']}',
        ),
    for (final a in s[EntityType.jobApplication])
      if (a.utc('followUpAtUtc') != null && !const {'accepted', 'rejected', 'withdrawn'}.contains(a['stage']) && reached(AppTime.dateOnly(AppTime.local(a.utc('followUpAtUtc')!))))
        LocalInsight(
          key: 'application-${a.id}-${a['followUpAtUtc']}',
          module: AppModule.career,
          level: InsightLevel.suggestion,
          title: 'Follow up on your application: ${a.str('jobTitle')}',
          explanation: 'You planned to follow up on ${DateFmt.date(AppTime.local(a.utc('followUpAtUtc')!))}.',
          route: '/career/applications/${a.id}',
        ),
    for (final d in s[EntityType.decisionEntry])
      if (d.str('actualOutcome').trim().isEmpty && reached(d.date('reviewOn')))
        LocalInsight(
          key: 'decision-${d.id}-${d['reviewOn']}',
          module: AppModule.life,
          level: InsightLevel.suggestion,
          title: 'Look back on: ${d.str('title')}',
          explanation: 'You planned to review this decision on ${DateFmt.date(d.date('reviewOn')!)}.${d.str('expectedOutcome').trim().isEmpty ? '' : ' You expected: ${d.str('expectedOutcome')}'}',
          route: '/life/decisions/${d.id}',
        ),
    if (revise.isNotEmpty)
      LocalInsight(
        key: 'revise-${AppTime.isoDate(today)}-${revise.length}',
        module: AppModule.career,
        level: InsightLevel.suggestion,
        title: revise.length == 1 ? 'Time to revise: ${revise.first.$2.strOrNull('title') ?? revise.first.$2.str('topic')}' : '${revise.length} topics are due for revision',
        explanation: 'Recalling a topic just before you forget it keeps it. Explain it from memory first, then check your notes.',
        route: '/knowledge',
      ),
    for (final e in upcomingLifeEvents(s, today, days: 7))
      LocalInsight(
        key: 'event-${e.event.id}-${AppTime.isoDate(e.date)}',
        module: AppModule.life,
        title: '${e.event.str('title')} on ${DateFmt.date(e.date)}',
        explanation: (e.years ?? 0) > 0 ? '${e.years} year(s) since ${DateFmt.date(e.event.date('eventDate')!)}.' : 'From your life timeline.',
        route: '/life/timeline',
      ),
  ];
}
