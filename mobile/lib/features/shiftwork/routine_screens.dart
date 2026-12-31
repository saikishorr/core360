import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/fitness_data.dart';
import '../../core/domain/routine.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';

final routineRoutes = <RouteBase>[
  GoRoute(path: '/life/routines', builder: (_, _) => const RoutinesScreen()),
  GoRoute(path: '/life/routines/:id', builder: (_, s) => RoutineDetailScreen(id: s.pathParameters['id']!)),
];

IconData routineKindIcon(String? kind) => switch (kind) {
      'sleep' => Icons.bedtime_outlined,
      'meal' => Icons.restaurant_outlined,
      'study' => Icons.school_outlined,
      'workout' => Icons.fitness_center,
      _ => Icons.timer_outlined,
    };

String describeRoutineItem(Json item) {
  final duration = DateFmt.duration(item.integer('durationMinutes', 30));
  if (item['anchor'] == 'dayStart') {
    final m = item.integer('offsetMinutes');
    return '${AppTime.isoTime((m ~/ 60) % 24, m % 60).substring(0, 5)} · $duration';
  }
  final off = item.integer('offsetMinutes');
  final anchor = item['anchor'] == 'shiftStart' ? 'shift start' : 'shift end';
  final rel = off == 0 ? 'At $anchor' : '${DateFmt.duration(off.abs())} ${off < 0 ? 'before' : 'after'} $anchor';
  final reminder = item.intOrNull('reminderMinutesBefore');
  return '$rel · $duration${reminder == null ? '' : ' · reminder ${reminder}m before'}';
}

/// Re-applies routines to the coming week after a template or item change (generated, unedited blocks only).
Future<void> applyRoutineChanges(BuildContext context, WidgetRef ref) async {
  await refreshUpcomingRoutine(ref.read(localStoreProvider), days: 14);
  await refreshUpcomingFitness(ref.read(localStoreProvider), days: 14);
  if (context.mounted) showSnack(context, 'Plan for the next 14 days updated. Blocks you edited were left alone.');
}

class RoutinesScreen extends ConsumerWidget {
  const RoutinesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Shift routines')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: context.accentOf(AppModule.life),
        foregroundColor: context.onAccent,
        icon: const Icon(Icons.add),
        label: const Text('Routine'),
        onPressed: () => openEditor(context, EntityType.routineTemplate),
      ),
      body: AsyncBody(
        value: snapshot,
        builder: (s) {
          final templates = [...s[EntityType.routineTemplate]]..sort((a, b) => a.str('name').compareTo(b.str('name')));
          final shiftTemplates = s.index(EntityType.shiftTemplate);
          final gaps = RoutinePlanner.recoveryGaps(s[EntityType.workShift], templates).where((g) => g.isShort && g.next.utc('startUtc')!.isAfter(AppTime.nowUtc())).toList();
          return ListView(padding: Spacing.page, children: [
            const Text('Plan sleep, meals, study and workouts around your shift. Items are anchored to the shift start or end, '
                'so when a shift moves, its plan moves with it. Blocks you edit by hand are never changed.'),
            const SizedBox(height: Spacing.md),
            if (gaps.isNotEmpty) RecoveryWarningCard(gaps: gaps),
            if (templates.isEmpty)
              EmptyState(
                icon: Icons.schedule_outlined,
                title: 'No routines yet',
                message: 'Create a shift-day routine (and optionally an off-day one). Templates can be tied to a shift template, e.g. Night.',
                actionLabel: 'Create routine',
                onAction: () => openEditor(context, EntityType.routineTemplate),
              ),
            for (final t in templates)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: RecordTile(
                  leading: Icon(t['appliesTo'] == 'offDay' ? Icons.weekend_outlined : Icons.badge_outlined),
                  title: t.str('name'),
                  subtitle: [
                    t['appliesTo'] == 'offDay' ? 'Off days' : (shiftTemplates[t['shiftTemplateId']]?.str('name') ?? 'All shift days'),
                    '${s[EntityType.routineItem].where((i) => i['routineTemplateId'] == t.id).length} item(s)',
                    if (t['isActive'] == false) 'inactive',
                  ].join(' · '),
                  onTap: () => context.push('/life/routines/${t.id}'),
                ),
              ),
            if (templates.isNotEmpty) ...[
              const SizedBox(height: Spacing.md),
              OutlinedButton.icon(onPressed: () => applyRoutineChanges(context, ref), icon: const Icon(Icons.refresh), label: const Text('Update the next 14 days')),
            ],
            const SizedBox(height: 80),
          ]);
        },
      ),
    );
  }
}

class RoutineDetailScreen extends ConsumerWidget {
  const RoutineDetailScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final template = ref.watch(entityProvider((EntityType.routineTemplate, id)));
    final items = ref.watch(childListProvider((EntityType.routineItem, id)));
    return AsyncBody(
      value: template,
      builder: (t) {
        if (t == null) return const Scaffold(body: EmptyState(icon: Icons.search_off, title: 'Routine not found'));
        final offDay = t['appliesTo'] == 'offDay';
        return Scaffold(
          appBar: AppBar(title: Text(t.str('name')), actions: [
            IconButton(tooltip: 'Edit routine', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.routineTemplate, id: id)),
          ]),
          floatingActionButton: FloatingActionButton.extended(
            backgroundColor: context.accentOf(AppModule.life),
            foregroundColor: context.onAccent,
            icon: const Icon(Icons.add),
            label: const Text('Item'),
            onPressed: () async {
              final saved = await openEditor(context, EntityType.routineItem, initial: {'routineTemplateId': id, if (offDay) 'anchor': 'dayStart', if (offDay) 'offsetMinutes': 9 * 60});
              if (saved == true && context.mounted) await applyRoutineChanges(context, ref);
            },
          ),
          body: AsyncBody(
            value: items,
            builder: (list) {
              final sorted = [...list]..sort((a, b) => a.dbl('sortOrder').compareTo(b.dbl('sortOrder')));
              return ListView(padding: Spacing.page, children: [
                AppCard(
                  child: Text(offDay
                      ? 'Used on days without a scheduled shift. Items start at a time of day.'
                      : 'Minimum sleep between shifts: ${DateFmt.duration(t.integer('minSleepMinutes', 420))} · not available for sleep: ${DateFmt.duration(t.integer('recoveryBufferMinutes', 120))}'),
                ),
                const SectionHeader('Items'),
                if (sorted.isEmpty) const EmptyState(icon: Icons.playlist_add, title: 'No items', message: 'Add sleep, meals, a study block or a workout.'),
                for (final i in sorted)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: RecordTile(
                      leading: Icon(routineKindIcon(i['kind'] as String?)),
                      title: i.str('title'),
                      subtitle: describeRoutineItem(i) + (i['isActive'] == false ? ' · inactive' : ''),
                      onTap: () async {
                        final saved = await openEditor(context, EntityType.routineItem, id: i.id);
                        if (saved == true && context.mounted) await applyRoutineChanges(context, ref);
                      },
                    ),
                  ),
                const SizedBox(height: 80),
              ]);
            },
          ),
        );
      },
    );
  }
}

/// Short recovery windows: two shifts too close together for the minimum sleep the user configured.
class RecoveryWarningCard extends StatelessWidget {
  const RecoveryWarningCard({super.key, required this.gaps});

  final List<RecoveryGap> gaps;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Spacing.md),
        child: AppCard(
          accent: AppColors.warning,
          onTap: () => context.push('/life/shifts'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.warning_amber_rounded, color: AppColors.warning),
              const SizedBox(width: Spacing.sm),
              Expanded(child: Text(gaps.length == 1 ? 'Short recovery window' : '${gaps.length} short recovery windows', style: Theme.of(context).textTheme.titleSmall)),
            ]),
            const SizedBox(height: Spacing.xs),
            for (final g in gaps.take(3))
              Text('${DateFmt.dateTime(AppTime.local(g.previous.utc('endUtc')!))} → ${DateFmt.dateTime(AppTime.local(g.next.utc('startUtc')!))}: '
                  'about ${DateFmt.duration(g.sleepOpportunityMinutes)} for sleep (minimum ${DateFmt.duration(g.minSleepMinutes)}).'),
          ]),
        ),
      );
}
