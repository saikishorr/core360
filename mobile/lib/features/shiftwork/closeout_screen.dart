import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/adherence.dart';
import '../../core/domain/routine.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import 'routine_screens.dart';
import 'wellbeing_widgets.dart';

final closeOutRoutes = <RouteBase>[
  GoRoute(path: '/closeout', builder: (_, s) => CloseOutScreen(date: AppTime.parseDate(s.uri.queryParameters['date']))),
];

/// Extra close-out sections contributed by later features (e.g. pending payment drafts). Each builds from the snapshot.
typedef CloseOutSection = Widget? Function(BuildContext context, WidgetRef ref, DataSnapshot s, DateTime date);
final closeOutExtraSections = <CloseOutSection>[];

/// Suggested actual minutes for a block (e.g. study-app time from phone signals). Registered by the signals feature.
int? Function(DataSnapshot s, Json block)? suggestedActualMinutes;

abstract final class CloseOut {
  /// The day to close out: the most recent shift that ended in the last 16 hours, otherwise today.
  static DateTime dateFor(DataSnapshot s, DateTime nowUtc) {
    final ended = s[EntityType.workShift].where((x) {
      final end = x.utc('endUtc');
      return RoutinePlanner.isActiveShift(x) && end != null && !end.isAfter(nowUtc.add(const Duration(hours: 1))) && nowUtc.difference(end).inHours < 16;
    }).toList()
      ..sort((a, b) => b.utc('endUtc')!.compareTo(a.utc('endUtc')!));
    return ended.firstOrNull?.date('shiftDate') ?? AppTime.dateOnly(AppTime.local(nowUtc));
  }

  /// Expense categories used most in the last 30 days (fallback: defaults order).
  static List<Json> recentCategories(DataSnapshot s, DateTime nowUtc, {int take = 6}) {
    final cats = s[EntityType.financialCategory].where((c) => c['kind'] == 'expense' && c['isArchived'] != true).toList();
    final counts = <String, int>{};
    for (final t in s[EntityType.transaction]) {
      final at = t.utc('occurredAtUtc');
      if (t['transactionType'] != 'expense' || at == null || nowUtc.difference(at).inDays > 30 || t['categoryId'] == null) continue;
      counts.update(t['categoryId'] as String, (v) => v + 1, ifAbsent: () => 1);
    }
    cats.sort((a, b) {
      final c = (counts[b.id] ?? 0).compareTo(counts[a.id] ?? 0);
      return c != 0 ? c : a.str('name').compareTo(b.str('name'));
    });
    return cats.take(take).toList();
  }

  /// Account used most for expenses in the last 30 days, else the first account.
  static Json? defaultAccount(DataSnapshot s) {
    final accounts = s[EntityType.financialAccount].where((a) => a['isArchived'] != true).toList()..sort((a, b) => a.dbl('sortOrder').compareTo(b.dbl('sortOrder')));
    final counts = <String, int>{};
    for (final t in s[EntityType.transaction].where((t) => t['transactionType'] == 'expense')) {
      counts.update(t.str('accountId'), (v) => v + 1, ifAbsent: () => 1);
    }
    accounts.sort((a, b) => (counts[b.id] ?? 0).compareTo(counts[a.id] ?? 0));
    return accounts.firstOrNull;
  }

  /// Saves only what the user marked. Unmarked items create nothing, so skipping a close-out never invents data.
  static Future<void> save(LocalStore store, DateTime date, Map<String, (String, int?)> marks, Map<String, Json> blocks,
      {String? shiftId, int expenses = 0, int drafts = 0, String? workoutStatus, String? ateToPlan}) async {
    for (final MapEntry(key: id, value: (status, actual)) in marks.entries) {
      final b = blocks[id]!;
      final s = b.utc('startUtc')!;
      await store.save(EntityType.routineLog, {
        'id': CloseOutIds.log(id),
        'date': AppTime.isoDate(date),
        'calendarEventId': id,
        'routineItemId': b['routineItemId'],
        'kind': b.str('routineKind', 'custom'),
        'title': b.str('title'),
        'status': status,
        'plannedMinutes': b.utc('endUtc')!.difference(s).inMinutes,
        'actualMinutes': status == 'skipped' ? null : actual,
        'plannedStartUtc': AppTime.isoUtc(s),
      });
    }
    final existing = (await store.all(EntityType.dayCloseOut)).where((c) => c.date('date') == AppTime.dateOnly(date)).firstOrNull;
    await store.save(EntityType.dayCloseOut, {
      ...?existing,
      'id': existing?.id ?? await store.scopedId(CloseOutIds.dayKey(date)),
      'date': AppTime.isoDate(date),
      'workShiftId': shiftId,
      'completedAtUtc': AppTime.isoUtc(AppTime.nowUtc()),
      'expensesLogged': (existing?.integer('expensesLogged') ?? 0) + expenses,
      'draftsConfirmed': (existing?.integer('draftsConfirmed') ?? 0) + drafts,
      'workoutStatus': workoutStatus ?? existing?['workoutStatus'],
      'ateToPlan': ateToPlan ?? existing?['ateToPlan'],
    });
  }

  /// Workout status for the day from logged sessions (completed → done, partial → partial), if any.
  static String? workoutFromSessions(DataSnapshot s, String iso) {
    final sessions = s[EntityType.workoutSession].where((w) => w['date'] == iso && w['status'] != 'abandoned').toList();
    if (sessions.isEmpty) return null;
    return sessions.any((w) => w['status'] == 'completed') ? 'done' : 'partial';
  }
}

/// One screen after a shift: quick expenses, routine checklist (planned vs actual) and an optional energy check-in.
class CloseOutScreen extends ConsumerStatefulWidget {
  const CloseOutScreen({super.key, this.date});

  final DateTime? date;

  @override
  ConsumerState<CloseOutScreen> createState() => _CloseOutScreenState();
}

class _CloseOutScreenState extends ConsumerState<CloseOutScreen> {
  final _amount = TextEditingController();
  final _merchant = TextEditingController();
  final _added = <Json>[];
  final _marks = <String, (String, int?)>{};
  String? _category;
  int? _energy;
  String? _workout;
  String? _ate;
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    _merchant.dispose();
    super.dispose();
  }

  Future<void> _addExpense(DataSnapshot s) async {
    final minor = MoneyFmt.parse(_amount.text);
    final account = CloseOut.defaultAccount(s);
    if (minor == null || minor <= 0) return showSnack(context, 'Enter an amount', error: true);
    if (account == null) return showSnack(context, 'Add an account first', error: true);
    final saved = await ref.read(localStoreProvider).save(EntityType.transaction, {
      'transactionType': 'expense',
      'status': 'cleared',
      'currency': account.str('currency', 'INR'),
      'amountMinor': minor,
      'accountId': account.id,
      'categoryId': _category,
      'merchant': _merchant.text.trim().isEmpty ? null : _merchant.text.trim(),
      'occurredAtUtc': AppTime.isoUtc(AppTime.nowUtc()),
    });
    setState(() {
      _added.add(saved);
      _amount.clear();
      _merchant.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Close out')),
      body: AsyncBody(
        value: snapshot,
        builder: (s) {
          final nowUtc = AppTime.nowUtc();
          final date = widget.date ?? CloseOut.dateFor(s, nowUtc);
          final iso = AppTime.isoDate(date);
          final all = s[EntityType.calendarEvent].where((e) => e['routineItemId'] != null && e['routineDate'] == iso).toList()
            ..sort((a, b) => a.str('startUtc').compareTo(b.str('startUtc')));
          bool isWorkout(Json e) => e['routineKind'] == 'workout' && e['linkedEntityType'] != null;
          final workoutBlocks = all.where(isWorkout).toList();
          final blocks = all.where((e) => !isWorkout(e)).toList();
          final existingDay = s[EntityType.dayCloseOut].where((c) => c.date('date') == AppTime.dateOnly(date)).firstOrNull;
          final workout = _workout ?? existingDay?.strOrNull('workoutStatus') ?? CloseOut.workoutFromSessions(s, iso);
          final ate = _ate ?? existingDay?.strOrNull('ateToPlan');
          final hasPlan = s[EntityType.mealPlan].any((p) => p['isActive'] != false);
          final byId = {for (final b in all) b.id: b};
          final logs = {for (final l in s[EntityType.routineLog]) l['calendarEventId']: l};
          final shift = s[EntityType.workShift].where((x) => x['shiftDate'] == iso && RoutinePlanner.isActiveShift(x)).firstOrNull;
          final done = existingDay != null;
          final cats = CloseOut.recentCategories(s, nowUtc);
          final categories = s.index(EntityType.financialCategory);

          return ListView(padding: Spacing.page, children: [
            Text(DateFmt.day(date), style: Theme.of(context).textTheme.titleLarge),
            Text(
              [
                if (shift != null) 'Shift ${DateFmt.time(AppTime.local(shift.utc('startUtc')!))}–${DateFmt.time(AppTime.local(shift.utc('endUtc')!))}' else 'Off day',
                if (done) 'already closed out – changes update it',
              ].join(' · '),
              style: Theme.of(context).textTheme.bodySmall,
            ),

            const SectionHeader('Spending', icon: Icons.payments_outlined),
            Row(children: [
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Amount', prefixText: '₹ '),
                  onSubmitted: (_) => _addExpense(s),
                ),
              ),
              const SizedBox(width: Spacing.sm),
              Expanded(flex: 3, child: TextField(controller: _merchant, decoration: const InputDecoration(labelText: 'Where (optional)'))),
              IconButton.filled(tooltip: 'Add expense', onPressed: () => _addExpense(s), icon: const Icon(Icons.add)),
            ]),
            const SizedBox(height: Spacing.sm),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final c in cats) ChoiceChip(label: Text(c.str('name')), selected: _category == c.id, onSelected: (v) => setState(() => _category = v ? c.id : null)),
            ]),
            for (final t in _added)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.check, color: AppColors.success),
                title: Text('${MoneyFmt.format(t.integer('amountMinor'))} · ${categories[t['categoryId']]?.str('name') ?? 'Uncategorised'}'),
                subtitle: t.strOrNull('merchant') == null ? null : Text(t.str('merchant')),
                trailing: IconButton(
                  tooltip: 'Undo',
                  icon: const Icon(Icons.undo),
                  onPressed: () async {
                    await ref.read(localStoreProvider).remove(EntityType.transaction, t.id);
                    setState(() => _added.remove(t));
                  },
                ),
              ),

            for (final section in closeOutExtraSections) ?section(context, ref, s, date),

            if (workoutBlocks.isNotEmpty || workout != null || hasPlan) ...[
              const SectionHeader('Fitness', icon: Icons.fitness_center),
              if (workoutBlocks.isNotEmpty || workout != null) ...[
                Text(workoutBlocks.isEmpty ? 'Workout' : workoutBlocks.map((b) => b.str('title')).join(' · '), style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: Spacing.xs),
                SegmentedButton<String>(
                  emptySelectionAllowed: true,
                  segments: const [ButtonSegment(value: 'done', label: Text('Done')), ButtonSegment(value: 'partial', label: Text('Partly')), ButtonSegment(value: 'skipped', label: Text('Skipped'))],
                  selected: {?workout},
                  onSelectionChanged: (v) => setState(() {
                    _workout = v.firstOrNull;
                    for (final b in workoutBlocks) {
                      if (_workout == null) {
                        _marks.remove(b.id);
                      } else {
                        _marks[b.id] = (_workout!, _workout == 'skipped' ? null : b.utc('endUtc')!.difference(b.utc('startUtc')!).inMinutes);
                      }
                    }
                  }),
                ),
                const SizedBox(height: Spacing.sm),
              ],
              if (hasPlan) ...[
                Text('Ate to plan', style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: Spacing.xs),
                SegmentedButton<String>(
                  emptySelectionAllowed: true,
                  segments: const [ButtonSegment(value: 'yes', label: Text('Yes')), ButtonSegment(value: 'mostly', label: Text('Mostly')), ButtonSegment(value: 'no', label: Text('No'))],
                  selected: {?ate},
                  onSelectionChanged: (v) => setState(() => _ate = v.firstOrNull),
                ),
              ],
            ],

            SectionHeader('Today\'s plan', icon: Icons.checklist, action: blocks.isEmpty ? null : 'All done', onAction: () => setState(() {
                  for (final b in blocks) {
                    _marks[b.id] = ('done', _defaultActual(s, b));
                  }
                })),
            if (blocks.isEmpty)
              const Padding(padding: EdgeInsets.all(8), child: Text('No routine planned for this day. Set one up under Life → Shift routines.')),
            for (final b in blocks) _item(context, s, b, logs[b.id]),

            const SectionHeader('Energy (optional)', icon: Icons.bolt_outlined),
            EnergyPicker(selected: _energy, onPick: (l) => setState(() => _energy = _energy == l ? null : l)),

            const SizedBox(height: Spacing.xl),
            FilledButton.icon(
              onPressed: _saving
                  ? null
                  : () async {
                      setState(() => _saving = true);
                      final store = ref.read(localStoreProvider);
                      if (workout != null && _workout == null) {
                        // Pre-filled from today's session: record it on the workout blocks too.
                        for (final b in workoutBlocks) {
                          _marks.putIfAbsent(b.id, () => (workout, workout == 'skipped' ? null : b.utc('endUtc')!.difference(b.utc('startUtc')!).inMinutes));
                        }
                      }
                      await CloseOut.save(store, date, _marks, byId, shiftId: shift?.id, expenses: _added.length, workoutStatus: workout, ateToPlan: ate);
                      if (_energy != null) await saveEnergyCheckIn(store, _energy!, context: 'closeOut', shiftId: shift?.id);
                      if (context.mounted) {
                        showSnack(context, 'Day closed out');
                        context.canPop() ? context.pop() : context.go('/home');
                      }
                    },
              icon: const Icon(Icons.done_all),
              label: const Text('Finish close-out'),
            ),
            const SizedBox(height: Spacing.sm),
            const Text('Only what you mark is saved. Leaving without finishing records nothing.', textAlign: TextAlign.center),
            const SizedBox(height: 40),
          ]);
        },
      ),
    );
  }

  int _defaultActual(DataSnapshot s, Json block) =>
      suggestedActualMinutes?.call(s, block) ?? block.utc('endUtc')!.difference(block.utc('startUtc')!).inMinutes;

  Widget _item(BuildContext context, DataSnapshot s, Json b, Json? log) {
    final mark = _marks[b.id] ?? (log == null ? null : (log.str('status'), log.intOrNull('actualMinutes')));
    final planned = b.utc('endUtc')!.difference(b.utc('startUtc')!).inMinutes;
    final suggested = suggestedActualMinutes?.call(s, b);
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.sm),
      child: AppCard(
        padding: const EdgeInsets.all(Spacing.md),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(routineKindIcon(b['routineKind'] as String?), size: 20),
            const SizedBox(width: Spacing.sm),
            Expanded(child: Text(b.str('title'), style: Theme.of(context).textTheme.titleSmall)),
            Text('${DateFmt.time(AppTime.local(b.utc('startUtc')!))} · ${DateFmt.duration(planned)}', style: Theme.of(context).textTheme.bodySmall),
          ]),
          const SizedBox(height: Spacing.sm),
          SegmentedButton<String>(
            showSelectedIcon: false,
            emptySelectionAllowed: true,
            segments: const [
              ButtonSegment(value: 'done', label: Text('Done')),
              ButtonSegment(value: 'partial', label: Text('Partly')),
              ButtonSegment(value: 'skipped', label: Text('Skipped')),
            ],
            selected: {?mark?.$1},
            onSelectionChanged: (v) => setState(() {
              if (v.isEmpty) {
                _marks.remove(b.id);
              } else {
                final status = v.first;
                _marks[b.id] = (status, status == 'skipped' ? null : mark?.$2 ?? (status == 'partial' ? _defaultActual(s, b) ~/ 2 : _defaultActual(s, b)));
              }
            }),
          ),
          if (b['routineKind'] == 'study' && mark != null && mark.$1 != 'skipped') ...[
            const SizedBox(height: Spacing.sm),
            Row(children: [
              const Text('Actual minutes'),
              const SizedBox(width: Spacing.md),
              SizedBox(
                width: 90,
                child: TextFormField(
                  key: ValueKey('actual-${b.id}-${mark.$1}'),
                  initialValue: '${mark.$2 ?? planned}',
                  keyboardType: TextInputType.number,
                  onChanged: (v) => _marks[b.id] = (mark.$1, int.tryParse(v)?.clamp(0, 1440)),
                ),
              ),
              if (suggested != null) ...[const SizedBox(width: Spacing.sm), Expanded(child: Text('Study apps: ${DateFmt.duration(suggested)}', style: Theme.of(context).textTheme.bodySmall))],
            ]),
          ],
        ]),
      ),
    );
  }
}
