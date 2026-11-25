using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Core360.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class ReleaseManagement : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<string>(
                name: "BreakingChanges",
                table: "project_releases",
                type: "character varying(4000)",
                maxLength: 4000,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "Changelog",
                table: "project_releases",
                type: "character varying(50000)",
                maxLength: 50000,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "GitHubReleaseUrl",
                table: "project_releases",
                type: "character varying(2000)",
                maxLength: 2000,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "KnownIssues",
                table: "project_releases",
                type: "character varying(4000)",
                maxLength: 4000,
                nullable: true);

            migrationBuilder.AddColumn<DateTime>(
                name: "PublishedAtUtc",
                table: "project_releases",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "ReleaseType",
                table: "project_releases",
                type: "character varying(40)",
                maxLength: 40,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "Status",
                table: "project_releases",
                type: "character varying(40)",
                maxLength: 40,
                nullable: false,
                defaultValue: "Released");

            migrationBuilder.AddColumn<string>(
                name: "Title",
                table: "project_releases",
                type: "character varying(500)",
                maxLength: 500,
                nullable: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "BreakingChanges",
                table: "project_releases");

            migrationBuilder.DropColumn(
                name: "Changelog",
                table: "project_releases");

            migrationBuilder.DropColumn(
                name: "GitHubReleaseUrl",
                table: "project_releases");

            migrationBuilder.DropColumn(
                name: "KnownIssues",
                table: "project_releases");

            migrationBuilder.DropColumn(
                name: "PublishedAtUtc",
                table: "project_releases");

            migrationBuilder.DropColumn(
                name: "ReleaseType",
                table: "project_releases");

            migrationBuilder.DropColumn(
                name: "Status",
                table: "project_releases");

            migrationBuilder.DropColumn(
                name: "Title",
                table: "project_releases");
        }
    }
}
