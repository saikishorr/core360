import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../theme/tokens.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'adherence.dart';
import 'calculators.dart';
import 'insight_math.dart';
import 'insights.dart';
import 'routine.dart';
import 'signals_model.dart';
import 'snapshot.dart';
import 'wellbeing.dart';

/// Shift-worker insights (energy, sleep, screen time, study, weight, food budget, interruptions, subscriptions).
/// Each needs a minimum number of data points, explains its data, and its action applies only on approval.
/// Mirrors backend Application/Intelligence/ShiftWorkRules.cs (maths in insight_math.dart ⇔ InsightMath.cs).
List<LocalInsight> shiftWorkInsights(DataSnapshot s, DateTime nowUtc) {
  final out = <LocalInsight>[];
  final now = AppTime.local(nowUtc);
  final today = AppTime.dateOnly(now);
  final week = '${today.year}-w${((today.difference(DateTime(today.year)).inDays) ~/ 7) + 1}';
  String avg(int tenths) => (tenths / 10).toStringAsFixed(1);
  DateTime localDate(DateTime utc) => AppTime.dateOnly(AppTime.local(utc));

  final checkIns = s[EntityType.energyCheckIn].where((c) => c.utc('atUtc') != null && nowUtc.difference(c.utc('atUtc')!).inDays < 28).toList();
  final sleepByDate = <String, int>{};
  for (final r in s[EntityType.healthRecord].where((r) => r['metric'] == 'sleep' && r['value'] is num)) {
    sleepByDate[r.str('date')] = (r['value'] as num).toInt();
  }

  // Next planned sleep / study block, used by suggested reminders.
  Json? nextBlock(String kind) => (s[EntityType.calendarEvent].where((e) => e['routineKind'] == kind && (e.utc('startUtc')?.isAfter(nowUtc) ?? false)).toList()
        ..sort((a, b) => a.str('startUtc').compareTo(b.str('startUtc'))))
      .firstOrNull;
  Json reminder(String title, DateTime at, String category, {String? notes}) => {
        'title': title,
        'remindAtUtc': AppTime.isoUtc(at.isBefore(nowUtc) ? nowUtc.add(const Duration(hours: 1)) : at),
        'category': category,
        'isCompleted': false,
        'notes': ?notes,
      };
  DateTime tomorrowAt(int hour, [int minute = 0]) => AppTime.toUtc(DateTime(today.year, today.month, today.day + 1, hour, minute));
  final sleepBlock = nextBlock('sleep');
  final windDownAt = sleepBlock == null ? tomorrowAt(22) : sleepBlock.utc('startUtc')!.subtract(const Duration(minutes: 30));

  // 1. Lower energy after short sleep.
  final sleepPoints = [
    for (final c in checkIns)
      if (sleepByDate[AppTime.isoDate(localDate(c.utc('atUtc')!))] case final minutes?) (minutes < 360, c.integer('level')),
  ];
  final bySleep = InsightMath.compareEnergy(sleepPoints);
  if (bySleep.fires) {
    out.add(LocalInsight(
      key: 'energy-sleep-$week',
      module: AppModule.life,
      level: InsightLevel.suggestion,
      title: 'Lower energy after short sleep',
      explanation: 'Last 4 weeks: after less than 6 h of sleep your energy averaged ${avg(bySleep.conditionAvgTenths)}/5 (${bySleep.conditionCount} check-ins), '
          'after longer sleep ${avg(bySleep.otherAvgTenths)}/5 (${bySleep.otherCount} check-ins).',
      route: '/life/health',
      action: SuggestedAction('Remind me to wind down before my next sleep', EntityType.reminder, reminder('Wind down – protect your sleep', windDownAt, 'routine')),
    ));
  }

  // 2. Lower energy on shifts after a short recovery gap or a big change in start time.
  final shifts = s[EntityType.workShift].where(RoutinePlanner.isActiveShift).where((x) => x.utc('startUtc') != null).toList()..sort((a, b) => a.str('startUtc').compareTo(b.str('startUtc')));
  final templates = s[EntityType.routineTemplate];
  final changed = <String, bool>{};
  for (var i = 1; i < shifts.length; i++) {
    final prev = shifts[i - 1];
    final next = shifts[i];
    final gap = next.utc('startUtc')!.difference(prev.utc('endUtc')!).inMinutes;
    final t = RoutinePlanner.resolve(templates, next);
    final shortGap = gap < 24 * 60 && t != null && gap - t.integer('recoveryBufferMinutes', 120) < t.integer('minSleepMinutes', 420);
    final a = AppTime.local(prev.utc('startUtc')!);
    final b = AppTime.local(next.utc('startUtc')!);
    final diff = ((a.hour * 60 + a.minute) - (b.hour * 60 + b.minute)).abs();
    changed[next.id] = shortGap || (diff < 720 ? diff : 1440 - diff) >= 240;
  }
  final byShift = InsightMath.compareEnergy([
    for (final c in checkIns)
      if (changed[c['workShiftId']] case final cond?) (cond, c.integer('level')),
  ]);
  if (byShift.fires) {
    out.add(LocalInsight(
      key: 'energy-shift-$week',
      module: AppModule.life,
      level: InsightLevel.suggestion,
      title: 'Shift changes are draining your energy',
      explanation: 'On shifts after a short recovery gap or a start-time change of 4 h or more your energy averaged ${avg(byShift.conditionAvgTenths)}/5 '
          '(${byShift.conditionCount} check-ins) vs ${avg(byShift.otherAvgTenths)}/5 on other shifts (${byShift.otherCount}).',
      route: '/life/routines',
      action: SuggestedAction('Remind me to wind down before my next sleep', EntityType.reminder, reminder('Wind down – shift change ahead', windDownAt, 'routine')),
    ));
  }

  // 3. Late-night screen time followed by lower next-shift energy.
  final signalDays = {for (final d in s[EntityType.signalDay]) d.str('date'): d};
  final byScreen = InsightMath.compareEnergy([
    for (final c in checkIns)
      if (signalDays[AppTime.isoDate(localDate(c.utc('atUtc')!))]?.intOrNull('lateNightScreenMinutes') case final late?) (late >= 30, c.integer('level')),
  ]);
  if (byScreen.fires) {
    out.add(LocalInsight(
      key: 'late-screen-$week',
      module: AppModule.life,
      level: InsightLevel.suggestion,
      title: 'Late-night screen time, lower energy next day',
      explanation: 'After 30+ minutes on your phone in the hour before planned sleep your energy averaged ${avg(byScreen.conditionAvgTenths)}/5 '
          '(${byScreen.conditionCount} check-ins), otherwise ${avg(byScreen.otherAvgTenths)}/5 (${byScreen.otherCount}).',
      route: '/settings/signals/data',
      action: SuggestedAction('Remind me to put the phone down an hour before sleep', EntityType.reminder,
          reminder('Phone down – sleep in an hour', windDownAt.subtract(const Duration(minutes: 30)), 'routine')),
    ));
  }

  // 4. Routine drift: confirmed sleep vs planned sleep over the last 7 days.
  final plannedSleep = s[EntityType.calendarEvent].where((e) => e['routineKind'] == 'sleep' && e.utc('startUtc') != null).toList();
  final pairs = <(DateTime, DateTime, DateTime, DateTime)>[];
  for (final r in s[EntityType.healthRecord].where((r) => r['metric'] == 'sleep' && r.utc('startUtc') != null && r.utc('endUtc') != null)) {
    final a = r.utc('startUtc')!;
    final b = r.utc('endUtc')!;
    if (nowUtc.difference(b).inDays >= 7) continue;
    Json? best;
    var bestScore = 1 << 30;
    for (final p in plannedSleep) {
      final score = p.utc('startUtc')!.difference(a).inMinutes.abs();
      if (score <= 6 * 60 && score < bestScore) {
        best = p;
        bestScore = score;
      }
    }
    if (best != null) pairs.add((best.utc('startUtc')!, best.utc('endUtc')!, a, b));
  }
  final drift = InsightMath.sleepDrift(pairs);
  if (drift.fires) {
    String rel(int m) => m == 0 ? 'on time' : '${DateFmt.duration(m.abs())} ${m > 0 ? 'later' : 'earlier'}';
    out.add(LocalInsight(
      key: 'routine-drift-$week',
      module: AppModule.life,
      level: InsightLevel.suggestion,
      title: 'Your sleep is drifting from your plan',
      explanation: 'Over ${drift.pairs} nights this week you fell asleep ${rel(drift.avgStartDeltaMinutes)} and woke ${rel(drift.avgWakeDeltaMinutes)} than planned on average.',
      route: '/life/routines',
      action: SuggestedAction('Remind me to start winding down', EntityType.reminder, reminder('Start winding down', windDownAt, 'routine')),
    ));
  }

  // 5. Distraction during study blocks, and study hours below plan.
  final lastWeek = [for (var i = 0; i < 7; i++) signalDays[AppTime.isoDate(today.subtract(Duration(days: i)))]].whereType<Json>().where((d) => d['distractionDuringStudyMinutes'] != null).toList();
  final distraction = lastWeek.fold(0, (a, d) => a + d.integer('distractionDuringStudyMinutes'));
  final doom = lastWeek.fold(0, (a, d) => a + d.integer('doomscrollSessions'));
  final studyBlock = nextBlock('study');
  if (lastWeek.length >= 3 && distraction >= 60) {
    out.add(LocalInsight(
      key: 'study-distraction-$week',
      module: AppModule.career,
      level: InsightLevel.suggestion,
      title: 'Distraction apps during study blocks',
      explanation: '${DateFmt.duration(distraction)} in your distraction apps during study blocks over ${lastWeek.length} days'
          '${doom > 0 ? ', including $doom unbroken session(s) of 30+ minutes' : ''}.',
      route: '/settings/signals/data',
      action: studyBlock == null
          ? null
          : SuggestedAction('Remind me to put distractions away before the next study block', EntityType.reminder,
              reminder('Study block – put distraction apps away', studyBlock.utc('startUtc')!.subtract(const Duration(minutes: 5)), 'study')),
    ));
  }
  final adherence = Adherence.fromSnapshot(s, today.subtract(const Duration(days: 6)), today);
  final studyLogs = s[EntityType.routineLog].where((l) => l['kind'] == 'study' && (l.date('date')?.isAfter(today.subtract(const Duration(days: 7))) ?? false)).length;
  if (adherence.studyPlannedMinutes >= 120 && studyLogs >= 2 && adherence.studyActualMinutes * 10 < adherence.studyPlannedMinutes * 7) {
    final offDay = [for (var i = 1; i <= 7; i++) today.add(Duration(days: i))].where((d) => !shifts.any((x) => x['shiftDate'] == AppTime.isoDate(d))).firstOrNull ?? today.add(const Duration(days: 1));
    final start = AppTime.toUtc(DateTime(offDay.year, offDay.month, offDay.day, 10));
    out.add(LocalInsight(
      key: 'study-below-plan-$week',
      module: AppModule.career,
      level: InsightLevel.suggestion,
      title: 'Study time is below your plan',
      explanation: 'Last 7 days: ${DateFmt.duration(adherence.studyActualMinutes)} studied of ${DateFmt.duration(adherence.studyPlannedMinutes)} planned ($studyLogs study items logged).',
      route: '/reports',
      action: SuggestedAction('Add a 60-min catch-up study block on ${DateFmt.day(offDay)}', EntityType.calendarEvent, {
        'title': 'Catch-up study',
        'eventType': 'study',
        'startUtc': AppTime.isoUtc(start),
        'endUtc': AppTime.isoUtc(start.add(const Duration(hours: 1))),
        'allDay': false,
        'reminderMinutesBefore': 15,
      }),
    ));
  }

  // 6. Weight trend flat for 3+ weeks with an active weight goal.
  final goal = WeightTrend.activeGoal(s);
  if (goal != null) {
    final readings = WeightTrend.readings(s[EntityType.healthRecord]);
    final t = WeightTrend.compute(readings, today, (goal['targetValue'] as num).toDouble());
    final inWindow = readings.where((r) => today.difference(r.$1).inDays < WeightTrend.windowDays).length;
    if (t != null && !t.reached && t.spanDays >= 21 && inWindow >= 3 && t.ratePerWeek.abs() < 0.1) {
      out.add(LocalInsight(
        key: 'weight-flat-${goal.id}-$week',
        module: AppModule.life,
        level: InsightLevel.info,
        title: 'Weight has been flat for ${t.spanDays ~/ 7} weeks',
        explanation: '$inWindow readings over ${t.spanDays} days: ${t.current.toStringAsFixed(1)} kg now, ${t.ratePerWeek.toStringAsFixed(2)} kg/week, target ${(goal['targetValue'] as num).toStringAsFixed(1)} kg.',
        route: '/life/health',
        action: SuggestedAction('Add a task to review meals and activity', EntityType.taskItem, {
          'title': 'Review meals and activity for "${goal.str('title')}"',
          'status': 'todo',
          'priority': 'medium',
          'kind': 'task',
          'category': 'Health',
          'goalId': goal.id,
          'dueAtUtc': AppTime.isoUtc(tomorrowAt(19)),
          'sortOrder': 0,
        }),
      ));
    }
  }

  // 7. Food spending pace that will exceed the food budget this month.
  final food = s[EntityType.financialCategory].where((c) => c['kind'] == 'expense' && c['name'] == 'Food & Dining').firstOrNull;
  if (food != null && today.day >= 5) {
    final totals = FinanceCalc.month(s[EntityType.transaction], today.year, today.month);
    final budget = FinanceCalc.budgets(s[EntityType.budget], totals, today).where((b) => b.budget['categoryId'] == food.id).firstOrNull;
    final spent = totals.byCategory[food.id] ?? 0;
    final daysInMonth = DateTime(today.year, today.month + 1, 0).day;
    if (budget != null && spent > 0 && spent <= budget.limit) {
      final pace = InsightMath.foodPace(spent, budget.limit, today.day, daysInMonth);
      if (pace.willExceed) {
        out.add(LocalInsight(
          key: 'food-pace-${today.year}-${today.month}',
          module: AppModule.finance,
          level: InsightLevel.warning,
          title: 'Food spending is on pace to pass your budget',
          explanation: '${MoneyFmt.format(spent)} spent on food in ${today.day} days; at this pace about ${MoneyFmt.format(pace.projectedMinor)} by month end '
              'against a ${MoneyFmt.format(budget.limit)} budget. To stay within it: ${MoneyFmt.format(pace.remainingPerDayMinor)}/day for ${pace.daysLeft} days.',
          route: '/finance/budgets',
          action: SuggestedAction('Remind me of my daily food allowance tomorrow', EntityType.reminder,
              reminder('Food budget: ${MoneyFmt.format(pace.remainingPerDayMinor)}/day left', tomorrowAt(12), 'budget')),
        ));
      }
    }
  }

  // 8. Interruption peaks during study or sleep windows.
  final protectedDays = <(List<int>, Set<int>)>[];
  for (var i = 0; i < 7; i++) {
    final d = today.subtract(Duration(days: i));
    final counts = SignalModel.hourly(signalDays[AppTime.isoDate(d)]);
    if (counts == null) continue;
    final hours = <int>{};
    for (final e in s[EntityType.calendarEvent].where((e) => e['routineKind'] == 'study' || e['routineKind'] == 'sleep')) {
      final a = e.utc('startUtc');
      final b = e.utc('endUtc');
      if (a == null || b == null) continue;
      for (var t = a; t.isBefore(b); t = t.add(const Duration(hours: 1))) {
        final l = AppTime.local(t);
        if (AppTime.sameDay(l, d)) hours.add(l.hour);
      }
    }
    if (!s[EntityType.calendarEvent].any((e) => e['routineKind'] == 'sleep')) hours.addAll(const [0, 1, 2, 3, 4, 5, 6]);
    protectedDays.add((counts, hours));
  }
  final peaks = InsightMath.interruptionPeaks(protectedDays);
  if (peaks.fires) {
    final block = studyBlock ?? sleepBlock;
    out.add(LocalInsight(
      key: 'interruptions-$week',
      module: AppModule.life,
      level: InsightLevel.suggestion,
      title: 'Notifications peak during your study and sleep time',
      explanation: 'Over ${peaks.days} days: ${avg(peaks.protectedAvgTenths)} notifications per hour during study/sleep windows vs ${avg(peaks.otherAvgTenths)} the rest of the day; '
          'busiest at ${peaks.peakHour.toString().padLeft(2, '0')}:00.',
      route: '/settings/signals/data',
      action: block == null
          ? null
          : SuggestedAction('Remind me to turn on Do Not Disturb', EntityType.reminder,
              reminder('Turn on Do Not Disturb', block.utc('startUtc')!.subtract(const Duration(minutes: 5)), 'routine')),
    ));
  }

  // 9. Repeated similar payments to one merchant → subscription.
  final subs = {for (final x in s[EntityType.subscription]) InsightMath.merchantKey(x.str('name'))};
  final recentTx = s[EntityType.transaction].where((t) => t['transactionType'] == 'expense' && t.strOrNull('merchant') != null && t.utc('occurredAtUtc') != null && nowUtc.difference(t.utc('occurredAtUtc')!).inDays <= 120).toList();
  final candidates = InsightMath.recurringPayments([
    for (final t in recentTx)
      if (InsightMath.merchantKey(t.str('merchant')) case final key?) (key, localDate(t.utc('occurredAtUtc')!), t.integer('amountMinor')),
  ]);
  for (final c in candidates.where((c) => !subs.contains(c.merchantKey))) {
    Json? latest;
    for (final t in recentTx.where((t) => InsightMath.merchantKey(t.str('merchant')) == c.merchantKey)) {
      if (latest == null || t.str('occurredAtUtc').compareTo(latest.str('occurredAtUtc')) > 0) latest = t;
    }
    final last = latest!;
    out.add(LocalInsight(
      key: 'subscription-${c.merchantKey}',
      module: AppModule.finance,
      level: InsightLevel.suggestion,
      title: 'Looks like a subscription: ${last.str('merchant')}',
      explanation: '${c.occurrences} payments of about ${MoneyFmt.format(c.amountMinor)} roughly a month apart, last on ${DateFmt.date(c.lastDate)}.',
      route: '/finance/subscriptions',
      action: SuggestedAction('Track it as a monthly subscription', EntityType.subscription, {
        'name': last.str('merchant'),
        'amountMinor': c.amountMinor,
        'currency': 'INR',
        'billingCycle': 'monthly',
        'status': 'active',
        'nextRenewalDate': AppTime.isoDate(c.nextDate),
        'reminderDaysBefore': 3,
        'accountId': ?last['accountId'],
        'categoryId': ?last['categoryId'],
      }),
    ));
  }

  return out;
}
