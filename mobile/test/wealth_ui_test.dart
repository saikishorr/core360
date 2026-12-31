import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:core360/features/finance/finance_screens.dart';
import 'package:core360/features/finance/wealth_screens.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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

  Future<void> seed() async {
    final today = AppTime.today();
    String at(DateTime d) => AppTime.isoUtc(AppTime.toUtc(DateTime(d.year, d.month, d.day, 9)));
    final month = DateTime(today.year, today.month);
    await store.save(EntityType.planningProfile, {'paydayDayOfMonth': 1});
    final salary = await store.save(EntityType.financialCategory, {'name': 'Salary', 'kind': 'income'});
    final food = await store.save(EntityType.financialCategory, {'name': 'Food', 'kind': 'expense'});
    final bank = await store.save(EntityType.financialAccount, {'name': 'Bank', 'accountType': 'bank', 'openingBalanceMinor': 25000000, 'openingDate': '2020-01-01', 'includeInNetWorth': true});
    Future<void> tx(String type, int minor, DateTime day, String category) =>
        store.save(EntityType.transaction, {'accountId': bank.id, 'transactionType': type, 'status': 'cleared', 'amountMinor': minor, 'categoryId': category, 'occurredAtUtc': at(day), 'merchant': 'Shop'});
    for (var i = 1; i <= 5; i++) {
      await tx('income', 9000000, DateTime(month.year, month.month - i, 1), salary.id);
      for (final d in [5, 15, 25]) {
        await tx('expense', 1500000 + d * 1000, DateTime(month.year, month.month - i, d), food.id);
      }
    }
    await tx('income', 10000000, month, salary.id);
    await tx('expense', 9900000, today, food.id); // unusual
    await store.save(EntityType.loan, {'name': 'Car loan', 'direction': 'borrowed', 'loanKind': 'vehicleLoan', 'status': 'active', 'principalMinor': 40000000, 'interestRateBps': 900, 'tenureMonths': 48, 'startDate': '2026-01-01', 'emiAmountMinor': 1000000, 'emiDayOfMonth': 5});
    await store.save(EntityType.assetItem, {'name': 'Scooter', 'kind': 'vehicle', 'valueMinor': 6000000, 'currency': 'INR', 'valuedOn': '2024-01-01', 'includeInNetWorth': true, 'isClosed': false});
    await store.save(EntityType.assetItem, {'name': 'Owed to a relative', 'kind': 'otherLiability', 'valueMinor': 2000000, 'currency': 'INR', 'valuedOn': AppTime.isoDate(today), 'includeInNetWorth': true, 'isClosed': false});
    await store.save(EntityType.savingsGoal, {'name': 'Trip', 'status': 'active', 'targetAmountMinor': 6000000, 'targetDate': AppTime.isoDate(DateTime(today.year + 1, today.month, 15))});
  }

  final screens = <String, Widget>{
    'hub': const FinanceHubScreen(),
    'overview': const FinancialOverviewScreen(),
    'salary plan': const SalaryPlanScreen(),
    'tax': const TaxEstimateScreen(),
    'assets': const AssetsScreen(),
  };
  for (final dark in [false, true]) {
    testWidgets('finance screens are accessible with data (${dark ? 'dark' : 'light'})', (tester) async {
      await tester.runAsync(seed);
      await checkScreens(tester, db, store, screens, dark: dark, size: const Size(360, 760));
    });
  }

  testWidgets('finance screens work without any record', (tester) async => checkScreens(tester, db, store, screens, dark: false, size: const Size(320, 640)));

  testWidgets('a salary plan is saved only after the user confirms it', (tester) async {
    tester.view.physicalSize = const Size(500, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(seed);
    final before = (await tester.runAsync(() => store.all(EntityType.transaction)))!.length;
    await showScreen(tester, db, store, const SalaryPlanScreen());
    expect(find.text('Confirm plan'), findsOneWidget);

    // More than the salary cannot be confirmed.
    await tester.enterText(find.widgetWithText(TextField, 'Everyday spending'), '500000');
    await tester.pump();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Confirm plan')).onPressed, isNull);
    await tester.tap(find.text('Use the suggestion again'));
    await tester.pump();

    await tester.tap(find.widgetWithText(FilledButton, 'Confirm plan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(await tester.runAsync(() => store.all(EntityType.salaryAllocation)), isEmpty);

    await tester.tap(find.widgetWithText(FilledButton, 'Confirm plan'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm plan').last);
    await settle(tester);
    final plans = (await tester.runAsync(() => store.all(EntityType.salaryAllocation)))!;
    expect(plans, hasLength(1));
    final p = plans.single;
    expect(['commitmentsMinor', 'essentialsMinor', 'emergencyMinor', 'goalsMinor', 'investmentsMinor', 'flexibleMinor'].fold(0, (a, k) => a + p.integer(k)), p.integer('salaryMinor'));
    expect(p.integer('salaryMinor'), 10000000);
    expect(p['transactionId'], isNotNull);
    expect((await tester.runAsync(() => store.all(EntityType.transaction)))!.length, before, reason: 'a plan never creates a transaction');
    expect(find.text('Confirmed'), findsOneWidget);
    await closeScreen(tester);
  });
}
