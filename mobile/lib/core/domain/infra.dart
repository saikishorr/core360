import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'safe_to_spend.dart' show addMonthsClamped;

/// Infrastructure renewal and backup maths. Mirrors backend `Core360.Domain/Common/InfraServices.cs` – same vectors.

const infraKinds = ['domain', 'subdomain', 'hosting', 'server', 'databaseServer', 'sslCertificate', 'service', 'cloudAccount'];
const infraKindLabels = {
  'domain': 'Domain',
  'subdomain': 'Subdomain',
  'hosting': 'Hosting',
  'server': 'Server (VPS / dedicated)',
  'databaseServer': 'Database server',
  'sslCertificate': 'SSL certificate',
  'cloudAccount': 'Cloud account',
  'service': 'Service / SaaS',
};
const renewalCycles = ['monthly', 'quarterly', 'yearly', 'twoYears', 'threeYears', 'oneTime'];
const renewalCycleLabels = {'monthly': 'Monthly', 'quarterly': 'Quarterly', 'yearly': 'Yearly', 'twoYears': 'Every 2 years', 'threeYears': 'Every 3 years', 'oneTime': 'One-time'};
const dnsTypes = ['a', 'aaaa', 'cname', 'mx', 'txt', 'ns', 'srv', 'caa'];
const backupFrequencies = ['daily', 'weekly', 'monthly'];

enum RenewalState { ok, dueSoon, overdue }

abstract final class InfraMath {
  static (int, RenewalState) renewal(DateTime renewalDate, int reminderDaysBefore, DateTime today) {
    final days = DateTime.utc(renewalDate.year, renewalDate.month, renewalDate.day).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
    return (days, days < 0 ? RenewalState.overdue : days <= (reminderDaysBefore < 0 ? 0 : reminderDaysBefore) ? RenewalState.dueSoon : RenewalState.ok);
  }

  static DateTime _addYearsClamped(DateTime d, int years) => addMonthsClamped(d, years * 12);

  static DateTime? nextBackupDue(DateTime? lastSucceeded, String frequency) {
    if (lastSucceeded == null) return null;
    return switch (frequency) {
      'daily' => DateTime(lastSucceeded.year, lastSucceeded.month, lastSucceeded.day + 1),
      'weekly' => DateTime(lastSucceeded.year, lastSucceeded.month, lastSucceeded.day + 7),
      _ => addMonthsClamped(lastSucceeded, 1),
    };
  }

  static bool backupOverdue(DateTime? lastSucceeded, String frequency, DateTime today) {
    final due = nextBackupDue(lastSucceeded, frequency);
    return due == null || due.isBefore(DateTime(today.year, today.month, today.day));
  }

  static DateTime? nextRenewal(DateTime date, String cycle) => switch (cycle) {
        'monthly' => addMonthsClamped(date, 1),
        'quarterly' => addMonthsClamped(date, 3),
        'yearly' => _addYearsClamped(date, 1),
        'twoYears' => _addYearsClamped(date, 2),
        'threeYears' => _addYearsClamped(date, 3),
        _ => null,
      };

  static int? monthlyCostMinor(int? costMinor, String? cycle) {
    if (costMinor == null || cycle == null || cycle == 'oneTime') return null;
    return switch (cycle) { 'monthly' => costMinor, 'quarterly' => costMinor ~/ 3, 'yearly' => costMinor ~/ 12, 'twoYears' => costMinor ~/ 24, _ => costMinor ~/ 36 };
  }
}

/// Active items with a renewal date that are due soon or overdue, soonest first.
List<(Json, int, RenewalState)> upcomingRenewals(Iterable<Json> assets, DateTime today) {
  final out = [
    for (final a in assets)
      if ((a['status'] ?? 'active') == 'active' && a.date('renewalDate') != null)
        () {
          final (days, state) = InfraMath.renewal(a.date('renewalDate')!, a.intOrNull('reminderDaysBefore') ?? 30, today);
          return (a, days, state);
        }(),
  ].where((x) => x.$3 != RenewalState.ok).toList()
    ..sort((a, b) {
      final d = a.$1.date('renewalDate')!.compareTo(b.$1.date('renewalDate')!);
      return d != 0 ? d : a.$1.str('name').compareTo(b.$1.str('name'));
    });
  return out;
}

/// The FinTrack subscription that represents an infrastructure cost (one per item). Multi-year items are recorded
/// yearly with the cost spread per year (FinTrack has no multi-year cycle) and say so in the notes.
Json subscriptionFor(Json asset) {
  final cycle = asset['cycle'] as String? ?? 'yearly';
  final years = switch (cycle) { 'twoYears' => 2, 'threeYears' => 3, _ => 1 };
  final cost = asset.integer('costMinor');
  return {
    'kind': 'bill',
    'name': '${infraKindLabels[asset['kind']]?.split(' ').first ?? 'Infra'}: ${asset.str('name')}',
    'amountMinor': cost ~/ years,
    'currency': asset['currency'] ?? 'INR',
    'billingCycle': switch (cycle) { 'monthly' => 'monthly', 'quarterly' => 'quarterly', _ => 'yearly' },
    'nextRenewalDate': asset['renewalDate'] ?? AppTime.isoDate(AppTime.today()),
    'status': 'active',
    'reminderDaysBefore': asset.intOrNull('reminderDaysBefore') ?? 7,
    'notes': years > 1 ? 'Billed every $years years (${MoneyFmt.format(cost)}); shown per year here. Managed from DevDesk → Infrastructure.' : 'Managed from DevDesk → Infrastructure.',
  };
}

/// Creates (or updates) the linked FinTrack subscription after the user confirmed. Never creates a second one.
Future<Json> trackInFinTrack(LocalStore store, Json asset) async {
  final existing = await store.get(EntityType.subscription, asset['subscriptionId'] as String?);
  final sub = await store.save(EntityType.subscription, {...?existing, ...subscriptionFor(asset)});
  if (asset['subscriptionId'] != sub['id']) await store.save(EntityType.infraAsset, {...asset, 'subscriptionId': sub['id']});
  return sub;
}

/// Marks an item renewed: the next renewal date moves one cycle on (and the linked subscription follows).
Future<void> markRenewed(LocalStore store, Json asset) async {
  final from = asset.date('renewalDate') ?? AppTime.today();
  final next = InfraMath.nextRenewal(from, asset['cycle'] as String? ?? 'yearly');
  if (next == null) return;
  final saved = await store.save(EntityType.infraAsset, {...asset, 'renewalDate': AppTime.isoDate(next), 'status': 'active'});
  final sub = await store.get(EntityType.subscription, saved['subscriptionId'] as String?);
  if (sub != null) await store.save(EntityType.subscription, {...sub, 'nextRenewalDate': AppTime.isoDate(next)});
}
