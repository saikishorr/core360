using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Core360.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class Deployments : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "deployments",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    ProjectId = table.Column<Guid>(type: "uuid", nullable: false),
                    ReleaseId = table.Column<Guid>(type: "uuid", nullable: true),
                    EnvironmentId = table.Column<Guid>(type: "uuid", nullable: true),
                    EnvironmentKind = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    VersionName = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Branch = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    CommitRef = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    Status = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    ScheduledAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    DeployedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    FinishedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    ReleaseNotes = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    MigrationChecklist = table.Column<string>(type: "character varying(4000)", maxLength: 4000, nullable: true),
                    PreDeployChecklist = table.Column<string>(type: "character varying(4000)", maxLength: 4000, nullable: true),
                    PostDeployChecklist = table.Column<string>(type: "character varying(4000)", maxLength: 4000, nullable: true),
                    RollbackInstructions = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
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
                    table.PrimaryKey("PK_deployments", x => x.Id);
                    table.ForeignKey(
                        name: "FK_deployments_project_environments_EnvironmentId",
                        column: x => x.EnvironmentId,
                        principalTable: "project_environments",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_deployments_project_releases_ReleaseId",
                        column: x => x.ReleaseId,
                        principalTable: "project_releases",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_deployments_projects_ProjectId",
                        column: x => x.ProjectId,
                        principalTable: "projects",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_deployments_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateIndex(
                name: "IX_deployments_EnvironmentId",
                table: "deployments",
                column: "EnvironmentId");

            migrationBuilder.CreateIndex(
                name: "IX_deployments_ProjectId",
                table: "deployments",
                column: "ProjectId");

            migrationBuilder.CreateIndex(
                name: "IX_deployments_ReleaseId",
                table: "deployments",
                column: "ReleaseId");

            migrationBuilder.CreateIndex(
                name: "IX_deployments_UserId_ProjectId_ScheduledAtUtc",
                table: "deployments",
                columns: new[] { "UserId", "ProjectId", "ScheduledAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_deployments_UserId_UpdatedAtUtc",
                table: "deployments",
                columns: new[] { "UserId", "UpdatedAtUtc" });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "deployments");
        }
    }
}
