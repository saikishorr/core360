using System.Net;
using System.Text.Json;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class FitnessApiTests(ApiFactory factory)
{
    [Fact]
    public async Task Fitness_goal_round_trips_and_preserves_logged_history()
    {
        var (c, _) = await factory.RegisterAsync();
        var profile = await Create(c, "planning-profiles", new { fitnessGoal = "gain", sleepTargetMinutes = 480 });
        var log = await Create(c, "health-records", new { date = "2026-11-27", metric = "weight", value = 60, unit = "kg" });
        var before = await (await c.GetAsync($"/api/v1/planning-profiles/{profile}")).ReadDataAsync();
        Assert.Equal("gain", before.GetProperty("fitnessGoal").GetString());
        var response = await c.PutJsonAsync($"/api/v1/planning-profiles/{profile}", new { fitnessGoal = "lose", sleepTargetMinutes = 480, version = before.GetProperty("version").GetInt64() });
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var after = await (await c.GetAsync($"/api/v1/planning-profiles/{profile}")).ReadDataAsync();
        Assert.Equal("lose", after.GetProperty("fitnessGoal").GetString());
        Assert.Equal(HttpStatusCode.OK, (await c.GetAsync($"/api/v1/health-records/{log}")).StatusCode);
    }

    private static async Task<Guid> Create(HttpClient c, string resource, object body)
    {
        var res = await c.PostJsonAsync($"/api/v1/{resource}", body);
        Assert.Equal(HttpStatusCode.Created, res.StatusCode);
        return (await res.ReadDataAsync()).GetProperty("id").GetGuid();
    }

    private static async Task<JsonElement> Events(HttpClient c) => await (await c.GetAsync("/api/v1/events?pageSize=100")).ReadDataAsync();

    [Fact]
    public async Task Routine_steps_and_sessions_are_validated_and_built_ins_stay_read_only()
    {
        var (c, _) = await factory.RegisterAsync();
        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/equipment-items", new { name = "Dumbbell 5 kg", type = "dumbbell", loadGrams = 5000, quantity = 2 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/equipment-items", new { name = "Dumbbell", type = "dumbbell", quantity = 1 })).StatusCode);

        var jacks = await Create(c, "exercise-definitions", new { name = "Jumping Jacks", kind = "timed", defaultDurationSeconds = 30, met = 8.0, cues = "Arms overhead\nLand softly" });
        var curl = await Create(c, "exercise-definitions", new { name = "Biceps curl", kind = "reps", repMin = 10, repMax = 15, met = 3.5, requiredEquipment = "dumbbell", defaultLoadCount = 2, defaultLoadGrams = 5000 });
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/exercise-definitions", new { name = "Bad", kind = "timed", met = 5 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/exercise-definitions", new { name = "Bad", kind = "reps", repMin = 5, met = 5, requiredEquipment = "rowingMachine" })).StatusCode);

        var routine = await Create(c, "workout-routines", new { name = "Burn 100 Calories", goal = "conditioning", restBetweenExercisesSeconds = 15, restBetweenSetsSeconds = 15, isBuiltIn = true });
        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/routine-steps", new { workoutRoutineId = routine, exerciseId = jacks, sortOrder = 1, sets = 1, durationSeconds = 30 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/routine-steps", new { workoutRoutineId = routine, exerciseId = jacks, sortOrder = 2, sets = 1 })).StatusCode); // timed needs a duration
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/routine-steps", new { workoutRoutineId = routine, exerciseId = curl, sortOrder = 2, sets = 11, repMin = 10, repMax = 15 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/routine-steps", new { workoutRoutineId = routine, exerciseId = curl, sortOrder = 2, sets = 3, repMin = 10, repMax = 15, restSecondsOverride = 601 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/routine-steps", new { workoutRoutineId = routine, exerciseId = jacks, sortOrder = 2, sets = 1, durationSeconds = 0 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/workout-routines", new { name = "Too much rest", goal = "strength", restBetweenSetsSeconds = 700 })).StatusCode);

        var stored = await (await c.GetAsync($"/api/v1/workout-routines/{routine}")).ReadDataAsync();
        var rename = await c.PutJsonAsync($"/api/v1/workout-routines/{routine}", new { name = "Burn 200", goal = "conditioning", restBetweenExercisesSeconds = 15, restBetweenSetsSeconds = 15, isBuiltIn = true, version = stored.GetProperty("version").GetInt64() });
        Assert.Equal(HttpStatusCode.BadRequest, rename.StatusCode);

        var health = await Create(c, "health-records", new { date = "2026-11-30", metric = "workout", value = 11, unit = "min" });
        var session = await c.PostJsonAsync("/api/v1/workout-sessions", new
        {
            workoutRoutineId = routine, routineName = "Burn 100 Calories", date = "2026-11-30", startedAtUtc = "2026-11-30T04:30:00Z", endedAtUtc = "2026-11-30T04:41:00Z",
            status = "completed", activeSeconds = 420, estimatedKcal = 56, bodyWeightKg = 60, rpe = 7, healthRecordId = health,
            results = "[{\"stepId\":\"" + Guid.NewGuid() + "\",\"actualSeconds\":30,\"reps\":[],\"skipped\":false}]",
        });
        Assert.Equal(HttpStatusCode.Created, session.StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/workout-sessions", new
        {
            routineName = "x", date = "2026-11-30", startedAtUtc = "2026-11-30T04:30:00Z", endedAtUtc = "2026-11-30T04:41:00Z", status = "completed", rpe = 11, results = "not json",
        })).StatusCode);
    }

    [Fact]
    public async Task Saturday_plans_reject_non_veg_and_eggs_when_treated_as_non_veg()
    {
        var (c, _) = await factory.RegisterAsync();
        await Create(c, "diet-rules", new { dayOfWeek = "saturday", forbiddenClasses = "nonVeg", treatEggAsNonVeg = true });
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/diet-rules", new { dayOfWeek = "saturday", forbiddenClasses = "nonVeg" })).StatusCode);
        var chicken = await Create(c, "food-items", new { name = "Chicken curry", servingSize = 150, servingUnit = "g", kcal = 240, proteinG = 27, carbsG = 6, fatG = 12, dietClass = "nonVeg" });
        var egg = await Create(c, "food-items", new { name = "Boiled egg", servingSize = 50, servingUnit = "g", kcal = 78, proteinG = 6.3, carbsG = 0.6, fatG = 5.3, dietClass = "egg" });
        var paneer = await Create(c, "food-items", new { name = "Paneer", servingSize = 100, servingUnit = "g", kcal = 265, proteinG = 18, carbsG = 1.2, fatG = 21, dietClass = "veg" });
        var plan = await Create(c, "meal-plans", new { name = "Weight gain" });
        var saturday = await Create(c, "meal-plan-days", new { mealPlanId = plan, dayOfWeek = "saturday" });
        var friday = await Create(c, "meal-plan-days", new { mealPlanId = plan, dayOfWeek = "friday" });
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/meal-plan-days", new { mealPlanId = plan, dayOfWeek = "friday" })).StatusCode);
        var satDinner = await Create(c, "meal-slots", new { mealPlanDayId = saturday, name = "Dinner", kind = "dinner", anchor = "sleepStart", offsetMinutes = -150 });
        var friDinner = await Create(c, "meal-slots", new { mealPlanDayId = friday, name = "Dinner", kind = "dinner", anchor = "sleepStart", offsetMinutes = -150 });

        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/meal-slot-items", new { mealSlotId = satDinner, foodItemId = chicken, servings = 1 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/meal-slot-items", new { mealSlotId = satDinner, foodItemId = egg, servings = 2 })).StatusCode);
        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/meal-slot-items", new { mealSlotId = satDinner, foodItemId = paneer, servings = 1 })).StatusCode);
        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/meal-slot-items", new { mealSlotId = friDinner, foodItemId = chicken, servings = 1 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/meal-slot-items", new { mealSlotId = friDinner, foodItemId = egg, servings = 25 })).StatusCode);

        // Moving Friday (with chicken) to Saturday breaks the rule.
        var fri = await (await c.GetAsync($"/api/v1/meal-plan-days/{friday}")).ReadDataAsync();
        var move = await c.PutJsonAsync($"/api/v1/meal-plan-days/{friday}", new { mealPlanId = plan, dayOfWeek = "sunday", version = fri.GetProperty("version").GetInt64() });
        Assert.Equal(HttpStatusCode.OK, move.StatusCode);
        var sat = await (await c.GetAsync($"/api/v1/meal-plan-days/{saturday}")).ReadDataAsync();
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PutJsonAsync($"/api/v1/meal-plan-days/{saturday}", new { mealPlanId = plan, dayOfWeek = "sunday", version = sat.GetProperty("version").GetInt64() })).StatusCode); // duplicate day
        var sunday = await move.ReadDataAsync();
        var back = await c.PutJsonAsync($"/api/v1/meal-plan-days/{friday}", new { mealPlanId = plan, dayOfWeek = "saturday", version = sunday.GetProperty("version").GetInt64() });
        Assert.Equal(HttpStatusCode.BadRequest, back.StatusCode); // duplicate weekday and chicken on Saturday

        // With eggs allowed, eggs pass on Saturday.
        var rules = await (await c.GetAsync("/api/v1/diet-rules")).ReadDataAsync();
        var rule = rules.EnumerateArray().First();
        Assert.Equal(HttpStatusCode.OK, (await c.PutJsonAsync($"/api/v1/diet-rules/{rule.GetProperty("id").GetGuid()}", new { dayOfWeek = "saturday", forbiddenClasses = "nonVeg", treatEggAsNonVeg = false, version = rule.GetProperty("version").GetInt64() })).StatusCode);
        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/meal-slot-items", new { mealSlotId = satDinner, foodItemId = egg, servings = 2 })).StatusCode);
    }

    [Fact]
    public async Task Conditioning_is_capped_and_workouts_and_meals_follow_the_shift()
    {
        var (c, _) = await factory.RegisterAsync();
        var jacks = await Create(c, "exercise-definitions", new { name = "Jumping Jacks", kind = "timed", defaultDurationSeconds = 30, met = 8.0 });
        var routine = await Create(c, "workout-routines", new { name = "Full Body A", goal = "strength" });
        await Create(c, "routine-steps", new { workoutRoutineId = routine, exerciseId = jacks, sortOrder = 1, sets = 3, durationSeconds = 600 });
        var cardio = await Create(c, "workout-routines", new { name = "Burn 100", goal = "conditioning" });
        await Create(c, "workout-schedule-slots", new { dayOfWeek = "tuesday", kind = "conditioning", workoutRoutineId = cardio, isOptional = true });
        await Create(c, "workout-schedule-slots", new { dayOfWeek = "thursday", kind = "conditioning", workoutRoutineId = cardio, isOptional = true });
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/workout-schedule-slots", new { dayOfWeek = "saturday", kind = "conditioning", workoutRoutineId = cardio })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/workout-schedule-slots", new { dayOfWeek = "saturday", kind = "strength" })).StatusCode);
        var monday = await Create(c, "workout-schedule-slots", new { dayOfWeek = "monday", kind = "strength", workoutRoutineId = routine });

        var plan = await Create(c, "meal-plans", new { name = "Plan" });
        var day = await Create(c, "meal-plan-days", new { mealPlanId = plan, dayOfWeek = "monday" });
        var pre = await Create(c, "meal-slots", new { mealPlanDayId = day, name = "Pre-workout", kind = "preWorkout", anchor = "workoutStart", offsetMinutes = -75, durationMinutes = 15, reminderEnabled = true });

        // Monday 2030-12-02, day shift 14:00–22:00 IST: the 35-min workout ends 30 min before the shift, the snack is 75 min before it.
        var shift = await c.PostJsonAsync("/api/v1/shifts", new { shiftDate = "2030-12-02", shiftType = "regular", status = "scheduled", startUtc = "2030-12-02T08:30:00Z", endUtc = "2030-12-02T16:30:00Z" });
        Assert.Equal(HttpStatusCode.Created, shift.StatusCode);
        var events = (await Events(c)).EnumerateArray().Where(e => e.GetProperty("routineDate").GetString() == "2030-12-02").ToList();
        var workout = events.Single(e => e.GetProperty("routineKind").GetString() == "workout");
        Assert.Equal("Workout: Full Body A", workout.GetProperty("title").GetString());
        Assert.Equal(monday, workout.GetProperty("routineItemId").GetGuid());
        Assert.Equal("WorkoutRoutine", workout.GetProperty("linkedEntityType").GetString());
        var end = workout.GetProperty("endUtc").GetDateTime().ToUniversalTime();
        Assert.True(end <= new DateTime(2030, 12, 2, 8, 0, 0, DateTimeKind.Utc));
        var snack = events.Single(e => e.GetProperty("routineItemId").GetGuid() == pre);
        Assert.Equal(workout.GetProperty("startUtc").GetDateTime().AddMinutes(-75), snack.GetProperty("startUtc").GetDateTime());
        Assert.Equal(0, snack.GetProperty("reminderMinutesBefore").GetInt32());

        // Moving the shift to the evening moves the workout; a block the user edited stays put.
        var shiftId = (await shift.ReadDataAsync()).GetProperty("id").GetGuid();
        var stored = await (await c.GetAsync($"/api/v1/shifts/{shiftId}")).ReadDataAsync();
        var moved = await c.PutJsonAsync($"/api/v1/shifts/{stored.GetProperty("id").GetGuid()}", new
        {
            shiftDate = "2030-12-02", shiftType = "regular", status = "scheduled", startUtc = "2030-12-02T03:30:00Z", endUtc = "2030-12-02T11:30:00Z", version = stored.GetProperty("version").GetInt64(),
        });
        Assert.Equal(HttpStatusCode.OK, moved.StatusCode);
        var after = (await Events(c)).EnumerateArray().Single(e => e.GetProperty("routineKind").GetString() == "workout" && e.GetProperty("routineDate").GetString() == "2030-12-02");
        Assert.True(after.GetProperty("startUtc").GetDateTime().ToUniversalTime() >= new DateTime(2030, 12, 2, 12, 0, 0, DateTimeKind.Utc));
        Assert.Equal(workout.GetProperty("id").GetGuid(), after.GetProperty("id").GetGuid());
        await Create(c, "workout-sessions", new { workoutRoutineId = routine, routineName = "Full Body A", date = "2030-12-02", status = "completed", startedAtUtc = "2030-12-02T12:00:00Z", endedAtUtc = "2030-12-02T12:30:00Z", activeSeconds = 1200, estimatedKcal = 75, results = "[]" });
        var latest = await moved.ReadDataAsync();
        var cancelled = await c.PutJsonAsync($"/api/v1/shifts/{shiftId}", new { shiftDate = "2030-12-02", shiftType = "regular", status = "cancelled", startUtc = "2030-12-02T03:30:00Z", endUtc = "2030-12-02T11:30:00Z", version = latest.GetProperty("version").GetInt64() });
        Assert.Equal(HttpStatusCode.OK, cancelled.StatusCode);
        var kept = (await Events(c)).EnumerateArray().Single(e => e.GetProperty("id").GetGuid() == after.GetProperty("id").GetGuid());
        Assert.Equal(after.GetProperty("startUtc").GetDateTime(), kept.GetProperty("startUtc").GetDateTime());

    }

    [Fact]
    public async Task Sessions_write_one_workout_log_on_rest_and_sync_batches_apply_in_device_order()
    {
        var (c, _) = await factory.RegisterAsync();
        var jacks = await Create(c, "exercise-definitions", new { name = "Jumping Jacks", kind = "timed", defaultDurationSeconds = 30, met = 8.0 });
        var routine = await Create(c, "workout-routines", new { name = "Burn 100 Calories", goal = "conditioning" });

        // REST: the server writes the workout log with the shared deterministic id.
        var session = await Create(c, "workout-sessions", new
        {
            workoutRoutineId = routine, routineName = "Burn 100 Calories", date = "2026-11-30", startedAtUtc = "2026-11-30T04:30:00Z", endedAtUtc = "2026-11-30T04:41:00Z",
            status = "completed", activeSeconds = 420, estimatedKcal = 56, results = "[]",
        });
        var logId = Core360.Domain.Common.FitnessIds.SessionLog(session);
        var log = await (await c.GetAsync($"/api/v1/health-records/{logId}")).ReadDataAsync();
        Assert.Equal("workout", log.GetProperty("metric").GetString());
        Assert.Equal(11m, log.GetProperty("value").GetDecimal());
        var stored = await (await c.GetAsync($"/api/v1/workout-sessions/{session}")).ReadDataAsync();
        Assert.Equal(logId, stored.GetProperty("healthRecordId").GetGuid());

        // Sync: the device pushes the session (with its log id) before the log itself, plus a new step; nothing is created twice.
        var offline = Guid.NewGuid();
        var offlineLog = Core360.Domain.Common.FitnessIds.SessionLog(offline);
        var step = Guid.NewGuid();
        object M(string type, Guid id, object payload) => new { mutationId = Guid.NewGuid(), entityType = type, entityId = id, operation = "upsert", baseVersion = (long?)null, payload };
        var push = await (await c.PostJsonAsync("/api/v1/sync/push", new
        {
            deviceId = "test-device",
            mutations = new[]
            {
                M("RoutineStep", step, new { workoutRoutineId = routine, exerciseId = jacks, sortOrder = 1, sets = 1, durationSeconds = 30 }),
                M("WorkoutSession", offline, new { workoutRoutineId = routine, routineName = "Burn 100 Calories", date = "2026-12-01", startedAtUtc = "2026-12-01T04:30:00Z", endedAtUtc = "2026-12-01T04:41:00Z", status = "partial", activeSeconds = 300, estimatedKcal = 40, results = "[]", healthRecordId = offlineLog }),
                M("HealthRecord", offlineLog, new { date = "2026-12-01", metric = "workout", value = 11, unit = "min", source = "manual" }),
            },
        })).ReadDataAsync();
        Assert.All(push.GetProperty("results").EnumerateArray(), r => Assert.Equal("applied", r.GetProperty("status").GetString()));
        var workoutLogs = (await (await c.GetAsync("/api/v1/health-records?pageSize=100")).ReadDataAsync()).EnumerateArray().Count(r => r.GetProperty("metric").GetString() == "workout");
        Assert.Equal(2, workoutLogs);
    }

    [Fact]
    public async Task Make_up_workout_moved_by_the_device_survives_replanning_and_avoids_the_cab()
    {
        var (c, _) = await factory.RegisterAsync();
        var jacks = await Create(c, "exercise-definitions", new { name = "Jumping Jacks", kind = "timed", defaultDurationSeconds = 30, met = 8.0 });
        var routine = await Create(c, "workout-routines", new { name = "Upper Body A", goal = "hypertrophy" });
        await Create(c, "routine-steps", new { workoutRoutineId = routine, exerciseId = jacks, sortOrder = 1, sets = 3, durationSeconds = 600 });
        await Create(c, "workout-schedule-slots", new { dayOfWeek = "monday", kind = "strength", workoutRoutineId = routine });
        object Shift(string date, string start, string end, string? pickup = null, long version = 0) => new { shiftDate = date, shiftType = "regular", status = "scheduled", startUtc = start, endUtc = end, cabPickupUtc = pickup, preparationMinutes = 45, travelMinutes = 60, version };
        // Monday 14:00-22:00 IST with a 12:45 cab: the workout ends before preparation at 12:00 IST.
        var created = await c.PostJsonAsync("/api/v1/shifts", Shift("2030-12-02", "2030-12-02T08:30:00Z", "2030-12-02T16:30:00Z", "2030-12-02T07:15:00Z"));
        Assert.True(created.StatusCode == HttpStatusCode.Created, await created.Content.ReadAsStringAsync());
        var workout = (await Events(c)).EnumerateArray().Single(e => e.GetProperty("routineKind").GetString() == "workout" && e.GetProperty("routineDate").GetString()!.StartsWith("2030", StringComparison.Ordinal));
        Assert.True(workout.GetProperty("endUtc").GetDateTime().ToUniversalTime() <= new DateTime(2030, 12, 2, 6, 30, 0, DateTimeKind.Utc));

        // The device moves the missed session to Wednesday and pushes it.
        var id = workout.GetProperty("id").GetGuid();
        var payload = System.Text.Json.Nodes.JsonNode.Parse(workout.GetRawText())!.AsObject();
        payload["startUtc"] = "2030-12-04T08:30:00Z";
        payload["endUtc"] = "2030-12-04T09:05:00Z";
        payload["routineDate"] = "2030-12-04";
        payload["isUserEdited"] = true;
        var push = await (await c.PostJsonAsync("/api/v1/sync/push", new
        {
            deviceId = "test-device",
            mutations = new[] { new { mutationId = Guid.NewGuid(), entityType = "CalendarEvent", entityId = id, operation = "upsert", baseVersion = workout.GetProperty("version").GetInt64(), payload } },
        })).ReadDataAsync();
        Assert.Equal("applied", push.GetProperty("results")[0].GetProperty("status").GetString());

        // Editing Monday's shift re-plans Monday without re-creating or duplicating the moved session.
        var shift = await created.ReadDataAsync();
        var edit = await c.PutJsonAsync($"/api/v1/shifts/{shift.GetProperty("id").GetGuid()}", Shift("2030-12-02", "2030-12-02T03:30:00Z", "2030-12-02T11:30:00Z", version: shift.GetProperty("version").GetInt64()));
        Assert.Equal(HttpStatusCode.OK, edit.StatusCode);
        var kept = (await Events(c)).EnumerateArray().Single(e => e.GetProperty("routineKind").GetString() == "workout" && e.GetProperty("routineDate").GetString()!.StartsWith("2030", StringComparison.Ordinal));
        Assert.Equal(id, kept.GetProperty("id").GetGuid());
        Assert.Equal("2030-12-04", kept.GetProperty("routineDate").GetString());
    }

    [Fact]
    public async Task Low_intake_and_irregular_training_create_insights()
    {
        var (c, _) = await factory.RegisterAsync();
        await Create(c, "planning-profiles", new { fitnessGoal = "gain", sleepTargetMinutes = 480, sex = "male", birthYear = 2001, heightCm = 165, activityLevel = "sedentary", calorieSurplusKcal = 400, proteinPerKg = 1.8, fatPercent = 25, gainRateMinGramsPerWeek = 250, gainRateMaxGramsPerWeek = 500 });
        var today = DateOnly.FromDateTime(DateTime.UtcNow.AddHours(5.5));
        await Create(c, "health-records", new { date = today.AddDays(-1), metric = "weight", value = 52, unit = "kg", source = "manual" });
        for (var i = 1; i <= 4; i++)
        {
            await Create(c, "health-records", new { date = today.AddDays(-i), metric = "meal", value = 1500, unit = "kcal", source = "manual", notes = "Lunch · 50.0 g protein (estimate)" });
            await Create(c, "events", new { title = "Workout: Upper Body A", eventType = "timeBlock", startUtc = $"{today.AddDays(-i):yyyy-MM-dd}T09:00:00Z", endUtc = $"{today.AddDays(-i):yyyy-MM-dd}T09:45:00Z", routineKind = "workout", routineDate = today.AddDays(-i), linkedEntityType = "WorkoutRoutine", linkedEntityId = Guid.NewGuid() });
        }

        var titles = await InsightTitles(c);
        Assert.Contains(titles, t => t.StartsWith("Eating about ", StringComparison.Ordinal));
        Assert.Contains(titles, t => t.StartsWith("Protein is about 44 g", StringComparison.Ordinal));
        Assert.Contains("Workouts are irregular: 0 of 4 done", titles);
    }

    private static async Task<List<string>> InsightTitles(HttpClient c)
    {
        var insights = await (await c.PostAsync("/api/v1/insights/refresh", null)).ReadDataAsync();
        return [.. (insights.ValueKind == JsonValueKind.Array ? insights : insights.GetProperty("items")).EnumerateArray().Select(i => i.GetProperty("title").GetString()!)];
    }
}
