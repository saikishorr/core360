using Core360.Domain.CareerOS;
using Core360.Domain.Common;
using Core360.Domain.DevDesk;
using Core360.Domain.FinTrack;
using Core360.Domain.LifeOS;
using Core360.Domain.Platform;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Intelligence;

// Dates and open points of the Personal OS records. Mirrors mobile/lib/core/domain/personal_insights.dart.

/// <summary>Decisions whose review date has come and whose outcome is not written down yet.</summary>
public sealed class DecisionReviewRule : IInsightRule
{
    public string Key => "life.decision_review";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var today = ctx.Today;
        var due = await ctx.Db.Set<DecisionEntry>().AsNoTracking().Where(d => !d.IsDeleted && d.ReviewOn != null && d.ReviewOn <= today && (d.ActualOutcome == null || d.ActualOutcome == "")).ToListAsync(ct);
        return due.Select(d => new InsightCandidate($"{d.Id}:{d.ReviewOn:yyyy-MM-dd}", "life", $"Look back on: {d.Title}",
            string.IsNullOrWhiteSpace(d.ExpectedOutcome) ? $"You planned to review this decision on {d.ReviewOn:dd MMM yyyy}." : $"You planned to review this decision on {d.ReviewOn:dd MMM yyyy}. You expected: {d.ExpectedOutcome}",
            InsightSeverity.Suggestion, nameof(DecisionEntry), d.Id));
    }
}

/// <summary>Client conversations with a follow-up that is due.</summary>
public sealed class ClientFollowUpRule : IInsightRule
{
    public string Key => "dev.client_follow_up";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var today = ctx.Today;
        var due = await ctx.Db.Set<ClientInteraction>().AsNoTracking().Where(i => !i.IsDeleted && !i.FollowUpDone && i.FollowUpOn != null && i.FollowUpOn <= today).ToListAsync(ct);
        var clientIds = due.Select(i => i.ClientId).Distinct().ToList();
        var names = await ctx.Db.Set<Client>().AsNoTracking().Where(c => clientIds.Contains(c.Id)).ToDictionaryAsync(c => c.Id, c => c.Name, ct);
        return due.Select(i => new InsightCandidate($"{i.Id}:{i.FollowUpOn:yyyy-MM-dd}", "dev", $"Follow up with {names.GetValueOrDefault(i.ClientId, "your client")}",
            $"Planned for {i.FollowUpOn:dd MMM yyyy} after: {i.Summary}", i.FollowUpOn < today ? InsightSeverity.Warning : InsightSeverity.Suggestion, nameof(Client), i.ClientId));
    }
}

/// <summary>Incidents that are not resolved.</summary>
public sealed class OpenIncidentRule : IInsightRule
{
    public string Key => "dev.open_incident";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var open = await ctx.Db.Set<ServiceIncident>().AsNoTracking().Where(i => !i.IsDeleted && i.Status != IncidentStatus.Resolved).ToListAsync(ct);
        return open.Select(i => new InsightCandidate($"{i.Id}", "dev", $"Open incident: {i.Title}",
            $"Open since {TimeZoneHelper.LocalDate(i.StartedAtUtc, ctx.Zone):dd MMM yyyy}. Write down the cause and the fix when it is resolved.",
            i.Severity is IssueSeverity.High or IssueSeverity.Critical ? InsightSeverity.Warning : InsightSeverity.Suggestion, nameof(ServiceIncident), i.Id));
    }
}

/// <summary>Learning topics and "What I learned" entries whose revision date has come.</summary>
public sealed class RevisionDueRule : IInsightRule
{
    public string Key => "career.revision_due";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var today = ctx.Today;
        var topics = await ctx.Db.Set<LearningTopic>().AsNoTracking().Where(t => !t.IsDeleted && t.NextRevisionDate != null && t.NextRevisionDate <= today).Select(t => new { t.Title, t.NextRevisionDate }).ToListAsync(ct);
        var entries = await ctx.Db.Set<LearningEntry>().AsNoTracking().Where(e => !e.IsDeleted && e.NextRevisionDate != null && e.NextRevisionDate <= today).Select(e => new { Title = e.Topic, e.NextRevisionDate }).ToListAsync(ct);
        var due = topics.Concat(entries).OrderBy(x => x.NextRevisionDate).ToList();
        return due.Count == 0
            ? []
            : [new InsightCandidate($"{today:yyyy-MM-dd}:{due.Count}", "career", due.Count == 1 ? $"Time to revise: {due[0].Title}" : $"{due.Count} topics are due for revision",
                "Recalling a topic just before you forget it keeps it. Explain it from memory first, then check your notes.", InsightSeverity.Suggestion)];
    }
}

/// <summary>Important personal dates in the next seven days.</summary>
public sealed class UpcomingLifeEventRule : IInsightRule
{
    public const int HorizonDays = 7;

    public string Key => "life.upcoming_event";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var events = await ctx.Db.Set<LifeEvent>().AsNoTracking().Where(e => !e.IsDeleted && (e.RepeatsYearly || e.EventDate >= ctx.Today)).ToListAsync(ct);
        return events.Select(e => (Event: e, On: LifeDates.Next(e.EventDate, e.RepeatsYearly, ctx.Today)))
            .Where(x => x.On is { } on && on.DayNumber - ctx.Today.DayNumber <= HorizonDays)
            .Select(x => new InsightCandidate($"{x.Event.Id}:{x.On:yyyy-MM-dd}", "life", $"{x.Event.Title} on {x.On:dd MMM yyyy}",
                x.Event.RepeatsYearly && x.On!.Value.Year > x.Event.EventDate.Year ? $"{x.On.Value.Year - x.Event.EventDate.Year} year(s) since {x.Event.EventDate:dd MMM yyyy}." : "From your life timeline.",
                InsightSeverity.Info, nameof(LifeEvent), x.Event.Id));
    }
}

/// <summary>Loan instalments that are due within three days or overdue.</summary>
public sealed class EmiDueRule : IInsightRule
{
    public const int HorizonDays = 3;

    public string Key => "finance.emi_due";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var (today, until) = (ctx.Today, ctx.Today.AddDays(HorizonDays));
        var due = await ctx.Db.Set<LoanPayment>().AsNoTracking().Where(p => !p.IsDeleted && p.Status == LoanPaymentStatus.Due && p.DueDate <= until).ToListAsync(ct);
        var loanIds = due.Select(p => p.LoanId).Distinct().ToList();
        var names = await ctx.Db.Set<Loan>().AsNoTracking().Where(l => loanIds.Contains(l.Id)).ToDictionaryAsync(l => l.Id, l => l.Name, ct);
        return due.Select(p => new InsightCandidate($"{p.Id}", "finance", p.DueDate < today ? $"EMI not marked as paid: {names.GetValueOrDefault(p.LoanId, "loan")}" : $"EMI due: {names.GetValueOrDefault(p.LoanId, "loan")}",
            $"{InsightContext.Inr(p.AmountMinor)} on {p.DueDate:dd MMM yyyy}. Mark it as paid once the bank has booked it.", p.DueDate < today ? InsightSeverity.Warning : InsightSeverity.Suggestion, nameof(Loan), p.LoanId));
    }
}

/// <summary>Job applications whose follow-up time has come.</summary>
public sealed class ApplicationFollowUpRule : IInsightRule
{
    public string Key => "career.application_follow_up";

    public async Task<IEnumerable<InsightCandidate>> EvaluateAsync(InsightContext ctx, CancellationToken ct)
    {
        var due = await ctx.Db.Set<JobApplication>().AsNoTracking()
            .Where(a => !a.IsDeleted && a.FollowUpAtUtc != null && a.Stage != ApplicationStage.Accepted && a.Stage != ApplicationStage.Rejected && a.Stage != ApplicationStage.Withdrawn).ToListAsync(ct);
        return due.Where(a => TimeZoneHelper.LocalDate(a.FollowUpAtUtc!.Value, ctx.Zone) <= ctx.Today)
            .Select(a => new InsightCandidate($"{a.Id}:{a.FollowUpAtUtc:yyyy-MM-dd}", "career", $"Follow up on your application: {a.JobTitle}",
                $"You planned to follow up on {TimeZoneHelper.LocalDate(a.FollowUpAtUtc!.Value, ctx.Zone):dd MMM yyyy}.", InsightSeverity.Suggestion, nameof(JobApplication), a.Id));
    }
}
