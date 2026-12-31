import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/analytics.dart';
import '../../core/domain/review.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import 'analytics_screens.dart';

final reviewRoutes = <RouteBase>[
  GoRoute(
    path: '/analytics/review',
    builder: (_, s) => ReviewScreen(
      kind: PeriodKind.values.asNameMap()[s.uri.queryParameters['kind']] ?? PeriodKind.week,
      start: DateTime.tryParse(s.uri.queryParameters['start'] ?? ''),
    ),
  ),
  GoRoute(path: '/analytics/reviews', builder: (_, _) => const ReviewListScreen()),
];

const _reviewKinds = [PeriodKind.week, PeriodKind.month, PeriodKind.quarter, PeriodKind.year];

Json? findReview(DataSnapshot s, PeriodKind kind, DateTime from) => s[EntityType.periodReview].where((r) => r['kind'] == kind.name && r.date('startDate') == from).firstOrNull;

/// The personal review: facts from the records on one side, the user's own answers on the other.
class ReviewScreen extends ConsumerStatefulWidget {
  const ReviewScreen({super.key, this.kind = PeriodKind.week, this.start});

  final PeriodKind kind;
  final DateTime? start;

  @override
  ConsumerState<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends ConsumerState<ReviewScreen> {
  static const _questions = [
    ('wentWell', 'What worked?'),
    ('didNotWork', 'What did not work?'),
    ('improved', 'What improved?'),
    ('unfinished', 'What is still unfinished?'),
    ('timeWasted', 'Where was time wasted?'),
    ('nextChanges', 'What should change next?'),
  ];

  late PeriodKind _kind = widget.kind == PeriodKind.day ? PeriodKind.week : widget.kind;
  late DateTime _from = _kind.range(widget.start ?? AppTime.today()).$1;
  final _answers = {for (final (key, _) in _questions) key: TextEditingController()};
  int? _rating;
  bool _changed = false;
  bool _saving = false;
  (PeriodKind, DateTime)? _loaded;
  (DataSnapshot, PeriodKind, DateTime, ReviewFacts)? _facts;

  @override
  void dispose() {
    for (final c in _answers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _load(DataSnapshot s) {
    if (_loaded == (_kind, _from)) return;
    _loaded = (_kind, _from);
    final stored = findReview(s, _kind, _from);
    for (final e in _answers.entries) {
      e.value.text = stored?.str(e.key) ?? '';
    }
    _rating = stored?.intOrNull('rating');
    _changed = false;
  }

  Future<void> _move(PeriodKind kind, DateTime day) async {
    if (_changed && !await confirmDestructive(context, title: 'Leave without saving?', message: 'Your answers for ${_kind.title(_from)} are not saved yet.', confirm: 'Leave')) return;
    setState(() {
      _kind = kind;
      _from = kind.range(day).$1;
    });
  }

  void _use(String key, List<String> facts) {
    final c = _answers[key]!;
    final missing = facts.where((f) => !c.text.contains(f));
    if (missing.isEmpty) return;
    setState(() {
      c.text = [if (c.text.trim().isNotEmpty) c.text.trimRight(), for (final f in missing) '- $f'].join('\n');
      _changed = true;
    });
  }

  Future<void> _save(DataSnapshot s) async {
    setState(() => _saving = true);
    final store = ref.read(localStoreProvider);
    final stored = findReview(s, _kind, _from);
    final (_, until) = _kind.range(_from);
    try {
      await store.save(EntityType.periodReview, {
        ...?stored,
        'id': stored?.id ?? await store.scopedId('review:${_kind.name}:${AppTime.isoDate(_from)}'),
        'kind': _kind.name,
        'startDate': AppTime.isoDate(_from),
        'endDate': AppTime.isoDate(DateTime(until.year, until.month, until.day - 1)),
        for (final e in _answers.entries) e.key: e.value.text.trim().isEmpty ? null : e.value.text.trim(),
        'rating': _rating,
      });
      if (!mounted) return;
      setState(() => _changed = false);
      showSnack(context, 'Review saved');
    } catch (e) {
      if (mounted) showSnack(context, 'Not saved: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Turns the lines of "what should change next" into tasks the user picks.
  Future<void> _tasks() async {
    final lines = _answers['nextChanges']!.text.split('\n').map((l) => l.trim().replaceFirst(RegExp(r'^[-*•]\s*'), '')).where((l) => l.isNotEmpty).toList();
    if (lines.isEmpty) return showSnack(context, 'Write one change per line first');
    final chosen = {...lines};
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Add as tasks?'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final l in lines)
                CheckboxListTile(contentPadding: EdgeInsets.zero, value: chosen.contains(l), title: Text(l), onChanged: (v) => set(() => v == true ? chosen.add(l) : chosen.remove(l))),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Add')),
          ],
        ),
      ),
    );
    if (ok != true || chosen.isEmpty) return;
    final (_, until) = _kind.range(_from);
    final due = _kind.range(until.isBefore(AppTime.today()) ? AppTime.today() : until).$2;
    for (final l in chosen) {
      await ref.read(localStoreProvider).save(EntityType.taskItem, {
        'title': l,
        'status': 'todo',
        'priority': 'medium',
        'kind': 'task',
        'category': 'Review',
        'dueAtUtc': AppTime.isoUtc(AppTime.toUtc(DateTime(due.year, due.month, due.day - 1, 18))),
        'sortOrder': 0,
      });
    }
    if (mounted) showSnack(context, '${chosen.length} task${chosen.length == 1 ? '' : 's'} added');
  }

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    return PopScope(
      canPop: !_changed,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await confirmDestructive(context, title: 'Leave without saving?', message: 'Your answers are not saved yet.', confirm: 'Leave');
        if (leave && context.mounted) {
          setState(() => _changed = false);
          WidgetsBinding.instance.addPostFrameCallback((_) => context.mounted ? Navigator.of(context).maybePop() : null);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: Text('${_kind.label} review'), actions: [
          IconButton(tooltip: 'Past reviews', icon: const Icon(Icons.history_rounded), onPressed: () => context.push('/analytics/reviews')),
        ]),
        body: AsyncBody(
          value: snap,
          builder: (s) {
            _load(s);
            var f = _facts;
            if (f == null || !identical(f.$1, s) || f.$2 != _kind || f.$3 != _from) f = _facts = (s, _kind, _from, ReviewFacts.of(s, _kind, _from, AppTime.today()));
            return _content(context, s, f.$4);
          },
        ),
      ),
    );
  }

  Widget _content(BuildContext context, DataSnapshot s, ReviewFacts f) {
    final text = Theme.of(context).textTheme;
    final hints = {'wentWell': f.completed.take(8).toList(), 'didNotWork': f.declined, 'improved': f.improved, 'unfinished': f.unfinished.take(10).toList(), 'timeWasted': f.timeLost, 'nextChanges': const <String>[]};
    return ListView(padding: pagePadding(context), children: [
      PeriodPicker(kind: _kind, from: _from, kinds: _reviewKinds, onChanged: _move),
      const SectionHeader('From your records'),
      StatGrid(children: [
        StatTile(label: 'Completed', value: '${f.completed.length}', icon: Icons.check_circle_outline, color: context.accentOf(AppModule.life), caption: '${f.unfinished.length} overdue'),
        StatTile(
          label: 'Saved',
          value: f.income + f.expense == 0 ? '—' : MoneyFmt.format(f.income - f.expense, compact: true),
          icon: Icons.savings_outlined,
          color: context.accentOf(AppModule.finance),
          caption: 'Spent ${MoneyFmt.format(f.expense, compact: true)}',
        ),
        StatTile(label: 'Learning', value: DateFmt.duration(f.learningMinutes), icon: Icons.school_outlined, color: context.accentOf(AppModule.career), caption: '${f.learned.length} noted'),
        StatTile(label: 'Projects', value: '${f.projects.length}', icon: Icons.code_rounded, color: context.accentOf(AppModule.dev), caption: 'with activity'),
      ]),
      if (f.projects.isNotEmpty) ...[
        const SectionHeader('Project activity'),
        for (final p in f.projects)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: RecordTile(
              title: p.project.str('name'),
              subtitle: [if (p.tasksDone > 0) '${p.tasksDone} tasks', if (p.bugsFixed > 0) '${p.bugsFixed} bugs fixed', if (p.minutes > 0) DateFmt.duration(p.minutes)].join(' · '),
              onTap: () => context.push('/dev/projects/${p.project.id}'),
            ),
          ),
      ],
      if (f.learned.isNotEmpty) ...[
        const SectionHeader('What you learned'),
        for (final l in f.learned.take(8)) Text('• $l'),
      ],
      const SectionHeader('Your review'),
      for (final (key, label) in _questions) ...[
        Text(label, style: text.titleSmall),
        for (final h in hints[key]!) Padding(padding: const EdgeInsets.only(top: 2), child: Text('• $h', style: text.bodySmall)),
        if (hints[key]!.isNotEmpty) TextButton(onPressed: () => _use(key, hints[key]!), child: const Text('Add these to my answer')),
        const SizedBox(height: Spacing.sm),
        TextField(controller: _answers[key], minLines: 2, maxLines: 8, maxLength: 20000, decoration: InputDecoration(hintText: key == 'nextChanges' ? 'One change per line' : null, counterText: ''), onChanged: (_) {
          if (!_changed) setState(() => _changed = true);
        }),
        if (key == 'nextChanges')
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: _tasks, icon: const Icon(Icons.add_task_rounded, size: 18), label: const Text('Turn into tasks'))),
        const SizedBox(height: Spacing.md),
      ],
      Text('How was it for you?', style: text.titleSmall),
      const SizedBox(height: Spacing.sm),
      Wrap(spacing: Spacing.sm, children: [
        for (var i = 1; i <= 5; i++)
          ChoiceChip(
            label: Text('$i'),
            tooltip: switch (i) { 1 => 'Bad', 5 => 'Great', _ => null },
            selected: _rating == i,
            onSelected: (v) => setState(() {
              _rating = v ? i : null;
              _changed = true;
            }),
          ),
      ]),
      if (f.next.isNotEmpty) ...[
        SectionHeader('Coming up in the next ${_kind.name}'),
        for (final n in f.next) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text('• $n')),
      ],
      const SizedBox(height: Spacing.xl),
      FilledButton(onPressed: _saving ? null : () => _save(s), child: Text(_saving ? 'Saving…' : 'Save review')),
      const SizedBox(height: Spacing.xxl),
    ]);
  }
}

class ReviewListScreen extends StatelessWidget {
  const ReviewListScreen({super.key});

  @override
  Widget build(BuildContext context) => EntityListScreen(
        type: EntityType.periodReview,
        title: 'Reviews',
        emptyIcon: Icons.rate_review_outlined,
        emptyTitle: 'No reviews yet',
        emptyMessage: 'Look back at a week, month, quarter or year and decide what to change.',
        onAdd: (context) => context.push('/analytics/review'),
        filters: [
          ListFilter('All', (_) => true),
          for (final k in _reviewKinds) ListFilter(k.label, (r) => r['kind'] == k.name),
        ],
        sort: (a, b) => b.str('startDate').compareTo(a.str('startDate')),
        tileBuilder: (context, r) {
          final kind = PeriodKind.values.asNameMap()[r['kind']] ?? PeriodKind.week;
          final from = r.date('startDate')!;
          return RecordTile(
            leading: const Icon(Icons.rate_review_outlined),
            title: kind.title(from),
            subtitle: (r.strOrNull('nextChanges') ?? r.strOrNull('wentWell') ?? 'Open').split('\n').first,
            trailing: r['rating'] == null ? null : Pill('${r['rating']}/5'),
            onTap: () => context.push('/analytics/review?kind=${kind.name}&start=${AppTime.isoDate(from)}'),
          );
        },
      );
}
