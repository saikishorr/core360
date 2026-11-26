using Core360.Domain.Common;
using Core360.Domain.FinTrack;

namespace Core360.UnitTests;

/// <summary>Research journal rules. Shared vectors with mobile/test/invest_journal_test.dart.</summary>
public class JournalMathTests
{
    private static ResearchNote N(string research, string? next = null, string? last = null, ResearchDecision d = ResearchDecision.Researching, int? months = null) => new()
    {
        ResearchDate = DateOnly.Parse(research), NextReviewOn = next is null ? null : DateOnly.Parse(next), LastReviewedOn = last is null ? null : DateOnly.Parse(last), Decision = d, PlannedHorizonMonths = months,
    };

    [Fact]
    public void Review_dates_due_state_and_horizon()
    {
        var today = new DateOnly(2026, 11, 26);
        Assert.Equal(new DateOnly(2026, 11, 26), JournalMath.NextReview(N("2026-08-28"))); // research + 90 days
        Assert.True(JournalMath.ReviewDue(N("2026-08-28"), today));
        Assert.False(JournalMath.ReviewDue(N("2026-08-29"), today));
        Assert.Equal(new DateOnly(2027, 1, 1), JournalMath.NextReview(N("2026-01-01", next: "2027-01-01", last: "2026-06-01"))); // explicit date wins
        Assert.Equal(new DateOnly(2026, 8, 30), JournalMath.NextReview(N("2026-01-01", last: "2026-06-01")));
        Assert.False(JournalMath.ReviewDue(N("2026-01-01", d: ResearchDecision.Rejected), today)); // closed theses are not reviewed
        Assert.False(JournalMath.ReviewDue(N("2026-01-01", d: ResearchDecision.Exited), today));
        Assert.True(JournalMath.ReviewDue(N("2026-01-01", d: ResearchDecision.Invested), today));

        Assert.Null(JournalMath.HorizonElapsedBps(N("2026-01-01"), today));
        Assert.Equal(4986L, JournalMath.HorizonElapsedBps(N("2026-01-01", months: 12), new DateOnly(2026, 7, 2))); // 182 of 365 days = 49.86 %
        Assert.Equal(10_000L, JournalMath.HorizonElapsedBps(N("2024-01-01", months: 12), today));
        Assert.Equal(0L, JournalMath.HorizonElapsedBps(N("2026-12-01", months: 12), today));
    }

    [Fact]
    public void Thesis_changes_are_detected_field_by_field()
    {
        var a = new ResearchNote { Thesis = "Margins expand", Risks = "Input costs", Decision = ResearchDecision.Researching };
        Assert.False(JournalMath.ThesisChanged(a, new ResearchNote { Thesis = "Margins expand", Risks = "Input costs", Decision = ResearchDecision.Researching, ReviewNotes = "Q2 in line" }));
        Assert.True(JournalMath.ThesisChanged(a, new ResearchNote { Thesis = "Margins expand", Risks = "Input costs, FX", Decision = ResearchDecision.Researching }));
        Assert.True(JournalMath.ThesisChanged(a, new ResearchNote { Thesis = "Margins expand", Risks = "Input costs", Decision = ResearchDecision.Invested }));
    }
}
