using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Core360.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class DevDeskFoundation : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<string>(
                name: "AcceptanceCriteria",
                table: "task_items",
                type: "character varying(20000)",
                maxLength: 20000,
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "ActualMinutes",
                table: "task_items",
                type: "integer",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "DevStage",
                table: "task_items",
                type: "character varying(40)",
                maxLength: 40,
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "ReleaseId",
                table: "task_items",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "Category",
                table: "projects",
                type: "character varying(500)",
                maxLength: 500,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "ColorHex",
                table: "projects",
                type: "character varying(500)",
                maxLength: 500,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "CurrentVersion",
                table: "projects",
                type: "character varying(500)",
                maxLength: 500,
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "GoalId",
                table: "projects",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "LogoDocumentId",
                table: "projects",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "Priority",
                table: "projects",
                type: "character varying(40)",
                maxLength: 40,
                nullable: false,
                defaultValue: "Medium");

            migrationBuilder.AddColumn<string>(
                name: "ProjectType",
                table: "projects",
                type: "character varying(40)",
                maxLength: 40,
                nullable: false,
                defaultValue: "Other");

            migrationBuilder.AddColumn<string>(
                name: "KnowledgeType",
                table: "notes",
                type: "character varying(40)",
                maxLength: 40,
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "ProjectId",
                table: "notes",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "SourceUrl",
                table: "notes",
                type: "character varying(2000)",
                maxLength: 2000,
                nullable: true);

            migrationBuilder.CreateTable(
                name: "code_snippets",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Title = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Description = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    Language = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Category = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    Tags = table.Column<string>(type: "character varying(1000)", maxLength: 1000, nullable: true),
                    IsFavorite = table.Column<bool>(type: "boolean", nullable: false),
                    UsageExample = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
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
                    table.PrimaryKey("PK_code_snippets", x => x.Id);
                    table.ForeignKey(
                        name: "FK_code_snippets_projects_ProjectId",
                        column: x => x.ProjectId,
                        principalTable: "projects",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_code_snippets_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "project_environments",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    ProjectId = table.Column<Guid>(type: "uuid", nullable: false),
                    Name = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Kind = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    Url = table.Column<string>(type: "character varying(2000)", maxLength: 2000, nullable: true),
                    Branch = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    Notes = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    SortOrder = table.Column<double>(type: "double precision", nullable: false),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_project_environments", x => x.Id);
                    table.ForeignKey(
                        name: "FK_project_environments_projects_ProjectId",
                        column: x => x.ProjectId,
                        principalTable: "projects",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_project_environments_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "snippet_files",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    SnippetId = table.Column<Guid>(type: "uuid", nullable: false),
                    FileName = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Language = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    Content = table.Column<string>(type: "character varying(200000)", maxLength: 200000, nullable: false),
                    SortOrder = table.Column<double>(type: "double precision", nullable: false),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_snippet_files", x => x.Id);
                    table.ForeignKey(
                        name: "FK_snippet_files_code_snippets_SnippetId",
                        column: x => x.SnippetId,
                        principalTable: "code_snippets",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_snippet_files_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "dev_issues",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    ProjectId = table.Column<Guid>(type: "uuid", nullable: false),
                    Title = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Description = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    Severity = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    Priority = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    Status = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    EnvironmentId = table.Column<Guid>(type: "uuid", nullable: true),
                    EnvironmentText = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    AffectedVersion = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    FixedVersion = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    FixedInReleaseId = table.Column<Guid>(type: "uuid", nullable: true),
                    StepsToReproduce = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    ExpectedBehavior = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    ActualBehavior = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    ErrorLog = table.Column<string>(type: "character varying(100000)", maxLength: 100000, nullable: true),
                    RootCause = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    Resolution = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    RelatedRefs = table.Column<string>(type: "character varying(4000)", maxLength: 4000, nullable: true),
                    Tags = table.Column<string>(type: "character varying(1000)", maxLength: 1000, nullable: true),
                    TaskItemId = table.Column<Guid>(type: "uuid", nullable: true),
                    ReportedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    ResolvedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    ClosedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_dev_issues", x => x.Id);
                    table.ForeignKey(
                        name: "FK_dev_issues_project_environments_EnvironmentId",
                        column: x => x.EnvironmentId,
                        principalTable: "project_environments",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_dev_issues_project_releases_FixedInReleaseId",
                        column: x => x.FixedInReleaseId,
                        principalTable: "project_releases",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_dev_issues_projects_ProjectId",
                        column: x => x.ProjectId,
                        principalTable: "projects",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_dev_issues_task_items_TaskItemId",
                        column: x => x.TaskItemId,
                        principalTable: "task_items",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_dev_issues_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "snippet_revisions",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    SnippetId = table.Column<Guid>(type: "uuid", nullable: false),
                    SnippetFileId = table.Column<Guid>(type: "uuid", nullable: false),
                    FileName = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Content = table.Column<string>(type: "character varying(200000)", maxLength: 200000, nullable: false),
                    CapturedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_snippet_revisions", x => x.Id);
                    table.ForeignKey(
                        name: "FK_snippet_revisions_code_snippets_SnippetId",
                        column: x => x.SnippetId,
                        principalTable: "code_snippets",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_snippet_revisions_snippet_files_SnippetFileId",
                        column: x => x.SnippetFileId,
                        principalTable: "snippet_files",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_snippet_revisions_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateIndex(
                name: "IX_task_items_ReleaseId",
                table: "task_items",
                column: "ReleaseId");

            migrationBuilder.CreateIndex(
                name: "IX_task_items_UserId_ProjectId_DevStage",
                table: "task_items",
                columns: new[] { "UserId", "ProjectId", "DevStage" });

            migrationBuilder.CreateIndex(
                name: "IX_projects_GoalId",
                table: "projects",
                column: "GoalId");

            migrationBuilder.CreateIndex(
                name: "IX_projects_LogoDocumentId",
                table: "projects",
                column: "LogoDocumentId");

            migrationBuilder.CreateIndex(
                name: "IX_notes_ProjectId",
                table: "notes",
                column: "ProjectId");

            migrationBuilder.CreateIndex(
                name: "IX_code_snippets_ProjectId",
                table: "code_snippets",
                column: "ProjectId");

            migrationBuilder.CreateIndex(
                name: "IX_code_snippets_UserId_UpdatedAtUtc",
                table: "code_snippets",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_dev_issues_EnvironmentId",
                table: "dev_issues",
                column: "EnvironmentId");

            migrationBuilder.CreateIndex(
                name: "IX_dev_issues_FixedInReleaseId",
                table: "dev_issues",
                column: "FixedInReleaseId");

            migrationBuilder.CreateIndex(
                name: "IX_dev_issues_ProjectId",
                table: "dev_issues",
                column: "ProjectId");

            migrationBuilder.CreateIndex(
                name: "IX_dev_issues_TaskItemId",
                table: "dev_issues",
                column: "TaskItemId");

            migrationBuilder.CreateIndex(
                name: "IX_dev_issues_UserId_ProjectId_Status",
                table: "dev_issues",
                columns: new[] { "UserId", "ProjectId", "Status" });

            migrationBuilder.CreateIndex(
                name: "IX_dev_issues_UserId_UpdatedAtUtc",
                table: "dev_issues",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_project_environments_ProjectId",
                table: "project_environments",
                column: "ProjectId");

            migrationBuilder.CreateIndex(
                name: "IX_project_environments_UserId_UpdatedAtUtc",
                table: "project_environments",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_snippet_files_SnippetId",
                table: "snippet_files",
                column: "SnippetId");

            migrationBuilder.CreateIndex(
                name: "IX_snippet_files_UserId_UpdatedAtUtc",
                table: "snippet_files",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_snippet_revisions_SnippetFileId",
                table: "snippet_revisions",
                column: "SnippetFileId");

            migrationBuilder.CreateIndex(
                name: "IX_snippet_revisions_SnippetId",
                table: "snippet_revisions",
                column: "SnippetId");

            migrationBuilder.CreateIndex(
                name: "IX_snippet_revisions_UserId_UpdatedAtUtc",
                table: "snippet_revisions",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.AddForeignKey(
                name: "FK_notes_projects_ProjectId",
                table: "notes",
                column: "ProjectId",
                principalTable: "projects",
                principalColumn: "Id");

            migrationBuilder.AddForeignKey(
                name: "FK_projects_documents_LogoDocumentId",
                table: "projects",
                column: "LogoDocumentId",
                principalTable: "documents",
                principalColumn: "Id");

            migrationBuilder.AddForeignKey(
                name: "FK_projects_goals_GoalId",
                table: "projects",
                column: "GoalId",
                principalTable: "goals",
                principalColumn: "Id");

            migrationBuilder.AddForeignKey(
                name: "FK_task_items_project_releases_ReleaseId",
                table: "task_items",
                column: "ReleaseId",
                principalTable: "project_releases",
                principalColumn: "Id");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropForeignKey(
                name: "FK_notes_projects_ProjectId",
                table: "notes");

            migrationBuilder.DropForeignKey(
                name: "FK_projects_documents_LogoDocumentId",
                table: "projects");

            migrationBuilder.DropForeignKey(
                name: "FK_projects_goals_GoalId",
                table: "projects");

            migrationBuilder.DropForeignKey(
                name: "FK_task_items_project_releases_ReleaseId",
                table: "task_items");

            migrationBuilder.DropTable(
                name: "dev_issues");

            migrationBuilder.DropTable(
                name: "snippet_revisions");

            migrationBuilder.DropTable(
                name: "project_environments");

            migrationBuilder.DropTable(
                name: "snippet_files");

            migrationBuilder.DropTable(
                name: "code_snippets");

            migrationBuilder.DropIndex(
                name: "IX_task_items_ReleaseId",
                table: "task_items");

            migrationBuilder.DropIndex(
                name: "IX_task_items_UserId_ProjectId_DevStage",
                table: "task_items");

            migrationBuilder.DropIndex(
                name: "IX_projects_GoalId",
                table: "projects");

            migrationBuilder.DropIndex(
                name: "IX_projects_LogoDocumentId",
                table: "projects");

            migrationBuilder.DropIndex(
                name: "IX_notes_ProjectId",
                table: "notes");

            migrationBuilder.DropColumn(
                name: "AcceptanceCriteria",
                table: "task_items");

            migrationBuilder.DropColumn(
                name: "ActualMinutes",
                table: "task_items");

            migrationBuilder.DropColumn(
                name: "DevStage",
                table: "task_items");

            migrationBuilder.DropColumn(
                name: "ReleaseId",
                table: "task_items");

            migrationBuilder.DropColumn(
                name: "Category",
                table: "projects");

            migrationBuilder.DropColumn(
                name: "ColorHex",
                table: "projects");

            migrationBuilder.DropColumn(
                name: "CurrentVersion",
                table: "projects");

            migrationBuilder.DropColumn(
                name: "GoalId",
                table: "projects");

            migrationBuilder.DropColumn(
                name: "LogoDocumentId",
                table: "projects");

            migrationBuilder.DropColumn(
                name: "Priority",
                table: "projects");

            migrationBuilder.DropColumn(
                name: "ProjectType",
                table: "projects");

            migrationBuilder.DropColumn(
                name: "KnowledgeType",
                table: "notes");

            migrationBuilder.DropColumn(
                name: "ProjectId",
                table: "notes");

            migrationBuilder.DropColumn(
                name: "SourceUrl",
                table: "notes");
        }
    }
}
