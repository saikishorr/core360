import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/release.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/notifications/notification_planner.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/devdesk/deployment_screens.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Shared vectors with backend/tests/Core360.UnitTests/DeploymentTests.cs.
void main() {
  setUpAll(() => AppTime.init());
  final now = DateTime.utc(2026, 3, 10, 12);
  String iso(DateTime d) => AppTime.isoUtc(d);

  test('timestamps follow status', () {
    final d = <String, dynamic>{'status': 'planned', 'deployedAtUtc': iso(now), 'finishedAtUtc': iso(now)};
    DeploymentRules.normalize(d, now);
    expect((d['deployedAtUtc'], d['finishedAtUtc']), (null, null));
    d['status'] = 'inProgress';
    DeploymentRules.normalize(d, now);
    expect((d['deployedAtUtc'], d['finishedAtUtc']), (iso(now), null));
    d['status'] = 'succeeded';
    DeploymentRules.normalize(d, now.add(const Duration(minutes: 12)));
    expect((d['deployedAtUtc'], d['finishedAtUtc']), (iso(now), iso(now.add(const Duration(minutes: 12)))));
    final backwards = <String, dynamic>{'status': 'failed', 'deployedAtUtc': iso(now), 'finishedAtUtc': iso(now.subtract(const Duration(hours: 1)))};
    DeploymentRules.normalize(backwards, now);
    expect(backwards['finishedAtUtc'], iso(now));
    final cancelled = <String, dynamic>{'status': 'cancelled', 'deployedAtUtc': iso(now), 'finishedAtUtc': iso(now)};
    DeploymentRules.normalize(cancelled, now);
    expect((cancelled['deployedAtUtc'], cancelled['finishedAtUtc']), (iso(now), null));
  });

  test('checklist progress and toggling', () {
    const text = '- [x] Tests pass\n- [ ] Backup taken\n  * [X] Migrations reviewed\nNot an item\n- [ ] Notes\n- [] broken';
    expect(DeploymentRules.progress(text), (2, 4));
    expect(DeploymentRules.progress(null), (0, 0));
    final items = DeploymentRules.items(text);
    expect(items.map((i) => (i.line, i.text, i.done)), [(0, 'Tests pass', true), (1, 'Backup taken', false), (2, 'Migrations reviewed', true), (4, 'Notes', false)]);
    final toggled = DeploymentRules.toggle(text, 1, true);
    expect(toggled.split('\n')[1], '- [x] Backup taken');
    expect(DeploymentRules.toggle(toggled, 0, false).split('\n').take(2), ['- [ ] Tests pass', '- [x] Backup taken']);
    expect(DeploymentRules.progress(defaultPreDeployChecklist), (0, 4));
  });

  test('stats: success rate and scheduled', () {
    final list = [
      {'status': 'succeeded'},
      {'status': 'succeeded'},
      {'status': 'failed'},
      {'status': 'rolledBack'},
      {'status': 'planned', 'scheduledAtUtc': iso(now.add(const Duration(days: 1)))},
      {'status': 'planned', 'scheduledAtUtc': iso(now.subtract(const Duration(days: 1)))},
      {'status': 'cancelled'},
      {'status': 'succeeded', 'isDeleted': true},
    ];
    final r = DeploymentStats.compute(list, now);
    expect((r.total, r.succeeded, r.failed, r.rolledBack, r.successRatePercent, r.scheduled), (7, 2, 1, 1, 50, 1));
    expect(DeploymentStats.compute([{'status': 'planned'}], now).successRatePercent, isNull);
  });

  test('a scheduled deployment gets a reminder an hour before', () {
    final at = AppTime.nowUtc().add(const Duration(hours: 5));
    final planned = planNotifications({
      EntityType.deployment: [
        {'id': 'd1', 'status': 'planned', 'versionName': '1.3.0', 'environmentKind': 'production', 'scheduledAtUtc': AppTime.isoUtc(at)},
        {'id': 'd2', 'status': 'succeeded', 'versionName': '1.2.0', 'scheduledAtUtc': AppTime.isoUtc(at)},
      ],
    }, const NotificationPrefs(), AppTime.nowUtc());
    final n = planned.where((p) => p.category == NotifyCategory.deployment).single;
    expect((n.title, n.route, n.whenUtc.isAtSameMomentAs(at.subtract(const Duration(hours: 1)))), ('Deployment in 1 hour: 1.3.0', '/dev/deployments/d1', true));
  });

  group('device', () {
    late AppDatabase db;
    late LocalStore store;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = LocalStore(db);
    });
    tearDown(() => db.close());

    test('saving takes the environment kind and stamps times', () async {
      final env = await store.save(EntityType.projectEnvironment, {'projectId': 'p', 'name': 'Staging', 'kind': 'staging'});
      final d = await store.save(EntityType.deployment, {'projectId': 'p', 'versionName': '1.0.0', 'environmentId': env['id'], 'environmentKind': 'production', 'status': 'inProgress'});
      expect((d['environmentKind'], d['deployedAtUtc'] != null, d['finishedAtUtc']), ('staging', true, null));
      final other = await store.save(EntityType.deployment, {'projectId': 'q', 'versionName': '1.0.0', 'environmentId': env['id'], 'environmentKind': 'production'});
      expect(other['environmentKind'], 'production', reason: 'an environment of another project is ignored');
    });

    Widget app(Widget home) => ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
          child: MaterialApp(theme: AppTheme.light(), home: home),
        );

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    testWidgets('deployment screen ticks checklist items, warns before success with open items, shows rollback on failure', (tester) async {
      final d = await tester.runAsync(() => store.save(EntityType.deployment, {
            'projectId': 'p', 'versionName': '2.0.0', 'status': 'planned', 'environmentKind': 'production',
            'preDeployChecklist': '- [ ] Tests pass\n- [ ] Backup taken', 'rollbackInstructions': 'Redeploy **1.9.0**',
          }));
      final id = d!['id'] as String;
      await tester.pumpWidget(app(DeploymentScreen(id: id)));
      await settle(tester);
      expect(find.text('Pre-deployment · 0/2'), findsOneWidget);
      await tester.tap(find.text('Tests pass'));
      await settle(tester);
      expect(find.text('Pre-deployment · 1/2'), findsOneWidget);

      await tester.tap(find.text('Succeeded'));
      await tester.pumpAndSettle();
      expect(find.text('1 checklist item(s) are not ticked yet.'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect((await tester.runAsync(() => store.get(EntityType.deployment, id)))!['status'], 'planned');

      await tester.tap(find.text('Failed'));
      await settle(tester);
      final failed = (await tester.runAsync(() => store.get(EntityType.deployment, id)))!;
      expect((failed['status'], failed['finishedAtUtc'] != null), ('failed', true));
      expect(find.text('Rollback instructions'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
    });
  });
}
