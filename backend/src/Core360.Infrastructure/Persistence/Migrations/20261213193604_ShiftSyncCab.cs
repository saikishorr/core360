using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Core360.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class ShiftSyncCab : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<bool>(
                name: "CabCancelled",
                table: "work_shifts",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.AddColumn<DateTime>(
                name: "CabPickupUtc",
                table: "work_shifts",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<bool>(
                name: "CabQuietHoursException",
                table: "work_shifts",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.AddColumn<bool>(
                name: "CabReminderEnabled",
                table: "work_shifts",
                type: "boolean",
                nullable: false,
                defaultValue: true);

            migrationBuilder.AddColumn<int>(
                name: "CabReminderMinutes",
                table: "work_shifts",
                type: "integer",
                nullable: false,
                defaultValue: 30);

            migrationBuilder.AddColumn<DateTime>(
                name: "CabReturnUtc",
                table: "work_shifts",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "PreparationMinutes",
                table: "work_shifts",
                type: "integer",
                nullable: false,
                defaultValue: 45);

            migrationBuilder.AddColumn<int>(
                name: "TravelMinutes",
                table: "work_shifts",
                type: "integer",
                nullable: false,
                defaultValue: 60);

            migrationBuilder.AddColumn<TimeOnly>(
                name: "CabPickupTime",
                table: "shift_templates",
                type: "time without time zone",
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "CabReminderMinutes",
                table: "shift_templates",
                type: "integer",
                nullable: false,
                defaultValue: 30);

            migrationBuilder.AddColumn<TimeOnly>(
                name: "CabReturnTime",
                table: "shift_templates",
                type: "time without time zone",
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "PreparationMinutes",
                table: "shift_templates",
                type: "integer",
                nullable: false,
                defaultValue: 45);

            migrationBuilder.AddColumn<int>(
                name: "TravelMinutes",
                table: "shift_templates",
                type: "integer",
                nullable: false,
                defaultValue: 60);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "CabCancelled",
                table: "work_shifts");

            migrationBuilder.DropColumn(
                name: "CabPickupUtc",
                table: "work_shifts");

            migrationBuilder.DropColumn(
                name: "CabQuietHoursException",
                table: "work_shifts");

            migrationBuilder.DropColumn(
                name: "CabReminderEnabled",
                table: "work_shifts");

            migrationBuilder.DropColumn(
                name: "CabReminderMinutes",
                table: "work_shifts");

            migrationBuilder.DropColumn(
                name: "CabReturnUtc",
                table: "work_shifts");

            migrationBuilder.DropColumn(
                name: "PreparationMinutes",
                table: "work_shifts");

            migrationBuilder.DropColumn(
                name: "TravelMinutes",
                table: "work_shifts");

            migrationBuilder.DropColumn(
                name: "CabPickupTime",
                table: "shift_templates");

            migrationBuilder.DropColumn(
                name: "CabReminderMinutes",
                table: "shift_templates");

            migrationBuilder.DropColumn(
                name: "CabReturnTime",
                table: "shift_templates");

            migrationBuilder.DropColumn(
                name: "PreparationMinutes",
                table: "shift_templates");

            migrationBuilder.DropColumn(
                name: "TravelMinutes",
                table: "shift_templates");
        }
    }
}
