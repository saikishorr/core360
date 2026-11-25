import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/snapshot.dart';
import '../../core/domain/time_tracking.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';

final timeRoutes = <RouteBase>[
  GoRoute(path: '/dev/time', builder: (_, s) => TimeReportScreen(projectId: s.uri.queryParameters['project'])),
];

/// Starts a timer for a project/task; if another timer is active, offers to stop it first.
Future<void> startTimerFlow(BuildContext context, LocalStore store, String projectId, {String? taskId, String? label}) async {
  var result = await startTimer(store, projectId, taskId: taskId, description: label);
  if (result.blockedBy != null && context.mounted) {
    final stopIt = await confirmDestructive(context, title: 'Another timer is running', message: 'Stop it and start a new one? Only one timer can run at a time.', confirm: 'Stop and start');
    if (!stopIt) return;
    await store.save(EntityType.devTimeEntry, TimeTracking.stop(result.blockedBy!, AppTime.nowUtc()));
    result = await startTimer(store, projectId, taskId: taskId, description: label);
  }
  if (result.started != null && context.mounted) showSnack(context, 'Timer started');
}

/// Asks for a project (and optionally an open task) and starts a timer.
Future<void> pickAndStartTimer(BuildContext context, LocalStore store, DataSnapshot s) async {
  final projects = s[EntityType.project].where((p) => const {'active', 'planning'}.contains(p['status'] ?? 'planning')).toList()..sort((a, b) => a.str('name').compareTo(b.str('name')));
  if (projects.isEmpty) {
    showSnack(context, 'Add an active project first');
    return;
  }
  final picked = await showModalBottomSheet<(String, String?)>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      builder: (_, controller) => ListView(controller: controller, padding: Spacing.page, children: [
        Text('Track time on…', style: Theme.of(sheet).textTheme.titleLarge),
        for (final p in projects) ...[
          ListTile(leading: const Icon(Icons.folder_outlined), title: Text(p.str('name')), subtitle: const Text('Whole project'), onTap: () => Navigator.pop(sheet, (p.id, null))),
          for (final t in s[EntityType.taskItem].where((t) => t['projectId'] == p.id && t['status'] != 'done' && t['status'] != 'archived').take(8))
            ListTile(contentPadding: const EdgeInsets.only(left: 56), dense: true, title: Text(t.str('title')), onTap: () => Navigator.pop(sheet, (p.id, t.id))),
        ],
      ]),
    ),
  );
  if (picked != null && context.mounted) await startTimerFlow(context, store, picked.$1, taskId: picked.$2);
}

/// The active timer with a live clock and pause / resume / stop. Hidden when no timer is active.
class ActiveTimerCard extends ConsumerStatefulWidget {
  const ActiveTimerCard({super.key, required this.snapshot});

  final DataSnapshot snapshot;

  @override
  ConsumerState<ActiveTimerCard> createState() => _ActiveTimerCardState();
}

class _ActiveTimerCardState extends ConsumerState<ActiveTimerCard> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && TimeTracking.active(widget.snapshot[EntityType.devTimeEntry])?['state'] == 'running') setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.snapshot;
    final e = TimeTracking.active(s[EntityType.devTimeEntry]);
    if (e == null) return const SizedBox.shrink();
    final store = ref.read(localStoreProvider);
    final project = s[EntityType.project].where((p) => p.id == e['projectId']).firstOrNull;
    final task = s[EntityType.taskItem].where((t) => t.id == e['taskItemId']).firstOrNull;
    final running = e['state'] == 'running';
    final c = context.accentOf(AppModule.dev);
    final now = AppTime.nowUtc();
    return AppCard(
      accent: running ? c : AppColors.warning,
      child: Row(children: [
        Icon(running ? Icons.timer_outlined : Icons.pause_circle_outline, color: running ? c : AppColors.warning),
        const SizedBox(width: Spacing.md),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(formatElapsed(TimeTracking.elapsedSeconds(e, now)), style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
            Text([project?.str('name') ?? 'Project', if (task != null) task.str('title'), if (!running) 'paused'].join(' · '), style: Theme.of(context).textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
          ]),
        ),
        IconButton(
          tooltip: running ? 'Pause timer' : 'Resume timer',
          icon: Icon(running ? Icons.pause_rounded : Icons.play_arrow_rounded),
          onPressed: () => store.save(EntityType.devTimeEntry, running ? TimeTracking.pause(e, AppTime.nowUtc()) : TimeTracking.resume(e, AppTime.nowUtc())),
        ),
        IconButton(
          tooltip: 'Stop timer',
          icon: const Icon(Icons.stop_rounded),
          onPressed: () async {
            final stopped = TimeTracking.stop(e, AppTime.nowUtc());
            await store.save(EntityType.devTimeEntry, stopped);
            if (context.mounted) showSnack(context, 'Logged ${DateFmt.duration(TimeTracking.minutes(stopped, AppTime.nowUtc()))}');
          },
        ),
      ]),
    );
  }
}

class TimeReportScreen extends ConsumerStatefulWidget {
  const TimeReportScreen({super.key, this.projectId});

  final String? projectId;

  @override
  ConsumerState<TimeReportScreen> createState() => _TimeReportScreenState();
}

class _TimeReportScreenState extends ConsumerState<TimeReportScreen> {
  String _range = 'week';

  (DateTime, DateTime) _bounds() {
    final today = AppTime.today();
    return switch (_range) {
      'today' => (today, today),
      'month' => (DateTime(today.year, today.month, 1), today),
      _ => (today.subtract(Duration(days: today.weekday - 1)), today),
    };
  }

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    final c = context.accentOf(AppModule.dev);
    return Scaffold(
      appBar: AppBar(title: const Text('Development time')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: c,
        foregroundColor: context.onAccent,
        icon: const Icon(Icons.more_time_rounded),
        label: const Text('Add time'),
        onPressed: () => openEditor(context, EntityType.devTimeEntry, initial: {'projectId': ?widget.projectId}),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final (from, to) = _bounds();
          final fromUtc = AppTime.startOfDayUtc(from), toUtc = AppTime.startOfDayUtc(to.add(const Duration(days: 1)));
          final now = AppTime.nowUtc();
          final entries = s[EntityType.devTimeEntry].where((e) {
            final st = e.utc('startedAtUtc');
            return st != null && !st.isBefore(fromUtc) && st.isBefore(toUtc) && (widget.projectId == null || e['projectId'] == widget.projectId);
          }).toList()
            ..sort((a, b) => b.str('startedAtUtc').compareTo(a.str('startedAtUtc')));
          final sum = TimeTracking.summarize(entries, now);
          final projects = {for (final p in s[EntityType.project]) p.id: p};
          final tasks = {for (final t in s[EntityType.taskItem]) t.id: t};
          final text = Theme.of(context).textTheme;
          final maxDay = sum.byDay.values.fold(0, (a, b) => b > a ? b : a);
          final estimated = tasks.values.where((t) => sum.byTask.containsKey(t.id) && t['estimatedMinutes'] != null).toList();

          return ListView(padding: Spacing.page, children: [
            ActiveTimerCard(snapshot: s),
            Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => pickAndStartTimer(context, ref.read(localStoreProvider), s), icon: const Icon(Icons.play_arrow_rounded), label: const Text('Start a timer'))),
            SegmentedButton<String>(
              segments: const [ButtonSegment(value: 'today', label: Text('Today')), ButtonSegment(value: 'week', label: Text('This week')), ButtonSegment(value: 'month', label: Text('This month'))],
              selected: {_range},
              onSelectionChanged: (v) => setState(() => _range = v.first),
            ),
            const SizedBox(height: Spacing.md),
            StatGrid(children: [
              StatTile(label: 'Development time', value: entries.isEmpty ? '—' : DateFmt.duration(sum.totalMinutes), icon: Icons.timer_outlined, color: c, caption: entries.isEmpty ? 'Nothing tracked in this period' : '${sum.entries} session(s)'),
              StatTile(label: 'Projects', value: '${sum.byProject.length}', icon: Icons.folder_copy_outlined, color: c, caption: '${sum.byTask.length} task(s) tracked'),
            ]),
            if (sum.byDay.isNotEmpty) ...[
              const SectionHeader('By day'),
              for (final e in sum.byDay.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(children: [
                    SizedBox(width: 92, child: Text(DateFmt.day(e.key), style: text.bodySmall)),
                    Expanded(child: ProgressLine(value: maxDay == 0 ? 0 : e.value / maxDay, color: c, label: DateFmt.duration(e.value))),
                    SizedBox(width: 64, child: Text(DateFmt.duration(e.value), textAlign: TextAlign.end, style: text.bodySmall)),
                  ]),
                ),
            ],
            if (sum.byProject.isNotEmpty) ...[
              const SectionHeader('By project'),
              for (final e in (sum.byProject.entries.toList()..sort((a, b) => b.value.compareTo(a.value))))
                RecordTile(
                  leading: Icon(Icons.folder_outlined, color: c),
                  title: projects[e.key]?.str('name') ?? 'Deleted project',
                  subtitle: '${DateFmt.duration(e.value)}${sum.totalMinutes == 0 ? '' : ' · ${e.value * 100 ~/ sum.totalMinutes}%'}',
                  onTap: projects[e.key] == null ? null : () => context.push('/dev/projects/${e.key}'),
                ),
            ],
            if (estimated.isNotEmpty) ...[
              const SectionHeader('Estimate vs actual'),
              for (final t in estimated)
                Builder(builder: (context) {
                  final actual = TimeTracking.taskActualMinutes(t, s[EntityType.devTimeEntry], now) ?? 0;
                  final est = t.integer('estimatedMinutes');
                  return RecordTile(
                    leading: Icon(actual > est ? Icons.trending_up_rounded : Icons.check_rounded, color: actual > est ? AppColors.warning : AppColors.success),
                    title: t.str('title'),
                    subtitle: 'Estimated ${DateFmt.duration(est)} · actual ${DateFmt.duration(actual)}${actual > est ? ' (+${DateFmt.duration(actual - est)})' : ''}',
                    onTap: () => context.push('/life/tasks/${t.id}'),
                  );
                }),
            ],
            const SectionHeader('Sessions'),
            if (entries.isEmpty) Text('Start a timer from a task, a project or here – or add time you forgot to track.', style: text.bodySmall),
            for (final e in entries)
              RecordTile(
                leading: Icon(e['isManual'] == true ? Icons.edit_calendar_outlined : e['state'] == 'stopped' ? Icons.timer_outlined : Icons.timer, color: c),
                title: [projects[e['projectId']]?.str('name') ?? 'Project', if (tasks[e['taskItemId']] != null) tasks[e['taskItemId']]!.str('title')].join(' · '),
                subtitle: [
                  DateFmt.dateTime(AppTime.local(e.utc('startedAtUtc')!)),
                  DateFmt.duration(TimeTracking.minutes(e, now)),
                  if (e['state'] != 'stopped') e.str('state'),
                  if (e.strOrNull('description') != null) e.str('description'),
                ].join(' · '),
                onTap: e['state'] == 'stopped' ? () => openEditor(context, EntityType.devTimeEntry, id: e.id) : null,
              ),
            const SizedBox(height: 80),
          ]);
        },
      ),
    );
  }
}
