import '../common/entity_list_screen.dart';

import 'dart:convert';

import 'package:go_router/go_router.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/calculators.dart';
import '../../core/domain/shiftsync.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';

class ShiftSyncPanel extends ConsumerStatefulWidget {
  const ShiftSyncPanel({
    super.key,
    required this.shifts,
    required this.events,
    required this.tasks,
    this.energy = const [],
    this.health = const [],
    this.sleepTarget = 480,
    this.compact = false,
  });
  final List<Json> shifts, events, tasks, energy, health;
  final int sleepTarget;
  final bool compact;
  @override
  ConsumerState<ShiftSyncPanel> createState() => _ShiftSyncPanelState();
}

class _ShiftSyncPanelState extends ConsumerState<ShiftSyncPanel> {
  Timer? _ticker;
  bool _busy = false;
  String _mode = 'automatic';
  @override
  void initState() {
    super.initState();
    ref.read(databaseProvider).getValue('shiftsync.mode').then((v) {
      if (mounted) setState(() => _mode = v ?? 'automatic');
    });
    _tick();
  }

  /// Times are shown in minutes, so the plan is worked out again when a minute starts and not every second.
  void _tick() {
    final intoMinute = AppTime.nowUtc().millisecondsSinceEpoch % 60000;
    _ticker = Timer(Duration(milliseconds: 60000 - intoMinute), () {
      if (!mounted) return;
      setState(() {});
      _tick();
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _change(Json shift, Json changes) async {
    setState(() => _busy = true);
    try {
      final store = ref.read(localStoreProvider);
      final current = await store.get(EntityType.workShift, shift.id);
      if (current == null) return;
      await store.save(EntityType.workShift, {...current, ...changes});
    } on Object {
      if (mounted) showSnack(context, 'Could not save. Please retry.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = AppTime.nowUtc();
    final today = AppTime.today();
    final checkins =
        widget.energy
            .where(
              (e) =>
                  e.utc('atUtc') != null &&
                  !e.utc('atUtc')!.isAfter(now) &&
                  AppTime.sameDay(AppTime.local(e.utc('atUtc')!), today),
            )
            .toList()
          ..sort((a, b) => b.str('atUtc').compareTo(a.str('atUtc')));
    final level = checkins.firstOrNull?.integer('level');
    final sleeps =
        widget.health
            .where(
              (h) =>
                  h['metric'] == 'sleep' &&
                  h.date('date') != null &&
                  !h.date('date')!.isAfter(today) &&
                  !h
                      .date('date')!
                      .isBefore(today.subtract(const Duration(days: 1))),
            )
            .toList()
          ..sort((a, b) => b.str('date').compareTo(a.str('date')));
    final latestDate = sleeps.firstOrNull?['date'];
    final slept = sleeps.isEmpty
        ? null
        : sleeps
              .where((h) => h['date'] == latestDate)
              .fold<int>(0, (sum, h) => sum + h.integer('value'));
    final work = widget.shifts
        .where((s) => s.str('shiftDate') == AppTime.isoDate(today))
        .fold<int>(0, (sum, s) => sum + ShiftCalc.workedMinutes(s));
    final proposal = proposeShiftDay(
      widget.shifts,
      widget.events,
      widget.tasks,
      now,
      energy: ShiftSyncCalc.planningEnergy(
        level,
        slept,
        widget.sleepTarget,
        work,
      ),
    );
    final plan = proposal.plan;
    final hasSleep = proposal.hasSleep;
    final allocated = plan.blocks
        .where((b) => proposal.taskIds.contains(b.id))
        .fold<int>(
          0,
          (sum, b) => sum + b.endUtc.difference(b.startUtc).inMinutes,
        );
    final score = ShiftSyncCalc.capacityScore(
      slept,
      widget.sleepTarget,
      level,
      allocated,
      work,
    );
    final cabs =
        widget.shifts
            .where(
              (s) =>
                  !s.flag('cabCancelled') &&
                  s.utc('cabPickupUtc') != null &&
                  const {'scheduled', 'worked'}.contains(s['status']) &&
                  (s.utc('endUtc')?.isAfter(now) ?? false),
            )
            .toList()
          ..sort(
            (a, b) => a.utc('cabPickupUtc')!.compareTo(b.utc('cabPickupUtc')!),
          );
    final cab = cabs.firstOrNull;
    final seconds = cab == null
        ? 0
        : ShiftSyncCalc.countdownSeconds(cab.utc('cabPickupUtc')!, now);
    final dayEnd = AppTime.startOfDayUtc(today.add(const Duration(days: 1)));
    final tasks = {for (final t in widget.tasks) t.id: t};
    final upcoming =
        <ScheduleBlock>[
              ...plan.blocks.where((b) => !proposal.taskIds.contains(b.id)),
              // Show saved task times rather than unapproved proposals in the daily summary.
              for (final e in widget.events)
                if (isMovableShiftTask(e, tasks, now) &&
                    e.utc('startUtc') != null &&
                    e.utc('endUtc') != null)
                  ScheduleBlock(
                    e.id,
                    e.str('title'),
                    e.utc('startUtc')!,
                    e.utc('endUtc')!,
                  ),
            ]
            .where((b) => b.endUtc.isAfter(now) && b.startUtc.isBefore(dayEnd))
            .toList()
          ..sort((a, b) => a.startUtc.compareTo(b.startUtc));
    final next = upcoming.firstOrNull;
    final activeShifts =
        widget.shifts
            .where(
              (s) =>
                  const {'scheduled', 'worked'}.contains(s['status']) &&
                  (s
                          .utc('endUtc')
                          ?.add(Duration(minutes: s.integer('overtimeMinutes')))
                          .isAfter(now) ??
                      false),
            )
            .toList()
          ..sort((a, b) => a.str('startUtc').compareTo(b.str('startUtc')));
    final currentShift = activeShifts.firstOrNull;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'ShiftSync',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                if (!widget.compact)
                  TextButton(
                    onPressed: () => openEditor(
                      context,
                      EntityType.workShift,
                      id: currentShift?.id,
                    ),
                    child: Text(
                      currentShift == null ? 'Add shift' : 'Edit shift',
                    ),
                  ),
              ],
            ),
            Text(
              _mode == 'automatic'
                  ? 'Automatic planning is on'
                  : _mode == 'approval'
                  ? 'Review changes before applying'
                  : 'You control your schedule',
            ),
            const SizedBox(height: 16),
            if (cab != null) ...[
              Text(
                seconds == 0
                    ? 'Cab pickup time has passed'
                    : 'Cab in ${seconds < 3600 ? '${(seconds / 60).ceil()} min' : '${seconds ~/ 3600}h ${(seconds ~/ 60) % 60}m'}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                'Scheduled pickup at ${DateFmt.time(AppTime.local(cab.utc('cabPickupUtc')!))}',
              ),
              const SizedBox(height: 12),
            ],
            if (next != null) ...[
              Text(
                next.startUtc.isAfter(now) ? 'Up next' : 'Now',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              Text(next.title, style: Theme.of(context).textTheme.titleMedium),
              Text(
                '${DateFmt.time(AppTime.local(next.startUtc))} - ${DateFmt.time(AppTime.local(next.endUtc))}',
              ),
            ] else
              const Text('Nothing else planned today.'),
            if (plan.conflicts.isNotEmpty)
              Text(
                '${plan.conflicts.length} schedule conflict(s) to review',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              )
            else if (!hasSleep && proposal.taskIds.isNotEmpty)
              const Text('Add sleep time to let ShiftSync plan your tasks.')
            else if (plan.unscheduled.isNotEmpty)
              Text(
                '${plan.unscheduled.length} task(s) still need a time slot.',
              ),
            if (widget.compact)
              TextButton(
                onPressed: () => context.push('/life/shifts'),
                child: const Text('Open ShiftSync'),
              )
            else ...[
              if (upcoming.length > 1)
                ExpansionTile(
                  title: const Text("Today's routine"),
                  children: [
                    for (final b in upcoming.skip(1))
                      ListTile(
                        title: Text(b.title),
                        subtitle: Text(
                          '${DateFmt.time(AppTime.local(b.startUtc))} - ${DateFmt.time(AppTime.local(b.endUtc))}',
                        ),
                      ),
                  ],
                ),
              if (cab != null)
                ExpansionTile(
                  title: const Text('Cab changes'),
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => _change(cab, {
                                  'cabPickupUtc': AppTime.isoUtc(
                                    cab
                                        .utc('cabPickupUtc')!
                                        .add(const Duration(minutes: 15)),
                                  ),
                                }),
                          child: const Text('Delay 15 min'),
                        ),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () async {
                                  if (await confirmDestructive(
                                    context,
                                    title: 'Cancel cab?',
                                    message: 'Remove pending pickup reminders for this shift.',
                                    confirm: 'Cancel cab',
                                  )) {
                                    await _change(cab, {'cabCancelled': true});
                                  }
                                },
                          child: const Text('Cancel cab'),
                        ),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => _change(cab, {
                                  'overtimeMinutes':
                                      cab.integer('overtimeMinutes') + 30,
                                }),
                          child: const Text('Overtime +30 min'),
                        ),
                      ],
                    ),

                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'Times follow your schedule, not live cab tracking.',
                      ),
                    ),
                  ],
                ),
              ExpansionTile(
                title: const Text('Planning & settings'),
                children: [
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: () => openEditor(
                          context,
                          EntityType.transaction,
                          initial: {
                            'transactionType': 'expense',
                            'merchant': 'Cab travel',
                            'notes': 'Manually confirmed shift travel cost',
                          },
                        ),
                        child: const Text('Record travel cost'),
                      ),
                      TextButton(
                        onPressed: () => openEditor(
                          context,
                          EntityType.transaction,
                          initial: {
                            'transactionType': 'income',
                            'status': 'expected',
                            'notes': 'Manually entered overtime / allowance',
                          },
                        ),
                        child: const Text('Overtime / allowance'),
                      ),
                    ],
                  ),
                  Text(
                    score == null
                        ? 'Daily capacity score: incomplete (sleep or energy missing)'
                        : 'Daily capacity score: $score/100',
                  ),
                  Text(
                    'Sleep ${slept ?? "unknown"}/${widget.sleepTarget} min; energy ${level ?? "unknown"}/5; workload $work min; proposed optional time $allocated min.',
                  ),
                  const Text(
                    'Planning heuristic: up to 40 sleep points, 40 energy points and 20 allocated-time points; long workdays reduce the score. Not a health assessment.',
                  ),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: () => context.push('/checkin'),
                        child: const Text('Energy'),
                      ),
                      TextButton(
                        onPressed: () => context.push('/life/sleep'),
                        child: const Text('Sleep'),
                      ),
                      TextButton(
                        onPressed: () => context.push('/reports'),
                        child: const Text('Weekly / monthly actuals'),
                      ),
                      TextButton(
                        onPressed: () => context.push('/life/capacity'),
                        child: const Text('Capacity'),
                      ),
                    ],
                  ),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    key: ValueKey(_mode),
                    initialValue: _mode,
                    decoration: const InputDecoration(
                      labelText: 'Task rescheduling on this device',
                    ),
                    items: const [
                      DropdownMenuItem(value: 'manual', child: Text('Manual')),
                      DropdownMenuItem(
                        value: 'approval',
                        child: Text('Approval required'),
                      ),
                      DropdownMenuItem(
                        value: 'automatic',
                        child: Text('Automatic'),
                      ),
                    ],
                    onChanged: (v) async {
                      if (v == null) return;
                      setState(() => _mode = v);
                      await ref
                          .read(databaseProvider)
                          .setValue('shiftsync.mode', v);
                      if (v == 'automatic') {
                        await autoShiftPlan(
                          ref.read(localStoreProvider),
                          EntityType.workShift,
                        );
                      }
                    },
                  ),
                  const Text(
                    'Notifications may be delayed by battery restrictions. Enable notifications in system settings. Quiet hours apply unless you enable the cab exception.',
                  ),
                  for (final conflict in plan.conflicts)
                    Text(
                      'Conflict: $conflict',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  if (!hasSleep)
                    const Text(
                      'Planning incomplete: add a protected sleep block before applying optional tasks.',
                    ),
                  for (final id in plan.unscheduled)
                    Text(
                      'Unscheduled: ${widget.tasks.where((t) => t.id == id).firstOrNull?.str('title') ?? id} (capacity, deadline or energy)',
                    ),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed:
                            _busy ||
                                _mode == 'manual' ||
                                !hasSleep ||
                                proposal.taskIds.isEmpty ||
                                plan.conflicts.isNotEmpty
                            ? null
                            : () async {
                                setState(() => _busy = true);
                                try {
                                  await applyShiftPlan(
                                    ref.read(localStoreProvider),
                                    plan,
                                    proposal.taskIds,
                                    AppTime.isoDate(today),
                                  );
                                } on Object {
                                  if (context.mounted) {
                                    showSnack(
                                      context,
                                      'Could not apply plan. Retry.',
                                    );
                                  }
                                } finally {
                                  if (mounted) setState(() => _busy = false);
                                }
                              },
                        child: const Text('Approve task plan'),
                      ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () async {
                                if (!await confirmDestructive(
                                  context,
                                  title: 'Undo last task plan?',
                                  message: 'Restore the previous generated calendar slots if they have not been edited.',
                                  confirm: 'Undo plan',
                                )) {
                                  return;
                                }
                                final ok = await undoShiftPlan(
                                  ref.read(localStoreProvider),
                                );
                                if (context.mounted) {
                                  showSnack(
                                    context,
                                    ok ? 'Last plan undone' : 'No plan to undo, or a block changed since planning',
                                  );
                                }
                              },
                        child: const Text('Undo last plan'),
                      ),
                    ],
                  ),
                  ExpansionTile(
                    title: const Text('Missed tasks / late wake-up'),
                    children: [
                      const ListTile(
                        title: Text(
                          'Release a missed task slot to plan it again from the current time. Actual work logs stay separate.',
                        ),
                      ),
                      for (final e in widget.events.where(
                        (e) =>
                            e['description'] == 'ShiftSync plan' &&
                            e.utc('startUtc') != null &&
                            !e.utc('startUtc')!.isAfter(now) &&
                            widget.tasks.any(
                              (t) =>
                                  t.id == e['taskId'] &&
                                  const {
                                    'todo',
                                    'inProgress',
                                  }.contains(t['status']),
                            ),
                      ))
                        ListTile(
                          title: Text(e.str('title')),
                          trailing: TextButton(
                            onPressed: () async {
                              if (await confirmDestructive(
                                context,
                                title: 'Mark task missed?',
                                message: 'Record this slot as skipped and release it for replanning.',
                                confirm: 'Mark missed',
                              )) {
                                await markShiftTaskMissed(
                                  ref.read(localStoreProvider),
                                  e.id,
                                );
                              }
                            },
                            child: const Text('Missed / replan'),
                          ),
                        ),
                    ],
                  ),
                  TextButton(
                    onPressed: () async {
                      final entries = (jsonDecode(
                        await ref
                                .read(databaseProvider)
                                .getValue('shiftsync.history') ??
                            '[]',
                      ) as List).cast<Json>();
                      if (!context.mounted) return;
                      await showDialog<void>(
                        context: context,
                        builder: (c) => AlertDialog(
                          title: const Text('Plan history on this device'),
                          content: SizedBox(
                            width: 400,
                            child: ListView(
                              shrinkWrap: true,
                              children: [
                                if (entries.isEmpty)
                                  const Text('No plan changes yet.'),
                                for (final e in entries.reversed)
                                  ListTile(
                                    title: Text(e.str('at')),
                                    subtitle: Text(
                                      '${(e['changes'] as List).length} calendar changes',
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(c),
                              child: const Text('Close'),
                            ),
                          ],
                        ),
                      );
                    },
                    child: const Text('Plan history'),
                  ),
                  ExpansionTile(
                    title: const Text('Timeline and proposed task slots'),
                    children: [
                      if (plan.blocks.isEmpty)
                        const ListTile(
                          title: Text('No fixed activities today'),
                        ),
                      for (final b in plan.blocks)
                        ListTile(
                          title: Text(b.title),
                          subtitle: Text(
                            '${DateFmt.time(AppTime.local(b.startUtc))} to ${DateFmt.time(AppTime.local(b.endUtc))}',
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
