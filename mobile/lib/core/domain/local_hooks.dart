import 'shiftsync.dart';
import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'billing.dart';
import 'workout_habits.dart';
import 'fitness.dart';
import 'fitness_data.dart';
import 'invest.dart';
import 'revision.dart';
import 'routine.dart';

const _stageOrder = ['saved', 'applied', 'shortlisted', 'interviewScheduled', 'interviewCompleted', 'offerReceived', 'accepted', 'rejected', 'withdrawn'];

/// Cross-module automation executed on the device (so it works offline). The server skips its equivalent hooks
/// for sync pushes, so these records are created exactly once. Mirrors backend Validation/WriteHooks.cs.
Future<void> runLocalHooks(LocalStore store, EntityType type, Json? previous, Json saved) async {
  switch (type) {
    case EntityType.jobApplication:
      if (previous == null || previous['stage'] != saved['stage']) {
        await store.save(EntityType.applicationStageChange, {
          'jobApplicationId': saved['id'],
          'fromStage': previous?['stage'],
          'toStage': saved['stage'],
          'changedAtUtc': AppTime.isoUtc(AppTime.nowUtc()),
        });
      }
    case EntityType.interview:
      if (previous != null || saved['outcome'] != 'pending') return;
      final at = saved.utc('scheduledAtUtc');
      if (at == null) return;
      final app = await store.get(EntityType.jobApplication, saved['jobApplicationId'] as String?);
      final dayBefore = at.subtract(const Duration(days: 1));
      await store.save(EntityType.taskItem, {
        'title': 'Prepare for ${saved.str('roundName')} interview${app == null ? '' : ' – ${app.str('jobTitle')}'}',
        'description': 'Review the job description, required skills and your notes for this round.',
        'kind': 'interviewPrep',
        'priority': 'high',
        'status': 'todo',
        'dueAtUtc': AppTime.isoUtc(dayBefore.isBefore(AppTime.nowUtc()) ? at : dayBefore),
        'jobApplicationId': saved['jobApplicationId'],
        'interviewId': saved['id'],
        'category': 'Career',
        'tags': 'interview',
        'sortOrder': 0,
      });
      await store.save(EntityType.reminder, {
        'title': 'Interview: ${saved.str('roundName')}',
        'remindAtUtc': AppTime.isoUtc(at.subtract(const Duration(hours: 1))),
        'category': 'interview',
        'isCompleted': false,
        'linkedEntityType': 'Interview',
        'linkedEntityId': saved['id'],
      });
      if (app != null && _stageOrder.indexOf(app.str('stage')) < _stageOrder.indexOf('interviewScheduled')) {
        await store.save(EntityType.jobApplication, {...app, 'stage': 'interviewScheduled'});
      }
    case EntityType.taskItem:
      final rule = saved['recurrenceRule'] as String?;
      if (rule == null || saved['status'] != 'done' || previous?['status'] == 'done') return;
      final due = saved.utc('dueAtUtc') ?? AppTime.nowUtc();
      final next = nextOccurrence(rule, AppTime.local(due));
      if (next == null) return;
      final shift = AppTime.toUtc(next).difference(due);
      await store.save(EntityType.taskItem, {
        for (final e in saved.entries)
          if (!const {'id', 'createdAtUtc', 'updatedAtUtc', 'version', 'completedAtUtc'}.contains(e.key)) e.key: e.value,
        'status': 'todo',
        'dueAtUtc': AppTime.isoUtc(due.add(shift)),
        if (saved.utc('reminderAtUtc') != null) 'reminderAtUtc': AppTime.isoUtc(saved.utc('reminderAtUtc')!.add(shift)),
        if (saved.utc('startAtUtc') != null) 'startAtUtc': AppTime.isoUtc(saved.utc('startAtUtc')!.add(shift)),
      });
    case EntityType.workShift:
      // Creating, moving, cancelling or deleting a shift regenerates that day's routine blocks (server: RoutineShiftHook).
      await reconcileCab(store, saved);
      await reconcileRoutineForShift(store, saved, previous);
      // Workouts and meals follow the new sleep blocks and the shift (server: FitnessPlanSync from RoutineShiftHook).
      // The next day too: its waking time follows a late or night shift.
      await reconcileFitnessDays(store, {
        for (final d in [saved.date('shiftDate'), previous?.date('shiftDate')])
          if (d != null) ...[d, DateTime(d.year, d.month, d.day + 1)],
      });
    case EntityType.workoutScheduleSlot || EntityType.mealSlot || EntityType.mealPlan || EntityType.mealPlanDay || EntityType.workoutRoutine || EntityType.routineStep:
      // Template, plan or routine-length changes re-plan the coming week (server: WorkoutSlotPlanHook / MealSlotPlanHook).
      await refreshUpcomingFitness(store);
    case EntityType.healthRecord:
      await syncWorkoutHabits(store, type, previous, saved);
    case EntityType.workoutSession:
      await syncWorkoutHabits(store, type, previous, saved);
      // A new session writes the workout log once, with the server's deterministic id (WorkoutSessionLogHook).
      if (previous != null || saved['healthRecordId'] != null || saved['isDeleted'] == true) return;
      final id = FitnessIds.sessionLog(saved.id);
      final start = saved.utc('startedAtUtc');
      final end = saved.utc('endedAtUtc');
      if ((await store.getWithDeleted(EntityType.healthRecord, id)) == null && start != null && end != null) {
        final minutes = (end.difference(start).inSeconds / 60).round();
        await store.save(EntityType.healthRecord, {
          'id': id,
          'date': saved['date'],
          'metric': 'workout',
          'value': minutes < 1 ? 1 : minutes,
          'unit': 'min',
          'startUtc': saved['startedAtUtc'],
          'endUtc': saved['endedAtUtc'],
          'source': 'manual',
          'notes': '${saved.str('routineName')} · ≈ ${saved.integer('estimatedKcal')} kcal (estimate)',
        }, runHooks: false);
      }
      await store.save(EntityType.workoutSession, {...saved, 'healthRecordId': id}, runHooks: false);
    case EntityType.cardReview:
      // A new review reschedules its card with SM-2 (server: CardReviewHook).
      if (previous != null) return;
      final card = await store.get(EntityType.reviewCard, saved['cardId'] as String?);
      final at = saved.utc('reviewedAtUtc');
      if (card == null || at == null) return;
      final today = AppTime.dateOnly(AppTime.local(at));
      await store.save(EntityType.reviewCard, Sm2.apply(card, Sm2.review(CardSchedule.of(card), saved.integer('grade'), today), today));
    case EntityType.researchNote:
      // Thesis version history (server: ResearchNoteRevisionHook).
      await keepThesisRevision(store, previous, saved);
    case EntityType.investmentTransaction:
      // One FinTrack cash movement per investment transaction, same id as the server (InvestmentCashHook).
      await syncInvestmentCash(store, previous, saved);
    case EntityType.invoicePayment:
      // One FinTrack income transaction per payment, same id as the server (InvoicePaymentHook).
      await syncPaymentTransaction(store, previous, saved);
    case EntityType.snippetFile:
      // Version history: the previous content of a changed file is kept (server: SnippetRevisionHook).
      final before = previous?.str('content') ?? '';
      if (previous == null || before.isEmpty || before == saved.str('content')) return;
      await store.save(EntityType.snippetRevision, {
        'snippetId': previous['snippetId'],
        'snippetFileId': saved['id'],
        'fileName': previous.str('fileName'),
        'content': before,
        'capturedAtUtc': AppTime.isoUtc(AppTime.nowUtc()),
      });
    default:
      break;
  }
}

/// Next occurrence (local wall clock) for the supported RRULE subset: FREQ, INTERVAL, BYDAY, UNTIL.
/// Same results as RecurrenceRules.NextUtc on the server.
DateTime? nextOccurrence(String rule, DateTime local) {
  // Plain calendar arithmetic: adding a day must keep the time of day, also when the clocks change.
  final from = DateTime.utc(local.year, local.month, local.day, local.hour, local.minute, local.second);
  final parts = <String, String>{
    for (final p in rule.split(';'))
      if (p.contains('=')) p.split('=')[0]: p.split('=')[1],
  };
  final interval = int.tryParse(parts['INTERVAL'] ?? '1') ?? 1;
  const days = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];
  DateTime next;
  switch (parts['FREQ']) {
    case 'DAILY':
      next = from.add(Duration(days: interval));
    case 'WEEKLY':
      final byDay = (parts['BYDAY'] ?? '').split(',').map(days.indexOf).where((i) => i >= 0).toSet();
      if (byDay.isEmpty) {
        next = from.add(Duration(days: 7 * interval));
      } else {
        next = from.add(const Duration(days: 1));
        while (!byDay.contains(next.weekday - 1)) {
          next = next.add(const Duration(days: 1));
        }
      }
    case 'MONTHLY' || 'YEARLY':
      final m = DateTime.utc(from.year, from.month + interval * (parts['FREQ'] == 'YEARLY' ? 12 : 1));
      final last = DateTime.utc(m.year, m.month + 1, 0).day;
      next = DateTime.utc(m.year, m.month, from.day > last ? last : from.day, from.hour, from.minute, from.second);
    default:
      return null;
  }
  final until = parts['UNTIL'];
  if (until != null && until.length >= 8) {
    final limit = DateTime.tryParse('${until.substring(0, 8)}T00Z');
    if (limit != null && next.isAfter(limit.add(const Duration(days: 1)))) return null;
  }
  return next;
}
