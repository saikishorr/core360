import '../theme/tokens.dart';

/// Mirror of the server's EntityRegistry. The [name] is the sync entity type.
/// [sortField] feeds an indexed sort column; [searchFields] feed the local full-text column.
enum EntityType {
  document('Document', AppModule.platform, 'Document', ['title', 'fileName', 'tags', 'notes'], 'updatedAtUtc'),
  notification('Notification', AppModule.platform, 'Notification', ['title', 'body'], 'scheduledAtUtc'),
  insight('Insight', AppModule.platform, 'Insight', ['title', 'explanation'], 'createdAtUtc'),
  signalDay('SignalDay', AppModule.platform, 'Signal day', [], 'date'),

  planningProfile('PlanningProfile', AppModule.life, 'Planning profile', ['notes', 'fitnessGoal'], 'updatedAtUtc'),
  goal('Goal', AppModule.life, 'Goal', ['title', 'description'], 'targetDate'),
  goalMilestone('GoalMilestone', AppModule.life, 'Milestone', ['title'], 'dueDate'),
  commitment('Commitment', AppModule.life, 'Commitment', ['name', 'notes'], 'sortOrder'),
  shiftTemplate('ShiftTemplate', AppModule.life, 'Shift template', ['name'], 'startTime'),
  workShift('WorkShift', AppModule.life, 'Shift', ['notes'], 'startUtc'),
  routineTemplate('RoutineTemplate', AppModule.life, 'Routine', ['name', 'notes'], 'name'),
  routineItem('RoutineItem', AppModule.life, 'Routine item', ['title'], 'sortOrder'),
  routineLog('RoutineLog', AppModule.life, 'Routine log', ['title', 'notes'], 'date'),
  dayCloseOut('DayCloseOut', AppModule.life, 'Close-out', ['notes'], 'date'),
  leaveRecord('LeaveRecord', AppModule.life, 'Leave', ['reason'], 'startDate'),
  holiday('Holiday', AppModule.life, 'Holiday', ['name'], 'date'),
  // Habit: autoCompleteSource is null/workout, autoCompleteMinMinutes defaults to 10.
  // HabitLog: autoWorkoutSources is a JSON source map; null denotes manual ownership.
  habit('Habit', AppModule.life, 'Habit', ['name', 'description'], 'name'),
  habitLog('HabitLog', AppModule.life, 'Habit log', ['note'], 'date'),
  healthRecord('HealthRecord', AppModule.life, 'Health record', ['notes'], 'date'),
  energyCheckIn('EnergyCheckIn', AppModule.life, 'Energy check-in', ['note'], 'atUtc'),

  /// Home fitness and weight-gain diet (after health records: a session links the workout log it wrote).
  equipmentItem('EquipmentItem', AppModule.life, 'Equipment', ['name', 'notes'], 'name'),
  exerciseDefinition('ExerciseDefinition', AppModule.life, 'Exercise', ['name', 'muscleGroups', 'cues', 'notes'], 'name'),
  workoutRoutine('WorkoutRoutine', AppModule.life, 'Workout routine', ['name', 'tags', 'notes'], 'name'),
  routineStep('RoutineStep', AppModule.life, 'Routine step', ['notes'], 'sortOrder'),
  workoutSession('WorkoutSession', AppModule.life, 'Workout session', ['routineName', 'notes'], 'startedAtUtc'),
  workoutScheduleSlot('WorkoutScheduleSlot', AppModule.life, 'Training day', ['notes'], 'sortOrder'),
  foodItem('FoodItem', AppModule.life, 'Food', ['name', 'servingDescription', 'category', 'notes'], 'name'),
  mealPlan('MealPlan', AppModule.life, 'Meal plan', ['name', 'notes'], 'name'),
  mealPlanDay('MealPlanDay', AppModule.life, 'Meal plan day', ['notes'], 'dayOfWeek'),
  mealSlot('MealSlot', AppModule.life, 'Meal slot', ['name'], 'sortOrder'),
  mealSlotItem('MealSlotItem', AppModule.life, 'Meal item', ['notes'], 'sortOrder'),
  dietRule('DietRule', AppModule.life, 'Diet rule', ['notes'], 'dayOfWeek'),

  company('Company', AppModule.career, 'Company', ['name', 'industry', 'location'], 'name'),
  employment('Employment', AppModule.career, 'Employment', ['companyName', 'role'], 'startDate'),
  salaryRecord('SalaryRecord', AppModule.career, 'Salary record', ['title', 'notes'], 'effectiveDate'),
  jobApplication('JobApplication', AppModule.career, 'Job application', ['jobTitle', 'location', 'requiredSkills', 'notes', 'recruiterName'], 'updatedAtUtc'),
  applicationStageChange('ApplicationStageChange', AppModule.career, 'Stage change', [], 'changedAtUtc'),
  interview('Interview', AppModule.career, 'Interview', ['roundName', 'preparationNotes', 'questions', 'feedback'], 'scheduledAtUtc'),
  skill('Skill', AppModule.career, 'Skill', ['name', 'notes'], 'name'),
  skillProgressLog('SkillProgressLog', AppModule.career, 'Skill log', ['note'], 'date'),
  learningRoadmap('LearningRoadmap', AppModule.career, 'Roadmap', ['title', 'description'], 'targetDate'),
  roadmapTopic('RoadmapTopic', AppModule.career, 'Topic', ['title', 'notes'], 'sortOrder'),
  studySession('StudySession', AppModule.career, 'Study session', ['notes'], 'startUtc'),
  client('Client', AppModule.dev, 'Client', ['name', 'companyName', 'email', 'phone', 'taxId', 'notes'], 'name'),
  project('Project', AppModule.career, 'Project', ['name', 'description', 'techStack', 'category', 'currentVersion'], 'updatedAtUtc'),
  projectEnvironment('ProjectEnvironment', AppModule.dev, 'Environment', ['name', 'url', 'branch', 'notes'], 'sortOrder'),
  projectMilestone('ProjectMilestone', AppModule.career, 'Project milestone', ['title'], 'dueDate'),
  projectRelease('ProjectRelease', AppModule.career, 'Release', ['versionName', 'notes'], 'releasedOn'),
  workJournalEntry('WorkJournalEntry', AppModule.career, 'Work journal', ['title', 'details', 'tags'], 'date'),
  certification('Certification', AppModule.career, 'Certification', ['name', 'issuingOrganization'], 'expiresOn'),
  exam('Exam', AppModule.career, 'Exam', ['name', 'notes'], 'examDate'),
  syllabusTopic('SyllabusTopic', AppModule.career, 'Syllabus topic', ['title', 'notes'], 'sortOrder'),
  mockTest('MockTest', AppModule.career, 'Mock test', ['weakTopics', 'notes'], 'takenOn'),
  reviewDeck('ReviewDeck', AppModule.career, 'Deck', ['name', 'description'], 'name'),
  reviewCard('ReviewCard', AppModule.career, 'Card', ['topic', 'question', 'answer', 'tags'], 'dueDate'),
  cardReview('CardReview', AppModule.career, 'Review', [], 'reviewedAtUtc'),

  taskItem('TaskItem', AppModule.life, 'Task', ['title', 'description', 'tags', 'category'], 'dueAtUtc'),
  taskChecklistItem('TaskChecklistItem', AppModule.life, 'Checklist item', ['text'], 'sortOrder'),
  taskDependency('TaskDependency', AppModule.life, 'Dependency', [], 'createdAtUtc'),
  calendarEvent('CalendarEvent', AppModule.life, 'Event', ['title', 'description', 'location'], 'startUtc'),
  reminder('Reminder', AppModule.life, 'Reminder', ['title', 'notes'], 'remindAtUtc'),

  note('Note', AppModule.life, 'Note', ['title', 'content', 'tags', 'category'], 'entryDate'),

  /// Personal records (after goals, projects and skills).
  decisionEntry('DecisionEntry', AppModule.life, 'Decision', ['title', 'context', 'choice', 'reasoning', 'actualOutcome', 'tags'], 'decidedOn'),
  lifeEvent('LifeEvent', AppModule.life, 'Life event', ['title', 'description', 'tags'], 'eventDate'),
  periodReview('PeriodReview', AppModule.life, 'Review', ['wentWell', 'didNotWork', 'improved', 'unfinished', 'nextChanges'], 'startDate'),
  libraryItem('LibraryItem', AppModule.life, 'Library item', ['title', 'author', 'notes', 'tags'], 'updatedAtUtc'),
  recordLink('RecordLink', AppModule.life, 'Link', ['label'], 'updatedAtUtc'),
  learningTopic('LearningTopic', AppModule.career, 'Learning topic', ['title', 'concept', 'howItWorks', 'architecture', 'examples', 'ownExplanation', 'notes'], 'nextRevisionDate'),
  learningEntry('LearningEntry', AppModule.career, 'What I learned', ['topic', 'details', 'whyItMatters', 'practicalUse', 'examples', 'relatedConcepts'], 'learnedOn'),

  /// Device-only (never synced): what the automation did, and assistant conversations.
  automationRun('AutomationRun', AppModule.platform, 'Automation run', [], 'ranAtUtc'),
  assistantChat('AssistantChat', AppModule.platform, 'Assistant chat', ['title'], 'updatedAtUtc'),
  assistantMessage('AssistantMessage', AppModule.platform, 'Assistant message', [], 'sentAtUtc'),

  devIssue('DevIssue', AppModule.dev, 'Bug', ['title', 'description', 'errorLog', 'rootCause', 'resolution', 'tags', 'affectedVersion', 'fixedVersion'], 'reportedAtUtc'),
  deployment('Deployment', AppModule.dev, 'Deployment', ['versionName', 'branch', 'commitRef', 'releaseNotes', 'notes'], 'scheduledAtUtc'),
  devTimeEntry('DevTimeEntry', AppModule.dev, 'Time entry', ['description'], 'startedAtUtc'),
  apiCollection('ApiCollection', AppModule.dev, 'API collection', ['name', 'description'], 'sortOrder'),
  apiEnvironment('ApiEnvironment', AppModule.dev, 'API environment', ['name'], 'name'),
  apiRequest('ApiRequest', AppModule.dev, 'API request', ['name', 'endpoint', 'folder', 'notes'], 'sortOrder'),

  /// Device-only (never synced): request history with secrets masked.
  apiRequestRun('ApiRequestRun', AppModule.dev, 'API request run', [], 'ranAtUtc'),
  databaseInstance('DatabaseInstance', AppModule.dev, 'Database', ['name', 'engineVersion', 'host', 'description', 'notes'], 'name'),
  dbTable('DbTable', AppModule.dev, 'Table', ['name', 'schemaName', 'description'], 'sortOrder'),
  dbColumn('DbColumn', AppModule.dev, 'Column', ['name', 'dataType', 'description'], 'sortOrder'),
  savedQuery('SavedQuery', AppModule.dev, 'Saved query', ['title', 'sql', 'description', 'tags'], 'title'),
  dbChangeRecord('DbChangeRecord', AppModule.dev, 'Database change', ['name', 'location', 'notes'], 'occurredAtUtc'),
  infraAsset('InfraAsset', AppModule.dev, 'Infrastructure', ['name', 'provider', 'plan', 'region', 'ipAddress', 'operatingSystem', 'webServer', 'endpoint', 'notes'], 'renewalDate'),
  architectureDiagram('ArchitectureDiagram', AppModule.dev, 'Diagram', ['title', 'diagramText', 'notes'], 'title'),
  serviceIncident('ServiceIncident', AppModule.dev, 'Service incident', ['title', 'impact', 'rootCause', 'resolution', 'prevention'], 'startedAtUtc'),
  clientInteraction('ClientInteraction', AppModule.dev, 'Client conversation', ['summary', 'agreed'], 'occurredAtUtc'),
  dnsRecord('DnsRecord', AppModule.dev, 'DNS record', ['name', 'value', 'notes'], 'name'),
  backupSchedule('BackupSchedule', AppModule.dev, 'Backup schedule', ['name', 'location', 'notes'], 'name'),
  monitoredEndpoint('MonitoredEndpoint', AppModule.dev, 'Monitor', ['name', 'targetUrl', 'notes'], 'name'),

  /// Server-generated (read-only on the device).
  monitorResult('MonitorResult', AppModule.dev, 'Monitor check', ['error'], 'checkedAtUtc'),
  monitorIncident('MonitorIncident', AppModule.dev, 'Incident', ['reason'], 'startedAtUtc'),
  quotation('Quotation', AppModule.dev, 'Quotation', ['number', 'title', 'terms'], 'issuedOn'),
  invoice('Invoice', AppModule.dev, 'Invoice', ['number', 'notes'], 'issuedOn'),
  billingLine('BillingLine', AppModule.dev, 'Line item', ['description'], 'sortOrder'),
  paymentMilestone('PaymentMilestone', AppModule.dev, 'Payment milestone', ['title'], 'dueOn'),
  codeSnippet('CodeSnippet', AppModule.dev, 'Snippet', ['title', 'description', 'language', 'category', 'tags', 'usageExample'], 'title'),
  snippetFile('SnippetFile', AppModule.dev, 'Snippet file', ['fileName', 'content'], 'sortOrder'),
  snippetRevision('SnippetRevision', AppModule.dev, 'Snippet version', [], 'capturedAtUtc'),

  financialAccount('FinancialAccount', AppModule.finance, 'Account', ['name', 'institution'], 'sortOrder'),
  financialCategory('FinancialCategory', AppModule.finance, 'Category', ['name'], 'name'),
  recurringTransaction('RecurringTransaction', AppModule.finance, 'Recurring transaction', ['name', 'merchant'], 'nextDueDate'),
  transaction('Transaction', AppModule.finance, 'Transaction', ['merchant', 'notes', 'tags'], 'occurredAtUtc'),
  budget('Budget', AppModule.finance, 'Budget', ['name'], 'name'),
  savingsGoal('SavingsGoal', AppModule.finance, 'Savings goal', ['name', 'description'], 'targetDate'),
  savingsContribution('SavingsContribution', AppModule.finance, 'Contribution', ['notes'], 'date'),
  investment('Investment', AppModule.finance, 'Investment', ['name', 'institution', 'notes'], 'name'),
  loan('Loan', AppModule.finance, 'Loan', ['name', 'counterparty', 'notes'], 'startDate'),
  loanPayment('LoanPayment', AppModule.finance, 'Loan payment', ['notes'], 'dueDate'),
  subscription('Subscription', AppModule.finance, 'Subscription', ['name', 'notes'], 'nextRenewalDate'),
  transactionDraft('TransactionDraft', AppModule.finance, 'Payment draft', ['merchant'], 'occurredAtUtc'),

  assetItem('AssetItem', AppModule.finance, 'Asset or liability', ['name', 'notes'], 'valuedOn'),
  salaryAllocation('SalaryAllocation', AppModule.finance, 'Salary plan', ['notes'], 'month'),

  /// Invest360 (after accounts and savings goals).
  investmentProfile('InvestmentProfile', AppModule.finance, 'Investment profile', ['preferredSectors', 'notes'], 'updatedAtUtc'),
  investmentAccount('InvestmentAccount', AppModule.finance, 'Investment account', ['name', 'platform', 'notes'], 'name'),
  instrument('Instrument', AppModule.finance, 'Instrument', ['name', 'symbol', 'isin', 'sector', 'industry', 'amc', 'schemeCode', 'fundCategory'], 'name'),
  pricePoint('PricePoint', AppModule.finance, 'Price', ['source'], 'priceDate'),
  watchlist('Watchlist', AppModule.finance, 'Watchlist', ['name', 'notes'], 'sortOrder'),
  watchlistItem('WatchlistItem', AppModule.finance, 'Watchlist item', ['note'], 'addedOn'),
  priceAlert('PriceAlert', AppModule.finance, 'Price alert', ['note'], 'updatedAtUtc'),
  researchNote('ResearchNote', AppModule.finance, 'Research note', ['title', 'thesis', 'supportingData', 'expectedDevelopments', 'risks', 'valuationAssumptions', 'reconsiderIf', 'reviewNotes'], 'researchDate'),
  researchNoteRevision('ResearchNoteRevision', AppModule.finance, 'Research note version', [], 'capturedAtUtc'),
  paperPortfolio('PaperPortfolio', AppModule.finance, 'Paper portfolio', ['name', 'strategy', 'notes'], 'name'),
  paperTrade('PaperTrade', AppModule.finance, 'Paper trade', ['rationale'], 'tradeDate'),
  sipPlan('SipPlan', AppModule.finance, 'SIP', ['notes'], 'startDate'),
  investmentTransaction('InvestmentTransaction', AppModule.finance, 'Investment transaction', ['externalRef', 'purpose', 'notes'], 'tradeDate'),

  /// After accounts (a payment names the account it was received in).
  invoicePayment('InvoicePayment', AppModule.dev, 'Invoice payment', ['method', 'reference'], 'receivedOn');

  const EntityType(this.typeName, this.module, this.label, this.searchFields, this.sortField);

  /// Sync entity type name (matches the server CLR type name).
  final String typeName;
  final AppModule module;
  final String label;
  final List<String> searchFields;
  final String sortField;

  /// Financial records always require explicit user resolution on conflict.
  bool get isFinancial => module == AppModule.finance;

  static final Map<String, EntityType> _byName = {for (final t in values) t.typeName: t};

  static EntityType? fromName(String name) => _byName[name];
}
