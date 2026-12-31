import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/architecture.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:core360/features/devdesk/architecture_screens.dart';
import 'package:core360/features/devdesk/freelance_screens.dart';
import 'package:core360/features/devdesk/incident_screens.dart';
import 'package:core360/features/devdesk/infra_screens.dart';
import 'package:core360/features/devdesk/monitor_screens.dart';
import 'package:core360/features/devdesk/project_workspace.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/personal_seed.dart';
import 'support/screen_checks.dart';

void main() {
  setUpAll(AppTime.init);
  late AppDatabase db;
  late LocalStore store;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  Future<Json> read(WidgetTester tester, EntityType type, String id) async => (await tester.runAsync<Json?>(() => store.get(type, id)))!;

  test('incident durations and the average resolution time use only resolved incidents of the last 90 days', () {
    final now = DateTime.utc(2026, 3, 10, 12);
    Json i(String status, String start, [String? end]) => {'status': status, 'startedAtUtc': start, 'resolvedAtUtc': end};
    final list = [
      i('resolved', '2026-03-01T10:00:00Z', '2026-03-01T12:00:00Z'),
      i('resolved', '2026-03-02T10:00:00Z', '2026-03-02T11:00:00Z'),
      i('resolved', '2025-03-02T10:00:00Z', '2025-03-09T11:00:00Z'),
      i('investigating', '2026-03-10T09:00:00Z'),
    ];
    expect(resolutionTime(list, now), (average: const Duration(minutes: 90), count: 2));
    expect(incidentDuration(list.last, now), const Duration(hours: 3));
    expect(resolutionTime([list.last], now), isNull);
  });

  test('a documented database becomes a diagram of its foreign keys', () {
    final s = DataSnapshot({
      EntityType.dbTable: [
        {'id': 't1', 'databaseId': 'd', 'name': 'users'},
        {'id': 't2', 'databaseId': 'd', 'name': 'order:items'},
        {'id': 't3', 'databaseId': 'other', 'name': 'secrets'},
      ],
      EntityType.dbColumn: [
        {'id': 'c1', 'tableId': 't2', 'name': 'user_id', 'referencesTableId': 't1'},
        {'id': 'c2', 'tableId': 't2', 'name': 'secret_id', 'referencesTableId': 't3'},
      ],
    });
    final d = Diagram.parse(databaseDiagram(s, 'd'));
    expect(d.nodes.keys, ['order_items', 'users']);
    expect(d.nodes.values.every((n) => n.kind == 'database'), isTrue);
    expect(d.edges, [(from: 'order_items', to: 'users', label: 'user_id')]);
  });

  Map<String, Widget> screens(Map<String, String> ids) => {
        'lab': const ArchitectureLabScreen(),
        'diagram': DiagramScreen(id: ids['diagram'] ?? 'none'),
        'incidents': const IncidentsScreen(),
        'incident': IncidentScreen(id: ids['incident'] ?? 'none'),
        'client': ClientScreen(id: ids['client'] ?? 'none'),
        'server': InfraAssetScreen(id: ids['server'] ?? 'none'),
        'project': ProjectWorkspaceScreen(id: ids['project'] ?? 'none'),
        'project documents': ProjectWorkspaceScreen(id: ids['project'] ?? 'none', initialTab: 'docs'),
      };

  for (final dark in [false, true]) {
    testWidgets('architecture, incident and client screens are accessible with data (${dark ? 'dark' : 'light'})', (tester) async {
      final ids = (await tester.runAsync(() => seedPersonal(store)))!;
      await checkScreens(tester, db, store, screens(ids), dark: dark, size: const Size(360, 760));
    });
  }

  testWidgets('architecture, incident and client screens work without any record', (tester) async => checkScreens(tester, db, store, screens(const {}), dark: true, size: const Size(320, 640)));

  testWidgets('a template opens the editor with its text', (tester) async {
    await showScreen(tester, db, store, const ArchitectureLabScreen());
    await tester.tap(find.text('New diagram').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Authentication'), 100, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Authentication'));
    await settle(tester);
    expect(find.text('opened /edit/ArchitectureDiagram'), findsOneWidget);
    await closeScreen(tester);
  });

  testWidgets('an incident is worked on: entry, resolved, prevention', (tester) async {
    tester.view.physicalSize = const Size(700, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final incident = (await tester.runAsync(() => store.save(EntityType.serviceIncident, {'title': 'API slow', 'severity': 'high', 'status': 'investigating', 'startedAtUtc': AppTime.isoUtc(AppTime.nowUtc().subtract(const Duration(minutes: 5)))})))!;
    await showScreen(tester, db, store, IncidentScreen(id: incident.id));
    await tester.tap(find.text('Add entry'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'password=hunter2secret');
    await tester.pump();
    expect(find.text('Remove passwords and keys'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Add')).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'Restarted the API');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await settle(tester);
    expect((await read(tester, EntityType.serviceIncident, incident.id)).str('timeline'), endsWith('Restarted the API'));

    await tester.tap(find.widgetWithText(ChoiceChip, 'Resolved'));
    await settle(tester);
    final done = await read(tester, EntityType.serviceIncident, incident.id);
    expect(done['resolvedAtUtc'], isNotNull);
    expect(find.textContaining('Resolved after'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Monitoring'));
    await settle(tester);
    expect((await read(tester, EntityType.serviceIncident, incident.id))['resolvedAtUtc'], isNull, reason: 'reopened');
    await closeScreen(tester);
  });

  testWidgets('a client follow-up can be ticked off', (tester) async {
    tester.view.physicalSize = const Size(700, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ids = (await tester.runAsync(() => seedPersonal(store)))!;
    await showScreen(tester, db, store, ClientScreen(id: ids['client']!));
    expect(find.text('Agreed: Deliver on Friday'), findsOneWidget);
    await tester.tap(find.textContaining('Follow up on'));
    await settle(tester);
    final log = (await tester.runAsync(() => store.all(EntityType.clientInteraction)))!.single;
    expect(log, containsPair('followUpDone', true));
    await closeScreen(tester);
  });

  testWidgets('monitoring says when the last result is old', (tester) async {
    await tester.runAsync(() async {
      final m = await store.save(EntityType.monitoredEndpoint, {'name': 'Portal', 'targetUrl': 'https://example.org', 'method': 'GET', 'intervalMinutes': 15, 'failureThreshold': 3, 'timeoutSeconds': 15, 'isEnabled': true});
      await store.applyRemote(EntityType.monitorResult, '00000000-0000-0000-0000-0000000000a1', 1, false, {'id': '00000000-0000-0000-0000-0000000000a1', 'endpointId': m.id, 'checkedAtUtc': AppTime.isoUtc(AppTime.nowUtc().subtract(const Duration(days: 2))), 'isUp': true, 'statusCode': 200, 'durationMs': 90});
    });
    await showScreen(tester, db, store, const MonitorsScreen());
    expect(find.textContaining('No recent check · last result: up'), findsOneWidget);
    await closeScreen(tester);
  });
}
