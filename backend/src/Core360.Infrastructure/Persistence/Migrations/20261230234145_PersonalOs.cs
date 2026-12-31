using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Core360.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class PersonalOs : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "architecture_diagrams",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Title = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Kind = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    DiagramText = table.Column<string>(type: "character varying(50000)", maxLength: 50000, nullable: false),
                    Notes = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    ProjectId = table.Column<Guid>(type: "uuid", nullable: true),
                    InfraAssetId = table.Column<Guid>(type: "uuid", nullable: true),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_architecture_diagrams", x => x.Id);
                    table.ForeignKey(
                        name: "FK_architecture_diagrams_infra_assets_InfraAssetId",
                        column: x => x.InfraAssetId,
                        principalTable: "infra_assets",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_architecture_diagrams_projects_ProjectId",
                        column: x => x.ProjectId,
                        principalTable: "projects",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_architecture_diagrams_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "asset_items",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Name = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Kind = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    ValueMinor = table.Column<long>(type: "bigint", nullable: false),
                    Currency = table.Column<string>(type: "character varying(3)", maxLength: 3, nullable: false),
                    ValuedOn = table.Column<DateOnly>(type: "date", nullable: false),
                    PurchaseCostMinor = table.Column<long>(type: "bigint", nullable: true),
                    PurchasedOn = table.Column<DateOnly>(type: "date", nullable: true),
                    LoanId = table.Column<Guid>(type: "uuid", nullable: true),
                    IncludeInNetWorth = table.Column<bool>(type: "boolean", nullable: false),
                    IsClosed = table.Column<bool>(type: "boolean", nullable: false),
                    Notes = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_asset_items", x => x.Id);
                    table.ForeignKey(
                        name: "FK_asset_items_loans_LoanId",
                        column: x => x.LoanId,
                        principalTable: "loans",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_asset_items_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "client_interactions",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    ClientId = table.Column<Guid>(type: "uuid", nullable: false),
                    ProjectId = table.Column<Guid>(type: "uuid", nullable: true),
                    Channel = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    OccurredAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Summary = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: false),
                    Agreed = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    FollowUpOn = table.Column<DateOnly>(type: "date", nullable: true),
                    FollowUpDone = table.Column<bool>(type: "boolean", nullable: false),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_client_interactions", x => x.Id);
                    table.ForeignKey(
                        name: "FK_client_interactions_clients_ClientId",
                        column: x => x.ClientId,
                        principalTable: "clients",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_client_interactions_projects_ProjectId",
                        column: x => x.ProjectId,
                        principalTable: "projects",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_client_interactions_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "decision_entries",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Title = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    DecidedOn = table.Column<DateOnly>(type: "date", nullable: false),
                    Context = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    Options = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    Choice = table.Column<string>(type: "character varying(4000)", maxLength: 4000, nullable: false),
                    Reasoning = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    ExpectedOutcome = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    Confidence = table.Column<int>(type: "integer", nullable: true),
                    ReviewOn = table.Column<DateOnly>(type: "date", nullable: true),
                    ReviewedOn = table.Column<DateOnly>(type: "date", nullable: true),
                    ActualOutcome = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    OutcomeRating = table.Column<int>(type: "integer", nullable: true),
                    GoalId = table.Column<Guid>(type: "uuid", nullable: true),
                    ProjectId = table.Column<Guid>(type: "uuid", nullable: true),
                    Tags = table.Column<string>(type: "character varying(1000)", maxLength: 1000, nullable: true),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_decision_entries", x => x.Id);
                    table.ForeignKey(
                        name: "FK_decision_entries_goals_GoalId",
                        column: x => x.GoalId,
                        principalTable: "goals",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_decision_entries_projects_ProjectId",
                        column: x => x.ProjectId,
                        principalTable: "projects",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_decision_entries_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "learning_topics",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Title = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Area = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    Concept = table.Column<string>(type: "character varying(50000)", maxLength: 50000, nullable: true),
                    HowItWorks = table.Column<string>(type: "character varying(50000)", maxLength: 50000, nullable: true),
                    Architecture = table.Column<string>(type: "character varying(50000)", maxLength: 50000, nullable: true),
                    Examples = table.Column<string>(type: "character varying(50000)", maxLength: 50000, nullable: true),
                    Exercises = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    OwnExplanation = table.Column<string>(type: "character varying(50000)", maxLength: 50000, nullable: true),
                    Notes = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    UnderstoodOn = table.Column<DateOnly>(type: "date", nullable: true),
                    VisualizedOn = table.Column<DateOnly>(type: "date", nullable: true),
                    ImplementedOn = table.Column<DateOnly>(type: "date", nullable: true),
                    ExplainedOn = table.Column<DateOnly>(type: "date", nullable: true),
                    RevisedOn = table.Column<DateOnly>(type: "date", nullable: true),
                    NextRevisionDate = table.Column<DateOnly>(type: "date", nullable: true),
                    AssessmentScore = table.Column<int>(type: "integer", nullable: true),
                    AssessedOn = table.Column<DateOnly>(type: "date", nullable: true),
                    SkillId = table.Column<Guid>(type: "uuid", nullable: true),
                    RoadmapId = table.Column<Guid>(type: "uuid", nullable: true),
                    ProjectId = table.Column<Guid>(type: "uuid", nullable: true),
                    SortOrder = table.Column<int>(type: "integer", nullable: false),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_learning_topics", x => x.Id);
                    table.ForeignKey(
                        name: "FK_learning_topics_learning_roadmaps_RoadmapId",
                        column: x => x.RoadmapId,
                        principalTable: "learning_roadmaps",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_learning_topics_projects_ProjectId",
                        column: x => x.ProjectId,
                        principalTable: "projects",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_learning_topics_skills_SkillId",
                        column: x => x.SkillId,
                        principalTable: "skills",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_learning_topics_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "library_items",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Title = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Author = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    Kind = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    Status = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    Url = table.Column<string>(type: "character varying(2000)", maxLength: 2000, nullable: true),
                    TotalUnits = table.Column<int>(type: "integer", nullable: true),
                    CurrentUnit = table.Column<int>(type: "integer", nullable: true),
                    StartedOn = table.Column<DateOnly>(type: "date", nullable: true),
                    FinishedOn = table.Column<DateOnly>(type: "date", nullable: true),
                    Rating = table.Column<int>(type: "integer", nullable: true),
                    Notes = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    Tags = table.Column<string>(type: "character varying(1000)", maxLength: 1000, nullable: true),
                    SkillId = table.Column<Guid>(type: "uuid", nullable: true),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_library_items", x => x.Id);
                    table.ForeignKey(
                        name: "FK_library_items_skills_SkillId",
                        column: x => x.SkillId,
                        principalTable: "skills",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_library_items_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "life_events",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Title = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Kind = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    EventDate = table.Column<DateOnly>(type: "date", nullable: false),
                    RepeatsYearly = table.Column<bool>(type: "boolean", nullable: false),
                    Description = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    GoalId = table.Column<Guid>(type: "uuid", nullable: true),
                    Tags = table.Column<string>(type: "character varying(1000)", maxLength: 1000, nullable: true),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_life_events", x => x.Id);
                    table.ForeignKey(
                        name: "FK_life_events_goals_GoalId",
                        column: x => x.GoalId,
                        principalTable: "goals",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_life_events_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "period_reviews",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Kind = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    StartDate = table.Column<DateOnly>(type: "date", nullable: false),
                    EndDate = table.Column<DateOnly>(type: "date", nullable: false),
                    WentWell = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    DidNotWork = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    Improved = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    Unfinished = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    TimeWasted = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    NextChanges = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    Rating = table.Column<int>(type: "integer", nullable: true),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_period_reviews", x => x.Id);
                    table.ForeignKey(
                        name: "FK_period_reviews_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "record_links",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    FromType = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    FromId = table.Column<Guid>(type: "uuid", nullable: false),
                    ToType = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    ToId = table.Column<Guid>(type: "uuid", nullable: false),
                    Label = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_record_links", x => x.Id);
                    table.ForeignKey(
                        name: "FK_record_links_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "salary_allocations",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Month = table.Column<DateOnly>(type: "date", nullable: false),
                    SalaryMinor = table.Column<long>(type: "bigint", nullable: false),
                    CommitmentsMinor = table.Column<long>(type: "bigint", nullable: false),
                    EssentialsMinor = table.Column<long>(type: "bigint", nullable: false),
                    EmergencyMinor = table.Column<long>(type: "bigint", nullable: false),
                    GoalsMinor = table.Column<long>(type: "bigint", nullable: false),
                    InvestmentsMinor = table.Column<long>(type: "bigint", nullable: false),
                    FlexibleMinor = table.Column<long>(type: "bigint", nullable: false),
                    TransactionId = table.Column<Guid>(type: "uuid", nullable: true),
                    ConfirmedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Notes = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_salary_allocations", x => x.Id);
                    table.ForeignKey(
                        name: "FK_salary_allocations_transactions_TransactionId",
                        column: x => x.TransactionId,
                        principalTable: "transactions",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_salary_allocations_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "service_incidents",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Title = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    ProjectId = table.Column<Guid>(type: "uuid", nullable: true),
                    InfraAssetId = table.Column<Guid>(type: "uuid", nullable: true),
                    DeploymentId = table.Column<Guid>(type: "uuid", nullable: true),
                    Severity = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    Status = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    StartedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    ResolvedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    Impact = table.Column<string>(type: "character varying(4000)", maxLength: 4000, nullable: true),
                    Timeline = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    RootCause = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    Resolution = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    Prevention = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_service_incidents", x => x.Id);
                    table.ForeignKey(
                        name: "FK_service_incidents_deployments_DeploymentId",
                        column: x => x.DeploymentId,
                        principalTable: "deployments",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_service_incidents_infra_assets_InfraAssetId",
                        column: x => x.InfraAssetId,
                        principalTable: "infra_assets",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_service_incidents_projects_ProjectId",
                        column: x => x.ProjectId,
                        principalTable: "projects",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_service_incidents_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "learning_entries",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Topic = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    LearnedOn = table.Column<DateOnly>(type: "date", nullable: false),
                    Details = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    WhyItMatters = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    PracticalUse = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    Examples = table.Column<string>(type: "character varying(50000)", maxLength: 50000, nullable: true),
                    RelatedConcepts = table.Column<string>(type: "character varying(4000)", maxLength: 4000, nullable: true),
                    SelfAssessment = table.Column<int>(type: "integer", nullable: true),
                    NextRevisionDate = table.Column<DateOnly>(type: "date", nullable: true),
                    RevisedOn = table.Column<DateOnly>(type: "date", nullable: true),
                    LearningTopicId = table.Column<Guid>(type: "uuid", nullable: true),
                    SkillId = table.Column<Guid>(type: "uuid", nullable: true),
                    ProjectId = table.Column<Guid>(type: "uuid", nullable: true),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_learning_entries", x => x.Id);
                    table.ForeignKey(
                        name: "FK_learning_entries_learning_topics_LearningTopicId",
                        column: x => x.LearningTopicId,
                        principalTable: "learning_topics",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_learning_entries_projects_ProjectId",
                        column: x => x.ProjectId,
                        principalTable: "projects",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_learning_entries_skills_SkillId",
                        column: x => x.SkillId,
                        principalTable: "skills",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_learning_entries_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateIndex(
                name: "IX_architecture_diagrams_InfraAssetId",
                table: "architecture_diagrams",
                column: "InfraAssetId");

            migrationBuilder.CreateIndex(
                name: "IX_architecture_diagrams_ProjectId",
                table: "architecture_diagrams",
                column: "ProjectId");

            migrationBuilder.CreateIndex(
                name: "IX_architecture_diagrams_UserId_UpdatedAtUtc",
                table: "architecture_diagrams",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_asset_items_LoanId",
                table: "asset_items",
                column: "LoanId");

            migrationBuilder.CreateIndex(
                name: "IX_asset_items_UserId_UpdatedAtUtc",
                table: "asset_items",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_client_interactions_ClientId",
                table: "client_interactions",
                column: "ClientId");

            migrationBuilder.CreateIndex(
                name: "IX_client_interactions_ProjectId",
                table: "client_interactions",
                column: "ProjectId");

            migrationBuilder.CreateIndex(
                name: "IX_client_interactions_UserId_UpdatedAtUtc",
                table: "client_interactions",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_decision_entries_GoalId",
                table: "decision_entries",
                column: "GoalId");

            migrationBuilder.CreateIndex(
                name: "IX_decision_entries_ProjectId",
                table: "decision_entries",
                column: "ProjectId");

            migrationBuilder.CreateIndex(
                name: "IX_decision_entries_UserId_UpdatedAtUtc",
                table: "decision_entries",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_learning_entries_LearningTopicId",
                table: "learning_entries",
                column: "LearningTopicId");

            migrationBuilder.CreateIndex(
                name: "IX_learning_entries_ProjectId",
                table: "learning_entries",
                column: "ProjectId");

            migrationBuilder.CreateIndex(
                name: "IX_learning_entries_SkillId",
                table: "learning_entries",
                column: "SkillId");

            migrationBuilder.CreateIndex(
                name: "IX_learning_entries_UserId_UpdatedAtUtc",
                table: "learning_entries",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_learning_topics_ProjectId",
                table: "learning_topics",
                column: "ProjectId");

            migrationBuilder.CreateIndex(
                name: "IX_learning_topics_RoadmapId",
                table: "learning_topics",
                column: "RoadmapId");

            migrationBuilder.CreateIndex(
                name: "IX_learning_topics_SkillId",
                table: "learning_topics",
                column: "SkillId");

            migrationBuilder.CreateIndex(
                name: "IX_learning_topics_UserId_UpdatedAtUtc",
                table: "learning_topics",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_library_items_SkillId",
                table: "library_items",
                column: "SkillId");

            migrationBuilder.CreateIndex(
                name: "IX_library_items_UserId_UpdatedAtUtc",
                table: "library_items",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_life_events_GoalId",
                table: "life_events",
                column: "GoalId");

            migrationBuilder.CreateIndex(
                name: "IX_life_events_UserId_EventDate",
                table: "life_events",
                columns: new[] { "UserId", "EventDate" });

            migrationBuilder.CreateIndex(
                name: "IX_life_events_UserId_UpdatedAtUtc",
                table: "life_events",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_period_reviews_UserId_UpdatedAtUtc",
                table: "period_reviews",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_record_links_UserId_FromId",
                table: "record_links",
                columns: new[] { "UserId", "FromId" });

            migrationBuilder.CreateIndex(
                name: "IX_record_links_UserId_ToId",
                table: "record_links",
                columns: new[] { "UserId", "ToId" });

            migrationBuilder.CreateIndex(
                name: "IX_record_links_UserId_UpdatedAtUtc",
                table: "record_links",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_salary_allocations_TransactionId",
                table: "salary_allocations",
                column: "TransactionId");

            migrationBuilder.CreateIndex(
                name: "IX_salary_allocations_UserId_UpdatedAtUtc",
                table: "salary_allocations",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_service_incidents_DeploymentId",
                table: "service_incidents",
                column: "DeploymentId");

            migrationBuilder.CreateIndex(
                name: "IX_service_incidents_InfraAssetId",
                table: "service_incidents",
                column: "InfraAssetId");

            migrationBuilder.CreateIndex(
                name: "IX_service_incidents_ProjectId",
                table: "service_incidents",
                column: "ProjectId");

            migrationBuilder.CreateIndex(
                name: "IX_service_incidents_UserId_UpdatedAtUtc",
                table: "service_incidents",
                columns: new[] { "UserId", "UpdatedAtUtc" });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "architecture_diagrams");

            migrationBuilder.DropTable(
                name: "asset_items");

            migrationBuilder.DropTable(
                name: "client_interactions");

            migrationBuilder.DropTable(
                name: "decision_entries");

            migrationBuilder.DropTable(
                name: "learning_entries");

            migrationBuilder.DropTable(
                name: "library_items");

            migrationBuilder.DropTable(
                name: "life_events");

            migrationBuilder.DropTable(
                name: "period_reviews");

            migrationBuilder.DropTable(
                name: "record_links");

            migrationBuilder.DropTable(
                name: "salary_allocations");

            migrationBuilder.DropTable(
                name: "service_incidents");

            migrationBuilder.DropTable(
                name: "learning_topics");
        }
    }
}
