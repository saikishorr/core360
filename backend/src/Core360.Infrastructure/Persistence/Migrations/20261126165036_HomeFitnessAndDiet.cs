using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Core360.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class HomeFitnessAndDiet : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<string>(
                name: "ActivityLevel",
                table: "planning_profiles",
                type: "character varying(40)",
                maxLength: 40,
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "BirthYear",
                table: "planning_profiles",
                type: "integer",
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "CalorieAdjustmentKcal",
                table: "planning_profiles",
                type: "integer",
                nullable: false,
                defaultValue: 0);

            migrationBuilder.AddColumn<int>(
                name: "CalorieSurplusKcal",
                table: "planning_profiles",
                type: "integer",
                nullable: false,
                defaultValue: 400);

            migrationBuilder.AddColumn<DateOnly>(
                name: "DeloadUntil",
                table: "planning_profiles",
                type: "date",
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "FatPercent",
                table: "planning_profiles",
                type: "integer",
                nullable: false,
                defaultValue: 25);

            migrationBuilder.AddColumn<DateTime>(
                name: "FitnessSafetyAcknowledgedAtUtc",
                table: "planning_profiles",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "GainRateMaxGramsPerWeek",
                table: "planning_profiles",
                type: "integer",
                nullable: false,
                defaultValue: 500);

            migrationBuilder.AddColumn<int>(
                name: "GainRateMinGramsPerWeek",
                table: "planning_profiles",
                type: "integer",
                nullable: false,
                defaultValue: 250);

            migrationBuilder.AddColumn<int>(
                name: "HeightCm",
                table: "planning_profiles",
                type: "integer",
                nullable: true);

            migrationBuilder.AddColumn<decimal>(
                name: "ProteinPerKg",
                table: "planning_profiles",
                type: "numeric(18,4)",
                precision: 18,
                scale: 4,
                nullable: false,
                defaultValue: 1.8m);

            migrationBuilder.AddColumn<string>(
                name: "Sex",
                table: "planning_profiles",
                type: "character varying(40)",
                maxLength: 40,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "AteToPlan",
                table: "day_close_outs",
                type: "character varying(40)",
                maxLength: 40,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "WorkoutStatus",
                table: "day_close_outs",
                type: "character varying(40)",
                maxLength: 40,
                nullable: true);

            migrationBuilder.CreateTable(
                name: "diet_rules",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    DayOfWeek = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    ForbiddenClasses = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    TreatEggAsNonVeg = table.Column<bool>(type: "boolean", nullable: false),
                    IsActive = table.Column<bool>(type: "boolean", nullable: false),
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
                    table.PrimaryKey("PK_diet_rules", x => x.Id);
                    table.ForeignKey(
                        name: "FK_diet_rules_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "equipment_items",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Name = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Type = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    LoadGrams = table.Column<int>(type: "integer", nullable: true),
                    Quantity = table.Column<int>(type: "integer", nullable: false),
                    IsBuiltIn = table.Column<bool>(type: "boolean", nullable: false),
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
                    table.PrimaryKey("PK_equipment_items", x => x.Id);
                    table.ForeignKey(
                        name: "FK_equipment_items_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "exercise_definitions",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Name = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Kind = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    MuscleGroups = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    RequiredEquipment = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    DefaultDurationSeconds = table.Column<int>(type: "integer", nullable: true),
                    RepMin = table.Column<int>(type: "integer", nullable: true),
                    RepMax = table.Column<int>(type: "integer", nullable: true),
                    Met = table.Column<decimal>(type: "numeric(18,4)", precision: 18, scale: 4, nullable: false),
                    Cues = table.Column<string>(type: "character varying(2000)", maxLength: 2000, nullable: true),
                    IsPerSide = table.Column<bool>(type: "boolean", nullable: false),
                    IllustrationKey = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    DefaultLoadCount = table.Column<int>(type: "integer", nullable: true),
                    DefaultLoadGrams = table.Column<int>(type: "integer", nullable: true),
                    HarderVariationId = table.Column<Guid>(type: "uuid", nullable: true),
                    IsBuiltIn = table.Column<bool>(type: "boolean", nullable: false),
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
                    table.PrimaryKey("PK_exercise_definitions", x => x.Id);
                    table.ForeignKey(
                        name: "FK_exercise_definitions_exercise_definitions_HarderVariationId",
                        column: x => x.HarderVariationId,
                        principalTable: "exercise_definitions",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_exercise_definitions_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "food_items",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Name = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    ServingDescription = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    ServingSize = table.Column<decimal>(type: "numeric(18,4)", precision: 18, scale: 4, nullable: false),
                    ServingUnit = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Kcal = table.Column<decimal>(type: "numeric(18,4)", precision: 18, scale: 4, nullable: false),
                    ProteinG = table.Column<decimal>(type: "numeric(18,4)", precision: 18, scale: 4, nullable: false),
                    CarbsG = table.Column<decimal>(type: "numeric(18,4)", precision: 18, scale: 4, nullable: false),
                    FatG = table.Column<decimal>(type: "numeric(18,4)", precision: 18, scale: 4, nullable: false),
                    DietClass = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    IsScalable = table.Column<bool>(type: "boolean", nullable: false),
                    Category = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    IsBuiltIn = table.Column<bool>(type: "boolean", nullable: false),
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
                    table.PrimaryKey("PK_food_items", x => x.Id);
                    table.ForeignKey(
                        name: "FK_food_items_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "meal_plans",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Name = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    IsActive = table.Column<bool>(type: "boolean", nullable: false),
                    IsBuiltIn = table.Column<bool>(type: "boolean", nullable: false),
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
                    table.PrimaryKey("PK_meal_plans", x => x.Id);
                    table.ForeignKey(
                        name: "FK_meal_plans_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "workout_routines",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Name = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Goal = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    GetReadySeconds = table.Column<int>(type: "integer", nullable: false),
                    RestBetweenExercisesSeconds = table.Column<int>(type: "integer", nullable: false),
                    RestBetweenSetsSeconds = table.Column<int>(type: "integer", nullable: false),
                    Rounds = table.Column<int>(type: "integer", nullable: false),
                    Tags = table.Column<string>(type: "character varying(1000)", maxLength: 1000, nullable: true),
                    IsBuiltIn = table.Column<bool>(type: "boolean", nullable: false),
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
                    table.PrimaryKey("PK_workout_routines", x => x.Id);
                    table.ForeignKey(
                        name: "FK_workout_routines_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "meal_plan_days",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    MealPlanId = table.Column<Guid>(type: "uuid", nullable: false),
                    DayOfWeek = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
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
                    table.PrimaryKey("PK_meal_plan_days", x => x.Id);
                    table.ForeignKey(
                        name: "FK_meal_plan_days_meal_plans_MealPlanId",
                        column: x => x.MealPlanId,
                        principalTable: "meal_plans",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_meal_plan_days_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "routine_steps",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    WorkoutRoutineId = table.Column<Guid>(type: "uuid", nullable: false),
                    ExerciseId = table.Column<Guid>(type: "uuid", nullable: false),
                    SortOrder = table.Column<double>(type: "double precision", nullable: false),
                    Sets = table.Column<int>(type: "integer", nullable: false),
                    DurationSeconds = table.Column<int>(type: "integer", nullable: true),
                    RepMin = table.Column<int>(type: "integer", nullable: true),
                    RepMax = table.Column<int>(type: "integer", nullable: true),
                    LoadCount = table.Column<int>(type: "integer", nullable: true),
                    LoadGrams = table.Column<int>(type: "integer", nullable: true),
                    RestSecondsOverride = table.Column<int>(type: "integer", nullable: true),
                    IsPerSide = table.Column<bool>(type: "boolean", nullable: false),
                    SlowTempo = table.Column<bool>(type: "boolean", nullable: false),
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
                    table.PrimaryKey("PK_routine_steps", x => x.Id);
                    table.ForeignKey(
                        name: "FK_routine_steps_exercise_definitions_ExerciseId",
                        column: x => x.ExerciseId,
                        principalTable: "exercise_definitions",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_routine_steps_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_routine_steps_workout_routines_WorkoutRoutineId",
                        column: x => x.WorkoutRoutineId,
                        principalTable: "workout_routines",
                        principalColumn: "Id");
                });

            migrationBuilder.CreateTable(
                name: "workout_schedule_slots",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    DayOfWeek = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    WeekParity = table.Column<int>(type: "integer", nullable: false),
                    Kind = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    WorkoutRoutineId = table.Column<Guid>(type: "uuid", nullable: true),
                    IsOptional = table.Column<bool>(type: "boolean", nullable: false),
                    DurationMinutes = table.Column<int>(type: "integer", nullable: true),
                    IsActive = table.Column<bool>(type: "boolean", nullable: false),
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
                    table.PrimaryKey("PK_workout_schedule_slots", x => x.Id);
                    table.ForeignKey(
                        name: "FK_workout_schedule_slots_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_workout_schedule_slots_workout_routines_WorkoutRoutineId",
                        column: x => x.WorkoutRoutineId,
                        principalTable: "workout_routines",
                        principalColumn: "Id");
                });

            migrationBuilder.CreateTable(
                name: "workout_sessions",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    WorkoutRoutineId = table.Column<Guid>(type: "uuid", nullable: true),
                    RoutineName = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Date = table.Column<DateOnly>(type: "date", nullable: false),
                    StartedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    EndedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Status = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    ActiveSeconds = table.Column<int>(type: "integer", nullable: false),
                    Rpe = table.Column<int>(type: "integer", nullable: true),
                    EstimatedKcal = table.Column<int>(type: "integer", nullable: false),
                    BodyWeightKg = table.Column<decimal>(type: "numeric(18,4)", precision: 18, scale: 4, nullable: true),
                    Results = table.Column<string>(type: "character varying(20000)", maxLength: 20000, nullable: false),
                    HealthRecordId = table.Column<Guid>(type: "uuid", nullable: true),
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
                    table.PrimaryKey("PK_workout_sessions", x => x.Id);
                    table.ForeignKey(
                        name: "FK_workout_sessions_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_workout_sessions_workout_routines_WorkoutRoutineId",
                        column: x => x.WorkoutRoutineId,
                        principalTable: "workout_routines",
                        principalColumn: "Id");
                });

            migrationBuilder.CreateTable(
                name: "meal_slots",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    MealPlanDayId = table.Column<Guid>(type: "uuid", nullable: false),
                    Name = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    Kind = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    Anchor = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    OffsetMinutes = table.Column<int>(type: "integer", nullable: false),
                    DurationMinutes = table.Column<int>(type: "integer", nullable: false),
                    SortOrder = table.Column<double>(type: "double precision", nullable: false),
                    ReminderEnabled = table.Column<bool>(type: "boolean", nullable: false),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Version = table.Column<long>(type: "bigint", nullable: false),
                    IsDeleted = table.Column<bool>(type: "boolean", nullable: false),
                    DeletedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_meal_slots", x => x.Id);
                    table.ForeignKey(
                        name: "FK_meal_slots_meal_plan_days_MealPlanDayId",
                        column: x => x.MealPlanDayId,
                        principalTable: "meal_plan_days",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_meal_slots_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "meal_slot_items",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    MealSlotId = table.Column<Guid>(type: "uuid", nullable: false),
                    FoodItemId = table.Column<Guid>(type: "uuid", nullable: false),
                    Servings = table.Column<decimal>(type: "numeric(18,4)", precision: 18, scale: 4, nullable: false),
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
                    table.PrimaryKey("PK_meal_slot_items", x => x.Id);
                    table.ForeignKey(
                        name: "FK_meal_slot_items_food_items_FoodItemId",
                        column: x => x.FoodItemId,
                        principalTable: "food_items",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_meal_slot_items_meal_slots_MealSlotId",
                        column: x => x.MealSlotId,
                        principalTable: "meal_slots",
                        principalColumn: "Id");
                    table.ForeignKey(
                        name: "FK_meal_slot_items_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateIndex(
                name: "IX_diet_rules_UserId_UpdatedAtUtc",
                table: "diet_rules",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_equipment_items_UserId_UpdatedAtUtc",
                table: "equipment_items",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_exercise_definitions_HarderVariationId",
                table: "exercise_definitions",
                column: "HarderVariationId");

            migrationBuilder.CreateIndex(
                name: "IX_exercise_definitions_UserId_UpdatedAtUtc",
                table: "exercise_definitions",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_food_items_UserId_UpdatedAtUtc",
                table: "food_items",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_meal_plan_days_MealPlanId",
                table: "meal_plan_days",
                column: "MealPlanId");

            migrationBuilder.CreateIndex(
                name: "IX_meal_plan_days_UserId_UpdatedAtUtc",
                table: "meal_plan_days",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_meal_plans_UserId_UpdatedAtUtc",
                table: "meal_plans",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_meal_slot_items_FoodItemId",
                table: "meal_slot_items",
                column: "FoodItemId");

            migrationBuilder.CreateIndex(
                name: "IX_meal_slot_items_MealSlotId_SortOrder",
                table: "meal_slot_items",
                columns: new[] { "MealSlotId", "SortOrder" });

            migrationBuilder.CreateIndex(
                name: "IX_meal_slot_items_UserId_UpdatedAtUtc",
                table: "meal_slot_items",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_meal_slots_MealPlanDayId",
                table: "meal_slots",
                column: "MealPlanDayId");

            migrationBuilder.CreateIndex(
                name: "IX_meal_slots_UserId_UpdatedAtUtc",
                table: "meal_slots",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_routine_steps_ExerciseId",
                table: "routine_steps",
                column: "ExerciseId");

            migrationBuilder.CreateIndex(
                name: "IX_routine_steps_UserId_UpdatedAtUtc",
                table: "routine_steps",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_routine_steps_WorkoutRoutineId_SortOrder",
                table: "routine_steps",
                columns: new[] { "WorkoutRoutineId", "SortOrder" });

            migrationBuilder.CreateIndex(
                name: "IX_workout_routines_UserId_UpdatedAtUtc",
                table: "workout_routines",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_workout_schedule_slots_UserId_UpdatedAtUtc",
                table: "workout_schedule_slots",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_workout_schedule_slots_WorkoutRoutineId",
                table: "workout_schedule_slots",
                column: "WorkoutRoutineId");

            migrationBuilder.CreateIndex(
                name: "IX_workout_sessions_UserId_Date",
                table: "workout_sessions",
                columns: new[] { "UserId", "Date" });

            migrationBuilder.CreateIndex(
                name: "IX_workout_sessions_UserId_UpdatedAtUtc",
                table: "workout_sessions",
                columns: new[] { "UserId", "UpdatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_workout_sessions_UserId_WorkoutRoutineId_StartedAtUtc",
                table: "workout_sessions",
                columns: new[] { "UserId", "WorkoutRoutineId", "StartedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_workout_sessions_WorkoutRoutineId",
                table: "workout_sessions",
                column: "WorkoutRoutineId");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "diet_rules");

            migrationBuilder.DropTable(
                name: "equipment_items");

            migrationBuilder.DropTable(
                name: "meal_slot_items");

            migrationBuilder.DropTable(
                name: "routine_steps");

            migrationBuilder.DropTable(
                name: "workout_schedule_slots");

            migrationBuilder.DropTable(
                name: "workout_sessions");

            migrationBuilder.DropTable(
                name: "food_items");

            migrationBuilder.DropTable(
                name: "meal_slots");

            migrationBuilder.DropTable(
                name: "exercise_definitions");

            migrationBuilder.DropTable(
                name: "workout_routines");

            migrationBuilder.DropTable(
                name: "meal_plan_days");

            migrationBuilder.DropTable(
                name: "meal_plans");

            migrationBuilder.DropColumn(
                name: "ActivityLevel",
                table: "planning_profiles");

            migrationBuilder.DropColumn(
                name: "BirthYear",
                table: "planning_profiles");

            migrationBuilder.DropColumn(
                name: "CalorieAdjustmentKcal",
                table: "planning_profiles");

            migrationBuilder.DropColumn(
                name: "CalorieSurplusKcal",
                table: "planning_profiles");

            migrationBuilder.DropColumn(
                name: "DeloadUntil",
                table: "planning_profiles");

            migrationBuilder.DropColumn(
                name: "FatPercent",
                table: "planning_profiles");

            migrationBuilder.DropColumn(
                name: "FitnessSafetyAcknowledgedAtUtc",
                table: "planning_profiles");

            migrationBuilder.DropColumn(
                name: "GainRateMaxGramsPerWeek",
                table: "planning_profiles");

            migrationBuilder.DropColumn(
                name: "GainRateMinGramsPerWeek",
                table: "planning_profiles");

            migrationBuilder.DropColumn(
                name: "HeightCm",
                table: "planning_profiles");

            migrationBuilder.DropColumn(
                name: "ProteinPerKg",
                table: "planning_profiles");

            migrationBuilder.DropColumn(
                name: "Sex",
                table: "planning_profiles");

            migrationBuilder.DropColumn(
                name: "AteToPlan",
                table: "day_close_outs");

            migrationBuilder.DropColumn(
                name: "WorkoutStatus",
                table: "day_close_outs");
        }
    }
}
