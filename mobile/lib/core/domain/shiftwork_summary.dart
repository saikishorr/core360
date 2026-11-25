import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'calculators.dart';
import 'drafts.dart';
import 'signals_model.dart';
import 'snapshot.dart';
import 'wellbeing.dart';

final class SleepSummary {
  const SleepSummary(this.minutes, this.startUtc, this.endUtc, {required this.estimated, this.interruptions});

  final int minutes;
  final DateTime? startUtc;
  final DateTime? endUtc;

  /// True when it is a phone-signal estimate the user has not confirmed yet.
  final bool estimated;
  final int? interruptions;
}

final class FoodBudgetSummary {
  const FoodBudgetSummary(this.spentMinor, this.limitMinor);

  final int spentMinor;
  final int limitMinor;

  double get used => limitMinor == 0 ? 0 : spentMinor / limitMinor;
}

/// Data for the shift-worker dashboard cards and home-screen widget lines. Every value is null when its feature is
/// not in use, so the dashboard looks exactly as before until the user opts in.
final class ShiftWorkSummary {
  ShiftWorkSummary(DataSnapshot s, DateTime nowUtc) {
    final today = AppTime.dateOnly(AppTime.local(nowUtc));
    final yesterday = today.subtract(const Duration(days: 1));

    final confirmed = SleepLog.last(s);
    final confirmedDate = confirmed?.date('date');
    if (confirmed != null && confirmedDate != null && !confirmedDate.isBefore(yesterday)) {
      lastSleep = SleepSummary((confirmed['value'] as num).toInt(), confirmed.utc('startUtc'), confirmed.utc('endUtc'),
          estimated: false, interruptions: confirmed.intOrNull('interruptions'));
    } else if (SignalModel.sleepPrefill(s, nowUtc) case final p?) {
      lastSleep = SleepSummary(p.minutes, p.startUtc, p.endUtc, estimated: true);
    }

    final signal = SignalModel.day(s, today);
    final free = signal?.intOrNull('longestFreeMinutes');
    if (free != null && free > 0) {
      phoneFreeMinutes = free;
      phoneFreeStartUtc = signal!.utc('longestFreeStartUtc');
      phoneFreeEndUtc = signal.utc('longestFreeEndUtc');
    }

    final energy = EnergyStats.daily(s[EntityType.energyCheckIn], today);
    if (energy.any((e) => e != null)) energyLast7 = energy;

    final food = s[EntityType.financialCategory].where((c) => c['kind'] == 'expense' && c['name'] == 'Food & Dining').firstOrNull;
    if (food != null) {
      final totals = FinanceCalc.month(s[EntityType.transaction], today.year, today.month);
      final budget = FinanceCalc.budgets(s[EntityType.budget], totals, today).where((b) => b.budget['categoryId'] == food.id).firstOrNull;
      if (budget != null) foodBudget = FoodBudgetSummary(budget.spent, budget.limit);
    }

    pendingDrafts = Drafts.pending(s);
  }

  SleepSummary? lastSleep;
  int? phoneFreeMinutes;
  DateTime? phoneFreeStartUtc;
  DateTime? phoneFreeEndUtc;

  /// Daily average energy, oldest first; null days had no check-in.
  List<double?>? energyLast7;
  FoodBudgetSummary? foodBudget;
  List<Json> pendingDrafts = const [];

  /// Home-screen widget line, or '' when not in use.
  String get phoneFreeLine => phoneFreeMinutes == null
      ? ''
      : 'Phone-free ${DateFmt.duration(phoneFreeMinutes!)}${phoneFreeStartUtc == null ? '' : ' (${DateFmt.time(AppTime.local(phoneFreeStartUtc!))}–${DateFmt.time(AppTime.local(phoneFreeEndUtc!))})'}';

  String get draftsLine => pendingDrafts.isEmpty
      ? ''
      : '${pendingDrafts.length} payment${pendingDrafts.length == 1 ? '' : 's'} to confirm · ${MoneyFmt.format(pendingDrafts.fold(0, (a, d) => a + d.integer('amountMinor')))}';
}
