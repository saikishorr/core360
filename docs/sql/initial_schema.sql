CREATE TABLE IF NOT EXISTS __ef_migrations_history (
    "MigrationId" character varying(150) NOT NULL,
    "ProductVersion" character varying(32) NOT NULL,
    CONSTRAINT "PK___ef_migrations_history" PRIMARY KEY ("MigrationId")
);

START TRANSACTION;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE audit_logs (
        "Id" uuid NOT NULL,
        "UserId" uuid,
        "Action" character varying(500) NOT NULL,
        "EntityType" character varying(500),
        "EntityId" uuid,
        "OccurredAtUtc" timestamp with time zone NOT NULL,
        "IpAddress" character varying(64),
        "Details" character varying(2000),
        CONSTRAINT "PK_audit_logs" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE users (
        "Id" uuid NOT NULL,
        "Email" character varying(254) NOT NULL,
        "NormalizedEmail" character varying(254) NOT NULL,
        "PasswordHash" character varying(500) NOT NULL,
        "DisplayName" character varying(500) NOT NULL,
        "EmailVerified" boolean NOT NULL,
        "TimeZone" character varying(64) NOT NULL,
        "Currency" character varying(3) NOT NULL,
        "SecurityStamp" character varying(500) NOT NULL,
        "FailedLoginCount" integer NOT NULL,
        "LockoutEndUtc" timestamp with time zone,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "LastLoginAtUtc" timestamp with time zone,
        CONSTRAINT "PK_users" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE companies (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Website" character varying(2000),
        "Industry" character varying(500),
        "Location" character varying(500),
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_companies" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_companies_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE documents (
        "Id" uuid NOT NULL,
        "Title" character varying(500) NOT NULL,
        "Category" character varying(40) NOT NULL,
        "FileName" character varying(500) NOT NULL,
        "ContentType" character varying(500) NOT NULL,
        "SizeBytes" bigint NOT NULL,
        "StorageKey" character varying(500),
        "Sha256" character varying(500),
        "VersionLabel" character varying(500),
        "PreviousVersionId" uuid,
        "Tags" character varying(1000),
        "Notes" character varying(20000),
        "LinkedEntityType" character varying(64),
        "LinkedEntityId" uuid,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_documents" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_documents_documents_PreviousVersionId" FOREIGN KEY ("PreviousVersionId") REFERENCES documents ("Id"),
        CONSTRAINT "FK_documents_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE financial_accounts (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "AccountType" character varying(40) NOT NULL,
        "Currency" character varying(3) NOT NULL,
        "OpeningBalanceMinor" bigint NOT NULL,
        "OpeningDate" date NOT NULL,
        "Institution" character varying(500),
        "AccountNumberLast4" character varying(500),
        "CreditLimitMinor" bigint,
        "ColorHex" character varying(500),
        "Icon" character varying(500),
        "IncludeInNetWorth" boolean NOT NULL,
        "IsArchived" boolean NOT NULL,
        "SortOrder" double precision NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_financial_accounts" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_financial_accounts_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE financial_categories (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Kind" character varying(40) NOT NULL,
        "ParentCategoryId" uuid,
        "Icon" character varying(500),
        "ColorHex" character varying(500),
        "IsArchived" boolean NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_financial_categories" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_financial_categories_financial_categories_ParentCategoryId" FOREIGN KEY ("ParentCategoryId") REFERENCES financial_categories ("Id"),
        CONSTRAINT "FK_financial_categories_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE goals (
        "Id" uuid NOT NULL,
        "Title" character varying(500) NOT NULL,
        "Description" character varying(20000),
        "Horizon" character varying(40) NOT NULL,
        "Area" character varying(40) NOT NULL,
        "Status" character varying(40) NOT NULL,
        "TargetDate" date,
        "TargetAmountMinor" bigint,
        "CompletedAtUtc" timestamp with time zone,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_goals" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_goals_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE habits (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Description" character varying(20000),
        "Frequency" character varying(40) NOT NULL,
        "TargetCount" integer NOT NULL,
        "DaysOfWeekMask" integer NOT NULL,
        "ReminderTime" time without time zone,
        "ColorHex" character varying(500),
        "Icon" character varying(500),
        "StartDate" date NOT NULL,
        "IsArchived" boolean NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_habits" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_habits_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE health_records (
        "Id" uuid NOT NULL,
        "Date" date NOT NULL,
        "Metric" character varying(40) NOT NULL,
        "Value" numeric(18,4) NOT NULL,
        "Unit" character varying(500) NOT NULL,
        "StartUtc" timestamp with time zone,
        "EndUtc" timestamp with time zone,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_health_records" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_health_records_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE holidays (
        "Id" uuid NOT NULL,
        "Date" date NOT NULL,
        "Name" character varying(500) NOT NULL,
        "IsOptional" boolean NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_holidays" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_holidays_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE insights (
        "Id" uuid NOT NULL,
        "RuleKey" character varying(500) NOT NULL,
        "Module" character varying(500) NOT NULL,
        "Title" character varying(500) NOT NULL,
        "Explanation" character varying(4000) NOT NULL,
        "Severity" character varying(40) NOT NULL,
        "Status" character varying(40) NOT NULL,
        "SuggestedActionJson" character varying(4000),
        "DedupeKey" character varying(500) NOT NULL,
        "ExpiresAtUtc" timestamp with time zone,
        "LinkedEntityType" character varying(64),
        "LinkedEntityId" uuid,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_insights" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_insights_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE leave_records (
        "Id" uuid NOT NULL,
        "StartDate" date NOT NULL,
        "EndDate" date NOT NULL,
        "LeaveType" character varying(40) NOT NULL,
        "Status" character varying(40) NOT NULL,
        "HalfDay" boolean NOT NULL,
        "Reason" character varying(500),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_leave_records" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_leave_records_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE notes (
        "Id" uuid NOT NULL,
        "Kind" character varying(40) NOT NULL,
        "Title" character varying(500) NOT NULL,
        "Content" character varying(200000) NOT NULL,
        "Category" character varying(500),
        "Tags" character varying(1000),
        "IsFavorite" boolean NOT NULL,
        "IsPinned" boolean NOT NULL,
        "EntryDate" date NOT NULL,
        "Mood" integer,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_notes" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_notes_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE notifications (
        "Id" uuid NOT NULL,
        "Title" character varying(500) NOT NULL,
        "Body" character varying(4000),
        "Category" character varying(40) NOT NULL,
        "Status" character varying(40) NOT NULL,
        "ScheduledAtUtc" timestamp with time zone NOT NULL,
        "SnoozedUntilUtc" timestamp with time zone,
        "ReadAtUtc" timestamp with time zone,
        "LinkedEntityType" character varying(64),
        "LinkedEntityId" uuid,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_notifications" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_notifications_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE projects (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Description" character varying(20000),
        "TechStack" character varying(500),
        "RepositoryUrl" character varying(2000),
        "DeploymentUrl" character varying(2000),
        "Status" character varying(40) NOT NULL,
        "StartDate" date,
        "TargetDate" date,
        "Requirements" character varying(20000),
        "DevelopmentNotes" character varying(20000),
        "ExternalRepoRef" character varying(500),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_projects" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_projects_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE refresh_tokens (
        "Id" uuid NOT NULL,
        "UserId" uuid NOT NULL,
        "TokenHash" character varying(500) NOT NULL,
        "FamilyId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "ExpiresAtUtc" timestamp with time zone NOT NULL,
        "RevokedAtUtc" timestamp with time zone,
        "RevokedReason" character varying(500),
        "ReplacedByTokenId" uuid,
        "DeviceName" character varying(500),
        CONSTRAINT "PK_refresh_tokens" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_refresh_tokens_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE reminders (
        "Id" uuid NOT NULL,
        "Title" character varying(500) NOT NULL,
        "Notes" character varying(20000),
        "RemindAtUtc" timestamp with time zone NOT NULL,
        "RecurrenceRule" character varying(500),
        "Category" character varying(40) NOT NULL,
        "IsCompleted" boolean NOT NULL,
        "SnoozedUntilUtc" timestamp with time zone,
        "LinkedEntityType" character varying(64),
        "LinkedEntityId" uuid,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_reminders" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_reminders_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE shift_templates (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "ShiftType" character varying(40) NOT NULL,
        "StartTime" time without time zone NOT NULL,
        "EndTime" time without time zone NOT NULL,
        "BreakMinutes" integer NOT NULL,
        "ColorHex" character varying(500),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_shift_templates" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_shift_templates_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE skills (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Category" character varying(40) NOT NULL,
        "Proficiency" integer NOT NULL,
        "TargetProficiency" integer NOT NULL,
        "Resources" character varying(20000),
        "Notes" character varying(20000),
        "LastPracticedOn" date,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_skills" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_skills_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE sync_changes (
        "Sequence" bigint GENERATED BY DEFAULT AS IDENTITY,
        "UserId" uuid NOT NULL,
        "EntityType" character varying(64) NOT NULL,
        "EntityId" uuid NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "ClientMutationId" uuid,
        "ChangedAtUtc" timestamp with time zone NOT NULL,
        CONSTRAINT "PK_sync_changes" PRIMARY KEY ("Sequence"),
        CONSTRAINT "FK_sync_changes_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE user_preferences (
        "Id" uuid NOT NULL,
        "UserId" uuid NOT NULL,
        "Theme" character varying(40) NOT NULL,
        "DashboardLayoutJson" character varying(20000) NOT NULL,
        "NotificationSettingsJson" character varying(20000) NOT NULL,
        "QuietHoursStart" time without time zone,
        "QuietHoursEnd" time without time zone,
        "WeekStartsOn" integer NOT NULL,
        "IntelligenceEnabled" boolean NOT NULL,
        "Version" bigint NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        CONSTRAINT "PK_user_preferences" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_user_preferences_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE employments (
        "Id" uuid NOT NULL,
        "CompanyName" character varying(500) NOT NULL,
        "CompanyId" uuid,
        "Role" character varying(500) NOT NULL,
        "EmploymentType" character varying(40) NOT NULL,
        "StartDate" date NOT NULL,
        "EndDate" date,
        "IsCurrent" boolean NOT NULL,
        "Location" character varying(500),
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_employments" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_employments_companies_CompanyId" FOREIGN KEY ("CompanyId") REFERENCES companies ("Id"),
        CONSTRAINT "FK_employments_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE job_applications (
        "Id" uuid NOT NULL,
        "CompanyId" uuid NOT NULL,
        "JobTitle" character varying(500) NOT NULL,
        "JobDescription" character varying(20000),
        "Location" character varying(500),
        "WorkMode" character varying(40),
        "ApplicationUrl" character varying(2000),
        "ExpectedSalaryMinor" bigint,
        "RequiredSkills" character varying(4000),
        "AppliedOn" date,
        "Stage" character varying(40) NOT NULL,
        "Source" character varying(500),
        "RecruiterName" character varying(500),
        "RecruiterEmail" character varying(500),
        "RecruiterPhone" character varying(500),
        "ResumeDocumentId" uuid,
        "FollowUpAtUtc" timestamp with time zone,
        "Notes" character varying(20000),
        "SortOrder" double precision NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_job_applications" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_job_applications_companies_CompanyId" FOREIGN KEY ("CompanyId") REFERENCES companies ("Id"),
        CONSTRAINT "FK_job_applications_documents_ResumeDocumentId" FOREIGN KEY ("ResumeDocumentId") REFERENCES documents ("Id"),
        CONSTRAINT "FK_job_applications_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE investments (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "InvestmentType" character varying(40) NOT NULL,
        "Institution" character varying(500),
        "InvestedAmountMinor" bigint NOT NULL,
        "CurrentValueMinor" bigint NOT NULL,
        "ValuationDate" date,
        "Units" numeric(18,4),
        "InterestRateBps" integer,
        "SipAmountMinor" bigint,
        "StartDate" date NOT NULL,
        "MaturityDate" date,
        "AccountId" uuid,
        "Notes" character varying(20000),
        "IsClosed" boolean NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_investments" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_investments_financial_accounts_AccountId" FOREIGN KEY ("AccountId") REFERENCES financial_accounts ("Id"),
        CONSTRAINT "FK_investments_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE loans (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Direction" character varying(40) NOT NULL,
        "LoanKind" character varying(40) NOT NULL,
        "Counterparty" character varying(500),
        "PrincipalMinor" bigint NOT NULL,
        "InterestRateBps" integer NOT NULL,
        "TenureMonths" integer,
        "StartDate" date NOT NULL,
        "EmiAmountMinor" bigint,
        "EmiDayOfMonth" integer,
        "AccountId" uuid,
        "Status" character varying(40) NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_loans" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_loans_financial_accounts_AccountId" FOREIGN KEY ("AccountId") REFERENCES financial_accounts ("Id"),
        CONSTRAINT "FK_loans_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE savings_goals (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Description" character varying(20000),
        "TargetAmountMinor" bigint NOT NULL,
        "TargetDate" date,
        "LinkedAccountId" uuid,
        "Status" character varying(40) NOT NULL,
        "Icon" character varying(500),
        "ColorHex" character varying(500),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_savings_goals" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_savings_goals_financial_accounts_LinkedAccountId" FOREIGN KEY ("LinkedAccountId") REFERENCES financial_accounts ("Id"),
        CONSTRAINT "FK_savings_goals_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE budgets (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "CategoryId" uuid,
        "LimitMinor" bigint NOT NULL,
        "Month" date,
        "AlertThresholdPercent" integer NOT NULL,
        "IsActive" boolean NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_budgets" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_budgets_financial_categories_CategoryId" FOREIGN KEY ("CategoryId") REFERENCES financial_categories ("Id"),
        CONSTRAINT "FK_budgets_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE recurring_transactions (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "TransactionType" character varying(40) NOT NULL,
        "AmountMinor" bigint NOT NULL,
        "Currency" character varying(3) NOT NULL,
        "AccountId" uuid NOT NULL,
        "ToAccountId" uuid,
        "CategoryId" uuid,
        "Frequency" character varying(40) NOT NULL,
        "Interval" integer NOT NULL,
        "StartDate" date NOT NULL,
        "NextDueDate" date NOT NULL,
        "EndDate" date,
        "AutoPost" boolean NOT NULL,
        "Merchant" character varying(500),
        "Notes" character varying(20000),
        "IsActive" boolean NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_recurring_transactions" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_recurring_transactions_financial_accounts_AccountId" FOREIGN KEY ("AccountId") REFERENCES financial_accounts ("Id"),
        CONSTRAINT "FK_recurring_transactions_financial_accounts_ToAccountId" FOREIGN KEY ("ToAccountId") REFERENCES financial_accounts ("Id"),
        CONSTRAINT "FK_recurring_transactions_financial_categories_CategoryId" FOREIGN KEY ("CategoryId") REFERENCES financial_categories ("Id"),
        CONSTRAINT "FK_recurring_transactions_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE subscriptions (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "AmountMinor" bigint NOT NULL,
        "Currency" character varying(3) NOT NULL,
        "BillingCycle" character varying(40) NOT NULL,
        "NextRenewalDate" date NOT NULL,
        "AccountId" uuid,
        "CategoryId" uuid,
        "Status" character varying(40) NOT NULL,
        "CancelledOn" date,
        "ReminderDaysBefore" integer NOT NULL,
        "Url" character varying(2000),
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_subscriptions" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_subscriptions_financial_accounts_AccountId" FOREIGN KEY ("AccountId") REFERENCES financial_accounts ("Id"),
        CONSTRAINT "FK_subscriptions_financial_categories_CategoryId" FOREIGN KEY ("CategoryId") REFERENCES financial_categories ("Id"),
        CONSTRAINT "FK_subscriptions_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE goal_milestones (
        "Id" uuid NOT NULL,
        "GoalId" uuid NOT NULL,
        "Title" character varying(500) NOT NULL,
        "DueDate" date,
        "IsCompleted" boolean NOT NULL,
        "CompletedAtUtc" timestamp with time zone,
        "SortOrder" double precision NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_goal_milestones" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_goal_milestones_goals_GoalId" FOREIGN KEY ("GoalId") REFERENCES goals ("Id"),
        CONSTRAINT "FK_goal_milestones_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE habit_logs (
        "Id" uuid NOT NULL,
        "HabitId" uuid NOT NULL,
        "Date" date NOT NULL,
        "Count" integer NOT NULL,
        "Note" character varying(500),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_habit_logs" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_habit_logs_habits_HabitId" FOREIGN KEY ("HabitId") REFERENCES habits ("Id"),
        CONSTRAINT "FK_habit_logs_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE project_milestones (
        "Id" uuid NOT NULL,
        "ProjectId" uuid NOT NULL,
        "Title" character varying(500) NOT NULL,
        "DueDate" date,
        "IsCompleted" boolean NOT NULL,
        "CompletedAtUtc" timestamp with time zone,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_project_milestones" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_project_milestones_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_project_milestones_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE project_releases (
        "Id" uuid NOT NULL,
        "ProjectId" uuid NOT NULL,
        "VersionName" character varying(500) NOT NULL,
        "ReleasedOn" date NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_project_releases" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_project_releases_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_project_releases_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE work_shifts (
        "Id" uuid NOT NULL,
        "ShiftDate" date NOT NULL,
        "ShiftTemplateId" uuid,
        "ShiftType" character varying(40) NOT NULL,
        "Status" character varying(40) NOT NULL,
        "StartUtc" timestamp with time zone NOT NULL,
        "EndUtc" timestamp with time zone NOT NULL,
        "BreakMinutes" integer NOT NULL,
        "OvertimeMinutes" integer NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_work_shifts" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_work_shifts_shift_templates_ShiftTemplateId" FOREIGN KEY ("ShiftTemplateId") REFERENCES shift_templates ("Id"),
        CONSTRAINT "FK_work_shifts_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE certifications (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "IssuingOrganization" character varying(500) NOT NULL,
        "CredentialId" character varying(500),
        "CredentialUrl" character varying(2000),
        "IssuedOn" date,
        "ExpiresOn" date,
        "ReminderDaysBefore" integer NOT NULL,
        "DocumentId" uuid,
        "SkillId" uuid,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_certifications" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_certifications_documents_DocumentId" FOREIGN KEY ("DocumentId") REFERENCES documents ("Id"),
        CONSTRAINT "FK_certifications_skills_SkillId" FOREIGN KEY ("SkillId") REFERENCES skills ("Id"),
        CONSTRAINT "FK_certifications_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE learning_roadmaps (
        "Id" uuid NOT NULL,
        "Title" character varying(500) NOT NULL,
        "Description" character varying(20000),
        "Kind" character varying(40) NOT NULL,
        "Status" character varying(40) NOT NULL,
        "StartDate" date,
        "TargetDate" date,
        "SkillId" uuid,
        "GoalId" uuid,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_learning_roadmaps" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_learning_roadmaps_goals_GoalId" FOREIGN KEY ("GoalId") REFERENCES goals ("Id"),
        CONSTRAINT "FK_learning_roadmaps_skills_SkillId" FOREIGN KEY ("SkillId") REFERENCES skills ("Id"),
        CONSTRAINT "FK_learning_roadmaps_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE skill_progress_logs (
        "Id" uuid NOT NULL,
        "SkillId" uuid NOT NULL,
        "Date" date NOT NULL,
        "Proficiency" integer NOT NULL,
        "Note" character varying(500),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_skill_progress_logs" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_skill_progress_logs_skills_SkillId" FOREIGN KEY ("SkillId") REFERENCES skills ("Id"),
        CONSTRAINT "FK_skill_progress_logs_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE salary_records (
        "Id" uuid NOT NULL,
        "EmploymentId" uuid NOT NULL,
        "Kind" character varying(40) NOT NULL,
        "EffectiveDate" date NOT NULL,
        "Title" character varying(500),
        "AnnualCtcMinor" bigint,
        "MonthlyNetMinor" bigint,
        "AmountMinor" bigint,
        "Currency" character varying(3) NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_salary_records" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_salary_records_employments_EmploymentId" FOREIGN KEY ("EmploymentId") REFERENCES employments ("Id"),
        CONSTRAINT "FK_salary_records_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE work_journal_entries (
        "Id" uuid NOT NULL,
        "Date" date NOT NULL,
        "EntryType" character varying(40) NOT NULL,
        "Title" character varying(500) NOT NULL,
        "Details" character varying(20000),
        "Impact" character varying(4000),
        "Tags" character varying(1000),
        "EmploymentId" uuid,
        "ProjectId" uuid,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_work_journal_entries" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_work_journal_entries_employments_EmploymentId" FOREIGN KEY ("EmploymentId") REFERENCES employments ("Id"),
        CONSTRAINT "FK_work_journal_entries_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_work_journal_entries_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE application_stage_changes (
        "Id" uuid NOT NULL,
        "JobApplicationId" uuid NOT NULL,
        "FromStage" character varying(40),
        "ToStage" character varying(40) NOT NULL,
        "ChangedAtUtc" timestamp with time zone NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_application_stage_changes" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_application_stage_changes_job_applications_JobApplicationId" FOREIGN KEY ("JobApplicationId") REFERENCES job_applications ("Id"),
        CONSTRAINT "FK_application_stage_changes_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE interviews (
        "Id" uuid NOT NULL,
        "JobApplicationId" uuid NOT NULL,
        "RoundName" character varying(500) NOT NULL,
        "RoundType" character varying(40) NOT NULL,
        "ScheduledAtUtc" timestamp with time zone NOT NULL,
        "DurationMinutes" integer NOT NULL,
        "Mode" character varying(40) NOT NULL,
        "MeetingLink" character varying(2000),
        "Interviewers" character varying(500),
        "PreparationNotes" character varying(20000),
        "Questions" character varying(20000),
        "Feedback" character varying(20000),
        "Outcome" character varying(40) NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_interviews" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_interviews_job_applications_JobApplicationId" FOREIGN KEY ("JobApplicationId") REFERENCES job_applications ("Id"),
        CONSTRAINT "FK_interviews_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE transactions (
        "Id" uuid NOT NULL,
        "TransactionType" character varying(40) NOT NULL,
        "Status" character varying(40) NOT NULL,
        "AmountMinor" bigint NOT NULL,
        "Currency" character varying(3) NOT NULL,
        "AccountId" uuid NOT NULL,
        "ToAccountId" uuid,
        "CategoryId" uuid,
        "OccurredAtUtc" timestamp with time zone NOT NULL,
        "Merchant" character varying(500),
        "PaymentMethod" character varying(40),
        "Notes" character varying(20000),
        "Tags" character varying(1000),
        "RecurringTransactionId" uuid,
        "SourceType" character varying(64),
        "SourceId" uuid,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_transactions" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_transactions_financial_accounts_AccountId" FOREIGN KEY ("AccountId") REFERENCES financial_accounts ("Id"),
        CONSTRAINT "FK_transactions_financial_accounts_ToAccountId" FOREIGN KEY ("ToAccountId") REFERENCES financial_accounts ("Id"),
        CONSTRAINT "FK_transactions_financial_categories_CategoryId" FOREIGN KEY ("CategoryId") REFERENCES financial_categories ("Id"),
        CONSTRAINT "FK_transactions_recurring_transactions_RecurringTransactionId" FOREIGN KEY ("RecurringTransactionId") REFERENCES recurring_transactions ("Id"),
        CONSTRAINT "FK_transactions_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE roadmap_topics (
        "Id" uuid NOT NULL,
        "RoadmapId" uuid NOT NULL,
        "ParentTopicId" uuid,
        "Title" character varying(500) NOT NULL,
        "Notes" character varying(20000),
        "Resources" character varying(20000),
        "EstimatedHours" numeric(18,4) NOT NULL,
        "Status" character varying(40) NOT NULL,
        "DueDate" date,
        "AssessmentScore" integer,
        "SortOrder" double precision NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_roadmap_topics" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_roadmap_topics_learning_roadmaps_RoadmapId" FOREIGN KEY ("RoadmapId") REFERENCES learning_roadmaps ("Id"),
        CONSTRAINT "FK_roadmap_topics_roadmap_topics_ParentTopicId" FOREIGN KEY ("ParentTopicId") REFERENCES roadmap_topics ("Id"),
        CONSTRAINT "FK_roadmap_topics_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE task_items (
        "Id" uuid NOT NULL,
        "Title" character varying(500) NOT NULL,
        "Description" character varying(20000),
        "Status" character varying(40) NOT NULL,
        "Priority" character varying(40) NOT NULL,
        "Kind" character varying(40) NOT NULL,
        "Category" character varying(500),
        "Tags" character varying(1000),
        "StartAtUtc" timestamp with time zone,
        "DueAtUtc" timestamp with time zone,
        "ReminderAtUtc" timestamp with time zone,
        "CompletedAtUtc" timestamp with time zone,
        "EstimatedMinutes" integer,
        "RecurrenceRule" character varying(500),
        "SortOrder" double precision NOT NULL,
        "ParentTaskId" uuid,
        "GoalId" uuid,
        "ProjectId" uuid,
        "JobApplicationId" uuid,
        "InterviewId" uuid,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_task_items" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_task_items_goals_GoalId" FOREIGN KEY ("GoalId") REFERENCES goals ("Id"),
        CONSTRAINT "FK_task_items_interviews_InterviewId" FOREIGN KEY ("InterviewId") REFERENCES interviews ("Id"),
        CONSTRAINT "FK_task_items_job_applications_JobApplicationId" FOREIGN KEY ("JobApplicationId") REFERENCES job_applications ("Id"),
        CONSTRAINT "FK_task_items_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_task_items_task_items_ParentTaskId" FOREIGN KEY ("ParentTaskId") REFERENCES task_items ("Id"),
        CONSTRAINT "FK_task_items_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE loan_payments (
        "Id" uuid NOT NULL,
        "LoanId" uuid NOT NULL,
        "DueDate" date NOT NULL,
        "PaidDate" date,
        "AmountMinor" bigint NOT NULL,
        "PrincipalComponentMinor" bigint NOT NULL,
        "InterestComponentMinor" bigint NOT NULL,
        "Status" character varying(40) NOT NULL,
        "TransactionId" uuid,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_loan_payments" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_loan_payments_loans_LoanId" FOREIGN KEY ("LoanId") REFERENCES loans ("Id"),
        CONSTRAINT "FK_loan_payments_transactions_TransactionId" FOREIGN KEY ("TransactionId") REFERENCES transactions ("Id"),
        CONSTRAINT "FK_loan_payments_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE savings_contributions (
        "Id" uuid NOT NULL,
        "SavingsGoalId" uuid NOT NULL,
        "AmountMinor" bigint NOT NULL,
        "Date" date NOT NULL,
        "TransactionId" uuid,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_savings_contributions" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_savings_contributions_savings_goals_SavingsGoalId" FOREIGN KEY ("SavingsGoalId") REFERENCES savings_goals ("Id"),
        CONSTRAINT "FK_savings_contributions_transactions_TransactionId" FOREIGN KEY ("TransactionId") REFERENCES transactions ("Id"),
        CONSTRAINT "FK_savings_contributions_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE study_sessions (
        "Id" uuid NOT NULL,
        "RoadmapId" uuid,
        "TopicId" uuid,
        "SkillId" uuid,
        "StartUtc" timestamp with time zone NOT NULL,
        "DurationMinutes" integer NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_study_sessions" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_study_sessions_learning_roadmaps_RoadmapId" FOREIGN KEY ("RoadmapId") REFERENCES learning_roadmaps ("Id"),
        CONSTRAINT "FK_study_sessions_roadmap_topics_TopicId" FOREIGN KEY ("TopicId") REFERENCES roadmap_topics ("Id"),
        CONSTRAINT "FK_study_sessions_skills_SkillId" FOREIGN KEY ("SkillId") REFERENCES skills ("Id"),
        CONSTRAINT "FK_study_sessions_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE calendar_events (
        "Id" uuid NOT NULL,
        "Title" character varying(500) NOT NULL,
        "Description" character varying(20000),
        "Location" character varying(500),
        "EventType" character varying(40) NOT NULL,
        "StartUtc" timestamp with time zone NOT NULL,
        "EndUtc" timestamp with time zone NOT NULL,
        "AllDay" boolean NOT NULL,
        "RecurrenceRule" character varying(500),
        "ReminderMinutesBefore" integer,
        "ColorHex" character varying(500),
        "TaskId" uuid,
        "LinkedEntityType" character varying(64),
        "LinkedEntityId" uuid,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_calendar_events" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_calendar_events_task_items_TaskId" FOREIGN KEY ("TaskId") REFERENCES task_items ("Id"),
        CONSTRAINT "FK_calendar_events_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE task_checklist_items (
        "Id" uuid NOT NULL,
        "TaskId" uuid NOT NULL,
        "Text" character varying(500) NOT NULL,
        "IsDone" boolean NOT NULL,
        "SortOrder" double precision NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_task_checklist_items" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_task_checklist_items_task_items_TaskId" FOREIGN KEY ("TaskId") REFERENCES task_items ("Id"),
        CONSTRAINT "FK_task_checklist_items_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE TABLE task_dependencies (
        "Id" uuid NOT NULL,
        "TaskId" uuid NOT NULL,
        "DependsOnTaskId" uuid NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_task_dependencies" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_task_dependencies_task_items_DependsOnTaskId" FOREIGN KEY ("DependsOnTaskId") REFERENCES task_items ("Id"),
        CONSTRAINT "FK_task_dependencies_task_items_TaskId" FOREIGN KEY ("TaskId") REFERENCES task_items ("Id"),
        CONSTRAINT "FK_task_dependencies_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_application_stage_changes_JobApplicationId" ON application_stage_changes ("JobApplicationId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_application_stage_changes_UserId_UpdatedAtUtc" ON application_stage_changes ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_audit_logs_UserId_OccurredAtUtc" ON audit_logs ("UserId", "OccurredAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_budgets_CategoryId" ON budgets ("CategoryId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_budgets_UserId_UpdatedAtUtc" ON budgets ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_calendar_events_TaskId" ON calendar_events ("TaskId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_calendar_events_UserId_StartUtc" ON calendar_events ("UserId", "StartUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_calendar_events_UserId_UpdatedAtUtc" ON calendar_events ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_certifications_DocumentId" ON certifications ("DocumentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_certifications_SkillId" ON certifications ("SkillId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_certifications_UserId_UpdatedAtUtc" ON certifications ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_companies_UserId_UpdatedAtUtc" ON companies ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_documents_PreviousVersionId" ON documents ("PreviousVersionId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_documents_UserId_UpdatedAtUtc" ON documents ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_employments_CompanyId" ON employments ("CompanyId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_employments_UserId_UpdatedAtUtc" ON employments ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_financial_accounts_UserId_UpdatedAtUtc" ON financial_accounts ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_financial_categories_ParentCategoryId" ON financial_categories ("ParentCategoryId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_financial_categories_UserId_UpdatedAtUtc" ON financial_categories ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_goal_milestones_GoalId" ON goal_milestones ("GoalId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_goal_milestones_UserId_UpdatedAtUtc" ON goal_milestones ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_goals_UserId_UpdatedAtUtc" ON goals ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_habit_logs_HabitId_Date" ON habit_logs ("HabitId", "Date");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_habit_logs_UserId_UpdatedAtUtc" ON habit_logs ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_habits_UserId_UpdatedAtUtc" ON habits ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_health_records_UserId_UpdatedAtUtc" ON health_records ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_holidays_UserId_UpdatedAtUtc" ON holidays ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE UNIQUE INDEX "IX_insights_UserId_DedupeKey" ON insights ("UserId", "DedupeKey");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_insights_UserId_UpdatedAtUtc" ON insights ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_interviews_JobApplicationId" ON interviews ("JobApplicationId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_interviews_UserId_ScheduledAtUtc" ON interviews ("UserId", "ScheduledAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_interviews_UserId_UpdatedAtUtc" ON interviews ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_investments_AccountId" ON investments ("AccountId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_investments_UserId_UpdatedAtUtc" ON investments ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_job_applications_CompanyId" ON job_applications ("CompanyId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_job_applications_ResumeDocumentId" ON job_applications ("ResumeDocumentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_job_applications_UserId_Stage" ON job_applications ("UserId", "Stage");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_job_applications_UserId_UpdatedAtUtc" ON job_applications ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_learning_roadmaps_GoalId" ON learning_roadmaps ("GoalId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_learning_roadmaps_SkillId" ON learning_roadmaps ("SkillId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_learning_roadmaps_UserId_UpdatedAtUtc" ON learning_roadmaps ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_leave_records_UserId_UpdatedAtUtc" ON leave_records ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_loan_payments_LoanId" ON loan_payments ("LoanId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_loan_payments_TransactionId" ON loan_payments ("TransactionId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_loan_payments_UserId_UpdatedAtUtc" ON loan_payments ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_loans_AccountId" ON loans ("AccountId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_loans_UserId_UpdatedAtUtc" ON loans ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_notes_UserId_UpdatedAtUtc" ON notes ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_notifications_UserId_ScheduledAtUtc" ON notifications ("UserId", "ScheduledAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_notifications_UserId_UpdatedAtUtc" ON notifications ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_project_milestones_ProjectId" ON project_milestones ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_project_milestones_UserId_UpdatedAtUtc" ON project_milestones ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_project_releases_ProjectId" ON project_releases ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_project_releases_UserId_UpdatedAtUtc" ON project_releases ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_projects_UserId_UpdatedAtUtc" ON projects ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_recurring_transactions_AccountId" ON recurring_transactions ("AccountId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_recurring_transactions_CategoryId" ON recurring_transactions ("CategoryId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_recurring_transactions_ToAccountId" ON recurring_transactions ("ToAccountId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_recurring_transactions_UserId_UpdatedAtUtc" ON recurring_transactions ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE UNIQUE INDEX "IX_refresh_tokens_TokenHash" ON refresh_tokens ("TokenHash");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_refresh_tokens_UserId_FamilyId" ON refresh_tokens ("UserId", "FamilyId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_reminders_UserId_UpdatedAtUtc" ON reminders ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_roadmap_topics_ParentTopicId" ON roadmap_topics ("ParentTopicId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_roadmap_topics_RoadmapId" ON roadmap_topics ("RoadmapId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_roadmap_topics_UserId_UpdatedAtUtc" ON roadmap_topics ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_salary_records_EmploymentId" ON salary_records ("EmploymentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_salary_records_UserId_UpdatedAtUtc" ON salary_records ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_savings_contributions_SavingsGoalId" ON savings_contributions ("SavingsGoalId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_savings_contributions_TransactionId" ON savings_contributions ("TransactionId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_savings_contributions_UserId_UpdatedAtUtc" ON savings_contributions ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_savings_goals_LinkedAccountId" ON savings_goals ("LinkedAccountId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_savings_goals_UserId_UpdatedAtUtc" ON savings_goals ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_shift_templates_UserId_UpdatedAtUtc" ON shift_templates ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_skill_progress_logs_SkillId" ON skill_progress_logs ("SkillId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_skill_progress_logs_UserId_UpdatedAtUtc" ON skill_progress_logs ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_skills_UserId_UpdatedAtUtc" ON skills ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_study_sessions_RoadmapId" ON study_sessions ("RoadmapId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_study_sessions_SkillId" ON study_sessions ("SkillId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_study_sessions_TopicId" ON study_sessions ("TopicId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_study_sessions_UserId_UpdatedAtUtc" ON study_sessions ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_subscriptions_AccountId" ON subscriptions ("AccountId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_subscriptions_CategoryId" ON subscriptions ("CategoryId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_subscriptions_UserId_UpdatedAtUtc" ON subscriptions ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE UNIQUE INDEX "IX_sync_changes_UserId_ClientMutationId" ON sync_changes ("UserId", "ClientMutationId") WHERE "ClientMutationId" IS NOT NULL;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_sync_changes_UserId_Sequence" ON sync_changes ("UserId", "Sequence");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_task_checklist_items_TaskId" ON task_checklist_items ("TaskId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_task_checklist_items_UserId_UpdatedAtUtc" ON task_checklist_items ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_task_dependencies_DependsOnTaskId" ON task_dependencies ("DependsOnTaskId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_task_dependencies_TaskId" ON task_dependencies ("TaskId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_task_dependencies_UserId_UpdatedAtUtc" ON task_dependencies ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_task_items_GoalId" ON task_items ("GoalId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_task_items_InterviewId" ON task_items ("InterviewId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_task_items_JobApplicationId" ON task_items ("JobApplicationId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_task_items_ParentTaskId" ON task_items ("ParentTaskId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_task_items_ProjectId" ON task_items ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_task_items_UserId_Status_DueAtUtc" ON task_items ("UserId", "Status", "DueAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_task_items_UserId_UpdatedAtUtc" ON task_items ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_transactions_AccountId" ON transactions ("AccountId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_transactions_CategoryId" ON transactions ("CategoryId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_transactions_RecurringTransactionId" ON transactions ("RecurringTransactionId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_transactions_ToAccountId" ON transactions ("ToAccountId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_transactions_UserId_OccurredAtUtc" ON transactions ("UserId", "OccurredAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE UNIQUE INDEX "IX_transactions_UserId_SourceType_SourceId" ON transactions ("UserId", "SourceType", "SourceId") WHERE "SourceId" IS NOT NULL AND "IsDeleted" = FALSE;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_transactions_UserId_UpdatedAtUtc" ON transactions ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE UNIQUE INDEX "IX_user_preferences_UserId" ON user_preferences ("UserId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE UNIQUE INDEX "IX_users_NormalizedEmail" ON users ("NormalizedEmail");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_work_journal_entries_EmploymentId" ON work_journal_entries ("EmploymentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_work_journal_entries_ProjectId" ON work_journal_entries ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_work_journal_entries_UserId_UpdatedAtUtc" ON work_journal_entries ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_work_shifts_ShiftTemplateId" ON work_shifts ("ShiftTemplateId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_work_shifts_UserId_ShiftDate" ON work_shifts ("UserId", "ShiftDate");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    CREATE INDEX "IX_work_shifts_UserId_UpdatedAtUtc" ON work_shifts ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124121627_InitialSchema') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261124121627_InitialSchema', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124182904_ShiftRoutines') THEN
    ALTER TABLE health_records ADD "Interruptions" integer;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124182904_ShiftRoutines') THEN
    ALTER TABLE health_records ADD "Source" character varying(40) NOT NULL DEFAULT 'Manual';
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124182904_ShiftRoutines') THEN
    ALTER TABLE goals ADD "TargetMetric" character varying(40);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124182904_ShiftRoutines') THEN
    ALTER TABLE goals ADD "TargetValue" numeric(18,4);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124182904_ShiftRoutines') THEN
    ALTER TABLE calendar_events ADD "IsUserEdited" boolean NOT NULL DEFAULT FALSE;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124182904_ShiftRoutines') THEN
    ALTER TABLE calendar_events ADD "RoutineDate" date;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124182904_ShiftRoutines') THEN
    ALTER TABLE calendar_events ADD "RoutineItemId" uuid;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124182904_ShiftRoutines') THEN
    ALTER TABLE calendar_events ADD "RoutineKind" character varying(40);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124182904_ShiftRoutines') THEN
    ALTER TABLE calendar_events ADD "RoutineShiftId" uuid;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124182904_ShiftRoutines') THEN
    CREATE TABLE routine_templates (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "AppliesTo" character varying(40) NOT NULL,
        "ShiftTemplateId" uuid,
        "IsActive" boolean NOT NULL,
        "MinSleepMinutes" integer NOT NULL,
        "RecoveryBufferMinutes" integer NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_routine_templates" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_routine_templates_shift_templates_ShiftTemplateId" FOREIGN KEY ("ShiftTemplateId") REFERENCES shift_templates ("Id"),
        CONSTRAINT "FK_routine_templates_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124182904_ShiftRoutines') THEN
    CREATE TABLE routine_items (
        "Id" uuid NOT NULL,
        "RoutineTemplateId" uuid NOT NULL,
        "Title" character varying(500) NOT NULL,
        "Kind" character varying(40) NOT NULL,
        "Anchor" character varying(40) NOT NULL,
        "OffsetMinutes" integer NOT NULL,
        "DurationMinutes" integer NOT NULL,
        "ReminderMinutesBefore" integer,
        "SortOrder" double precision NOT NULL,
        "IsActive" boolean NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_routine_items" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_routine_items_routine_templates_RoutineTemplateId" FOREIGN KEY ("RoutineTemplateId") REFERENCES routine_templates ("Id"),
        CONSTRAINT "FK_routine_items_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124182904_ShiftRoutines') THEN
    CREATE INDEX "IX_calendar_events_UserId_RoutineDate" ON calendar_events ("UserId", "RoutineDate");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124182904_ShiftRoutines') THEN
    CREATE INDEX "IX_calendar_events_UserId_RoutineShiftId" ON calendar_events ("UserId", "RoutineShiftId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124182904_ShiftRoutines') THEN
    CREATE INDEX "IX_routine_items_RoutineTemplateId" ON routine_items ("RoutineTemplateId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124182904_ShiftRoutines') THEN
    CREATE INDEX "IX_routine_items_UserId_UpdatedAtUtc" ON routine_items ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124182904_ShiftRoutines') THEN
    CREATE INDEX "IX_routine_templates_ShiftTemplateId" ON routine_templates ("ShiftTemplateId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124182904_ShiftRoutines') THEN
    CREATE INDEX "IX_routine_templates_UserId_UpdatedAtUtc" ON routine_templates ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124182904_ShiftRoutines') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261124182904_ShiftRoutines', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124184048_EnergyAndWeight') THEN
    CREATE TABLE energy_check_ins (
        "Id" uuid NOT NULL,
        "AtUtc" timestamp with time zone NOT NULL,
        "Level" integer NOT NULL,
        "Context" character varying(40) NOT NULL,
        "WorkShiftId" uuid,
        "Note" character varying(500),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_energy_check_ins" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_energy_check_ins_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124184048_EnergyAndWeight') THEN
    CREATE INDEX "IX_energy_check_ins_UserId_AtUtc" ON energy_check_ins ("UserId", "AtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124184048_EnergyAndWeight') THEN
    CREATE INDEX "IX_energy_check_ins_UserId_UpdatedAtUtc" ON energy_check_ins ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124184048_EnergyAndWeight') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261124184048_EnergyAndWeight', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124184850_CloseOut') THEN
    CREATE TABLE day_close_outs (
        "Id" uuid NOT NULL,
        "Date" date NOT NULL,
        "WorkShiftId" uuid,
        "CompletedAtUtc" timestamp with time zone NOT NULL,
        "ExpensesLogged" integer NOT NULL,
        "DraftsConfirmed" integer NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_day_close_outs" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_day_close_outs_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124184850_CloseOut') THEN
    CREATE TABLE routine_logs (
        "Id" uuid NOT NULL,
        "Date" date NOT NULL,
        "CalendarEventId" uuid,
        "RoutineItemId" uuid,
        "Kind" character varying(40) NOT NULL,
        "Title" character varying(500) NOT NULL,
        "Status" character varying(40) NOT NULL,
        "PlannedMinutes" integer NOT NULL,
        "ActualMinutes" integer,
        "PlannedStartUtc" timestamp with time zone,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_routine_logs" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_routine_logs_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124184850_CloseOut') THEN
    CREATE INDEX "IX_day_close_outs_UserId_Date" ON day_close_outs ("UserId", "Date");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124184850_CloseOut') THEN
    CREATE INDEX "IX_day_close_outs_UserId_UpdatedAtUtc" ON day_close_outs ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124184850_CloseOut') THEN
    CREATE INDEX "IX_routine_logs_UserId_Date" ON routine_logs ("UserId", "Date");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124184850_CloseOut') THEN
    CREATE INDEX "IX_routine_logs_UserId_UpdatedAtUtc" ON routine_logs ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124184850_CloseOut') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261124184850_CloseOut', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124185926_PassiveSignals') THEN
    CREATE TABLE signal_days (
        "Id" uuid NOT NULL,
        "Date" date NOT NULL,
        "IsApproximate" boolean NOT NULL,
        "ScreenOnMinutes" integer,
        "UnlockCount" integer,
        "LongestFreeStartUtc" timestamp with time zone,
        "LongestFreeEndUtc" timestamp with time zone,
        "LongestFreeMinutes" integer,
        "FirstUnlockAfterFreeUtc" timestamp with time zone,
        "SleepEstimateStartUtc" timestamp with time zone,
        "SleepEstimateEndUtc" timestamp with time zone,
        "WakeUnlockUtc" timestamp with time zone,
        "LateNightScreenMinutes" integer,
        "DistractionMinutes" integer,
        "StudyAppMinutes" integer,
        "DistractionDuringStudyMinutes" integer,
        "StudyAppDuringStudyMinutes" integer,
        "DoomscrollSessions" integer,
        "Steps" integer,
        "LongestStillOnShiftMinutes" integer,
        "WorkplaceArrivalUtc" timestamp with time zone,
        "WorkplaceDepartureUtc" timestamp with time zone,
        "NotificationsByHour" character varying(500),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_signal_days" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_signal_days_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124185926_PassiveSignals') THEN
    CREATE UNIQUE INDEX "IX_signal_days_UserId_Date" ON signal_days ("UserId", "Date") WHERE "IsDeleted" = FALSE;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124185926_PassiveSignals') THEN
    CREATE INDEX "IX_signal_days_UserId_UpdatedAtUtc" ON signal_days ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124185926_PassiveSignals') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261124185926_PassiveSignals', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124191254_PaymentDrafts') THEN
    CREATE TABLE transaction_drafts (
        "Id" uuid NOT NULL,
        "Status" character varying(40) NOT NULL,
        "Direction" character varying(40) NOT NULL,
        "Kind" character varying(40) NOT NULL,
        "AmountMinor" bigint NOT NULL,
        "Currency" character varying(3) NOT NULL,
        "Merchant" character varying(500),
        "OccurredAtUtc" timestamp with time zone NOT NULL,
        "SourceApp" character varying(500),
        "DedupeKey" character varying(500) NOT NULL,
        "TransactionId" uuid,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_transaction_drafts" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_transaction_drafts_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124191254_PaymentDrafts') THEN
    CREATE INDEX "IX_transaction_drafts_UserId_Status_OccurredAtUtc" ON transaction_drafts ("UserId", "Status", "OccurredAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124191254_PaymentDrafts') THEN
    CREATE INDEX "IX_transaction_drafts_UserId_UpdatedAtUtc" ON transaction_drafts ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261124191254_PaymentDrafts') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261124191254_PaymentDrafts', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125031235_PlanningAndForecast') THEN
    CREATE TABLE planning_profiles (
        "Id" uuid NOT NULL,
        "SleepTargetMinutes" integer NOT NULL,
        "CommuteMinutes" integer,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_planning_profiles" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_planning_profiles_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125031235_PlanningAndForecast') THEN
    CREATE INDEX "IX_planning_profiles_UserId_UpdatedAtUtc" ON planning_profiles ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125031235_PlanningAndForecast') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261125031235_PlanningAndForecast', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125032634_Commitments') THEN
    ALTER TABLE task_items ADD "CommitmentId" uuid;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125032634_Commitments') THEN
    ALTER TABLE study_sessions ADD "CommitmentId" uuid;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125032634_Commitments') THEN
    ALTER TABLE routine_items ADD "CommitmentId" uuid;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125032634_Commitments') THEN
    CREATE TABLE commitments (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Kind" character varying(40) NOT NULL,
        "WeeklyMinutes" integer NOT NULL,
        "IsActive" boolean NOT NULL,
        "GoalId" uuid,
        "RoadmapId" uuid,
        "SkillId" uuid,
        "ProjectId" uuid,
        "ColorHex" character varying(500),
        "SortOrder" double precision NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_commitments" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_commitments_goals_GoalId" FOREIGN KEY ("GoalId") REFERENCES goals ("Id"),
        CONSTRAINT "FK_commitments_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125032634_Commitments') THEN
    CREATE INDEX "IX_task_items_CommitmentId" ON task_items ("CommitmentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125032634_Commitments') THEN
    CREATE INDEX "IX_study_sessions_CommitmentId" ON study_sessions ("CommitmentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125032634_Commitments') THEN
    CREATE INDEX "IX_routine_items_CommitmentId" ON routine_items ("CommitmentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125032634_Commitments') THEN
    CREATE INDEX "IX_commitments_GoalId" ON commitments ("GoalId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125032634_Commitments') THEN
    CREATE INDEX "IX_commitments_UserId_UpdatedAtUtc" ON commitments ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125032634_Commitments') THEN
    ALTER TABLE routine_items ADD CONSTRAINT "FK_routine_items_commitments_CommitmentId" FOREIGN KEY ("CommitmentId") REFERENCES commitments ("Id");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125032634_Commitments') THEN
    ALTER TABLE study_sessions ADD CONSTRAINT "FK_study_sessions_commitments_CommitmentId" FOREIGN KEY ("CommitmentId") REFERENCES commitments ("Id");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125032634_Commitments') THEN
    ALTER TABLE task_items ADD CONSTRAINT "FK_task_items_commitments_CommitmentId" FOREIGN KEY ("CommitmentId") REFERENCES commitments ("Id");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125032634_Commitments') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261125032634_Commitments', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE TABLE exams (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "ExamDate" date NOT NULL,
        "Status" character varying(40) NOT NULL,
        "RoadmapId" uuid,
        "TargetScore" numeric(18,4),
        "MaxScore" numeric(18,4),
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_exams" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_exams_learning_roadmaps_RoadmapId" FOREIGN KEY ("RoadmapId") REFERENCES learning_roadmaps ("Id"),
        CONSTRAINT "FK_exams_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE TABLE mock_tests (
        "Id" uuid NOT NULL,
        "ExamId" uuid NOT NULL,
        "TakenOn" date NOT NULL,
        "Score" numeric(18,4) NOT NULL,
        "MaxScore" numeric(18,4) NOT NULL,
        "DurationMinutes" integer,
        "WeakTopics" character varying(500),
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_mock_tests" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_mock_tests_exams_ExamId" FOREIGN KEY ("ExamId") REFERENCES exams ("Id"),
        CONSTRAINT "FK_mock_tests_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE TABLE review_decks (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Description" character varying(20000),
        "Kind" character varying(40) NOT NULL,
        "ExamId" uuid,
        "SkillId" uuid,
        "RoadmapId" uuid,
        "JobApplicationId" uuid,
        "IsArchived" boolean NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_review_decks" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_review_decks_exams_ExamId" FOREIGN KEY ("ExamId") REFERENCES exams ("Id"),
        CONSTRAINT "FK_review_decks_job_applications_JobApplicationId" FOREIGN KEY ("JobApplicationId") REFERENCES job_applications ("Id"),
        CONSTRAINT "FK_review_decks_learning_roadmaps_RoadmapId" FOREIGN KEY ("RoadmapId") REFERENCES learning_roadmaps ("Id"),
        CONSTRAINT "FK_review_decks_skills_SkillId" FOREIGN KEY ("SkillId") REFERENCES skills ("Id"),
        CONSTRAINT "FK_review_decks_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE TABLE syllabus_topics (
        "Id" uuid NOT NULL,
        "ExamId" uuid NOT NULL,
        "ParentTopicId" uuid,
        "Title" character varying(500) NOT NULL,
        "MarksWeight" integer NOT NULL,
        "Status" character varying(40) NOT NULL,
        "CoveredOn" date,
        "SortOrder" double precision NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_syllabus_topics" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_syllabus_topics_exams_ExamId" FOREIGN KEY ("ExamId") REFERENCES exams ("Id"),
        CONSTRAINT "FK_syllabus_topics_syllabus_topics_ParentTopicId" FOREIGN KEY ("ParentTopicId") REFERENCES syllabus_topics ("Id"),
        CONSTRAINT "FK_syllabus_topics_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE TABLE review_cards (
        "Id" uuid NOT NULL,
        "DeckId" uuid NOT NULL,
        "Topic" character varying(500),
        "Question" character varying(500) NOT NULL,
        "Answer" character varying(500),
        "Tags" character varying(1000),
        "SyllabusTopicId" uuid,
        "Source" character varying(40) NOT NULL,
        "Year" integer,
        "Repetitions" integer NOT NULL,
        "IntervalDays" integer NOT NULL,
        "EasePermille" integer NOT NULL,
        "Lapses" integer NOT NULL,
        "DueDate" date NOT NULL,
        "LastReviewedOn" date,
        "IsSuspended" boolean NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_review_cards" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_review_cards_review_decks_DeckId" FOREIGN KEY ("DeckId") REFERENCES review_decks ("Id"),
        CONSTRAINT "FK_review_cards_syllabus_topics_SyllabusTopicId" FOREIGN KEY ("SyllabusTopicId") REFERENCES syllabus_topics ("Id"),
        CONSTRAINT "FK_review_cards_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE TABLE card_reviews (
        "Id" uuid NOT NULL,
        "CardId" uuid NOT NULL,
        "DeckId" uuid,
        "SyllabusTopicId" uuid,
        "ReviewedAtUtc" timestamp with time zone NOT NULL,
        "Grade" integer NOT NULL,
        "DurationSeconds" integer,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_card_reviews" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_card_reviews_review_cards_CardId" FOREIGN KEY ("CardId") REFERENCES review_cards ("Id"),
        CONSTRAINT "FK_card_reviews_review_decks_DeckId" FOREIGN KEY ("DeckId") REFERENCES review_decks ("Id"),
        CONSTRAINT "FK_card_reviews_syllabus_topics_SyllabusTopicId" FOREIGN KEY ("SyllabusTopicId") REFERENCES syllabus_topics ("Id"),
        CONSTRAINT "FK_card_reviews_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE INDEX "IX_card_reviews_CardId" ON card_reviews ("CardId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE INDEX "IX_card_reviews_DeckId" ON card_reviews ("DeckId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE INDEX "IX_card_reviews_SyllabusTopicId" ON card_reviews ("SyllabusTopicId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE INDEX "IX_card_reviews_UserId_ReviewedAtUtc" ON card_reviews ("UserId", "ReviewedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE INDEX "IX_card_reviews_UserId_UpdatedAtUtc" ON card_reviews ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE INDEX "IX_exams_RoadmapId" ON exams ("RoadmapId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE INDEX "IX_exams_UserId_UpdatedAtUtc" ON exams ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE INDEX "IX_mock_tests_ExamId" ON mock_tests ("ExamId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE INDEX "IX_mock_tests_UserId_UpdatedAtUtc" ON mock_tests ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE INDEX "IX_review_cards_DeckId" ON review_cards ("DeckId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE INDEX "IX_review_cards_SyllabusTopicId" ON review_cards ("SyllabusTopicId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE INDEX "IX_review_cards_UserId_DueDate" ON review_cards ("UserId", "DueDate");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE INDEX "IX_review_cards_UserId_UpdatedAtUtc" ON review_cards ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE INDEX "IX_review_decks_ExamId" ON review_decks ("ExamId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE INDEX "IX_review_decks_JobApplicationId" ON review_decks ("JobApplicationId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE INDEX "IX_review_decks_RoadmapId" ON review_decks ("RoadmapId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE INDEX "IX_review_decks_SkillId" ON review_decks ("SkillId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE INDEX "IX_review_decks_UserId_UpdatedAtUtc" ON review_decks ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE INDEX "IX_syllabus_topics_ExamId" ON syllabus_topics ("ExamId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE INDEX "IX_syllabus_topics_ParentTopicId" ON syllabus_topics ("ParentTopicId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    CREATE INDEX "IX_syllabus_topics_UserId_UpdatedAtUtc" ON syllabus_topics ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125033619_RevisionEngine') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261125033619_RevisionEngine', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125034959_SafeToSpend') THEN
    ALTER TABLE subscriptions ADD "Kind" character varying(40) NOT NULL DEFAULT 'Subscription';
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125034959_SafeToSpend') THEN
    ALTER TABLE subscriptions ADD "LastPaidOn" date;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125034959_SafeToSpend') THEN
    ALTER TABLE subscriptions ADD "ValidityDays" integer;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125034959_SafeToSpend') THEN
    ALTER TABLE planning_profiles ADD "PaydayDayOfMonth" integer;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125034959_SafeToSpend') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261125034959_SafeToSpend', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    ALTER TABLE task_items ADD "AcceptanceCriteria" character varying(20000);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    ALTER TABLE task_items ADD "ActualMinutes" integer;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    ALTER TABLE task_items ADD "DevStage" character varying(40);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    ALTER TABLE task_items ADD "ReleaseId" uuid;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    ALTER TABLE projects ADD "Category" character varying(500);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    ALTER TABLE projects ADD "ColorHex" character varying(500);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    ALTER TABLE projects ADD "CurrentVersion" character varying(500);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    ALTER TABLE projects ADD "GoalId" uuid;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    ALTER TABLE projects ADD "LogoDocumentId" uuid;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    ALTER TABLE projects ADD "Priority" character varying(40) NOT NULL DEFAULT 'Medium';
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    ALTER TABLE projects ADD "ProjectType" character varying(40) NOT NULL DEFAULT 'Other';
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    ALTER TABLE notes ADD "KnowledgeType" character varying(40);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    ALTER TABLE notes ADD "ProjectId" uuid;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    ALTER TABLE notes ADD "SourceUrl" character varying(2000);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE TABLE code_snippets (
        "Id" uuid NOT NULL,
        "Title" character varying(500) NOT NULL,
        "Description" character varying(20000),
        "Language" character varying(500) NOT NULL,
        "Category" character varying(500),
        "Tags" character varying(1000),
        "IsFavorite" boolean NOT NULL,
        "UsageExample" character varying(20000),
        "ProjectId" uuid,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_code_snippets" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_code_snippets_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_code_snippets_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE TABLE project_environments (
        "Id" uuid NOT NULL,
        "ProjectId" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Kind" character varying(40) NOT NULL,
        "Url" character varying(2000),
        "Branch" character varying(500),
        "Notes" character varying(20000),
        "SortOrder" double precision NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_project_environments" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_project_environments_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_project_environments_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE TABLE snippet_files (
        "Id" uuid NOT NULL,
        "SnippetId" uuid NOT NULL,
        "FileName" character varying(500) NOT NULL,
        "Language" character varying(500),
        "Content" character varying(200000) NOT NULL,
        "SortOrder" double precision NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_snippet_files" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_snippet_files_code_snippets_SnippetId" FOREIGN KEY ("SnippetId") REFERENCES code_snippets ("Id"),
        CONSTRAINT "FK_snippet_files_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE TABLE dev_issues (
        "Id" uuid NOT NULL,
        "ProjectId" uuid NOT NULL,
        "Title" character varying(500) NOT NULL,
        "Description" character varying(20000),
        "Severity" character varying(40) NOT NULL,
        "Priority" character varying(40) NOT NULL,
        "Status" character varying(40) NOT NULL,
        "EnvironmentId" uuid,
        "EnvironmentText" character varying(500),
        "AffectedVersion" character varying(500),
        "FixedVersion" character varying(500),
        "FixedInReleaseId" uuid,
        "StepsToReproduce" character varying(20000),
        "ExpectedBehavior" character varying(20000),
        "ActualBehavior" character varying(20000),
        "ErrorLog" character varying(100000),
        "RootCause" character varying(20000),
        "Resolution" character varying(20000),
        "RelatedRefs" character varying(4000),
        "Tags" character varying(1000),
        "TaskItemId" uuid,
        "ReportedAtUtc" timestamp with time zone NOT NULL,
        "ResolvedAtUtc" timestamp with time zone,
        "ClosedAtUtc" timestamp with time zone,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_dev_issues" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_dev_issues_project_environments_EnvironmentId" FOREIGN KEY ("EnvironmentId") REFERENCES project_environments ("Id"),
        CONSTRAINT "FK_dev_issues_project_releases_FixedInReleaseId" FOREIGN KEY ("FixedInReleaseId") REFERENCES project_releases ("Id"),
        CONSTRAINT "FK_dev_issues_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_dev_issues_task_items_TaskItemId" FOREIGN KEY ("TaskItemId") REFERENCES task_items ("Id"),
        CONSTRAINT "FK_dev_issues_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE TABLE snippet_revisions (
        "Id" uuid NOT NULL,
        "SnippetId" uuid NOT NULL,
        "SnippetFileId" uuid NOT NULL,
        "FileName" character varying(500) NOT NULL,
        "Content" character varying(200000) NOT NULL,
        "CapturedAtUtc" timestamp with time zone NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_snippet_revisions" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_snippet_revisions_code_snippets_SnippetId" FOREIGN KEY ("SnippetId") REFERENCES code_snippets ("Id"),
        CONSTRAINT "FK_snippet_revisions_snippet_files_SnippetFileId" FOREIGN KEY ("SnippetFileId") REFERENCES snippet_files ("Id"),
        CONSTRAINT "FK_snippet_revisions_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE INDEX "IX_task_items_ReleaseId" ON task_items ("ReleaseId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE INDEX "IX_task_items_UserId_ProjectId_DevStage" ON task_items ("UserId", "ProjectId", "DevStage");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE INDEX "IX_projects_GoalId" ON projects ("GoalId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE INDEX "IX_projects_LogoDocumentId" ON projects ("LogoDocumentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE INDEX "IX_notes_ProjectId" ON notes ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE INDEX "IX_code_snippets_ProjectId" ON code_snippets ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE INDEX "IX_code_snippets_UserId_UpdatedAtUtc" ON code_snippets ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE INDEX "IX_dev_issues_EnvironmentId" ON dev_issues ("EnvironmentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE INDEX "IX_dev_issues_FixedInReleaseId" ON dev_issues ("FixedInReleaseId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE INDEX "IX_dev_issues_ProjectId" ON dev_issues ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE INDEX "IX_dev_issues_TaskItemId" ON dev_issues ("TaskItemId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE INDEX "IX_dev_issues_UserId_ProjectId_Status" ON dev_issues ("UserId", "ProjectId", "Status");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE INDEX "IX_dev_issues_UserId_UpdatedAtUtc" ON dev_issues ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE INDEX "IX_project_environments_ProjectId" ON project_environments ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE INDEX "IX_project_environments_UserId_UpdatedAtUtc" ON project_environments ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE INDEX "IX_snippet_files_SnippetId" ON snippet_files ("SnippetId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE INDEX "IX_snippet_files_UserId_UpdatedAtUtc" ON snippet_files ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE INDEX "IX_snippet_revisions_SnippetFileId" ON snippet_revisions ("SnippetFileId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE INDEX "IX_snippet_revisions_SnippetId" ON snippet_revisions ("SnippetId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    CREATE INDEX "IX_snippet_revisions_UserId_UpdatedAtUtc" ON snippet_revisions ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    ALTER TABLE notes ADD CONSTRAINT "FK_notes_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    ALTER TABLE projects ADD CONSTRAINT "FK_projects_documents_LogoDocumentId" FOREIGN KEY ("LogoDocumentId") REFERENCES documents ("Id");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    ALTER TABLE projects ADD CONSTRAINT "FK_projects_goals_GoalId" FOREIGN KEY ("GoalId") REFERENCES goals ("Id");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    ALTER TABLE task_items ADD CONSTRAINT "FK_task_items_project_releases_ReleaseId" FOREIGN KEY ("ReleaseId") REFERENCES project_releases ("Id");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125061645_DevDeskFoundation') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261125061645_DevDeskFoundation', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125073536_ReleaseManagement') THEN
    ALTER TABLE project_releases ADD "BreakingChanges" character varying(4000);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125073536_ReleaseManagement') THEN
    ALTER TABLE project_releases ADD "Changelog" character varying(50000);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125073536_ReleaseManagement') THEN
    ALTER TABLE project_releases ADD "GitHubReleaseUrl" character varying(2000);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125073536_ReleaseManagement') THEN
    ALTER TABLE project_releases ADD "KnownIssues" character varying(4000);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125073536_ReleaseManagement') THEN
    ALTER TABLE project_releases ADD "PublishedAtUtc" timestamp with time zone;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125073536_ReleaseManagement') THEN
    ALTER TABLE project_releases ADD "ReleaseType" character varying(40);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125073536_ReleaseManagement') THEN
    ALTER TABLE project_releases ADD "Status" character varying(40) NOT NULL DEFAULT 'Released';
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125073536_ReleaseManagement') THEN
    ALTER TABLE project_releases ADD "Title" character varying(500);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125073536_ReleaseManagement') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261125073536_ReleaseManagement', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125074641_Deployments') THEN
    CREATE TABLE deployments (
        "Id" uuid NOT NULL,
        "ProjectId" uuid NOT NULL,
        "ReleaseId" uuid,
        "EnvironmentId" uuid,
        "EnvironmentKind" character varying(40) NOT NULL,
        "VersionName" character varying(500) NOT NULL,
        "Branch" character varying(500),
        "CommitRef" character varying(500),
        "Status" character varying(40) NOT NULL,
        "ScheduledAtUtc" timestamp with time zone,
        "DeployedAtUtc" timestamp with time zone,
        "FinishedAtUtc" timestamp with time zone,
        "ReleaseNotes" character varying(20000),
        "MigrationChecklist" character varying(4000),
        "PreDeployChecklist" character varying(4000),
        "PostDeployChecklist" character varying(4000),
        "RollbackInstructions" character varying(20000),
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_deployments" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_deployments_project_environments_EnvironmentId" FOREIGN KEY ("EnvironmentId") REFERENCES project_environments ("Id"),
        CONSTRAINT "FK_deployments_project_releases_ReleaseId" FOREIGN KEY ("ReleaseId") REFERENCES project_releases ("Id"),
        CONSTRAINT "FK_deployments_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_deployments_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125074641_Deployments') THEN
    CREATE INDEX "IX_deployments_EnvironmentId" ON deployments ("EnvironmentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125074641_Deployments') THEN
    CREATE INDEX "IX_deployments_ProjectId" ON deployments ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125074641_Deployments') THEN
    CREATE INDEX "IX_deployments_ReleaseId" ON deployments ("ReleaseId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125074641_Deployments') THEN
    CREATE INDEX "IX_deployments_UserId_ProjectId_ScheduledAtUtc" ON deployments ("UserId", "ProjectId", "ScheduledAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125074641_Deployments') THEN
    CREATE INDEX "IX_deployments_UserId_UpdatedAtUtc" ON deployments ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125074641_Deployments') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261125074641_Deployments', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125075441_DevTimeTracking') THEN
    CREATE TABLE dev_time_entries (
        "Id" uuid NOT NULL,
        "ProjectId" uuid NOT NULL,
        "TaskItemId" uuid,
        "Description" character varying(20000),
        "State" character varying(40) NOT NULL,
        "StartedAtUtc" timestamp with time zone NOT NULL,
        "LastResumedAtUtc" timestamp with time zone,
        "StoppedAtUtc" timestamp with time zone,
        "AccumulatedSeconds" bigint NOT NULL,
        "IsManual" boolean NOT NULL,
        "IsBillable" boolean NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_dev_time_entries" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_dev_time_entries_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_dev_time_entries_task_items_TaskItemId" FOREIGN KEY ("TaskItemId") REFERENCES task_items ("Id"),
        CONSTRAINT "FK_dev_time_entries_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125075441_DevTimeTracking') THEN
    CREATE INDEX "IX_dev_time_entries_ProjectId" ON dev_time_entries ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125075441_DevTimeTracking') THEN
    CREATE INDEX "IX_dev_time_entries_TaskItemId" ON dev_time_entries ("TaskItemId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125075441_DevTimeTracking') THEN
    CREATE INDEX "IX_dev_time_entries_UserId_StartedAtUtc" ON dev_time_entries ("UserId", "StartedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125075441_DevTimeTracking') THEN
    CREATE INDEX "IX_dev_time_entries_UserId_State" ON dev_time_entries ("UserId", "State");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125075441_DevTimeTracking') THEN
    CREATE INDEX "IX_dev_time_entries_UserId_UpdatedAtUtc" ON dev_time_entries ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125075441_DevTimeTracking') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261125075441_DevTimeTracking', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125084122_ApiWorkspace') THEN
    ALTER TABLE notifications ALTER COLUMN "Body" TYPE character varying(200000);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125084122_ApiWorkspace') THEN
    CREATE TABLE api_collections (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Description" character varying(20000),
        "ProjectId" uuid,
        "AuthType" character varying(40) NOT NULL,
        "AuthKeyName" character varying(500),
        "AuthValue" character varying(2000),
        "SortOrder" double precision NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_api_collections" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_api_collections_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_api_collections_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125084122_ApiWorkspace') THEN
    CREATE TABLE api_environments (
        "Id" uuid NOT NULL,
        "CollectionId" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Kind" character varying(40) NOT NULL,
        "Variables" character varying(20000),
        "SecretNames" character varying(4000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_api_environments" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_api_environments_api_collections_CollectionId" FOREIGN KEY ("CollectionId") REFERENCES api_collections ("Id"),
        CONSTRAINT "FK_api_environments_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125084122_ApiWorkspace') THEN
    CREATE TABLE api_requests (
        "Id" uuid NOT NULL,
        "CollectionId" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Method" character varying(500) NOT NULL,
        "Endpoint" character varying(2000) NOT NULL,
        "Headers" character varying(20000),
        "QueryParams" character varying(20000),
        "Body" character varying(200000),
        "BodyType" character varying(500) NOT NULL,
        "AuthType" character varying(40),
        "AuthKeyName" character varying(500),
        "AuthValue" character varying(2000),
        "Folder" character varying(500),
        "Notes" character varying(20000),
        "SortOrder" double precision NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_api_requests" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_api_requests_api_collections_CollectionId" FOREIGN KEY ("CollectionId") REFERENCES api_collections ("Id"),
        CONSTRAINT "FK_api_requests_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125084122_ApiWorkspace') THEN
    CREATE INDEX "IX_api_collections_ProjectId" ON api_collections ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125084122_ApiWorkspace') THEN
    CREATE INDEX "IX_api_collections_UserId_UpdatedAtUtc" ON api_collections ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125084122_ApiWorkspace') THEN
    CREATE INDEX "IX_api_environments_CollectionId" ON api_environments ("CollectionId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125084122_ApiWorkspace') THEN
    CREATE INDEX "IX_api_environments_UserId_UpdatedAtUtc" ON api_environments ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125084122_ApiWorkspace') THEN
    CREATE INDEX "IX_api_requests_CollectionId" ON api_requests ("CollectionId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125084122_ApiWorkspace') THEN
    CREATE INDEX "IX_api_requests_UserId_UpdatedAtUtc" ON api_requests ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125084122_ApiWorkspace') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261125084122_ApiWorkspace', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085133_DatabaseDocs') THEN
    CREATE TABLE database_instances (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "ProjectId" uuid,
        "Engine" character varying(40) NOT NULL,
        "EngineVersion" character varying(500),
        "EnvironmentKind" character varying(40) NOT NULL,
        "Host" character varying(500),
        "Description" character varying(20000),
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_database_instances" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_database_instances_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_database_instances_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085133_DatabaseDocs') THEN
    CREATE TABLE db_change_records (
        "Id" uuid NOT NULL,
        "DatabaseId" uuid NOT NULL,
        "Kind" character varying(40) NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Status" character varying(40) NOT NULL,
        "OccurredAtUtc" timestamp with time zone NOT NULL,
        "Location" character varying(500),
        "SizeBytes" bigint,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_db_change_records" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_db_change_records_database_instances_DatabaseId" FOREIGN KEY ("DatabaseId") REFERENCES database_instances ("Id"),
        CONSTRAINT "FK_db_change_records_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085133_DatabaseDocs') THEN
    CREATE TABLE db_tables (
        "Id" uuid NOT NULL,
        "DatabaseId" uuid NOT NULL,
        "SchemaName" character varying(500),
        "Name" character varying(500) NOT NULL,
        "Description" character varying(20000),
        "SortOrder" double precision NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_db_tables" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_db_tables_database_instances_DatabaseId" FOREIGN KEY ("DatabaseId") REFERENCES database_instances ("Id"),
        CONSTRAINT "FK_db_tables_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085133_DatabaseDocs') THEN
    CREATE TABLE saved_queries (
        "Id" uuid NOT NULL,
        "Title" character varying(500) NOT NULL,
        "DatabaseId" uuid,
        "ProjectId" uuid,
        "Kind" character varying(40) NOT NULL,
        "Sql" character varying(200000) NOT NULL,
        "Description" character varying(20000),
        "Tags" character varying(1000),
        "IsFavorite" boolean NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_saved_queries" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_saved_queries_database_instances_DatabaseId" FOREIGN KEY ("DatabaseId") REFERENCES database_instances ("Id"),
        CONSTRAINT "FK_saved_queries_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_saved_queries_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085133_DatabaseDocs') THEN
    CREATE TABLE db_columns (
        "Id" uuid NOT NULL,
        "TableId" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "DataType" character varying(500) NOT NULL,
        "IsNullable" boolean NOT NULL,
        "IsPrimaryKey" boolean NOT NULL,
        "IsUnique" boolean NOT NULL,
        "DefaultValue" character varying(500),
        "ReferencesTableId" uuid,
        "ReferencesColumn" character varying(500),
        "Description" character varying(20000),
        "SortOrder" double precision NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_db_columns" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_db_columns_db_tables_ReferencesTableId" FOREIGN KEY ("ReferencesTableId") REFERENCES db_tables ("Id"),
        CONSTRAINT "FK_db_columns_db_tables_TableId" FOREIGN KEY ("TableId") REFERENCES db_tables ("Id"),
        CONSTRAINT "FK_db_columns_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085133_DatabaseDocs') THEN
    CREATE INDEX "IX_database_instances_ProjectId" ON database_instances ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085133_DatabaseDocs') THEN
    CREATE INDEX "IX_database_instances_UserId_UpdatedAtUtc" ON database_instances ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085133_DatabaseDocs') THEN
    CREATE INDEX "IX_db_change_records_DatabaseId" ON db_change_records ("DatabaseId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085133_DatabaseDocs') THEN
    CREATE INDEX "IX_db_change_records_UserId_UpdatedAtUtc" ON db_change_records ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085133_DatabaseDocs') THEN
    CREATE INDEX "IX_db_columns_ReferencesTableId" ON db_columns ("ReferencesTableId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085133_DatabaseDocs') THEN
    CREATE INDEX "IX_db_columns_TableId" ON db_columns ("TableId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085133_DatabaseDocs') THEN
    CREATE INDEX "IX_db_columns_UserId_UpdatedAtUtc" ON db_columns ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085133_DatabaseDocs') THEN
    CREATE INDEX "IX_db_tables_DatabaseId" ON db_tables ("DatabaseId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085133_DatabaseDocs') THEN
    CREATE INDEX "IX_db_tables_UserId_UpdatedAtUtc" ON db_tables ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085133_DatabaseDocs') THEN
    CREATE INDEX "IX_saved_queries_DatabaseId" ON saved_queries ("DatabaseId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085133_DatabaseDocs') THEN
    CREATE INDEX "IX_saved_queries_ProjectId" ON saved_queries ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085133_DatabaseDocs') THEN
    CREATE INDEX "IX_saved_queries_UserId_UpdatedAtUtc" ON saved_queries ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085133_DatabaseDocs') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261125085133_DatabaseDocs', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085935_Infrastructure') THEN
    CREATE TABLE infra_assets (
        "Id" uuid NOT NULL,
        "Kind" character varying(40) NOT NULL,
        "Name" character varying(500) NOT NULL,
        "ProjectId" uuid,
        "ParentAssetId" uuid,
        "Provider" character varying(500),
        "Plan" character varying(500),
        "Region" character varying(500),
        "IpAddress" character varying(500),
        "Endpoint" character varying(2000),
        "EnvironmentKind" character varying(40),
        "Status" character varying(40) NOT NULL,
        "RenewalDate" date,
        "AutoRenew" boolean NOT NULL,
        "ReminderDaysBefore" integer NOT NULL,
        "CostMinor" bigint,
        "Currency" character varying(3) NOT NULL,
        "Cycle" character varying(40),
        "SubscriptionId" uuid,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_infra_assets" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_infra_assets_infra_assets_ParentAssetId" FOREIGN KEY ("ParentAssetId") REFERENCES infra_assets ("Id"),
        CONSTRAINT "FK_infra_assets_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_infra_assets_subscriptions_SubscriptionId" FOREIGN KEY ("SubscriptionId") REFERENCES subscriptions ("Id"),
        CONSTRAINT "FK_infra_assets_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085935_Infrastructure') THEN
    CREATE TABLE backup_schedules (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "AssetId" uuid,
        "DatabaseId" uuid,
        "Frequency" character varying(40) NOT NULL,
        "RetentionDays" integer,
        "Location" character varying(500),
        "LastSucceededOn" date,
        "IsActive" boolean NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_backup_schedules" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_backup_schedules_database_instances_DatabaseId" FOREIGN KEY ("DatabaseId") REFERENCES database_instances ("Id"),
        CONSTRAINT "FK_backup_schedules_infra_assets_AssetId" FOREIGN KEY ("AssetId") REFERENCES infra_assets ("Id"),
        CONSTRAINT "FK_backup_schedules_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085935_Infrastructure') THEN
    CREATE TABLE dns_records (
        "Id" uuid NOT NULL,
        "DomainAssetId" uuid NOT NULL,
        "Type" character varying(40) NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Value" character varying(500) NOT NULL,
        "Ttl" integer,
        "Priority" integer,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_dns_records" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_dns_records_infra_assets_DomainAssetId" FOREIGN KEY ("DomainAssetId") REFERENCES infra_assets ("Id"),
        CONSTRAINT "FK_dns_records_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085935_Infrastructure') THEN
    CREATE INDEX "IX_backup_schedules_AssetId" ON backup_schedules ("AssetId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085935_Infrastructure') THEN
    CREATE INDEX "IX_backup_schedules_DatabaseId" ON backup_schedules ("DatabaseId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085935_Infrastructure') THEN
    CREATE INDEX "IX_backup_schedules_UserId_UpdatedAtUtc" ON backup_schedules ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085935_Infrastructure') THEN
    CREATE INDEX "IX_dns_records_DomainAssetId" ON dns_records ("DomainAssetId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085935_Infrastructure') THEN
    CREATE INDEX "IX_dns_records_UserId_UpdatedAtUtc" ON dns_records ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085935_Infrastructure') THEN
    CREATE INDEX "IX_infra_assets_ParentAssetId" ON infra_assets ("ParentAssetId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085935_Infrastructure') THEN
    CREATE INDEX "IX_infra_assets_ProjectId" ON infra_assets ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085935_Infrastructure') THEN
    CREATE INDEX "IX_infra_assets_SubscriptionId" ON infra_assets ("SubscriptionId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085935_Infrastructure') THEN
    CREATE INDEX "IX_infra_assets_UserId_RenewalDate" ON infra_assets ("UserId", "RenewalDate");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085935_Infrastructure') THEN
    CREATE INDEX "IX_infra_assets_UserId_UpdatedAtUtc" ON infra_assets ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125085935_Infrastructure') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261125085935_Infrastructure', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125090952_Monitoring') THEN
    CREATE TABLE monitored_endpoints (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "ProjectId" uuid,
        "InfraAssetId" uuid,
        "TargetUrl" character varying(2000) NOT NULL,
        "Method" character varying(500) NOT NULL,
        "ExpectedStatus" integer,
        "IntervalMinutes" integer NOT NULL,
        "FailureThreshold" integer NOT NULL,
        "TimeoutSeconds" integer NOT NULL,
        "IsEnabled" boolean NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_monitored_endpoints" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_monitored_endpoints_infra_assets_InfraAssetId" FOREIGN KEY ("InfraAssetId") REFERENCES infra_assets ("Id"),
        CONSTRAINT "FK_monitored_endpoints_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_monitored_endpoints_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125090952_Monitoring') THEN
    CREATE TABLE monitor_incidents (
        "Id" uuid NOT NULL,
        "EndpointId" uuid NOT NULL,
        "StartedAtUtc" timestamp with time zone NOT NULL,
        "ResolvedAtUtc" timestamp with time zone,
        "Reason" character varying(500),
        "FailedChecks" integer NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_monitor_incidents" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_monitor_incidents_monitored_endpoints_EndpointId" FOREIGN KEY ("EndpointId") REFERENCES monitored_endpoints ("Id"),
        CONSTRAINT "FK_monitor_incidents_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125090952_Monitoring') THEN
    CREATE TABLE monitor_results (
        "Id" uuid NOT NULL,
        "EndpointId" uuid NOT NULL,
        "CheckedAtUtc" timestamp with time zone NOT NULL,
        "IsUp" boolean NOT NULL,
        "StatusCode" integer,
        "DurationMs" integer NOT NULL,
        "Error" character varying(500),
        "SslExpiresAtUtc" timestamp with time zone,
        "ConsecutiveFailures" integer NOT NULL,
        "IsManual" boolean NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_monitor_results" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_monitor_results_monitored_endpoints_EndpointId" FOREIGN KEY ("EndpointId") REFERENCES monitored_endpoints ("Id"),
        CONSTRAINT "FK_monitor_results_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125090952_Monitoring') THEN
    CREATE INDEX "IX_monitor_incidents_EndpointId_ResolvedAtUtc" ON monitor_incidents ("EndpointId", "ResolvedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125090952_Monitoring') THEN
    CREATE INDEX "IX_monitor_incidents_UserId_UpdatedAtUtc" ON monitor_incidents ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125090952_Monitoring') THEN
    CREATE INDEX "IX_monitor_results_EndpointId_CheckedAtUtc" ON monitor_results ("EndpointId", "CheckedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125090952_Monitoring') THEN
    CREATE INDEX "IX_monitor_results_UserId_UpdatedAtUtc" ON monitor_results ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125090952_Monitoring') THEN
    CREATE INDEX "IX_monitored_endpoints_InfraAssetId" ON monitored_endpoints ("InfraAssetId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125090952_Monitoring') THEN
    CREATE INDEX "IX_monitored_endpoints_ProjectId" ON monitored_endpoints ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125090952_Monitoring') THEN
    CREATE INDEX "IX_monitored_endpoints_UserId_UpdatedAtUtc" ON monitored_endpoints ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125090952_Monitoring') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261125090952_Monitoring', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    ALTER TABLE projects ADD "ClientId" uuid;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    ALTER TABLE infra_assets ADD "ClientId" uuid;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE TABLE clients (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "CompanyName" character varying(500),
        "Email" character varying(500),
        "Phone" character varying(500),
        "Address" character varying(2000),
        "TaxId" character varying(500),
        "Currency" character varying(3) NOT NULL,
        "PaymentTermsDays" integer NOT NULL,
        "MaintenanceTerms" character varying(20000),
        "IsActive" boolean NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_clients" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_clients_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE TABLE quotations (
        "Id" uuid NOT NULL,
        "ClientId" uuid NOT NULL,
        "ProjectId" uuid,
        "Number" character varying(500) NOT NULL,
        "Title" character varying(500),
        "IssuedOn" date NOT NULL,
        "ValidUntil" date,
        "Status" character varying(40) NOT NULL,
        "Currency" character varying(3) NOT NULL,
        "Terms" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_quotations" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_quotations_clients_ClientId" FOREIGN KEY ("ClientId") REFERENCES clients ("Id"),
        CONSTRAINT "FK_quotations_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_quotations_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE TABLE invoices (
        "Id" uuid NOT NULL,
        "ClientId" uuid NOT NULL,
        "ProjectId" uuid,
        "QuotationId" uuid,
        "Number" character varying(500) NOT NULL,
        "IssuedOn" date NOT NULL,
        "DueOn" date NOT NULL,
        "Status" character varying(40) NOT NULL,
        "Currency" character varying(3) NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_invoices" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_invoices_clients_ClientId" FOREIGN KEY ("ClientId") REFERENCES clients ("Id"),
        CONSTRAINT "FK_invoices_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_invoices_quotations_QuotationId" FOREIGN KEY ("QuotationId") REFERENCES quotations ("Id"),
        CONSTRAINT "FK_invoices_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE TABLE billing_lines (
        "Id" uuid NOT NULL,
        "QuotationId" uuid,
        "InvoiceId" uuid,
        "Description" character varying(20000) NOT NULL,
        "QuantityMilli" bigint NOT NULL,
        "UnitPriceMinor" bigint NOT NULL,
        "TaxRateBps" integer NOT NULL,
        "SortOrder" double precision NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_billing_lines" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_billing_lines_invoices_InvoiceId" FOREIGN KEY ("InvoiceId") REFERENCES invoices ("Id"),
        CONSTRAINT "FK_billing_lines_quotations_QuotationId" FOREIGN KEY ("QuotationId") REFERENCES quotations ("Id"),
        CONSTRAINT "FK_billing_lines_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE TABLE invoice_payments (
        "Id" uuid NOT NULL,
        "InvoiceId" uuid NOT NULL,
        "AmountMinor" bigint NOT NULL,
        "ReceivedOn" date NOT NULL,
        "AccountId" uuid NOT NULL,
        "Method" character varying(500),
        "Reference" character varying(500),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_invoice_payments" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_invoice_payments_financial_accounts_AccountId" FOREIGN KEY ("AccountId") REFERENCES financial_accounts ("Id"),
        CONSTRAINT "FK_invoice_payments_invoices_InvoiceId" FOREIGN KEY ("InvoiceId") REFERENCES invoices ("Id"),
        CONSTRAINT "FK_invoice_payments_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE TABLE payment_milestones (
        "Id" uuid NOT NULL,
        "ClientId" uuid NOT NULL,
        "ProjectId" uuid,
        "Title" character varying(500) NOT NULL,
        "AmountMinor" bigint NOT NULL,
        "DueOn" date,
        "Status" character varying(40) NOT NULL,
        "InvoiceId" uuid,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_payment_milestones" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_payment_milestones_clients_ClientId" FOREIGN KEY ("ClientId") REFERENCES clients ("Id"),
        CONSTRAINT "FK_payment_milestones_invoices_InvoiceId" FOREIGN KEY ("InvoiceId") REFERENCES invoices ("Id"),
        CONSTRAINT "FK_payment_milestones_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_payment_milestones_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_projects_ClientId" ON projects ("ClientId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_infra_assets_ClientId" ON infra_assets ("ClientId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_billing_lines_InvoiceId" ON billing_lines ("InvoiceId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_billing_lines_QuotationId" ON billing_lines ("QuotationId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_billing_lines_UserId_UpdatedAtUtc" ON billing_lines ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_clients_UserId_UpdatedAtUtc" ON clients ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_invoice_payments_AccountId" ON invoice_payments ("AccountId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_invoice_payments_InvoiceId" ON invoice_payments ("InvoiceId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_invoice_payments_UserId_UpdatedAtUtc" ON invoice_payments ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_invoices_ClientId" ON invoices ("ClientId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_invoices_ProjectId" ON invoices ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_invoices_QuotationId" ON invoices ("QuotationId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_invoices_UserId_Number" ON invoices ("UserId", "Number");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_invoices_UserId_UpdatedAtUtc" ON invoices ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_payment_milestones_ClientId" ON payment_milestones ("ClientId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_payment_milestones_InvoiceId" ON payment_milestones ("InvoiceId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_payment_milestones_ProjectId" ON payment_milestones ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_payment_milestones_UserId_UpdatedAtUtc" ON payment_milestones ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_quotations_ClientId" ON quotations ("ClientId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_quotations_ProjectId" ON quotations ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_quotations_UserId_Number" ON quotations ("UserId", "Number");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    CREATE INDEX "IX_quotations_UserId_UpdatedAtUtc" ON quotations ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    ALTER TABLE infra_assets ADD CONSTRAINT "FK_infra_assets_clients_ClientId" FOREIGN KEY ("ClientId") REFERENCES clients ("Id");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    ALTER TABLE projects ADD CONSTRAINT "FK_projects_clients_ClientId" FOREIGN KEY ("ClientId") REFERENCES clients ("Id");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125095418_Freelance') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261125095418_Freelance', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125100618_ProjectFinance') THEN
    ALTER TABLE transactions ADD "ProjectId" uuid;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125100618_ProjectFinance') THEN
    ALTER TABLE projects ADD "BudgetMinor" bigint;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125100618_ProjectFinance') THEN
    CREATE INDEX "IX_transactions_ProjectId" ON transactions ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125100618_ProjectFinance') THEN
    ALTER TABLE transactions ADD CONSTRAINT "FK_transactions_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125100618_ProjectFinance') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261125100618_ProjectFinance', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125101143_Portfolio') THEN
    ALTER TABLE projects ADD "ShowInPortfolio" boolean NOT NULL DEFAULT FALSE;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125101143_Portfolio') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261125101143_Portfolio', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE TABLE instruments (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "AssetClass" character varying(40) NOT NULL,
        "Exchange" character varying(40) NOT NULL,
        "Symbol" character varying(500),
        "Isin" character varying(500),
        "Sector" character varying(500),
        "Industry" character varying(500),
        "MarketCap" character varying(40) NOT NULL,
        "Amc" character varying(500),
        "SchemeCode" character varying(500),
        "FundPlan" character varying(40),
        "FundOption" character varying(40),
        "FundCategory" character varying(500),
        "ExpenseRatioBps" integer,
        "ExitLoad" character varying(500),
        "Benchmark" character varying(500),
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_instruments" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_instruments_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE TABLE investment_accounts (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Platform" character varying(500),
        "Kind" character varying(40) NOT NULL,
        "CashAccountId" uuid,
        "ReferenceLast4" character varying(500),
        "IsArchived" boolean NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_investment_accounts" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_investment_accounts_financial_accounts_CashAccountId" FOREIGN KEY ("CashAccountId") REFERENCES financial_accounts ("Id"),
        CONSTRAINT "FK_investment_accounts_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE TABLE investment_profiles (
        "Id" uuid NOT NULL,
        "RiskTolerance" character varying(40) NOT NULL,
        "HorizonMonths" integer NOT NULL,
        "MaxPositionBps" integer NOT NULL,
        "MaxSectorBps" integer NOT NULL,
        "EmergencyFundMonths" integer NOT NULL,
        "PreferredSectors" character varying(500),
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_investment_profiles" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_investment_profiles_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE TABLE price_points (
        "Id" uuid NOT NULL,
        "InstrumentId" uuid NOT NULL,
        "PriceDate" date NOT NULL,
        "PriceE4" bigint NOT NULL,
        "Basis" character varying(40) NOT NULL,
        "Source" character varying(500) NOT NULL,
        "RetrievedAtUtc" timestamp with time zone NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_price_points" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_price_points_instruments_InstrumentId" FOREIGN KEY ("InstrumentId") REFERENCES instruments ("Id"),
        CONSTRAINT "FK_price_points_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE TABLE sip_plans (
        "Id" uuid NOT NULL,
        "InvestmentAccountId" uuid NOT NULL,
        "InstrumentId" uuid NOT NULL,
        "AmountMinor" bigint NOT NULL,
        "Frequency" character varying(40) NOT NULL,
        "DayOfMonth" integer NOT NULL,
        "StartDate" date NOT NULL,
        "EndDate" date,
        "Status" character varying(40) NOT NULL,
        "StepUpBps" integer NOT NULL,
        "CashAccountId" uuid,
        "SavingsGoalId" uuid,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_sip_plans" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_sip_plans_financial_accounts_CashAccountId" FOREIGN KEY ("CashAccountId") REFERENCES financial_accounts ("Id"),
        CONSTRAINT "FK_sip_plans_instruments_InstrumentId" FOREIGN KEY ("InstrumentId") REFERENCES instruments ("Id"),
        CONSTRAINT "FK_sip_plans_investment_accounts_InvestmentAccountId" FOREIGN KEY ("InvestmentAccountId") REFERENCES investment_accounts ("Id"),
        CONSTRAINT "FK_sip_plans_savings_goals_SavingsGoalId" FOREIGN KEY ("SavingsGoalId") REFERENCES savings_goals ("Id"),
        CONSTRAINT "FK_sip_plans_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE TABLE investment_transactions (
        "Id" uuid NOT NULL,
        "InvestmentAccountId" uuid NOT NULL,
        "InstrumentId" uuid NOT NULL,
        "TxType" character varying(40) NOT NULL,
        "TradeDate" date NOT NULL,
        "QuantityE4" bigint NOT NULL,
        "PriceE4" bigint,
        "AmountMinor" bigint NOT NULL,
        "ChargesMinor" bigint NOT NULL,
        "RatioNew" integer,
        "RatioOld" integer,
        "CashAccountId" uuid,
        "SipPlanId" uuid,
        "ExternalRef" character varying(500),
        "Source" character varying(40) NOT NULL,
        "Purpose" character varying(500),
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_investment_transactions" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_investment_transactions_financial_accounts_CashAccountId" FOREIGN KEY ("CashAccountId") REFERENCES financial_accounts ("Id"),
        CONSTRAINT "FK_investment_transactions_instruments_InstrumentId" FOREIGN KEY ("InstrumentId") REFERENCES instruments ("Id"),
        CONSTRAINT "FK_investment_transactions_investment_accounts_InvestmentAccou~" FOREIGN KEY ("InvestmentAccountId") REFERENCES investment_accounts ("Id"),
        CONSTRAINT "FK_investment_transactions_sip_plans_SipPlanId" FOREIGN KEY ("SipPlanId") REFERENCES sip_plans ("Id"),
        CONSTRAINT "FK_investment_transactions_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE INDEX "IX_instruments_UserId_Isin" ON instruments ("UserId", "Isin");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE INDEX "IX_instruments_UserId_SchemeCode" ON instruments ("UserId", "SchemeCode");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE INDEX "IX_instruments_UserId_UpdatedAtUtc" ON instruments ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE INDEX "IX_investment_accounts_CashAccountId" ON investment_accounts ("CashAccountId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE INDEX "IX_investment_accounts_UserId_UpdatedAtUtc" ON investment_accounts ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE INDEX "IX_investment_profiles_UserId_UpdatedAtUtc" ON investment_profiles ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE INDEX "IX_investment_transactions_CashAccountId" ON investment_transactions ("CashAccountId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE INDEX "IX_investment_transactions_InstrumentId" ON investment_transactions ("InstrumentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE INDEX "IX_investment_transactions_InvestmentAccountId" ON investment_transactions ("InvestmentAccountId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE INDEX "IX_investment_transactions_SipPlanId" ON investment_transactions ("SipPlanId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE INDEX "IX_investment_transactions_UserId_ExternalRef" ON investment_transactions ("UserId", "ExternalRef");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE INDEX "IX_investment_transactions_UserId_InvestmentAccountId_Instrume~" ON investment_transactions ("UserId", "InvestmentAccountId", "InstrumentId", "TradeDate");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE INDEX "IX_investment_transactions_UserId_UpdatedAtUtc" ON investment_transactions ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE INDEX "IX_price_points_InstrumentId" ON price_points ("InstrumentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE INDEX "IX_price_points_UserId_InstrumentId_PriceDate" ON price_points ("UserId", "InstrumentId", "PriceDate");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE INDEX "IX_price_points_UserId_UpdatedAtUtc" ON price_points ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE INDEX "IX_sip_plans_CashAccountId" ON sip_plans ("CashAccountId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE INDEX "IX_sip_plans_InstrumentId" ON sip_plans ("InstrumentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE INDEX "IX_sip_plans_InvestmentAccountId" ON sip_plans ("InvestmentAccountId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE INDEX "IX_sip_plans_SavingsGoalId" ON sip_plans ("SavingsGoalId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    CREATE INDEX "IX_sip_plans_UserId_UpdatedAtUtc" ON sip_plans ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261125235228_Invest360Foundation') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261125235228_Invest360Foundation', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126110558_InvestWatchlistsAndAlerts') THEN
    CREATE TABLE price_alerts (
        "Id" uuid NOT NULL,
        "InstrumentId" uuid NOT NULL,
        "Kind" character varying(40) NOT NULL,
        "ThresholdE4" bigint,
        "RangeLowE4" bigint,
        "RangeHighE4" bigint,
        "MoveBps" integer,
        "IsActive" boolean NOT NULL,
        "Note" character varying(500),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_price_alerts" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_price_alerts_instruments_InstrumentId" FOREIGN KEY ("InstrumentId") REFERENCES instruments ("Id"),
        CONSTRAINT "FK_price_alerts_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126110558_InvestWatchlistsAndAlerts') THEN
    CREATE TABLE watchlists (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Notes" character varying(20000),
        "SortOrder" double precision NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_watchlists" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_watchlists_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126110558_InvestWatchlistsAndAlerts') THEN
    CREATE TABLE watchlist_items (
        "Id" uuid NOT NULL,
        "WatchlistId" uuid NOT NULL,
        "InstrumentId" uuid NOT NULL,
        "Note" character varying(500),
        "AddedOn" date NOT NULL,
        "AddedPriceE4" bigint,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_watchlist_items" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_watchlist_items_instruments_InstrumentId" FOREIGN KEY ("InstrumentId") REFERENCES instruments ("Id"),
        CONSTRAINT "FK_watchlist_items_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE,
        CONSTRAINT "FK_watchlist_items_watchlists_WatchlistId" FOREIGN KEY ("WatchlistId") REFERENCES watchlists ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126110558_InvestWatchlistsAndAlerts') THEN
    CREATE INDEX "IX_price_alerts_InstrumentId" ON price_alerts ("InstrumentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126110558_InvestWatchlistsAndAlerts') THEN
    CREATE INDEX "IX_price_alerts_UserId_InstrumentId" ON price_alerts ("UserId", "InstrumentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126110558_InvestWatchlistsAndAlerts') THEN
    CREATE INDEX "IX_price_alerts_UserId_UpdatedAtUtc" ON price_alerts ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126110558_InvestWatchlistsAndAlerts') THEN
    CREATE INDEX "IX_watchlist_items_InstrumentId" ON watchlist_items ("InstrumentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126110558_InvestWatchlistsAndAlerts') THEN
    CREATE INDEX "IX_watchlist_items_UserId_UpdatedAtUtc" ON watchlist_items ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126110558_InvestWatchlistsAndAlerts') THEN
    CREATE INDEX "IX_watchlist_items_WatchlistId" ON watchlist_items ("WatchlistId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126110558_InvestWatchlistsAndAlerts') THEN
    CREATE INDEX "IX_watchlists_UserId_UpdatedAtUtc" ON watchlists ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126110558_InvestWatchlistsAndAlerts') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261126110558_InvestWatchlistsAndAlerts', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126113254_InvestResearchJournal') THEN
    CREATE TABLE research_notes (
        "Id" uuid NOT NULL,
        "InstrumentId" uuid NOT NULL,
        "Title" character varying(500),
        "Thesis" character varying(20000) NOT NULL,
        "ResearchDate" date NOT NULL,
        "SupportingData" character varying(20000),
        "ExpectedDevelopments" character varying(20000),
        "Risks" character varying(20000),
        "ValuationAssumptions" character varying(20000),
        "PlannedHorizonMonths" integer,
        "ReconsiderIf" character varying(20000),
        "Decision" character varying(40) NOT NULL,
        "DecisionDate" date,
        "PriceAtResearchE4" bigint,
        "PriceAtResearchDate" date,
        "NextReviewOn" date,
        "LastReviewedOn" date,
        "ReviewNotes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_research_notes" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_research_notes_instruments_InstrumentId" FOREIGN KEY ("InstrumentId") REFERENCES instruments ("Id"),
        CONSTRAINT "FK_research_notes_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126113254_InvestResearchJournal') THEN
    CREATE TABLE research_note_revisions (
        "Id" uuid NOT NULL,
        "ResearchNoteId" uuid NOT NULL,
        "CapturedAtUtc" timestamp with time zone NOT NULL,
        "Thesis" character varying(20000) NOT NULL,
        "ExpectedDevelopments" character varying(20000),
        "Risks" character varying(20000),
        "ValuationAssumptions" character varying(20000),
        "ReconsiderIf" character varying(20000),
        "Decision" character varying(40) NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_research_note_revisions" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_research_note_revisions_research_notes_ResearchNoteId" FOREIGN KEY ("ResearchNoteId") REFERENCES research_notes ("Id"),
        CONSTRAINT "FK_research_note_revisions_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126113254_InvestResearchJournal') THEN
    CREATE INDEX "IX_research_note_revisions_ResearchNoteId_CapturedAtUtc" ON research_note_revisions ("ResearchNoteId", "CapturedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126113254_InvestResearchJournal') THEN
    CREATE INDEX "IX_research_note_revisions_UserId_UpdatedAtUtc" ON research_note_revisions ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126113254_InvestResearchJournal') THEN
    CREATE INDEX "IX_research_notes_InstrumentId" ON research_notes ("InstrumentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126113254_InvestResearchJournal') THEN
    CREATE INDEX "IX_research_notes_UserId_InstrumentId" ON research_notes ("UserId", "InstrumentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126113254_InvestResearchJournal') THEN
    CREATE INDEX "IX_research_notes_UserId_UpdatedAtUtc" ON research_notes ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126113254_InvestResearchJournal') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261126113254_InvestResearchJournal', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126144244_InvestPaperPortfolio') THEN
    CREATE TABLE paper_portfolios (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "StartingCashMinor" bigint NOT NULL,
        "StartDate" date NOT NULL,
        "Strategy" character varying(20000),
        "Notes" character varying(20000),
        "IsClosed" boolean NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_paper_portfolios" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_paper_portfolios_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126144244_InvestPaperPortfolio') THEN
    CREATE TABLE paper_trades (
        "Id" uuid NOT NULL,
        "PaperPortfolioId" uuid NOT NULL,
        "InstrumentId" uuid NOT NULL,
        "Side" character varying(40) NOT NULL,
        "TradeDate" date NOT NULL,
        "QuantityE4" bigint NOT NULL,
        "PriceE4" bigint NOT NULL,
        "ChargesMinor" bigint NOT NULL,
        "PriceDate" date,
        "Rationale" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_paper_trades" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_paper_trades_instruments_InstrumentId" FOREIGN KEY ("InstrumentId") REFERENCES instruments ("Id"),
        CONSTRAINT "FK_paper_trades_paper_portfolios_PaperPortfolioId" FOREIGN KEY ("PaperPortfolioId") REFERENCES paper_portfolios ("Id"),
        CONSTRAINT "FK_paper_trades_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126144244_InvestPaperPortfolio') THEN
    CREATE INDEX "IX_paper_portfolios_UserId_UpdatedAtUtc" ON paper_portfolios ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126144244_InvestPaperPortfolio') THEN
    CREATE INDEX "IX_paper_trades_InstrumentId" ON paper_trades ("InstrumentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126144244_InvestPaperPortfolio') THEN
    CREATE INDEX "IX_paper_trades_PaperPortfolioId" ON paper_trades ("PaperPortfolioId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126144244_InvestPaperPortfolio') THEN
    CREATE INDEX "IX_paper_trades_UserId_PaperPortfolioId_TradeDate" ON paper_trades ("UserId", "PaperPortfolioId", "TradeDate");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126144244_InvestPaperPortfolio') THEN
    CREATE INDEX "IX_paper_trades_UserId_UpdatedAtUtc" ON paper_trades ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126144244_InvestPaperPortfolio') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261126144244_InvestPaperPortfolio', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    ALTER TABLE planning_profiles ADD "ActivityLevel" character varying(40);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    ALTER TABLE planning_profiles ADD "BirthYear" integer;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    ALTER TABLE planning_profiles ADD "CalorieAdjustmentKcal" integer NOT NULL DEFAULT 0;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    ALTER TABLE planning_profiles ADD "CalorieSurplusKcal" integer NOT NULL DEFAULT 400;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    ALTER TABLE planning_profiles ADD "DeloadUntil" date;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    ALTER TABLE planning_profiles ADD "FatPercent" integer NOT NULL DEFAULT 25;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    ALTER TABLE planning_profiles ADD "FitnessSafetyAcknowledgedAtUtc" timestamp with time zone;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    ALTER TABLE planning_profiles ADD "GainRateMaxGramsPerWeek" integer NOT NULL DEFAULT 500;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    ALTER TABLE planning_profiles ADD "GainRateMinGramsPerWeek" integer NOT NULL DEFAULT 250;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    ALTER TABLE planning_profiles ADD "HeightCm" integer;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    ALTER TABLE planning_profiles ADD "ProteinPerKg" numeric(18,4) NOT NULL DEFAULT 1.8;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    ALTER TABLE planning_profiles ADD "Sex" character varying(40);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    ALTER TABLE day_close_outs ADD "AteToPlan" character varying(40);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    ALTER TABLE day_close_outs ADD "WorkoutStatus" character varying(40);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE TABLE diet_rules (
        "Id" uuid NOT NULL,
        "DayOfWeek" character varying(40) NOT NULL,
        "ForbiddenClasses" character varying(500) NOT NULL,
        "TreatEggAsNonVeg" boolean NOT NULL,
        "IsActive" boolean NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_diet_rules" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_diet_rules_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE TABLE equipment_items (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Type" character varying(40) NOT NULL,
        "LoadGrams" integer,
        "Quantity" integer NOT NULL,
        "IsBuiltIn" boolean NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_equipment_items" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_equipment_items_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE TABLE exercise_definitions (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Kind" character varying(40) NOT NULL,
        "MuscleGroups" character varying(500),
        "RequiredEquipment" character varying(500),
        "DefaultDurationSeconds" integer,
        "RepMin" integer,
        "RepMax" integer,
        "Met" numeric(18,4) NOT NULL,
        "Cues" character varying(2000),
        "IsPerSide" boolean NOT NULL,
        "IllustrationKey" character varying(500),
        "DefaultLoadCount" integer,
        "DefaultLoadGrams" integer,
        "HarderVariationId" uuid,
        "IsBuiltIn" boolean NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_exercise_definitions" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_exercise_definitions_exercise_definitions_HarderVariationId" FOREIGN KEY ("HarderVariationId") REFERENCES exercise_definitions ("Id"),
        CONSTRAINT "FK_exercise_definitions_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE TABLE food_items (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "ServingDescription" character varying(500),
        "ServingSize" numeric(18,4) NOT NULL,
        "ServingUnit" character varying(500) NOT NULL,
        "Kcal" numeric(18,4) NOT NULL,
        "ProteinG" numeric(18,4) NOT NULL,
        "CarbsG" numeric(18,4) NOT NULL,
        "FatG" numeric(18,4) NOT NULL,
        "DietClass" character varying(40) NOT NULL,
        "IsScalable" boolean NOT NULL,
        "Category" character varying(500),
        "IsBuiltIn" boolean NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_food_items" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_food_items_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE TABLE meal_plans (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "IsActive" boolean NOT NULL,
        "IsBuiltIn" boolean NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_meal_plans" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_meal_plans_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE TABLE workout_routines (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Goal" character varying(40) NOT NULL,
        "GetReadySeconds" integer NOT NULL,
        "RestBetweenExercisesSeconds" integer NOT NULL,
        "RestBetweenSetsSeconds" integer NOT NULL,
        "Rounds" integer NOT NULL,
        "Tags" character varying(1000),
        "IsBuiltIn" boolean NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_workout_routines" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_workout_routines_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE TABLE meal_plan_days (
        "Id" uuid NOT NULL,
        "MealPlanId" uuid NOT NULL,
        "DayOfWeek" character varying(40) NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_meal_plan_days" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_meal_plan_days_meal_plans_MealPlanId" FOREIGN KEY ("MealPlanId") REFERENCES meal_plans ("Id"),
        CONSTRAINT "FK_meal_plan_days_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE TABLE routine_steps (
        "Id" uuid NOT NULL,
        "WorkoutRoutineId" uuid NOT NULL,
        "ExerciseId" uuid NOT NULL,
        "SortOrder" double precision NOT NULL,
        "Sets" integer NOT NULL,
        "DurationSeconds" integer,
        "RepMin" integer,
        "RepMax" integer,
        "LoadCount" integer,
        "LoadGrams" integer,
        "RestSecondsOverride" integer,
        "IsPerSide" boolean NOT NULL,
        "SlowTempo" boolean NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_routine_steps" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_routine_steps_exercise_definitions_ExerciseId" FOREIGN KEY ("ExerciseId") REFERENCES exercise_definitions ("Id"),
        CONSTRAINT "FK_routine_steps_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE,
        CONSTRAINT "FK_routine_steps_workout_routines_WorkoutRoutineId" FOREIGN KEY ("WorkoutRoutineId") REFERENCES workout_routines ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE TABLE workout_schedule_slots (
        "Id" uuid NOT NULL,
        "DayOfWeek" character varying(40) NOT NULL,
        "WeekParity" integer NOT NULL,
        "Kind" character varying(40) NOT NULL,
        "WorkoutRoutineId" uuid,
        "IsOptional" boolean NOT NULL,
        "DurationMinutes" integer,
        "IsActive" boolean NOT NULL,
        "SortOrder" double precision NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_workout_schedule_slots" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_workout_schedule_slots_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE,
        CONSTRAINT "FK_workout_schedule_slots_workout_routines_WorkoutRoutineId" FOREIGN KEY ("WorkoutRoutineId") REFERENCES workout_routines ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE TABLE workout_sessions (
        "Id" uuid NOT NULL,
        "WorkoutRoutineId" uuid,
        "RoutineName" character varying(500) NOT NULL,
        "Date" date NOT NULL,
        "StartedAtUtc" timestamp with time zone NOT NULL,
        "EndedAtUtc" timestamp with time zone NOT NULL,
        "Status" character varying(40) NOT NULL,
        "ActiveSeconds" integer NOT NULL,
        "Rpe" integer,
        "EstimatedKcal" integer NOT NULL,
        "BodyWeightKg" numeric(18,4),
        "Results" character varying(20000) NOT NULL,
        "HealthRecordId" uuid,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_workout_sessions" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_workout_sessions_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE,
        CONSTRAINT "FK_workout_sessions_workout_routines_WorkoutRoutineId" FOREIGN KEY ("WorkoutRoutineId") REFERENCES workout_routines ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE TABLE meal_slots (
        "Id" uuid NOT NULL,
        "MealPlanDayId" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Kind" character varying(40) NOT NULL,
        "Anchor" character varying(40) NOT NULL,
        "OffsetMinutes" integer NOT NULL,
        "DurationMinutes" integer NOT NULL,
        "SortOrder" double precision NOT NULL,
        "ReminderEnabled" boolean NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_meal_slots" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_meal_slots_meal_plan_days_MealPlanDayId" FOREIGN KEY ("MealPlanDayId") REFERENCES meal_plan_days ("Id"),
        CONSTRAINT "FK_meal_slots_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE TABLE meal_slot_items (
        "Id" uuid NOT NULL,
        "MealSlotId" uuid NOT NULL,
        "FoodItemId" uuid NOT NULL,
        "Servings" numeric(18,4) NOT NULL,
        "SortOrder" double precision NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_meal_slot_items" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_meal_slot_items_food_items_FoodItemId" FOREIGN KEY ("FoodItemId") REFERENCES food_items ("Id"),
        CONSTRAINT "FK_meal_slot_items_meal_slots_MealSlotId" FOREIGN KEY ("MealSlotId") REFERENCES meal_slots ("Id"),
        CONSTRAINT "FK_meal_slot_items_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_diet_rules_UserId_UpdatedAtUtc" ON diet_rules ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_equipment_items_UserId_UpdatedAtUtc" ON equipment_items ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_exercise_definitions_HarderVariationId" ON exercise_definitions ("HarderVariationId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_exercise_definitions_UserId_UpdatedAtUtc" ON exercise_definitions ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_food_items_UserId_UpdatedAtUtc" ON food_items ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_meal_plan_days_MealPlanId" ON meal_plan_days ("MealPlanId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_meal_plan_days_UserId_UpdatedAtUtc" ON meal_plan_days ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_meal_plans_UserId_UpdatedAtUtc" ON meal_plans ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_meal_slot_items_FoodItemId" ON meal_slot_items ("FoodItemId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_meal_slot_items_MealSlotId_SortOrder" ON meal_slot_items ("MealSlotId", "SortOrder");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_meal_slot_items_UserId_UpdatedAtUtc" ON meal_slot_items ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_meal_slots_MealPlanDayId" ON meal_slots ("MealPlanDayId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_meal_slots_UserId_UpdatedAtUtc" ON meal_slots ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_routine_steps_ExerciseId" ON routine_steps ("ExerciseId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_routine_steps_UserId_UpdatedAtUtc" ON routine_steps ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_routine_steps_WorkoutRoutineId_SortOrder" ON routine_steps ("WorkoutRoutineId", "SortOrder");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_workout_routines_UserId_UpdatedAtUtc" ON workout_routines ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_workout_schedule_slots_UserId_UpdatedAtUtc" ON workout_schedule_slots ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_workout_schedule_slots_WorkoutRoutineId" ON workout_schedule_slots ("WorkoutRoutineId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_workout_sessions_UserId_Date" ON workout_sessions ("UserId", "Date");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_workout_sessions_UserId_UpdatedAtUtc" ON workout_sessions ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_workout_sessions_UserId_WorkoutRoutineId_StartedAtUtc" ON workout_sessions ("UserId", "WorkoutRoutineId", "StartedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    CREATE INDEX "IX_workout_sessions_WorkoutRoutineId" ON workout_sessions ("WorkoutRoutineId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126165036_HomeFitnessAndDiet') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261126165036_HomeFitnessAndDiet', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126183931_GoalAwareFitness') THEN
    ALTER TABLE planning_profiles ADD "FitnessGoal" character varying(40);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261126183931_GoalAwareFitness') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261126183931_GoalAwareFitness', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261130113455_WorkoutHabitAutomation') THEN
    ALTER TABLE habits ADD "AutoCompleteMinMinutes" integer NOT NULL DEFAULT 10;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261130113455_WorkoutHabitAutomation') THEN
    ALTER TABLE habits ADD "AutoCompleteSource" character varying(40);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261130113455_WorkoutHabitAutomation') THEN
    ALTER TABLE habit_logs ADD "AutoWorkoutSources" text;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261130113455_WorkoutHabitAutomation') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261130113455_WorkoutHabitAutomation', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261213193604_ShiftSyncCab') THEN
    ALTER TABLE work_shifts ADD "CabCancelled" boolean NOT NULL DEFAULT FALSE;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261213193604_ShiftSyncCab') THEN
    ALTER TABLE work_shifts ADD "CabPickupUtc" timestamp with time zone;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261213193604_ShiftSyncCab') THEN
    ALTER TABLE work_shifts ADD "CabQuietHoursException" boolean NOT NULL DEFAULT FALSE;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261213193604_ShiftSyncCab') THEN
    ALTER TABLE work_shifts ADD "CabReminderEnabled" boolean NOT NULL DEFAULT TRUE;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261213193604_ShiftSyncCab') THEN
    ALTER TABLE work_shifts ADD "CabReminderMinutes" integer NOT NULL DEFAULT 30;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261213193604_ShiftSyncCab') THEN
    ALTER TABLE work_shifts ADD "CabReturnUtc" timestamp with time zone;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261213193604_ShiftSyncCab') THEN
    ALTER TABLE work_shifts ADD "PreparationMinutes" integer NOT NULL DEFAULT 45;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261213193604_ShiftSyncCab') THEN
    ALTER TABLE work_shifts ADD "TravelMinutes" integer NOT NULL DEFAULT 60;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261213193604_ShiftSyncCab') THEN
    ALTER TABLE shift_templates ADD "CabPickupTime" time without time zone;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261213193604_ShiftSyncCab') THEN
    ALTER TABLE shift_templates ADD "CabReminderMinutes" integer NOT NULL DEFAULT 30;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261213193604_ShiftSyncCab') THEN
    ALTER TABLE shift_templates ADD "CabReturnTime" time without time zone;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261213193604_ShiftSyncCab') THEN
    ALTER TABLE shift_templates ADD "PreparationMinutes" integer NOT NULL DEFAULT 45;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261213193604_ShiftSyncCab') THEN
    ALTER TABLE shift_templates ADD "TravelMinutes" integer NOT NULL DEFAULT 60;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261213193604_ShiftSyncCab') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261213193604_ShiftSyncCab', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE TABLE architecture_diagrams (
        "Id" uuid NOT NULL,
        "Title" character varying(500) NOT NULL,
        "Kind" character varying(40) NOT NULL,
        "DiagramText" character varying(50000) NOT NULL,
        "Notes" character varying(20000),
        "ProjectId" uuid,
        "InfraAssetId" uuid,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_architecture_diagrams" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_architecture_diagrams_infra_assets_InfraAssetId" FOREIGN KEY ("InfraAssetId") REFERENCES infra_assets ("Id"),
        CONSTRAINT "FK_architecture_diagrams_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_architecture_diagrams_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE TABLE asset_items (
        "Id" uuid NOT NULL,
        "Name" character varying(500) NOT NULL,
        "Kind" character varying(40) NOT NULL,
        "ValueMinor" bigint NOT NULL,
        "Currency" character varying(3) NOT NULL,
        "ValuedOn" date NOT NULL,
        "PurchaseCostMinor" bigint,
        "PurchasedOn" date,
        "LoanId" uuid,
        "IncludeInNetWorth" boolean NOT NULL,
        "IsClosed" boolean NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_asset_items" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_asset_items_loans_LoanId" FOREIGN KEY ("LoanId") REFERENCES loans ("Id"),
        CONSTRAINT "FK_asset_items_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE TABLE client_interactions (
        "Id" uuid NOT NULL,
        "ClientId" uuid NOT NULL,
        "ProjectId" uuid,
        "Channel" character varying(40) NOT NULL,
        "OccurredAtUtc" timestamp with time zone NOT NULL,
        "Summary" character varying(20000) NOT NULL,
        "Agreed" character varying(20000),
        "FollowUpOn" date,
        "FollowUpDone" boolean NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_client_interactions" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_client_interactions_clients_ClientId" FOREIGN KEY ("ClientId") REFERENCES clients ("Id"),
        CONSTRAINT "FK_client_interactions_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_client_interactions_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE TABLE decision_entries (
        "Id" uuid NOT NULL,
        "Title" character varying(500) NOT NULL,
        "DecidedOn" date NOT NULL,
        "Context" character varying(20000),
        "Options" character varying(20000),
        "Choice" character varying(4000) NOT NULL,
        "Reasoning" character varying(20000),
        "ExpectedOutcome" character varying(20000),
        "Confidence" integer,
        "ReviewOn" date,
        "ReviewedOn" date,
        "ActualOutcome" character varying(20000),
        "OutcomeRating" integer,
        "GoalId" uuid,
        "ProjectId" uuid,
        "Tags" character varying(1000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_decision_entries" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_decision_entries_goals_GoalId" FOREIGN KEY ("GoalId") REFERENCES goals ("Id"),
        CONSTRAINT "FK_decision_entries_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_decision_entries_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE TABLE learning_topics (
        "Id" uuid NOT NULL,
        "Title" character varying(500) NOT NULL,
        "Area" character varying(40) NOT NULL,
        "Concept" character varying(50000),
        "HowItWorks" character varying(50000),
        "Architecture" character varying(50000),
        "Examples" character varying(50000),
        "Exercises" character varying(20000),
        "OwnExplanation" character varying(50000),
        "Notes" character varying(20000),
        "UnderstoodOn" date,
        "VisualizedOn" date,
        "ImplementedOn" date,
        "ExplainedOn" date,
        "RevisedOn" date,
        "NextRevisionDate" date,
        "AssessmentScore" integer,
        "AssessedOn" date,
        "SkillId" uuid,
        "RoadmapId" uuid,
        "ProjectId" uuid,
        "SortOrder" integer NOT NULL,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_learning_topics" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_learning_topics_learning_roadmaps_RoadmapId" FOREIGN KEY ("RoadmapId") REFERENCES learning_roadmaps ("Id"),
        CONSTRAINT "FK_learning_topics_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_learning_topics_skills_SkillId" FOREIGN KEY ("SkillId") REFERENCES skills ("Id"),
        CONSTRAINT "FK_learning_topics_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE TABLE library_items (
        "Id" uuid NOT NULL,
        "Title" character varying(500) NOT NULL,
        "Author" character varying(500),
        "Kind" character varying(40) NOT NULL,
        "Status" character varying(40) NOT NULL,
        "Url" character varying(2000),
        "TotalUnits" integer,
        "CurrentUnit" integer,
        "StartedOn" date,
        "FinishedOn" date,
        "Rating" integer,
        "Notes" character varying(20000),
        "Tags" character varying(1000),
        "SkillId" uuid,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_library_items" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_library_items_skills_SkillId" FOREIGN KEY ("SkillId") REFERENCES skills ("Id"),
        CONSTRAINT "FK_library_items_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE TABLE life_events (
        "Id" uuid NOT NULL,
        "Title" character varying(500) NOT NULL,
        "Kind" character varying(40) NOT NULL,
        "EventDate" date NOT NULL,
        "RepeatsYearly" boolean NOT NULL,
        "Description" character varying(20000),
        "GoalId" uuid,
        "Tags" character varying(1000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_life_events" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_life_events_goals_GoalId" FOREIGN KEY ("GoalId") REFERENCES goals ("Id"),
        CONSTRAINT "FK_life_events_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE TABLE period_reviews (
        "Id" uuid NOT NULL,
        "Kind" character varying(40) NOT NULL,
        "StartDate" date NOT NULL,
        "EndDate" date NOT NULL,
        "WentWell" character varying(20000),
        "DidNotWork" character varying(20000),
        "Improved" character varying(20000),
        "Unfinished" character varying(20000),
        "TimeWasted" character varying(20000),
        "NextChanges" character varying(20000),
        "Rating" integer,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_period_reviews" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_period_reviews_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE TABLE record_links (
        "Id" uuid NOT NULL,
        "FromType" character varying(500) NOT NULL,
        "FromId" uuid NOT NULL,
        "ToType" character varying(500) NOT NULL,
        "ToId" uuid NOT NULL,
        "Label" character varying(500),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_record_links" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_record_links_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE TABLE salary_allocations (
        "Id" uuid NOT NULL,
        "Month" date NOT NULL,
        "SalaryMinor" bigint NOT NULL,
        "CommitmentsMinor" bigint NOT NULL,
        "EssentialsMinor" bigint NOT NULL,
        "EmergencyMinor" bigint NOT NULL,
        "GoalsMinor" bigint NOT NULL,
        "InvestmentsMinor" bigint NOT NULL,
        "FlexibleMinor" bigint NOT NULL,
        "TransactionId" uuid,
        "ConfirmedAtUtc" timestamp with time zone NOT NULL,
        "Notes" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_salary_allocations" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_salary_allocations_transactions_TransactionId" FOREIGN KEY ("TransactionId") REFERENCES transactions ("Id"),
        CONSTRAINT "FK_salary_allocations_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE TABLE service_incidents (
        "Id" uuid NOT NULL,
        "Title" character varying(500) NOT NULL,
        "ProjectId" uuid,
        "InfraAssetId" uuid,
        "DeploymentId" uuid,
        "Severity" character varying(40) NOT NULL,
        "Status" character varying(40) NOT NULL,
        "StartedAtUtc" timestamp with time zone NOT NULL,
        "ResolvedAtUtc" timestamp with time zone,
        "Impact" character varying(4000),
        "Timeline" character varying(20000),
        "RootCause" character varying(20000),
        "Resolution" character varying(20000),
        "Prevention" character varying(20000),
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_service_incidents" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_service_incidents_deployments_DeploymentId" FOREIGN KEY ("DeploymentId") REFERENCES deployments ("Id"),
        CONSTRAINT "FK_service_incidents_infra_assets_InfraAssetId" FOREIGN KEY ("InfraAssetId") REFERENCES infra_assets ("Id"),
        CONSTRAINT "FK_service_incidents_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_service_incidents_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE TABLE learning_entries (
        "Id" uuid NOT NULL,
        "Topic" character varying(500) NOT NULL,
        "LearnedOn" date NOT NULL,
        "Details" character varying(20000),
        "WhyItMatters" character varying(20000),
        "PracticalUse" character varying(20000),
        "Examples" character varying(50000),
        "RelatedConcepts" character varying(4000),
        "SelfAssessment" integer,
        "NextRevisionDate" date,
        "RevisedOn" date,
        "LearningTopicId" uuid,
        "SkillId" uuid,
        "ProjectId" uuid,
        "UserId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "Version" bigint NOT NULL,
        "IsDeleted" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        CONSTRAINT "PK_learning_entries" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_learning_entries_learning_topics_LearningTopicId" FOREIGN KEY ("LearningTopicId") REFERENCES learning_topics ("Id"),
        CONSTRAINT "FK_learning_entries_projects_ProjectId" FOREIGN KEY ("ProjectId") REFERENCES projects ("Id"),
        CONSTRAINT "FK_learning_entries_skills_SkillId" FOREIGN KEY ("SkillId") REFERENCES skills ("Id"),
        CONSTRAINT "FK_learning_entries_users_UserId" FOREIGN KEY ("UserId") REFERENCES users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_architecture_diagrams_InfraAssetId" ON architecture_diagrams ("InfraAssetId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_architecture_diagrams_ProjectId" ON architecture_diagrams ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_architecture_diagrams_UserId_UpdatedAtUtc" ON architecture_diagrams ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_asset_items_LoanId" ON asset_items ("LoanId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_asset_items_UserId_UpdatedAtUtc" ON asset_items ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_client_interactions_ClientId" ON client_interactions ("ClientId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_client_interactions_ProjectId" ON client_interactions ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_client_interactions_UserId_UpdatedAtUtc" ON client_interactions ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_decision_entries_GoalId" ON decision_entries ("GoalId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_decision_entries_ProjectId" ON decision_entries ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_decision_entries_UserId_UpdatedAtUtc" ON decision_entries ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_learning_entries_LearningTopicId" ON learning_entries ("LearningTopicId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_learning_entries_ProjectId" ON learning_entries ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_learning_entries_SkillId" ON learning_entries ("SkillId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_learning_entries_UserId_UpdatedAtUtc" ON learning_entries ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_learning_topics_ProjectId" ON learning_topics ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_learning_topics_RoadmapId" ON learning_topics ("RoadmapId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_learning_topics_SkillId" ON learning_topics ("SkillId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_learning_topics_UserId_UpdatedAtUtc" ON learning_topics ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_library_items_SkillId" ON library_items ("SkillId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_library_items_UserId_UpdatedAtUtc" ON library_items ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_life_events_GoalId" ON life_events ("GoalId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_life_events_UserId_EventDate" ON life_events ("UserId", "EventDate");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_life_events_UserId_UpdatedAtUtc" ON life_events ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_period_reviews_UserId_UpdatedAtUtc" ON period_reviews ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_record_links_UserId_FromId" ON record_links ("UserId", "FromId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_record_links_UserId_ToId" ON record_links ("UserId", "ToId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_record_links_UserId_UpdatedAtUtc" ON record_links ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_salary_allocations_TransactionId" ON salary_allocations ("TransactionId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_salary_allocations_UserId_UpdatedAtUtc" ON salary_allocations ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_service_incidents_DeploymentId" ON service_incidents ("DeploymentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_service_incidents_InfraAssetId" ON service_incidents ("InfraAssetId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_service_incidents_ProjectId" ON service_incidents ("ProjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    CREATE INDEX "IX_service_incidents_UserId_UpdatedAtUtc" ON service_incidents ("UserId", "UpdatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261230234145_PersonalOs') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261230234145_PersonalOs', '9.0.10');
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261231011102_InfraDetails') THEN
    ALTER TABLE infra_assets ADD "OperatingSystem" character varying(500);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261231011102_InfraDetails') THEN
    ALTER TABLE infra_assets ADD "WebServer" character varying(500);
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM __ef_migrations_history WHERE "MigrationId" = '20261231011102_InfraDetails') THEN
    INSERT INTO __ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261231011102_InfraDetails', '9.0.10');
    END IF;
END $EF$;
COMMIT;

