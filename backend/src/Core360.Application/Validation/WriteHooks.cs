using Core360.Domain.CareerOS;
using Core360.Domain.Common;
using Core360.Domain.LifeOS;
using Core360.Domain.Platform;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Validation;

/// <summary>Completing a recurring task creates its next occurrence (REST clients; sync clients do this locally).</summary>
public sealed class RecurringTaskHook : IEntityWriteHook<TaskItem>
{
    public async Task OnWritingAsync(TaskItem e, TaskItem? previous, WriteContext ctx, CancellationToken ct)
    {
        if (e.RecurrenceRule is null || e.Status != TaskItemStatus.Done || previous?.Status == TaskItemStatus.Done)
        {
            return;
        }

        var due = e.DueAtUtc ?? ctx.NowUtc;
        var timeZone = await ctx.Db.Users.AsNoTracking().Where(u => u.Id == ctx.UserId).Select(u => u.TimeZone).FirstAsync(ct);
        if (RecurrenceRules.NextUtc(e.RecurrenceRule, due, TimeZoneHelper.Resolve(timeZone)) is not { } next)
        {
            return;
        }

        var shift = next - due;
        ctx.SideEffects.Add(new TaskItem
        {
            Title = e.Title,
            Description = e.Description,
            Priority = e.Priority,
            Kind = e.Kind,
            Category = e.Category,
            Tags = e.Tags,
            EstimatedMinutes = e.EstimatedMinutes,
            RecurrenceRule = e.RecurrenceRule,
            ParentTaskId = e.ParentTaskId,
            GoalId = e.GoalId,
            ProjectId = e.ProjectId,
            SortOrder = e.SortOrder,
            Status = TaskItemStatus.Todo,
            DueAtUtc = next,
            StartAtUtc = e.StartAtUtc + shift,
            ReminderAtUtc = e.ReminderAtUtc + shift,
        });
    }
}

/// <summary>Records every application stage transition for conversion analytics.</summary>
public sealed class JobApplicationStageHook : IEntityWriteHook<JobApplication>
{
    public Task OnWritingAsync(JobApplication e, JobApplication? previous, WriteContext ctx, CancellationToken ct)
    {
        if (previous is null || previous.Stage != e.Stage)
        {
            ctx.SideEffects.Add(new ApplicationStageChange
            {
                JobApplicationId = e.Id,
                FromStage = previous?.Stage,
                ToStage = e.Stage,
                ChangedAtUtc = ctx.NowUtc,
            });
        }

        return Task.CompletedTask;
    }
}

/// <summary>
/// CareerOS → LifeOS link: a newly scheduled interview gets a preparation task due one day before it, and the
/// parent application moves to "Interview Scheduled". Only new records are created; nothing existing is
/// overwritten except the application stage, which is the direct, expected consequence of scheduling.
/// </summary>
public sealed class InterviewPreparationHook : IEntityWriteHook<Interview>
{
    public async Task OnWritingAsync(Interview e, Interview? previous, WriteContext ctx, CancellationToken ct)
    {
        if (previous is not null || e.Outcome != InterviewOutcome.Pending)
        {
            return;
        }

        var prefs = await ctx.Db.UserPreferences.AsNoTracking().FirstOrDefaultAsync(p => p.UserId == ctx.UserId, ct);
        var application = await ctx.Db.Set<JobApplication>().FirstOrDefaultAsync(a => a.Id == e.JobApplicationId, ct);

        if (prefs?.IntelligenceEnabled != false)
        {
            var due = e.ScheduledAtUtc.AddDays(-1);
            ctx.SideEffects.Add(new TaskItem
            {
                Title = $"Prepare for {e.RoundName} interview" + (application is null ? string.Empty : $" – {application.JobTitle}"),
                Description = "Review the job description, required skills and your notes for this round.",
                Kind = TaskKind.InterviewPrep,
                Priority = Priority.High,
                DueAtUtc = due < ctx.NowUtc ? e.ScheduledAtUtc : due,
                JobApplicationId = e.JobApplicationId,
                InterviewId = e.Id,
                Category = "Career",
                Tags = "interview",
            });
            ctx.SideEffects.Add(new Reminder
            {
                Title = $"Interview: {e.RoundName}",
                RemindAtUtc = e.ScheduledAtUtc.AddHours(-1),
                Category = NotificationCategory.Interview,
                LinkedEntityType = nameof(Interview),
                LinkedEntityId = e.Id,
            });
        }

        if (application is not null && application.Stage < ApplicationStage.InterviewScheduled)
        {
            var before = application.Stage;
            application.Stage = ApplicationStage.InterviewScheduled;
            application.Version++;
            application.UpdatedAtUtc = ctx.NowUtc;
            ctx.Db.SyncChanges.Add(new SyncChange
            {
                UserId = ctx.UserId,
                EntityType = nameof(JobApplication),
                EntityId = application.Id,
                Version = application.Version,
                ChangedAtUtc = ctx.NowUtc,
            });
            ctx.SideEffects.Add(new ApplicationStageChange
            {
                JobApplicationId = application.Id,
                FromStage = before,
                ToStage = ApplicationStage.InterviewScheduled,
                ChangedAtUtc = ctx.NowUtc,
            });
        }
    }
}
