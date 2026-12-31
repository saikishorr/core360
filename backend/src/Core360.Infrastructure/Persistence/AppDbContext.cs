using System.Linq.Expressions;
using Core360.Application.Common;
using Core360.Application.Entities;
using Core360.Domain.CareerOS;
using Core360.Domain.Common;
using Core360.Domain.DevDesk;
using Core360.Domain.FinTrack;
using Core360.Domain.Identity;
using Core360.Domain.LifeOS;
using Core360.Domain.Platform;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Microsoft.EntityFrameworkCore.Storage.ValueConversion;

namespace Core360.Infrastructure.Persistence;

public sealed class AppDbContext(DbContextOptions<AppDbContext> options, ICurrentUser currentUser) : DbContext(options), IAppDbContext
{
    /// <summary>Long-form text columns; everything else defaults to 500 characters.</summary>
    private static readonly Dictionary<string, int> LongText = new()
    {
        ["Content"] = 200_000,
        ["Results"] = 20_000,
        ["Cues"] = 2_000,
        ["Description"] = 20_000,
        ["JobDescription"] = 20_000,
        ["Notes"] = 20_000,
        ["Strategy"] = 20_000,
        ["Rationale"] = 20_000,
        ["PreparationNotes"] = 20_000,
        ["Questions"] = 20_000,
        ["Feedback"] = 20_000,
        ["Details"] = 20_000,
        ["Requirements"] = 20_000,
        ["DevelopmentNotes"] = 20_000,
        ["Resources"] = 20_000,
        ["Explanation"] = 4_000,
        ["Impact"] = 4_000,
        ["RequiredSkills"] = 4_000,
        ["Body"] = 4_000,
        ["DashboardLayoutJson"] = 20_000,
        ["NotificationSettingsJson"] = 20_000,
        ["SuggestedActionJson"] = 4_000,
        ["Tags"] = 1_000,
        ["ApplicationUrl"] = 2_000,
        ["CredentialUrl"] = 2_000,
        ["RepositoryUrl"] = 2_000,
        ["DeploymentUrl"] = 2_000,
        ["MeetingLink"] = 2_000,
        ["Url"] = 2_000,
        ["TargetUrl"] = 2_000,
        ["Website"] = 2_000,
        ["AcceptanceCriteria"] = 20_000,
        ["StepsToReproduce"] = 20_000,
        ["ExpectedBehavior"] = 20_000,
        ["ActualBehavior"] = 20_000,
        ["ErrorLog"] = 100_000,
        ["RootCause"] = 20_000,
        ["Resolution"] = 20_000,
        ["RelatedRefs"] = 4_000,
        ["UsageExample"] = 20_000,
        ["Changelog"] = 50_000,
        ["Terms"] = 20_000,
        ["MaintenanceTerms"] = 20_000,
        ["Address"] = 2_000,
        ["Sql"] = 200_000,
        ["Headers"] = 20_000,
        ["Endpoint"] = 2_000,
        ["QueryParams"] = 20_000,
        ["Body"] = 200_000,
        ["Variables"] = 20_000,
        ["SecretNames"] = 4_000,
        ["AuthValue"] = 2_000,
        ["ReleaseNotes"] = 20_000,
        ["MigrationChecklist"] = 4_000,
        ["PreDeployChecklist"] = 4_000,
        ["PostDeployChecklist"] = 4_000,
        ["RollbackInstructions"] = 20_000,
        ["BreakingChanges"] = 4_000,
        ["KnownIssues"] = 4_000,
        ["Thesis"] = 20_000,
        ["SupportingData"] = 20_000,
        ["ExpectedDevelopments"] = 20_000,
        ["Risks"] = 20_000,
        ["ValuationAssumptions"] = 20_000,
        ["ReconsiderIf"] = 20_000,
        ["ReviewNotes"] = 20_000,
        ["Context"] = 20_000,
        ["Options"] = 20_000,
        ["Choice"] = 4_000,
        ["Reasoning"] = 20_000,
        ["ExpectedOutcome"] = 20_000,
        ["ActualOutcome"] = 20_000,
        ["WentWell"] = 20_000,
        ["DidNotWork"] = 20_000,
        ["Improved"] = 20_000,
        ["Unfinished"] = 20_000,
        ["TimeWasted"] = 20_000,
        ["NextChanges"] = 20_000,
        ["Concept"] = 50_000,
        ["HowItWorks"] = 50_000,
        ["Architecture"] = 50_000,
        ["Examples"] = 50_000,
        ["Exercises"] = 20_000,
        ["OwnExplanation"] = 50_000,
        ["WhyItMatters"] = 20_000,
        ["PracticalUse"] = 20_000,
        ["RelatedConcepts"] = 4_000,
        ["DiagramText"] = 50_000,
        ["Timeline"] = 20_000,
        ["Prevention"] = 20_000,
        ["Summary"] = 20_000,
        ["Agreed"] = 20_000,
    };

    /// <summary>Evaluated per query, so every query is automatically scoped to the signed-in user.</summary>
    private Guid? CurrentUserId => currentUser.UserId;

    public DbSet<User> Users => Set<User>();

    public DbSet<UserPreferences> UserPreferences => Set<UserPreferences>();

    public DbSet<RefreshToken> RefreshTokens => Set<RefreshToken>();

    public DbSet<AuditLog> AuditLogs => Set<AuditLog>();

    public DbSet<SyncChange> SyncChanges => Set<SyncChange>();

    /// <summary>
    /// Sync clients read changes after the highest sequence number they have seen. Numbers are handed out on insert but become
    /// visible on commit, so without a lock a slower transaction could commit a lower number after a client had already moved past
    /// it, and that client would never receive the change. One writer per user at a time keeps both orders the same.
    /// </summary>
    public override async Task<int> SaveChangesAsync(bool acceptAllChangesOnSuccess, CancellationToken cancellationToken = default)
    {
        var users = Database.IsNpgsql() ? UsersWithNewChanges() : [];
        if (users.Count == 0)
        {
            return await base.SaveChangesAsync(acceptAllChangesOnSuccess, cancellationToken);
        }

        await using var transaction = Database.CurrentTransaction is null ? await Database.BeginTransactionAsync(cancellationToken) : null;
        foreach (var user in users)
        {
            // Held until the transaction ends. A key shared by two users would only make them wait for each other.
            var key = BitConverter.ToInt64(user.ToByteArray(), 8);
            await Database.ExecuteSqlAsync($"SELECT pg_advisory_xact_lock({key})", cancellationToken);
        }

        var saved = await base.SaveChangesAsync(acceptAllChangesOnSuccess, cancellationToken);
        if (transaction is not null)
        {
            await transaction.CommitAsync(cancellationToken);
        }

        return saved;
    }

    /// <summary>In a fixed order, so that two saves covering several users cannot block each other.</summary>
    private List<Guid> UsersWithNewChanges()
    {
        // New changes are always added explicitly; skip the change scan here because SaveChanges does it anyway.
        var detect = ChangeTracker.AutoDetectChangesEnabled;
        ChangeTracker.AutoDetectChangesEnabled = false;
        try
        {
            return [.. ChangeTracker.Entries<SyncChange>().Where(e => e.State == EntityState.Added).Select(e => e.Entity.UserId).Distinct().Order()];
        }
        finally
        {
            ChangeTracker.AutoDetectChangesEnabled = detect;
        }
    }

    protected override void ConfigureConventions(ModelConfigurationBuilder builder)
    {
        builder.Properties<string>().HaveMaxLength(500);
        builder.Properties<DateTime>().HaveConversion<UtcConverter>();
        builder.Properties<DateTime?>().HaveConversion<NullableUtcConverter>();
        builder.Properties<decimal>().HavePrecision(18, 4);

        // Enums are stored as strings: readable, and safe when values are inserted or reordered.
        foreach (var enumType in typeof(Entity).Assembly.GetTypes().Where(t => t.IsEnum))
        {
            builder.Properties(enumType).HaveConversion<string>().HaveMaxLength(40);
            builder.Properties(typeof(Nullable<>).MakeGenericType(enumType)).HaveConversion<string>().HaveMaxLength(40);
        }
    }

    protected override void OnModelCreating(ModelBuilder b)
    {
        ConfigureIdentity(b);

        foreach (var descriptor in EntityRegistry.All)
        {
            var entity = b.Entity(descriptor.ClrType);
            entity.ToTable(Pluralize(ToSnake(descriptor.ClrType.Name)));
            entity.HasKey(nameof(Entity.Id));
            entity.Property(nameof(Entity.Id)).ValueGeneratedNever();
            entity.Property(nameof(UserOwnedEntity.Version)).IsConcurrencyToken();
            entity.HasOne(typeof(User)).WithMany().HasForeignKey(nameof(UserOwnedEntity.UserId)).OnDelete(DeleteBehavior.Cascade);
            entity.HasIndex(nameof(UserOwnedEntity.UserId), nameof(UserOwnedEntity.UpdatedAtUtc));

            foreach (var prop in descriptor.ClrType.GetProperties().Where(p => p.PropertyType == typeof(string)))
            {
                if (prop.Name == "Currency")
                {
                    entity.Property(prop.Name).HasMaxLength(3);
                }
                else if (prop.Name is "SourceType" or "LinkedEntityType")
                {
                    entity.Property(prop.Name).HasMaxLength(64);
                }
                else if (LongText.TryGetValue(prop.Name, out var len) || (prop.Name.EndsWith("Url", StringComparison.Ordinal) && (len = 2_000) > 0))
                {
                    entity.Property(prop.Name).HasMaxLength(len);
                }
            }

            entity.HasQueryFilter(BuildUserFilter(descriptor.ClrType));
        }

        b.Entity<Habit>().Property(h => h.AutoCompleteMinMinutes).HasDefaultValue(10);
        b.Entity<HabitLog>().Property(l => l.AutoWorkoutSources).HasColumnType("text").Metadata.SetMaxLength(null);
        ConfigureRelationships(b);
    }

    private void ConfigureIdentity(ModelBuilder b)
    {
        b.Entity<User>(e =>
        {
            e.ToTable("users");
            e.HasIndex(u => u.NormalizedEmail).IsUnique();
            e.Property(u => u.Email).HasMaxLength(254);
            e.Property(u => u.NormalizedEmail).HasMaxLength(254);
            e.Property(u => u.TimeZone).HasMaxLength(64);
            e.Property(u => u.Currency).HasMaxLength(3);
            e.HasOne(u => u.Preferences).WithOne().HasForeignKey<UserPreferences>(p => p.UserId).OnDelete(DeleteBehavior.Cascade);
        });
        b.Entity<UserPreferences>(e =>
        {
            e.ToTable("user_preferences");
            e.HasIndex(p => p.UserId).IsUnique();
            e.Property(p => p.DashboardLayoutJson).HasMaxLength(20_000);
            e.Property(p => p.NotificationSettingsJson).HasMaxLength(20_000);
        });
        b.Entity<RefreshToken>(e =>
        {
            e.ToTable("refresh_tokens");
            e.HasIndex(t => t.TokenHash).IsUnique();
            e.HasIndex(t => new { t.UserId, t.FamilyId });
            e.HasOne<User>().WithMany().HasForeignKey(t => t.UserId).OnDelete(DeleteBehavior.Cascade);
        });
        b.Entity<AuditLog>(e =>
        {
            e.ToTable("audit_logs");
            e.HasIndex(a => new { a.UserId, a.OccurredAtUtc });
            e.Property(a => a.Details).HasMaxLength(2_000);
            e.Property(a => a.IpAddress).HasMaxLength(64);
        });
        b.Entity<SyncChange>(e =>
        {
            e.ToTable("sync_changes");
            e.HasKey(c => c.Sequence);
            e.Property(c => c.Sequence).ValueGeneratedOnAdd();
            e.HasIndex(c => new { c.UserId, c.Sequence });
            e.HasIndex(c => new { c.UserId, c.ClientMutationId }).IsUnique().HasFilter("\"ClientMutationId\" IS NOT NULL");
            e.Property(c => c.EntityType).HasMaxLength(64);
            e.HasOne<User>().WithMany().HasForeignKey(c => c.UserId).OnDelete(DeleteBehavior.Cascade);
        });
    }

    /// <summary>Intra-user foreign keys. NoAction keeps soft-deleted parents from cascading; account deletion removes rows explicitly.</summary>
    private static void ConfigureRelationships(ModelBuilder b)
    {
        Fk<TaskItem, TaskItem>(b, t => t.ParentTaskId);
        Fk<TaskItem, Goal>(b, t => t.GoalId);
        Fk<TaskItem, Project>(b, t => t.ProjectId);
        Fk<TaskItem, JobApplication>(b, t => t.JobApplicationId);
        Fk<TaskItem, Interview>(b, t => t.InterviewId);
        Fk<TaskChecklistItem, TaskItem>(b, t => t.TaskId);
        Fk<TaskDependency, TaskItem>(b, t => t.TaskId);
        Fk<TaskDependency, TaskItem>(b, t => t.DependsOnTaskId);
        Fk<CalendarEvent, TaskItem>(b, e => e.TaskId);
        Fk<WorkShift, ShiftTemplate>(b, s => s.ShiftTemplateId);
        Fk<RoutineTemplate, ShiftTemplate>(b, t => t.ShiftTemplateId);
        Fk<RoutineItem, RoutineTemplate>(b, i => i.RoutineTemplateId);
        Fk<RoutineItem, Commitment>(b, i => i.CommitmentId);
        Fk<Commitment, Goal>(b, c => c.GoalId);
        Fk<TaskItem, Commitment>(b, t => t.CommitmentId);
        Fk<StudySession, Commitment>(b, s => s.CommitmentId);
        Fk<HabitLog, Habit>(b, l => l.HabitId);
        Fk<GoalMilestone, Goal>(b, m => m.GoalId);
        Fk<Document, Document>(b, d => d.PreviousVersionId);

        Fk<FinancialCategory, FinancialCategory>(b, c => c.ParentCategoryId);
        Fk<Transaction, FinancialAccount>(b, t => t.AccountId);
        Fk<Transaction, FinancialAccount>(b, t => t.ToAccountId);
        Fk<Transaction, FinancialCategory>(b, t => t.CategoryId);
        Fk<Transaction, RecurringTransaction>(b, t => t.RecurringTransactionId);
        Fk<RecurringTransaction, FinancialAccount>(b, t => t.AccountId);
        Fk<RecurringTransaction, FinancialAccount>(b, t => t.ToAccountId);
        Fk<RecurringTransaction, FinancialCategory>(b, t => t.CategoryId);
        Fk<Budget, FinancialCategory>(b, x => x.CategoryId);
        Fk<SavingsGoal, FinancialAccount>(b, x => x.LinkedAccountId);
        Fk<SavingsContribution, SavingsGoal>(b, x => x.SavingsGoalId);
        Fk<SavingsContribution, Transaction>(b, x => x.TransactionId);
        Fk<Investment, FinancialAccount>(b, x => x.AccountId);
        Fk<InvestmentAccount, FinancialAccount>(b, x => x.CashAccountId);
        Fk<PricePoint, Instrument>(b, x => x.InstrumentId);
        Fk<WatchlistItem, Watchlist>(b, x => x.WatchlistId);
        Fk<WatchlistItem, Instrument>(b, x => x.InstrumentId);
        Fk<PriceAlert, Instrument>(b, x => x.InstrumentId);
        Fk<ResearchNote, Instrument>(b, x => x.InstrumentId);
        Fk<ResearchNoteRevision, ResearchNote>(b, x => x.ResearchNoteId);
        Fk<PaperTrade, PaperPortfolio>(b, x => x.PaperPortfolioId);
        Fk<PaperTrade, Instrument>(b, x => x.InstrumentId);
        Fk<SipPlan, InvestmentAccount>(b, x => x.InvestmentAccountId);
        Fk<SipPlan, Instrument>(b, x => x.InstrumentId);
        Fk<SipPlan, FinancialAccount>(b, x => x.CashAccountId);
        Fk<SipPlan, SavingsGoal>(b, x => x.SavingsGoalId);
        Fk<InvestmentTransaction, InvestmentAccount>(b, x => x.InvestmentAccountId);
        Fk<InvestmentTransaction, Instrument>(b, x => x.InstrumentId);
        Fk<InvestmentTransaction, FinancialAccount>(b, x => x.CashAccountId);
        Fk<InvestmentTransaction, SipPlan>(b, x => x.SipPlanId);
        Fk<Loan, FinancialAccount>(b, x => x.AccountId);
        Fk<LoanPayment, Loan>(b, x => x.LoanId);
        Fk<LoanPayment, Transaction>(b, x => x.TransactionId);
        Fk<Subscription, FinancialAccount>(b, x => x.AccountId);
        Fk<Subscription, FinancialCategory>(b, x => x.CategoryId);

        Fk<JobApplication, Company>(b, x => x.CompanyId);
        Fk<JobApplication, Document>(b, x => x.ResumeDocumentId);
        Fk<ApplicationStageChange, JobApplication>(b, x => x.JobApplicationId);
        Fk<Interview, JobApplication>(b, x => x.JobApplicationId);
        Fk<SkillProgressLog, Skill>(b, x => x.SkillId);
        Fk<LearningRoadmap, Skill>(b, x => x.SkillId);
        Fk<LearningRoadmap, Goal>(b, x => x.GoalId);
        Fk<RoadmapTopic, LearningRoadmap>(b, x => x.RoadmapId);
        Fk<RoadmapTopic, RoadmapTopic>(b, x => x.ParentTopicId);
        Fk<StudySession, LearningRoadmap>(b, x => x.RoadmapId);
        Fk<StudySession, RoadmapTopic>(b, x => x.TopicId);
        Fk<StudySession, Skill>(b, x => x.SkillId);
        Fk<ProjectMilestone, Project>(b, x => x.ProjectId);
        Fk<ProjectRelease, Project>(b, x => x.ProjectId);
        Fk<WorkJournalEntry, Employment>(b, x => x.EmploymentId);
        Fk<WorkJournalEntry, Project>(b, x => x.ProjectId);
        Fk<Employment, Company>(b, x => x.CompanyId);
        Fk<SalaryRecord, Employment>(b, x => x.EmploymentId);
        Fk<Certification, Document>(b, x => x.DocumentId);
        Fk<Certification, Skill>(b, x => x.SkillId);
        Fk<Exam, LearningRoadmap>(b, x => x.RoadmapId);
        Fk<SyllabusTopic, Exam>(b, x => x.ExamId);
        Fk<SyllabusTopic, SyllabusTopic>(b, x => x.ParentTopicId);
        Fk<MockTest, Exam>(b, x => x.ExamId);
        Fk<ReviewDeck, Exam>(b, x => x.ExamId);
        Fk<ReviewDeck, Skill>(b, x => x.SkillId);
        Fk<ReviewDeck, LearningRoadmap>(b, x => x.RoadmapId);
        Fk<ReviewDeck, JobApplication>(b, x => x.JobApplicationId);
        Fk<ReviewCard, ReviewDeck>(b, x => x.DeckId);
        Fk<ReviewCard, SyllabusTopic>(b, x => x.SyllabusTopicId);
        Fk<CardReview, ReviewCard>(b, x => x.CardId);
        Fk<CardReview, ReviewDeck>(b, x => x.DeckId);
        Fk<CardReview, SyllabusTopic>(b, x => x.SyllabusTopicId);

        // DevDesk
        Fk<Project, Goal>(b, x => x.GoalId);
        Fk<Project, Document>(b, x => x.LogoDocumentId);
        Fk<ProjectEnvironment, Project>(b, x => x.ProjectId);
        Fk<TaskItem, ProjectRelease>(b, x => x.ReleaseId);
        Fk<Note, Project>(b, x => x.ProjectId);
        Fk<DevIssue, Project>(b, x => x.ProjectId);
        Fk<DevIssue, ProjectEnvironment>(b, x => x.EnvironmentId);
        Fk<DevIssue, ProjectRelease>(b, x => x.FixedInReleaseId);
        Fk<DevIssue, TaskItem>(b, x => x.TaskItemId);
        Fk<Deployment, Project>(b, x => x.ProjectId);
        Fk<Deployment, ProjectRelease>(b, x => x.ReleaseId);
        Fk<Deployment, ProjectEnvironment>(b, x => x.EnvironmentId);
        Fk<DevTimeEntry, Project>(b, x => x.ProjectId);
        Fk<DevTimeEntry, TaskItem>(b, x => x.TaskItemId);
        Fk<ApiCollection, Project>(b, x => x.ProjectId);
        Fk<ApiEnvironment, ApiCollection>(b, x => x.CollectionId);
        Fk<ApiRequest, ApiCollection>(b, x => x.CollectionId);
        Fk<DatabaseInstance, Project>(b, x => x.ProjectId);
        Fk<DbTable, DatabaseInstance>(b, x => x.DatabaseId);
        Fk<DbColumn, DbTable>(b, x => x.TableId);
        Fk<DbColumn, DbTable>(b, x => x.ReferencesTableId);
        Fk<SavedQuery, DatabaseInstance>(b, x => x.DatabaseId);
        Fk<SavedQuery, Project>(b, x => x.ProjectId);
        Fk<DbChangeRecord, DatabaseInstance>(b, x => x.DatabaseId);
        Fk<InfraAsset, Project>(b, x => x.ProjectId);
        Fk<InfraAsset, InfraAsset>(b, x => x.ParentAssetId);
        Fk<InfraAsset, Subscription>(b, x => x.SubscriptionId);
        Fk<DnsRecord, InfraAsset>(b, x => x.DomainAssetId);
        Fk<BackupSchedule, InfraAsset>(b, x => x.AssetId);
        Fk<BackupSchedule, DatabaseInstance>(b, x => x.DatabaseId);
        Fk<MonitoredEndpoint, Project>(b, x => x.ProjectId);
        Fk<MonitoredEndpoint, InfraAsset>(b, x => x.InfraAssetId);
        Fk<MonitorResult, MonitoredEndpoint>(b, x => x.EndpointId);
        Fk<MonitorIncident, MonitoredEndpoint>(b, x => x.EndpointId);
        Fk<Project, Client>(b, x => x.ClientId);
        Fk<Transaction, Project>(b, x => x.ProjectId);
        Fk<InfraAsset, Client>(b, x => x.ClientId);
        Fk<Quotation, Client>(b, x => x.ClientId);
        Fk<Quotation, Project>(b, x => x.ProjectId);
        Fk<Invoice, Client>(b, x => x.ClientId);
        Fk<Invoice, Project>(b, x => x.ProjectId);
        Fk<Invoice, Quotation>(b, x => x.QuotationId);
        Fk<BillingLine, Quotation>(b, x => x.QuotationId);
        Fk<BillingLine, Invoice>(b, x => x.InvoiceId);
        Fk<PaymentMilestone, Client>(b, x => x.ClientId);
        Fk<PaymentMilestone, Project>(b, x => x.ProjectId);
        Fk<PaymentMilestone, Invoice>(b, x => x.InvoiceId);
        Fk<InvoicePayment, Invoice>(b, x => x.InvoiceId);
        Fk<InvoicePayment, FinancialAccount>(b, x => x.AccountId);
        Fk<CodeSnippet, Project>(b, x => x.ProjectId);
        Fk<SnippetFile, CodeSnippet>(b, x => x.SnippetId);
        Fk<SnippetRevision, CodeSnippet>(b, x => x.SnippetId);
        Fk<SnippetRevision, SnippetFile>(b, x => x.SnippetFileId);

        Fk<ExerciseDefinition, ExerciseDefinition>(b, x => x.HarderVariationId);
        Fk<RoutineStep, WorkoutRoutine>(b, x => x.WorkoutRoutineId);
        Fk<RoutineStep, ExerciseDefinition>(b, x => x.ExerciseId);
        Fk<WorkoutSession, WorkoutRoutine>(b, x => x.WorkoutRoutineId);
        Fk<WorkoutScheduleSlot, WorkoutRoutine>(b, x => x.WorkoutRoutineId);
        Fk<MealPlanDay, MealPlan>(b, x => x.MealPlanId);
        Fk<MealSlot, MealPlanDay>(b, x => x.MealPlanDayId);
        Fk<MealSlotItem, MealSlot>(b, x => x.MealSlotId);
        Fk<MealSlotItem, FoodItem>(b, x => x.FoodItemId);

        // Query-shaped indexes.
        b.Entity<Transaction>().HasIndex(t => new { t.UserId, t.OccurredAtUtc });
        b.Entity<Transaction>().HasIndex(t => new { t.UserId, t.SourceType, t.SourceId }).IsUnique().HasFilter("\"SourceId\" IS NOT NULL AND \"IsDeleted\" = FALSE");
        Fk<DecisionEntry, Goal>(b, x => x.GoalId);
        Fk<DecisionEntry, Project>(b, x => x.ProjectId);
        Fk<LifeEvent, Goal>(b, x => x.GoalId);
        Fk<LibraryItem, Skill>(b, x => x.SkillId);
        Fk<LearningTopic, Skill>(b, x => x.SkillId);
        Fk<LearningTopic, LearningRoadmap>(b, x => x.RoadmapId);
        Fk<LearningTopic, Project>(b, x => x.ProjectId);
        Fk<LearningEntry, LearningTopic>(b, x => x.LearningTopicId);
        Fk<LearningEntry, Skill>(b, x => x.SkillId);
        Fk<LearningEntry, Project>(b, x => x.ProjectId);
        Fk<AssetItem, Loan>(b, x => x.LoanId);
        Fk<SalaryAllocation, Transaction>(b, x => x.TransactionId);
        Fk<ArchitectureDiagram, Project>(b, x => x.ProjectId);
        Fk<ArchitectureDiagram, InfraAsset>(b, x => x.InfraAssetId);
        Fk<ServiceIncident, Project>(b, x => x.ProjectId);
        Fk<ServiceIncident, InfraAsset>(b, x => x.InfraAssetId);
        Fk<ServiceIncident, Deployment>(b, x => x.DeploymentId);
        Fk<ClientInteraction, Client>(b, x => x.ClientId);
        Fk<ClientInteraction, Project>(b, x => x.ProjectId);
        b.Entity<RecordLink>().HasIndex(x => new { x.UserId, x.FromId });
        b.Entity<RecordLink>().HasIndex(x => new { x.UserId, x.ToId });
        b.Entity<LifeEvent>().HasIndex(x => new { x.UserId, x.EventDate });

        b.Entity<TaskItem>().HasIndex(t => new { t.UserId, t.Status, t.DueAtUtc });
        b.Entity<CalendarEvent>().HasIndex(e => new { e.UserId, e.StartUtc });
        b.Entity<CalendarEvent>().HasIndex(e => new { e.UserId, e.RoutineShiftId });
        b.Entity<CalendarEvent>().HasIndex(e => new { e.UserId, e.RoutineDate });
        b.Entity<WorkShift>().HasIndex(s => new { s.UserId, s.ShiftDate });
        b.Entity<HabitLog>().HasIndex(l => new { l.HabitId, l.Date });
        b.Entity<EnergyCheckIn>().HasIndex(x => new { x.UserId, x.AtUtc });
        b.Entity<RoutineLog>().HasIndex(x => new { x.UserId, x.Date });
        b.Entity<DayCloseOut>().HasIndex(x => new { x.UserId, x.Date });
        b.Entity<WorkoutSession>().HasIndex(x => new { x.UserId, x.Date });
        b.Entity<WorkoutSession>().HasIndex(x => new { x.UserId, x.WorkoutRoutineId, x.StartedAtUtc });
        b.Entity<RoutineStep>().HasIndex(x => new { x.WorkoutRoutineId, x.SortOrder });
        b.Entity<MealSlotItem>().HasIndex(x => new { x.MealSlotId, x.SortOrder });
        b.Entity<Deployment>().HasIndex(x => new { x.UserId, x.ProjectId, x.ScheduledAtUtc });
        b.Entity<DevTimeEntry>().HasIndex(x => new { x.UserId, x.StartedAtUtc });
        b.Entity<DevTimeEntry>().HasIndex(x => new { x.UserId, x.State });
        b.Entity<InfraAsset>().HasIndex(x => new { x.UserId, x.RenewalDate });
        b.Entity<MonitorResult>().HasIndex(x => new { x.EndpointId, x.CheckedAtUtc });
        b.Entity<MonitorIncident>().HasIndex(x => new { x.EndpointId, x.ResolvedAtUtc });
        b.Entity<Invoice>().HasIndex(x => new { x.UserId, x.Number });
        b.Entity<InvestmentTransaction>().HasIndex(x => new { x.UserId, x.InvestmentAccountId, x.InstrumentId, x.TradeDate });
        b.Entity<InvestmentTransaction>().HasIndex(x => new { x.UserId, x.ExternalRef });
        b.Entity<PricePoint>().HasIndex(x => new { x.UserId, x.InstrumentId, x.PriceDate });
        b.Entity<PriceAlert>().HasIndex(x => new { x.UserId, x.InstrumentId });
        b.Entity<ResearchNote>().HasIndex(x => new { x.UserId, x.InstrumentId });
        b.Entity<ResearchNoteRevision>().HasIndex(x => new { x.ResearchNoteId, x.CapturedAtUtc });
        b.Entity<PaperTrade>().HasIndex(x => new { x.UserId, x.PaperPortfolioId, x.TradeDate });
        b.Entity<Instrument>().HasIndex(x => new { x.UserId, x.Isin });
        b.Entity<Instrument>().HasIndex(x => new { x.UserId, x.SchemeCode });
        b.Entity<Quotation>().HasIndex(x => new { x.UserId, x.Number });
        b.Entity<DevIssue>().HasIndex(x => new { x.UserId, x.ProjectId, x.Status });
        b.Entity<TaskItem>().HasIndex(t => new { t.UserId, t.ProjectId, t.DevStage });
        b.Entity<TransactionDraft>().HasIndex(x => new { x.UserId, x.Status, x.OccurredAtUtc });
        b.Entity<SignalDay>().HasIndex(x => new { x.UserId, x.Date }).IsUnique().HasFilter("\"IsDeleted\" = FALSE");
        b.Entity<JobApplication>().HasIndex(a => new { a.UserId, a.Stage });
        b.Entity<ReviewCard>().HasIndex(c => new { c.UserId, c.DueDate });
        b.Entity<CardReview>().HasIndex(r => new { r.UserId, r.ReviewedAtUtc });
        b.Entity<Interview>().HasIndex(i => new { i.UserId, i.ScheduledAtUtc });
        b.Entity<Insight>().HasIndex(i => new { i.UserId, i.DedupeKey }).IsUnique();
        b.Entity<Notification>().HasIndex(n => new { n.UserId, n.ScheduledAtUtc });
    }

    private static void Fk<TDependent, TPrincipal>(ModelBuilder b, Expression<Func<TDependent, Guid?>> fk)
        where TDependent : class where TPrincipal : class =>
        b.Entity<TDependent>().HasOne<TPrincipal>().WithMany().HasForeignKey(((MemberExpression)fk.Body).Member.Name).OnDelete(DeleteBehavior.NoAction).IsRequired(false);

    private static void Fk<TDependent, TPrincipal>(ModelBuilder b, Expression<Func<TDependent, Guid>> fk)
        where TDependent : class where TPrincipal : class =>
        b.Entity<TDependent>().HasOne<TPrincipal>().WithMany().HasForeignKey(((MemberExpression)fk.Body).Member.Name).OnDelete(DeleteBehavior.NoAction).IsRequired();

    private LambdaExpression BuildUserFilter(Type type)
    {
        // e => e.UserId == this.CurrentUserId
        var parameter = Expression.Parameter(type, "e");
        var userId = Expression.Convert(Expression.Property(parameter, nameof(UserOwnedEntity.UserId)), typeof(Guid?));
        var current = Expression.Property(Expression.Constant(this), nameof(CurrentUserId));
        return Expression.Lambda(Expression.Equal(userId, current), parameter);
    }

    private static string Pluralize(string name) =>
        name.EndsWith('y') && !name.EndsWith("ay", StringComparison.Ordinal) && !name.EndsWith("ey", StringComparison.Ordinal) ? name[..^1] + "ies"
        : name.EndsWith('s') ? name + "es"
        : name + "s";

    private static string ToSnake(string name) =>
        string.Concat(name.Select((c, i) => i > 0 && char.IsUpper(c) ? "_" + char.ToLowerInvariant(c) : char.ToLowerInvariant(c).ToString()));

    private sealed class UtcConverter() : ValueConverter<DateTime, DateTime>(
        v => v.Kind == DateTimeKind.Utc ? v : v.Kind == DateTimeKind.Local ? v.ToUniversalTime() : DateTime.SpecifyKind(v, DateTimeKind.Utc),
        v => DateTime.SpecifyKind(v, DateTimeKind.Utc));

    private sealed class NullableUtcConverter() : ValueConverter<DateTime?, DateTime?>(
        v => v == null ? v : v.Value.Kind == DateTimeKind.Utc ? v : v.Value.Kind == DateTimeKind.Local ? v.Value.ToUniversalTime() : DateTime.SpecifyKind(v.Value, DateTimeKind.Utc),
        v => v == null ? v : DateTime.SpecifyKind(v.Value, DateTimeKind.Utc));
}
