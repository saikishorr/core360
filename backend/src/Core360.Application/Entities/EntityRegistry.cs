using Core360.Domain.CareerOS;
using Core360.Domain.Common;
using Core360.Domain.DevDesk;
using Core360.Domain.FinTrack;
using Core360.Domain.LifeOS;
using Core360.Domain.Platform;

namespace Core360.Application.Entities;

/// <param name="Resource">URL segment used by the REST API, e.g. "tasks".</param>
/// <param name="EntityType">Stable name used by the sync protocol and the mobile database.</param>
/// <param name="SearchFields">Text properties searched by list filtering and global search.</param>
/// <param name="ClientWritable">False for server-generated records the client may only read or update in limited ways.</param>
public sealed record EntityDescriptor(string Resource, Type ClrType, string Module, string[] SearchFields, bool ClientWritable = true)
{
    public string EntityType => ClrType.Name;
}

/// <summary>
/// Single source of truth for every synchronisable entity. Adding an entity here exposes it through the generic
/// REST endpoints, the sync protocol, data export and global search.
/// Order matters: parents are listed before children so exports and initial syncs respect foreign keys.
/// </summary>
public static class EntityRegistry
{
    public static readonly IReadOnlyList<EntityDescriptor> All =
    [
        // Platform
        new("documents", typeof(Document), "platform", ["Title", "FileName", "Tags", "Notes"]),
        new("notifications", typeof(Notification), "platform", ["Title", "Body"]),
        new("insights", typeof(Insight), "intelligence", ["Title", "Explanation"], ClientWritable: false),
        new("signal-days", typeof(SignalDay), "platform", []),

        // LifeOS
        new("planning-profiles", typeof(PlanningProfile), "life", ["Notes"]),
        new("goals", typeof(Goal), "life", ["Title", "Description"]),
        new("goal-milestones", typeof(GoalMilestone), "life", ["Title"]),
        new("commitments", typeof(Commitment), "life", ["Name", "Notes"]),
        new("shift-templates", typeof(ShiftTemplate), "life", ["Name"]),
        new("shifts", typeof(WorkShift), "life", ["Notes"]),
        new("routine-templates", typeof(RoutineTemplate), "life", ["Name", "Notes"]),
        new("routine-items", typeof(RoutineItem), "life", ["Title"]),
        new("routine-logs", typeof(RoutineLog), "life", ["Title", "Notes"]),
        new("close-outs", typeof(DayCloseOut), "life", ["Notes"]),
        new("leaves", typeof(LeaveRecord), "life", ["Reason"]),
        new("holidays", typeof(Holiday), "life", ["Name"]),
        new("habits", typeof(Habit), "life", ["Name", "Description"]),
        new("habit-logs", typeof(HabitLog), "life", ["Note"]),
        new("health-records", typeof(HealthRecord), "life", ["Notes"]),
        new("energy-check-ins", typeof(EnergyCheckIn), "life", ["Note"]),

        // LifeOS home fitness and weight-gain diet (after health records: a session links the workout log it wrote)
        new("equipment-items", typeof(EquipmentItem), "life", ["Name", "Notes"]),
        new("exercise-definitions", typeof(ExerciseDefinition), "life", ["Name", "MuscleGroups", "Cues", "Notes"]),
        new("workout-routines", typeof(WorkoutRoutine), "life", ["Name", "Tags", "Notes"]),
        new("routine-steps", typeof(RoutineStep), "life", ["Notes"]),
        new("workout-sessions", typeof(WorkoutSession), "life", ["RoutineName", "Notes"]),
        new("workout-schedule-slots", typeof(WorkoutScheduleSlot), "life", ["Notes"]),
        new("food-items", typeof(FoodItem), "life", ["Name", "ServingDescription", "Category", "Notes"]),
        new("meal-plans", typeof(MealPlan), "life", ["Name", "Notes"]),
        new("meal-plan-days", typeof(MealPlanDay), "life", ["Notes"]),
        new("meal-slots", typeof(MealSlot), "life", ["Name"]),
        new("meal-slot-items", typeof(MealSlotItem), "life", ["Notes"]),
        new("diet-rules", typeof(DietRule), "life", ["Notes"]),

        // CareerOS (before tasks because tasks reference projects, applications and interviews)
        new("companies", typeof(Company), "career", ["Name", "Industry", "Location"]),
        new("employments", typeof(Employment), "career", ["CompanyName", "Role"]),
        new("salary-records", typeof(SalaryRecord), "career", ["Title", "Notes"]),
        new("job-applications", typeof(JobApplication), "career", ["JobTitle", "Location", "RequiredSkills", "Notes", "RecruiterName"]),
        new("application-stage-changes", typeof(ApplicationStageChange), "career", []),
        new("interviews", typeof(Interview), "career", ["RoundName", "PreparationNotes", "Questions", "Feedback"]),
        new("skills", typeof(Skill), "career", ["Name", "Notes"]),
        new("skill-logs", typeof(SkillProgressLog), "career", ["Note"]),
        new("roadmaps", typeof(LearningRoadmap), "career", ["Title", "Description"]),
        new("roadmap-topics", typeof(RoadmapTopic), "career", ["Title", "Notes"]),
        new("study-sessions", typeof(StudySession), "career", ["Notes"]),
        new("clients", typeof(Client), "dev", ["Name", "CompanyName", "Email", "Phone", "TaxId", "Notes"]),
        new("projects", typeof(Project), "career", ["Name", "Description", "TechStack", "Category", "CurrentVersion"]),
        new("project-environments", typeof(ProjectEnvironment), "dev", ["Name", "Url", "Branch", "Notes"]),
        new("project-milestones", typeof(ProjectMilestone), "career", ["Title"]),
        new("project-releases", typeof(ProjectRelease), "career", ["VersionName", "Notes"]),
        new("work-journal", typeof(WorkJournalEntry), "career", ["Title", "Details", "Tags"]),
        new("certifications", typeof(Certification), "career", ["Name", "IssuingOrganization"]),
        new("exams", typeof(Exam), "career", ["Name", "Notes"]),
        new("syllabus-topics", typeof(SyllabusTopic), "career", ["Title", "Notes"]),
        new("mock-tests", typeof(MockTest), "career", ["WeakTopics", "Notes"]),
        new("review-decks", typeof(ReviewDeck), "career", ["Name", "Description"]),
        new("review-cards", typeof(ReviewCard), "career", ["Topic", "Question", "Answer", "Tags"]),
        new("card-reviews", typeof(CardReview), "career", []),

        // LifeOS tasks and calendar
        new("tasks", typeof(TaskItem), "life", ["Title", "Description", "Tags", "Category"]),
        new("task-checklist-items", typeof(TaskChecklistItem), "life", ["Text"]),
        new("task-dependencies", typeof(TaskDependency), "life", []),
        new("events", typeof(CalendarEvent), "life", ["Title", "Description", "Location"]),
        new("reminders", typeof(Reminder), "life", ["Title", "Notes"]),

        // Notes and the knowledge base (after projects: knowledge notes can document a project)
        new("notes", typeof(Note), "life", ["Title", "Content", "Tags", "Category"]),

        // Personal records (after goals, projects and skills)
        new("decisions", typeof(DecisionEntry), "life", ["Title", "Context", "Choice", "Reasoning", "ActualOutcome", "Tags"]),
        new("life-events", typeof(LifeEvent), "life", ["Title", "Description", "Tags"]),
        new("period-reviews", typeof(PeriodReview), "life", ["WentWell", "DidNotWork", "Improved", "Unfinished", "NextChanges"]),
        new("library-items", typeof(LibraryItem), "life", ["Title", "Author", "Notes", "Tags"]),
        new("record-links", typeof(RecordLink), "life", ["Label"]),
        new("learning-topics", typeof(LearningTopic), "career", ["Title", "Concept", "HowItWorks", "Architecture", "Examples", "OwnExplanation", "Notes"]),
        new("learning-entries", typeof(LearningEntry), "career", ["Topic", "Details", "WhyItMatters", "PracticalUse", "Examples", "RelatedConcepts"]),

        // DevDesk (after tasks: an issue can link the planner task that works on it)
        new("dev-issues", typeof(DevIssue), "dev", ["Title", "Description", "ErrorLog", "RootCause", "Resolution", "Tags", "AffectedVersion", "FixedVersion"]),
        new("deployments", typeof(Deployment), "dev", ["VersionName", "Branch", "CommitRef", "ReleaseNotes", "Notes"]),
        new("dev-time-entries", typeof(DevTimeEntry), "dev", ["Description"]),
        new("api-collections", typeof(ApiCollection), "dev", ["Name", "Description"]),
        new("api-environments", typeof(ApiEnvironment), "dev", ["Name"]),
        new("api-requests", typeof(ApiRequest), "dev", ["Name", "Endpoint", "Folder", "Notes"]),
        new("databases", typeof(DatabaseInstance), "dev", ["Name", "EngineVersion", "Host", "Description", "Notes"]),
        new("db-tables", typeof(DbTable), "dev", ["Name", "SchemaName", "Description"]),
        new("db-columns", typeof(DbColumn), "dev", ["Name", "DataType", "Description"]),
        new("saved-queries", typeof(SavedQuery), "dev", ["Title", "Sql", "Description", "Tags"]),
        new("db-change-records", typeof(DbChangeRecord), "dev", ["Name", "Location", "Notes"]),
        new("infra-assets", typeof(InfraAsset), "dev", ["Name", "Provider", "Plan", "Region", "IpAddress", "Endpoint", "Notes"]),
        new("architecture-diagrams", typeof(ArchitectureDiagram), "dev", ["Title", "DiagramText", "Notes"]),
        new("service-incidents", typeof(ServiceIncident), "dev", ["Title", "Impact", "RootCause", "Resolution", "Prevention"]),
        new("client-interactions", typeof(ClientInteraction), "dev", ["Summary", "Agreed"]),
        new("dns-records", typeof(DnsRecord), "dev", ["Name", "Value", "Notes"]),
        new("backup-schedules", typeof(BackupSchedule), "dev", ["Name", "Location", "Notes"]),
        new("monitors", typeof(MonitoredEndpoint), "dev", ["Name", "TargetUrl", "Notes"]),
        new("monitor-results", typeof(MonitorResult), "dev", ["Error"], ClientWritable: false),
        new("monitor-incidents", typeof(MonitorIncident), "dev", ["Reason"], ClientWritable: false),
        new("quotations", typeof(Quotation), "dev", ["Number", "Title", "Terms"]),
        new("invoices", typeof(Invoice), "dev", ["Number", "Notes"]),
        new("billing-lines", typeof(BillingLine), "dev", ["Description"]),
        new("payment-milestones", typeof(PaymentMilestone), "dev", ["Title"]),
        new("snippets", typeof(CodeSnippet), "dev", ["Title", "Description", "Language", "Category", "Tags", "UsageExample"]),
        new("snippet-files", typeof(SnippetFile), "dev", ["FileName", "Content"]),
        new("snippet-revisions", typeof(SnippetRevision), "dev", []),

        // FinTrack
        new("accounts", typeof(FinancialAccount), "finance", ["Name", "Institution"]),
        new("categories", typeof(FinancialCategory), "finance", ["Name"]),
        new("recurring-transactions", typeof(RecurringTransaction), "finance", ["Name", "Merchant"]),
        new("transactions", typeof(Transaction), "finance", ["Merchant", "Notes", "Tags"]),
        new("budgets", typeof(Budget), "finance", ["Name"]),
        new("savings-goals", typeof(SavingsGoal), "finance", ["Name", "Description"]),
        new("savings-contributions", typeof(SavingsContribution), "finance", ["Notes"]),
        new("investments", typeof(Investment), "finance", ["Name", "Institution", "Notes"]),
        new("loans", typeof(Loan), "finance", ["Name", "Counterparty", "Notes"]),
        new("loan-payments", typeof(LoanPayment), "finance", ["Notes"]),
        new("subscriptions", typeof(Subscription), "finance", ["Name", "Notes"]),
        new("transaction-drafts", typeof(TransactionDraft), "finance", ["Merchant"]),

        // Assets and salary plans (after loans and transactions)
        new("asset-items", typeof(AssetItem), "finance", ["Name", "Notes"]),
        new("salary-allocations", typeof(SalaryAllocation), "finance", ["Notes"]),

        // Invest360 (after accounts and savings goals: investment accounts, SIPs and transactions reference them)
        new("investment-profiles", typeof(InvestmentProfile), "finance", ["PreferredSectors", "Notes"]),
        new("investment-accounts", typeof(InvestmentAccount), "finance", ["Name", "Platform", "Notes"]),
        new("instruments", typeof(Instrument), "finance", ["Name", "Symbol", "Isin", "Sector", "Industry", "Amc", "SchemeCode", "FundCategory"]),
        new("price-points", typeof(PricePoint), "finance", ["Source"]),
        new("watchlists", typeof(Watchlist), "finance", ["Name", "Notes"]),
        new("watchlist-items", typeof(WatchlistItem), "finance", ["Note"]),
        new("price-alerts", typeof(PriceAlert), "finance", ["Note"]),
        new("research-notes", typeof(ResearchNote), "finance", ["Title", "Thesis", "SupportingData", "ExpectedDevelopments", "Risks", "ValuationAssumptions", "ReconsiderIf", "ReviewNotes"]),
        new("research-note-revisions", typeof(ResearchNoteRevision), "finance", []),
        new("paper-portfolios", typeof(PaperPortfolio), "finance", ["Name", "Strategy", "Notes"]),
        new("paper-trades", typeof(PaperTrade), "finance", ["Rationale"]),
        new("sip-plans", typeof(SipPlan), "finance", ["Notes"]),
        new("investment-transactions", typeof(InvestmentTransaction), "finance", ["ExternalRef", "Purpose", "Notes"]),

        // Freelance payments (after accounts: a payment names the account it was received in)
        new("invoice-payments", typeof(InvoicePayment), "dev", ["Method", "Reference"]),
    ];

    private static readonly Dictionary<string, EntityDescriptor> ByResource =
        All.ToDictionary(d => d.Resource, StringComparer.OrdinalIgnoreCase);

    private static readonly Dictionary<string, EntityDescriptor> ByEntityType =
        All.ToDictionary(d => d.EntityType, StringComparer.OrdinalIgnoreCase);

    private static readonly Dictionary<Type, EntityDescriptor> ByClrType = All.ToDictionary(d => d.ClrType);

    public static EntityDescriptor? FindByResource(string resource) => ByResource.GetValueOrDefault(resource);

    public static EntityDescriptor? FindByEntityType(string entityType) => ByEntityType.GetValueOrDefault(entityType);

    public static EntityDescriptor Get(Type clrType) => ByClrType[clrType];

    public static bool IsOwned(Type type) => typeof(UserOwnedEntity).IsAssignableFrom(type);
}
