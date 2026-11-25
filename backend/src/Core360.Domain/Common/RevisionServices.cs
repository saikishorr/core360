using Core360.Domain.CareerOS;

namespace Core360.Domain.Common;

public sealed record CardSchedule(int Repetitions, int IntervalDays, int EasePermille, int Lapses, DateOnly DueDate);

/// <summary>
/// SM-2 spaced repetition with an integer ease (permille) so server and device agree exactly. Grades 0–5; below 3 is
/// a lapse (back to a 1-day interval). The interval uses the ease after this review's update. Mirrors
/// <c>mobile/lib/core/domain/revision.dart</c> (Sm2) – same test vectors.
/// </summary>
public static class Sm2
{
    public const int DefaultEase = 2500;
    public const int MinEase = 1300;

    public static CardSchedule Review(CardSchedule s, int grade, DateOnly today)
    {
        var q = Math.Clamp(grade, 0, 5);
        var miss = 5 - q;
        var ease = Math.Max(MinEase, s.EasePermille + 100 - miss * (80 + miss * 20));
        if (q < 3)
        {
            return new CardSchedule(0, 1, ease, s.Lapses + 1, today.AddDays(1));
        }

        var interval = s.Repetitions switch
        {
            0 => 1,
            1 => 6,
            _ => (s.IntervalDays * ease + 500) / 1000, // round half up
        };
        interval = Math.Max(1, interval);
        return new CardSchedule(s.Repetitions + 1, interval, ease, s.Lapses, today.AddDays(interval));
    }

    public static CardSchedule Of(ReviewCard c) => new(c.Repetitions, c.IntervalDays, c.EasePermille, c.Lapses, c.DueDate);

    public static void Apply(ReviewCard c, CardSchedule s, DateOnly today)
    {
        c.Repetitions = s.Repetitions;
        c.IntervalDays = s.IntervalDays;
        c.EasePermille = s.EasePermille;
        c.Lapses = s.Lapses;
        c.DueDate = s.DueDate;
        c.LastReviewedOn = today;
    }

    public static bool IsDue(ReviewCard c, DateOnly today) => !c.IsDeleted && !c.IsSuspended && c.DueDate <= today;

    /// <summary>About 20 seconds per card.</summary>
    public static int EstimatedMinutes(int cards) => (cards + 2) / 3;
}

/// <param name="Percent">Correct (grade ≥ 3) of reviews, rounded half up; null without reviews.</param>
public sealed record TopicAccuracy(Guid TopicId, string Title, int Reviews, int Correct, int? Percent);

/// <param name="RequiredPerWeekTenths">Marks weight still to cover per week ×10 (rounded up); null on/after exam day.</param>
/// <param name="ActualPerWeekTenths">Weight covered in the last 14 days, per week ×10.</param>
public sealed record ExamProgress(
    int TotalWeight,
    int CoveredWeight,
    int CoveragePercent,
    int DaysLeft,
    int RemainingWeight,
    int? RequiredPerWeekTenths,
    int ActualPerWeekTenths,
    bool? OnTrack,
    IReadOnlyList<TopicAccuracy> Subjects,
    IReadOnlyList<TopicAccuracy> Topics,
    int? LatestMockPercent,
    int? MockAveragePercent,
    int MockCount);

/// <summary>Exam coverage, accuracy per topic, required vs actual pace and mock trend. Mirrors revision.dart (ExamMath).</summary>
public static class ExamMath
{
    public const int PaceWindowDays = 14;

    private static int HalfUpPercent(int part, int whole) => whole == 0 ? 0 : (part * 200 + whole) / (2 * whole);

    public static int MockPercent(MockTest m) => m.MaxScore <= 0 ? 0 : (int)Math.Round(m.Score * 100m / m.MaxScore, MidpointRounding.AwayFromZero);

    public static ExamProgress Progress(Exam exam, IEnumerable<SyllabusTopic> topics, IEnumerable<CardReview> reviews, IEnumerable<MockTest> mocks, DateOnly today)
    {
        var live = topics.Where(t => !t.IsDeleted && t.ExamId == exam.Id).ToList();
        var children = live.Where(t => t.ParentTopicId is not null).GroupBy(t => t.ParentTopicId!.Value).ToDictionary(g => g.Key, g => g.ToList());
        var leaves = live.Where(t => !children.ContainsKey(t.Id)).ToList();
        var anyWeight = leaves.Sum(t => Math.Max(0, t.MarksWeight)) > 0;
        int Weight(SyllabusTopic t) => anyWeight ? Math.Max(0, t.MarksWeight) : 1;
        static bool Covered(SyllabusTopic t) => t.Status is SyllabusStatus.Covered or SyllabusStatus.Revised;

        var total = leaves.Sum(Weight);
        var covered = leaves.Where(Covered).Sum(Weight);
        var remaining = total - covered;
        var daysLeft = Math.Max(0, exam.ExamDate.DayNumber - today.DayNumber);
        int? required = daysLeft > 0 ? (remaining * 70 + daysLeft - 1) / daysLeft : null;
        var recentFrom = today.AddDays(-(PaceWindowDays - 1));
        var recent = leaves.Where(t => Covered(t) && t.CoveredOn is { } d && d >= recentFrom && d <= today).Sum(Weight);
        var actual = recent * 70 / PaceWindowDays;

        // Accuracy: a review counts for its topic and every ancestor.
        var byId = live.ToDictionary(t => t.Id);
        var counts = new Dictionary<Guid, (int Reviews, int Correct)>();
        foreach (var r in reviews.Where(r => !r.IsDeleted && r.SyllabusTopicId is not null))
        {
            var id = r.SyllabusTopicId;
            var guard = 0;
            while (id is { } current && byId.TryGetValue(current, out var topic) && guard++ < 32)
            {
                var (n, c) = counts.GetValueOrDefault(current);
                counts[current] = (n + 1, c + (r.Grade >= 3 ? 1 : 0));
                id = topic.ParentTopicId;
            }
        }

        TopicAccuracy Acc(SyllabusTopic t)
        {
            var (n, c) = counts.GetValueOrDefault(t.Id);
            return new TopicAccuracy(t.Id, t.Title, n, c, n == 0 ? null : HalfUpPercent(c, n));
        }

        var subjects = live.Where(t => t.ParentTopicId is null || !byId.ContainsKey(t.ParentTopicId.Value))
            .OrderBy(t => t.SortOrder).ThenBy(t => t.Title, StringComparer.Ordinal).Select(Acc).ToList();
        var weakest = leaves.Select(Acc).Where(a => a.Reviews > 0)
            .OrderBy(a => a.Percent).ThenBy(a => a.Title, StringComparer.Ordinal).ToList();

        var mockList = mocks.Where(m => !m.IsDeleted && m.ExamId == exam.Id).OrderBy(m => m.TakenOn).ToList();
        int? latest = mockList.Count == 0 ? null : MockPercent(mockList[^1]);
        var last3 = mockList.TakeLast(3).Select(MockPercent).ToList();
        int? average = last3.Count == 0 ? null : (last3.Sum() * 2 + last3.Count) / (2 * last3.Count);

        return new ExamProgress(total, covered, total == 0 ? 0 : covered * 100 / total, daysLeft, remaining, required, actual,
            required is null ? null : actual >= required, subjects, weakest, latest, average, mockList.Count);
    }
}
