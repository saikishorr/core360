import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../theme/tokens.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'snapshot.dart';

/// What the automation can do. Every rule only **adds** a task or a reminder: it never edits, moves or deletes a record,
/// and it never writes money, health or completed-work records.
///
/// It runs on the device only (when the app opens or resumes) so it works offline. Ids are derived from the rule and its
/// trigger, so two devices create the same record instead of two.
enum AutomationRule {
  shiftConflict('Shift overlaps an event', 'When a shift in the next 7 days overlaps an event, add a task to resolve it.', AppModule.life),
  salaryPlan('Salary received', 'When a salary is recorded and the month has no salary plan, add a task to plan it.', AppModule.finance),
  projectDeadline('Project deadline approaching', 'Add a task to check what is left before the target date.', AppModule.career, days: 7, unit: 'days before'),
  studyRevision('Learning session recorded', 'Add a reminder to revise the topic.', AppModule.career, days: 7, unit: 'days after'),
  renewal('Domain, SSL or hosting expires', 'Add a renewal task for items that do not renew by themselves.', AppModule.dev, days: 14, unit: 'days before'),
  weeklyReview('End of the week', 'On Sunday, add a task to review the week.', AppModule.platform),
  decisionReview('Decision due for review', 'Add a task on the review date of a decision.', AppModule.life),
  clientFollowUp('Client follow-up due', 'Add a task on the follow-up date of a client conversation.', AppModule.dev);

  const AutomationRule(this.label, this.description, this.module, {this.days, this.unit});

  final String label;
  final String description;
  final AppModule module;

  /// Default of the adjustable number of days; null when the rule has none.
  final int? days;
  final String? unit;
}

typedef RuleSetting = ({bool on, int days});

/// All rules are off until the user switches them on.
final class AutomationSettings {
  const AutomationSettings([this._rules = const {}]);

  static const key = 'automation.settings';

  final Map<AutomationRule, RuleSetting> _rules;

  RuleSetting operator [](AutomationRule r) => _rules[r] ?? (on: false, days: r.days ?? 0);

  bool get anyOn => _rules.values.any((r) => r.on);

  AutomationSettings set(AutomationRule r, {bool? on, int? days}) =>
      AutomationSettings({..._rules, r: (on: on ?? this[r].on, days: (days ?? this[r].days).clamp(r.days == null ? 0 : 1, 60))});

  factory AutomationSettings.decode(String? raw) {
    final j = raw == null ? const <String, dynamic>{} : jsonDecodeSafe(raw);
    return AutomationSettings({
      for (final r in AutomationRule.values)
        if (j[r.name] case final Map<dynamic, dynamic> v) r: (on: v['on'] == true, days: v['days'] is int ? v['days'] as int : r.days ?? 0),
    });
  }

  String encode() => jsonEncode({for (final e in _rules.entries) e.key.name: {'on': e.value.on, 'days': e.value.days}});
}

/// A record the automation wants to add, and why.
final class AutomationStep {
  AutomationStep(this.rule, String key, this.type, Json record, this.reason)
      : id = const Uuid().v5(Namespace.url.value, 'core360:auto:${rule.name}:$key'),
        _record = record;

  final AutomationRule rule;

  /// Same id for the created record and its log entry.
  final String id;
  final EntityType type;
  final String reason;
  final Json _record;

  Json get record => {..._record, 'id': id};

  String get title => _record.str('title');
}

abstract final class Automation {
  /// Everything the enabled rules would add for the current data. Pure: nothing is written.
  static List<AutomationStep> plan(DataSnapshot s, AutomationSettings settings, DateTime nowUtc) {
    final today = AppTime.dateOnly(AppTime.local(nowUtc));
    final steps = <AutomationStep>[];
    DateTime day(DateTime d, int add) => DateTime(d.year, d.month, d.day + add);
    String at(DateTime d, int hour) => AppTime.isoUtc(AppTime.toUtc(DateTime(d.year, d.month, d.day, hour)));
    Json task(String title, String why, DateTime due, {String priority = 'medium', Json extra = const {}}) =>
        {'title': title, 'description': why, 'status': 'todo', 'priority': priority, 'kind': 'task', 'category': 'Automation', 'dueAtUtc': at(due, 18), 'sortOrder': 0, ...extra};

    void run(AutomationRule rule, void Function(int days) body) {
      if (settings[rule].on) body(settings[rule].days);
    }

    run(AutomationRule.shiftConflict, (_) {
      final until = nowUtc.add(const Duration(days: 7));
      for (final shift in s[EntityType.workShift]) {
        final (from, to) = (shift.utc('startUtc'), shift.utc('endUtc'));
        if (from == null || to == null || to.isBefore(nowUtc) || from.isAfter(until) || const {'leave', 'holiday', 'off', 'cancelled'}.contains(shift['status'])) continue;
        for (final e in s[EntityType.calendarEvent]) {
          final (start, end) = (e.utc('startUtc'), e.utc('endUtc'));
          // Generated routine blocks move with the shift by themselves.
          if (e['routineItemId'] != null || e.flag('allDay') || start == null || end == null) continue;
          if (!start.isBefore(to) || !end.isAfter(from)) continue;
          final date = DateFmt.day(AppTime.local(from));
          steps.add(AutomationStep(AutomationRule.shiftConflict, '${shift.id}:${e.id}:${shift['startUtc']}', EntityType.taskItem,
              task('Resolve overlap: ${e.str('title')} and shift', 'The shift on $date (${DateFmt.time(AppTime.local(from))}–${DateFmt.time(AppTime.local(to))}) overlaps "${e.str('title')}". Nothing was moved.', AppTime.dateOnly(AppTime.local(from)), priority: 'high'),
              'The shift on $date overlaps "${e.str('title')}".'));
        }
      }
    });

    run(AutomationRule.salaryPlan, (_) {
      final salary = s[EntityType.financialCategory].where((c) => c['kind'] == 'income' && c.str('name').toLowerCase().contains('salary')).map((c) => c.id).toSet();
      final month = DateTime(today.year, today.month);
      if (s[EntityType.salaryAllocation].any((a) => a.date('month') == month)) return;
      final paid = s[EntityType.transaction].where((t) {
        final d = t.utc('occurredAtUtc');
        return t['transactionType'] == 'income' && t['status'] != 'expected' && salary.contains(t['categoryId']) && d != null && !AppTime.local(d).isBefore(month) && !d.isAfter(nowUtc);
      }).toList()
        ..sort((a, b) => a.str('occurredAtUtc').compareTo(b.str('occurredAtUtc')));
      if (paid.isEmpty) return;
      final received = AppTime.dateOnly(AppTime.local(paid.first.utc('occurredAtUtc')!));
      steps.add(AutomationStep(AutomationRule.salaryPlan, AppTime.isoDate(month), EntityType.taskItem,
          task('Plan the salary for ${DateFmt.month(month)}', 'Open Finance → Salary plan, check the suggestion and confirm it.', day(received, 1)), 'A salary was recorded on ${DateFmt.date(received)}.'));
    });

    run(AutomationRule.projectDeadline, (days) {
      for (final p in s[EntityType.project].where((p) => const {'active', 'planning'}.contains(p['status']))) {
        final target = p.date('targetDate');
        if (target == null || target.isBefore(today) || target.isAfter(day(today, days))) continue;
        steps.add(AutomationStep(AutomationRule.projectDeadline, '${p.id}:${p['targetDate']}', EntityType.taskItem,
            task('Check what is left for ${p.str('name')}', 'The target date is ${DateFmt.date(target)}.', day(target, -(days ~/ 2)), priority: 'high', extra: {'projectId': p.id}), '"${p.str('name')}" is due on ${DateFmt.date(target)}.'));
      }
    });

    run(AutomationRule.studyRevision, (days) {
      final names = {
        for (final r in s[EntityType.roadmapTopic]) r.id: r.str('title'),
        for (final r in s[EntityType.skill]) r.id: r.str('name'),
        for (final r in s[EntityType.learningRoadmap]) r.id: r.str('title'),
      };
      for (final x in s[EntityType.studySession]) {
        final start = x.utc('startUtc');
        final about = ['topicId', 'skillId', 'roadmapId'].map((k) => x.strOrNull(k)).firstWhere((id) => id != null && names.containsKey(id), orElse: () => null);
        if (start == null || about == null || start.isAfter(nowUtc)) continue;
        final date = AppTime.dateOnly(AppTime.local(start));
        final due = day(date, days);
        if (!due.isAfter(today)) continue; // recorded late: no reminder in the past
        steps.add(AutomationStep(AutomationRule.studyRevision, '$about:${AppTime.isoDate(date)}', EntityType.reminder,
            {'title': 'Revise: ${names[about]}', 'remindAtUtc': at(due, 9), 'category': 'study', 'isCompleted': false}, 'You studied ${names[about]} on ${DateFmt.date(date)}.'));
      }
    });

    run(AutomationRule.renewal, (days) {
      for (final a in s[EntityType.infraAsset].where((a) => a['status'] == 'active' && !a.flag('autoRenew'))) {
        final due = a.date('renewalDate');
        if (due == null || due.isBefore(today) || due.isAfter(day(today, days))) continue;
        steps.add(AutomationStep(AutomationRule.renewal, '${a.id}:${a['renewalDate']}', EntityType.taskItem,
            task('Renew ${a.str('name')}', 'It expires on ${DateFmt.date(due)} and does not renew by itself.', day(due, -(days ~/ 3)), priority: 'high', extra: {'projectId': ?a['projectId']}), '${a.str('name')} expires on ${DateFmt.date(due)}.'));
      }
    });

    run(AutomationRule.weeklyReview, (_) {
      if (today.weekday != DateTime.sunday) return;
      final monday = day(today, -6);
      if (s[EntityType.periodReview].any((r) => r['kind'] == 'week' && r.date('startDate') == monday)) return;
      steps.add(AutomationStep(AutomationRule.weeklyReview, AppTime.isoDate(monday), EntityType.taskItem,
          task('Review the week', 'Open Reports → Review: what worked, what did not and what changes next week.', today), 'The week of ${DateFmt.shortDate(monday)} ends today.'));
    });

    run(AutomationRule.decisionReview, (_) {
      for (final d in s[EntityType.decisionEntry]) {
        final due = d.date('reviewOn');
        if (due == null || due.isAfter(today) || d.strOrNull('actualOutcome') != null) continue;
        steps.add(AutomationStep(AutomationRule.decisionReview, '${d.id}:${d['reviewOn']}', EntityType.taskItem,
            task('Review decision: ${d.str('title')}', 'Compare what happened with what you expected.', due, extra: {'goalId': ?d['goalId'], 'projectId': ?d['projectId']}), 'The review date was ${DateFmt.date(due)}.'));
      }
    });

    run(AutomationRule.clientFollowUp, (_) {
      final clients = s.index(EntityType.client);
      for (final c in s[EntityType.clientInteraction]) {
        final due = c.date('followUpOn');
        if (due == null || due.isAfter(today) || c.flag('followUpDone')) continue;
        final name = clients[c['clientId']]?.str('name') ?? 'client';
        steps.add(AutomationStep(AutomationRule.clientFollowUp, '${c.id}:${c['followUpOn']}', EntityType.taskItem,
            task('Follow up with $name', c.str('summary').split('\n').first, due, extra: {'projectId': ?c['projectId']}), 'The follow-up date was ${DateFmt.date(due)}.'));
      }
    });
    return steps;
  }

}

enum UndoResult { undone, changed, gone }

/// Runs the plan and keeps the log. A step that was logged once is never repeated, even after it was undone.
class AutomationRunner {
  AutomationRunner(this.store);

  final LocalStore store;
  static bool _busy = false;

  static const keepDays = 400;

  /// Steps of [plan] that were not carried out before.
  Future<List<AutomationStep>> pending(DataSnapshot s, AutomationSettings settings, DateTime nowUtc) async => [
        for (final step in Automation.plan(s, settings, nowUtc))
          if (await store.get(EntityType.automationRun, step.id) == null && await store.getWithDeleted(step.type, step.id) == null) step,
      ];

  Future<int> run(DataSnapshot s, AutomationSettings settings, DateTime nowUtc) async {
    if (_busy || !settings.anyOn) return 0;
    _busy = true;
    try {
      final steps = await pending(s, settings, nowUtc);
      for (final step in steps) {
        await store.save(step.type, step.record);
        await store.save(EntityType.automationRun, {
          'id': step.id,
          'rule': step.rule.name,
          'entityType': step.type.typeName,
          'title': step.title,
          'reason': step.reason,
          'record': step.record,
          'ranAtUtc': AppTime.isoUtc(nowUtc),
        });
      }
      final old = AppTime.isoUtc(nowUtc.subtract(const Duration(days: keepDays)));
      for (final r in await store.all(EntityType.automationRun)) {
        if (r.str('ranAtUtc').compareTo(old) < 0) await store.remove(EntityType.automationRun, r.id);
      }
      return steps.length;
    } finally {
      _busy = false;
    }
  }

  /// Removes what a step added. A record the user has changed since is left alone unless [force] is set.
  Future<UndoResult> undo(Json run, {bool force = false}) async {
    final type = EntityType.fromName(run.str('entityType'))!;
    final current = await store.get(type, run.id);
    if (current != null && !force && isChanged((run['record'] as Map).cast<String, dynamic>(), current)) return UndoResult.changed;
    if (current != null) await store.remove(type, run.id);
    await store.save(EntityType.automationRun, {...run, 'undoneAtUtc': AppTime.isoUtc(AppTime.nowUtc())});
    return current == null ? UndoResult.gone : UndoResult.undone;
  }

  /// True when a field the automation wrote has another value now (the server may rewrite the format of a timestamp).
  static bool isChanged(Json created, Json current) => created.entries.any((e) {
        final (a, b) = (e.value, current[e.key]);
        if (a == b) return false;
        if (a is num && b is num) return a != b;
        if (a is String && b is String) {
          final (x, y) = (DateTime.tryParse(a), DateTime.tryParse(b));
          return x == null || y == null || !x.isAtSameMomentAs(y);
        }
        return true;
      });
}
