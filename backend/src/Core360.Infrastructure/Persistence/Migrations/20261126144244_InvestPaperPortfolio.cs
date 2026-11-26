using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Core360.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class InvestPaperPortfolio : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "paper_portfolios",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Name = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    StartingCashMinor = table.Column<long>(type: "bigint", nullable: false),
                    StartDate = table.Column<DateOnly>(type: "date", nullable: false),
                    Strategy = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    Notes = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    IsClosed = table.Column<bool>(type: "boolean", nullable: false),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_paper_portfolios", x => x.Id);
                    table.ForeignKey(
                        name: "FK_paper_portfolios_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "paper_trades",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    PaperPortfolioId = table.Column<Guid>(type: "uuid", nullable: false),
                    InstrumentId = table.Column<Guid>(type: "uuid", nullable: false),
                    Side = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    TradeDate = table.Column<DateOnly>(type: "date", nullable: false),
                    QuantityE4 = table.Column<long>(type: "bigint", nullable: false),
                    PriceE4 = table.Column<long>(type: "bigint", nullable: false),
                    ChargesMinor = table.Column<long>(type: "bigint", nullable: false),
                    PriceDate = table.Column<DateOnly>(type: "date", nullable: true),
                    Rationale = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_paper_trades", x => x.Id);
                    table.ForeignKey(
                        name: "FK_paper_trades_instruments_InstrumentId",
                        column: x => x.InstrumentId,
                        principalTable: "instruments",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_paper_trades_paper_portfolios_PaperPortfolioId",
                        column: x => x.PaperPortfolioId,
                        principalTable: "paper_portfolios",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_paper_trades_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateIndex(
                name: "IX_paper_portfolios_UserId_UpdatedAtUtc",
                table: "paper_portfolios",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_paper_trades_InstrumentId",
                table: "paper_trades",
                column: "InstrumentId");

            migrationBuilder.CreateIndex(
                name: "IX_paper_trades_PaperPortfolioId",
                table: "paper_trades",
                column: "PaperPortfolioId");

            migrationBuilder.CreateIndex(
                name: "IX_paper_trades_UserId_PaperPortfolioId_TradeDate",
                table: "paper_trades",
                columns: new[] { "UserId", "PaperPortfolioId", "TradeDate" });

            migrationBuilder.CreateIndex(
                name: "IX_paper_trades_UserId_UpdatedAtUtc",
                table: "paper_trades",
                columns: new[] { "UserId", "UpdatedAtUtc" });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "paper_trades");

            migrationBuilder.DropTable(
                name: "paper_portfolios");
        }
    }
}
