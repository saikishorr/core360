import '../shiftwork/shiftsync_panel.dart';
import 'workout_habit_card.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../devdesk/time_screens.dart';
import '../../core/domain/time_tracking.dart';
import '../../core/db/local_store.dart';
import '../../core/domain/calculators.dart';
import '../../core/domain/invest.dart';
import '../../core/domain/routine.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import '../common/record_links.dart';
import '../dashboard/dashboard_screen.dart';
import 'decision_screens.dart';
import 'timeline_screen.dart';
import '../documents/documents_screen.dart';
import '../search/search_screen.dart';
import '../shell/app_shell.dart';
import '../revision/revision_screens.dart';
import '../shiftwork/routine_screens.dart';
import '../shiftwork/wellbeing_widgets.dart';

final lifeRoutes = <RouteBase>[
  GoRoute(path: '/life/tasks', builder: (_, _) => const TasksScreen()),
  GoRoute(path: '/life/tasks/:id', builder: (_, s) => TaskDetailScreen(id: s.pathParameters['id']!)),
  GoRoute(path: '/life/planner', builder: (_, _) => const PlannerScreen()),
  GoRoute(path: '/life/calendar', builder: (_, _) => const CalendarScreen()),
  GoRoute(path: '/life/shifts', builder: (_, _) => const ShiftsScreen()),
  GoRoute(path: '/life/habits', builder: (_, _) => const HabitsScreen()),
  GoRoute(path: '/life/health', builder: (_, _) => const HealthScreen()),
  GoRoute(path: '/life/goals', builder: (_, _) => const GoalsScreen()),
  GoRoute(path: '/life/goals/:id', builder: (_, s) => GoalDetailScreen(id: s.pathParameters['id']!)),
  GoRoute(path: '/life/notes', builder: (_, _) => const NotesScreen()),
  GoRoute(path: '/life/reminders', builder: (_, _) => const RemindersScreen()),
  GoRoute(path: '/life/decisions', builder: (_, _) => const DecisionsScreen()),
  GoRoute(path: '/life/decisions/:id', builder: (_, s) => DecisionScreen(id: s.pathParameters['id']!)),
  GoRoute(path: '/life/timeline', builder: (_, _) => const TimelineScreen()),
  GoRoute(path: '/dashboard/customize', builder: (_, _) => const DashboardCustomizeScreen()),
];

class LifeHubScreen extends ConsumerWidget {
  const LifeHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(snapshotProvider).value;
    final c = context.accentOf(AppModule.life);
    final openTasks = s?[EntityType.taskItem].where(TaskCalc.isOpen).length ?? 0;
    final today = AppTime.today();
    final habits = s?[EntityType.habit].where((h) => h['isArchived'] != true && HabitCalc.isScheduled(h, today)).toList() ?? [];
    final doneHabits = habits.where((h) => HabitCalc.countOn(s![EntityType.habitLog].where((l) => l['habitId'] == h.id), today) >= h.integer('targetCount', 1)).length;

    final tiles = [
      ('Media', Icons.perm_media_outlined, '/life/media', 'Photos, videos and music'),
      ('Tasks', Icons.check_circle_outline, '/life/tasks', '$openTasks open'),
      ('Daily planner', Icons.view_timeline_outlined, '/life/planner', 'Time-blocked day'),
      ('Calendar', Icons.calendar_month_outlined, '/life/calendar', 'Day · week · month'),
      ('Shifts', Icons.badge_outlined, '/life/shifts', 'Rota, leave, overtime'),
      ('Shift routines', Icons.schedule_outlined, '/life/routines', '${s?[EntityType.routineTemplate].length ?? 0} routine(s)'),
      ('Weekly capacity', Icons.donut_large_outlined, '/life/capacity', '${s?[EntityType.commitment].where((c) => c['isActive'] != false).length ?? 0} commitment(s)'),
      ('Habits', Icons.repeat_rounded, '/life/habits', '$doneHabits/${habits.length} today'),
      ('Health', Icons.favorite_outline, '/life/health', 'Sleep, water, workouts'),
      ('Home fitness', Icons.fitness_center, '/life/fitness', '${s?[EntityType.workoutRoutine].length ?? 0} routine(s)'),
      ('Diet', Icons.restaurant_menu, '/life/diet', 'Today’s plate, grocery list'),
      ('Goals', Icons.emoji_events_outlined, '/life/goals', '${s?[EntityType.goal].where((g) => g['status'] == 'inProgress').length ?? 0} in progress'),
      ('Notes & journal', Icons.menu_book_outlined, '/life/notes', '${s?[EntityType.note].length ?? 0} entries'),
      ('Knowledge', Icons.hub_outlined, '/knowledge', 'Search, links, revision, library'),
      ('Decisions', Icons.alt_route_rounded, '/life/decisions', '${s?[EntityType.decisionEntry].length ?? 0} recorded'),
      ('Life timeline', Icons.timeline_rounded, '/life/timeline', 'Milestones and important dates'),
      ('Recovery', Icons.shield_outlined, '/recovery', 'Clean streak, SOS, Focus Shield'),
      ('Reminders', Icons.alarm_outlined, '/life/reminders', '${s?[EntityType.reminder].where((r) => !r.flag('isCompleted')).length ?? 0} active'),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('LifeOS'), actions: const [TopActions()]),
      body: ListView(padding: Spacing.page, children: [
        const ModuleHeader(module: AppModule.life, title: 'Your life, organised', subtitle: 'Plan, focus and build routines around your shifts'),
        const SizedBox(height: Spacing.lg),
        StatGrid(children: [for (final t in tiles) HubTile(icon: t.$2, label: t.$1, caption: t.$4, color: c, onTap: () => context.push(t.$3))]),
      ]),
    );
  }
}

// =====================================================================================================  Tasks

enum TaskView { list, kanban, calendar }

class TasksScreen extends ConsumerStatefulWidget {
  const TasksScreen({super.key});

  @override
  ConsumerState<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends ConsumerState<TasksScreen> {
  TaskView _view = TaskView.list;
  String _filter = 'open';

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(entityListProvider(EntityType.taskItem));
    return Scaffold(
      appBar: AppBar(title: const Text('Tasks'), actions: [
        SegmentedButton<TaskView>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: TaskView.list, icon: Icon(Icons.view_list_rounded, size: 18), tooltip: 'List'),
            ButtonSegment(value: TaskView.kanban, icon: Icon(Icons.view_kanban_outlined, size: 18), tooltip: 'Kanban'),
            ButtonSegment(value: TaskView.calendar, icon: Icon(Icons.calendar_view_week_outlined, size: 18), tooltip: 'Calendar'),
          ],
          selected: {_view},
          onSelectionChanged: (v) => setState(() => _view = v.first),
        ),
        const SizedBox(width: 8),
      ]),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add task',
        backgroundColor: context.accentOf(AppModule.life),
        foregroundColor: context.onAccent,
        onPressed: () => openEditor(context, EntityType.taskItem),
        child: const Icon(Icons.add),
      ),
      body: AsyncBody(
        value: async,
        builder: (all) {
          final top = all.where((t) => t['parentTaskId'] == null).toList();
          if (top.isEmpty) {
            return EmptyState(icon: Icons.task_alt, title: 'No tasks yet', message: 'Capture everything on your mind, then plan it around your shifts.', actionLabel: 'Add task', onAction: () => openEditor(context, EntityType.taskItem));
          }
          return switch (_view) {
            TaskView.list => _list(top, all),
            TaskView.kanban => _TaskKanban(tasks: top.where((t) => t['status'] != 'archived').toList()),
            TaskView.calendar => _TaskWeek(tasks: top.where(TaskCalc.isOpen).toList()),
          };
        },
      ),
    );
  }

  Widget _list(List<Json> top, List<Json> all) {
    final now = AppTime.nowUtc();
    final filtered = top.where((t) => switch (_filter) {
          'open' => TaskCalc.isOpen(t),
          'today' => TaskCalc.isOpen(t) && (t.utc('dueAtUtc')?.isBefore(AppTime.startOfDayUtc(AppTime.today().add(const Duration(days: 1)))) ?? false),
          'done' => t['status'] == 'done',
          'archived' => t['status'] == 'archived',
          _ => true,
        }).toList()
      ..sort(TaskCalc.compare);
    String group(Json t) {
      final due = t.utc('dueAtUtc');
      if (_filter == 'done' || _filter == 'archived') return '';
      if (due == null) return 'No date';
      if (due.isBefore(AppTime.startOfDayUtc(AppTime.today()))) return 'Overdue';
      final days = AppTime.dateOnly(AppTime.local(due)).difference(AppTime.today()).inDays;
      return days == 0 ? 'Today' : days == 1 ? 'Tomorrow' : days < 7 ? 'This week' : 'Later';
    }

    const order = ['Overdue', 'Today', 'Tomorrow', 'This week', 'Later', 'No date', ''];
    final groups = {for (final g in order) g: <Json>[]};
    for (final t in filtered) {
      groups[group(t)]!.add(t);
    }
    final subtasks = <String, List<Json>>{};
    for (final t in all) {
      if (t.strOrNull('parentTaskId') case final parent?) (subtasks[parent] ??= []).add(t);
    }

    final children = <Widget>[
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final f in const ['open', 'today', 'done', 'archived', 'all'])
            Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(f.capitalized), selected: _filter == f, onSelected: (_) => setState(() => _filter = f))),
        ]),
      ),
    ];
    for (final MapEntry(key: g, value: tasks) in groups.entries) {
      if (tasks.isNotEmpty && g.isNotEmpty) children.add(SectionHeader(g));
      for (final t in tasks) {
        children.add(Padding(padding: const EdgeInsets.only(bottom: Spacing.sm), child: TaskTile(task: t, subtasks: subtasks[t.id] ?? const [], overdue: g == 'Overdue' && t.utc('dueAtUtc')!.isBefore(now))));
      }
    }
    if (filtered.isEmpty) children.add(const SizedBox(height: 300, child: EmptyState(icon: Icons.done_all, title: 'Nothing here')));
    children.add(const SizedBox(height: 80));
    return RefreshIndicator(onRefresh: () => ref.read(syncEngineProvider).sync(force: true), child: ListView(padding: Spacing.page, children: children));
  }
}

Future<void> toggleTask(WidgetRef ref, Json t) {
  final done = t['status'] != 'done';
  return ref.read(localStoreProvider).save(EntityType.taskItem, {...t, 'status': done ? 'done' : 'todo', 'completedAtUtc': done ? AppTime.isoUtc(AppTime.nowUtc()) : null});
}

class TaskTile extends ConsumerWidget {
  const TaskTile({super.key, required this.task, this.subtasks = const [], this.overdue = false});

  final Json task;
  final List<Json> subtasks;
  final bool overdue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final due = task.utc('dueAtUtc');
    final done = task['status'] == 'done';
    final meta = [
      if (due != null) DateFmt.relative(due),
      if (subtasks.isNotEmpty) '${subtasks.where((s) => s['status'] == 'done').length}/${subtasks.length} subtasks',
      if (task.strOrNull('category') != null) task.str('category'),
      if (task['recurrenceRule'] != null) 'Repeats',
    ].join(' · ');
    return AppCard(
      padding: const EdgeInsets.fromLTRB(4, 8, 12, 8),
      accent: priorityColor(task['priority'] as String?),
      onTap: () => context.push('/life/tasks/${task.id}'),
      child: Row(children: [
        Checkbox(semanticLabel: 'Done: ${task.str('title')}', value: done, onChanged: (_) => toggleTask(ref, task)),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(task.str('title'), style: Theme.of(context).textTheme.titleSmall?.copyWith(decoration: done ? TextDecoration.lineThrough : null)),
            if (meta.isNotEmpty) Text(meta, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: overdue ? AppColors.danger : null)),
          ]),
        ),
        if (task['status'] == 'inProgress') const Pill('In progress', color: AppColors.info),
        if (task['status'] == 'blocked') const Pill('Blocked', color: AppColors.warning),
      ]),
    );
  }
}

class _TaskKanban extends ConsumerWidget {
  const _TaskKanban({required this.tasks});

  final List<Json> tasks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const columns = [('todo', 'To do'), ('inProgress', 'In progress'), ('blocked', 'Blocked'), ('done', 'Done')];
    return KanbanBoard(
      columns: [for (final c in columns) KanbanColumn(c.$1, c.$2, tasks.where((t) => t['status'] == c.$1).toList()..sort(TaskCalc.compare))],
      cardBuilder: (t) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t.str('title'), style: Theme.of(context).textTheme.titleSmall),
        if (t.utc('dueAtUtc') != null) Text(DateFmt.relative(t.utc('dueAtUtc')!), style: Theme.of(context).textTheme.bodySmall),
      ]),
      accentFor: (t) => priorityColor(t['priority'] as String?),
      onTap: (t) => context.push('/life/tasks/${t.id}'),
      onMove: (t, status) => ref.read(localStoreProvider).save(EntityType.taskItem, {...t, 'status': status, 'completedAtUtc': status == 'done' ? AppTime.isoUtc(AppTime.nowUtc()) : null}),
    );
  }
}

final class KanbanColumn {
  const KanbanColumn(this.id, this.title, this.items);

  final String id;
  final String title;
  final List<Json> items;
}

/// Horizontal drag-and-drop board shared by tasks and job applications.
class KanbanBoard extends StatelessWidget {
  const KanbanBoard({super.key, required this.columns, required this.cardBuilder, required this.onMove, required this.onTap, this.accentFor, this.columnOf});

  final List<KanbanColumn> columns;
  final Widget Function(Json item) cardBuilder;
  final void Function(Json item, String columnId) onMove;
  final void Function(Json item) onTap;
  final Color Function(Json item)? accentFor;

  /// Column an item currently sits in (defaults to its `stage` or `status`); a drop on that column is ignored.
  final String Function(Json item)? columnOf;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width * 0.78;
    return ListView(
      scrollDirection: Axis.horizontal,
      padding: Spacing.page,
      children: [
        for (final col in columns)
          DragTarget<Json>(
            onWillAcceptWithDetails: (d) => columnOf != null ? columnOf!(d.data) != col.id : d.data['stage'] != col.id && d.data['status'] != col.id,
            onAcceptWithDetails: (d) => onMove(d.data, col.id),
            builder: (context, candidates, _) => Container(
              width: width.clamp(240, 340),
              margin: const EdgeInsets.only(right: Spacing.md),
              padding: const EdgeInsets.all(Spacing.sm),
              decoration: BoxDecoration(
                color: candidates.isNotEmpty ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.06) : Theme.of(context).colorScheme.surface.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(Radii.lg),
                border: Border.all(color: context.borderColor),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                  padding: const EdgeInsets.all(Spacing.sm),
                  child: Text('${col.title} · ${col.items.length}', style: Theme.of(context).textTheme.titleSmall),
                ),
                Expanded(
                  child: ListView(children: [
                    for (final item in col.items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Spacing.sm),
                        child: LongPressDraggable<Json>(
                          data: item,
                          feedback: Material(elevation: 6, borderRadius: Radii.card, child: SizedBox(width: 240, child: AppCard(child: cardBuilder(item)))),
                          childWhenDragging: Opacity(opacity: 0.4, child: AppCard(child: cardBuilder(item))),
                          child: AppCard(accent: accentFor?.call(item), onTap: () => onTap(item), child: cardBuilder(item)),
                        ),
                      ),
                    if (col.items.isEmpty) Padding(padding: const EdgeInsets.all(Spacing.md), child: Text('Long-press a card to move it here', style: Theme.of(context).textTheme.bodySmall)),
                  ]),
                ),
              ]),
            ),
          ),
      ],
    );
  }
}

class _TaskWeek extends StatelessWidget {
  const _TaskWeek({required this.tasks});

  final List<Json> tasks;

  @override
  Widget build(BuildContext context) {
    final today = AppTime.today();
    return ListView(padding: Spacing.page, children: [
      for (var i = 0; i < 14; i++)
        Builder(builder: (context) {
          final day = today.add(Duration(days: i));
          final list = tasks.where((t) => t.utc('dueAtUtc') != null && AppTime.sameDay(AppTime.local(t.utc('dueAtUtc')!), day)).toList()..sort(TaskCalc.compare);
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SectionHeader(i == 0 ? 'Today' : DateFmt.day(day)),
            if (list.isEmpty) Padding(padding: const EdgeInsets.only(left: 4, bottom: 4), child: Text('Free', style: Theme.of(context).textTheme.bodySmall)),
            for (final t in list) Padding(padding: const EdgeInsets.only(bottom: 6), child: TaskTile(task: t)),
          ]);
        }),
    ]);
  }
}

class TaskDetailScreen extends ConsumerWidget {
  const TaskDetailScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final task = ref.watch(entityProvider((EntityType.taskItem, id)));
    final s = ref.watch(snapshotProvider).value;
    return Scaffold(
      appBar: AppBar(title: const Text('Task'), actions: [
        IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.taskItem, id: id)),
      ]),
      body: AsyncBody(
        value: task,
        builder: (t) {
          if (t == null) return const EmptyState(icon: Icons.delete_outline, title: 'This task was deleted');
          final subtasks = s?[EntityType.taskItem].where((x) => x['parentTaskId'] == id).toList() ?? [];
          final checklist = (s?[EntityType.taskChecklistItem].where((x) => x['taskId'] == id).toList() ?? [])..sort((a, b) => a.dbl('sortOrder').compareTo(b.dbl('sortOrder')));
          final deps = s?[EntityType.taskDependency].where((x) => x['taskId'] == id).toList() ?? [];
          final tasks = s?.index(EntityType.taskItem) ?? {};
          final blocked = deps.any((d) => TaskCalc.isOpen(tasks[d['dependsOnTaskId']] ?? {}));
          return ListView(padding: Spacing.page, children: [
            Row(children: [
              Checkbox(semanticLabel: 'Done: ${t.str('title')}', value: t['status'] == 'done', onChanged: (_) => toggleTask(ref, t)),
              Expanded(child: Text(t.str('title'), style: Theme.of(context).textTheme.titleLarge)),
            ]),
            Wrap(spacing: 8, runSpacing: 8, children: [
              Pill(t.str('priority').humanized, color: priorityColor(t['priority'] as String?), icon: Icons.flag_rounded),
              Pill(t.str('status').humanized),
              if (t['kind'] != 'task') Pill(t.str('kind').humanized),
              if (t.utc('dueAtUtc') != null) Pill('Due ${DateFmt.relative(t.utc('dueAtUtc')!)}', icon: Icons.event),
              if (t['recurrenceRule'] != null) const Pill('Repeats', icon: Icons.repeat),
              if (blocked) const Pill('Waiting on dependencies', color: AppColors.warning, icon: Icons.link),
            ]),
            if (t['projectId'] != null) ...[
              const SizedBox(height: Spacing.sm),
              Builder(builder: (context) {
                final entries = s?[EntityType.devTimeEntry] ?? const <Json>[];
                final actual = TimeTracking.taskActualMinutes(t, entries, AppTime.nowUtc());
                final active = TimeTracking.active(entries);
                return Row(children: [
                  Expanded(
                    child: Text(
                      [
                        if (t['estimatedMinutes'] != null) 'Estimated ${DateFmt.duration(t.integer('estimatedMinutes'))}',
                        actual == null ? 'no time tracked' : 'actual ${DateFmt.duration(actual)}',
                      ].join(' · '),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  if (active?['taskItemId'] == id)
                    const Pill('Timer running', icon: Icons.timer_outlined, color: AppColors.info)
                  else
                    TextButton.icon(
                      onPressed: () => startTimerFlow(context, ref.read(localStoreProvider), t['projectId'] as String, taskId: id),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('Track time'),
                    ),
                ]);
              }),
            ],
            if (t.strOrNull('description') != null) Padding(padding: const EdgeInsets.only(top: Spacing.lg), child: Text(t.str('description'))),
            SectionHeader('Subtasks', action: 'Add', onAction: () => openEditor(context, EntityType.taskItem, initial: {'parentTaskId': id, 'priority': t['priority'], 'goalId': t['goalId'], 'projectId': t['projectId']})),
            if (subtasks.isNotEmpty) ProgressLine(value: TaskCalc.progress(subtasks), color: context.accentOf(AppModule.life), label: 'Subtask progress'),
            const SizedBox(height: Spacing.sm),
            for (final st in subtasks) Padding(padding: const EdgeInsets.only(bottom: 6), child: TaskTile(task: st)),
            SectionHeader('Checklist', action: 'Add', onAction: () => _addChecklist(context, ref, checklist.length)),
            for (final c in checklist)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: c.flag('isDone'),
                title: Text(c.str('text'), style: TextStyle(decoration: c.flag('isDone') ? TextDecoration.lineThrough : null)),
                secondary: IconButton(tooltip: 'Remove', icon: const Icon(Icons.close, size: 18), onPressed: () => ref.read(localStoreProvider).remove(EntityType.taskChecklistItem, c.id)),
                onChanged: (v) => ref.read(localStoreProvider).save(EntityType.taskChecklistItem, {...c, 'isDone': v == true}),
              ),
            SectionHeader('Depends on', action: 'Add', onAction: () => _addDependency(context, ref, t, s?[EntityType.taskItem] ?? [])),
            for (final d in deps)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(TaskCalc.isOpen(tasks[d['dependsOnTaskId']] ?? {}) ? Icons.radio_button_unchecked : Icons.check_circle, color: context.accentOf(AppModule.life)),
                title: Text(tasks[d['dependsOnTaskId']]?.str('title') ?? 'Deleted task'),
                trailing: IconButton(tooltip: 'Remove dependency', icon: const Icon(Icons.link_off), onPressed: () => ref.read(localStoreProvider).remove(EntityType.taskDependency, d.id)),
              ),
            RecordLinksSection(type: EntityType.taskItem, id: id),
            AttachmentsSection(entityType: 'TaskItem', entityId: id),
            const SizedBox(height: 40),
          ]);
        },
      ),
    );
  }

  Future<void> _addChecklist(BuildContext context, WidgetRef ref, int count) async {
    final text = await promptText(context, 'Checklist item');
    if (text != null) await ref.read(localStoreProvider).save(EntityType.taskChecklistItem, {'taskId': id, 'text': text, 'isDone': false, 'sortOrder': count});
  }

  Future<void> _addDependency(BuildContext context, WidgetRef ref, Json task, List<Json> all) async {
    final options = all.where((x) => x.id != id && TaskCalc.isOpen(x)).toList();
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => ListView(children: [
        for (final o in options) ListTile(title: Text(o.str('title')), onTap: () => Navigator.pop(c, o.id)),
        if (options.isEmpty) const ListTile(title: Text('No other open tasks')),
      ]),
    );
    if (picked != null) await ref.read(localStoreProvider).save(EntityType.taskDependency, {'taskId': id, 'dependsOnTaskId': picked});
  }
}

Future<String?> promptText(BuildContext context, String label, {String initial = ''}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(label),
      content: TextField(controller: controller, autofocus: true, textCapitalization: TextCapitalization.sentences, onSubmitted: (v) => Navigator.pop(c, v.trim().isEmpty ? null : v.trim())),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, controller.text.trim().isEmpty ? null : controller.text.trim()), child: const Text('Add')),
      ],
    ),
  );
}

// =====================================================================================================  Planner

/// Hour-by-hour day plan combining shifts, events/time blocks and tasks.
class PlannerScreen extends ConsumerStatefulWidget {
  const PlannerScreen({super.key});

  @override
  ConsumerState<PlannerScreen> createState() => _PlannerScreenState();
}

class _PlannerScreenState extends ConsumerState<PlannerScreen> {
  DateTime _day = AppTime.today();

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(snapshotProvider).value;
    final start = AppTime.startOfDayUtc(_day);
    final end = AppTime.startOfDayUtc(_day.add(const Duration(days: 1)));
    bool overlaps(DateTime? a, DateTime? b) => a != null && b != null && a.isBefore(end) && b.isAfter(start);

    final blocks = <_Block>[];
    for (final sh in s?[EntityType.workShift] ?? <Json>[]) {
      if (sh['status'] == 'cancelled' || !overlaps(sh.utc('startUtc'), sh.utc('endUtc'))) continue;
      blocks.add(_Block(sh.utc('startUtc')!, sh.utc('endUtc')!, 'Work shift${sh['status'] == 'leave' ? ' (leave)' : ''}', Icons.badge_outlined, context.accentOf(AppModule.platform), () => openEditor(context, EntityType.workShift, id: sh.id)));
    }
    for (final e in s?[EntityType.calendarEvent] ?? <Json>[]) {
      if (!overlaps(e.utc('startUtc'), e.utc('endUtc'))) continue;
      final generated = e['routineItemId'] != null;
      blocks.add(_Block(e.utc('startUtc')!, e.utc('endUtc')!, e.str('title'),
          generated ? routineKindIcon(e['routineKind'] as String?) : e['eventType'] == 'timeBlock' ? Icons.timer_outlined : Icons.event_outlined,
          context.accentOf(AppModule.life), () => openEditor(context, EntityType.calendarEvent, id: e.id),
          tag: generated
              ? '${e['linkedEntityType'] == null ? 'Routine' : e['routineKind'] == 'workout' ? 'Training plan' : 'Meal plan'}${e.flag('isUserEdited') ? ' · edited' : ''}'
              : null));
    }
    for (final i in s?[EntityType.interview] ?? <Json>[]) {
      final at = i.utc('scheduledAtUtc');
      if (!overlaps(at, at?.add(Duration(minutes: i.integer('durationMinutes', 60))))) continue;
      blocks.add(_Block(at!, at.add(Duration(minutes: i.integer('durationMinutes', 60))), 'Interview: ${i.str('roundName')}', Icons.record_voice_over_outlined, context.accentOf(AppModule.career), () => openEditor(context, EntityType.interview, id: i.id)));
    }
    blocks.sort((a, b) => a.start.compareTo(b.start));
    final tasks = (s?[EntityType.taskItem] ?? <Json>[]).where((t) => TaskCalc.isOpen(t) && t['parentTaskId'] == null && (t.utc('dueAtUtc')?.isBefore(end) ?? false)).toList()..sort(TaskCalc.compare);
    final unscheduled = (s?[EntityType.taskItem] ?? <Json>[]).where((t) => TaskCalc.isOpen(t) && t.utc('dueAtUtc') == null && TaskCalc.priorityRank(t) >= 3).toList();
    final busy = blocks.fold(0, (sum, b) => sum + b.end.difference(b.start).inMinutes.clamp(0, 1440));
    // Short recovery windows that end (next shift starts) on this day.
    final gaps = RoutinePlanner.recoveryGaps(s?[EntityType.workShift] ?? const [], s?[EntityType.routineTemplate] ?? const [])
        .where((g) => g.isShort && overlaps(g.previous.utc('endUtc'), g.next.utc('startUtc')))
        .toList();

    return Scaffold(
      appBar: AppBar(title: Text(AppTime.sameDay(_day, AppTime.today()) ? 'Today' : DateFmt.day(_day)), actions: [
        IconButton(tooltip: 'Previous day', icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => _day = _day.subtract(const Duration(days: 1)))),
        IconButton(tooltip: 'Today', icon: const Icon(Icons.today_outlined), onPressed: () => setState(() => _day = AppTime.today())),
        IconButton(tooltip: 'Next day', icon: const Icon(Icons.chevron_right), onPressed: () => setState(() => _day = _day.add(const Duration(days: 1)))),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: context.accentOf(AppModule.life),
        foregroundColor: context.onAccent,
        onPressed: () {
          final now = AppTime.now();
          final startLocal = DateTime(_day.year, _day.month, _day.day, AppTime.sameDay(_day, now) ? now.hour + 1 : 9);
          final s0 = AppTime.toUtc(startLocal);
          openEditor(context, EntityType.calendarEvent, initial: {'eventType': 'timeBlock', 'startUtc': AppTime.isoUtc(s0), 'endUtc': AppTime.isoUtc(s0.add(const Duration(hours: 1)))});
        },
        icon: const Icon(Icons.add),
        label: const Text('Time block'),
      ),
      body: ListView(padding: Spacing.page, children: [
        if (gaps.isNotEmpty) RecoveryWarningCard(gaps: gaps),
        if (s != null) DueReviewsCard(snapshot: s, day: _day),
        AppCard(
          child: Row(children: [
            Expanded(child: _kv(context, 'Scheduled', DateFmt.duration(busy))),
            Expanded(child: _kv(context, 'Free (6am–11pm)', DateFmt.duration((17 * 60 - busy).clamp(0, 1020)))),
            Expanded(child: _kv(context, 'Tasks due', '${tasks.length}')),
          ]),
        ),
        const SectionHeader('Schedule'),
        if (blocks.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('Nothing scheduled. Add time blocks to plan your day.')),
        for (final b in blocks)
          Padding(
            padding: const EdgeInsets.only(bottom: Spacing.sm),
            child: RecordTile(
              accent: b.color,
              leading: SizedBox(
                width: 52,
                child: Column(children: [
                  Text(DateFmt.time(AppTime.local(b.start)), style: Theme.of(context).textTheme.labelLarge),
                  Text(DateFmt.time(AppTime.local(b.end)), style: Theme.of(context).textTheme.bodySmall),
                ]),
              ),
              title: b.title,
              subtitle: '${DateFmt.duration(b.end.difference(b.start).inMinutes)}${b.tag == null ? '' : ' · ${b.tag}'}',
              trailing: Icon(b.icon, color: b.color),
              onTap: b.onTap,
            ),
          ),
        const SectionHeader('Tasks for the day'),
        for (final t in tasks) Padding(padding: const EdgeInsets.only(bottom: 6), child: TaskTile(task: t)),
        if (unscheduled.isNotEmpty) ...[
          const SectionHeader('High priority, no date'),
          for (final t in unscheduled.take(5)) Padding(padding: const EdgeInsets.only(bottom: 6), child: TaskTile(task: t)),
        ],
        const SizedBox(height: 80),
      ]),
    );
  }

  Widget _kv(BuildContext context, String k, String v) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(k, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: context.mutedText)),
        Text(v, style: Theme.of(context).textTheme.titleMedium),
      ]);
}

final class _Block {
  _Block(this.start, this.end, this.title, this.icon, this.color, this.onTap, {this.tag});

  final String? tag;

  final DateTime start;
  final DateTime end;
  final String title;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
}

// =====================================================================================================  Calendar

/// Month grid with an agenda for the selected day: tasks, shifts, events, interviews and financial deadlines.
class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  DateTime _month = DateTime(AppTime.today().year, AppTime.today().month);
  DateTime _selected = AppTime.today();

  List<(String, IconData, Color, VoidCallback)> _itemsOn(DataSnapshot s, DateTime day) {
    final items = <(String, IconData, Color, VoidCallback)>[];
    bool onDay(DateTime? utc) => utc != null && AppTime.sameDay(AppTime.local(utc), day);
    final key = AppTime.isoDate(day);
    for (final sh in s[EntityType.workShift].where((x) => x['shiftDate'] == key && x['status'] != 'cancelled')) {
      items.add(('Shift ${DateFmt.time(AppTime.local(sh.utc('startUtc')!))}–${DateFmt.time(AppTime.local(sh.utc('endUtc')!))}', Icons.badge_outlined, context.accentOf(AppModule.platform), () => openEditor(context, EntityType.workShift, id: sh.id)));
    }
    for (final e in s[EntityType.calendarEvent].where((x) => onDay(x.utc('startUtc')))) {
      items.add(('${DateFmt.time(AppTime.local(e.utc('startUtc')!))} ${e.str('title')}', Icons.event_outlined, context.accentOf(AppModule.life), () => openEditor(context, EntityType.calendarEvent, id: e.id)));
    }
    for (final t in s[EntityType.taskItem].where((x) => TaskCalc.isOpen(x) && onDay(x.utc('dueAtUtc')))) {
      items.add((t.str('title'), Icons.check_circle_outline, priorityColor(t['priority'] as String?), () => context.push('/life/tasks/${t.id}')));
    }
    for (final i in s[EntityType.interview].where((x) => onDay(x.utc('scheduledAtUtc')))) {
      items.add(('Interview: ${i.str('roundName')}', Icons.record_voice_over_outlined, context.accentOf(AppModule.career), () => openEditor(context, EntityType.interview, id: i.id)));
    }
    for (final sub in s[EntityType.subscription].where((x) => x['nextRenewalDate'] == key && x['status'] == 'active')) {
      items.add(('${sub.str('name')} renews · ${MoneyFmt.format(sub.integer('amountMinor'))}', Icons.autorenew_rounded, context.accentOf(AppModule.finance), () => openEditor(context, EntityType.subscription, id: sub.id)));
    }
    for (final l in s[EntityType.leaveRecord].where((x) => !day.isBefore(x.date('startDate')!) && !day.isAfter(x.date('endDate')!))) {
      items.add(('Leave: ${l.str('leaveType').humanized}', Icons.beach_access_outlined, AppColors.warning, () => openEditor(context, EntityType.leaveRecord, id: l.id)));
    }
    for (final h in s[EntityType.holiday].where((x) => x['date'] == key)) {
      items.add(('Holiday: ${h.str('name')}', Icons.celebration_outlined, AppColors.success, () => openEditor(context, EntityType.holiday, id: h.id)));
    }
    // Invest360 SIP instalments are derived from the plans (never stored as events, so they cannot be duplicated).
    for (final p in s[EntityType.sipPlan].where((x) => (x['status'] ?? 'active') == 'active' && InvestMath.planDates(x, day, day).isNotEmpty)) {
      final name = s.byId(EntityType.instrument, p['instrumentId'] as String?)?.str('name') ?? 'SIP';
      items.add(('SIP: $name · ${MoneyFmt.format(InvestMath.sipAmountOn(p, day))}', Icons.event_repeat_rounded, context.accentOf(AppModule.finance), () => context.push('/invest/sips')));
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(snapshotProvider).value;
    final first = _month;
    final leading = first.weekday - 1;
    final days = DateTime(first.year, first.month + 1, 0).day;
    final today = AppTime.today();

    return Scaffold(
      appBar: AppBar(title: Text(DateFmt.month(_month)), actions: [
        IconButton(tooltip: 'Previous month', icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1))),
        IconButton(tooltip: 'This month', icon: const Icon(Icons.today_outlined), onPressed: () => setState(() {
              _month = DateTime(today.year, today.month);
              _selected = today;
            })),
        IconButton(tooltip: 'Next month', icon: const Icon(Icons.chevron_right), onPressed: () => setState(() => _month = DateTime(_month.year, _month.month + 1))),
      ]),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add event',
        backgroundColor: context.accentOf(AppModule.life),
        foregroundColor: context.onAccent,
        onPressed: () {
          final st = AppTime.toUtc(DateTime(_selected.year, _selected.month, _selected.day, 10));
          openEditor(context, EntityType.calendarEvent, initial: {'startUtc': AppTime.isoUtc(st), 'endUtc': AppTime.isoUtc(st.add(const Duration(hours: 1))), 'eventType': 'personal', 'reminderMinutesBefore': 15});
        },
        child: const Icon(Icons.add),
      ),
      body: s == null
          ? const SkeletonList()
          : ListView(padding: Spacing.page, children: [
              Row(children: [for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S']) Expanded(child: Center(child: Text(d, style: Theme.of(context).textTheme.labelSmall)))]),
              const SizedBox(height: 4),
              GridView.count(
                crossAxisCount: 7,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (var i = 0; i < leading; i++) const SizedBox(),
                  for (var d = 1; d <= days; d++)
                    Builder(builder: (context) {
                      final day = DateTime(first.year, first.month, d);
                      final count = _itemsOn(s, day).length;
                      final selected = AppTime.sameDay(day, _selected);
                      final isToday = AppTime.sameDay(day, today);
                      final primary = Theme.of(context).colorScheme.primary;
                      return InkWell(
                        borderRadius: BorderRadius.circular(Radii.md),
                        onTap: () => setState(() => _selected = day),
                        child: Container(
                          margin: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: selected ? primary : null,
                            borderRadius: BorderRadius.circular(Radii.md),
                            border: isToday && !selected ? Border.all(color: primary) : null,
                          ),
                          alignment: Alignment.center,
                          child: FittedBox(fit: BoxFit.scaleDown, child: Column(mainAxisSize: MainAxisSize.min, children: [
                            Text('$d', style: TextStyle(color: selected ? Theme.of(context).colorScheme.onPrimary : null, fontWeight: isToday ? FontWeight.w700 : null)),
                            if (count > 0)
                              Container(width: 5, height: 5, margin: const EdgeInsets.only(top: 2), decoration: BoxDecoration(shape: BoxShape.circle, color: selected ? Theme.of(context).colorScheme.onPrimary : context.accentOf(AppModule.life))),
                          ])),
                        ),
                      );
                    }),
                ],
              ),
              SectionHeader(DateFmt.day(_selected)),
              ...() {
                final items = _itemsOn(s, _selected);
                if (items.isEmpty) return [const Padding(padding: EdgeInsets.all(8), child: Text('Nothing planned.'))];
                return [
                  for (final it in items) Padding(padding: const EdgeInsets.only(bottom: 6), child: RecordTile(title: it.$1, leading: Icon(it.$2, color: it.$3), accent: it.$3, onTap: it.$4)),
                ];
              }(),
              const SizedBox(height: 80),
            ]),
    );
  }
}

// =====================================================================================================  Shifts

class ShiftsScreen extends ConsumerWidget {
  const ShiftsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(snapshotProvider);
    if (state.isLoading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (state.hasError) return Scaffold(appBar: AppBar(title: const Text('Shifts')), body: Center(child: TextButton(onPressed: ()=>ref.invalidate(snapshotProvider), child: const Text('Could not load shifts. Retry'))));
    final s = state.value;
    final today = AppTime.today();
    final weekStart = today.subtract(Duration(days: today.weekday - 1));
    final shifts = [...?s?[EntityType.workShift]]..sort((a, b) => a.str('startUtc').compareTo(b.str('startUtc')));
    final week = shifts.where((x) {
      final d = x.date('shiftDate');
      return d != null && !d.isBefore(weekStart) && d.isBefore(weekStart.add(const Duration(days: 7)));
    });
    final weekMinutes = week.fold(0, (sum, x) => sum + ShiftCalc.workedMinutes(x));
    final overtime = week.fold(0, (sum, x) => sum + x.integer('overtimeMinutes'));
    final upcoming = shifts.where((x) => !(x.date('shiftDate')?.isBefore(today) ?? true)).take(21).toList();
    final templates = s?[EntityType.shiftTemplate] ?? [];

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Shifts'),
          bottom: const TabBar(tabs: [Tab(text: 'Schedule'), Tab(text: 'Templates'), Tab(text: 'Leave & holidays')]),
        ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: context.accentOf(AppModule.life),
          foregroundColor: context.onAccent,
          icon: const Icon(Icons.add),
          label: const Text('Shift'),
          onPressed: () => openEditor(context, EntityType.workShift),
        ),
        body: TabBarView(children: [
          ListView(padding: Spacing.page, children: [
            ShiftSyncPanel(energy: s?[EntityType.energyCheckIn] ?? [], health: s?[EntityType.healthRecord] ?? [], sleepTarget: s?[EntityType.planningProfile].firstOrNull?.integer('sleepTargetMinutes',480) ?? 480, shifts: shifts, events: s?[EntityType.calendarEvent] ?? [], tasks: s?[EntityType.taskItem] ?? []),
            ExpansionTile(title: const Text('Week & rota'), children: [
              StatGrid(children: [
                StatTile(label: 'Worked this week', value: DateFmt.duration(weekMinutes), icon: Icons.timelapse, color: context.accentOf(AppModule.life)),
                StatTile(label: 'Overtime this week', value: DateFmt.duration(overtime), icon: Icons.more_time, color: AppColors.warning),
              ]),
              if (templates.isNotEmpty) ...[
                const SizedBox(height: Spacing.md),
                OutlinedButton.icon(onPressed: () => _bulkSchedule(context, ref, templates), icon: const Icon(Icons.date_range), label: const Text('Schedule shifts from a template')),
              ],
            ]),
            const SectionHeader('Upcoming'),
            if (upcoming.isEmpty) const EmptyState(icon: Icons.badge_outlined, title: 'No upcoming shifts', message: 'Tap Add shift to enter your working hours. You can set up a repeating rota later.'),
            for (final x in upcoming)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: RecordTile(
                  accent: x['shiftType'] == 'night' ? context.accentOf(AppModule.platform) : context.accentOf(AppModule.life),
                  leading: Icon(x['shiftType'] == 'night' ? Icons.nightlight_round : Icons.wb_sunny_outlined),
                  title: DateFmt.day(x.date('shiftDate')!),
                  subtitle: '${DateFmt.time(AppTime.local(x.utc('startUtc')!))} – ${DateFmt.time(AppTime.local(x.utc('endUtc')!))}'
                      '${AppTime.sameDay(AppTime.local(x.utc('endUtc')!), x.date('shiftDate')!) ? '' : ' (+1 day)'} · ${DateFmt.duration(ShiftCalc.workedMinutes(x))}',
                  trailing: x['status'] == 'scheduled' ? null : Pill(x.str('status').humanized),
                  onTap: () => openEditor(context, EntityType.workShift, id: x.id),
                ),
              ),
            const SizedBox(height: 80),
          ]),
          ListView(padding: Spacing.page, children: [
            for (final t in templates)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: RecordTile(
                  title: t.str('name'),
                  subtitle: '${t.str('startTime').substring(0, 5)} – ${t.str('endTime').substring(0, 5)} · break ${t.integer('breakMinutes')}m · ${t.str('shiftType').humanized}',
                  leading: const Icon(Icons.view_agenda_outlined),
                  onTap: () => openEditor(context, EntityType.shiftTemplate, id: t.id),
                ),
              ),
            const SizedBox(height: Spacing.md),
            OutlinedButton.icon(onPressed: () => openEditor(context, EntityType.shiftTemplate), icon: const Icon(Icons.add), label: const Text('New template')),
          ]),
          ListView(padding: Spacing.page, children: [
            const SectionHeader('Leave'),
            for (final l in [...?s?[EntityType.leaveRecord]]..sort((a, b) => b.str('startDate').compareTo(a.str('startDate'))))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: RecordTile(
                  title: '${l.str('leaveType').humanized} leave',
                  subtitle: '${DateFmt.date(l.date('startDate')!)} – ${DateFmt.date(l.date('endDate')!)} · ${l.date('endDate')!.difference(l.date('startDate')!).inDays + 1} day(s)',
                  trailing: Pill(l.str('status').humanized),
                  onTap: () => openEditor(context, EntityType.leaveRecord, id: l.id),
                ),
              ),
            OutlinedButton.icon(onPressed: () => openEditor(context, EntityType.leaveRecord), icon: const Icon(Icons.add), label: const Text('Record leave')),
            const SectionHeader('Holidays'),
            for (final h in [...?s?[EntityType.holiday]]..sort((a, b) => a.str('date').compareTo(b.str('date'))))
              Padding(padding: const EdgeInsets.only(bottom: 6), child: RecordTile(title: h.str('name'), subtitle: DateFmt.date(h.date('date')!), onTap: () => openEditor(context, EntityType.holiday, id: h.id))),
            OutlinedButton.icon(onPressed: () => openEditor(context, EntityType.holiday), icon: const Icon(Icons.add), label: const Text('Add holiday')),
          ]),
        ]),
      ),
    );
  }

  /// Creates shifts from a template for each selected weekday in a date range (rotational rota support).
  Future<void> _bulkSchedule(BuildContext context, WidgetRef ref, List<Json> templates) async {
    Json template = templates.first;
    final cycle = <Json>[];
    final range = await showDateRangePicker(context: context, firstDate: AppTime.today().subtract(const Duration(days: 30)), lastDate: AppTime.today().add(const Duration(days: 365)));
    if (range == null || !context.mounted) return;
    final weekdays = <int>{1, 2, 3, 4, 5};
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Schedule shifts'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<Json>(
              isExpanded: true,
              initialValue: template,
              decoration: const InputDecoration(labelText: 'Template'),
              items: [for (final t in templates) DropdownMenuItem(value: t, child: Text(t.str('name'), overflow: TextOverflow.ellipsis))],
              onChanged: (v) => set(() => template = v ?? template),
            ),
            const SizedBox(height: 12),
            const Text('Optional repeating daily rotation (selection order):'),
            Wrap(spacing: 4, children: [for (final t in templates)
              FilterChip(label: Text(t.str('name')), selected: cycle.contains(t), onSelected: (v) => set(() { if (v) { cycle.add(t); } else { cycle.remove(t); } })),
            ]),
            if (cycle.isNotEmpty) Text(cycle.map((t)=>t.str('name')).join(' ? ')),
            const SizedBox(height: 12),
            Wrap(spacing: 4, children: [
              for (final (i, d) in const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'].indexed)
                FilterChip(label: Text(d), selected: weekdays.contains(i + 1), onSelected: (v) => set(() => v ? weekdays.add(i + 1) : weekdays.remove(i + 1))),
            ]),
          ]),
          actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Create'))],
        ),
      ),
    );
    if (ok != true) return;
    final store = ref.read(localStoreProvider);
    final existing = (await store.all(EntityType.workShift)).map((x) => x['shiftDate']).toSet();
    final holidays = (await store.all(EntityType.holiday)).map((h)=>h.str('date')).toSet();
    final leave = (await store.all(EntityType.leaveRecord)).where((l)=>const {'approved','taken'}.contains(l['status'])).toList();
    var created = 0;
    for (var d = range.start; !d.isAfter(range.end); d = d.add(const Duration(days: 1))) {
      if (!weekdays.contains(d.weekday) || existing.contains(AppTime.isoDate(d)) || holidays.contains(AppTime.isoDate(d)) || leave.any((l)=>l.date('startDate') != null && l.date('endDate') != null && !d.isBefore(l.date('startDate')!) && !d.isAfter(l.date('endDate')!))) continue;
      if (cycle.isNotEmpty) template = cycle[d.difference(range.start).inDays % cycle.length];
      final (st, en) = ShiftCalc.interval(d, template.str('startTime'), template.str('endTime'));
      await store.save(EntityType.workShift, {
        ...ShiftSyncCalc.cabDefaults(template, d, en),
        'shiftDate': AppTime.isoDate(d),
        'shiftTemplateId': template.id,
        'shiftType': template['shiftType'],
        'status': 'scheduled',
        'startUtc': AppTime.isoUtc(st),
        'endUtc': AppTime.isoUtc(en),
        'breakMinutes': template.integer('breakMinutes'),
        'overtimeMinutes': 0,
      });
      created++;
    }
    if (context.mounted) showSnack(context, 'Created $created shift(s). Existing days were skipped.');
  }
}

// =====================================================================================================  Habits

class HabitsScreen extends ConsumerWidget {
  const HabitsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(snapshotProvider).value;
    final today = AppTime.today();
    final habits = (s?[EntityType.habit] ?? []).where((h) => h['isArchived'] != true).toList();
    final logs = s?[EntityType.habitLog] ?? [];
    final c = context.accentOf(AppModule.life);

    // Completion rate for the last 7 days across all habits.
    final spots = <FlSpot>[];
    for (var i = 6; i >= 0; i--) {
      final d = today.subtract(Duration(days: i));
      final scheduled = habits.where((h) => HabitCalc.isScheduled(h, d)).toList();
      final done = scheduled.where((h) => HabitCalc.countOn(logs.where((l) => l['habitId'] == h.id), d) >= h.integer('targetCount', 1)).length;
      spots.add(FlSpot((6 - i).toDouble(), scheduled.isEmpty ? 0 : done / scheduled.length * 100));
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Habits')),
      floatingActionButton: FloatingActionButton(tooltip: 'Add habit', backgroundColor: c, foregroundColor: context.onAccent, onPressed: () => openEditor(context, EntityType.habit), child: const Icon(Icons.add)),
      body: habits.isEmpty
          ? EmptyState(icon: Icons.repeat_rounded, title: 'No habits yet', message: 'Small daily actions compound. Start with one.', actionLabel: 'Add habit', onAction: () => openEditor(context, EntityType.habit))
          : ListView(padding: Spacing.page, children: [
              AppCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Consistency – last 7 days', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: Spacing.md),
                  SizedBox(
                    height: 120,
                    child: BarChart(BarChartData(
                      maxY: 100,
                      gridData: const FlGridData(show: false),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        leftTitles: const AxisTitles(),
                        rightTitles: const AxisTitles(),
                        topTitles: const AxisTitles(),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            getTitlesWidget: (v, _) => Text(['M', 'T', 'W', 'T', 'F', 'S', 'S'][today.subtract(Duration(days: 6 - v.toInt())).weekday - 1], style: Theme.of(context).textTheme.labelSmall),
                          ),
                        ),
                      ),
                      barGroups: [for (final sp in spots) BarChartGroupData(x: sp.x.toInt(), barRods: [BarChartRodData(toY: sp.y, color: c, width: 18, borderRadius: BorderRadius.circular(4))])],
                    )),
                  ),
                ]),
              ),
              for (final h in habits.where(suggestsWorkoutLink))
                WorkoutHabitCard(key: ValueKey('workout-link-${h.id}'), habit: h),
              const SectionHeader('Today'),
              for (final h in habits)
                Builder(builder: (context) {
                  final hl = logs.where((l) => l['habitId'] == h.id).toList();
                  final count = HabitCalc.countOn(hl, today);
                  final target = h.integer('targetCount', 1);
                  final scheduled = HabitCalc.isScheduled(h, today);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: RecordTile(
                      accent: c,
                      title: h.str('name'),
                      subtitle: '🔥 ${HabitCalc.streak(h, hl, today)} day streak · ${(HabitCalc.consistency(h, hl, today) * 100).round()}% in 30 days${scheduled ? '' : ' · rest day'}',
                      onTap: () => openEditor(context, EntityType.habit, id: h.id),
                      trailing: scheduled
                          ? FilledButton.tonal(
                              onPressed: () => _log(ref, h, hl, today),
                              child: Text(count >= target ? '✓ $count/$target' : '$count/$target'),
                            )
                          : null,
                    ),
                  );
                }),
              const SizedBox(height: 80),
            ]),
    );
  }

  /// One log per habit per day; tapping increments it (wrapping back to 0 after the target).
  Future<void> _log(WidgetRef ref, Json habit, List<Json> logs, DateTime day) async {
    final key = AppTime.isoDate(day);
    final existing = logs.where((l) => l['date'] == key).firstOrNull;
    final target = habit.integer('targetCount', 1);
    final store = ref.read(localStoreProvider);
    if (existing == null) {
      await store.save(EntityType.habitLog, {'habitId': habit.id, 'date': key, 'count': 1});
    } else {
      final next = existing.integer('count', 1) + 1;
      await store.save(EntityType.habitLog, {...existing, 'count': next > target ? 0 : next});
    }
  }
}

class HealthScreen extends ConsumerWidget {
  const HealthScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => EntityListScreen(
        type: EntityType.healthRecord,
        title: 'Health & wellness',
        header: (context, _) {
          final s = ref.watch(snapshotProvider).value;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (s != null) WeightGoalCard(snapshot: s),
            const SizedBox(height: Spacing.sm),
            Wrap(spacing: Spacing.sm, children: [
              ActionChip(avatar: const Icon(Icons.bedtime_outlined, size: 18), label: const Text('Log sleep'), onPressed: () => context.push('/life/sleep')),
              ActionChip(avatar: const Icon(Icons.bolt_outlined, size: 18), label: const Text('Energy check-in'), onPressed: () => context.push('/checkin')),
              ActionChip(avatar: const Icon(Icons.fitness_center, size: 18), label: const Text('Workouts'), onPressed: () => context.push('/life/fitness')),
              ActionChip(avatar: const Icon(Icons.restaurant_menu, size: 18), label: const Text('Today’s plate'), onPressed: () => context.push('/life/diet')),
              ActionChip(
                avatar: const Icon(Icons.flag_outlined, size: 18),
                label: const Text('Weight goal'),
                onPressed: () => openEditor(context, EntityType.goal, initial: {'area': 'health', 'targetMetric': 'weight', 'title': 'Reach target weight', 'status': 'inProgress'}),
              ),
            ]),
          ]);
        },
        emptyIcon: Icons.favorite_outline,
        emptyMessage: 'Track sleep, water, weight and workouts. Core360 does not provide medical advice.',
        sort: (a, b) => b.str('date').compareTo(a.str('date')),
        groupBy: (r) => DateFmt.day(r.date('date')!),
        filters: [
          const ListFilter('All', _all),
          for (final m in const ['sleep', 'water', 'weight', 'workout', 'meal', 'steps', 'mood']) ListFilter(m.capitalized, (r) => r['metric'] == m),
        ],
        tileBuilder: (context, r) => RecordTile(
          leading: Icon(switch (r['metric']) {
            'sleep' => Icons.bedtime_outlined,
            'water' => Icons.water_drop_outlined,
            'weight' => Icons.monitor_weight_outlined,
            'workout' => Icons.fitness_center,
            'meal' => Icons.restaurant_outlined,
            'steps' => Icons.directions_walk,
            _ => Icons.mood,
          }),
          title: '${r.str('metric').capitalized}: ${(r['value'] as num?)?.toStringAsFixed(r['metric'] == 'weight' ? 1 : 0) ?? ''} ${r.str('unit')}',
          subtitle: r.strOrNull('notes'),
          onTap: () => openEditor(context, EntityType.healthRecord, id: r.id),
        ),
      );
}

bool _all(Json _) => true;

// =====================================================================================================  Goals

class GoalsScreen extends ConsumerWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final milestones = ref.watch(entityListProvider(EntityType.goalMilestone)).value ?? [];
    return EntityListScreen(
      type: EntityType.goal,
      title: 'Goals',
      emptyIcon: Icons.emoji_events_outlined,
      emptyMessage: 'Set short and long-term goals across life, finance and career.',
      filters: [
        ListFilter('Active', (g) => g['status'] == 'inProgress' || g['status'] == 'notStarted'),
        const ListFilter('Short term', _shortTerm),
        const ListFilter('Long term', _longTerm),
        ListFilter('Completed', (g) => g['status'] == 'completed'),
        const ListFilter('All', _all),
      ],
      sort: (a, b) => (a['targetDate'] as String? ?? '9999').compareTo(b['targetDate'] as String? ?? '9999'),
      tileBuilder: (context, g) {
        final ms = milestones.where((m) => m['goalId'] == g.id).toList();
        final progress = g['status'] == 'completed' ? 1.0 : TaskCalc.progress(ms);
        final module = switch (g['area']) { 'finance' => AppModule.finance, 'career' || 'learning' => AppModule.career, _ => AppModule.life };
        return AppCard(
          accent: context.accentOf(module),
          onTap: () => context.push('/life/goals/${g.id}'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(g.str('title'), style: Theme.of(context).textTheme.titleSmall)),
              Pill(g.str('horizon').humanized),
            ]),
            const SizedBox(height: Spacing.sm),
            ProgressLine(value: progress, color: context.accentOf(module), label: 'Goal progress'),
            const SizedBox(height: 4),
            Text('${ms.where((m) => m.flag('isCompleted')).length}/${ms.length} milestones${g.date('targetDate') == null ? '' : ' · due ${DateFmt.date(g.date('targetDate')!)}'}', style: Theme.of(context).textTheme.bodySmall),
          ]),
        );
      },
    );
  }
}

bool _shortTerm(Json g) => g['horizon'] == 'shortTerm' && g['status'] != 'completed';

bool _longTerm(Json g) => g['horizon'] == 'longTerm' && g['status'] != 'completed';

class GoalDetailScreen extends ConsumerWidget {
  const GoalDetailScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goal = ref.watch(entityProvider((EntityType.goal, id)));
    final s = ref.watch(snapshotProvider).value;
    return Scaffold(
      appBar: AppBar(title: const Text('Goal'), actions: [IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.goal, id: id))]),
      body: AsyncBody(
        value: goal,
        builder: (g) {
          if (g == null) return const EmptyState(icon: Icons.delete_outline, title: 'This goal was deleted');
          final ms = (s?[EntityType.goalMilestone].where((m) => m['goalId'] == id).toList() ?? [])..sort((a, b) => a.dbl('sortOrder').compareTo(b.dbl('sortOrder')));
          final tasks = s?[EntityType.taskItem].where((t) => t['goalId'] == id).toList() ?? [];
          final done = ms.where((m) => m.flag('isCompleted')).length + tasks.where((t) => t['status'] == 'done').length;
          final total = ms.length + tasks.length;
          return ListView(padding: Spacing.page, children: [
            Text(g.str('title'), style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: Spacing.sm),
            Wrap(spacing: 8, children: [Pill(g.str('area').humanized), Pill(g.str('horizon').humanized), Pill(g.str('status').humanized)]),
            if (g.strOrNull('description') != null) Padding(padding: const EdgeInsets.only(top: Spacing.md), child: Text(g.str('description'))),
            const SizedBox(height: Spacing.lg),
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('$done of $total steps complete', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: Spacing.sm),
                ProgressLine(value: total == 0 ? 0 : done / total, color: context.accentOf(AppModule.life), label: 'Goal progress'),
                if (g.date('targetDate') != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Target: ${DateFmt.date(g.date('targetDate')!)} (${g.date('targetDate')!.difference(AppTime.today()).inDays} days)', style: Theme.of(context).textTheme.bodySmall)),
                if (g['targetAmountMinor'] != null) Text('Target amount: ${MoneyFmt.format(g.integer('targetAmountMinor'))}', style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
            SectionHeader('Milestones', action: 'Add', onAction: () async {
              final title = await promptText(context, 'Milestone');
              if (title != null) await ref.read(localStoreProvider).save(EntityType.goalMilestone, {'goalId': id, 'title': title, 'isCompleted': false, 'sortOrder': ms.length});
            }),
            for (final m in ms)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: m.flag('isCompleted'),
                title: Text(m.str('title')),
                subtitle: m.date('dueDate') == null ? null : Text('Due ${DateFmt.date(m.date('dueDate')!)}'),
                onChanged: (v) => ref.read(localStoreProvider).save(EntityType.goalMilestone, {...m, 'isCompleted': v == true}),
                secondary: IconButton(tooltip: 'Edit milestone', icon: const Icon(Icons.edit_outlined, size: 18), onPressed: () => openEditor(context, EntityType.goalMilestone, id: m.id)),
              ),
            SectionHeader('Linked tasks', action: 'Add', onAction: () => openEditor(context, EntityType.taskItem, initial: {'goalId': id})),
            for (final t in tasks) Padding(padding: const EdgeInsets.only(bottom: 6), child: TaskTile(task: t)),
            RecordLinksSection(type: EntityType.goal, id: id),
            const SizedBox(height: 40),
          ]);
        },
      ),
    );
  }
}

// =====================================================================================================  Notes

class NotesScreen extends StatelessWidget {
  const NotesScreen({super.key});

  @override
  Widget build(BuildContext context) => EntityListScreen(
        type: EntityType.note,
        title: 'Notes & journal',
        emptyIcon: Icons.menu_book_outlined,
        emptyMessage: 'Private notes and journal entries, encrypted on your device.',
        filters: [
          const ListFilter('All', _all),
          ListFilter('Notes', (n) => n['kind'] == 'note'),
          ListFilter('Journal', (n) => n['kind'] == 'journal'),
          ListFilter('Favourites', (n) => n.flag('isFavorite')),
        ],
        sort: (a, b) {
          final fav = (b.flag('isFavorite') ? 1 : 0).compareTo(a.flag('isFavorite') ? 1 : 0);
          return fav != 0 ? fav : b.str('entryDate').compareTo(a.str('entryDate'));
        },
        groupBy: (n) => DateFmt.month(n.date('entryDate') ?? AppTime.today()),
        tileBuilder: (context, n) => RecordTile(
          leading: Icon(n['kind'] == 'journal' ? Icons.auto_stories_outlined : Icons.sticky_note_2_outlined, color: context.accentOf(AppModule.life)),
          title: n.strOrNull('title') ?? n.str('content').split('\n').first,
          subtitle: [if (n.date('entryDate') case final d?) DateFmt.date(d), if (n['mood'] != null) 'Mood ${n['mood']}/5', if (n.strOrNull('tags') != null) n.str('tags')].join(' · '),
          trailing: n.flag('isFavorite') ? const Icon(Icons.star_rounded, color: AppColors.warning) : null,
          onTap: () => openRecord(context, EntityType.note, n),
        ),
      );
}

class RemindersScreen extends ConsumerWidget {
  const RemindersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => EntityListScreen(
        type: EntityType.reminder,
        title: 'Reminders',
        emptyIcon: Icons.alarm_outlined,
        emptyMessage: 'Reminders notify you even when you are offline.',
        filters: [ListFilter('Active', (r) => !r.flag('isCompleted')), ListFilter('Done', (r) => r.flag('isCompleted'))],
        sort: (a, b) => a.str('remindAtUtc').compareTo(b.str('remindAtUtc')),
        tileBuilder: (context, r) => RecordTile(
          leading: Checkbox(semanticLabel: 'Done: ${r.str('title')}', value: r.flag('isCompleted'), onChanged: (v) => ref.read(localStoreProvider).save(EntityType.reminder, {...r, 'isCompleted': v == true})),
          title: r.str('title'),
          subtitle: '${DateFmt.relative(r.utc('snoozedUntilUtc') ?? r.utc('remindAtUtc')!)} · ${r.str('category').humanized}${r['recurrenceRule'] != null ? ' · repeats' : ''}',
          trailing: r.flag('isCompleted')
              ? null
              : IconButton(
                  tooltip: 'Snooze 1 hour',
                  icon: const Icon(Icons.snooze),
                  onPressed: () => ref.read(localStoreProvider).save(EntityType.reminder, {...r, 'snoozedUntilUtc': AppTime.isoUtc(AppTime.nowUtc().add(const Duration(hours: 1)))}),
                ),
          onTap: () => openEditor(context, EntityType.reminder, id: r.id),
        ),
      );
}
