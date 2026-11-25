using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Core360.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class PassiveSignals : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "signal_days",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Date = table.Column<DateOnly>(type: "date", nullable: false),
                    IsApproximate = table.Column<bool>(type: "boolean", nullable: false),
                    ScreenOnMinutes = table.Column<int>(type: "integer", nullable: true),
                    UnlockCount = table.Column<int>(type: "integer", nullable: true),
                    LongestFreeStartUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    LongestFreeEndUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    LongestFreeMinutes = table.Column<int>(type: "integer", nullable: true),
                    FirstUnlockAfterFreeUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    SleepEstimateStartUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    SleepEstimateEndUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    WakeUnlockUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    LateNightScreenMinutes = table.Column<int>(type: "integer", nullable: true),
                    DistractionMinutes = table.Column<int>(type: "integer", nullable: true),
                    StudyAppMinutes = table.Column<int>(type: "integer", nullable: true),
                    DistractionDuringStudyMinutes = table.Column<int>(type: "integer", nullable: true),
                    StudyAppDuringStudyMinutes = table.Column<int>(type: "integer", nullable: true),
                    DoomscrollSessions = table.Column<int>(type: "integer", nullable: true),
                    Steps = table.Column<int>(type: "integer", nullable: true),
                    LongestStillOnShiftMinutes = table.Column<int>(type: "integer", nullable: true),
                    WorkplaceArrivalUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    WorkplaceDepartureUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    NotificationsByHour = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_signal_days", x => x.Id);
                    table.ForeignKey(
                        name: "FK_signal_days_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateIndex(
                name: "IX_signal_days_UserId_Date",
                table: "signal_days",
                columns: new[] { "UserId", "Date" },
                unique: true,
                filter: "\"IsDeleted\" = FALSE");

            migrationBuilder.CreateIndex(
                name: "IX_signal_days_UserId_UpdatedAtUtc",
                table: "signal_days",
                columns: new[] { "UserId", "UpdatedAtUtc" });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "signal_days");
        }
    }
}
