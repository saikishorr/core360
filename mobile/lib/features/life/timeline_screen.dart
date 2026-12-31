import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/snapshot.dart';
import '../../core/domain/timeline.dart';
import '../../core/entities/entity_types.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import '../search/search_screen.dart';

const _icons = {
  EntityType.lifeEvent: Icons.star_outline_rounded,
  EntityType.goal: Icons.flag_outlined,
  EntityType.employment: Icons.badge_outlined,
  EntityType.salaryRecord: Icons.trending_up_rounded,
  EntityType.certification: Icons.workspace_premium_outlined,
  EntityType.libraryItem: Icons.menu_book_outlined,
  EntityType.workJournalEntry: Icons.emoji_events_outlined,
};

/// Life events and what the other modules already know: jobs, reached goals, certificates and finished books.
/// [career] shows only the professional part.
class TimelineScreen extends ConsumerStatefulWidget {
  const TimelineScreen({super.key, this.career = false});

  final bool career;

  @override
  ConsumerState<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends ConsumerState<TimelineScreen> {
  late bool _career = widget.career;

  void _add(BuildContext context) => openEditor(context, EntityType.lifeEvent, initial: {'kind': _career ? 'work' : 'milestone', 'eventDate': AppTime.isoDate(AppTime.today()), 'repeatsYearly': false});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.career ? 'Career timeline' : 'Life timeline')),
        floatingActionButton: FloatingActionButton(tooltip: 'Add an event', onPressed: () => _add(context), child: const Icon(Icons.add_rounded)),
        body: AsyncBody(value: ref.watch(snapshotProvider), builder: (s) => _body(context, s)),
      );

  Widget _body(BuildContext context, DataSnapshot s) {
    final today = AppTime.today();
    final all = buildTimeline(s).where((e) => !_career || e.career).toList();
    final past = all.where((e) => !e.date.isAfter(today)).toList();
    final soon = _career ? const <({DateTime date, Json event, int? years})>[] : upcomingLifeEvents(s, today, days: 60);
    final rows = <Object>[];
    int? year;
    for (final e in past) {
      if (e.date.year != year) rows.add(year = e.date.year);
      rows.add(e);
    }
    return ListView(padding: pagePadding(context), children: [
      if (!widget.career)
        Wrap(spacing: 6, children: [
          ChoiceChip(label: const Text('Everything'), selected: !_career, onSelected: (_) => setState(() => _career = false)),
          ChoiceChip(label: const Text('Career'), selected: _career, onSelected: (_) => setState(() => _career = true)),
        ]),
      if (soon.isNotEmpty) ...[
        const SectionHeader('Coming up'),
        for (final e in soon)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: RecordTile(
              leading: Icon(Icons.cake_outlined, color: context.accentOf(AppModule.life)),
              title: e.event.str('title'),
              subtitle: [DateFmt.date(e.date), _in(e.date.difference(today).inDays), if ((e.years ?? 0) > 0) '${e.years} year${e.years == 1 ? '' : 's'}'].join(' · '),
              onTap: () => openRecord(context, EntityType.lifeEvent, e.event),
            ),
          ),
      ],
      if (past.isEmpty)
        EmptyState(
          icon: Icons.timeline_rounded,
          title: _career ? 'No career events yet' : 'Your timeline is empty',
          message: _career ? 'Jobs, salary changes and certificates appear here on their own. Add promotions and other milestones yourself.' : 'Add achievements, moves, trips and other dates that matter. Jobs, reached goals, certificates and finished books appear on their own.',
          actionLabel: 'Add an event',
          onAction: () => _add(context),
        ),
      for (final row in rows) row is int ? SectionHeader('$row') : _entry(context, s, row as TimelineEntry),
      const SizedBox(height: 80),
    ]);
  }

  static String _in(int days) => switch (days) { 0 => 'today', 1 => 'tomorrow', _ => 'in $days days' };

  Widget _entry(BuildContext context, DataSnapshot s, TimelineEntry e) {
    final color = context.accentOf(e.career ? AppModule.career : e.type.module);
    return InkWell(
      onTap: () {
        final record = s.byId(e.type, e.id);
        if (record != null) openRecord(context, e.type, record);
      },
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            width: 32,
            child: Column(children: [
              const SizedBox(height: Spacing.md),
              Icon(_icons[e.type] ?? Icons.circle_outlined, size: 20, color: color),
              const SizedBox(height: 4),
              Expanded(child: Container(width: 2, color: context.mutedText.withValues(alpha: 0.25))),
            ]),
          ),
          const SizedBox(width: Spacing.md),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Spacing.sm + 2),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(DateFmt.date(e.date), style: Theme.of(context).textTheme.bodySmall),
                Text(e.title, style: Theme.of(context).textTheme.titleSmall),
                if (e.detail != null && e.detail!.isNotEmpty) Text(e.detail!, style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
