import '../domain/monitoring.dart';
import '../domain/infra.dart';
import '../db/local_store.dart';
import '../domain/calculators.dart';
import '../domain/forecast.dart';
import '../domain/invest.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';

enum NotifyCategory {
  taskDeadline('Task deadlines'),
  meeting('Meetings & events'),
  shift('Office shifts'),
  cab('Scheduled cab pickup'),
  billPayment('Bill payments'),
  budget('Budget alerts'),
  emi('EMI payments'),
  subscription('Subscription renewals'),
  jobFollowUp('Job follow-ups'),
  interview('Interviews'),
  study('Study reminders'),
  goalDeadline('Goal deadlines'),
  habit('Habit reminders'),
  certification('Certification renewals'),
  general('General reminders'),
  routine('Shift routine reminders'),
  energy('Energy check-in prompts (shift start, mid-shift, end)'),
  closeOut('Shift close-out reminder'),
  forecast('Pre-shift energy forecast'),
  deployment('Scheduled deployments'),
  infrastructure('Domain, SSL, hosting renewals and backups'),
  monitoring('Website & API monitoring'),
  investments('Invest360 price alerts & SIP reminders'),
  workout('Workout reminders'),
  meals('Meal-slot reminders (slots you chose)'),
  vegDay('Saturday "veg day" note');

  /// Categories that stay off until the user switches them on.
  static const optInOnly = {energy, closeOut, forecast};

  const NotifyCategory(this.label);

  final String label;

  static NotifyCategory parse(String? s) => values.asNameMap()[s] ?? general;
}

final class NotificationPrefs {
  const NotificationPrefs({
    this.disabled = const {},
    this.enabledOptIn = const {},
    this.quietStartMinutes,
    this.quietEndMinutes,
    this.taskLeadMinutes = 30,
    this.shiftLeadMinutes = 60,
    this.offDayCloseOutMinutes = 21 * 60,
  });

  final Set<NotifyCategory> disabled;

  /// Opt-in categories ([NotifyCategory.optInOnly]) the user switched on.
  final Set<NotifyCategory> enabledOptIn;

  /// Local time (minutes after midnight) of the close-out reminder on days without a shift.
  final int offDayCloseOutMinutes;

  bool isEnabled(NotifyCategory c) => NotifyCategory.optInOnly.contains(c) ? enabledOptIn.contains(c) : !disabled.contains(c);
  final int? quietStartMinutes;
  final int? quietEndMinutes;
  final int taskLeadMinutes;
  final int shiftLeadMinutes;

  Json toJson() => {
        'disabled': disabled.map((c) => c.name).toList(),
        'optIn': enabledOptIn.map((c) => c.name).toList(),
        'offDayCloseOut': offDayCloseOutMinutes,
        'quietStart': quietStartMinutes,
        'quietEnd': quietEndMinutes,
        'taskLead': taskLeadMinutes,
        'shiftLead': shiftLeadMinutes,
      };

  factory NotificationPrefs.fromJson(Json j) => NotificationPrefs(
        disabled: ((j['disabled'] as List?) ?? const []).map((e) => NotifyCategory.parse(e as String)).toSet(),
        enabledOptIn: ((j['optIn'] as List?) ?? const []).map((e) => NotifyCategory.parse(e as String)).where(NotifyCategory.optInOnly.contains).toSet(),
        offDayCloseOutMinutes: j['offDayCloseOut'] as int? ?? 21 * 60,
        quietStartMinutes: j['quietStart'] as int?,
        quietEndMinutes: j['quietEnd'] as int?,
        taskLeadMinutes: j['taskLead'] as int? ?? 30,
        shiftLeadMinutes: j['shiftLead'] as int? ?? 60,
      );

  NotificationPrefs copyWith({
    Set<NotifyCategory>? disabled,
    Set<NotifyCategory>? enabledOptIn,
    int? quietStartMinutes,
    int? quietEndMinutes,
    int? offDayCloseOutMinutes,
    bool clearQuiet = false,
  }) =>
      NotificationPrefs(
        disabled: disabled ?? this.disabled,
        enabledOptIn: enabledOptIn ?? this.enabledOptIn,
        offDayCloseOutMinutes: offDayCloseOutMinutes ?? this.offDayCloseOutMinutes,
        quietStartMinutes: clearQuiet ? null : quietStartMinutes ?? this.quietStartMinutes,
        quietEndMinutes: clearQuiet ? null : quietEndMinutes ?? this.quietEndMinutes,
        taskLeadMinutes: taskLeadMinutes,
        shiftLeadMinutes: shiftLeadMinutes,
      );

  /// True when [localMinuteOfDay] falls inside quiet hours (which may wrap midnight).
  bool isQuiet(int localMinuteOfDay) {
    final s = quietStartMinutes;
    final e = quietEndMinutes;
    if (s == null || e == null || s == e) return false;
    return s < e ? localMinuteOfDay >= s && localMinuteOfDay < e : localMinuteOfDay >= s || localMinuteOfDay < e;
  }
}

final class PlannedNotification {
  const PlannedNotification({required this.key, required this.title, required this.body, required this.whenUtc, required this.category, this.route});

  /// Stable identity (entity + purpose) so rescheduling never duplicates notifications.
  final String key;
  final String title;
  final String body;
  final DateTime whenUtc;
  final NotifyCategory category;

  /// In-app route opened when the notification is tapped (e.g. /checkin).
  final String? route;

  int get id {
    // Explicit FNV-1a: stable across isolates, app launches and runtime versions.
    var hash = 0x811c9dc5;
    for (final unit in key.codeUnits) { hash = ((hash ^ unit) * 0x01000193) & 0xffffffff; }
    return hash & 0x7fffffff;
  }
}

/// Every entity type [planNotifications] reads – the notification service loads exactly these (checked by a test against this file).
const plannerInputTypes = [
  EntityType.routineLog, EntityType.workoutSession,
  EntityType.taskItem, EntityType.reminder, EntityType.calendarEvent, EntityType.workShift, EntityType.interview, EntityType.jobApplication,
  EntityType.subscription, EntityType.loan, EntityType.certification, EntityType.goal, EntityType.habit, EntityType.dayCloseOut,
  EntityType.planningProfile, EntityType.energyCheckIn, EntityType.healthRecord, EntityType.deployment, EntityType.infraAsset, EntityType.backupSchedule,
  EntityType.monitoredEndpoint, EntityType.monitorResult, EntityType.monitorIncident,
  EntityType.sipPlan, EntityType.instrument, EntityType.priceAlert, EntityType.pricePoint, EntityType.investmentTransaction, EntityType.researchNote,
  EntityType.dietRule,
];

/// Pure function from local data to the notifications that should be scheduled in the next [horizon].
///
/// [alertTimes] remembers when each price-alert notification was (or will be) shown, keyed by its event key: an alert fires once per
/// triggering price, so a key whose time has passed is never scheduled again; new keys are added with their scheduled time.
/// Respects disabled categories and defers anything inside quiet hours to the end of the quiet period.
List<PlannedNotification> planNotifications(Map<EntityType, List<Json>> data, NotificationPrefs prefs, DateTime nowUtc, {Duration horizon = const Duration(days: 7), Map<String, DateTime>? alertTimes}) {
  final end = nowUtc.add(horizon);
  final out = <PlannedNotification>[];

  DateTime? add(String key, String title, String body, DateTime? when, NotifyCategory category, {String? route, bool bypassQuiet = false, DateTime? expiresUtc}) {
    if (when == null || !prefs.isEnabled(category)) return null;
    var at = when.toUtc();
    if (!at.isAfter(nowUtc) || at.isAfter(end)) return null;
    final local = AppTime.local(at);
    if (!bypassQuiet && prefs.isQuiet(local.hour * 60 + local.minute)) {
      final endMin = prefs.quietEndMinutes!;
      var target = DateTime(local.year, local.month, local.day, endMin ~/ 60, endMin % 60);
      if (!target.isAfter(local)) target = target.add(const Duration(days: 1));
      at = AppTime.toUtc(target);
    }
    if (expiresUtc != null && !at.isBefore(expiresUtc)) return null;
    if (category == NotifyCategory.cab && expiresUtc != null) {
      final pickup = expiresUtc.subtract(const Duration(seconds: 1));
      body = 'Only ${pickup.difference(at).inMinutes} minutes left until your scheduled cab pickup at ${DateFmt.time(AppTime.local(pickup))}!';
    }
    out.add(PlannedNotification(key: key, title: title, body: body, whenUtc: at, category: category, route: route));
    return at;
  }

  DateTime? atLocal(DateTime? date, int hour) => date == null ? null : AppTime.toUtc(DateTime(date.year, date.month, date.day, hour));

  for (final s in data[EntityType.workShift] ?? const <Json>[]) {
    final pickup = s.utc('cabPickupUtc');
    if (pickup == null || s.flag('isDeleted') || s.flag('cabCancelled') || s['cabReminderEnabled'] == false ||
        !const {'scheduled', 'worked'}.contains(s['status'])) { continue; }
    final lead = s.integer('cabReminderMinutes', 30);
    add('cab-${s.id}', 'Scheduled cab pickup',
        'Only $lead minutes left until your scheduled cab pickup at ${DateFmt.time(AppTime.local(pickup))}!',
        ShiftSyncCalc.reminder(pickup, lead), NotifyCategory.cab, route: '/life/shifts',
        bypassQuiet: s.flag('cabQuietHoursException'), expiresUtc: pickup.add(const Duration(seconds: 1)));
  }
  for (final t in data[EntityType.taskItem] ?? const <Json>[]) {
    if (!TaskCalc.isOpen(t)) continue;
    add('task-reminder-${t.id}', t.str('title'), 'Task reminder', t.utc('reminderAtUtc'), NotifyCategory.taskDeadline);
    final due = t.utc('dueAtUtc');
    add('task-due-${t.id}', 'Due soon: ${t.str('title')}', 'Due ${due == null ? '' : DateFmt.relative(due)}', due?.subtract(Duration(minutes: prefs.taskLeadMinutes)), NotifyCategory.taskDeadline);
  }
  // Monitoring: reminders after sync for open incidents (hourly while down) and certificates expiring within 14 days.
  for (final e in data[EntityType.monitoredEndpoint] ?? const <Json>[]) {
    if (e['isEnabled'] == false) continue;
    final st = monitorStatus(e, data[EntityType.monitorResult] ?? const [], data[EntityType.monitorIncident] ?? const [], nowUtc);
    if (st.openIncident != null) {
      final next = DateTime.utc(nowUtc.year, nowUtc.month, nowUtc.day, nowUtc.hour + 1);
      add('monitor-${e.id}-down-${next.toIso8601String()}', st.state == MonitorState.stale ? '${e.str('name')} was down at the last check' : '${e.str('name')} is down', st.openIncident!.strOrNull('reason') ?? 'The last checks failed', next, NotifyCategory.monitoring, route: '/dev/monitors/${e.id}');
    }
    if (st.sslDaysLeft != null && st.sslDaysLeft! <= 14) {
      final day = AppTime.dateOnly(AppTime.local(nowUtc)).add(const Duration(days: 1));
      add('monitor-${e.id}-ssl-${AppTime.isoDate(day)}', 'SSL certificate for ${e.str('name')} ${st.sslDaysLeft! < 0 ? 'has expired' : 'expires in ${st.sslDaysLeft} day(s)'}', 'Renew it before visitors see warnings', atLocal(day, 9), NotifyCategory.monitoring, route: '/dev/monitors/${e.id}');
    }
  }
  for (final a in data[EntityType.infraAsset] ?? const <Json>[]) {
    final renewal = a.date('renewalDate');
    if ((a['status'] ?? 'active') != 'active' || renewal == null) continue;
    final lead = a.intOrNull('reminderDaysBefore') ?? 30;
    final ssl = a['kind'] == 'sslCertificate';
    final title = '${a.str('name')} ${ssl ? 'certificate expires' : 'renews'} ${DateFmt.shortDate(renewal)}';
    final body = a['autoRenew'] == true ? 'Set to auto-renew – check the payment method' : (ssl ? 'Renew the certificate before it expires' : 'Renew it before the date');
    add('infra-${a.id}-lead', title, body, atLocal(renewal.subtract(Duration(days: lead)), 9), NotifyCategory.infrastructure, route: '/dev/infra/${a.id}');
    if (lead > 3) add('infra-${a.id}-3d', title, body, atLocal(renewal.subtract(const Duration(days: 3)), 9), NotifyCategory.infrastructure, route: '/dev/infra/${a.id}');
  }
  for (final b in data[EntityType.backupSchedule] ?? const <Json>[]) {
    if (b['isActive'] == false) continue;
    final next = InfraMath.nextBackupDue(b.date('lastSucceededOn'), b['frequency'] as String? ?? 'daily');
    if (next == null) continue;
    add('backup-${b.id}', 'Backup due: ${b.str('name')}', 'Mark it done in DevDesk → Infrastructure once it succeeded', atLocal(next.add(const Duration(days: 1)), 10), NotifyCategory.infrastructure, route: '/dev/infra');
  }
  for (final d in data[EntityType.deployment] ?? const <Json>[]) {
    if ((d['status'] ?? 'planned') != 'planned') continue;
    final at = d.utc('scheduledAtUtc');
    final env = (d['environmentKind'] as String? ?? 'production');
    add('deploy-${d.id}', 'Deployment in 1 hour: ${d.str('versionName')}', 'To $env – review the pre-deployment checklist', at?.subtract(const Duration(hours: 1)), NotifyCategory.deployment, route: '/dev/deployments/${d.id}');
  }
  for (final r in data[EntityType.reminder] ?? const <Json>[]) {
    if (r.flag('isCompleted')) continue;
    add('reminder-${r.id}', r.str('title'), r.str('notes', 'Reminder'), r.utc('snoozedUntilUtc') ?? r.utc('remindAtUtc'), NotifyCategory.parse(r['category'] as String?));
  }
  final completedWorkouts = (data[EntityType.workoutSession] ?? const <Json>[]).where((w) => w['status'] == 'completed').toList();
  final completedBlocks = (data[EntityType.routineLog] ?? const <Json>[]).where((l) => l['status'] == 'done').map((l) => l['calendarEventId']).toSet();
  final completedTasks = (data[EntityType.taskItem] ?? const <Json>[]).where((t) => const {'done', 'archived'}.contains(t['status'])).map((t) => t.id).toSet();
  for (final e in data[EntityType.calendarEvent] ?? const <Json>[]) {
    if (e['linkedEntityType'] == 'WorkoutRoutine' && completedWorkouts.any((w) => w['workoutRoutineId'] == e['linkedEntityId'] && w['date'] == e['routineDate'])) continue;
    if (completedBlocks.contains(e.id) || (e['taskId'] != null && completedTasks.contains(e['taskId']))) continue;
    final start = e.utc('startUtc');
    final lead = e.intOrNull('reminderMinutesBefore');
    if (start == null || lead == null) continue;
    add('event-${e.id}', e.str('title'), 'Starts ${DateFmt.relative(start)}${e.strOrNull('location') == null ? '' : ' · ${e.str('location')}'}',
        start.subtract(Duration(minutes: lead)),
        e['routineKind'] == 'workout' && e['linkedEntityType'] != null
            ? NotifyCategory.workout
            : e['routineKind'] == 'meal' && e['linkedEntityType'] == 'MealSlot'
                ? NotifyCategory.meals
                : e['routineItemId'] != null
                    ? NotifyCategory.routine
                    : e['eventType'] == 'interview'
                        ? NotifyCategory.interview
                        : NotifyCategory.meeting,
        route: e['routineKind'] == 'workout' && e['linkedEntityType'] == 'WorkoutRoutine'
            ? '/life/fitness/routines/${e['linkedEntityId']}'
            : e['linkedEntityType'] == 'MealSlot'
                ? '/life/diet'
                : null);
  }
  // Saturday-morning "veg day" note when a diet rule forbids food classes that day.
  for (final r in data[EntityType.dietRule] ?? const <Json>[]) {
    if (r['isActive'] == false) continue;
    const days = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];
    final weekday = days.indexOf(r.str('dayOfWeek')) + 1;
    if (weekday == 0) continue;
    final today = AppTime.dateOnly(AppTime.local(nowUtc));
    for (var i = 0; i <= 7; i++) {
      final d = today.add(Duration(days: i));
      if (d.weekday != weekday) continue;
      final eggs = r['treatEggAsNonVeg'] != false && r.str('forbiddenClasses').contains('nonVeg');
      add('vegday-${r.id}-${AppTime.isoDate(d)}', 'Veg day today', 'Your plan skips ${eggs ? 'non-veg and eggs' : 'non-veg'} today – today’s plate is already vegetarian.',
          atLocal(d, 8), NotifyCategory.vegDay, route: '/life/diet');
    }
  }
  for (final s in data[EntityType.workShift] ?? const <Json>[]) {
    if (s['status'] != 'scheduled') continue;
    final start = s.utc('startUtc');
    if (start == null) continue;
    add('shift-${s.id}', 'Shift starts at ${DateFmt.time(AppTime.local(start))}', 'Time to get ready for work', start.subtract(Duration(minutes: prefs.shiftLeadMinutes)), NotifyCategory.shift);
    final endUtc = s.utc('endUtc');
    if (endUtc != null && endUtc.difference(start).inHours >= 6) {
      add('shift-break-${s.id}', 'Take a break', 'You are halfway through your shift', start.add(endUtc.difference(start) ~/ 2), NotifyCategory.shift);
    }
    if (endUtc != null) {
      // Opt-in two-tap energy prompts: tap the notification, tap a level.
      String r(String ctx) => '/checkin?ctx=$ctx&shift=${s.id}';
      final mid = start.add(endUtc.difference(start) ~/ 2).add(const Duration(minutes: 5));
      add('energy-start-${s.id}', 'Energy check-in', 'Shift starting – how is your energy?', start.add(const Duration(minutes: 15)), NotifyCategory.energy, route: r('shiftStart'));
      add('energy-mid-${s.id}', 'Energy check-in', 'Halfway through – how is your energy?', mid, NotifyCategory.energy, route: r('midShift'));
      // Opt-in pre-shift forecast for shifts in the next 36 h (recomputed whenever data changes).
      if (start.difference(nowUtc).inHours < 36) {
        final f = EnergyForecast.forShift(s, data[EntityType.workShift] ?? const [], data[EntityType.healthRecord] ?? const [], data[EntityType.energyCheckIn] ?? const [],
            (data[EntityType.planningProfile] ?? const <Json>[]).firstOrNull?.intOrNull('sleepTargetMinutes') ?? Planning.defaultSleepTarget, AppTime.dateOnly(AppTime.local(nowUtc)));
        final why = f.reasons.where((x) => x.points != 0).map((x) => x.text).take(2).join(' · ');
        add('forecast-${s.id}', 'Energy forecast: ${f.level.label.toLowerCase()}', why.isEmpty ? 'Tap to see why' : why, start.subtract(const Duration(minutes: 90)), NotifyCategory.forecast,
            route: '/forecast');
      }
      add('energy-end-${s.id}', 'Energy check-in', 'Shift ending – how is your energy?', endUtc.subtract(const Duration(minutes: 10)), NotifyCategory.energy, route: r('shiftEnd'));
    }
  }
  final closedOut = {for (final c in data[EntityType.dayCloseOut] ?? const <Json>[]) c['date']};
  final shiftDays = <String>{};
  for (final s in data[EntityType.workShift] ?? const <Json>[]) {
    if (s['status'] != 'scheduled' && s['status'] != 'worked') continue;
    shiftDays.add(s.str('shiftDate'));
    if (closedOut.contains(s['shiftDate'])) continue;
    add('closeout-${s.id}', 'Close out your shift', 'Expenses, plan check and energy – about 30 seconds', s.utc('endUtc')?.add(const Duration(minutes: 20)), NotifyCategory.closeOut,
        route: '/closeout?date=${s['shiftDate']}');
  }
  for (var d = 0; d < 7; d++) {
    final day = AppTime.today().add(Duration(days: d));
    final iso = AppTime.isoDate(day);
    if (shiftDays.contains(iso) || closedOut.contains(iso)) continue;
    final m = prefs.offDayCloseOutMinutes;
    add('closeout-$iso', 'Close out your day', 'Expenses, plan check and energy – about 30 seconds', AppTime.toUtc(DateTime(day.year, day.month, day.day, m ~/ 60, m % 60)), NotifyCategory.closeOut,
        route: '/closeout?date=$iso');
  }
  for (final i in data[EntityType.interview] ?? const <Json>[]) {
    if (i['outcome'] != 'pending') continue;
    final at = i.utc('scheduledAtUtc');
    add('interview-day-${i.id}', 'Interview tomorrow: ${i.str('roundName')}', 'Review your preparation notes', at?.subtract(const Duration(days: 1)), NotifyCategory.interview);
    add('interview-hour-${i.id}', 'Interview in 1 hour: ${i.str('roundName')}', i.strOrNull('meetingLink') ?? 'Good luck!', at?.subtract(const Duration(hours: 1)), NotifyCategory.interview);
  }
  for (final a in data[EntityType.jobApplication] ?? const <Json>[]) {
    add('followup-${a.id}', 'Follow up: ${a.str('jobTitle')}', 'Check in with the recruiter', a.utc('followUpAtUtc'), NotifyCategory.jobFollowUp);
  }
  for (final s in data[EntityType.subscription] ?? const <Json>[]) {
    if (s['status'] != 'active') continue;
    final renewal = s.date('nextRenewalDate');
    final before = renewal?.subtract(Duration(days: s.integer('reminderDaysBefore', 3)));
    final recharge = s['kind'] == 'recharge';
    add('sub-${s.id}-${s['nextRenewalDate']}', '${s.str('name')} ${recharge ? 'recharge due' : 'renews'} ${renewal == null ? '' : DateFmt.shortDate(renewal)}',
        recharge ? '${MoneyFmt.format(s.integer('amountMinor'))} · predicted from your last recharge and plan validity' : MoneyFmt.format(s.integer('amountMinor')),
        atLocal(before, 9), NotifyCategory.subscription, route: recharge ? '/finance/safe-to-spend' : null);
  }
  for (final l in data[EntityType.loan] ?? const <Json>[]) {
    final day = l.intOrNull('emiDayOfMonth');
    if (l['status'] != 'active' || day == null) continue;
    final local = AppTime.local(nowUtc);
    for (final monthOffset in [0, 1]) {
      final m = DateTime(local.year, local.month + monthOffset);
      final lastDay = DateTime(m.year, m.month + 1, 0).day;
      final due = DateTime(m.year, m.month, day > lastDay ? lastDay : day);
      add('emi-${l.id}-${AppTime.isoDate(due)}', 'EMI due: ${l.str('name')}', MoneyFmt.format(l.integer('emiAmountMinor')), atLocal(due.subtract(const Duration(days: 1)), 9), NotifyCategory.emi);
    }
  }
  for (final c in data[EntityType.certification] ?? const <Json>[]) {
    final exp = c.date('expiresOn');
    add('cert-${c.id}-${c['expiresOn']}', 'Renew ${c.str('name')}', 'Expires ${exp == null ? '' : DateFmt.date(exp)}', atLocal(exp?.subtract(Duration(days: c.integer('reminderDaysBefore', 30))), 10), NotifyCategory.certification);
  }
  for (final g in data[EntityType.goal] ?? const <Json>[]) {
    if (g['status'] == 'completed' || g['status'] == 'abandoned') continue;
    add('goal-${g.id}', 'Goal deadline in 3 days', g.str('title'), atLocal(g.date('targetDate')?.subtract(const Duration(days: 3)), 9), NotifyCategory.goalDeadline);
  }
  final todayLocal = AppTime.today();
  for (final h in data[EntityType.habit] ?? const <Json>[]) {
    final time = h.strOrNull('reminderTime');
    if (h.flag('isArchived') || time == null) continue;
    final p = time.split(':');
    for (var d = 0; d < 7; d++) {
      final day = todayLocal.add(Duration(days: d));
      if (!HabitCalc.isScheduled(h, day)) continue;
      add('habit-${h.id}-${AppTime.isoDate(day)}', h.str('name'), 'Keep your streak going', AppTime.toUtc(DateTime(day.year, day.month, day.day, int.parse(p[0]), int.parse(p[1]))), NotifyCategory.habit);
    }
  }

  // Invest360: SIP instalment the day before at 9:00; price alerts once per triggering price (shown shortly after the price arrives).
  final instruments = {for (final i in data[EntityType.instrument] ?? const <Json>[]) i.id: i};
  for (final p in data[EntityType.sipPlan] ?? const <Json>[]) {
    final next = InvestMath.nextSipDate(p, AppTime.dateOnly(AppTime.local(nowUtc)).add(const Duration(days: 1)));
    if (next == null) continue;
    add('sip-${p.id}-${AppTime.isoDate(next)}', 'SIP tomorrow: ${instruments[p['instrumentId']]?.str('name') ?? 'SIP'}',
        '${MoneyFmt.format(InvestMath.sipAmountOn(p, next))} – keep the debit account funded', atLocal(next.subtract(const Duration(days: 1)), 9), NotifyCategory.investments, route: '/invest/sips');
  }
  // Research journal: a reminder on the review date of each open thesis.
  for (final n in data[EntityType.researchNote] ?? const <Json>[]) {
    if (!JournalMath.isOpen(n.strOrNull('decision'))) continue;
    final due = JournalMath.nextReview(n);
    add('journal-${n.id}-${AppTime.isoDate(due)}', 'Review your thesis: ${instruments[n['instrumentId']]?.str('name') ?? n.str('title', 'research note')}',
        'Has anything you listed under "reconsider if" happened?', atLocal(due, 10), NotifyCategory.investments, route: '/invest/journal/${n.id}');
  }
  // Monthly portfolio review on the 1st at 10:00 while there are investment transactions.
  if ((data[EntityType.investmentTransaction] ?? const <Json>[]).isNotEmpty) {
    final local = AppTime.local(nowUtc);
    for (final m in [DateTime(local.year, local.month + 1), if (local.day == 1 && local.hour < 10) DateTime(local.year, local.month)]) {
      add('invest-review-${AppTime.isoDate(m)}', 'Monthly portfolio review', 'Check prices are current, SIPs were debited and holdings still match your plan', atLocal(m, 10), NotifyCategory.investments, route: '/invest');
    }
  }
  if (alertTimes != null) {
    for (final (a, ev) in AlertMath.states(data[EntityType.priceAlert] ?? const [], data[EntityType.pricePoint] ?? const [])) {
      if (!ev.fired) continue;
      final key = AlertMath.eventKey(a.id, ev.latest!);
      final known = alertTimes[key];
      if (known != null && !known.isAfter(nowUtc)) continue; // already shown
      final name = instruments[a['instrumentId']]?.str('name') ?? 'Instrument';
      final at = add(key, '$name ${AlertMath.describe(a)}', '${InvestMath.formatPrice(ev.latest!.integer('priceE4'))} (${ev.latest!.str('source')}, ${ev.latest!.str('priceDate')}) – a research alert, not advice',
          known ?? nowUtc.add(const Duration(seconds: 30)), NotifyCategory.investments, route: '/invest/alerts');
      if (at != null) alertTimes[key] = at;
    }
  }

  out.sort((a, b) => a.whenUtc.compareTo(b.whenUtc));
  return out.take(60).toList(); // stay well under OS limits for pending alarms
}
