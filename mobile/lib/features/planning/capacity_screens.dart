import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/utils/json.dart';
import '../../core/domain/capacity.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import '../shiftwork/forecast_screens.dart';

final capacityRoutes = <RouteBase>[
  GoRoute(path: '/life/capacity', builder: (_, _) => const CapacityScreen()),
];

String hours(int minutes) => DateFmt.duration(minutes);

Color capacityColor(CapacityStatus s) => switch (s) {
      CapacityStatus.ok => AppColors.success,
      CapacityStatus.tight => AppColors.warning,
      CapacityStatus.overcommitted => AppColors.danger,
    };

String capacityMessage(CapacityResult c) => switch (c.status) {
      CapacityStatus.overcommitted =>
        'Overcommitted: ${hours(c.allocatedMinutes)} allocated but only ${hours(c.freeMinutes)} free – ${hours(c.allocatedMinutes - c.freeMinutes)} too much. Reduce a commitment or move hours to next week.',
      CapacityStatus.tight => 'Tight: ${hours(c.allocatedMinutes)} of ${hours(c.freeMinutes)} free hours allocated – little slack for a bad night or overtime.',
      CapacityStatus.ok => '${hours(c.freeMinutes - c.allocatedMinutes)} free after your commitments.',
    };

/// Allocated vs free with the overcommit message.
class CapacitySummary extends StatelessWidget {
  const CapacitySummary({super.key, required this.capacity});

  final CapacityResult capacity;

  @override
  Widget build(BuildContext context) {
    final c = capacity;
    final color = capacityColor(c.status);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text('${hours(c.allocatedMinutes)} allocated of ${hours(c.freeMinutes)} free', style: Theme.of(context).textTheme.titleSmall)),
        if (c.status != CapacityStatus.ok) Pill(c.status == CapacityStatus.tight ? 'Tight' : 'Overcommitted', color: color, icon: Icons.warning_amber_rounded),
      ]),
      const SizedBox(height: Spacing.sm),
      ProgressLine(value: c.freeMinutes == 0 ? (c.allocatedMinutes > 0 ? 2 : 0) : c.allocatedMinutes / c.freeMinutes, color: color, label: 'Allocated of free hours'),
      const SizedBox(height: Spacing.xs),
      Text(capacityMessage(c), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.status == CapacityStatus.ok ? context.mutedText : color)),
    ]);
  }
}

/// Dashboard card: this week's capacity. Hidden until the user has a commitment.
class CapacityCard extends StatelessWidget {
  const CapacityCard({super.key, required this.snapshot, required this.today});

  final DataSnapshot snapshot;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    if (Capacity.activeCommitments(snapshot[EntityType.commitment]).isEmpty) return const SizedBox.shrink();
    final (cap, weekly) = Capacity.forWeek(snapshot, today);
    return AppCard(
      accent: capacityColor(cap.status),
      onTap: () => context.push('/life/capacity'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CapacitySummary(capacity: cap),
        const SizedBox(height: Spacing.sm),
        for (final w in weekly.take(3)) _CommitmentRow(week: w, dense: true),
      ]),
    );
  }
}

class _CommitmentRow extends StatelessWidget {
  const _CommitmentRow({required this.week, this.dense = false});

  final CommitmentWeek week;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final w = week;
    final ratio = w.allocatedMinutes == 0 ? (w.actualMinutes > 0 ? 1.0 : 0.0) : w.actualMinutes / w.allocatedMinutes;
    final sources = [
      if (w.studyMinutes > 0) 'study ${hours(w.studyMinutes)}',
      if (w.routineMinutes > 0) 'close-out ${hours(w.routineMinutes)}',
      if (w.taskMinutes > 0) 'tasks ${hours(w.taskMinutes)}',
    ];
    final body = Padding(
      padding: EdgeInsets.symmetric(vertical: dense ? 4 : Spacing.sm),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(w.name, style: Theme.of(context).textTheme.bodyMedium)),
          Text('${hours(w.actualMinutes)} / ${hours(w.allocatedMinutes)}', style: Theme.of(context).textTheme.labelLarge),
        ]),
        const SizedBox(height: 4),
        // Doing more than planned is fine here – show it full rather than as an error.
        ProgressLine(value: ratio > 1 ? 1 : ratio, color: context.accentOf(AppModule.life), label: '${w.name} actual of allocated'),
        if (!dense && sources.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(sources.join(' · '), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.mutedText)),
        ],
      ]),
    );
    return dense ? body : InkWell(onTap: () => openEditor(context, EntityType.commitment, id: w.commitment.id), child: body);
  }
}

/// Weekly capacity planner: free hours after shifts, sleep, meals and commute, and commitments against them.
class CapacityScreen extends ConsumerStatefulWidget {
  const CapacityScreen({super.key});

  @override
  ConsumerState<CapacityScreen> createState() => _CapacityScreenState();
}

class _CapacityScreenState extends ConsumerState<CapacityScreen> {
  DateTime _week = Capacity.weekStart(AppTime.today());

  void _move(int weeks) => setState(() => _week = DateTime(_week.year, _week.month, _week.day + 7 * weeks));

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Weekly capacity'), actions: [
        if (snap.value != null) IconButton(tooltip: 'Planning settings', icon: const Icon(Icons.tune), onPressed: () => openPlanningSettings(context, snap.value!)),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => openEditor(context, EntityType.commitment),
        icon: const Icon(Icons.add),
        label: const Text('Commitment'),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final (cap, weekly) = Capacity.forWeek(s, _week);
          final end = DateTime(_week.year, _week.month, _week.day + 6);
          return ListView(padding: const EdgeInsets.fromLTRB(Spacing.lg, Spacing.sm, Spacing.lg, 96), children: [
            Row(children: [
              IconButton(tooltip: 'Previous week', icon: const Icon(Icons.chevron_left), onPressed: () => _move(-1)),
              Expanded(child: Text('${DateFmt.shortDate(_week)} – ${DateFmt.shortDate(end)}', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium)),
              IconButton(tooltip: 'Next week', icon: const Icon(Icons.chevron_right), onPressed: () => _move(1)),
            ]),
            AppCard(child: CapacitySummary(capacity: cap)),
            const SectionHeader('Where the week goes'),
            AppCard(
              child: Column(children: [
                for (final (label, minutes, icon) in [
                  ('Week', cap.totalMinutes, Icons.calendar_view_week),
                  ('Shifts (${cap.shiftDays} day${cap.shiftDays == 1 ? '' : 's'})', -cap.shiftMinutes, Icons.badge_outlined),
                  ('Sleep target × 7', -cap.sleepMinutes, Icons.bedtime_outlined),
                  ('Routine meals', -cap.mealMinutes, Icons.restaurant_outlined),
                  ('Commute', -cap.commuteMinutes, Icons.directions_bus_outlined),
                  ('Free', cap.freeMinutes, Icons.hourglass_empty),
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      Icon(icon, size: 18, color: context.mutedText),
                      const SizedBox(width: Spacing.sm),
                      Expanded(child: Text(label)),
                      Text(minutes < 0 ? '− ${hours(-minutes)}' : hours(minutes), style: Theme.of(context).textTheme.labelLarge),
                    ]),
                  ),
                if (cap.commuteMinutes == 0)
                  Text('Add your commute in planning settings – it cannot be measured from the workplace geofence alone.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.mutedText)),
              ]),
            ),
            const SectionHeader('Commitments'),
            if (weekly.isEmpty)
              const EmptyState(icon: Icons.track_changes, title: 'No commitments yet', message: 'Add exam prep, job prep, fitness or a project with hours per week.')
            else
              AppCard(child: Column(children: [for (final w in weekly) _CommitmentRow(week: w)])),
            const SizedBox(height: Spacing.sm),
            Text(
              'Actual hours come from study sessions, close-out actuals of routine items and completed tasks linked to a commitment. On a day where both a '
              'study session and a close-out are logged, the larger one counts so the same time is not counted twice.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.mutedText),
            ),
          ]);
        },
      ),
    );
  }
}
