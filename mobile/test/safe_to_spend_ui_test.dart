import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/drafts.dart';
import 'package:core360/core/domain/safe_to_spend.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/notifications/notification_planner.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/widgets/widgets.dart';
import 'package:core360/features/finance/safe_to_spend_screens.dart';
import 'package:core360/features/forms/entity_forms.dart';
import 'package:core360/features/home_widgets/home_widget_sync.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() => AppTime.init());
  late AppDatabase db;
  late LocalStore store;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  Future<DataSnapshot> snapshot() async => DataSnapshot({for (final t in EntityType.values) t: await store.all(t)});

  test('safe-to-spend updates as soon as an expense or a payment draft is confirmed, and feeds the widget line', () async {
    final today = AppTime.today();
    await store.save(EntityType.planningProfile, {'sleepTargetMinutes': 480, 'paydayDayOfMonth': today.day});
    final account = await store.save(EntityType.financialAccount, {'name': 'Bank', 'accountType': 'bank', 'openingBalanceMinor': 0, 'openingDate': '2026-01-01'});
    final now = AppTime.nowUtc();
    await store.save(EntityType.transaction, {'transactionType': 'income', 'status': 'cleared', 'amountMinor': 3000000, 'accountId': account['id'], 'occurredAtUtc': AppTime.isoUtc(now)});
    final before = SafeToSpend.of(await snapshot(), today)!;
    expect(before.cycleStart, AppTime.dateOnly(today)); // payday today → new cycle
    expect(before.safeTodayMinor, SafeToSpend.floorDiv(3000000, before.daysLeft));

    await store.save(EntityType.transaction, {'transactionType': 'expense', 'status': 'cleared', 'amountMinor': 25000, 'accountId': account['id'], 'occurredAtUtc': AppTime.isoUtc(now)});
    final afterExpense = SafeToSpend.of(await snapshot(), today)!;
    expect(afterExpense.safeTodayMinor, before.safeTodayMinor - 25000);

    final draft = await store.save(EntityType.transactionDraft, {
      'status': 'pending', 'direction': 'debit', 'kind': 'payment', 'amountMinor': 12000, 'currency': 'INR', 'merchant': 'Cafe', 'occurredAtUtc': AppTime.isoUtc(now), 'dedupeKey': 'k1',
    });
    await Drafts.confirm(store, draft, accountId: account['id'] as String);
    final s = await snapshot();
    expect(SafeToSpend.of(s, today)!.safeTodayMinor, before.safeTodayMinor - 37000);
    expect(HomeWidgetSummary.compute(s, today)['safe_line'], startsWith('Safe to spend ₹'));
    expect(HomeWidgetSummary.compute(DataSnapshot({}), today)['safe_line'], '');
  });

  test('recharges: editor predicts the next due date, "Recharged" moves it, reminders say recharge', () async {
    final def = entityForms[EntityType.subscription]!;
    final saved = def.beforeSave!({...def.defaults!(), 'kind': 'recharge', 'name': 'Jio', 'amountMinor': 29900, 'validityDays': 28, 'lastPaidOn': '2026-03-01'});
    expect(saved['nextRenewalDate'], '2026-03-29');

    final sub = await store.save(EntityType.subscription, saved);
    await markRecharged(store, sub);
    final moved = (await store.get(EntityType.subscription, sub['id'] as String))!;
    expect(moved['lastPaidOn'], AppTime.isoDate(AppTime.today()));
    expect(moved['nextRenewalDate'], AppTime.isoDate(AppTime.today().add(const Duration(days: 28))));

    final reminder = planNotifications({EntityType.subscription: [moved]}, const NotificationPrefs(), AppTime.nowUtc(), horizon: const Duration(days: 40))
        .singleWhere((n) => n.category == NotifyCategory.subscription);
    expect(reminder.title, startsWith('Jio recharge due'));
    expect(reminder.route, '/finance/safe-to-spend');
  });

  testWidgets('card is hidden until a payday is set and flags overspending', (tester) async {
    final today = DateTime(2026, 3, 11);
    Widget card(DataSnapshot s) => MaterialApp(theme: AppTheme.light(), home: Scaffold(body: SafeToSpendCard(snapshot: s, today: today)));
    await tester.pumpWidget(card(DataSnapshot({})));
    expect(find.byType(AppCard), findsNothing);

    final profile = {EntityType.planningProfile: [{'id': 'p', 'paydayDayOfMonth': 1}]};
    await tester.pumpWidget(card(DataSnapshot({
      ...profile,
      EntityType.transaction: [
        {'transactionType': 'income', 'amountMinor': 2100000, 'occurredAtUtc': '2026-03-01T05:00:00Z'},
      ],
    })));
    expect(find.text('Safe to spend today'), findsOneWidget);
    expect(find.text('Payday in 21 days'), findsOneWidget);
    expect(find.text(MoneyFmt.format(100000)), findsOneWidget);

    await tester.pumpWidget(card(DataSnapshot({
      ...profile,
      EntityType.transaction: [
        {'transactionType': 'income', 'amountMinor': 2100000, 'occurredAtUtc': '2026-03-01T05:00:00Z'},
        {'transactionType': 'expense', 'amountMinor': 150000, 'occurredAtUtc': '2026-03-11T05:00:00Z'},
      ],
    })));
    expect(find.text('Over today\'s allowance'), findsOneWidget);
    expect(find.text(MoneyFmt.format(50000)), findsOneWidget);
  });
}
