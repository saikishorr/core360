using System.Net;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class RevisionApiTests(ApiFactory factory)
{
    private static DateOnly Today() => DateOnly.FromDateTime(TimeZoneInfo.ConvertTimeFromUtc(DateTime.UtcNow, TimeZoneInfo.FindSystemTimeZoneById("Asia/Kolkata")));

    private static string Id(System.Text.Json.JsonElement e) => e.GetProperty("id").GetString()!;

    [Fact]
    public async Task A_review_reschedules_its_card_and_feeds_due_counts_and_exam_progress()
    {
        var (c, _) = await factory.RegisterAsync();
        var today = Today();
        var exam = await (await c.PostJsonAsync("/api/v1/exams", new { name = "Bank PO", examDate = today.AddDays(30), status = "preparing" })).ReadDataAsync();
        var subject = await (await c.PostJsonAsync("/api/v1/syllabus-topics", new { examId = Id(exam), title = "Quant", marksWeight = 0, status = "inProgress" })).ReadDataAsync();
        var topic = await (await c.PostJsonAsync("/api/v1/syllabus-topics", new
        {
            examId = Id(exam), parentTopicId = Id(subject), title = "Percentages", marksWeight = 10, status = "covered", coveredOn = today,
        })).ReadDataAsync();
        await c.PostJsonAsync("/api/v1/syllabus-topics", new { examId = Id(exam), parentTopicId = Id(subject), title = "Time & work", marksWeight = 30, status = "notStarted" });
        var deck = await (await c.PostJsonAsync("/api/v1/review-decks", new { name = "Quant PYQs", kind = "exam", examId = Id(exam) })).ReadDataAsync();
        var card = await (await c.PostJsonAsync("/api/v1/review-cards", new
        {
            deckId = Id(deck), question = "20% of 150?", answer = "30", source = "previousYear", year = 2024, syllabusTopicId = Id(topic), dueDate = today,
        })).ReadDataAsync();
        await c.PostJsonAsync("/api/v1/review-cards", new { deckId = Id(deck), question = "15% of 200?", answer = "30", dueDate = today });

        var before = await (await c.GetAsync("/api/v1/revision/due")).ReadDataAsync();
        Assert.Equal(2, before.GetProperty("dueCount").GetInt32());

        var review = await c.PostJsonAsync("/api/v1/card-reviews", new { cardId = Id(card), grade = 4, reviewedAtUtc = DateTime.UtcNow });
        Assert.Equal(HttpStatusCode.Created, review.StatusCode);
        Assert.Equal(Id(topic), (await review.ReadDataAsync()).GetProperty("syllabusTopicId").GetString()); // copied from the card

        var updated = await (await c.GetAsync($"/api/v1/review-cards/{Id(card)}")).ReadDataAsync();
        Assert.Equal(1, updated.GetProperty("repetitions").GetInt32());
        Assert.Equal(today.AddDays(1).ToString("yyyy-MM-dd"), updated.GetProperty("dueDate").GetString());
        Assert.Equal(2, updated.GetProperty("version").GetInt64());

        var after = await (await c.GetAsync("/api/v1/revision/due")).ReadDataAsync();
        Assert.Equal(1, after.GetProperty("dueCount").GetInt32());
        Assert.Equal(1, after.GetProperty("estimatedMinutes").GetInt32());

        var progress = await (await c.GetAsync($"/api/v1/revision/exams/{Id(exam)}/progress")).ReadDataAsync();
        Assert.Equal(25, progress.GetProperty("coveragePercent").GetInt32());
        Assert.Equal(30, progress.GetProperty("daysLeft").GetInt32());
        Assert.Equal(70, progress.GetProperty("requiredPerWeekTenths").GetInt32()); // 30 × 7 / 30
        Assert.Equal(50, progress.GetProperty("actualPerWeekTenths").GetInt32()); // 10 in 14 days
        Assert.Equal(100, progress.GetProperty("topics")[0].GetProperty("percent").GetInt32());

        Assert.Equal(HttpStatusCode.NotFound, (await c.GetAsync($"/api/v1/revision/exams/{Guid.NewGuid()}/progress")).StatusCode);
        var (other, _) = await factory.RegisterAsync();
        Assert.Equal(HttpStatusCode.NotFound, (await other.GetAsync($"/api/v1/revision/exams/{Id(exam)}/progress")).StatusCode);
    }

    [Fact]
    public async Task Synced_reviews_leave_scheduling_to_the_device_and_bad_data_is_rejected()
    {
        var (c, _) = await factory.RegisterAsync();
        var today = Today();
        var deck = await (await c.PostJsonAsync("/api/v1/review-decks", new { name = "System design", kind = "interview" })).ReadDataAsync();
        var card = await (await c.PostJsonAsync("/api/v1/review-cards", new { deckId = Id(deck), question = "CAP theorem?", dueDate = today })).ReadDataAsync();
        var push = await (await c.PostJsonAsync("/api/v1/sync/push", new
        {
            deviceId = "test-device",
            mutations = new[]
            {
                new { mutationId = Guid.NewGuid(), entityType = "CardReview", entityId = Guid.NewGuid(), operation = "upsert", baseVersion = (long?)null, payload = (object)new { cardId = Id(card), grade = 5, reviewedAtUtc = DateTime.UtcNow } },
            },
        })).ReadDataAsync();
        Assert.Equal("applied", push.GetProperty("results")[0].GetProperty("status").GetString());
        Assert.Equal(0, (await (await c.GetAsync($"/api/v1/review-cards/{Id(card)}")).ReadDataAsync()).GetProperty("repetitions").GetInt32());

        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/card-reviews", new { cardId = Id(card), grade = 6, reviewedAtUtc = DateTime.UtcNow })).StatusCode);
        var exam1 = await (await c.PostJsonAsync("/api/v1/exams", new { name = "A", examDate = today.AddDays(10) })).ReadDataAsync();
        var exam2 = await (await c.PostJsonAsync("/api/v1/exams", new { name = "B", examDate = today.AddDays(10) })).ReadDataAsync();
        var t1 = await (await c.PostJsonAsync("/api/v1/syllabus-topics", new { examId = Id(exam1), title = "T1", marksWeight = 5 })).ReadDataAsync();
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/syllabus-topics", new { examId = Id(exam2), parentTopicId = Id(t1), title = "Cross" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/mock-tests", new { examId = Id(exam1), takenOn = today, score = 210, maxScore = 200 })).StatusCode);
        Assert.Equal(HttpStatusCode.Created, (await c.PostJsonAsync("/api/v1/mock-tests", new { examId = Id(exam1), takenOn = today, score = 150.5, maxScore = 200, weakTopics = "DI, puzzles" })).StatusCode);
    }
}
