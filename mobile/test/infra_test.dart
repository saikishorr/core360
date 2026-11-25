import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/infra.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/notifications/notification_planner.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/devdesk/infra_screens.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Shared vectors with backend/tests/Core360.UnitTests/InfraTests.cs.
void main() {
  setUpAll(() => AppTime.init());
  final today = DateTime(2026, 3, 10);

  test('renewal state', () {
    const vectors = [
      ('2026-03-10', 30, 0, RenewalState.dueSoon),
      ('2026-04-09', 30, 30, RenewalState.dueSoon),
      ('2026-04-10', 30, 31, RenewalState.ok),
      ('2026-03-09', 30, -1, RenewalState.overdue),
      ('2026-03-11', 0, 1, RenewalState.ok),
      ('2026-03-10', -5, 0, RenewalState.dueSoon),
    ];
    for (final (date, reminder, days, state) in vectors) {
      expect(InfraMath.renewal(DateTime.parse(date), reminder, today), (days, state), reason: date);
    }
  });

  test('backups, renewal cycles and monthly cost', () {
    expect(InfraMath.nextBackupDue(null, 'daily'), isNull);
    expect(InfraMath.nextBackupDue(today, 'daily'), DateTime(2026, 3, 11));
    expect(InfraMath.nextBackupDue(DateTime(2026, 1, 31), 'monthly'), DateTime(2026, 2, 28));
    expect(InfraMath.backupOverdue(null, 'weekly', today), isTrue);
    expect(InfraMath.backupOverdue(DateTime(2026, 3, 9), 'daily', today), isFalse);
    expect(InfraMath.backupOverdue(DateTime(2026, 3, 8), 'daily', today), isTrue);
    expect(InfraMath.backupOverdue(DateTime(2026, 3, 3), 'weekly', today), isFalse);
    expect(InfraMath.nextRenewal(DateTime(2027, 2, 28), 'yearly'), DateTime(2028, 2, 28));
    expect(InfraMath.nextRenewal(DateTime(2028, 2, 29), 'yearly'), DateTime(2029, 2, 28));
    expect(InfraMath.nextRenewal(today, 'oneTime'), isNull);
    expect([
      InfraMath.monthlyCostMinor(99900, 'monthly'),
      InfraMath.monthlyCostMinor(99900, 'quarterly'),
      InfraMath.monthlyCostMinor(99900, 'yearly'),
      InfraMath.monthlyCostMinor(null, 'yearly'),
      InfraMath.monthlyCostMinor(500, 'oneTime'),
    ], [99900, 33300, 8325, null, null]);
  });

  test('upcoming renewals and reminders', () {
    final assets = [
      {'id': 'a', 'name': 'b.in', 'kind': 'domain', 'renewalDate': '2026-03-30', 'reminderDaysBefore': 30},
      {'id': 'b', 'name': 'a.in TLS', 'kind': 'sslCertificate', 'renewalDate': '2026-03-08', 'reminderDaysBefore': 14},
      {'id': 'c', 'name': 'vps', 'kind': 'server', 'renewalDate': '2026-06-01', 'reminderDaysBefore': 7},
      {'id': 'd', 'name': 'old.in', 'kind': 'domain', 'renewalDate': '2026-03-11', 'status': 'expired'},
    ];
    expect(upcomingRenewals(assets, today).map((x) => '${x.$1['name']}:${x.$2}:${x.$3.name}'), ['a.in TLS:-2:overdue', 'b.in:20:dueSoon']);

    final soon = AppTime.today().add(const Duration(days: 10));
    final planned = planNotifications({
      EntityType.infraAsset: [
        {'id': 'x', 'name': 'cinebook.in', 'kind': 'domain', 'renewalDate': AppTime.isoDate(soon), 'reminderDaysBefore': 5},
      ],
      EntityType.backupSchedule: [
        {'id': 'y', 'name': 'Nightly', 'frequency': 'weekly', 'lastSucceededOn': AppTime.isoDate(AppTime.today())},
      ],
    }, const NotificationPrefs(), AppTime.nowUtc(), horizon: const Duration(days: 30));
    final infra = planned.where((n) => n.category == NotifyCategory.infrastructure).toList();
    expect(infra.map((n) => n.key).toSet(), {'infra-x-lead', 'infra-x-3d', 'backup-y'});
    expect(infra.firstWhere((n) => n.key == 'infra-x-lead').route, '/dev/infra/x');
  });

  test('multi-year costs are spread per year in FinTrack', () {
    final sub = subscriptionFor({'kind': 'domain', 'name': 'cinebook.in', 'costMinor': 300000, 'cycle': 'threeYears', 'renewalDate': '2027-01-01'});
    expect((sub['name'], sub['amountMinor'], sub['billingCycle'], sub['nextRenewalDate'], sub['kind']), ('Domain: cinebook.in', 100000, 'yearly', '2027-01-01', 'bill'));
    expect(sub['notes'], contains('every 3 years'));
  });

  group('device', () {
    late AppDatabase db;
    late LocalStore store;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = LocalStore(db);
    });
    tearDown(() => db.close());

    test('tracking in FinTrack links one subscription; renewing moves both dates', () async {
      final a = await store.save(EntityType.infraAsset, {'kind': 'hosting', 'name': 'Shared hosting', 'costMinor': 120000, 'cycle': 'yearly', 'renewalDate': '2026-04-01', 'reminderDaysBefore': 14});
      final sub = await trackInFinTrack(store, a);
      final linked = (await store.get(EntityType.infraAsset, a['id'] as String))!;
      expect(linked['subscriptionId'], sub['id']);
      await trackInFinTrack(store, {...linked, 'costMinor': 150000});
      final subs = await store.all(EntityType.subscription);
      expect((subs.length, subs.single['amountMinor']), (1, 150000), reason: 'never duplicated');

      await markRenewed(store, (await store.get(EntityType.infraAsset, a['id'] as String))!);
      expect((await store.get(EntityType.infraAsset, a['id'] as String))!['renewalDate'], '2027-04-01');
      expect((await store.all(EntityType.subscription)).single['nextRenewalDate'], '2027-04-01');
    });

    testWidgets('infrastructure screen shows due renewals, monthly cost and overdue backups', (tester) async {
      final t = AppTime.today();
      await tester.runAsync(() async {
        await store.save(EntityType.infraAsset, {'kind': 'sslCertificate', 'name': 'api TLS', 'renewalDate': AppTime.isoDate(t.subtract(const Duration(days: 1))), 'reminderDaysBefore': 14});
        await store.save(EntityType.infraAsset, {'kind': 'server', 'name': 'vps-1', 'costMinor': 60000, 'cycle': 'monthly'});
        await store.save(EntityType.backupSchedule, {'name': 'Nightly DB', 'frequency': 'daily', 'isActive': true});
      });
      await tester.pumpWidget(ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
        child: MaterialApp(theme: AppTheme.light(), home: const InfraScreen()),
      ));
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(find.text('Expired 1 day(s) ago'), findsWidgets);
      expect(find.text(MoneyFmt.format(60000)), findsOneWidget);
      expect(find.text('1 backup(s) overdue.'), findsOneWidget);
      await tester.tap(find.text('Done today'));
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(find.text('1 backup(s) overdue.'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
    });
  });
}
