using Core360.Domain.CareerOS;
using Core360.Domain.Common;

namespace Core360.UnitTests;

/// <summary>Shared vectors with mobile/test/revision_test.dart.</summary>
public class RevisionTests
{
    private static readonly DateOnly D = new(2026, 3, 1);

    [Fact]
    public void Sm2_sequence_of_reviews()
    {
        var s = new CardSchedule(0, 0, Sm2.DefaultEase, 0, D);
        s = Sm2.Review(s, 4, D);
        Assert.Equal(new CardSchedule(1, 1, 2500, 0, D.AddDays(1)), s);
        s = Sm2.Review(s, 5, D.AddDays(1));
        Assert.Equal(new CardSchedule(2, 6, 2600, 0, D.AddDays(7)), s);
        s = Sm2.Review(s, 4, D.AddDays(7));
        Assert.Equal(new CardSchedule(3, 16, 2600, 0, D.AddDays(23)), s); // 6 × 2.6 = 15.6 → 16
        s = Sm2.Review(s, 2, D.AddDays(23));
        Assert.Equal(new CardSchedule(0, 1, 2280, 1, D.AddDays(24)), s); // lapse
        s = Sm2.Review(s, 3, D.AddDays(24));
        Assert.Equal(new CardSchedule(1, 1, 2140, 1, D.AddDays(25)), s);
    }

    [Fact]
    public void Sm2_rounding_and_minimum_ease()
    {
        Assert.Equal(new CardSchedule(4, 12, 2300, 0, D.AddDays(12)), Sm2.Review(new CardSchedule(3, 5, 2300, 0, D), 4, D)); // 11.5 → 12
        Assert.Equal(1300, Sm2.Review(new CardSchedule(5, 30, 1400, 2, D), 0, D).EasePermille);
        Assert.Equal(1300, Sm2.Review(new CardSchedule(5, 30, 1300, 2, D), 3, D).EasePermille);
        Assert.Equal(7, Sm2.EstimatedMinutes(20));
        Assert.Equal(0, Sm2.EstimatedMinutes(0));
    }

    private static Guid G(int n) => Guid.Parse($"eeeeeeee-0000-0000-0000-{n:D12}");

    public static (Exam, SyllabusTopic[], CardReview[], MockTest[]) Sample()
    {
        var exam = new Exam { Id = G(1), Name = "Bank PO", ExamDate = new(2026, 4, 30) };
        Guid q = G(10), q1 = G(11), q2 = G(12), q3 = G(13), r = G(20), r1 = G(21), r2 = G(22);
        SyllabusTopic T(Guid id, Guid? parent, string title, int weight, SyllabusStatus status, DateOnly? on = null, double sort = 0) =>
            new() { Id = id, ExamId = exam.Id, ParentTopicId = parent, Title = title, MarksWeight = weight, Status = status, CoveredOn = on, SortOrder = sort };
        SyllabusTopic[] topics =
        [
            T(q, null, "Quant", 0, SyllabusStatus.InProgress, sort: 0),
            T(q1, q, "Percentages", 10, SyllabusStatus.Covered, new(2026, 3, 25)),
            T(q2, q, "Time & work", 15, SyllabusStatus.NotStarted),
            T(q3, q, "Data interpretation", 25, SyllabusStatus.InProgress),
            T(r, null, "Reasoning", 0, SyllabusStatus.InProgress, sort: 1),
            T(r1, r, "Puzzles", 30, SyllabusStatus.Revised, new(2026, 3, 1)),
            T(r2, r, "Syllogism", 20, SyllabusStatus.Covered),
            new() { Id = G(30), ExamId = exam.Id, Title = "Deleted", MarksWeight = 100, IsDeleted = true },
        ];
        CardReview Rv(Guid topic, int grade) => new() { SyllabusTopicId = topic, Grade = grade };
        CardReview[] reviews = [Rv(q1, 5), Rv(q1, 4), Rv(q1, 2), Rv(q3, 1), Rv(q3, 3), Rv(r1, 5), Rv(r1, 5), Rv(q, 0)];
        MockTest M(int month, int day, decimal score) => new() { ExamId = exam.Id, TakenOn = new(2026, month, day), Score = score, MaxScore = 200 };
        MockTest[] mocks = [M(3, 10, 120), M(3, 20, 130), M(3, 28, 155.5m), M(3, 1, 100)];
        return (exam, topics, reviews, mocks);
    }

    [Fact]
    public void Exam_coverage_pace_accuracy_and_mocks()
    {
        var (exam, topics, reviews, mocks) = Sample();
        var p = ExamMath.Progress(exam, topics, reviews, mocks, new DateOnly(2026, 3, 31));
        Assert.Equal((100, 60, 60, 30, 40), (p.TotalWeight, p.CoveredWeight, p.CoveragePercent, p.DaysLeft, p.RemainingWeight));
        Assert.Equal(94, p.RequiredPerWeekTenths); // 40 × 7 / 30 = 9.33 → 9.4 per week (rounded up)
        Assert.Equal(50, p.ActualPerWeekTenths); // 10 covered in the last 14 days → 5.0 per week
        Assert.False(p.OnTrack);
        Assert.Equal(["Quant:6:3:50", "Reasoning:2:2:100"], p.Subjects.Select(a => $"{a.Title}:{a.Reviews}:{a.Correct}:{a.Percent}"));
        Assert.Equal(["Data interpretation:50", "Percentages:67", "Puzzles:100"], p.Topics.Select(a => $"{a.Title}:{a.Percent}"));
        Assert.Equal((78, 68, 4), (p.LatestMockPercent, p.MockAveragePercent, p.MockCount));
    }

    [Fact]
    public void Exam_day_and_unweighted_syllabus()
    {
        var (exam, topics, _, _) = Sample();
        var onDay = ExamMath.Progress(exam, topics, [], [], new DateOnly(2026, 4, 30));
        Assert.Equal((0, (int?)null, (bool?)null), (onDay.DaysLeft, onDay.RequiredPerWeekTenths, onDay.OnTrack));
        Assert.Equal((0, (int?)null, (int?)null), (onDay.MockCount, onDay.LatestMockPercent, onDay.MockAveragePercent));

        SyllabusTopic[] plain =
        [
            new() { ExamId = exam.Id, Title = "A", Status = SyllabusStatus.Covered },
            new() { ExamId = exam.Id, Title = "B" },
            new() { ExamId = exam.Id, Title = "C" },
        ];
        var p = ExamMath.Progress(exam, plain, [], [], new DateOnly(2026, 4, 23));
        Assert.Equal((3, 1, 33, 7), (p.TotalWeight, p.CoveredWeight, p.CoveragePercent, p.DaysLeft));
        Assert.Equal(20, p.RequiredPerWeekTenths); // 2 topics in a week
    }
}
