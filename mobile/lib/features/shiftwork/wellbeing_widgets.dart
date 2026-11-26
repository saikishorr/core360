import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/signals_model.dart';
import '../../core/domain/snapshot.dart';
import '../../core/domain/fitness.dart';
import '../../core/domain/wellbeing.dart';
import '../../core/entities/entity_types.dart';
import '../../core/platform/signals.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';

final wellbeingRoutes = <RouteBase>[
  GoRoute(
    path: '/checkin',
    builder: (_, s) => EnergyCheckInScreen(context: s.uri.queryParameters['ctx'] ?? 'manual', shiftId: s.uri.queryParameters['shift']),
  ),
  GoRoute(path: '/life/sleep', builder: (_, _) => const SleepLogScreen()),
];

const energyLabels = {1: 'Drained', 2: 'Low', 3: 'OK', 4: 'Good', 5: 'Energised'};
const energyIcons = {
  1: Icons.battery_alert_outlined,
  2: Icons.battery_2_bar,
  3: Icons.battery_4_bar,
  4: Icons.battery_6_bar,
  5: Icons.battery_full,
};

Future<Json> saveEnergyCheckIn(LocalStore store, int level, {String context = 'manual', String? shiftId, String? note, DateTime? atUtc}) =>
    store.save(EntityType.energyCheckIn, {
      'atUtc': AppTime.isoUtc(atUtc ?? AppTime.nowUtc()),
      'level': level,
      'context': context,
      'workShiftId': ?shiftId,
      'note': ?note,
    });

/// Five large buttons: tapping one saves the check-in immediately (works offline, syncs later).
class EnergyPicker extends StatelessWidget {
  const EnergyPicker({super.key, required this.onPick, this.selected});

  final ValueChanged<int> onPick;
  final int? selected;

  @override
  Widget build(BuildContext context) => Row(children: [
        for (var l = 1; l <= 5; l++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Semantics(
                button: true,
                selected: selected == l,
                label: 'Energy $l of 5, ${energyLabels[l]}',
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: Spacing.md),
                    backgroundColor: selected == l ? context.accentOf(AppModule.life).withValues(alpha: 0.15) : null,
                  ),
                  onPressed: () => onPick(l),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(energyIcons[l]),
                    Text('$l', style: Theme.of(context).textTheme.titleMedium),
                    Text(energyLabels[l]!, style: Theme.of(context).textTheme.labelSmall, overflow: TextOverflow.ellipsis),
                  ]),
                ),
              ),
            ),
          ),
      ]);
}

/// Opened from an energy-prompt notification or the home-screen widget: one tap to record.
class EnergyCheckInScreen extends ConsumerStatefulWidget {
  const EnergyCheckInScreen({super.key, required this.context, this.shiftId});

  final String context;
  final String? shiftId;

  @override
  ConsumerState<EnergyCheckInScreen> createState() => _EnergyCheckInScreenState();
}

class _EnergyCheckInScreenState extends ConsumerState<EnergyCheckInScreen> {
  Json? _saved;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (widget.context) {
      'shiftStart' => 'Shift starting – how is your energy?',
      'midShift' => 'Mid-shift check-in',
      'shiftEnd' => 'Shift ending – how is your energy?',
      _ => 'How is your energy right now?',
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Energy check-in')),
      body: ListView(padding: Spacing.page, children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: Spacing.md),
        EnergyPicker(
          selected: _saved?.integer('level'),
          onPick: (l) async {
            final store = ref.read(localStoreProvider);
            final saved = _saved == null
                ? await saveEnergyCheckIn(store, l, context: widget.context, shiftId: widget.shiftId)
                : await store.save(EntityType.energyCheckIn, {..._saved!, 'level': l});
            setState(() => _saved = saved);
          },
        ),
        if (_saved != null) ...[
          const SizedBox(height: Spacing.lg),
          Text('Saved: ${energyLabels[_saved!.integer('level')]}. Add a note if you like.', style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: Spacing.sm),
          TextField(controller: _note, maxLength: 500, decoration: const InputDecoration(labelText: 'Note (optional)', hintText: 'e.g. skipped lunch, slept 4h')),
          FilledButton(
            onPressed: () async {
              if (_note.text.trim().isNotEmpty) await ref.read(localStoreProvider).save(EntityType.energyCheckIn, {..._saved!, 'note': _note.text.trim()});
              if (context.mounted) context.canPop() ? context.pop() : context.go('/home');
            },
            child: const Text('Done'),
          ),
        ],
      ]),
    );
  }
}

/// Post-shift sleep log, pre-filled from phone signals (if enabled) or the routine. Always confirmed by the user.
class SleepLogScreen extends ConsumerStatefulWidget {
  const SleepLogScreen({super.key, this.prefill});

  final SleepPrefill? prefill;

  @override
  ConsumerState<SleepLogScreen> createState() => _SleepLogScreenState();
}

class _SleepLogScreenState extends ConsumerState<SleepLogScreen> {
  DateTime? _start;
  DateTime? _end;
  SleepPrefill? _source;

  Future<void> _pick(bool start) async {
    final current = AppTime.local((start ? _start : _end)!);
    final date = await showDatePicker(context: context, initialDate: current, firstDate: current.subtract(const Duration(days: 7)), lastDate: current.add(const Duration(days: 2)));
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(current));
    if (time == null) return;
    final utc = AppTime.toUtc(DateTime(date.year, date.month, date.day, time.hour, time.minute));
    setState(() => start ? _start = utc : _end = utc);
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Log sleep')),
      body: AsyncBody(
        value: snapshot,
        builder: (s) {
          if (_source == null) {
            _source = widget.prefill ?? SleepLog.prefill(s, AppTime.nowUtc(), fromSignals: SignalModel.sleepPrefill(s, AppTime.nowUtc()));
            _start = _source!.startUtc;
            _end = _source!.endUtc;
          }
          final minutes = _end!.difference(_start!).inMinutes;
          final edited = _start != _source!.startUtc || _end != _source!.endUtc;
          return ListView(padding: Spacing.page, children: [
            AppCard(child: Text(_source!.label)),
            const SizedBox(height: Spacing.md),
            ListTile(leading: const Icon(Icons.bedtime_outlined), title: const Text('Fell asleep'), subtitle: Text(DateFmt.dateTime(AppTime.local(_start!))), onTap: () => _pick(true)),
            ListTile(leading: const Icon(Icons.wb_twilight_outlined), title: const Text('Woke up'), subtitle: Text(DateFmt.dateTime(AppTime.local(_end!))), onTap: () => _pick(false)),
            const SizedBox(height: Spacing.sm),
            Text(minutes <= 0 ? 'Wake-up time must be after the start.' : 'Total ${DateFmt.duration(minutes)}', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: Spacing.lg),
            FilledButton(
              onPressed: minutes <= 0 || minutes > 24 * 60
                  ? null
                  : () async {
                      // Edited times are the user's own entry; an untouched estimate keeps its source.
                      // Sleep disruptions: unlocks inside the confirmed period (only when usage access is on).
                      final interruptions = await ref.read(signalsProvider.notifier).countUnlocks(_start!, _end!);
                      await ref.read(localStoreProvider).save(EntityType.healthRecord, SleepLog.record(_start!, _end!, edited ? 'manual' : _source!.source, interruptions: interruptions));
                      if (context.mounted) {
                        showSnack(context, 'Sleep saved');
                        context.canPop() ? context.pop() : context.go('/home');
                      }
                    },
              child: const Text('Save sleep'),
            ),
          ]);
        },
      ),
    );
  }
}

/// Weight goal: current, target, 4-week rate and projected date at that rate.
class WeightGoalCard extends StatelessWidget {
  const WeightGoalCard({super.key, required this.snapshot});

  final DataSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final goal = WeightTrend.activeGoal(snapshot);
    if (goal == null) return const SizedBox.shrink();
    final target = (goal['targetValue'] as num).toDouble();
    final readings = WeightTrend.readings(snapshot[EntityType.healthRecord]);
    final trend = WeightTrend.compute(readings, AppTime.today(), target);
    final latest = (readings..sort((a, b) => a.$1.compareTo(b.$1))).lastOrNull;
    String kg(double v) => '${v.toStringAsFixed(1)} kg';
    return AppCard(
      onTap: () => openEditor(context, EntityType.healthRecord, initial: {'metric': 'weight', 'unit': 'kg'}),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.monitor_weight_outlined),
          const SizedBox(width: Spacing.sm),
          Expanded(child: Text(goal.str('title'), style: Theme.of(context).textTheme.titleSmall)),
          const Icon(Icons.add_circle_outline, size: 20),
        ]),
        const SizedBox(height: Spacing.sm),
        Row(children: [
          Expanded(child: _kv(context, 'Current', latest == null ? '–' : kg(latest.$2))),
          Expanded(child: _kv(context, 'Target', kg(target))),
          Expanded(child: _kv(context, '4-week rate', trend == null ? '–' : '${trend.ratePerWeek > 0 ? '+' : ''}${trend.ratePerWeek.toStringAsFixed(2)} kg/wk')),
        ]),
        const SizedBox(height: Spacing.sm),
        Text(
          trend == null
              ? 'Log your weight at least twice, a week apart, to see your trend.'
              : trend.reached
                  ? 'Target reached – well done.'
                  : trend.projectedDate == null
                      ? 'At this rate you are not moving towards the target.'
                      : 'At this rate: ${DateFmt.date(trend.projectedDate!)}',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.mutedText),
        ),
        // Weight-gain feedback: 7-day moving averages (same maths as the gain-rate suggestions).
        if (GainFeedback.movingAverage(readings, AppTime.today()) case final avg?)
          Text(
            '7-day average ${avg.toStringAsFixed(2)} kg${_rateText(GainFeedback.weeklyRate(readings, AppTime.today()))}',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.mutedText),
          ),
      ]),
    );
  }

  static String _rateText(double? r) => r == null ? '' : ' · ${r >= 0 ? '+' : ''}${r.toStringAsFixed(2)} kg/week vs 2 weeks ago';

  Widget _kv(BuildContext context, String k, String v) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(k, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: context.mutedText)),
        Text(v, style: Theme.of(context).textTheme.titleMedium),
      ]);
}
