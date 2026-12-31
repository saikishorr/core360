import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/api_workspace.dart';
import '../../core/domain/billing.dart';
import '../../core/domain/calculators.dart';
import '../../core/domain/db_docs.dart';
import '../../core/domain/infra.dart';
import '../../core/domain/invest.dart';
import '../../core/domain/monitoring.dart';
import '../../core/domain/devdesk.dart';
import '../../core/domain/release.dart';
import '../../core/domain/snippets.dart';
import '../../core/domain/time_tracking.dart';
import '../../core/domain/safe_to_spend.dart';
import '../../core/entities/entity_types.dart';
import '../../core/forms/form_engine.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../fitness/fitness_forms.dart';
import 'personal_forms.dart';

// Enum values match the server's camelCase JSON enum names.
const priorities = ['none', 'low', 'medium', 'high', 'urgent'];
const taskStatuses = ['todo', 'inProgress', 'blocked', 'done', 'archived'];
const recurrencePresets = {'FREQ=DAILY': 'Every day', 'FREQ=WEEKLY': 'Every week', 'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR': 'Every weekday', 'FREQ=MONTHLY': 'Every month', 'FREQ=YEARLY': 'Every year'};
const applicationStages = ['saved', 'applied', 'shortlisted', 'interviewScheduled', 'interviewCompleted', 'offerReceived', 'accepted', 'rejected', 'withdrawn'];

bool _hasProject(Json d) => d['projectId'] != null;

String _invoiceLabel(Json r) => r.str('number');

/// Same check as the server's DbChecks: no "user:pass@" or "password=" in documentation fields.
bool hasCredentials(String? v) => v != null && (RegExp(r'[^\s/@:]+:[^\s/@]+@').hasMatch(v) || RegExp(r'\b(password|pwd|passwd)\s*=', caseSensitive: false).hasMatch(v));

/// Auth values must be `{{variable}}` references (same rule as the server); secret values stay in secure storage.
Map<String, String> _authRefError(Json d) {
  final v = d.strOrNull('authValue');
  final type = d['authType'] as String?;
  if (v == null || type == null || type == 'none' || RegExp(r'^\s*\{\{\s*[A-Za-z0-9_.-]+\s*\}\}\s*$').hasMatch(v)) return const {};
  return {'authValue': 'Use a variable such as {{token}} – set its value as a secret in the environment'};
}

const _commitmentRef = RefSpec('commitmentId', 'Counts towards commitment (optional)', EntityType.commitment);

Json _planningDefaults() => {'sleepTargetMinutes': 480, 'calorieSurplusKcal': 400, 'proteinPerKg': 1.8, 'fatPercent': 25, 'gainRateMinGramsPerWeek': 250, 'gainRateMaxGramsPerWeek': 500};

String _today() => AppTime.isoDate(AppTime.today());

/// Same rules as the server's PriceAlertValidator.
Map<String, String> priceAlertErrors(Json d) {
  int? p(String k) => InvestMath.parseScaled(d.strOrNull(k));
  return switch (d.str('kind')) {
    'atOrAbove' || 'atOrBelow' => (p('_price') ?? 0) <= 0 ? {'_price': 'Enter the alert price'} : const {},
    'entersRange' => (p('_low') ?? 0) <= 0 || (p('_high') ?? 0) <= 0
        ? {'_low': 'Enter both ends of the range'}
        : p('_low')! > p('_high')!
            ? {'_high': 'Must not be below the lower end'}
            : const {},
    'movesBy' => switch (InvestMath.parseScaled(d.strOrNull('_move'), decimals: 2)) {
        final v? when v >= 10 && v <= 10000 => const {},
        _ => {'_move': 'Enter 0.1–100'},
      },
    _ => const {},
  };
}

/// Same rules as the server's InvestmentTransactionValidator, except over-selling (it needs the other trades: the server rejects it
/// and the holding shows a warning).
Map<String, String> investmentTxErrors(Json d) {
  final type = d.str('txType', 'buy');
  final qty = InvestMath.parseScaled(d.strOrNull('_qty'));
  final priceText = d.strOrNull('_price')?.trim() ?? '';
  final price = priceText.isEmpty ? null : InvestMath.parseScaled(priceText);
  var amount = d.intOrNull('amountMinor') ?? 0;
  final charges = d.integer('chargesMinor');
  final e = <String, String>{};
  if (type == 'buy' || type == 'sell') {
    if (qty == null || qty <= 0) e['_qty'] = 'Enter a positive quantity (up to 4 decimals)';
    if (priceText.isNotEmpty && (price == null || price <= 0)) e['_price'] = 'Enter a price, e.g. 1234.50';
    if (amount == 0 && qty != null && price != null) amount = InvestMath.tradeValueMinor(qty, price);
    if (amount <= 0) e['amountMinor'] = 'Enter the amount or a price';
    if (qty != null && price != null && amount > 0 && (InvestMath.tradeValueMinor(qty, price) - amount).abs() > (amount ~/ 200 > 100 ? amount ~/ 200 : 100)) {
      e['_price'] = 'Quantity × price does not match the amount';
    }
    if (type == 'sell' && charges > amount) e['chargesMinor'] = 'Charges cannot exceed the sale value';
  } else if (type == 'dividend') {
    if (amount <= 0) e['amountMinor'] = 'Enter the dividend amount';
    if (charges > amount) e['chargesMinor'] = 'Tax deducted cannot exceed the dividend';
  } else {
    final n = d.intOrNull('ratioNew'), o = d.intOrNull('ratioOld');
    if (n == null || o == null || n < 1 || o < 1 || n > 1000 || o > 1000) {
      e['ratioNew'] = 'Enter both ratio parts (1–1000)';
    } else if (type == 'split' && n == o) {
      e['ratioNew'] = 'A 1:1 split changes nothing';
    }
  }
  if (charges < 0) e['chargesMinor'] = 'Charges cannot be negative';
  final date = d.date('tradeDate');
  if (date != null && date.isAfter(AppTime.today().add(const Duration(days: 1)))) e['tradeDate'] = 'The date cannot be in the future';
  return e;
}


String _nowUtc() => AppTime.isoUtc(AppTime.nowUtc());

/// Converts a percentage helper field into integer basis points (7.25% -> 725) without float drift.
Json _pctToBps(Json d, String pctKey, String bpsKey) {
  final pct = d.remove(pctKey);
  if (pct is num) d[bpsKey] = (pct * 100).round();
  return d;
}

Json _bpsToPct(Json d, String bpsKey, String pctKey) {
  final bps = d[bpsKey];
  if (bps is num) d[pctKey] = bps / 100;
  return d;
}

String _hm(DateTime utc) {
  final l = AppTime.local(utc);
  return AppTime.isoTime(l.hour, l.minute);
}

/// Editor definitions for every user-editable entity.
final Map<EntityType, FormDefinition> entityForms = {
  // ------------------------------------------------------------------ LifeOS
  EntityType.commitment: FormDefinition(
    title: 'commitment',
    defaults: () => {'kind': 'learning', 'weeklyMinutes': 300, 'isActive': true, 'sortOrder': 0},
    prepare: (d) {
      d['_hours'] = d.integer('weeklyMinutes') / 60;
      return d;
    },
    beforeSave: (d) {
      final h = d.remove('_hours');
      if (h is num) d['weeklyMinutes'] = (h * 60).round();
      return d;
    },
    validate: (d) => (d['_hours'] is num && ((d['_hours'] as num) < 0 || (d['_hours'] as num) > 168)) ? {'_hours': 'Between 0 and 168 hours'} : {},
    fields: [
      const TextSpec('name', 'Name', required: true, maxLength: 200, hint: 'e.g. Bank exam prep, Job search, Gym'),
      const EnumSpec('kind', 'Kind', ['examPrep', 'jobPrep', 'fitness', 'project', 'learning', 'other'],
          labels: {'examPrep': 'Exam prep', 'jobPrep': 'Job prep', 'fitness': 'Fitness', 'project': 'Project', 'learning': 'Learning', 'other': 'Other'}),
      const DecimalSpec('_hours', 'Hours per week', suffix: 'h', required: true),
      const RefSpec('roadmapId', 'Counts study on roadmap (optional)', EntityType.learningRoadmap),
      const RefSpec('skillId', 'Counts study on skill (optional)', EntityType.skill),
      const RefSpec('projectId', 'Counts done tasks of project (optional)', EntityType.project),
      const RefSpec('goalId', 'Goal (optional)', EntityType.goal),
      const IntSpec('sortOrder', 'Order', min: 0, max: 1000),
      const BoolSpec('isActive', 'Active'),
      const TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.planningProfile: FormDefinition(
    title: 'planning settings',
    defaults: _planningDefaults,
    fields: [
      IntSpec('sleepTargetMinutes', 'Sleep target per day', min: 180, max: 960, suffix: 'min', required: true,
          helper: 'Used for sleep debt, the energy forecast and weekly capacity (480 = 8 h)'),
      IntSpec('commuteMinutes', 'Commute per shift day (round trip)', min: 0, max: 600, suffix: 'min', helper: 'Used by the weekly capacity planner'),
      IntSpec('paydayDayOfMonth', 'Payday (day of the month)', min: 1, max: 31, helper: 'Turns on safe-to-spend. 31 = last day of every month'),
      ...dietProfileFields,
      TextSpec('notes', 'Notes', lines: 2),
    ],
    validate: dietProfileErrors,
  ),
  EntityType.taskItem: FormDefinition(
    title: 'task',
    defaults: () => {'status': 'todo', 'priority': 'medium', 'kind': 'task', 'sortOrder': 0},
    fields: [
      const TextSpec('title', 'Title', required: true, maxLength: 200),
      const TextSpec('description', 'Description', lines: 4),
      const EnumSpec('priority', 'Priority', priorities),
      const EnumSpec('status', 'Status', taskStatuses),
      const DateTimeSpec('dueAtUtc', 'Due'),
      const DateTimeSpec('reminderAtUtc', 'Remind me at'),
      const IntSpec('estimatedMinutes', 'Estimate', min: 0, max: 100000, suffix: 'min'),
      const EnumSpec('recurrenceRule', 'Repeat', ['FREQ=DAILY', 'FREQ=WEEKLY', 'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR', 'FREQ=MONTHLY', 'FREQ=YEARLY'], required: false, labels: recurrencePresets),
      const TextSpec('category', 'Category', hint: 'e.g. Home, Office, Health'),
      const TextSpec('tags', 'Tags', hint: 'comma separated'),
      const EnumSpec('kind', 'Type', ['task', 'feature', 'bug', 'chore', 'study', 'interviewPrep', 'epic', 'userStory', 'improvement', 'techDebt'],
          labels: {'interviewPrep': 'Interview prep', 'userStory': 'User story', 'techDebt': 'Technical debt'}),
      RefSpec('parentTaskId', 'Parent task (makes this a subtask)', EntityType.taskItem, filter: (r, _) => TaskCalc.isOpen(r)),
      const RefSpec('goalId', 'Goal', EntityType.goal),
      const RefSpec('projectId', 'Project', EntityType.project),
      const EnumSpec('devStage', 'Workflow stage', devStages, required: false, labels: devStageLabels, visibleWhen: _hasProject, helper: 'Backlog → Planned → In progress → Code review → Testing → Completed'),
      const TextSpec('acceptanceCriteria', 'Acceptance criteria', lines: 4, maxLength: 20000, visibleWhen: _hasProject),
      const IntSpec('actualMinutes', 'Actual time', min: 0, max: 1000000, suffix: 'min', visibleWhen: _hasProject),
      RefSpec('releaseId', 'Ships in release', EntityType.projectRelease, visibleWhen: _hasProject, filter: (r, form) => r['projectId'] == form['projectId'], display: (r) => r.str('versionName')),
      _commitmentRef,
    ],
  ),
  EntityType.calendarEvent: FormDefinition(
    title: 'event',
    defaults: () {
      final start = AppTime.nowUtc().add(const Duration(hours: 1));
      return {'eventType': 'personal', 'startUtc': AppTime.isoUtc(start), 'endUtc': AppTime.isoUtc(start.add(const Duration(hours: 1))), 'reminderMinutesBefore': 15};
    },
    validate: (d) {
      final s = d.utc('startUtc');
      final e = d.utc('endUtc');
      return s != null && e != null && e.isBefore(s) ? {'endUtc': 'End must be after start'} : {};
    },
    // A generated routine block that the user edits or deletes is never regenerated over.
    beforeSave: (d) => d['routineItemId'] == null && d['linkedEntityType'] != 'WorkShift' && d['description'] != 'ShiftSync plan' ? d : (d..['isUserEdited'] = true),
    beforeDelete: (d) => d['routineItemId'] == null && d['linkedEntityType'] != 'WorkShift' && d['description'] != 'ShiftSync plan' ? null : {...d, 'isUserEdited': true},
    fields: const [
      TextSpec('title', 'Title', required: true, maxLength: 200),
      EnumSpec('eventType', 'Type', ['personal', 'appointment', 'meeting', 'interview', 'financialDeadline', 'timeBlock', 'study', 'holiday', 'other']),
      DateTimeSpec('startUtc', 'Starts', required: true),
      DateTimeSpec('endUtc', 'Ends', required: true),
      BoolSpec('allDay', 'All day'),
      TextSpec('location', 'Location'),
      IntSpec('reminderMinutesBefore', 'Reminder', min: 0, max: 40320, suffix: 'min before'),
      EnumSpec('recurrenceRule', 'Repeat', ['FREQ=DAILY', 'FREQ=WEEKLY', 'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR', 'FREQ=MONTHLY', 'FREQ=YEARLY'], required: false, labels: recurrencePresets),
      TextSpec('description', 'Notes', lines: 3),
    ],
  ),
  EntityType.reminder: FormDefinition(
    title: 'reminder',
    defaults: () => {'category': 'general', 'remindAtUtc': AppTime.isoUtc(AppTime.nowUtc().add(const Duration(hours: 1))), 'isCompleted': false},
    fields: const [
      TextSpec('title', 'Remind me to', required: true, maxLength: 200),
      DateTimeSpec('remindAtUtc', 'When', required: true),
      EnumSpec('category', 'Category', ['general', 'taskDeadline', 'meeting', 'shift', 'billPayment', 'budget', 'emi', 'subscription', 'jobFollowUp', 'interview', 'study', 'goalDeadline', 'habit', 'certification']),
      EnumSpec('recurrenceRule', 'Repeat', ['FREQ=DAILY', 'FREQ=WEEKLY', 'FREQ=MONTHLY', 'FREQ=YEARLY'], required: false, labels: recurrencePresets),
      TextSpec('notes', 'Notes', lines: 3),
    ],
  ),
  EntityType.shiftTemplate: FormDefinition(
    title: 'shift template',
    defaults: () => {'shiftType': 'regular', 'startTime': '09:00:00', 'endTime': '18:00:00', 'breakMinutes': 60, 'colorHex': '#2563EB', 'preparationMinutes': 45, 'travelMinutes': 60, 'cabReminderMinutes': 30},
    fields: const [
      TextSpec('name', 'Name', required: true, hint: 'e.g. General, Night, Afternoon'),
      EnumSpec('shiftType', 'Type', ['regular', 'morning', 'afternoon', 'evening', 'night', 'rotational', 'flexible', 'custom', 'split']),
      TimeSpec('cabPickupTime', 'Default cab pickup (optional)'),
      TimeSpec('cabReturnTime', 'Default arrival home (optional)'),
      IntSpec('preparationMinutes', 'Preparation', min: 0, max: 480, suffix: 'min'),
      IntSpec('travelMinutes', 'Travel each way', min: 0, max: 480, suffix: 'min'),
      IntSpec('cabReminderMinutes', 'Cab reminder lead', min: 0, max: 1440, suffix: 'min'),
      TimeSpec('startTime', 'Start time', required: true),
      TimeSpec('endTime', 'End time', required: true, helper: 'An end time earlier than the start means the shift ends the next day'),
      IntSpec('breakMinutes', 'Break', min: 0, max: 600, suffix: 'min'),
    ],
  ),
  EntityType.routineTemplate: FormDefinition(
    title: 'routine',
    defaults: () => {'appliesTo': 'shiftDay', 'isActive': true, 'minSleepMinutes': 420, 'recoveryBufferMinutes': 120},
    validate: (d) => d['appliesTo'] == 'offDay' && d['shiftTemplateId'] != null ? {'shiftTemplateId': 'Off-day routines are not tied to a shift template'} : {},
    fields: [
      const TextSpec('name', 'Name', required: true, hint: 'e.g. Night shift routine, Off day'),
      const EnumSpec('appliesTo', 'Used on', ['shiftDay', 'offDay'], labels: {'shiftDay': 'Shift days', 'offDay': 'Off days'}),
      RefSpec('shiftTemplateId', 'Only for shifts from template (optional)', EntityType.shiftTemplate, visibleWhen: (d) => d['appliesTo'] != 'offDay'),
      const IntSpec('minSleepMinutes', 'Minimum sleep between shifts', min: 60, max: 960, suffix: 'min', helper: 'You get a warning when two shifts leave less time than this'),
      const IntSpec('recoveryBufferMinutes', 'Time between shifts not available for sleep', min: 0, max: 480, suffix: 'min', helper: 'Commute, meals and winding down'),
      const BoolSpec('isActive', 'Active'),
      const TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.routineItem: FormDefinition(
    title: 'routine item',
    defaults: () => {'kind': 'custom', 'anchor': 'shiftEnd', 'offsetMinutes': 0, 'durationMinutes': 30, 'isActive': true, 'sortOrder': 0},
    prepare: (d) {
      if (d['anchor'] == 'dayStart') {
        final m = d.integer('offsetMinutes');
        d['_time'] = AppTime.isoTime((m ~/ 60) % 24, m % 60);
      }
      return d;
    },
    beforeSave: (d) {
      final t = d.remove('_time') as String?;
      if (d['anchor'] == 'dayStart' && t != null) {
        final p = t.split(':');
        d['offsetMinutes'] = int.parse(p[0]) * 60 + int.parse(p[1]);
      }
      return d;
    },
    fields: [
      const TextSpec('title', 'Title', required: true, maxLength: 200, hint: 'e.g. Sleep, Dinner, DSA practice'),
      const RefSpec('routineTemplateId', 'Routine', EntityType.routineTemplate, required: true),
      const EnumSpec('kind', 'Kind', ['sleep', 'meal', 'study', 'workout', 'custom']),
      const EnumSpec('anchor', 'Starts relative to', ['shiftStart', 'shiftEnd', 'dayStart'],
          labels: {'shiftStart': 'Shift start', 'shiftEnd': 'Shift end', 'dayStart': 'Time of day (off days)'}),
      IntSpec('offsetMinutes', 'Offset', min: -1440, max: 1440, suffix: 'min', helper: 'Negative = before the anchor, e.g. -90 for 90 minutes before the shift', visibleWhen: (d) => d['anchor'] != 'dayStart'),
      TimeSpec('_time', 'Starts at', visibleWhen: (d) => d['anchor'] == 'dayStart'),
      const IntSpec('durationMinutes', 'Duration', min: 5, max: 960, suffix: 'min', required: true),
      const IntSpec('reminderMinutesBefore', 'Reminder (optional)', min: 0, max: 1440, suffix: 'min before'),
      const IntSpec('sortOrder', 'Order', min: 0, max: 1000),
      const BoolSpec('isActive', 'Active'),
      _commitmentRef,
    ],
  ),
  EntityType.workShift: FormDefinition(
    title: 'shift',
    defaults: () => {'shiftDate': _today(), 'shiftType': 'regular', 'status': 'scheduled', '_start': '09:00:00', '_end': '18:00:00', 'breakMinutes': 60, 'overtimeMinutes': 0, 'preparationMinutes': 45, 'travelMinutes': 60, 'cabReminderMinutes': 30, 'cabReminderEnabled': true, 'cabCancelled': false, 'cabQuietHoursException': false},
    prepare: (d) {
      final s = d.utc('startUtc');
      final e = d.utc('endUtc');
      if (s != null) d['_start'] = _hm(s);
      if (e != null) d['_end'] = _hm(e);
      return d;
    },
    validate: (d) => d['_start'] == d['_end'] ? {'_end': 'Start and end cannot be the same'} : {},
    beforeSave: (d) {
      final (start, end) = ShiftCalc.interval(d.date('shiftDate')!, d['_start'] as String, d['_end'] as String);
      d
        ..['startUtc'] = AppTime.isoUtc(start)
        ..['endUtc'] = AppTime.isoUtc(end)
        ..remove('_start')
        ..remove('_end');
      return d;
    },
    fields: const [
      DateSpec('shiftDate', 'Shift starts on', required: true),
      DateTimeSpec('cabPickupUtc', 'Scheduled cab pickup', helper: 'Manual schedule, not live vehicle location'),
      DateTimeSpec('cabReturnUtc', 'Scheduled arrival home'),
      IntSpec('preparationMinutes', 'Preparation before pickup', min: 0, max: 480, suffix: 'min'),
      IntSpec('travelMinutes', 'Travel each way', min: 0, max: 480, suffix: 'min'),
      BoolSpec('cabCancelled', 'Cab cancelled'),
      BoolSpec('cabReminderEnabled', 'Cab reminder enabled'),
      IntSpec('cabReminderMinutes', 'Cab reminder lead', min: 0, max: 1440, suffix: 'min', helper: '30 by default; also supports 90, 60, 15 or 5'),
      BoolSpec('cabQuietHoursException', 'Allow essential cab reminder during quiet hours'),
      RefSpec('shiftTemplateId', 'Template', EntityType.shiftTemplate),
      TimeSpec('_start', 'Start time', required: true),
      TimeSpec('_end', 'End time', required: true, helper: 'Overnight shifts end on the next day automatically'),
      EnumSpec('shiftType', 'Type', ['regular', 'morning', 'afternoon', 'evening', 'night', 'rotational', 'flexible', 'custom', 'split']),
      EnumSpec('status', 'Status', ['scheduled', 'worked', 'leave', 'holiday', 'off', 'cancelled']),
      IntSpec('breakMinutes', 'Break', min: 0, max: 600, suffix: 'min'),
      IntSpec('overtimeMinutes', 'Overtime', min: 0, max: 960, suffix: 'min'),
      TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.leaveRecord: FormDefinition(
    title: 'leave',
    defaults: () => {'startDate': _today(), 'endDate': _today(), 'leaveType': 'casual', 'status': 'planned'},
    validate: (d) => d.date('endDate')!.isBefore(d.date('startDate')!) ? {'endDate': 'End must be on or after start'} : {},
    fields: const [
      DateSpec('startDate', 'From', required: true),
      DateSpec('endDate', 'To', required: true),
      EnumSpec('leaveType', 'Type', ['casual', 'sick', 'earned', 'compOff', 'unpaid', 'other']),
      EnumSpec('status', 'Status', ['planned', 'applied', 'approved', 'rejected', 'taken', 'cancelled']),
      BoolSpec('halfDay', 'Half day'),
      TextSpec('reason', 'Reason'),
    ],
  ),
  EntityType.holiday: FormDefinition(
    title: 'holiday',
    defaults: () => {'date': _today()},
    fields: const [TextSpec('name', 'Name', required: true), DateSpec('date', 'Date', required: true), BoolSpec('isOptional', 'Optional holiday')],
  ),
  EntityType.habit: FormDefinition(
    title: 'habit',
    defaults: () => {'frequency': 'daily', 'targetCount': 1, 'daysOfWeekMask': 0, 'startDate': _today(), 'isArchived': false, 'autoCompleteMinMinutes': 10},
    prepare: (d) => d
      ..['autoCompleteMinMinutes'] ??= 10
      ..['autoWorkout'] = d['autoCompleteSource'] == 'workout',
    beforeSave: (d) {
      d['autoCompleteSource'] = d.remove('autoWorkout') == true ? 'workout' : null;
      return d;
    },
    fields: const [
      BoolSpec('autoWorkout', 'Complete automatically when I finish a workout'),
      IntSpec('autoCompleteMinMinutes', 'Minimum workout minutes', min: 1, max: 360),
      TextSpec('name', 'Habit', required: true, hint: 'e.g. Drink 8 glasses of water'),
      EnumSpec('frequency', 'Frequency', ['daily', 'weekly', 'monthly']),
      IntSpec('targetCount', 'Times per period', min: 1, max: 100),
      TimeSpec('reminderTime', 'Daily reminder'),
      DateSpec('startDate', 'Start date', required: true),
      TextSpec('description', 'Why this habit matters', lines: 2),
      BoolSpec('isArchived', 'Archived'),
    ],
  ),
  EntityType.healthRecord: FormDefinition(
    title: 'health entry',
    defaults: () => {'date': _today(), 'metric': 'water', 'unit': 'ml', 'source': 'manual'},
    beforeSave: (d) => d
      ..['unit'] = switch (d['metric']) {
        'sleep' || 'workout' => 'min',
        'water' => 'ml',
        'weight' => 'kg',
        'steps' => 'steps',
        'meal' => 'kcal',
        _ => 'score',
      },
    fields: const [
      DateSpec('date', 'Date', required: true),
      EnumSpec('metric', 'Metric', ['sleep', 'water', 'weight', 'workout', 'meal', 'steps', 'mood']),
      DecimalSpec('value', 'Value', required: true, helper: 'Sleep/workout: minutes · Water: ml · Weight: kg · Meal: kcal · Mood: 1-5'),
      TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.goal: FormDefinition(
    title: 'goal',
    defaults: () => {'horizon': 'shortTerm', 'area': 'life', 'status': 'notStarted'},
    validate: (d) => d['targetMetric'] != null && ((d['targetValue'] as num?) ?? 0) <= 0 ? {'targetValue': 'Enter the target value'} : {},
    fields: [
      TextSpec('title', 'Goal', required: true, maxLength: 200),
      TextSpec('description', 'Description', lines: 3),
      EnumSpec('area', 'Area', ['life', 'finance', 'career', 'health', 'learning']),
      EnumSpec('horizon', 'Horizon', ['shortTerm', 'longTerm']),
      EnumSpec('status', 'Status', ['notStarted', 'inProgress', 'onHold', 'completed', 'abandoned']),
      DateSpec('targetDate', 'Target date'),
      MoneySpec('targetAmountMinor', 'Target amount (optional, e.g. expected CTC)'),
      EnumSpec('targetMetric', 'Health target (optional)', ['weight'], required: false, labels: {'weight': 'Body weight'}),
      DecimalSpec('targetValue', 'Target value', suffix: 'kg', visibleWhen: (d) => d['targetMetric'] != null),
    ],
  ),
  EntityType.goalMilestone: const FormDefinition(
    title: 'milestone',
    fields: [TextSpec('title', 'Milestone', required: true), RefSpec('goalId', 'Goal', EntityType.goal, required: true), DateSpec('dueDate', 'Due'), BoolSpec('isCompleted', 'Completed')],
  ),
  EntityType.note: FormDefinition(
    title: 'note',
    defaults: () => {'kind': 'note', 'entryDate': _today(), 'isFavorite': false, 'content': ''},
    validate: (d) => (d.str('title').trim().isEmpty && d.str('content').trim().isEmpty)
        ? {'content': 'Write something first'}
        : d['kind'] == 'knowledge' && d.str('title').trim().isEmpty
            ? {'title': 'Knowledge entries need a title so they can be linked'}
            : {},
    fields: [
      const EnumSpec('kind', 'Type', ['note', 'journal', 'knowledge'], labels: {'knowledge': 'Knowledge base'}),
      EnumSpec('knowledgeType', 'Knowledge type', knowledgeTypes, required: false, labels: knowledgeTypeLabels, visibleWhen: (d) => d['kind'] == 'knowledge'),
      const TextSpec('title', 'Title', maxLength: 200),
      const TextSpec('content', 'Content', lines: 12, maxLength: 200000, markdown: true, helper: 'Markdown. Link to other notes with [[Note title]]'),
      RefSpec('projectId', 'Project', EntityType.project, visibleWhen: (d) => d['kind'] == 'knowledge'),
      TextSpec('sourceUrl', 'Source link', keyboard: TextInputType.url, maxLength: 2000, visibleWhen: (d) => d['kind'] == 'knowledge'),
      const DateSpec('entryDate', 'Date', required: true),
      SliderSpec('mood', 'Mood (1-5)', min: 1, max: 5, visibleWhen: (d) => d['kind'] == 'journal'),
      const TextSpec('category', 'Category'),
      const TextSpec('tags', 'Tags', hint: 'comma separated'),
      const BoolSpec('isFavorite', 'Favourite'),
    ],
  ),

  EntityType.document: const FormDefinition(
    title: 'document',
    fields: [
      TextSpec('title', 'Title', required: true),
      EnumSpec('category', 'Category', ['resume', 'coverLetter', 'offerLetter', 'experienceLetter', 'certificate', 'receipt', 'payslip', 'identity', 'attachment', 'other']),
      TextSpec('versionLabel', 'Version label', hint: 'v2, March 2026…'),
      TextSpec('tags', 'Tags', hint: 'comma separated'),
      TextSpec('notes', 'Notes', lines: 3),
    ],
  ),

  // ------------------------------------------------------------------ FinTrack
  EntityType.financialAccount: FormDefinition(
    title: 'account',
    defaults: () => {'accountType': 'bank', 'currency': 'INR', 'openingBalanceMinor': 0, 'openingDate': _today(), 'includeInNetWorth': true, 'isArchived': false, 'sortOrder': 10},
    validate: (d) {
      final l4 = d.strOrNull('accountNumberLast4');
      return l4 != null && !RegExp(r'^\d{4}$').hasMatch(l4) ? {'accountNumberLast4': 'Enter exactly 4 digits'} : {};
    },
    fields: [
      const TextSpec('name', 'Account name', required: true, hint: 'e.g. HDFC Savings'),
      const EnumSpec('accountType', 'Type', ['cash', 'bank', 'creditCard', 'digitalWallet', 'investment', 'loan', 'custom']),
      const MoneySpec('openingBalanceMinor', 'Opening balance', allowNegative: true, allowZero: true, helper: 'For credit cards enter the amount owed as a negative number'),
      const DateSpec('openingDate', 'Opening date', required: true),
      const TextSpec('institution', 'Bank / provider'),
      const TextSpec('accountNumberLast4', 'Last 4 digits', keyboard: TextInputType.number, maxLength: 4, helper: 'Never store full account numbers'),
      MoneySpec('creditLimitMinor', 'Credit limit', visibleWhen: (d) => d['accountType'] == 'creditCard'),
      const BoolSpec('includeInNetWorth', 'Include in net worth'),
      const BoolSpec('isArchived', 'Archived'),
    ],
  ),
  EntityType.financialCategory: FormDefinition(
    title: 'category',
    defaults: () => {'kind': 'expense'},
    fields: [
      const TextSpec('name', 'Name', required: true),
      const EnumSpec('kind', 'Kind', ['expense', 'income']),
      RefSpec('parentCategoryId', 'Parent category', EntityType.financialCategory, filter: (r, f) => r['kind'] == f['kind'] && r['parentCategoryId'] == null),
    ],
  ),
  EntityType.transaction: FormDefinition(
    title: 'transaction',
    defaults: () => {'transactionType': 'expense', 'status': 'cleared', 'currency': 'INR', 'occurredAtUtc': _nowUtc()},
    validate: (d) {
      final e = <String, String>{};
      final type = d['transactionType'];
      final amount = d.intOrNull('amountMinor');
      if (amount == null || (type != 'adjustment' && amount <= 0)) e['amountMinor'] = 'Enter an amount greater than zero';
      if (type == 'transfer') {
        if (d['toAccountId'] == null) e['toAccountId'] = 'Choose the destination account';
        if (d['toAccountId'] != null && d['toAccountId'] == d['accountId']) e['toAccountId'] = 'Choose a different account';
      }
      return e;
    },
    beforeSave: (d) {
      final type = d['transactionType'];
      if (type == 'transfer' || type == 'adjustment') d['categoryId'] = null;
      if (type != 'transfer') d['toAccountId'] = null;
      return d;
    },
    fields: [
      const EnumSpec('transactionType', 'Type', ['expense', 'income', 'transfer', 'adjustment'], labels: {'adjustment': 'Balance adjustment'}),
      const MoneySpec('amountMinor', 'Amount', required: true, allowNegative: true),
      RefSpec('accountId', 'Account', EntityType.financialAccount, required: true, filter: (r, _) => r['isArchived'] != true),
      RefSpec('toAccountId', 'To account', EntityType.financialAccount, visibleWhen: (d) => d['transactionType'] == 'transfer', filter: (r, f) => r['id'] != f['accountId'] && r['isArchived'] != true),
      RefSpec('categoryId', 'Category', EntityType.financialCategory,
          visibleWhen: (d) => d['transactionType'] == 'income' || d['transactionType'] == 'expense',
          filter: (r, f) => r['kind'] == (f['transactionType'] == 'income' ? 'income' : 'expense') && r['isArchived'] != true),
      const DateTimeSpec('occurredAtUtc', 'Date & time', required: true),
      const TextSpec('merchant', 'Merchant / payee'),
      const EnumSpec('paymentMethod', 'Payment method', ['upi', 'cash', 'debitCard', 'creditCard', 'netBanking', 'wallet', 'autoDebit', 'cheque', 'other'], required: false, labels: {'upi': 'UPI'}),
      const EnumSpec('status', 'Status', ['cleared', 'pending', 'expected'], helper: 'Expected payments do not affect balances until cleared'),
      const TextSpec('notes', 'Notes', lines: 2),
      const TextSpec('tags', 'Tags', hint: 'comma separated'),
      RefSpec('projectId', 'DevDesk project (profitability)', EntityType.project, visibleWhen: (d) => d['transactionType'] != 'transfer'),
    ],
  ),
  EntityType.recurringTransaction: FormDefinition(
    title: 'recurring transaction',
    defaults: () => {'transactionType': 'expense', 'currency': 'INR', 'frequency': 'monthly', 'interval': 1, 'startDate': _today(), 'nextDueDate': _today(), 'autoPost': false, 'isActive': true},
    fields: [
      const TextSpec('name', 'Name', required: true, hint: 'e.g. Salary, Rent'),
      const EnumSpec('transactionType', 'Type', ['expense', 'income', 'transfer']),
      const MoneySpec('amountMinor', 'Amount', required: true),
      const RefSpec('accountId', 'Account', EntityType.financialAccount, required: true),
      RefSpec('toAccountId', 'To account', EntityType.financialAccount, visibleWhen: (d) => d['transactionType'] == 'transfer'),
      RefSpec('categoryId', 'Category', EntityType.financialCategory,
          visibleWhen: (d) => d['transactionType'] != 'transfer', filter: (r, f) => r['kind'] == (f['transactionType'] == 'income' ? 'income' : 'expense')),
      const EnumSpec('frequency', 'Repeats', ['daily', 'weekly', 'monthly', 'quarterly', 'yearly']),
      const IntSpec('interval', 'Every', min: 1, max: 365, suffix: 'period(s)'),
      const DateSpec('startDate', 'Start', required: true),
      const DateSpec('nextDueDate', 'Next due', required: true),
      const DateSpec('endDate', 'Ends'),
      const BoolSpec('autoPost', 'Record automatically when due'),
      const BoolSpec('isActive', 'Active'),
    ],
  ),
  EntityType.budget: FormDefinition(
    title: 'budget',
    defaults: () => {'alertThresholdPercent': 80, 'isActive': true},
    fields: [
      const TextSpec('name', 'Name', required: true, hint: 'e.g. Monthly food'),
      RefSpec('categoryId', 'Category (empty = all spending)', EntityType.financialCategory, filter: (r, _) => r['kind'] == 'expense'),
      const MoneySpec('limitMinor', 'Monthly limit', required: true),
      const SliderSpec('alertThresholdPercent', 'Alert at % used', min: 50, max: 100),
      const DateSpec('month', 'Only for month (empty = every month)', helper: 'Pick any day; the first day of that month is used'),
      const BoolSpec('isActive', 'Active'),
    ],
    beforeSave: _firstOfMonth,
  ),
  EntityType.savingsGoal: FormDefinition(
    title: 'savings goal',
    defaults: () => {'status': 'active'},
    fields: const [
      TextSpec('name', 'Goal', required: true, hint: 'e.g. Emergency fund'),
      MoneySpec('targetAmountMinor', 'Target amount', required: true),
      DateSpec('targetDate', 'Target date'),
      RefSpec('linkedAccountId', 'Saved in account', EntityType.financialAccount),
      EnumSpec('status', 'Status', ['active', 'achieved', 'paused', 'cancelled']),
      TextSpec('description', 'Notes', lines: 2),
    ],
  ),
  EntityType.savingsContribution: FormDefinition(
    title: 'contribution',
    defaults: () => {'date': _today()},
    fields: const [
      RefSpec('savingsGoalId', 'Goal', EntityType.savingsGoal, required: true),
      MoneySpec('amountMinor', 'Amount (negative = withdrawal)', required: true, allowNegative: true),
      DateSpec('date', 'Date', required: true),
      TextSpec('notes', 'Notes'),
    ],
  ),
  EntityType.investment: FormDefinition(
    title: 'investment',
    defaults: () => {'investmentType': 'mutualFund', 'startDate': _today(), 'investedAmountMinor': 0, 'currentValueMinor': 0, 'isClosed': false},
    prepare: (d) => _bpsToPct(d, 'interestRateBps', '_rate'),
    beforeSave: (d) => _pctToBps(d, '_rate', 'interestRateBps'),
    fields: [
      const TextSpec('name', 'Name', required: true),
      const EnumSpec('investmentType', 'Type', ['mutualFund', 'sip', 'stock', 'fixedDeposit', 'recurringDeposit', 'gold', 'ppf', 'nps', 'bond', 'realEstate', 'other'], labels: {'sip': 'SIP', 'ppf': 'PPF', 'nps': 'NPS'}),
      const TextSpec('institution', 'Platform / institution'),
      const MoneySpec('investedAmountMinor', 'Invested amount', required: true, allowZero: true),
      const MoneySpec('currentValueMinor', 'Current value', required: true, allowZero: true),
      const DateSpec('valuationDate', 'Valued on'),
      const DecimalSpec('units', 'Units'),
      MoneySpec('sipAmountMinor', 'Monthly SIP amount', visibleWhen: (d) => d['investmentType'] == 'sip' || d['investmentType'] == 'mutualFund'),
      DecimalSpec('_rate', 'Interest rate', suffix: '% p.a.', visibleWhen: (d) => const {'fixedDeposit', 'recurringDeposit', 'ppf', 'bond'}.contains(d['investmentType'])),
      const DateSpec('startDate', 'Start date', required: true),
      const DateSpec('maturityDate', 'Maturity date'),
      const BoolSpec('isClosed', 'Closed / redeemed'),
      const TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.researchNote: FormDefinition(
    title: 'research note',
    defaults: () => {'researchDate': _today(), 'decision': 'researching'},
    validate: (d) => {
      if (d.date('nextReviewOn') != null && d.date('researchDate') != null && d.date('nextReviewOn')!.isBefore(d.date('researchDate')!)) 'nextReviewOn': 'Must be on or after the research date',
      if (d.date('researchDate') != null && d.date('researchDate')!.isAfter(AppTime.today().add(const Duration(days: 1)))) 'researchDate': 'Cannot be in the future',
      if (d.date('decisionDate') != null && d.date('researchDate') != null && d.date('decisionDate')!.isBefore(d.date('researchDate')!)) 'decisionDate': 'Must be on or after the research date',
    },
    fields: [
      RefSpec('instrumentId', 'Company or fund', EntityType.instrument, required: true),
      const TextSpec('title', 'Title', hint: 'Capacity expansion thesis'),
      const TextSpec('thesis', 'Investment thesis', required: true, lines: 5, maxLength: 20000, hint: 'Why this business could be worth more than its price – in your own words'),
      const DateSpec('researchDate', 'Research date', required: true),
      const TextSpec('supportingData', 'Supporting data (with source and date)', lines: 4, maxLength: 20000, hint: 'Revenue +18 % FY26 (annual report, May 2026)…'),
      const TextSpec('expectedDevelopments', 'Expected business developments', lines: 3, maxLength: 20000),
      const TextSpec('risks', 'Identified risks', lines: 3, maxLength: 20000),
      const TextSpec('valuationAssumptions', 'Valuation assumptions', lines: 3, maxLength: 20000),
      const IntSpec('plannedHorizonMonths', 'Planned investment duration', min: 1, max: 600, suffix: 'months'),
      const TextSpec('reconsiderIf', 'Reconsider if…', lines: 3, maxLength: 20000, hint: 'Conditions that would invalidate the thesis'),
      const EnumSpec('decision', 'Decision', ['researching', 'watching', 'invested', 'rejected', 'exited']),
      DateSpec('decisionDate', 'Decision date', visibleWhen: (d) => d['decision'] != 'researching'),
      const DateSpec('nextReviewOn', 'Next review', helper: 'Default: 90 days after the research date or last review'),
      const TextSpec('reviewNotes', 'What actually happened', lines: 4, maxLength: 20000),
    ],
  ),
  EntityType.paperPortfolio: FormDefinition(
    title: 'paper portfolio',
    defaults: () => {'startDate': _today(), 'isClosed': false},
    validateStored: paperPortfolioStoredErrors,
    fields: const [
      TextSpec('name', 'Name', required: true, hint: 'Capex ideas, Dividend test'),
      MoneySpec('startingCashMinor', 'Notional starting cash', required: true, helper: 'Pretend money – never added to FinTrack, net worth or your real portfolio. Fixed once you trade.'),
      DateSpec('startDate', 'Start date', required: true),
      TextSpec('strategy', 'Idea being tested', lines: 3, maxLength: 20000, hint: 'Buy capital goods companies after large order wins, hold 2 years'),
      BoolSpec('isClosed', 'Closed', helper: 'No new trades; results stay visible'),
      TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.paperTrade: FormDefinition(
    title: 'paper trade',
    defaults: () => {'side': 'buy', 'chargesMinor': 0},
    prepare: (d) => {
      ...d,
      if (d.intOrNull('quantityE4') case final q? when q > 0) '_qty': InvestMath.formatQuantity(q),
      if (d.intOrNull('priceE4') case final p? when p > 0) '_price': InvestMath.formatQuantity(p),
    },
    validate: (d) => d['id'] != null
        ? const {}
        : {
            if ((InvestMath.parseScaled(d.strOrNull('_qty')) ?? 0) <= 0) '_qty': 'Enter the number of units',
            if ((InvestMath.parseScaled(d.strOrNull('_price')) ?? 0) <= 0) '_price': 'Enter the price',
          },
    validateStored: paperTradeStoredErrors,
    beforeSave: (d) {
      final qty = InvestMath.parseScaled(d.strOrNull('_qty'));
      final price = InvestMath.parseScaled(d.strOrNull('_price'));
      final recorded = d.intOrNull('_recordedPriceE4');
      final out = Json.of(d)
        ..remove('_qty')
        ..remove('_price')
        ..remove('_recordedPriceE4');
      if (d['id'] != null) return out; // only the rationale and notes can change
      out['quantityE4'] = qty ?? 0;
      out['priceE4'] = price ?? 0;
      out['tradeDate'] = _today();
      out['chargesMinor'] ??= 0;
      if (price == null || price != recorded) out['priceDate'] = null;
      return out;
    },
    fields: [
      RefSpec('paperPortfolioId', 'Paper portfolio', EntityType.paperPortfolio, required: true, visibleWhen: (d) => d['id'] == null),
      RefSpec('instrumentId', 'Instrument', EntityType.instrument, required: true, visibleWhen: (d) => d['id'] == null,
          display: (r) => [r.str('name'), if (r.strOrNull('symbol') != null) r.str('symbol')].join(' · ')),
      EnumSpec('side', 'Side', const ['buy', 'sell'], visibleWhen: (d) => d['id'] == null),
      TextSpec('_qty', 'Units', keyboard: const TextInputType.numberWithOptions(decimal: true), visibleWhen: (d) => d['id'] == null),
      TextSpec('_price', 'Price (₹)', keyboard: const TextInputType.numberWithOptions(decimal: true),
          helper: "Today's trade at today's price. Pre-filled from your latest recorded price; fixed once saved.", visibleWhen: (d) => d['id'] == null),
      MoneySpec('chargesMinor', 'Assumed charges', allowZero: true, visibleWhen: (d) => d['id'] == null),
      const TextSpec('rationale', 'Why this trade', lines: 3, maxLength: 20000, hint: 'What you expect to happen, and what would prove it wrong'),
    ],
  ),
  EntityType.watchlist: FormDefinition(
    title: 'watchlist',
    defaults: () => {'sortOrder': 0},
    fields: const [
      TextSpec('name', 'Name', required: true, hint: 'Research, Dividend ideas, IPO follow-ups'),
      TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.watchlistItem: FormDefinition(
    title: 'watchlist item',
    defaults: () => {'addedOn': _today()},
    fields: [
      const RefSpec('watchlistId', 'Watchlist', EntityType.watchlist, required: true),
      RefSpec('instrumentId', 'Instrument', EntityType.instrument, required: true, display: (r) => [r.str('name'), if (r.strOrNull('symbol') != null) r.str('symbol')].join(' · ')),
      const DateSpec('addedOn', 'Added on', required: true),
      const TextSpec('note', 'Why it is on the list', lines: 3, hint: 'What would make it worth researching further – and what would rule it out'),
    ],
  ),
  EntityType.priceAlert: FormDefinition(
    title: 'price alert',
    defaults: () => {'kind': 'atOrBelow', 'isActive': true},
    prepare: (d) => {
      ...d,
      if (d.intOrNull('thresholdE4') case final v?) '_price': InvestMath.formatQuantity(v),
      if (d.intOrNull('rangeLowE4') case final v?) '_low': InvestMath.formatQuantity(v),
      if (d.intOrNull('rangeHighE4') case final v?) '_high': InvestMath.formatQuantity(v),
      if (d.intOrNull('moveBps') case final v?) '_move': (v / 100).toString().replaceFirst(RegExp(r'\.0$'), ''),
    },
    validate: priceAlertErrors,
    beforeSave: (d) {
      final kind = d.str('kind');
      final out = Json.of(d)
        ..remove('_price')
        ..remove('_low')
        ..remove('_high')
        ..remove('_move');
      final threshold = kind == 'atOrAbove' || kind == 'atOrBelow';
      out['thresholdE4'] = threshold ? InvestMath.parseScaled(d.strOrNull('_price')) : null;
      out['rangeLowE4'] = kind == 'entersRange' ? InvestMath.parseScaled(d.strOrNull('_low')) : null;
      out['rangeHighE4'] = kind == 'entersRange' ? InvestMath.parseScaled(d.strOrNull('_high')) : null;
      out['moveBps'] = kind == 'movesBy' ? InvestMath.parseScaled(d.strOrNull('_move'), decimals: 2) : null;
      return out;
    },
    fields: [
      RefSpec('instrumentId', 'Instrument', EntityType.instrument, required: true),
      const EnumSpec('kind', 'Alert when the price', ['atOrBelow', 'atOrAbove', 'entersRange', 'movesBy'],
          labels: {'atOrBelow': 'falls to or below', 'atOrAbove': 'rises to or above', 'entersRange': 'enters my research range', 'movesBy': 'moves by at least'}),
      TextSpec('_price', 'Price (₹)', keyboard: const TextInputType.numberWithOptions(decimal: true), visibleWhen: (d) => d['kind'] == 'atOrAbove' || d['kind'] == 'atOrBelow'),
      TextSpec('_low', 'Range from (₹)', keyboard: const TextInputType.numberWithOptions(decimal: true), helper: 'Your own valuation range – not a recommendation', visibleWhen: (d) => d['kind'] == 'entersRange'),
      TextSpec('_high', 'Range to (₹)', keyboard: const TextInputType.numberWithOptions(decimal: true), visibleWhen: (d) => d['kind'] == 'entersRange'),
      TextSpec('_move', 'Move (%)', keyboard: const TextInputType.numberWithOptions(decimal: true), helper: 'Between two consecutive recorded prices', visibleWhen: (d) => d['kind'] == 'movesBy'),
      const BoolSpec('isActive', 'Active', helper: 'Notifies once each time a newly recorded price makes the condition true'),
      const TextSpec('note', 'Note', lines: 2, hint: 'What to check when it fires'),
    ],
  ),
  EntityType.investmentProfile: FormDefinition(
    title: 'investment profile',
    defaults: () => {'riskTolerance': 'moderate', 'horizonMonths': 60, 'maxPositionBps': 2000, 'maxSectorBps': 3500, 'emergencyFundMonths': 6},
    prepare: (d) => _bpsToPct(_bpsToPct(d, 'maxPositionBps', '_maxPos'), 'maxSectorBps', '_maxSector'),
    validate: (d) => {
      if ((d['_maxPos'] as num?) case final v? when v < 1 || v > 100) '_maxPos': 'Enter 1–100',
      if ((d['_maxSector'] as num?) case final v? when v < 1 || v > 100) '_maxSector': 'Enter 1–100',
    },
    beforeSave: (d) => _pctToBps(_pctToBps(d, '_maxPos', 'maxPositionBps'), '_maxSector', 'maxSectorBps'),
    fields: const [
      EnumSpec('riskTolerance', 'Risk tolerance', ['conservative', 'moderate', 'aggressive']),
      IntSpec('horizonMonths', 'Investment horizon', min: 1, max: 600, suffix: 'months'),
      DecimalSpec('_maxPos', 'Alert when one holding exceeds', suffix: '% of portfolio'),
      DecimalSpec('_maxSector', 'Alert when one sector exceeds', suffix: '% of portfolio'),
      IntSpec('emergencyFundMonths', 'Emergency fund kept outside investments', min: 0, max: 36, suffix: 'months of expenses'),
      TextSpec('preferredSectors', 'Preferred sectors', hint: 'Banking, IT, Capital goods'),
      TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.investmentAccount: FormDefinition(
    title: 'investment account',
    defaults: () => {'kind': 'demat', 'isArchived': false},
    validate: (d) => d.strOrNull('referenceLast4') != null && !RegExp(r'^[A-Za-z0-9]{1,4}$').hasMatch(d.str('referenceLast4')) ? {'referenceLast4': 'At most the last 4 letters or digits'} : const {},
    fields: const [
      TextSpec('name', 'Name', required: true, hint: 'Groww demat, NJ Wealth folio'),
      TextSpec('platform', 'Platform / broker', hint: 'Groww, NJ Wealth, Zerodha, CAMS'),
      EnumSpec('kind', 'Type', ['demat', 'mutualFundPlatform', 'mutualFundFolio', 'other'], labels: {'demat': 'Demat / broking', 'mutualFundPlatform': 'Mutual fund platform', 'mutualFundFolio': 'Mutual fund folio'}),
      RefSpec('cashAccountId', 'Usually paid from', EntityType.financialAccount, helper: 'Default FinTrack account for purchases and proceeds'),
      TextSpec('referenceLast4', 'Client code / folio (last 4 only)', helper: 'Never enter passwords, PINs or full account numbers'),
      BoolSpec('isArchived', 'Archived'),
      TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.instrument: FormDefinition(
    title: 'instrument',
    defaults: () => {'assetClass': 'equity', 'exchange': 'nse', 'marketCap': 'unknown'},
    prepare: (d) => _bpsToPct(d, 'expenseRatioBps', '_ter'),
    validate: (d) {
      final isin = d.strOrNull('isin')?.trim().toUpperCase();
      final code = d.strOrNull('schemeCode')?.trim();
      return {
        if (isin != null && isin.isNotEmpty && !InvestMath.isValidIsin(isin)) 'isin': 'Not a valid ISIN (12 characters, valid check digit)',
        if (d['exchange'] != 'none' && (d.strOrNull('symbol')?.trim() ?? '').isEmpty) 'symbol': 'Enter the trading symbol',
        if (code != null && code.isNotEmpty && !RegExp(r'^\d{1,10}$').hasMatch(code)) 'schemeCode': 'The AMFI scheme code is numeric',
        if ((d['_ter'] as num?) case final v? when v < 0 || v > 10) '_ter': 'Enter 0–10',
      };
    },
    beforeSave: (d) {
      for (final k in ['isin', 'symbol']) {
        final v = d.strOrNull(k)?.trim().toUpperCase();
        d[k] = v == null || v.isEmpty ? null : v;
      }
      if (d['assetClass'] != 'mutualFund') {
        for (final k in ['schemeCode', 'amc', 'fundPlan', 'fundOption', 'fundCategory', 'exitLoad', '_ter']) {
          d.remove(k);
        }
        d['expenseRatioBps'] = null;
      }
      return _pctToBps(d, '_ter', 'expenseRatioBps');
    },
    fields: [
      const TextSpec('name', 'Name', required: true, helper: 'Your own reference record – Core360 does not fill in company or fund data'),
      const EnumSpec('assetClass', 'Asset class', ['equity', 'etf', 'mutualFund', 'bond', 'reit', 'other'], labels: {'etf': 'ETF', 'mutualFund': 'Mutual fund', 'reit': 'REIT / InvIT'}),
      const EnumSpec('exchange', 'Exchange', ['nse', 'bse', 'none'], labels: {'nse': 'NSE', 'bse': 'BSE', 'none': 'Not exchange-listed'}),
      TextSpec('symbol', 'Trading symbol', hint: 'NSE symbol or BSE code', visibleWhen: (d) => d['exchange'] != 'none'),
      const TextSpec('isin', 'ISIN', hint: 'INE…, INF…'),
      TextSpec('sector', 'Sector', visibleWhen: (d) => d['assetClass'] != 'mutualFund'),
      TextSpec('industry', 'Industry', visibleWhen: (d) => d['assetClass'] != 'mutualFund'),
      EnumSpec('marketCap', 'Market cap', const ['unknown', 'large', 'mid', 'small', 'micro'], visibleWhen: (d) => d['assetClass'] != 'mutualFund'),
      TextSpec('amc', 'AMC', visibleWhen: (d) => d['assetClass'] == 'mutualFund'),
      TextSpec('schemeCode', 'AMFI scheme code', keyboard: TextInputType.number, helper: 'Used to fetch the published NAV', visibleWhen: (d) => d['assetClass'] == 'mutualFund'),
      EnumSpec('fundPlan', 'Plan', const ['direct', 'regular'], required: false, visibleWhen: (d) => d['assetClass'] == 'mutualFund'),
      EnumSpec('fundOption', 'Option', const ['growth', 'idcw'], required: false, labels: const {'idcw': 'IDCW'}, visibleWhen: (d) => d['assetClass'] == 'mutualFund'),
      TextSpec('fundCategory', 'Category', hint: 'Flexi cap, Liquid…', visibleWhen: (d) => d['assetClass'] == 'mutualFund'),
      DecimalSpec('_ter', 'Expense ratio', suffix: '%', visibleWhen: (d) => d['assetClass'] == 'mutualFund'),
      TextSpec('exitLoad', 'Exit load', hint: '1 % if redeemed within 1 year', visibleWhen: (d) => d['assetClass'] == 'mutualFund'),
      const TextSpec('benchmark', 'Benchmark'),
      const TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.investmentTransaction: FormDefinition(
    title: 'investment transaction',
    defaults: () => {'txType': 'buy', 'tradeDate': _today(), 'chargesMinor': 0, 'source': 'manual'},
    prepare: (d) => {
      ...d,
      if (d.intOrNull('quantityE4') case final q? when q > 0) '_qty': InvestMath.formatQuantity(q),
      if (d.intOrNull('priceE4') case final p?) '_price': InvestMath.formatQuantity(p),
    },
    validate: investmentTxErrors,
    validateStored: investmentTxStoredErrors,
    deleteWarning: investmentTxDeleteWarning,
    beforeSave: (d) {
      final type = d.str('txType');
      final qty = InvestMath.parseScaled(d.strOrNull('_qty'));
      final price = InvestMath.parseScaled(d.strOrNull('_price'));
      final out = Json.of(d)
        ..remove('_qty')
        ..remove('_price');
      final trade = type == 'buy' || type == 'sell';
      out['quantityE4'] = trade ? qty ?? 0 : 0;
      out['priceE4'] = trade ? price : null;
      if (trade && (out.intOrNull('amountMinor') ?? 0) == 0 && qty != null && price != null) out['amountMinor'] = InvestMath.tradeValueMinor(qty, price);
      if (type == 'split' || type == 'bonus') {
        out['amountMinor'] = 0;
        out['chargesMinor'] = 0;
        out['cashAccountId'] = null;
      } else {
        out['ratioNew'] = null;
        out['ratioOld'] = null;
      }
      if (type != 'buy') out['sipPlanId'] = null;
      out['chargesMinor'] ??= 0;
      return out;
    },
    fields: [
      const RefSpec('investmentAccountId', 'Account', EntityType.investmentAccount, required: true),
      RefSpec('instrumentId', 'Instrument', EntityType.instrument, required: true, display: (r) => [r.str('name'), if (r.strOrNull('symbol') != null) r.str('symbol')].join(' · ')),
      const EnumSpec('txType', 'Type', ['buy', 'sell', 'dividend', 'split', 'bonus'], labels: {'split': 'Stock split', 'bonus': 'Bonus issue'}),
      const DateSpec('tradeDate', 'Date', required: true),
      TextSpec('_qty', 'Quantity (units)', keyboard: const TextInputType.numberWithOptions(decimal: true), helper: 'Up to 4 decimals for fund units', visibleWhen: (d) => d['txType'] == 'buy' || d['txType'] == 'sell'),
      TextSpec('_price', 'Price / NAV per unit (₹)', keyboard: const TextInputType.numberWithOptions(decimal: true), helper: 'Optional – fills the amount if left empty', visibleWhen: (d) => d['txType'] == 'buy' || d['txType'] == 'sell'),
      MoneySpec('amountMinor', 'Amount', helper: 'Trade value or gross dividend, before charges', visibleWhen: (d) => d['txType'] == 'buy' || d['txType'] == 'sell' || d['txType'] == 'dividend'),
      MoneySpec('chargesMinor', 'Charges / tax deducted', allowZero: true, helper: 'Brokerage, STT, GST, stamp duty – or TDS on a dividend', visibleWhen: (d) => d['txType'] == 'buy' || d['txType'] == 'sell' || d['txType'] == 'dividend'),
      IntSpec('ratioNew', 'New units', min: 1, max: 1000, helper: 'Split 1→5: new 5, old 1 · Bonus 1:2: new 1, old 2', visibleWhen: (d) => d['txType'] == 'split' || d['txType'] == 'bonus'),
      IntSpec('ratioOld', 'For every … held', min: 1, max: 1000, visibleWhen: (d) => d['txType'] == 'split' || d['txType'] == 'bonus'),
      RefSpec('cashAccountId', 'Paid from / received in (FinTrack)', EntityType.financialAccount,
          helper: 'Records the cash side in FinTrack once. Leave empty if you already entered this payment there.', visibleWhen: (d) => d['txType'] != 'split' && d['txType'] != 'bonus'),
      RefSpec('sipPlanId', 'SIP instalment of', EntityType.sipPlan,
          display: (r) => 'SIP ${MoneyFmt.format(r.integer('amountMinor'))} · ${r.str('frequency')}', filter: (r, f) => r['instrumentId'] == f['instrumentId'], visibleWhen: (d) => d['txType'] == 'buy'),
      const TextSpec('externalRef', 'Order / contract note reference', helper: 'Prevents the same trade being recorded twice'),
      const TextSpec('purpose', 'Purpose', hint: 'Retirement, child education, long-term growth'),
      const TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.pricePoint: FormDefinition(
    title: 'price',
    defaults: () => {'priceDate': _today(), 'basis': 'manual', 'source': 'manual'},
    prepare: (d) => {...d, if (d.intOrNull('priceE4') case final p?) '_price': InvestMath.formatQuantity(p)},
    validate: (d) => (InvestMath.parseScaled(d.strOrNull('_price')) ?? 0) <= 0 ? {'_price': 'Enter the price, e.g. 1234.50'} : const {},
    beforeSave: (d) => (Json.of(d)..remove('_price'))
      ..['priceE4'] = InvestMath.parseScaled(d.strOrNull('_price'))
      ..['basis'] = 'manual'
      ..['source'] = 'manual'
      ..['retrievedAtUtc'] = AppTime.isoUtc(AppTime.nowUtc()),
    fields: const [
      RefSpec('instrumentId', 'Instrument', EntityType.instrument, required: true),
      DateSpec('priceDate', 'Market date', required: true, helper: 'The trading day or NAV date the price belongs to'),
      TextSpec('_price', 'Price / NAV per unit (₹)', required: true, keyboard: TextInputType.numberWithOptions(decimal: true), helper: 'Recorded as a manual price with this date'),
    ],
  ),
  EntityType.sipPlan: FormDefinition(
    title: 'SIP',
    defaults: () => {'frequency': 'monthly', 'dayOfMonth': 5, 'startDate': _today(), 'status': 'active', 'stepUpBps': 0},
    prepare: (d) => _bpsToPct(d, 'stepUpBps', '_stepUp'),
    validate: (d) => {
      if (d.date('endDate') != null && d.date('startDate') != null && d.date('endDate')!.isBefore(d.date('startDate')!)) 'endDate': 'Must be after the start date',
      if ((d['_stepUp'] as num?) case final v? when v < 0 || v > 100) '_stepUp': 'Enter 0–100',
    },
    beforeSave: (d) => _pctToBps(d, '_stepUp', 'stepUpBps'),
    fields: [
      const RefSpec('investmentAccountId', 'Account / folio', EntityType.investmentAccount, required: true),
      RefSpec('instrumentId', 'Scheme', EntityType.instrument, required: true, filter: (r, _) => r['assetClass'] == 'mutualFund' || r['assetClass'] == 'etf'),
      const MoneySpec('amountMinor', 'Instalment', required: true),
      const EnumSpec('frequency', 'Frequency', ['monthly', 'weekly', 'quarterly']),
      IntSpec('dayOfMonth', 'Instalment day', min: 1, max: 28, visibleWhen: (d) => d['frequency'] != 'weekly'),
      const DateSpec('startDate', 'Start date', required: true),
      const DateSpec('endDate', 'End date'),
      const EnumSpec('status', 'Status', ['active', 'paused', 'cancelled', 'completed']),
      const DecimalSpec('_stepUp', 'Annual step-up', suffix: '%'),
      const RefSpec('cashAccountId', 'Debited from', EntityType.financialAccount),
      const RefSpec('savingsGoalId', 'Linked goal', EntityType.savingsGoal),
      const TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.loan: FormDefinition(
    title: 'loan',
    defaults: () => {'direction': 'borrowed', 'loanKind': 'personalLoan', 'status': 'active', 'startDate': _today(), 'interestRateBps': 0},
    prepare: (d) => _bpsToPct(d, 'interestRateBps', '_rate'),
    beforeSave: (d) {
      _pctToBps(d, '_rate', 'interestRateBps');
      final tenure = d.intOrNull('tenureMonths');
      if (d['emiAmountMinor'] == null && tenure != null && tenure > 0) {
        d['emiAmountMinor'] = FinanceCalc.emi(d.integer('principalMinor'), d.integer('interestRateBps'), tenure);
      }
      return d;
    },
    fields: const [
      TextSpec('name', 'Name', required: true, hint: 'e.g. Car loan, Lent to Ravi'),
      EnumSpec('direction', 'Direction', ['borrowed', 'lent']),
      EnumSpec('loanKind', 'Kind', ['homeLoan', 'vehicleLoan', 'personalLoan', 'educationLoan', 'creditCardEmi', 'informal', 'other']),
      TextSpec('counterparty', 'Lender / borrower'),
      MoneySpec('principalMinor', 'Principal', required: true),
      DecimalSpec('_rate', 'Interest rate', suffix: '% p.a.'),
      IntSpec('tenureMonths', 'Tenure', min: 1, max: 600, suffix: 'months'),
      MoneySpec('emiAmountMinor', 'EMI (leave empty to calculate)'),
      IntSpec('emiDayOfMonth', 'EMI day of month', min: 1, max: 31),
      DateSpec('startDate', 'Start date', required: true),
      RefSpec('accountId', 'Repayment account', EntityType.financialAccount),
      EnumSpec('status', 'Status', ['active', 'closed', 'defaulted']),
      TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.loanPayment: FormDefinition(
    title: 'loan payment',
    defaults: () => {'dueDate': _today(), 'status': 'paid', 'paidDate': _today(), 'principalComponentMinor': 0, 'interestComponentMinor': 0},
    validate: (d) => d.integer('principalComponentMinor') + d.integer('interestComponentMinor') > d.integer('amountMinor')
        ? {'principalComponentMinor': 'Principal + interest cannot exceed the payment'}
        : {},
    fields: const [
      RefSpec('loanId', 'Loan', EntityType.loan, required: true),
      MoneySpec('amountMinor', 'Amount', required: true),
      MoneySpec('principalComponentMinor', 'Principal part', allowZero: true),
      MoneySpec('interestComponentMinor', 'Interest part', allowZero: true),
      DateSpec('dueDate', 'Due date', required: true),
      EnumSpec('status', 'Status', ['paid', 'due', 'missed', 'skipped']),
      DateSpec('paidDate', 'Paid on'),
      TextSpec('notes', 'Notes'),
    ],
  ),
  EntityType.subscription: FormDefinition(
    title: 'subscription',
    defaults: () => {'kind': 'subscription', 'billingCycle': 'monthly', 'status': 'active', 'currency': 'INR', 'nextRenewalDate': _today(), 'reminderDaysBefore': 3},
    // Recharges: the next due date follows from the last recharge + validity (server: RechargeDueHook).
    beforeSave: (d) {
      final next = RechargePredictor.next(d.date('lastPaidOn'), d.intOrNull('validityDays'));
      if (next != null) d['nextRenewalDate'] = AppTime.isoDate(next);
      return d;
    },
    fields: [
      const EnumSpec('kind', 'Type', ['subscription', 'recharge', 'bill'], labels: {'subscription': 'Subscription', 'recharge': 'Prepaid recharge', 'bill': 'Bill'}),
      const TextSpec('name', 'Service', required: true, hint: 'e.g. Netflix, Jio prepaid, electricity'),
      IntSpec('validityDays', 'Plan validity', min: 1, max: 3650, suffix: 'days', helper: 'e.g. 28 or 84', visibleWhen: (d) => d['kind'] == 'recharge'),
      DateSpec('lastPaidOn', 'Last recharged on', visibleWhen: (d) => d['kind'] == 'recharge'),
      const MoneySpec('amountMinor', 'Amount per cycle', required: true),
      const EnumSpec('billingCycle', 'Billing cycle', ['monthly', 'quarterly', 'halfYearly', 'yearly', 'weekly']),
      const DateSpec('nextRenewalDate', 'Next renewal', required: true),
      const IntSpec('reminderDaysBefore', 'Remind me', min: 0, max: 60, suffix: 'days before'),
      const RefSpec('accountId', 'Paid from', EntityType.financialAccount),
      RefSpec('categoryId', 'Category', EntityType.financialCategory, filter: (r, _) => r['kind'] == 'expense'),
      const EnumSpec('status', 'Status', ['active', 'paused', 'cancelled']),
      const TextSpec('url', 'Manage URL', keyboard: TextInputType.url),
      const TextSpec('notes', 'Notes'),
    ],
  ),

  // ------------------------------------------------------------------ CareerOS
  EntityType.exam: FormDefinition(
    title: 'exam',
    defaults: () => {'status': 'preparing', 'examDate': AppTime.isoDate(AppTime.today().add(const Duration(days: 60)))},
    fields: [
      const TextSpec('name', 'Exam', required: true, maxLength: 200, hint: 'e.g. IBPS PO prelims, GATE CS'),
      const DateSpec('examDate', 'Exam date', required: true),
      const EnumSpec('status', 'Status', ['preparing', 'completed', 'dropped']),
      const DecimalSpec('maxScore', 'Maximum marks'),
      const DecimalSpec('targetScore', 'Target marks'),
      const RefSpec('roadmapId', 'Learning roadmap (optional)', EntityType.learningRoadmap),
      const TextSpec('notes', 'Notes', lines: 3),
    ],
  ),
  EntityType.syllabusTopic: FormDefinition(
    title: 'syllabus topic',
    defaults: () => {'status': 'notStarted', 'marksWeight': 0, 'sortOrder': 0},
    beforeSave: (d) {
      final covered = d['status'] == 'covered' || d['status'] == 'revised';
      if (covered && d['coveredOn'] == null) d['coveredOn'] = _today();
      return d;
    },
    fields: [
      const RefSpec('examId', 'Exam', EntityType.exam, required: true),
      const TextSpec('title', 'Subject or topic', required: true, maxLength: 200),
      RefSpec('parentTopicId', 'Subject (leave empty for a subject)', EntityType.syllabusTopic, filter: (r, f) => r['examId'] == f['examId'] && r['id'] != f['id']),
      const IntSpec('marksWeight', 'Marks weight', min: 0, max: 10000, helper: 'Marks this topic carries; used for coverage and pace'),
      const EnumSpec('status', 'Status', ['notStarted', 'inProgress', 'covered', 'revised'],
          labels: {'notStarted': 'Not started', 'inProgress': 'In progress', 'covered': 'Covered', 'revised': 'Revised'}),
      const DateSpec('coveredOn', 'Covered on'),
      const IntSpec('sortOrder', 'Order', min: 0, max: 1000),
      const TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.mockTest: FormDefinition(
    title: 'mock test',
    defaults: () => {'takenOn': _today()},
    validate: (d) => (d['score'] is num && d['maxScore'] is num && (d['score'] as num) > (d['maxScore'] as num)) ? {'score': 'Score cannot exceed the maximum'} : {},
    fields: [
      const RefSpec('examId', 'Exam', EntityType.exam, required: true),
      const DateSpec('takenOn', 'Taken on', required: true),
      const DecimalSpec('score', 'Score', required: true),
      const DecimalSpec('maxScore', 'Out of', required: true),
      const IntSpec('durationMinutes', 'Time taken', min: 0, max: 1440, suffix: 'min'),
      const TextSpec('weakTopics', 'Weak topics', hint: 'comma separated, e.g. DI, puzzles'),
      const TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.reviewDeck: FormDefinition(
    title: 'deck',
    defaults: () => {'kind': 'general', 'isArchived': false},
    fields: [
      const TextSpec('name', 'Deck', required: true, maxLength: 200, hint: 'e.g. Quant formulas, System design'),
      const EnumSpec('kind', 'Mode', ['general', 'exam', 'interview'], labels: {'general': 'General', 'exam': 'Exam', 'interview': 'Interview'}),
      RefSpec('examId', 'Exam', EntityType.exam, visibleWhen: (d) => d['kind'] == 'exam'),
      RefSpec('jobApplicationId', 'Job application', EntityType.jobApplication, visibleWhen: (d) => d['kind'] == 'interview'),
      const RefSpec('skillId', 'Skill (optional)', EntityType.skill),
      const RefSpec('roadmapId', 'Learning roadmap (optional)', EntityType.learningRoadmap),
      const TextSpec('description', 'Description', lines: 2),
      const BoolSpec('isArchived', 'Archived'),
    ],
  ),
  EntityType.reviewCard: FormDefinition(
    title: 'card',
    defaults: () => {'source': 'manual', 'repetitions': 0, 'intervalDays': 0, 'easePermille': 2500, 'lapses': 0, 'dueDate': _today(), 'isSuspended': false},
    fields: [
      const RefSpec('deckId', 'Deck', EntityType.reviewDeck, required: true),
      const TextSpec('question', 'Question or prompt', required: true, lines: 3, maxLength: 4000),
      const TextSpec('answer', 'Answer or note', lines: 4, maxLength: 20000),
      const TextSpec('topic', 'Topic', maxLength: 200),
      const TextSpec('tags', 'Tags', hint: 'comma separated'),
      const RefSpec('syllabusTopicId', 'Syllabus topic (exam decks)', EntityType.syllabusTopic),
      const EnumSpec('source', 'Source', ['manual', 'previousYear', 'import'], labels: {'manual': 'My card', 'previousYear': 'Previous-year question', 'import': 'Imported'}),
      IntSpec('year', 'Year', min: 1900, max: 2100, visibleWhen: (d) => d['source'] == 'previousYear'),
      const BoolSpec('isSuspended', 'Suspended (skip in reviews)'),
    ],
  ),
  EntityType.company: const FormDefinition(
    title: 'company',
    fields: [TextSpec('name', 'Company', required: true), TextSpec('industry', 'Industry'), TextSpec('location', 'Location'), TextSpec('website', 'Website', keyboard: TextInputType.url), TextSpec('notes', 'Notes', lines: 3)],
  ),
  EntityType.jobApplication: FormDefinition(
    title: 'application',
    defaults: () => {'stage': 'saved', 'sortOrder': 0},
    validate: (d) {
      final email = d.strOrNull('recruiterEmail');
      return email != null && !email.contains('@') ? {'recruiterEmail': 'Enter a valid email'} : {};
    },
    fields: const [
      RefSpec('companyId', 'Company', EntityType.company, required: true),
      TextSpec('jobTitle', 'Job title', required: true),
      EnumSpec('stage', 'Stage', applicationStages),
      TextSpec('location', 'Location'),
      EnumSpec('workMode', 'Work mode', ['onsite', 'remote', 'hybrid'], required: false),
      MoneySpec('expectedSalaryMinor', 'Expected salary (annual CTC)'),
      TextSpec('requiredSkills', 'Required skills', hint: 'comma separated', lines: 2),
      DateSpec('appliedOn', 'Applied on'),
      TextSpec('applicationUrl', 'Job / application URL', keyboard: TextInputType.url),
      TextSpec('source', 'Source', hint: 'LinkedIn, Naukri, referral…'),
      TextSpec('recruiterName', 'Recruiter name'),
      TextSpec('recruiterEmail', 'Recruiter email', keyboard: TextInputType.emailAddress),
      TextSpec('recruiterPhone', 'Recruiter phone', keyboard: TextInputType.phone),
      RefSpec('resumeDocumentId', 'Resume version', EntityType.document),
      DateTimeSpec('followUpAtUtc', 'Follow up on'),
      TextSpec('jobDescription', 'Job description', lines: 6),
      TextSpec('notes', 'Notes', lines: 3),
    ],
  ),
  EntityType.interview: FormDefinition(
    title: 'interview',
    defaults: () => {'roundType': 'technical', 'mode': 'online', 'outcome': 'pending', 'durationMinutes': 60, 'scheduledAtUtc': AppTime.isoUtc(AppTime.nowUtc().add(const Duration(days: 2)))},
    fields: const [
      RefSpec('jobApplicationId', 'Application', EntityType.jobApplication, required: true),
      TextSpec('roundName', 'Round', required: true, hint: 'e.g. Technical round 1'),
      EnumSpec('roundType', 'Type', ['screening', 'technical', 'coding', 'systemDesign', 'managerial', 'hr', 'assignment', 'other'], labels: {'hr': 'HR'}),
      DateTimeSpec('scheduledAtUtc', 'When', required: true),
      IntSpec('durationMinutes', 'Duration', min: 5, max: 600, suffix: 'min'),
      EnumSpec('mode', 'Mode', ['online', 'onsite', 'phone']),
      TextSpec('meetingLink', 'Meeting link', keyboard: TextInputType.url),
      TextSpec('interviewers', 'Interviewers'),
      TextSpec('preparationNotes', 'Preparation notes', lines: 4),
      TextSpec('questions', 'Questions asked', lines: 4),
      TextSpec('feedback', 'Feedback', lines: 3),
      EnumSpec('outcome', 'Outcome', ['pending', 'passed', 'failed', 'cancelled', 'rescheduled']),
    ],
  ),
  EntityType.skill: FormDefinition(
    title: 'skill',
    defaults: () => {'category': 'programmingLanguage', 'proficiency': 1, 'targetProficiency': 4},
    fields: const [
      TextSpec('name', 'Skill', required: true, hint: 'e.g. C#, Flutter, PostgreSQL'),
      EnumSpec('category', 'Category', ['programmingLanguage', 'framework', 'database', 'cloud', 'devOps', 'systemDesign', 'dataStructuresAlgorithms', 'communication', 'professional', 'other'],
          labels: {'devOps': 'DevOps', 'dataStructuresAlgorithms': 'Data structures & algorithms'}),
      SliderSpec('proficiency', 'Current level (0-5)', min: 0, max: 5),
      SliderSpec('targetProficiency', 'Target level (0-5)', min: 0, max: 5),
      DateSpec('lastPracticedOn', 'Last practised'),
      TextSpec('resources', 'Resources', lines: 3, hint: 'one per line'),
      TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.learningRoadmap: FormDefinition(
    title: 'roadmap',
    defaults: () => {'kind': 'technology', 'status': 'notStarted', 'startDate': _today()},
    fields: const [
      TextSpec('title', 'Roadmap', required: true, hint: 'e.g. AWS Solutions Architect'),
      EnumSpec('kind', 'Kind', ['technology', 'examination', 'certification', 'other']),
      EnumSpec('status', 'Status', ['notStarted', 'inProgress', 'completed', 'onHold']),
      DateSpec('startDate', 'Start'),
      DateSpec('targetDate', 'Target date'),
      RefSpec('skillId', 'Skill', EntityType.skill),
      RefSpec('goalId', 'Goal', EntityType.goal),
      TextSpec('description', 'Description', lines: 3),
    ],
  ),
  EntityType.roadmapTopic: FormDefinition(
    title: 'topic',
    defaults: () => {'status': 'notStarted', 'estimatedHours': 2, 'sortOrder': 0},
    fields: [
      const RefSpec('roadmapId', 'Roadmap', EntityType.learningRoadmap, required: true),
      const TextSpec('title', 'Topic', required: true),
      RefSpec('parentTopicId', 'Parent topic', EntityType.roadmapTopic, filter: (r, f) => r['roadmapId'] == f['roadmapId']),
      const DecimalSpec('estimatedHours', 'Estimated hours', suffix: 'h'),
      const EnumSpec('status', 'Status', ['notStarted', 'inProgress', 'completed', 'onHold']),
      const DateSpec('dueDate', 'Due'),
      const IntSpec('assessmentScore', 'Self-assessment', min: 0, max: 100, suffix: '/100'),
      const TextSpec('resources', 'Resources', lines: 3, hint: 'links, books, courses'),
      const TextSpec('notes', 'Notes', lines: 3),
    ],
  ),
  EntityType.studySession: FormDefinition(
    title: 'study session',
    defaults: () => {'startUtc': _nowUtc(), 'durationMinutes': 60},
    fields: [
      const DateTimeSpec('startUtc', 'Started', required: true),
      const IntSpec('durationMinutes', 'Duration', required: true, min: 1, max: 1440, suffix: 'min'),
      const RefSpec('roadmapId', 'Roadmap', EntityType.learningRoadmap),
      RefSpec('topicId', 'Topic', EntityType.roadmapTopic, filter: (r, f) => f['roadmapId'] == null || r['roadmapId'] == f['roadmapId']),
      const RefSpec('skillId', 'Skill', EntityType.skill),
      _commitmentRef,
      const TextSpec('notes', 'What did you learn?', lines: 3),
    ],
  ),
  EntityType.project: FormDefinition(
    title: 'project',
    defaults: () => {'status': 'planning', 'startDate': _today(), 'projectType': 'other', 'priority': 'medium'},
    validate: (d) {
      final s = d.date('startDate'), t = d.date('targetDate');
      return {
        if (s != null && t != null && t.isBefore(s)) 'targetDate': 'Target date must be on or after the start date',
        if (d.strOrNull('colorHex') != null && !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(d.str('colorHex'))) 'colorHex': 'Use a colour like #0D9488',
        for (final k in const ['repositoryUrl', 'deploymentUrl'])
          if (d.strOrNull(k) != null && !RegExp(r'^https?://', caseSensitive: false).hasMatch(d.str(k))) k: 'Must start with http:// or https://',
      };
    },
    fields: const [
      TextSpec('name', 'Project', required: true),
      TextSpec('description', 'Description', lines: 3),
      EnumSpec('projectType', 'Type', projectTypes, labels: projectTypeLabels),
      TextSpec('category', 'Category', hint: 'Personal, Client, Learning…'),
      EnumSpec('status', 'Status', ['idea', 'planning', 'active', 'onHold', 'completed', 'archived'], labels: {'onHold': 'Paused'}),
      EnumSpec('priority', 'Priority', priorities),
      TextSpec('techStack', 'Tech stack', hint: 'Flutter, ASP.NET Core, PostgreSQL'),
      TextSpec('currentVersion', 'Current version', hint: '1.4.2'),
      TextSpec('repositoryUrl', 'Repository URL', keyboard: TextInputType.url),
      TextSpec('deploymentUrl', 'Live URL', keyboard: TextInputType.url),
      DateSpec('startDate', 'Start'),
      DateSpec('targetDate', 'Target completion'),
      TextSpec('colorHex', 'Card colour', hint: '#0D9488'),
      MoneySpec('budgetMinor', 'Budget', allowZero: true, helper: 'Compared with expenses tagged to this project'),
      RefSpec('goalId', 'Contributes to goal', EntityType.goal),
      RefSpec('clientId', 'Client (freelance)', EntityType.client),
      BoolSpec('showInPortfolio', 'Show in my portfolio'),
      TextSpec('requirements', 'Features & requirements', lines: 6),
      TextSpec('developmentNotes', 'Development notes', lines: 6),
    ],
  ),
  EntityType.projectMilestone: const FormDefinition(
    title: 'milestone',
    fields: [RefSpec('projectId', 'Project', EntityType.project, required: true), TextSpec('title', 'Milestone', required: true), DateSpec('dueDate', 'Due'), BoolSpec('isCompleted', 'Completed')],
  ),
  EntityType.projectRelease: FormDefinition(
    title: 'release',
    defaults: () => {'releasedOn': _today(), 'status': 'planned'},
    validate: (d) => {
      if (d['releaseType'] != null && SemVersion.parse(d.str('versionName')) == null) 'versionName': 'Use a semantic version such as 1.4.0 or 2.0.0-beta.1',
      if (d.strOrNull('gitHubReleaseUrl') != null && !RegExp(r'^https?://', caseSensitive: false).hasMatch(d.str('gitHubReleaseUrl'))) 'gitHubReleaseUrl': 'Must start with http:// or https://',
    },
    fields: const [
      RefSpec('projectId', 'Project', EntityType.project, required: true),
      TextSpec('versionName', 'Version', required: true, hint: '1.2.0'),
      TextSpec('title', 'Release title', hint: 'Seat booking'),
      EnumSpec('releaseType', 'Release type', releaseTypes, required: false, labels: releaseTypeLabels, helper: 'With a type the version must follow Semantic Versioning'),
      EnumSpec('status', 'Status', releaseStatuses, labels: releaseStatusLabels),
      DateSpec('releasedOn', 'Release date (planned or actual)', required: true),
      TextSpec('notes', 'Release notes', lines: 4, maxLength: 20000),
      TextSpec('breakingChanges', 'Breaking changes', lines: 3, maxLength: 4000, hint: 'one per line'),
      TextSpec('knownIssues', 'Known issues', lines: 3, maxLength: 4000, hint: 'one per line'),
      TextSpec('changelog', 'Changelog (Markdown)', lines: 10, maxLength: 50000, helper: 'Generate a draft from the release screen, then edit it here'),
      TextSpec('gitHubReleaseUrl', 'GitHub release URL', keyboard: TextInputType.url, maxLength: 2000),
    ],
  ),
  EntityType.projectEnvironment: FormDefinition(
    title: 'environment',
    defaults: () => {'kind': 'development', 'sortOrder': 0},
    validate: (d) => d.strOrNull('url') != null && !RegExp(r'^https?://', caseSensitive: false).hasMatch(d.str('url')) ? {'url': 'Must start with http:// or https://'} : {},
    fields: const [
      RefSpec('projectId', 'Project', EntityType.project, required: true),
      TextSpec('name', 'Name', required: true, hint: 'Production, Staging…'),
      EnumSpec('kind', 'Kind', ['development', 'testing', 'staging', 'production']),
      TextSpec('url', 'URL', keyboard: TextInputType.url),
      TextSpec('branch', 'Branch', hint: 'main'),
      TextSpec('notes', 'Notes (no passwords or keys)', lines: 3),
    ],
  ),
  EntityType.devIssue: FormDefinition(
    title: 'bug',
    defaults: () => {'status': 'open', 'severity': 'medium', 'priority': 'medium'},
    fields: [
      const RefSpec('projectId', 'Project', EntityType.project, required: true),
      const TextSpec('title', 'Title', required: true, maxLength: 200),
      const TextSpec('description', 'Description', lines: 3),
      const EnumSpec('severity', 'Severity', issueSeverities),
      const EnumSpec('priority', 'Priority', priorities),
      const EnumSpec('status', 'Status', issueStatuses, labels: {'inProgress': 'In progress'}),
      RefSpec('environmentId', 'Environment', EntityType.projectEnvironment, filter: (r, form) => r['projectId'] == form['projectId']),
      const TextSpec('environmentText', 'Environment details', hint: 'Android 14 · Pixel 7 · staging'),
      const TextSpec('affectedVersion', 'Affected version'),
      const TextSpec('stepsToReproduce', 'Steps to reproduce', lines: 5, maxLength: 20000),
      const TextSpec('expectedBehavior', 'Expected behaviour', lines: 3, maxLength: 20000),
      const TextSpec('actualBehavior', 'Actual behaviour', lines: 3, maxLength: 20000),
      const TextSpec('errorLog', 'Error log (remove tokens and passwords)', lines: 6, maxLength: 100000),
      TextSpec('rootCause', 'Root cause', lines: 3, maxLength: 20000, visibleWhen: (d) => !IssueRules.isOpen(d['status'] as String?) || d.strOrNull('rootCause') != null),
      TextSpec('resolution', 'Resolution', lines: 3, maxLength: 20000, visibleWhen: (d) => !IssueRules.isOpen(d['status'] as String?) || d.strOrNull('resolution') != null),
      const TextSpec('fixedVersion', 'Fixed in version'),
      RefSpec('fixedInReleaseId', 'Fixed in release', EntityType.projectRelease, filter: (r, form) => r['projectId'] == form['projectId'], display: (r) => r.str('versionName')),
      const TextSpec('relatedRefs', 'Related commits / pull requests', lines: 2, maxLength: 4000, hint: 'one per line'),
      RefSpec('taskItemId', 'Planner task', EntityType.taskItem, filter: (r, form) => r['projectId'] == form['projectId']),
      const TextSpec('tags', 'Tags', hint: 'comma separated'),
    ],
  ),
  EntityType.deployment: FormDefinition(
    title: 'deployment',
    defaults: () => {
      'status': 'planned',
      'environmentKind': 'production',
      'scheduledAtUtc': AppTime.isoUtc(AppTime.nowUtc().add(const Duration(days: 1))),
      'preDeployChecklist': defaultPreDeployChecklist,
      'migrationChecklist': defaultMigrationChecklist,
      'postDeployChecklist': defaultPostDeployChecklist,
    },
    fields: [
      const RefSpec('projectId', 'Project', EntityType.project, required: true),
      RefSpec('releaseId', 'Release', EntityType.projectRelease, filter: (r, form) => r['projectId'] == form['projectId'], display: (r) => r.str('versionName')),
      const TextSpec('versionName', 'Version', required: true, hint: '1.4.0'),
      RefSpec('environmentId', 'Environment', EntityType.projectEnvironment, filter: (r, form) => r['projectId'] == form['projectId']),
      const EnumSpec('environmentKind', 'Environment type', environmentKinds, helper: 'Taken from the environment when one is chosen'),
      const TextSpec('branch', 'Git branch', hint: 'main'),
      const TextSpec('commitRef', 'Commit', hint: 'a1b2c3d'),
      const EnumSpec('status', 'Status', deploymentStatuses, labels: deploymentStatusLabels),
      const DateTimeSpec('scheduledAtUtc', 'Scheduled for'),
      const TextSpec('releaseNotes', 'Release notes', lines: 4, maxLength: 20000),
      const TextSpec('preDeployChecklist', 'Pre-deployment checklist', lines: 5, maxLength: 4000, helper: 'One "- [ ] item" per line'),
      const TextSpec('migrationChecklist', 'Migration checklist', lines: 4, maxLength: 4000),
      const TextSpec('postDeployChecklist', 'Post-deployment verification', lines: 4, maxLength: 4000),
      const TextSpec('rollbackInstructions', 'Rollback instructions', lines: 4, maxLength: 20000),
      const TextSpec('notes', 'Notes (no passwords or keys)', lines: 3),
    ],
  ),
  EntityType.devTimeEntry: FormDefinition(
    title: 'time entry',
    defaults: () => {'startedAtUtc': AppTime.isoUtc(AppTime.nowUtc().subtract(const Duration(hours: 1))), 'durationMinutes': 60, 'isBillable': false},
    prepare: (d) => {...d, 'durationMinutes': d.integer('accumulatedSeconds') ~/ 60},
    validate: (d) {
      final start = d.utc('startedAtUtc');
      final m = d.intOrNull('durationMinutes');
      if (start == null || m == null) return const {};
      final e = TimeTracking.manual(d.str('projectId'), null, start, m);
      return {for (final x in TimeTracking.validate(e, AppTime.nowUtc()).entries) x.key == 'accumulatedSeconds' ? 'durationMinutes' : x.key: x.value};
    },
    beforeSave: (d) {
      final start = d.utc('startedAtUtc')!;
      final minutes = d.integer('durationMinutes');
      final out = Json.of(d)..remove('durationMinutes');
      return {...out, 'state': 'stopped', 'stoppedAtUtc': AppTime.isoUtc(start.add(Duration(minutes: minutes))), 'accumulatedSeconds': minutes * 60, 'lastResumedAtUtc': null, 'isManual': d['isManual'] ?? true};
    },
    fields: [
      const RefSpec('projectId', 'Project', EntityType.project, required: true),
      RefSpec('taskItemId', 'Task', EntityType.taskItem, filter: (r, form) => r['projectId'] == form['projectId']),
      const DateTimeSpec('startedAtUtc', 'Started', required: true),
      const IntSpec('durationMinutes', 'Duration', required: true, min: 1, max: 10080, suffix: 'min'),
      const TextSpec('description', 'What did you work on?', lines: 2),
      const BoolSpec('isBillable', 'Billable to a client'),
    ],
  ),
  EntityType.apiCollection: FormDefinition(
    title: 'API collection',
    defaults: () => {'authType': 'none', 'sortOrder': 0},
    validate: (d) => _authRefError(d),
    fields: [
      const TextSpec('name', 'Name', required: true),
      const TextSpec('description', 'Description', lines: 2),
      const RefSpec('projectId', 'Project', EntityType.project),
      const EnumSpec('authType', 'Default auth', apiAuthTypes, labels: apiAuthLabels),
      TextSpec('authKeyName', 'API key header', hint: 'X-API-Key', visibleWhen: (d) => d['authType'] == 'apiKey'),
      TextSpec('authValue', 'Auth value', hint: '{{token}}', helper: 'A variable reference – the value is kept on this device', visibleWhen: (d) => d['authType'] != 'none'),
    ],
  ),
  EntityType.apiEnvironment: FormDefinition(
    title: 'API environment',
    defaults: () => {'kind': 'development', 'variables': 'baseUrl=https://', 'secretNames': 'token'},
    validate: (d) {
      final secrets = parseNames(d['secretNames'] as String?).toSet();
      final leaked = [for (final e in parseVariables(d['variables'] as String?).entries) if (secrets.contains(e.key) && e.value.isNotEmpty) e.key];
      return leaked.isEmpty ? const {} : {'variables': 'Remove the value of ${leaked.join(', ')} – set secrets with the key button instead'};
    },
    fields: const [
      RefSpec('collectionId', 'Collection', EntityType.apiCollection, required: true),
      TextSpec('name', 'Name', required: true, hint: 'Staging'),
      EnumSpec('kind', 'Kind', ['development', 'testing', 'staging', 'production']),
      TextSpec('variables', 'Variables', lines: 6, maxLength: 20000, helper: 'One name=value per line, used as {{name}}. No secrets here.'),
      TextSpec('secretNames', 'Secret variable names', hint: 'token, apiKey', helper: 'Values are entered on this device and kept in secure storage'),
    ],
  ),
  EntityType.apiRequest: FormDefinition(
    title: 'API request',
    defaults: () => {'method': 'GET', 'bodyType': 'none', 'endpoint': '{{baseUrl}}/', 'sortOrder': 0},
    validate: (d) => {
      if (!RegExp(r'^(https?://|\{\{)', caseSensitive: false).hasMatch(d.str('endpoint').trim())) 'endpoint': 'Start with http://, https:// or a {{variable}}',
      ..._authRefError(d),
    },
    fields: [
      const RefSpec('collectionId', 'Collection', EntityType.apiCollection, required: true),
      const TextSpec('name', 'Name', required: true),
      const EnumSpec('method', 'Method', apiMethods),
      const TextSpec('endpoint', 'URL', required: true, maxLength: 2000, hint: '{{baseUrl}}/shows/{{id}}'),
      const TextSpec('folder', 'Folder', hint: 'Auth, Shows…'),
      const TextSpec('queryParams', 'Query parameters', lines: 3, maxLength: 20000, hint: 'page=1'),
      const TextSpec('headers', 'Headers', lines: 4, maxLength: 20000, hint: 'Accept: application/json'),
      const EnumSpec('bodyType', 'Body', apiBodyTypes),
      TextSpec('body', 'Body content', lines: 8, maxLength: 200000, visibleWhen: (d) => (d['bodyType'] ?? 'none') != 'none'),
      const EnumSpec('authType', 'Auth (empty = collection default)', apiAuthTypes, required: false, labels: apiAuthLabels),
      TextSpec('authKeyName', 'API key header', visibleWhen: (d) => d['authType'] == 'apiKey'),
      TextSpec('authValue', 'Auth value', hint: '{{token}}', visibleWhen: (d) => d['authType'] != null && d['authType'] != 'none'),
      const TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.databaseInstance: FormDefinition(
    title: 'database',
    defaults: () => {'engine': 'postgreSql', 'environmentKind': 'development'},
    validate: (d) => hasCredentials(d['host'] as String?) ? {'host': 'Remove the user name / password – only the host is documented'} : const {},
    fields: const [
      TextSpec('name', 'Name', required: true),
      RefSpec('projectId', 'Project', EntityType.project),
      EnumSpec('engine', 'Engine', databaseEngines, labels: databaseEngineLabels),
      TextSpec('engineVersion', 'Version', hint: '17'),
      EnumSpec('environmentKind', 'Environment', ['development', 'testing', 'staging', 'production']),
      TextSpec('host', 'Host', hint: 'db.internal:5432 (no credentials)'),
      TextSpec('description', 'Description', lines: 3),
      TextSpec('notes', 'Notes', lines: 3),
    ],
  ),
  EntityType.dbTable: FormDefinition(
    title: 'table',
    defaults: () => {'sortOrder': 0},
    fields: const [
      RefSpec('databaseId', 'Database', EntityType.databaseInstance, required: true),
      TextSpec('schemaName', 'Schema', hint: 'public'),
      TextSpec('name', 'Table', required: true),
      TextSpec('description', 'Description', lines: 3),
    ],
  ),
  EntityType.dbColumn: FormDefinition(
    title: 'column',
    defaults: () => {'isNullable': true, 'isPrimaryKey': false, 'isUnique': false, 'sortOrder': 0},
    beforeSave: (d) => d['isPrimaryKey'] == true ? {...d, 'isNullable': false} : d,
    fields: [
      const RefSpec('tableId', 'Table', EntityType.dbTable, required: true),
      const TextSpec('name', 'Column', required: true),
      const TextSpec('dataType', 'Data type', required: true, hint: 'uuid, varchar(200), int'),
      const BoolSpec('isPrimaryKey', 'Primary key'),
      const BoolSpec('isNullable', 'Nullable'),
      const BoolSpec('isUnique', 'Unique'),
      const TextSpec('defaultValue', 'Default'),
      RefSpec('referencesTableId', 'References table', EntityType.dbTable, filter: (r, form) => r.id != form['tableId']),
      TextSpec('referencesColumn', 'References column', hint: 'id', visibleWhen: (d) => d['referencesTableId'] != null),
      const TextSpec('description', 'Description', lines: 2),
    ],
  ),
  EntityType.savedQuery: FormDefinition(
    title: 'saved query',
    defaults: () => {'kind': 'query', 'isFavorite': false, 'sql': ''},
    validate: (d) => d.str('sql').trim().isEmpty ? {'sql': 'Write the SQL first'} : const {},
    fields: const [
      TextSpec('title', 'Title', required: true),
      RefSpec('databaseId', 'Database', EntityType.databaseInstance),
      RefSpec('projectId', 'Project', EntityType.project),
      EnumSpec('kind', 'Kind', savedQueryKinds),
      TextSpec('sql', 'SQL', lines: 14, maxLength: 200000, helper: 'Stored as text – never executed'),
      TextSpec('description', 'Description', lines: 2),
      TextSpec('tags', 'Tags', hint: 'comma separated'),
      BoolSpec('isFavorite', 'Favourite'),
    ],
  ),
  EntityType.dbChangeRecord: FormDefinition(
    title: 'database change',
    defaults: () => {'kind': 'backup', 'status': 'succeeded', 'occurredAtUtc': AppTime.isoUtc(AppTime.nowUtc())},
    validate: (d) => hasCredentials(d['location'] as String?) ? {'location': 'Remove credentials from the location'} : const {},
    fields: const [
      RefSpec('databaseId', 'Database', EntityType.databaseInstance, required: true),
      EnumSpec('kind', 'Kind', dbChangeKinds),
      TextSpec('name', 'Name', required: true, hint: 'Nightly backup / 20260310_AddBookings'),
      EnumSpec('status', 'Status', dbChangeStatuses),
      DateTimeSpec('occurredAtUtc', 'When', required: true),
      TextSpec('location', 'Location', hint: 's3://bucket/path (no credentials)'),
      IntSpec('sizeBytes', 'Size', min: 0, suffix: 'bytes'),
      TextSpec('notes', 'Notes', lines: 3),
    ],
  ),
  EntityType.infraAsset: FormDefinition(
    title: 'infrastructure item',
    defaults: () => {'kind': 'domain', 'status': 'active', 'reminderDaysBefore': 30, 'autoRenew': false, 'currency': 'INR', 'cycle': 'yearly'},
    validate: (d) => {
      if (hasCredentials(d['notes'] as String?) || hasCredentials(d['endpoint'] as String?) || (d['notes'] as String? ?? '').contains('PRIVATE KEY-----'))
        'notes': 'Remove passwords and keys – keep them in a password manager',
    },
    fields: [
      const EnumSpec('kind', 'Type', infraKinds, labels: infraKindLabels),
      const TextSpec('name', 'Name', required: true, hint: 'example.com, vps-1, *.example.com TLS'),
      RefSpec('parentAssetId', 'Part of', EntityType.infraAsset, filter: (r, form) => r.id != form['id'] && (form['kind'] != 'subdomain' || r['kind'] == 'domain')),
      const RefSpec('projectId', 'Project', EntityType.project),
      const RefSpec('clientId', 'Client (who it is run for)', EntityType.client),
      const TextSpec('provider', 'Provider', hint: 'Registrar, host, CA'),
      const TextSpec('plan', 'Plan'),
      const TextSpec('region', 'Region'),
      TextSpec('ipAddress', 'IP address', visibleWhen: (d) => const {'server', 'databaseServer', 'hosting'}.contains(d['kind'])),
      TextSpec('operatingSystem', 'Operating system', hint: 'Ubuntu 24.04 LTS, Windows Server 2022', visibleWhen: (d) => const {'server', 'databaseServer', 'hosting'}.contains(d['kind'])),
      TextSpec('webServer', 'Web server and runtime', hint: 'Nginx, IIS 10, .NET 9', visibleWhen: (d) => const {'server', 'hosting'}.contains(d['kind'])),
      const TextSpec('endpoint', 'Endpoint / panel URL', keyboard: TextInputType.url, maxLength: 2000),
      const EnumSpec('environmentKind', 'Environment', ['development', 'testing', 'staging', 'production'], required: false),
      const EnumSpec('status', 'Status', ['active', 'expired', 'cancelled']),
      const DateSpec('renewalDate', 'Renewal / expiry date'),
      const BoolSpec('autoRenew', 'Auto-renews'),
      const IntSpec('reminderDaysBefore', 'Remind me', min: 0, max: 365, suffix: 'days before'),
      const MoneySpec('costMinor', 'Cost per cycle'),
      const EnumSpec('cycle', 'Billing cycle', renewalCycles, required: false, labels: renewalCycleLabels),
      const TextSpec('notes', 'Notes (no passwords or keys)', lines: 3),
    ],
  ),
  EntityType.dnsRecord: FormDefinition(
    title: 'DNS record',
    defaults: () => {'type': 'a', 'name': '@', 'ttl': 3600},
    fields: [
      RefSpec('domainAssetId', 'Domain', EntityType.infraAsset, required: true, filter: (r, _) => r['kind'] == 'domain' || r['kind'] == 'subdomain'),
      const EnumSpec('type', 'Type', dnsTypes, labels: {'a': 'A', 'aaaa': 'AAAA', 'cname': 'CNAME', 'mx': 'MX', 'txt': 'TXT', 'ns': 'NS', 'srv': 'SRV', 'caa': 'CAA'}),
      const TextSpec('name', 'Name', required: true, hint: '@, www, api'),
      const TextSpec('value', 'Value', required: true, lines: 2),
      const IntSpec('ttl', 'TTL', min: 0, suffix: 's'),
      IntSpec('priority', 'Priority', min: 0, visibleWhen: (d) => d['type'] == 'mx' || d['type'] == 'srv'),
      const TextSpec('notes', 'Notes'),
    ],
  ),
  EntityType.backupSchedule: FormDefinition(
    title: 'backup schedule',
    defaults: () => {'frequency': 'daily', 'isActive': true, 'retentionDays': 14},
    validate: (d) => hasCredentials(d['location'] as String?) ? {'location': 'Remove credentials from the location'} : const {},
    fields: [
      const TextSpec('name', 'Name', required: true, hint: 'Nightly database backup'),
      RefSpec('assetId', 'Server / service', EntityType.infraAsset, filter: (r, _) => r['kind'] != 'domain' && r['kind'] != 'subdomain' && r['kind'] != 'sslCertificate'),
      const RefSpec('databaseId', 'Database', EntityType.databaseInstance),
      const EnumSpec('frequency', 'Frequency', backupFrequencies),
      const IntSpec('retentionDays', 'Keep for', min: 1, max: 3650, suffix: 'days'),
      const TextSpec('location', 'Location', hint: 's3://bucket/path (no credentials)'),
      const DateSpec('lastSucceededOn', 'Last successful backup'),
      const BoolSpec('isActive', 'Active'),
      const TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.monitoredEndpoint: FormDefinition(
    title: 'monitor',
    defaults: () => {'method': 'GET', 'intervalMinutes': 15, 'failureThreshold': 3, 'timeoutSeconds': 15, 'isEnabled': true, 'targetUrl': 'https://'},
    validate: (d) => {'targetUrl': ?monitorUrlError(d['targetUrl'] as String?)},
    fields: const [
      TextSpec('name', 'Name', required: true, hint: 'Cinebook API'),
      TextSpec('targetUrl', 'URL', required: true, keyboard: TextInputType.url, maxLength: 2000, hint: 'https://api.example.com/health', helper: 'A public address – checked by the server'),
      EnumSpec('method', 'Method', ['GET', 'HEAD']),
      IntSpec('expectedStatus', 'Expected status (empty = any 2xx/3xx)', min: 100, max: 599),
      IntSpec('intervalMinutes', 'Check every', min: 5, max: 1440, suffix: 'min'),
      IntSpec('failureThreshold', 'Incident after', min: 1, max: 10, suffix: 'failures'),
      IntSpec('timeoutSeconds', 'Timeout', min: 2, max: 60, suffix: 's'),
      RefSpec('projectId', 'Project', EntityType.project),
      RefSpec('infraAssetId', 'Infrastructure item', EntityType.infraAsset),
      BoolSpec('isEnabled', 'Enabled'),
      TextSpec('notes', 'Notes'),
    ],
  ),
  EntityType.client: FormDefinition(
    title: 'client',
    defaults: () => {'currency': 'INR', 'paymentTermsDays': 15, 'isActive': true},
    validate: (d) => d.strOrNull('email') != null && !d.str('email').contains('@') ? {'email': 'Enter a valid e-mail address'} : const {},
    fields: const [
      TextSpec('name', 'Contact name', required: true),
      TextSpec('companyName', 'Company'),
      TextSpec('email', 'E-mail', keyboard: TextInputType.emailAddress),
      TextSpec('phone', 'Phone', keyboard: TextInputType.phone),
      TextSpec('address', 'Billing address', lines: 3),
      TextSpec('taxId', 'Tax ID / GSTIN'),
      IntSpec('paymentTermsDays', 'Payment terms', min: 0, max: 365, suffix: 'days'),
      TextSpec('maintenanceTerms', 'Maintenance agreement & responsibilities', lines: 4, maxLength: 20000, hint: 'Hosting paid by client, domain renewed by me, 2 h/month support…'),
      BoolSpec('isActive', 'Active client'),
      TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.quotation: FormDefinition(
    title: 'quotation',
    defaults: () => {'status': 'draft', 'currency': 'INR', 'issuedOn': _today()},
    validate: (d) => d.date('validUntil') != null && d.date('issuedOn') != null && d.date('validUntil')!.isBefore(d.date('issuedOn')!) ? {'validUntil': 'Must be on or after the issue date'} : const {},
    fields: const [
      RefSpec('clientId', 'Client', EntityType.client, required: true),
      RefSpec('projectId', 'Project', EntityType.project),
      TextSpec('number', 'Number', required: true),
      TextSpec('title', 'Title', hint: 'Website redesign'),
      DateSpec('issuedOn', 'Issued', required: true),
      DateSpec('validUntil', 'Valid until'),
      EnumSpec('status', 'Status', ['draft', 'sent', 'accepted', 'rejected']),
      TextSpec('terms', 'Scope, requirements & terms', lines: 6, maxLength: 20000),
    ],
  ),
  EntityType.invoice: FormDefinition(
    title: 'invoice',
    defaults: () => {'status': 'draft', 'currency': 'INR', 'issuedOn': _today(), 'dueOn': _today()},
    validate: (d) => d.date('dueOn') != null && d.date('issuedOn') != null && d.date('dueOn')!.isBefore(d.date('issuedOn')!) ? {'dueOn': 'Must be on or after the issue date'} : const {},
    fields: const [
      RefSpec('clientId', 'Client', EntityType.client, required: true),
      RefSpec('projectId', 'Project', EntityType.project),
      TextSpec('number', 'Number', required: true),
      DateSpec('issuedOn', 'Issued', required: true),
      DateSpec('dueOn', 'Due', required: true),
      EnumSpec('status', 'Status', ['draft', 'sent', 'cancelled']),
      TextSpec('notes', 'Notes & payment instructions', lines: 4),
    ],
  ),
  EntityType.billingLine: FormDefinition(
    title: 'line',
    defaults: () => {'quantity': '1', 'taxPercent': '18', 'sortOrder': 0},
    prepare: (d) => {...d, 'quantity': formatQuantity(d.integer('quantityMilli', 1000)), 'taxPercent': (d.integer('taxRateBps') / 100).toString().replaceFirst(RegExp(r'\.0$'), '')},
    validate: (d) {
      final q = parseQuantityMilli(d.str('quantity'));
      final t = double.tryParse(d.str('taxPercent', '0').replaceAll(',', '.'));
      return {
        if (q == null || q <= 0) 'quantity': 'Enter a positive quantity, e.g. 1.5',
        if (t == null || t < 0 || t > 100) 'taxPercent': 'Enter 0–100',
      };
    },
    beforeSave: (d) {
      final out = Json.of(d)..remove('quantity')..remove('taxPercent');
      return {
        ...out,
        'quantityMilli': parseQuantityMilli(d.str('quantity')) ?? 1000,
        'taxRateBps': ((double.tryParse(d.str('taxPercent', '0').replaceAll(',', '.')) ?? 0) * 100).round(),
      };
    },
    fields: const [
      TextSpec('description', 'Description', required: true, hint: 'Development – 10 h'),
      TextSpec('quantity', 'Quantity', required: true, keyboard: TextInputType.numberWithOptions(decimal: true)),
      MoneySpec('unitPriceMinor', 'Rate', required: true, allowNegative: true, helper: 'Negative for a discount'),
      TextSpec('taxPercent', 'Tax %', keyboard: TextInputType.numberWithOptions(decimal: true), helper: 'GST 18 → 18'),
    ],
  ),
  EntityType.paymentMilestone: FormDefinition(
    title: 'payment milestone',
    defaults: () => {'status': 'pending'},
    fields: const [
      RefSpec('clientId', 'Client', EntityType.client, required: true),
      RefSpec('projectId', 'Project', EntityType.project),
      TextSpec('title', 'Milestone', required: true, hint: 'Advance (30 %)'),
      MoneySpec('amountMinor', 'Amount', required: true),
      DateSpec('dueOn', 'Due'),
      EnumSpec('status', 'Status', ['pending', 'invoiced', 'paid']),
    ],
  ),
  EntityType.invoicePayment: FormDefinition(
    title: 'payment',
    defaults: () => {'receivedOn': _today()},
    fields: const [
      RefSpec('invoiceId', 'Invoice', EntityType.invoice, required: true, display: _invoiceLabel),
      MoneySpec('amountMinor', 'Amount', required: true),
      DateSpec('receivedOn', 'Received on', required: true),
      RefSpec('accountId', 'Received in', EntityType.financialAccount, required: true),
      TextSpec('method', 'Method'),
      TextSpec('reference', 'Reference'),
    ],
  ),
  EntityType.codeSnippet: FormDefinition(
    title: 'snippet',
    defaults: () => {'language': 'csharp', 'isFavorite': false},
    fields: const [
      TextSpec('title', 'Title', required: true, maxLength: 200),
      TextSpec('description', 'Description', lines: 2),
      EnumSpec('language', 'Language', snippetLanguages, labels: snippetLanguageLabels),
      TextSpec('category', 'Category', hint: 'Auth, Data access, Deployment…'),
      TextSpec('tags', 'Tags', hint: 'comma separated'),
      TextSpec('usageExample', 'Usage example', lines: 4, maxLength: 20000),
      RefSpec('projectId', 'Related project', EntityType.project),
      BoolSpec('isFavorite', 'Favourite'),
    ],
  ),
  EntityType.snippetFile: FormDefinition(
    title: 'file',
    defaults: () => {'sortOrder': 0, 'content': ''},
    fields: const [
      RefSpec('snippetId', 'Snippet', EntityType.codeSnippet, required: true),
      TextSpec('fileName', 'File name', required: true, hint: 'Retry.cs'),
      EnumSpec('language', 'Language (if different)', snippetLanguages, required: false, labels: snippetLanguageLabels),
      TextSpec('content', 'Code', lines: 16, maxLength: 200000, helper: 'Stored as text only – never run. Keep secrets out.'),
    ],
  ),
  EntityType.workJournalEntry: FormDefinition(
    title: 'journal entry',
    defaults: () => {'date': _today(), 'entryType': 'activity'},
    fields: const [
      DateSpec('date', 'Date', required: true),
      EnumSpec('entryType', 'Type', ['activity', 'issueResolved', 'assignment', 'responsibility', 'achievement', 'learning', 'feedback']),
      TextSpec('title', 'Summary', required: true, maxLength: 200),
      TextSpec('details', 'Details', lines: 5),
      TextSpec('impact', 'Impact / outcome', lines: 2),
      RefSpec('projectId', 'Project', EntityType.project),
      RefSpec('employmentId', 'Employment', EntityType.employment, display: _employmentLabel),
      TextSpec('tags', 'Tags', hint: 'comma separated'),
    ],
  ),
  EntityType.employment: FormDefinition(
    title: 'employment',
    defaults: () => {'employmentType': 'fullTime', 'startDate': _today(), 'isCurrent': true},
    validate: (d) => d.flag('isCurrent') && d['endDate'] != null ? {'endDate': 'Current employment has no end date'} : {},
    fields: [
      const TextSpec('companyName', 'Company', required: true),
      const TextSpec('role', 'Role', required: true),
      const EnumSpec('employmentType', 'Type', ['fullTime', 'partTime', 'contract', 'internship', 'freelance']),
      const DateSpec('startDate', 'Joined', required: true),
      const BoolSpec('isCurrent', 'Current job'),
      DateSpec('endDate', 'Left on', visibleWhen: (d) => !d.flag('isCurrent')),
      const TextSpec('location', 'Location'),
      const TextSpec('notes', 'Notes', lines: 2),
    ],
  ),
  EntityType.salaryRecord: FormDefinition(
    title: 'salary record',
    defaults: () => {'kind': 'revision', 'effectiveDate': _today(), 'currency': 'INR'},
    fields: [
      const RefSpec('employmentId', 'Employment', EntityType.employment, required: true, display: _employmentLabel),
      const EnumSpec('kind', 'Kind', ['joining', 'revision', 'promotion', 'bonus', 'incentive', 'payout']),
      const DateSpec('effectiveDate', 'Effective date', required: true),
      const TextSpec('title', 'Designation'),
      MoneySpec('annualCtcMinor', 'Annual CTC', visibleWhen: (d) => const {'joining', 'revision', 'promotion'}.contains(d['kind'])),
      MoneySpec('monthlyNetMinor', 'Monthly in-hand', visibleWhen: (d) => const {'joining', 'revision', 'promotion'}.contains(d['kind'])),
      MoneySpec('amountMinor', 'Amount', visibleWhen: (d) => const {'bonus', 'incentive', 'payout'}.contains(d['kind'])),
      const TextSpec('notes', 'Notes'),
    ],
  ),
  EntityType.certification: FormDefinition(
    title: 'certification',
    defaults: () => {'reminderDaysBefore': 30},
    fields: const [
      TextSpec('name', 'Certification', required: true),
      TextSpec('issuingOrganization', 'Issued by', required: true),
      TextSpec('credentialId', 'Credential ID'),
      TextSpec('credentialUrl', 'Credential URL', keyboard: TextInputType.url),
      DateSpec('issuedOn', 'Issued on'),
      DateSpec('expiresOn', 'Expires on'),
      IntSpec('reminderDaysBefore', 'Renewal reminder', min: 0, max: 365, suffix: 'days before'),
      RefSpec('skillId', 'Related skill', EntityType.skill),
    ],
  ),
  ...fitnessForms,
  ...personalForms,
};

String _employmentLabel(Json r) => '${r.str('role')} · ${r.str('companyName')}';

Json _firstOfMonth(Json d) {
  final m = d.date('month');
  if (m != null) d['month'] = AppTime.isoDate(DateTime(m.year, m.month));
  return d;
}
