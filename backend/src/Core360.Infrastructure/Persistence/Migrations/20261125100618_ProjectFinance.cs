using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Core360.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class ProjectFinance : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<Guid>(
                name: "ProjectId",
                table: "transactions",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<long>(
                name: "BudgetMinor",
                table: "projects",
                type: "bigint",
                nullable: true);

            migrationBuilder.CreateIndex(
                name: "IX_transactions_ProjectId",
                table: "transactions",
                column: "ProjectId");

            migrationBuilder.AddForeignKey(
                name: "FK_transactions_projects_ProjectId",
                table: "transactions",
                column: "ProjectId",
                principalTable: "projects",
                principalColumn: "Id");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropForeignKey(
                name: "FK_transactions_projects_ProjectId",
                table: "transactions");

            migrationBuilder.DropIndex(
                name: "IX_transactions_ProjectId",
                table: "transactions");

            migrationBuilder.DropColumn(
                name: "ProjectId",
                table: "transactions");

            migrationBuilder.DropColumn(
                name: "BudgetMinor",
                table: "projects");
        }
    }
}
