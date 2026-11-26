using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Core360.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class Invest360Foundation : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "instruments",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Name = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    AssetClass = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    Exchange = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    Symbol = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    Isin = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    Sector = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    Industry = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    MarketCap = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    Amc = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    SchemeCode = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    FundPlan = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: true),
                    FundOption = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: true),
                    FundCategory = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    ExpenseRatioBps = table.Column<int>(type: "integer", nullable: true),
                    ExitLoad = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    Benchmark = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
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
                    table.PrimaryKey("PK_instruments", x => x.Id);
                    table.ForeignKey(
                        name: "FK_instruments_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "investment_accounts",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Name = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Platform = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    Kind = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    CashAccountId = table.Column<Guid>(type: "uuid", nullable: true),
                    ReferenceLast4 = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    IsArchived = table.Column<bool>(type: "boolean", nullable: false),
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
                    table.PrimaryKey("PK_investment_accounts", x => x.Id);
                    table.ForeignKey(
                        name: "FK_investment_accounts_financial_accounts_CashAccountId",
                        column: x => x.CashAccountId,
                        principalTable: "financial_accounts",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_investment_accounts_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "investment_profiles",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    RiskTolerance = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    HorizonMonths = table.Column<int>(type: "integer", nullable: false),
                    MaxPositionBps = table.Column<int>(type: "integer", nullable: false),
                    MaxSectorBps = table.Column<int>(type: "integer", nullable: false),
                    EmergencyFundMonths = table.Column<int>(type: "integer", nullable: false),
                    PreferredSectors = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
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
                    table.PrimaryKey("PK_investment_profiles", x => x.Id);
                    table.ForeignKey(
                        name: "FK_investment_profiles_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "price_points",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    InstrumentId = table.Column<Guid>(type: "uuid", nullable: false),
                    PriceDate = table.Column<DateOnly>(type: "date", nullable: false),
                    PriceE4 = table.Column<long>(type: "bigint", nullable: false),
                    Basis = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    Source = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    RetrievedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_price_points", x => x.Id);
                    table.ForeignKey(
                        name: "FK_price_points_instruments_InstrumentId",
                        column: x => x.InstrumentId,
                        principalTable: "instruments",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_price_points_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "sip_plans",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    InvestmentAccountId = table.Column<Guid>(type: "uuid", nullable: false),
                    InstrumentId = table.Column<Guid>(type: "uuid", nullable: false),
                    AmountMinor = table.Column<long>(type: "bigint", nullable: false),
                    Frequency = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    DayOfMonth = table.Column<int>(type: "integer", nullable: false),
                    StartDate = table.Column<DateOnly>(type: "date", nullable: false),
                    EndDate = table.Column<DateOnly>(type: "date", nullable: true),
                    Status = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    StepUpBps = table.Column<int>(type: "integer", nullable: false),
                    CashAccountId = table.Column<Guid>(type: "uuid", nullable: true),
                    SavingsGoalId = table.Column<Guid>(type: "uuid", nullable: true),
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
                    table.PrimaryKey("PK_sip_plans", x => x.Id);
                    table.ForeignKey(
                        name: "FK_sip_plans_financial_accounts_CashAccountId",
                        column: x => x.CashAccountId,
                        principalTable: "financial_accounts",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_sip_plans_instruments_InstrumentId",
                        column: x => x.InstrumentId,
                        principalTable: "instruments",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_sip_plans_investment_accounts_InvestmentAccountId",
                        column: x => x.InvestmentAccountId,
                        principalTable: "investment_accounts",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_sip_plans_savings_goals_SavingsGoalId",
                        column: x => x.SavingsGoalId,
                        principalTable: "savings_goals",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_sip_plans_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "investment_transactions",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    InvestmentAccountId = table.Column<Guid>(type: "uuid", nullable: false),
                    InstrumentId = table.Column<Guid>(type: "uuid", nullable: false),
                    TxType = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    TradeDate = table.Column<DateOnly>(type: "date", nullable: false),
                    QuantityE4 = table.Column<long>(type: "bigint", nullable: false),
                    PriceE4 = table.Column<long>(type: "bigint", nullable: true),
                    AmountMinor = table.Column<long>(type: "bigint", nullable: false),
                    ChargesMinor = table.Column<long>(type: "bigint", nullable: false),
                    RatioNew = table.Column<int>(type: "integer", nullable: true),
                    RatioOld = table.Column<int>(type: "integer", nullable: true),
                    CashAccountId = table.Column<Guid>(type: "uuid", nullable: true),
                    SipPlanId = table.Column<Guid>(type: "uuid", nullable: true),
                    ExternalRef = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    Source = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    Purpose = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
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
                    table.PrimaryKey("PK_investment_transactions", x => x.Id);
                    table.ForeignKey(
                        name: "FK_investment_transactions_financial_accounts_CashAccountId",
                        column: x => x.CashAccountId,
                        principalTable: "financial_accounts",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_investment_transactions_instruments_InstrumentId",
                        column: x => x.InstrumentId,
                        principalTable: "instruments",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_investment_transactions_investment_accounts_InvestmentAccou~",
                        column: x => x.InvestmentAccountId,
                        principalTable: "investment_accounts",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_investment_transactions_sip_plans_SipPlanId",
                        column: x => x.SipPlanId,
                        principalTable: "sip_plans",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_investment_transactions_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateIndex(
                name: "IX_instruments_UserId_Isin",
                table: "instruments",
                columns: new[] { "UserId", "Isin" });

            migrationBuilder.CreateIndex(
                name: "IX_instruments_UserId_SchemeCode",
                table: "instruments",
                columns: new[] { "UserId", "SchemeCode" });

            migrationBuilder.CreateIndex(
                name: "IX_instruments_UserId_UpdatedAtUtc",
                table: "instruments",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_investment_accounts_CashAccountId",
                table: "investment_accounts",
                column: "CashAccountId");

            migrationBuilder.CreateIndex(
                name: "IX_investment_accounts_UserId_UpdatedAtUtc",
                table: "investment_accounts",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_investment_profiles_UserId_UpdatedAtUtc",
                table: "investment_profiles",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_investment_transactions_CashAccountId",
                table: "investment_transactions",
                column: "CashAccountId");

            migrationBuilder.CreateIndex(
                name: "IX_investment_transactions_InstrumentId",
                table: "investment_transactions",
                column: "InstrumentId");

            migrationBuilder.CreateIndex(
                name: "IX_investment_transactions_InvestmentAccountId",
                table: "investment_transactions",
                column: "InvestmentAccountId");

            migrationBuilder.CreateIndex(
                name: "IX_investment_transactions_SipPlanId",
                table: "investment_transactions",
                column: "SipPlanId");

            migrationBuilder.CreateIndex(
                name: "IX_investment_transactions_UserId_ExternalRef",
                table: "investment_transactions",
                columns: new[] { "UserId", "ExternalRef" });

            migrationBuilder.CreateIndex(
                name: "IX_investment_transactions_UserId_InvestmentAccountId_Instrume~",
                table: "investment_transactions",
                columns: new[] { "UserId", "InvestmentAccountId", "InstrumentId", "TradeDate" });

            migrationBuilder.CreateIndex(
                name: "IX_investment_transactions_UserId_UpdatedAtUtc",
                table: "investment_transactions",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_price_points_InstrumentId",
                table: "price_points",
                column: "InstrumentId");

            migrationBuilder.CreateIndex(
                name: "IX_price_points_UserId_InstrumentId_PriceDate",
                table: "price_points",
                columns: new[] { "UserId", "InstrumentId", "PriceDate" });

            migrationBuilder.CreateIndex(
                name: "IX_price_points_UserId_UpdatedAtUtc",
                table: "price_points",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_sip_plans_CashAccountId",
                table: "sip_plans",
                column: "CashAccountId");

            migrationBuilder.CreateIndex(
                name: "IX_sip_plans_InstrumentId",
                table: "sip_plans",
                column: "InstrumentId");

            migrationBuilder.CreateIndex(
                name: "IX_sip_plans_InvestmentAccountId",
                table: "sip_plans",
                column: "InvestmentAccountId");

            migrationBuilder.CreateIndex(
                name: "IX_sip_plans_SavingsGoalId",
                table: "sip_plans",
                column: "SavingsGoalId");

            migrationBuilder.CreateIndex(
                name: "IX_sip_plans_UserId_UpdatedAtUtc",
                table: "sip_plans",
                columns: new[] { "UserId", "UpdatedAtUtc" });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "investment_profiles");

            migrationBuilder.DropTable(
                name: "investment_transactions");

            migrationBuilder.DropTable(
                name: "price_points");

            migrationBuilder.DropTable(
                name: "sip_plans");

            migrationBuilder.DropTable(
                name: "instruments");

            migrationBuilder.DropTable(
                name: "investment_accounts");
        }
    }
}
