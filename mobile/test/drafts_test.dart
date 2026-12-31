import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/drafts.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() => AppTime.init());

  final t0 = DateTime.utc(2026, 3, 10, 13, 0);
  Map<Object?, Object?> native(String key, int amount, {String direction = 'debit', String? merchant, String kind = 'PAYMENT', DateTime? at, String? decision}) => {
        'key': key,
        'amountMinor': amount,
        'direction': direction,
        'merchant': merchant,
        'kind': kind,
        'atMs': (at ?? t0).millisecondsSinceEpoch,
        'sourceApp': 'com.phonepe.app',
        'decision': decision,
      };

  test('native drafts map to records; duplicates match the Kotlin rules', () {
    final d = Drafts.fromNative(native('DEBIT:45000:1:swiggy', 45000, merchant: 'swiggy@icici', kind: 'FOOD_DELIVERY'));
    expect(d['kind'], 'foodDelivery');
    expect(d['status'], 'pending');
    expect(d['id'], isNull, reason: 'the id depends on the account');

    final upi = Drafts.fromNative(native('k2', 45000, merchant: 'Swiggy', at: t0.add(const Duration(seconds: 40))));
    final noMerchant = Drafts.fromNative(native('k3', 45000, at: t0.add(const Duration(minutes: 2))));
    final other = Drafts.fromNative(native('k4', 45000, merchant: 'Uber', at: t0.add(const Duration(minutes: 1))));
    final later = Drafts.fromNative(native('k5', 45000, merchant: 'Swiggy', at: t0.add(const Duration(hours: 3))));
    expect(Drafts.isDuplicate(d, upi), isTrue);
    expect(Drafts.isDuplicate(upi, noMerchant), isTrue);
    expect(Drafts.isDuplicate(upi, other), isFalse);
    expect(Drafts.isDuplicate(upi, later), isFalse);
  });

  group('import and confirm', () {
    late AppDatabase db;
    late LocalStore store;
    late Json cash;
    late Json food;
    late Json salary;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      store = LocalStore(db);
      cash = await store.save(EntityType.financialAccount, {'name': 'Cash', 'accountType': 'cash', 'currency': 'INR', 'openingBalanceMinor': 0, 'sortOrder': 0});
      food = await store.save(EntityType.financialCategory, {'name': 'Food & Dining', 'kind': 'expense'});
      salary = await store.save(EntityType.financialCategory, {'name': 'Salary', 'kind': 'income'});
    });
    tearDown(() => db.close());

    Future<DataSnapshot> snap() async => DataSnapshot({
          for (final t in [EntityType.transaction, EntityType.financialCategory, EntityType.financialAccount]) t: await store.all(t),
        });

    test('drafts stay on the device and duplicates are skipped', () async {
      final s = await snap();
      final added = await Drafts.importNative(store, [
        native('a', 45000, merchant: 'swiggy@icici', kind: 'FOOD_DELIVERY'),
        native('b', 45000, merchant: 'Swiggy', at: t0.add(const Duration(seconds: 30))),
        native('c', 29900, merchant: 'NETFLIX'),
      ], defaultAccountId: cash.id, snapshot: () => s);
      expect(added, 2);
      expect((await store.all(EntityType.transactionDraft)).every((d) => d['status'] == 'pending'), isTrue);
      expect(await store.all(EntityType.transaction), isEmpty, reason: 'nothing is posted before confirmation');
      expect((await db.select(db.outbox).get()).where((o) => o.entityType == 'TransactionDraft'), isEmpty);
    });

    test('confirming creates one linked transaction, logs a meal for food orders, and is idempotent', () async {
      await Drafts.importNative(store, [native('a', 45000, merchant: 'Swiggy', kind: 'FOOD_DELIVERY')], defaultAccountId: cash.id, snapshot: () => DataSnapshot({}));
      final draft = (await store.all(EntityType.transactionDraft)).single;
      final s = await snap();
      expect(Drafts.suggestCategory(s, draft), food.id);

      await Drafts.confirm(store, draft, accountId: cash.id, categoryId: food.id, logMeal: true);
      await Drafts.confirm(store, draft, accountId: cash.id, categoryId: food.id, logMeal: true);
      final txs = await store.all(EntityType.transaction);
      expect(txs, hasLength(1));
      expect(txs.single['sourceType'], 'TransactionDraft');
      expect(txs.single['sourceId'], draft.id);
      expect(txs.single['transactionType'], 'expense');
      expect((await store.all(EntityType.transactionDraft)).single['status'], 'confirmed');
      final meals = (await store.all(EntityType.healthRecord)).where((r) => r['metric'] == 'meal').toList();
      expect(meals, hasLength(1));
      expect(meals.single['source'], 'paymentNotification');
      // The real transaction syncs; the draft does not.
      expect((await db.select(db.outbox).get()).map((o) => o.entityType).toSet(), containsAll(['Transaction', 'HealthRecord']));
      expect((await db.select(db.outbox).get()).where((o) => o.entityType == 'TransactionDraft'), isEmpty);
    });

    test('a decision from the notification is applied; payday creates one checklist per month', () async {
      final s = await snap();
      await Drafts.importNative(store, [
        native('pay', 5200000, direction: 'credit', merchant: 'acme.payroll@hdfcbank', kind: 'INCOME', decision: 'confirm'),
        native('pay2', 3000000, direction: 'credit', merchant: 'bonus', kind: 'INCOME', at: t0.add(const Duration(days: 2)), decision: 'confirm'),
        native('junk', 9900, merchant: 'Spam', decision: 'dismiss'),
      ], defaultAccountId: cash.id, snapshot: () => s, paydayChecklist: ['Start SIP', 'Reset budgets']);

      final txs = await store.all(EntityType.transaction);
      expect(txs, hasLength(2));
      expect(txs.every((t) => t['transactionType'] == 'income' && t['categoryId'] == salary.id), isTrue);
      final drafts = {for (final d in await store.all(EntityType.transactionDraft)) d['dedupeKey']: d['status']};
      expect(drafts, {'pay': 'confirmed', 'pay2': 'confirmed', 'junk': 'dismissed'});
      final tasks = (await store.all(EntityType.taskItem)).where((t) => t['tags'] == 'payday').toList();
      expect(tasks, hasLength(1));
      expect((await store.all(EntityType.taskChecklistItem)).map((c) => c['text']), ['Start SIP', 'Reset budgets']);
    });
  });
}
