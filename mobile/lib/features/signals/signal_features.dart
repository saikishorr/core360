import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/drafts.dart';
import '../../core/domain/routine.dart';
import '../../core/domain/signals_model.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/platform/signals.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../shiftwork/closeout_screen.dart';
import 'drafts_screens.dart';

/// Workplace arrival/departure for a shift, compared with the plan. Pure, for tests.
final class ShiftActuals {
  const ShiftActuals(this.arrivalUtc, this.departureUtc, this.earlyMinutes, this.overtimeMinutes);

  final DateTime? arrivalUtc;
  final DateTime? departureUtc;

  /// Positive = arrived before the planned start.
  final int? earlyMinutes;

  /// Minutes worked after the planned end (never negative).
  final int? overtimeMinutes;

  /// Arrival is looked up on the shift's start date, departure on its end date (overnight shifts).
  static ShiftActuals? of(DataSnapshot s, Json shift) {
    final start = shift.utc('startUtc');
    final end = shift.utc('endUtc');
    if (start == null || end == null) return null;
    final arriveDay = SignalModel.day(s, AppTime.dateOnly(AppTime.local(start)));
    final leaveDay = SignalModel.day(s, AppTime.dateOnly(AppTime.local(end)));
    // Only arrivals/departures within 4 hours of the plan count for this shift.
    DateTime? near(DateTime? t, DateTime planned) => t != null && t.difference(planned).inMinutes.abs() <= 240 ? t : null;
    final arrival = near(arriveDay?.utc('workplaceArrivalUtc'), start);
    final departure = near(leaveDay?.utc('workplaceDepartureUtc'), end);
    if (arrival == null && departure == null) return null;
    final overtime = departure?.difference(end).inMinutes;
    return ShiftActuals(arrival, departure, arrival == null ? null : start.difference(arrival).inMinutes, overtime == null ? null : (overtime < 0 ? 0 : overtime));
  }
}

/// Wires passive signals into other features. Called once at start-up.
void registerSignalFeatures() {
  suggestedActualMinutes = SignalModel.studySuggestion;
  if (_registered) return;
  _registered = true;
  closeOutExtraSections
    ..add(draftsCloseOutSection)
    ..add(_workplaceSection);
  SignalsNotifier.importHooks.add(_importDrafts);
}

bool _registered = false;

/// Takes parsed payments from the Kotlin queue and turns them into drafts (and applies notification decisions).
Future<void> _importDrafts(Ref ref) async {
  if (!ref.read(signalsProvider).settings.payments) return;
  final queued = await SignalsNotifier.channel.invokeListMethod<Map<Object?, Object?>>('takeDrafts') ?? const [];
  if (queued.isEmpty) return;
  final store = ref.read(localStoreProvider);
  Future<DataSnapshot> load() async => DataSnapshot({
        EntityType.transaction: await store.all(EntityType.transaction),
        EntityType.financialCategory: await store.all(EntityType.financialCategory),
        EntityType.financialAccount: await store.all(EntityType.financialAccount),
      });
  final snapshot = await load();
  final raw = await ref.read(databaseProvider).getValue(paydayChecklistKey);
  await Drafts.importNative(
    store,
    queued,
    defaultAccountId: CloseOut.defaultAccount(snapshot)?.id,
    snapshot: () => snapshot,
    paydayChecklist: raw == null ? null : (jsonDecode(raw) as List).cast<String>(),
  );
}

Widget? _workplaceSection(BuildContext context, WidgetRef ref, DataSnapshot s, DateTime date) {
  final shift = s[EntityType.workShift].where((x) => x['shiftDate'] == AppTime.isoDate(date) && RoutinePlanner.isActiveShift(x)).firstOrNull;
  if (shift == null) return null;
  final a = ShiftActuals.of(s, shift);
  if (a == null) return null;
  String t(DateTime? x) => x == null ? '–' : DateFmt.time(AppTime.local(x));
  final applied = shift['status'] == 'worked' && shift.integer('overtimeMinutes') == (a.overtimeMinutes ?? shift.integer('overtimeMinutes'));
  return Padding(
    padding: const EdgeInsets.only(top: Spacing.md),
    child: AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Shift times from your workplace', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: Spacing.xs),
        Text('Arrived ${t(a.arrivalUtc)}${a.earlyMinutes == null ? '' : a.earlyMinutes! >= 0 ? ' (${a.earlyMinutes} min early)' : ' (${-a.earlyMinutes!} min late)'} · '
            'left ${t(a.departureUtc)}${a.overtimeMinutes == null ? '' : ' · overtime ${DateFmt.duration(a.overtimeMinutes!)}'}'),
        const SizedBox(height: Spacing.sm),
        if (applied)
          const Text('Applied to this shift.')
        else
          OutlinedButton(
            onPressed: () async {
              await ref.read(localStoreProvider).save(EntityType.workShift, {
                ...shift,
                'status': 'worked',
                if (a.overtimeMinutes != null) 'overtimeMinutes': a.overtimeMinutes!.clamp(0, 960),
                'notes': [shift.strOrNull('notes'), 'At work ${t(a.arrivalUtc)}–${t(a.departureUtc)} (workplace)'].whereType<String>().join('\n'),
              });
              if (context.mounted) showSnack(context, 'Shift updated');
            },
            child: const Text('Mark worked with this overtime'),
          ),
      ]),
    ),
  );
}
