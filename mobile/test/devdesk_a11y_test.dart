import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/devdesk/bug_screens.dart';
import 'package:core360/features/devdesk/deployment_screens.dart';
import 'package:core360/features/devdesk/devdesk_hub.dart';
import 'package:core360/features/devdesk/freelance_screens.dart';
import 'package:core360/features/devdesk/snippet_screens.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Accessibility guidelines (tap-target size, labelled tap targets, text contrast) on key DevDesk screens, light and dark.
void main() {
  setUpAll(() => AppTime.init());
  late AppDatabase db;
  late LocalStore store;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  Future<Map<String, String>> seed() async {
    final p = await store.save(EntityType.project, {'name': 'Cinebook', 'status': 'active', 'targetDate': AppTime.isoDate(AppTime.today().add(const Duration(days: 3)))});
    await store.save(EntityType.taskItem, {'title': 'Seat map', 'projectId': p['id'], 'status': 'todo', 'devStage': 'codeReview', 'kind': 'feature'});
    final bug = await store.save(EntityType.devIssue, {'projectId': p['id'], 'title': 'Crash', 'severity': 'critical', 'status': 'open', 'stepsToReproduce': '1. Open\n2. Tap'});
    final snippet = await store.save(EntityType.codeSnippet, {'title': 'Retry', 'language': 'dart'});
    await store.save(EntityType.snippetFile, {'snippetId': snippet['id'], 'fileName': 'retry.dart', 'content': 'final x = 1;'});
    final dep = await store.save(EntityType.deployment, {'projectId': p['id'], 'versionName': '1.0.0', 'status': 'planned', 'preDeployChecklist': '- [ ] Tests pass'});
    final client = await store.save(EntityType.client, {'name': 'Acme'});
    final inv = await store.save(EntityType.invoice, {'clientId': client['id'], 'number': 'INV-1', 'issuedOn': AppTime.isoDate(AppTime.today()), 'dueOn': AppTime.isoDate(AppTime.today()), 'status': 'sent'});
    await store.save(EntityType.billingLine, {'invoiceId': inv['id'], 'description': 'Build', 'quantityMilli': 1000, 'unitPriceMinor': 100000});
    return {'bug': bug['id'] as String, 'snippet': snippet['id'] as String, 'deployment': dep['id'] as String, 'invoice': inv['id'] as String};
  }

  for (final dark in [false, true]) {
    testWidgets('DevDesk screens meet tap-target, label and contrast guidelines (${dark ? 'dark' : 'light'})', (tester) async {
      final ids = (await tester.runAsync(seed))!;
      final handle = tester.ensureSemantics();
      final screens = <Widget>[
        const DevDeskHubScreen(),
        BugDetailScreen(id: ids['bug']!),
        SnippetDetailScreen(id: ids['snippet']!),
        DeploymentScreen(id: ids['deployment']!),
        BillingDocScreen(id: ids['invoice']!, invoice: true),
      ];
      for (final screen in screens) {
        await tester.pumpWidget(ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
          child: MaterialApp(theme: dark ? AppTheme.dark() : AppTheme.light(), home: screen),
        ));
        for (var i = 0; i < 3; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
          await tester.pump(const Duration(milliseconds: 500));
        }
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: '${screen.runtimeType} tap targets');
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: '${screen.runtimeType} labels');
        await expectLater(tester, meetsGuideline(textContrastGuideline), reason: '${screen.runtimeType} contrast');
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
      handle.dispose();
    });
  }
}
