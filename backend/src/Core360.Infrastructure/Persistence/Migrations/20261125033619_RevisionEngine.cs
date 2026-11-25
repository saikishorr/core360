using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Core360.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class RevisionEngine : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "exams",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Name = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    ExamDate = table.Column<DateOnly>(type: "date", nullable: false),
                    Status = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    RoadmapId = table.Column<Guid>(type: "uuid", nullable: true),
                    TargetScore = table.Column<decimal>(type: "numeric(18,4)", precision: 18, scale: 4, nullable: true),
                    MaxScore = table.Column<decimal>(type: "numeric(18,4)", precision: 18, scale: 4, nullable: true),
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
                    table.PrimaryKey("PK_exams", x => x.Id);
                    table.ForeignKey(
                        name: "FK_exams_learning_roadmaps_RoadmapId",
                        column: x => x.RoadmapId,
                        principalTable: "learning_roadmaps",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_exams_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "mock_tests",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    ExamId = table.Column<Guid>(type: "uuid", nullable: false),
                    TakenOn = table.Column<DateOnly>(type: "date", nullable: false),
                    Score = table.Column<decimal>(type: "numeric(18,4)", precision: 18, scale: 4, nullable: false),
                    MaxScore = table.Column<decimal>(type: "numeric(18,4)", precision: 18, scale: 4, nullable: false),
                    DurationMinutes = table.Column<int>(type: "integer", nullable: true),
                    WeakTopics = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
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
                    table.PrimaryKey("PK_mock_tests", x => x.Id);
                    table.ForeignKey(
                        name: "FK_mock_tests_exams_ExamId",
                        column: x => x.ExamId,
                        principalTable: "exams",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_mock_tests_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "review_decks",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Name = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Description = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: true),
                    Kind = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    ExamId = table.Column<Guid>(type: "uuid", nullable: true),
                    SkillId = table.Column<Guid>(type: "uuid", nullable: true),
                    RoadmapId = table.Column<Guid>(type: "uuid", nullable: true),
                    JobApplicationId = table.Column<Guid>(type: "uuid", nullable: true),
                    IsArchived = table.Column<bool>(type: "boolean", nullable: false),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_review_decks", x => x.Id);
                    table.ForeignKey(
                        name: "FK_review_decks_exams_ExamId",
                        column: x => x.ExamId,
                        principalTable: "exams",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_review_decks_job_applications_JobApplicationId",
                        column: x => x.JobApplicationId,
                        principalTable: "job_applications",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_review_decks_learning_roadmaps_RoadmapId",
                        column: x => x.RoadmapId,
                        principalTable: "learning_roadmaps",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_review_decks_skills_SkillId",
                        column: x => x.SkillId,
                        principalTable: "skills",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_review_decks_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "syllabus_topics",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    ExamId = table.Column<Guid>(type: "uuid", nullable: false),
                    ParentTopicId = table.Column<Guid>(type: "uuid", nullable: true),
                    Title = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    MarksWeight = table.Column<int>(type: "integer", nullable: false),
                    Status = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    CoveredOn = table.Column<DateOnly>(type: "date", nullable: true),
                    SortOrder = table.Column<double>(type: "double precision", nullable: false),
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
                    table.PrimaryKey("PK_syllabus_topics", x => x.Id);
                    table.ForeignKey(
                        name: "FK_syllabus_topics_exams_ExamId",
                        column: x => x.ExamId,
                        principalTable: "exams",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_syllabus_topics_syllabus_topics_ParentTopicId",
                        column: x => x.ParentTopicId,
                        principalTable: "syllabus_topics",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_syllabus_topics_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "review_cards",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    DeckId = table.Column<Guid>(type: "uuid", nullable: false),
                    Topic = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    Question = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Answer = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    Tags = table.Column<string>(type: "character varying(1000)", maxLength: 1000, nullable: true),
                    SyllabusTopicId = table.Column<Guid>(type: "uuid", nullable: true),
                    Source = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    Year = table.Column<int>(type: "integer", nullable: true),
                    Repetitions = table.Column<int>(type: "integer", nullable: false),
                    IntervalDays = table.Column<int>(type: "integer", nullable: false),
                    EasePermille = table.Column<int>(type: "integer", nullable: false),
                    Lapses = table.Column<int>(type: "integer", nullable: false),
                    DueDate = table.Column<DateOnly>(type: "date", nullable: false),
                    LastReviewedOn = table.Column<DateOnly>(type: "date", nullable: true),
                    IsSuspended = table.Column<bool>(type: "boolean", nullable: false),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_review_cards", x => x.Id);
                    table.ForeignKey(
                        name: "FK_review_cards_review_decks_DeckId",
                        column: x => x.DeckId,
                        principalTable: "review_decks",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_review_cards_syllabus_topics_SyllabusTopicId",
                        column: x => x.SyllabusTopicId,
                        principalTable: "syllabus_topics",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_review_cards_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "card_reviews",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    CardId = table.Column<Guid>(type: "uuid", nullable: false),
                    DeckId = table.Column<Guid>(type: "uuid", nullable: true),
                    SyllabusTopicId = table.Column<Guid>(type: "uuid", nullable: true),
                    ReviewedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Grade = table.Column<int>(type: "integer", nullable: false),
                    DurationSeconds = table.Column<int>(type: "integer", nullable: true),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_card_reviews", x => x.Id);
                    table.ForeignKey(
                        name: "FK_card_reviews_review_cards_CardId",
                        column: x => x.CardId,
                        principalTable: "review_cards",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_card_reviews_review_decks_DeckId",
                        column: x => x.DeckId,
                        principalTable: "review_decks",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_card_reviews_syllabus_topics_SyllabusTopicId",
                        column: x => x.SyllabusTopicId,
                        principalTable: "syllabus_topics",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_card_reviews_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateIndex(
                name: "IX_card_reviews_CardId",
                table: "card_reviews",
                column: "CardId");

            migrationBuilder.CreateIndex(
                name: "IX_card_reviews_DeckId",
                table: "card_reviews",
                column: "DeckId");

            migrationBuilder.CreateIndex(
                name: "IX_card_reviews_SyllabusTopicId",
                table: "card_reviews",
                column: "SyllabusTopicId");

            migrationBuilder.CreateIndex(
                name: "IX_card_reviews_UserId_ReviewedAtUtc",
                table: "card_reviews",
                columns: new[] { "UserId", "ReviewedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_card_reviews_UserId_UpdatedAtUtc",
                table: "card_reviews",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_exams_RoadmapId",
                table: "exams",
                column: "RoadmapId");

            migrationBuilder.CreateIndex(
                name: "IX_exams_UserId_UpdatedAtUtc",
                table: "exams",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_mock_tests_ExamId",
                table: "mock_tests",
                column: "ExamId");

            migrationBuilder.CreateIndex(
                name: "IX_mock_tests_UserId_UpdatedAtUtc",
                table: "mock_tests",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_review_cards_DeckId",
                table: "review_cards",
                column: "DeckId");

            migrationBuilder.CreateIndex(
                name: "IX_review_cards_SyllabusTopicId",
                table: "review_cards",
                column: "SyllabusTopicId");

            migrationBuilder.CreateIndex(
                name: "IX_review_cards_UserId_DueDate",
                table: "review_cards",
                columns: new[] { "UserId", "DueDate" });

            migrationBuilder.CreateIndex(
                name: "IX_review_cards_UserId_UpdatedAtUtc",
                table: "review_cards",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_review_decks_ExamId",
                table: "review_decks",
                column: "ExamId");

            migrationBuilder.CreateIndex(
                name: "IX_review_decks_JobApplicationId",
                table: "review_decks",
                column: "JobApplicationId");

            migrationBuilder.CreateIndex(
                name: "IX_review_decks_RoadmapId",
                table: "review_decks",
                column: "RoadmapId");

            migrationBuilder.CreateIndex(
                name: "IX_review_decks_SkillId",
                table: "review_decks",
                column: "SkillId");

            migrationBuilder.CreateIndex(
                name: "IX_review_decks_UserId_UpdatedAtUtc",
                table: "review_decks",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_syllabus_topics_ExamId",
                table: "syllabus_topics",
                column: "ExamId");

            migrationBuilder.CreateIndex(
                name: "IX_syllabus_topics_ParentTopicId",
                table: "syllabus_topics",
                column: "ParentTopicId");

            migrationBuilder.CreateIndex(
                name: "IX_syllabus_topics_UserId_UpdatedAtUtc",
                table: "syllabus_topics",
                columns: new[] { "UserId", "UpdatedAtUtc" });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "card_reviews");

            migrationBuilder.DropTable(
                name: "mock_tests");

            migrationBuilder.DropTable(
                name: "review_cards");

            migrationBuilder.DropTable(
                name: "review_decks");

            migrationBuilder.DropTable(
                name: "syllabus_topics");

            migrationBuilder.DropTable(
                name: "exams");
        }
    }
}
