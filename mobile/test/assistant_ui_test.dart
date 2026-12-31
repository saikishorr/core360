import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:core360/features/assistant/assistant_screens.dart';
import 'package:core360/features/automation/automation_screens.dart';
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/personal_seed.dart';
import 'support/screen_checks.dart';

void main() {
  setUpAll(AppTime.init);
  late AppDatabase db;
  late LocalStore store;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  Future<List<Json>> all(WidgetTester tester, EntityType type) async => (await tester.runAsync(() => store.all(type)))!;

  for (final dark in [false, true]) {
    testWidgets('assistant and automation screens are accessible (${dark ? 'dark' : 'light'})', (tester) async {
      late String chat;
      await tester.runAsync(() async {
        await seedPersonal(store);
        chat = (await store.save(EntityType.assistantChat, {'title': 'Money'})).id;
        await store.save(EntityType.assistantMessage, {'chatId': chat, 'role': 'user', 'text': 'How much did I spend on food?', 'sentAtUtc': '2026-01-01T08:00:00Z'});
        await store.save(EntityType.assistantMessage, {'chatId': chat, 'role': 'assistant', 'source': 'local', 'text': '**₹1,000** on food.', 'understood': true, 'sentAtUtc': '2026-01-01T08:00:01Z', 'links': [['Finance', '/finance']]});
      });
      await checkScreens(tester, db, store, {
        'new chat': const AssistantScreen(),
        'chat': AssistantScreen(chatId: chat),
        'history': const AssistantHistoryScreen(),
        'settings': const AssistantSettingsScreen(),
        'automation': const AutomationScreen(),
      }, dark: dark, size: const Size(360, 760));
    });
  }

  testWidgets('a question in a new chat is answered on the phone and kept in the history', (tester) async {
    await tester.runAsync(() => seedPersonal(store));
    await showScreen(tester, db, store, const AssistantScreen());
    await tester.enterText(find.byType(TextField), 'What should I focus on today?');
    await tester.tap(find.byTooltip('Send'));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Calculated on this phone'), findsOneWidget);
    var messages = await all(tester, EntityType.assistantMessage);
    expect([for (final m in messages) m['role']]..sort(), ['assistant', 'user']);
    expect(messages.every((m) => m['external'] != true), isTrue);
    expect((await all(tester, EntityType.assistantChat)).single.str('title'), contains('focus'));

    // The second question continues the same conversation.
    await tester.enterText(find.byType(TextField), 'How much did I spend on food?');
    await tester.tap(find.byTooltip('Send'));
    await settle(tester);
    messages = await all(tester, EntityType.assistantMessage);
    expect(messages, hasLength(4));
    expect({for (final m in messages) m['chatId']}, hasLength(1));
    await closeScreen(tester);
  });

  testWidgets('a suggested record is only added after a tap', (tester) async {
    final tasks = (await all(tester, EntityType.taskItem)).length;
    await showScreen(tester, db, store, const AssistantScreen());
    await tester.enterText(find.byType(TextField), 'Add a task to call the bank tomorrow');
    await tester.tap(find.byTooltip('Send'));
    await settle(tester);
    expect(await all(tester, EntityType.taskItem), hasLength(tasks), reason: 'nothing is written without confirmation');
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await settle(tester);
    expect((await all(tester, EntityType.taskItem)).map((t) => t.str('title').toLowerCase()), contains('call the bank'));
    await closeScreen(tester);
  });
}
