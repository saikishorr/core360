using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Core360.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class Commitments : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<Guid>(
                name: "CommitmentId",
                table: "task_items",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "CommitmentId",
                table: "study_sessions",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "CommitmentId",
                table: "routine_items",
                type: "uuid",
                nullable: true);

            migrationBuilder.CreateTable(
                name: "commitments",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Name = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Kind = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    WeeklyMinutes = table.Column<int>(type: "integer", nullable: false),
                    IsActive = table.Column<bool>(type: "boolean", nullable: false),
                    GoalId = table.Column<Guid>(type: "uuid", nullable: true),
                    RoadmapId = table.Column<Guid>(type: "uuid", nullable: true),
                    SkillId = table.Column<Guid>(type: "uuid", nullable: true),
                    ProjectId = table.Column<Guid>(type: "uuid", nullable: true),
                    ColorHex = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    SortOrder = table.Column<double>(type: "double precision", nullable: false),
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
                    table.PrimaryKey("PK_commitments", x => x.Id);
                    table.ForeignKey(
                        name: "FK_commitments_goals_GoalId",
                        column: x => x.GoalId,
                        principalTable: "goals",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_commitments_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateIndex(
                name: "IX_task_items_CommitmentId",
                table: "task_items",
                column: "CommitmentId");

            migrationBuilder.CreateIndex(
                name: "IX_study_sessions_CommitmentId",
                table: "study_sessions",
                column: "CommitmentId");

            migrationBuilder.CreateIndex(
                name: "IX_routine_items_CommitmentId",
                table: "routine_items",
                column: "CommitmentId");

            migrationBuilder.CreateIndex(
                name: "IX_commitments_GoalId",
                table: "commitments",
                column: "GoalId");

            migrationBuilder.CreateIndex(
                name: "IX_commitments_UserId_UpdatedAtUtc",
                table: "commitments",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.AddForeignKey(
                name: "FK_routine_items_commitments_CommitmentId",
                table: "routine_items",
                column: "CommitmentId",
                principalTable: "commitments",
                principalColumn: "Id");

            migrationBuilder.AddForeignKey(
                name: "FK_study_sessions_commitments_CommitmentId",
                table: "study_sessions",
                column: "CommitmentId",
                principalTable: "commitments",
                principalColumn: "Id");

            migrationBuilder.AddForeignKey(
                name: "FK_task_items_commitments_CommitmentId",
                table: "task_items",
                column: "CommitmentId",
                principalTable: "commitments",
                principalColumn: "Id");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropForeignKey(
                name: "FK_routine_items_commitments_CommitmentId",
                table: "routine_items");

            migrationBuilder.DropForeignKey(
                name: "FK_study_sessions_commitments_CommitmentId",
                table: "study_sessions");

            migrationBuilder.DropForeignKey(
                name: "FK_task_items_commitments_CommitmentId",
                table: "task_items");

            migrationBuilder.DropTable(
                name: "commitments");

            migrationBuilder.DropIndex(
                name: "IX_task_items_CommitmentId",
                table: "task_items");

            migrationBuilder.DropIndex(
                name: "IX_study_sessions_CommitmentId",
                table: "study_sessions");

            migrationBuilder.DropIndex(
                name: "IX_routine_items_CommitmentId",
                table: "routine_items");

            migrationBuilder.DropColumn(
                name: "CommitmentId",
                table: "task_items");

            migrationBuilder.DropColumn(
                name: "CommitmentId",
                table: "study_sessions");

            migrationBuilder.DropColumn(
                name: "CommitmentId",
                table: "routine_items");
        }
    }
}
