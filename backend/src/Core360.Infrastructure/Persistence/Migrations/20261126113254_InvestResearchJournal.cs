using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Core360.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class InvestResearchJournal : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "research_notes",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    InstrumentId = table.Column<Guid>(type: "uuid", nullable: false),
                    Title = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    Thesis = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: false),
                    ResearchDate = table.Column<DateOnly>(type: "date", nullable: false),
                    SupportingData = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    ExpectedDevelopments = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    Risks = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    ValuationAssumptions = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    PlannedHorizonMonths = table.Column<int>(type: "integer", nullable: true),
                    ReconsiderIf = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    Decision = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    DecisionDate = table.Column<DateOnly>(type: "date", nullable: true),
                    PriceAtResearchE4 = table.Column<long>(type: "bigint", nullable: true),
                    PriceAtResearchDate = table.Column<DateOnly>(type: "date", nullable: true),
                    NextReviewOn = table.Column<DateOnly>(type: "date", nullable: true),
                    LastReviewedOn = table.Column<DateOnly>(type: "date", nullable: true),
                    ReviewNotes = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_research_notes", x => x.Id);
                    table.ForeignKey(
                        name: "FK_research_notes_instruments_InstrumentId",
                        column: x => x.InstrumentId,
                        principalTable: "instruments",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_research_notes_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "research_note_revisions",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    ResearchNoteId = table.Column<Guid>(type: "uuid", nullable: false),
                    CapturedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Thesis = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: false),
                    ExpectedDevelopments = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    Risks = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    ValuationAssumptions = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    ReconsiderIf = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    Decision = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_research_note_revisions", x => x.Id);
                    table.ForeignKey(
                        name: "FK_research_note_revisions_research_notes_ResearchNoteId",
                        column: x => x.ResearchNoteId,
                        principalTable: "research_notes",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_research_note_revisions_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateIndex(
                name: "IX_research_note_revisions_ResearchNoteId_CapturedAtUtc",
                table: "research_note_revisions",
                columns: new[] { "ResearchNoteId", "CapturedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_research_note_revisions_UserId_UpdatedAtUtc",
                table: "research_note_revisions",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_research_notes_InstrumentId",
                table: "research_notes",
                column: "InstrumentId");

            migrationBuilder.CreateIndex(
                name: "IX_research_notes_UserId_InstrumentId",
                table: "research_notes",
                columns: new[] { "UserId", "InstrumentId" });

            migrationBuilder.CreateIndex(
                name: "IX_research_notes_UserId_UpdatedAtUtc",
                table: "research_notes",
                columns: new[] { "UserId", "UpdatedAtUtc" });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "research_note_revisions");

            migrationBuilder.DropTable(
                name: "research_notes");
        }
    }
}
