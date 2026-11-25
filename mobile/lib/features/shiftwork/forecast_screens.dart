import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/forecast.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';

final forecastRoutes = <RouteBase>[
  GoRoute(path: '/forecast', builder: (_, _) => const ForecastScreen()),
];

Color forecastColor(ForecastLevel l) => switch (l) {
      ForecastLevel.low => AppColors.danger,
      ForecastLevel.medium => AppColors.warning,
      ForecastLevel.high => AppColors.success,
    };

IconData forecastIcon(ForecastLevel l) => switch (l) {
      ForecastLevel.low => Icons.battery_2_bar,
      ForecastLevel.medium => Icons.battery_4_bar,
      ForecastLevel.high => Icons.battery_full,
    };

/// Opens the planning settings (sleep target, commute) – edits the existing profile or creates the first one.
Future<void> openPlanningSettings(BuildContext context, DataSnapshot s) async {
  await openEditor(context, EntityType.planningProfile, id: Planning.profile(s)?.id);
}

String _shiftLabel(Json shift) {
  final start = AppTime.local(shift.utc('startUtc')!);
  final end = AppTime.local(shift.utc('endUtc')!);
  return '${DateFmt.day(start)} ${DateFmt.time(start)}–${DateFmt.time(end)}';
}

/// One reason row: the rule's text with its effect (+1 / −2 / no effect).
class ForecastReasonRow extends StatelessWidget {
  const ForecastReasonRow(this.reason, {super.key});

  final ForecastReason reason;

  @override
  Widget build(BuildContext context) {
    final p = reason.points;
    final color = p > 0 ? AppColors.success : p < 0 ? AppColors.danger : context.mutedText;
    return Semantics(
      label: '${reason.text}. ${p == 0 ? 'No effect' : p > 0 ? 'Raises the forecast by $p' : 'Lowers the forecast by ${-p}'}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 28,
            child: Text(p == 0 ? '·' : p > 0 ? '+$p' : '−${-p}', style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w700)),
          ),
          Expanded(child: Text(reason.text, style: Theme.of(context).textTheme.bodySmall)),
        ]),
      ),
    );
  }
}

/// Dashboard card: next shift's forecast with its reasoning, and the 7-day sleep debt. Hidden without upcoming shifts.
class ForecastCard extends StatelessWidget {
  const ForecastCard({super.key, required this.snapshot, required this.nowUtc});

  final DataSnapshot snapshot;
  final DateTime nowUtc;

  @override
  Widget build(BuildContext context) {
    final next = EnergyForecast.upcoming(snapshot, nowUtc).firstOrNull;
    if (next == null) return const SizedBox.shrink();
    final r = next.result;
    final debt = SleepDebt.of(snapshot, AppTime.dateOnly(AppTime.local(nowUtc)));
    final color = forecastColor(r.level);
    return AppCard(
      accent: color,
      onTap: () => context.push('/forecast'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(forecastIcon(r.level), color: color),
          const SizedBox(width: Spacing.sm),
          Expanded(child: Text('${r.level.label} energy expected', style: Theme.of(context).textTheme.titleSmall)),
          Pill(_shiftLabel(next.shift)),
        ]),
        const SizedBox(height: Spacing.xs),
        Text(
          debt.loggedDays == 0 ? 'No sleep logged in the last 7 days' : 'Sleep debt ${EnergyForecast.hm(debt.debtMinutes)} over ${debt.loggedDays} logged day(s)',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.mutedText),
        ),
        const SizedBox(height: Spacing.sm),
        for (final reason in r.reasons) ForecastReasonRow(reason),
      ]),
    );
  }
}

/// All upcoming forecasts, the sleep debt and how the forecast works.
class ForecastScreen extends ConsumerWidget {
  const ForecastScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Energy forecast'), actions: [
        if (snap.value != null)
          IconButton(tooltip: 'Planning settings', icon: const Icon(Icons.tune), onPressed: () => openPlanningSettings(context, snap.value!)),
      ]),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final now = AppTime.nowUtc();
          final debt = SleepDebt.of(s, AppTime.dateOnly(AppTime.local(now)));
          final list = EnergyForecast.upcoming(s, now, hours: 72);
          return ListView(padding: const EdgeInsets.all(Spacing.lg), children: [
            StatGrid(children: [
              StatTile(label: 'Sleep target', value: EnergyForecast.hm(debt.targetMinutes), icon: Icons.bedtime_outlined, onTap: () => openPlanningSettings(context, s)),
              StatTile(label: '7-day sleep debt', value: EnergyForecast.hm(debt.debtMinutes), caption: '${debt.loggedDays} of 7 days logged', icon: Icons.hourglass_bottom),
            ]),
            const SectionHeader('Upcoming shifts'),
            if (list.isEmpty)
              const EmptyState(icon: Icons.work_history_outlined, title: 'No shifts in the next 3 days', message: 'Forecasts appear before each scheduled shift.')
            else
              for (final f in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: Spacing.sm),
                  child: AppCard(
                    accent: forecastColor(f.result.level),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Icon(forecastIcon(f.result.level), color: forecastColor(f.result.level)),
                        const SizedBox(width: Spacing.sm),
                        Expanded(child: Text(_shiftLabel(f.shift), style: Theme.of(context).textTheme.titleSmall)),
                        Pill(f.result.level.label, color: forecastColor(f.result.level)),
                      ]),
                      const SizedBox(height: Spacing.sm),
                      for (final reason in f.result.reasons) ForecastReasonRow(reason),
                    ]),
                  ),
                ),
            const SectionHeader('How this works'),
            Text(
              'Each rule adds or removes points: last sleep against your target, sleep debt over the last 7 days, how long you will have been awake '
              'by the end of the shift, the gap since your previous shift and, once you have at least 3 check-ins after similar sleep, your own past '
              'energy. A total of +1 or more is high, −2 or less is low. Sleep debt only counts days you logged. This is personal tracking, not medical advice.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.mutedText),
            ),
          ]);
        },
      ),
    );
  }
}
