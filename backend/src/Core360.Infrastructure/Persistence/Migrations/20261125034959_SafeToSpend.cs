using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Core360.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class SafeToSpend : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<string>(
                name: "Kind",
                table: "subscriptions",
                type: "character varying(40)",
                maxLength: 40,
                nullable: false,
                defaultValue: "Subscription");

            migrationBuilder.AddColumn<DateOnly>(
                name: "LastPaidOn",
                table: "subscriptions",
                type: "date",
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "ValidityDays",
                table: "subscriptions",
                type: "integer",
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "PaydayDayOfMonth",
                table: "planning_profiles",
                type: "integer",
                nullable: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "Kind",
                table: "subscriptions");

            migrationBuilder.DropColumn(
                name: "LastPaidOn",
                table: "subscriptions");

            migrationBuilder.DropColumn(
                name: "ValidityDays",
                table: "subscriptions");

            migrationBuilder.DropColumn(
                name: "PaydayDayOfMonth",
                table: "planning_profiles");
        }
    }
}
