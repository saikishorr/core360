import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';

String isoAt(DateTime d, [int hour = 9]) => AppTime.isoUtc(AppTime.toUtc(DateTime(d.year, d.month, d.day, hour)));

/// A small but complete set of records around today. Returns the ids the screens need.
Future<Map<String, String>> seedPersonal(LocalStore store) async {
  final today = AppTime.today();
  DateTime day(int offset) => DateTime(today.year, today.month, today.day + offset);
  String iso(int offset) => AppTime.isoDate(day(offset));
  Future<Json> save(EntityType t, Json r) => store.save(t, r);

  final goal = await save(EntityType.goal, {'title': 'Become a platform engineer', 'status': 'inProgress', 'horizon': 'longTerm', 'area': 'career', 'targetDate': iso(120)});
  final client = await save(EntityType.client, {'name': 'Example Traders'});
  final project = await save(EntityType.project, {'name': 'Order portal', 'status': 'active', 'priority': 'high', 'startDate': iso(-60), 'targetDate': iso(9), 'clientId': client.id, 'techStack': 'ASP.NET Core, PostgreSQL'});
  final server = await save(EntityType.infraAsset, {'name': 'Web server', 'kind': 'server', 'status': 'active', 'provider': 'Example Hosting', 'renewalDate': iso(20), 'projectId': project.id});
  for (var i = 0; i < 4; i++) {
    await save(EntityType.taskItem, {'title': 'Finished task $i', 'status': 'done', 'priority': i == 0 ? 'high' : 'medium', 'kind': 'task', 'dueAtUtc': isoAt(day(-i), 20), 'completedAtUtc': isoAt(day(-i), 18), 'projectId': i.isEven ? project.id : null});
  }
  final task = await save(EntityType.taskItem, {'title': 'Write the release notes', 'status': 'todo', 'priority': 'high', 'kind': 'task', 'dueAtUtc': isoAt(today, 20), 'projectId': project.id});
  await save(EntityType.taskItem, {'title': 'Overdue: renew insurance', 'status': 'todo', 'priority': 'urgent', 'kind': 'task', 'dueAtUtc': isoAt(day(-3))});
  await save(EntityType.calendarEvent, {'title': 'Dentist', 'startUtc': isoAt(today, 17), 'endUtc': isoAt(today, 18)});

  final habit = await save(EntityType.habit, {'name': 'Read', 'frequency': 'daily', 'targetCount': 1, 'startDate': iso(-40), 'isArchived': false});
  for (var i = 0; i < 20; i += 2) {
    await save(EntityType.habitLog, {'habitId': habit.id, 'date': iso(-i), 'count': 1});
  }
  for (var i = 0; i < 6; i++) {
    await save(EntityType.healthRecord, {'metric': 'sleep', 'value': 400 + i * 10, 'unit': 'min', 'date': iso(-i)});
  }

  final csharp = await save(EntityType.skill, {'name': 'C#', 'category': 'programmingLanguage', 'proficiency': 4, 'targetProficiency': 5, 'lastPracticedOn': iso(-5)});
  final k8s = await save(EntityType.skill, {'name': 'Kubernetes', 'category': 'devOps', 'proficiency': 1, 'targetProficiency': 4});
  final roadmap = await save(EntityType.learningRoadmap, {'title': 'Cloud platform', 'status': 'inProgress'});
  final topic = await save(EntityType.learningTopic, {
    'title': 'Kubernetes networking', 'area': 'networking', 'concept': 'Every pod gets its own address.', 'howItWorks': 'A **CNI plugin** configures the routes.', 'architecture': 'Service → Endpoints → Pod',
    'examples': '```yaml\nkind: Service\n```', 'exercises': '- [x] Expose a service\n- [ ] Write a network policy', 'notes': 'See [[Container basics]].', 'understoodOn': iso(-20), 'visualizedOn': iso(-18), 'implementedOn': iso(-3),
    'nextRevisionDate': iso(0), 'assessmentScore': 60, 'assessedOn': iso(-10), 'skillId': k8s.id, 'roadmapId': roadmap.id, 'projectId': project.id, 'sortOrder': 0,
  });
  await save(EntityType.learningTopic, {'title': 'Container images', 'area': 'networking', 'sortOrder': 1});
  for (final (offset, minutes) in [(-1, 45), (-3, 60), (-9, 30), (-16, 90)]) {
    await save(EntityType.studySession, {'startUtc': isoAt(day(offset), 20), 'durationMinutes': minutes, 'topicId': null, 'skillId': k8s.id, 'roadmapId': roadmap.id});
  }
  final learned = await save(EntityType.learningEntry, {
    'topic': 'Why requests need limits', 'learnedOn': iso(-1), 'details': 'A pod without a limit can take all memory. [[Container basics]]', 'whyItMatters': 'Keeps the node stable.', 'practicalUse': 'Set limits in the chart.',
    'selfAssessment': 3, 'nextRevisionDate': iso(0), 'learningTopicId': topic.id, 'skillId': k8s.id,
  });

  final basics = await save(EntityType.note, {'kind': 'knowledge', 'title': 'Container basics', 'content': '# Containers\n\nAn image has **layers**.\n\n```bash\ndocker build .\n```', 'category': 'DevOps', 'tags': 'docker, linux', 'isPinned': true, 'isFavorite': false, 'knowledgeType': 'concept'});
  final note = await save(EntityType.note, {'kind': 'note', 'title': 'Portal ideas', 'content': 'Uses [[Container basics]] for deployment.', 'tags': 'portal', 'isPinned': false, 'isFavorite': false, 'projectId': project.id});
  await save(EntityType.note, {'kind': 'note', 'title': 'Shopping list', 'content': 'Rice', 'isPinned': false, 'isFavorite': false});
  await save(EntityType.recordLink, {'fromType': 'Note', 'fromId': basics.id, 'toType': 'Skill', 'toId': k8s.id});
  final book = await save(EntityType.libraryItem, {'title': 'Designing Data-Intensive Applications', 'author': 'Martin Kleppmann', 'kind': 'book', 'status': 'inProgress', 'totalUnits': 600, 'currentUnit': 210, 'startedOn': iso(-30), 'skillId': csharp.id});
  await save(EntityType.libraryItem, {'title': 'How DNS works', 'kind': 'article', 'status': 'later', 'url': 'https://example.org/dns'});

  final decision = await save(EntityType.decisionEntry, {'title': 'Move the portal to containers', 'decidedOn': iso(-100), 'context': 'Deployments take an hour.', 'options': 'Keep the VM\nUse containers', 'choice': 'Use containers', 'reasoning': 'Repeatable builds.', 'expectedOutcome': 'Deployments in ten minutes.', 'confidence': 4, 'reviewOn': iso(-1), 'projectId': project.id, 'tags': 'devops'});
  await save(EntityType.lifeEvent, {'title': 'Passed the cloud exam', 'kind': 'achievement', 'eventDate': iso(-200), 'repeatsYearly': false});
  await save(EntityType.lifeEvent, {'title': 'Anniversary', 'kind': 'family', 'eventDate': AppTime.isoDate(DateTime(today.year - 3, day(12).month, day(12).day > 28 ? 28 : day(12).day)), 'repeatsYearly': true});

  final job = await save(EntityType.employment, {'companyName': 'Example Systems', 'role': 'Support engineer', 'employmentType': 'fullTime', 'startDate': iso(-700), 'isCurrent': true});
  await save(EntityType.salaryRecord, {'employmentId': job.id, 'kind': 'joining', 'effectiveDate': iso(-700), 'annualCtcMinor': 90000000, 'currency': 'INR'});
  await save(EntityType.workJournalEntry, {'employmentId': job.id, 'date': iso(-14), 'entryType': 'achievement', 'title': 'Cut the deployment time in half'});
  final company = await save(EntityType.company, {'name': 'Example Cloud'});
  final application = await save(EntityType.jobApplication, {'companyId': company.id, 'jobTitle': 'Platform engineer', 'stage': 'applied', 'appliedOn': iso(-6), 'sortOrder': 0, 'jobDescription': 'You have 3+ years of experience with C# and Kubernetes. Terraform and PostgreSQL are a plus.'});

  final diagram = await save(EntityType.architectureDiagram, {'title': 'Portal request flow', 'kind': 'requestLifecycle', 'diagramText': 'browser: Browser\napi: Portal API\ndb: PostgreSQL [database]\nbrowser -> api: HTTPS\napi -> db: SQL', 'notes': 'Drawn from the **deployed** version.', 'projectId': project.id, 'infraAssetId': server.id});
  final incident = await save(EntityType.serviceIncident, {'title': 'Portal down', 'severity': 'high', 'status': 'resolved', 'startedAtUtc': isoAt(day(-8), 10), 'resolvedAtUtc': isoAt(day(-8), 12), 'impact': 'No orders for two hours', 'timeline': '10:00 alert\n12:00 restored', 'rootCause': 'Disk full', 'resolution': 'Removed old logs', 'prevention': 'Alert at 80 %', 'projectId': project.id, 'infraAssetId': server.id});
  await save(EntityType.serviceIncident, {'title': 'Slow search', 'severity': 'low', 'status': 'investigating', 'startedAtUtc': isoAt(day(0), 6), 'projectId': project.id});
  await save(EntityType.clientInteraction, {'clientId': client.id, 'projectId': project.id, 'channel': 'call', 'occurredAtUtc': isoAt(day(-2), 15), 'summary': 'Reviewed the new report', 'agreed': 'Deliver on Friday', 'followUpOn': iso(0), 'followUpDone': false});
  await save(EntityType.devTimeEntry, {'projectId': project.id, 'startedAtUtc': isoAt(day(-1), 9), 'stoppedAtUtc': isoAt(day(-1), 11), 'state': 'stopped', 'accumulatedSeconds': 7200, 'description': 'Report page'});

  final food = await save(EntityType.financialCategory, {'name': 'Food', 'kind': 'expense'});
  final salary = await save(EntityType.financialCategory, {'name': 'Salary', 'kind': 'income'});
  final bank = await save(EntityType.financialAccount, {'name': 'Bank', 'accountType': 'bank', 'openingBalanceMinor': 5000000, 'openingDate': '2020-01-01', 'includeInNetWorth': true});
  for (final (offset, minor) in [(0, 45000), (-7, 60000), (-14, 52000), (-31, 48000), (-40, 47000)]) {
    await save(EntityType.transaction, {'accountId': bank.id, 'transactionType': 'expense', 'status': 'cleared', 'amountMinor': minor, 'categoryId': food.id, 'occurredAtUtc': isoAt(day(offset), 13), 'merchant': 'Corner Shop'});
  }
  await save(EntityType.transaction, {'accountId': bank.id, 'transactionType': 'income', 'status': 'cleared', 'amountMinor': 7500000, 'categoryId': salary.id, 'occurredAtUtc': isoAt(day(-31), 10), 'merchant': 'Example Systems'});

  final ids = {
    'goal': goal, 'client': client, 'project': project, 'server': server, 'task': task, 'csharp': csharp, 'k8s': k8s, 'topic': topic, 'learned': learned, 'basics': basics, 'note': note,
    'book': book, 'decision': decision, 'application': application, 'diagram': diagram, 'incident': incident,
  };
  return {for (final e in ids.entries) e.key: e.value.id};
}
