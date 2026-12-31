import 'dart:convert';

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'calculators.dart';
import 'routine.dart';

/// Mirrors ShiftSyncCabHook; generated records enter the normal outbox.
Future<void> reconcileCab(LocalStore store, Json shift) async {
  final desired = {for (final b in ShiftSyncCalc.protected(shift)) b.id: b};
  await store.db.transaction(() async {
    for (final key in ['preparation', 'outbound', 'return']) {
      final id = DeterministicId.create('core360:cab:${shift.id}:$key');
      final previous = (await store.getWithDeleted(
        EntityType.calendarEvent,
        id,
      ))?.$1;
      if (previous?.flag('isUserEdited') == true) continue;
      final block = desired[key];
      if (block == null) {
        if (previous != null && !previous.flag('isDeleted')) {
          await store.remove(EntityType.calendarEvent, id, runHooks: false);
        }
        continue;
      }
      if (previous != null &&
          !previous.flag('isDeleted') &&
          previous.utc('startUtc') == block.startUtc &&
          previous.utc('endUtc') == block.endUtc) {
        continue;
      }
      await store.save(EntityType.calendarEvent, {
        ...?previous,
        'id': id,
        'title': block.title,
        'eventType': 'timeBlock',
        'startUtc': AppTime.isoUtc(block.startUtc),
        'endUtc': AppTime.isoUtc(block.endUtc),
        'linkedEntityType': 'WorkShift',
        'linkedEntityId': shift.id,
        'allDay': false,
      }, runHooks: false);
    }
  });
}

/// Device-only history is transactional with calendar writes. Actual logs are never edited.
Future<void> applyShiftPlan(
  LocalStore store,
  ScheduleResult plan,
  Set<String> taskIds,
  String day, {
  DateTime? nowUtc,
}) async {
  await store.db.transaction(() async {
    final changes = <Json>[];
    final now = nowUtc ?? AppTime.nowUtc();
    final shifts = await store.all(EntityType.workShift);
    final events = await store.all(EntityType.calendarEvent);
    final tasks = await store.all(EntityType.taskItem);
    final byId = {for (final t in tasks) t.id: t};
    final fresh = proposeShiftDay(shifts, events, tasks, now);
    if (!fresh.hasSleep || fresh.plan.conflicts.isNotEmpty) {
      throw StateError('Fixed commitments changed; review a new plan');
    }
    final fixed = <ScheduleBlock>[
      for (final sh in shifts) ...ShiftSyncCalc.protected(sh),
      for (final e in events)
        if (e.utc('startUtc') != null &&
            e.utc('endUtc') != null &&
            !isMovableShiftTask(e, byId, now))
          ScheduleBlock(
            e.id,
            e.str('title'),
            e.utc('startUtc')!,
            e.utc('endUtc')!,
          ),
    ];
    for (final b in plan.blocks.where((b) => taskIds.contains(b.id))) {
      final task = byId[b.id];
      if (task == null ||
          !const {'todo', 'inProgress'}.contains(task['status']) ||
          task.utc('startAtUtc') != null ||
          task.integer('estimatedMinutes') !=
              b.endUtc.difference(b.startUtc).inMinutes ||
          (task.utc('dueAtUtc') != null &&
              task.utc('dueAtUtc')!.isAfter(now) &&
              b.endUtc.isAfter(task.utc('dueAtUtc')!)) ||
          fixed.any(
            (f) => ShiftSyncCalc.overlaps(
              b.startUtc,
              b.endUtc,
              f.startUtc,
              f.endUtc,
            ),
          )) {
        throw StateError('Plan changed; review again');
      }
    }
    final desired = plan.blocks
        .where((b) => taskIds.contains(b.id))
        .map((b) => DeterministicId.create('core360:shiftplan:$day:${b.id}'))
        .toSet();
    for (final e in events) {
      if (isMovableShiftTask(e, byId, now) && !desired.contains(e.id)) {
        await store.remove(EntityType.calendarEvent, e.id, runHooks: false);
        changes.add({'id': e.id, 'before': e, 'after': null});
      }
    }
    for (final b in plan.blocks.where((b) => taskIds.contains(b.id))) {
      final id = DeterministicId.create('core360:shiftplan:$day:${b.id}');
      final previous = await store.get(EntityType.calendarEvent, id);
      if (previous?.flag('isUserEdited') == true) continue;
      if (previous != null &&
          previous.utc('startUtc') == b.startUtc &&
          previous.utc('endUtc') == b.endUtc &&
          previous.str('title') == b.title) {
        continue;
      }
      final saved = await store.save(EntityType.calendarEvent, {
        ...?previous,
        'id': id,
        'title': b.title,
        'eventType': 'timeBlock',
        'startUtc': AppTime.isoUtc(b.startUtc),
        'endUtc': AppTime.isoUtc(b.endUtc),
        'taskId': b.id,
        'description': 'ShiftSync plan',
        'allDay': false,
      }, runHooks: false);
      changes.add({'id': id, 'before': previous, 'after': saved});
    }
    if (changes.isEmpty) return;
    final history = (jsonDecode(
      await store.db.getValue('shiftsync.history') ?? '[]',
    ) as List).cast<Json>();
    history.add({'at': AppTime.isoUtc(AppTime.nowUtc()), 'changes': changes});
    await store.db.setValue(
      'shiftsync.history',
      jsonEncode(
        history.skip(history.length > 20 ? history.length - 20 : 0).toList(),
      ),
    );
  });
}

Future<bool> undoShiftPlan(LocalStore store) async =>
    store.db.transaction(() async {
      final history = (jsonDecode(
        await store.db.getValue('shiftsync.history') ?? '[]',
      ) as List).cast<Json>();
      if (history.isEmpty) return false;
      final changes = (history.last['changes'] as List).cast<Json>();
      for (final c in changes) {
        final current = await store.get(
          EntityType.calendarEvent,
          c['id'] as String,
        );
        if (c['after'] == null) {
          if (current != null) return false;
          continue;
        }
        final after = (c['after'] as Map).cast<String, dynamic>();
        if (current == null ||
            current.flag('isUserEdited') ||
            current['startUtc'] != after['startUtc'] ||
            current['endUtc'] != after['endUtc'] ||
            current['title'] != after['title'] ||
            const [
              'description',
              'location',
              'eventType',
              'recurrenceRule',
              'reminderMinutesBefore',
              'colorHex',
              'taskId',
              'linkedEntityType',
              'linkedEntityId',
              'routineItemId',
              'routineShiftId',
              'routineDate',
              'routineKind',
            ].any((key) => current[key] != after[key])) {
          return false;
        }
      }
      for (final c in changes) {
        final before = c['before'];
        if (before == null) {
          await store.remove(
            EntityType.calendarEvent,
            c['id'] as String,
            runHooks: false,
          );
        } else {
          await store.save(
            EntityType.calendarEvent,
            (before as Map).cast<String, dynamic>(),
            runHooks: false,
          );
        }
      }
      history.removeLast();
      await store.db.setValue('shiftsync.history', jsonEncode(history));
      return true;
    });

/// Only unfinished generated task blocks may move; an in-progress interval stays fixed.
bool isMovableShiftTask(Json event, Map<String, Json> tasks, DateTime now) {
  if (event['description'] != 'ShiftSync plan') return false;
  final task = tasks[event['taskId']];
  return !event.flag('isUserEdited') &&
      task != null &&
      const {'todo', 'inProgress'}.contains(task['status']) &&
      ((event.utc('startUtc') != null &&
              event.utc('startUtc')!.isAfter(now) &&
              AppTime.sameDay(
                AppTime.local(event.utc('startUtc')!),
                AppTime.local(now),
              )) ||
          (event.utc('endUtc')?.isBefore(now) ?? false));
}

final class ShiftDayProposal {
  const ShiftDayProposal(this.plan, this.taskIds, this.hasSleep);
  final ScheduleResult plan;
  final Set<String> taskIds;
  final bool hasSleep;
}

ShiftDayProposal proposeShiftDay(
  List<Json> shifts,
  List<Json> events,
  List<Json> tasks,
  DateTime now, {
  int? energy,
}) {
  final day = AppTime.local(now);
  final start = AppTime.startOfDayUtc(day);
  final end = AppTime.startOfDayUtc(DateTime(day.year, day.month, day.day + 1));
  final byId = {for (final t in tasks) t.id: t};
  final fixedEvents = events
      .where((e) => !isMovableShiftTask(e, byId, now))
      .toList();
  bool today(Json e) =>
      (e.utc('startUtc')?.isBefore(end) ?? false) &&
      (e.utc('endUtc')?.isAfter(start) ?? false);
  final blocks = <ScheduleBlock>[
    for (final s in shifts)
      ...ShiftSyncCalc.protected(s).map(
        (b) => ScheduleBlock('${s.id}:${b.id}', b.title, b.startUtc, b.endUtc),
      ),
    for (final e in fixedEvents.where(today))
      if (!(e['linkedEntityType'] == 'WorkShift' &&
          !e.flag('isUserEdited') &&
          ['preparation', 'outbound', 'return'].any(
            (k) =>
                e.id ==
                DeterministicId.create(
                  'core360:cab:${e['linkedEntityId']}:$k',
                ),
          )))
        ScheduleBlock(
          e.id,
          e.str('title'),
          e.utc('startUtc')!,
          e.utc('endUtc')!,
        ),
    for (final t in tasks)
      if (const {'todo', 'inProgress'}.contains(t['status']) &&
          t.utc('startAtUtc') != null &&
          t.integer('estimatedMinutes') > 0)
        ScheduleBlock(
          t.id,
          t.str('title'),
          t.utc('startAtUtc')!,
          t
              .utc('startAtUtc')!
              .add(Duration(minutes: t.integer('estimatedMinutes'))),
        ),
  ].where((b) => b.startUtc.isBefore(end) && b.endUtc.isAfter(start)).toList();
  final scheduled = fixedEvents
      .map((e) => e['taskId'])
      .whereType<String>()
      .toSet();
  final requests = [
    for (final t in tasks)
      if (const {'todo', 'inProgress'}.contains(t['status']) &&
          t.integer('estimatedMinutes') > 0 &&
          t.utc('startAtUtc') == null &&
          !scheduled.contains(t.id))
        ScheduleRequest(
          t.id,
          t.str('title'),
          t.integer('estimatedMinutes'),
          const {'none': 0, 'low': 1, 'medium': 2, 'high': 3, 'urgent': 4}[t
                  .str('priority')] ??
              0,
          deadlineUtc: (t.utc('dueAtUtc')?.isAfter(now) ?? false)
              ? t.utc('dueAtUtc')
              : null,
          minEnergy:
              (t['kind'] == 'study' || t['projectId'] != null) &&
                  t.integer('estimatedMinutes') > 60
              ? 3
              : 1,
        ),
  ];
  final hasSleep = events.any((e) => e['routineKind'] == 'sleep' && today(e));
  final plan = ShiftSyncCalc.plan(now, end, blocks, requests, energy: energy);
  plan.conflicts.addAll(
    shifts
        .where(
          (s) =>
              s.utc('startUtc') != null &&
              s.utc('endUtc') != null &&
              s.utc('startUtc')!.isBefore(end) &&
              s.utc('endUtc')!.isAfter(start),
        )
        .expand(ShiftSyncCalc.cabConflicts),
  );
  return ShiftDayProposal(plan, requests.map((r) => r.id).toSet(), hasSleep);
}

Future<void> autoShiftPlan(LocalStore store, EntityType type) async {
  if (!const {
    EntityType.workShift,
    EntityType.calendarEvent,
    EntityType.taskItem,
    EntityType.energyCheckIn,
    EntityType.healthRecord,
    EntityType.planningProfile,
  }.contains(type)) {
    return;
  }
  if ((await store.db.getValue('shiftsync.mode') ?? 'automatic') != 'automatic') {
    return;
  }
  final now = AppTime.nowUtc();
  // Without sleep in today's calendar nothing is planned, so the other records need not be read after every save.
  final events = await store.all(EntityType.calendarEvent);
  final day = AppTime.today();
  final start = AppTime.startOfDayUtc(day);
  final end = AppTime.startOfDayUtc(DateTime(day.year, day.month, day.day + 1));
  if (!events.any(
    (e) =>
        e['routineKind'] == 'sleep' &&
        (e.utc('startUtc')?.isBefore(end) ?? false) &&
        (e.utc('endUtc')?.isAfter(start) ?? false),
  )) {
    return;
  }
  final energy =
      (await store.all(EntityType.energyCheckIn))
          .where(
            (e) =>
                e.utc('atUtc') != null &&
                !e.utc('atUtc')!.isAfter(now) &&
                AppTime.sameDay(
                  AppTime.local(e.utc('atUtc')!),
                  AppTime.local(now),
                ),
          )
          .toList()
        ..sort((a, b) => b.str('atUtc').compareTo(a.str('atUtc')));
  final shifts = await store.all(EntityType.workShift);
  final sleeps =
      (await store.all(EntityType.healthRecord))
          .where(
            (h) =>
                h['metric'] == 'sleep' &&
                h.date('date') != null &&
                !h.date('date')!.isAfter(AppTime.today()) &&
                !h
                    .date('date')!
                    .isBefore(
                      AppTime.today().subtract(const Duration(days: 1)),
                    ),
          )
          .toList()
        ..sort((a, b) => b.str('date').compareTo(a.str('date')));
  final latestDate = sleeps.firstOrNull?['date'];
  final sleep = sleeps.isEmpty
      ? null
      : sleeps
            .where((h) => h['date'] == latestDate)
            .fold<int>(0, (n, h) => n + h.integer('value'));
  final work = shifts
      .where(
        (s) =>
            RoutinePlanner.isActiveShift(s) &&
            s['shiftDate'] == AppTime.isoDate(AppTime.today()),
      )
      .fold<int>(0, (n, s) => n + ShiftCalc.workedMinutes(s));
  final target =
      (await store.all(EntityType.planningProfile)).firstOrNull
          ?.integer('sleepTargetMinutes', 480) ??
      480;
  final proposal = proposeShiftDay(
    shifts,
    events,
    await store.all(EntityType.taskItem),
    now,
    energy: ShiftSyncCalc.planningEnergy(
      energy.firstOrNull?.integer('level'),
      sleep,
      target,
      work,
    ),
  );
  if (!proposal.hasSleep || proposal.plan.conflicts.isNotEmpty) return;
  try {
    await applyShiftPlan(
      store,
      proposal.plan,
      proposal.taskIds,
      AppTime.isoDate(AppTime.local(now)),
    );
  } on StateError {
    // A concurrent edit invalidated the proposal. Keep the originating write;
    // the next snapshot shows a fresh proposal instead of reporting a false save failure.
  }
}

/// Explicit user confirmation records a missed task separately from its plan.
Future<void> markShiftTaskMissed(LocalStore store, String eventId) async {
  await store.db.transaction(() async {
    final e = await store.get(EntityType.calendarEvent, eventId);
    if (e == null ||
        e['description'] != 'ShiftSync plan' ||
        e['taskId'] == null) {
      return;
    }
    final task = await store.get(EntityType.taskItem, e['taskId'] as String);
    if (task == null ||
        !const {'todo', 'inProgress'}.contains(task['status'])) {
      return;
    }
    final start = e.utc('startUtc'), end = e.utc('endUtc');
    if (start == null || end == null || start.isAfter(AppTime.nowUtc())) return;
    await store.save(EntityType.routineLog, {
      'id': DeterministicId.create('core360:missed:$eventId:${e['startUtc']}'),
      'date': AppTime.isoDate(AppTime.local(start)),
      'calendarEventId': eventId,
      'kind': task['kind'] == 'study' ? 'study' : 'custom',
      'title': e.str('title'),
      'status': 'skipped',
      'plannedMinutes': end.difference(start).inMinutes,
      'actualMinutes': 0,
      'plannedStartUtc': AppTime.isoUtc(start),
      'notes': 'Marked missed by user in ShiftSync',
    }, runHooks: false);
    await store.remove(EntityType.calendarEvent, eventId, runHooks: false);
  });
  await autoShiftPlan(store, EntityType.calendarEvent);
}
