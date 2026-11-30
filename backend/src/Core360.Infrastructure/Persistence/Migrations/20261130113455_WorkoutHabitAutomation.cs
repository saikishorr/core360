using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Core360.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class WorkoutHabitAutomation : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<int>(
                name: "AutoCompleteMinMinutes",
                table: "habits",
                type: "integer",
                nullable: false,
                defaultValue: 10);

            migrationBuilder.AddColumn<string>(
                name: "AutoCompleteSource",
                table: "habits",
                type: "character varying(40)",
                maxLength: 40,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "AutoWorkoutSources",
                table: "habit_logs",
                type: "text",
                nullable: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "AutoCompleteMinMinutes",
                table: "habits");

            migrationBuilder.DropColumn(
                name: "AutoCompleteSource",
                table: "habits");

            migrationBuilder.DropColumn(
                name: "AutoWorkoutSources",
                table: "habit_logs");
        }
    }
}
