using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Core360.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class ShiftRoutines : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<int>(
                name: "Interruptions",
                table: "health_records",
                type: "integer",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "Source",
                table: "health_records",
                type: "character varying(40)",
                maxLength: 40,
                nullable: false,
                defaultValue: "Manual");

            migrationBuilder.AddColumn<string>(
                name: "TargetMetric",
                table: "goals",
                type: "character varying(40)",
                maxLength: 40,
                nullable: true);

            migrationBuilder.AddColumn<decimal>(
                name: "TargetValue",
                table: "goals",
                type: "numeric(18,4)",
                precision: 18,
                scale: 4,
                nullable: true);

            migrationBuilder.AddColumn<bool>(
                name: "IsUserEdited",
                table: "calendar_events",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.AddColumn<DateOnly>(
                name: "RoutineDate",
                table: "calendar_events",
                type: "date",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "RoutineItemId",
                table: "calendar_events",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "RoutineKind",
                table: "calendar_events",
                type: "character varying(40)",
                maxLength: 40,
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "RoutineShiftId",
                table: "calendar_events",
                type: "uuid",
                nullable: true);

            migrationBuilder.CreateTable(
                name: "routine_templates",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Name = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    AppliesTo = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    ShiftTemplateId = table.Column<Guid>(type: "uuid", nullable: true),
                    IsActive = table.Column<bool>(type: "boolean", nullable: false),
                    MinSleepMinutes = table.Column<int>(type: "integer", nullable: false),
                    RecoveryBufferMinutes = table.Column<int>(type: "integer", nullable: false),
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
                    table.PrimaryKey("PK_routine_templates", x => x.Id);
                    table.ForeignKey(
                        name: "FK_routine_templates_shift_templates_ShiftTemplateId",
                        column: x => x.ShiftTemplateId,
                        principalTable: "shift_templates",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_routine_templates_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "routine_items",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    RoutineTemplateId = table.Column<Guid>(type: "uuid", nullable: false),
                    Title = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Kind = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    Anchor = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    OffsetMinutes = table.Column<int>(type: "integer", nullable: false),
                    DurationMinutes = table.Column<int>(type: "integer", nullable: false),
                    ReminderMinutesBefore = table.Column<int>(type: "integer", nullable: true),
                    SortOrder = table.Column<double>(type: "double precision", nullable: false),
                    IsActive = table.Column<bool>(type: "boolean", nullable: false),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_routine_items", x => x.Id);
                    table.ForeignKey(
                        name: "FK_routine_items_routine_templates_RoutineTemplateId",
                        column: x => x.RoutineTemplateId,
                        principalTable: "routine_templates",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_routine_items_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateIndex(
                name: "IX_calendar_events_UserId_RoutineDate",
                table: "calendar_events",
                columns: new[] { "UserId", "RoutineDate" });

            migrationBuilder.CreateIndex(
                name: "IX_calendar_events_UserId_RoutineShiftId",
                table: "calendar_events",
                columns: new[] { "UserId", "RoutineShiftId" });

            migrationBuilder.CreateIndex(
                name: "IX_routine_items_RoutineTemplateId",
                table: "routine_items",
                column: "RoutineTemplateId");

            migrationBuilder.CreateIndex(
                name: "IX_routine_items_UserId_UpdatedAtUtc",
                table: "routine_items",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_routine_templates_ShiftTemplateId",
                table: "routine_templates",
                column: "ShiftTemplateId");

            migrationBuilder.CreateIndex(
                name: "IX_routine_templates_UserId_UpdatedAtUtc",
                table: "routine_templates",
                columns: new[] { "UserId", "UpdatedAtUtc" });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "routine_items");

            migrationBuilder.DropTable(
                name: "routine_templates");

            migrationBuilder.DropIndex(
                name: "IX_calendar_events_UserId_RoutineDate",
                table: "calendar_events");

            migrationBuilder.DropIndex(
                name: "IX_calendar_events_UserId_RoutineShiftId",
                table: "calendar_events");

            migrationBuilder.DropColumn(
                name: "Interruptions",
                table: "health_records");

            migrationBuilder.DropColumn(
                name: "Source",
                table: "health_records");

            migrationBuilder.DropColumn(
                name: "TargetMetric",
                table: "goals");

            migrationBuilder.DropColumn(
                name: "TargetValue",
                table: "goals");

            migrationBuilder.DropColumn(
                name: "IsUserEdited",
                table: "calendar_events");

            migrationBuilder.DropColumn(
                name: "RoutineDate",
                table: "calendar_events");

            migrationBuilder.DropColumn(
                name: "RoutineItemId",
                table: "calendar_events");

            migrationBuilder.DropColumn(
                name: "RoutineKind",
                table: "calendar_events");

            migrationBuilder.DropColumn(
                name: "RoutineShiftId",
                table: "calendar_events");
        }
    }
}
