import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/billing.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/devdesk/freelance_screens.dart';
import 'package:core360/features/forms/entity_forms.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Shared vectors with backend/tests/Core360.UnitTests/BillingTests.cs.
void main() {
  setUpAll(() => AppTime.init());

  test('line amounts, tax, totals, states, numbers and payment transaction ids', () {
    const lines = [(1000, 150000, 150000), (1500, 199999, 299999), (333, 100, 33), (2500, 1, 3), (1000, -50000, -50000), (1500, -1, -2)];
    for (final (q, u, e) in lines) {
      expect(BillingMath.lineAmount(q, u), e, reason: '$q × $u');
    }
    expect([BillingMath.lineTax(150000, 1800), BillingMath.lineTax(5, 1800), BillingMath.lineTax(2, 1800), BillingMath.lineTax(-50000, 1800)], [27000, 1, 0, -9000]);
    expect(
        BillingMath.totals([
          {'quantityMilli': 10000, 'unitPriceMinor': 150000, 'taxRateBps': 1800},
          {'quantityMilli': 1000, 'unitPriceMinor': 99900, 'taxRateBps': 0},
          {'quantityMilli': 1000, 'unitPriceMinor': -100000, 'taxRateBps': 1800},
          {'quantityMilli': 1000, 'unitPriceMinor': 777, 'taxRateBps': 1800, 'isDeleted': true},
        ]),
        const BillingTotals(1499900, 252000, 1751900));
    final today = DateTime(2026, 3, 10);
    expect([
      BillingMath.state('draft', 1000, 0, today.subtract(const Duration(days: 5)), today),
      BillingMath.state('sent', 1000, 0, today, today),
      BillingMath.state('sent', 1000, 400, today.subtract(const Duration(days: 1)), today),
      BillingMath.state('sent', 1000, 400, today.add(const Duration(days: 3)), today),
      BillingMath.state('sent', 1000, 1000, today.subtract(const Duration(days: 9)), today),
      BillingMath.state('cancelled', 1000, 0, today, today),
      BillingMath.state('sent', 0, 0, today, today),
    ], [InvoiceState.draft, InvoiceState.sent, InvoiceState.overdue, InvoiceState.partiallyPaid, InvoiceState.paid, InvoiceState.cancelled, InvoiceState.sent]);
    expect(BillingMath.nextNumber('INV', 2026, const []), 'INV-2026-001');
    expect(BillingMath.nextNumber('INV', 2026, const ['INV-2026-002', 'inv-2026-012', 'INV-2025-099', 'QUO-2026-050', 'INV-2026-x']), 'INV-2026-013');
    expect(BillingMath.nextNumber('INV', 2026, const ['INV-2026-999']), 'INV-2026-1000');
    expect(BillingMath.paymentTransactionId('00000000-0000-0000-0000-00000000c0de'), '99dc0eba-c84e-5fb4-a66a-85ce84157a8b');
    expect([parseQuantityMilli('1.5'), parseQuantityMilli('2,25'), parseQuantityMilli('x'), formatQuantity(1500), formatQuantity(2000), formatQuantity(1250)], [1500, 2250, null, '1.5', '2', '1.25']);
  });

  test('line form converts quantity and tax percent', () {
    final def = entityForms[EntityType.billingLine]!;
    final d = {...def.defaults!(), 'invoiceId': 'i', 'description': 'Dev', 'quantity': '2.5', 'unitPriceMinor': 100000, 'taxPercent': '18'};
    expect(def.validate!(d), isEmpty);
    final saved = def.beforeSave!(d);
    expect((saved['quantityMilli'], saved['taxRateBps'], saved.containsKey('quantity')), (2500, 1800, false));
    expect(def.prepare!(saved)['quantity'], '2.5');
    expect(def.validate!({...d, 'quantity': '0'}).keys, ['quantity']);
  });

  group('device', () {
    late AppDatabase db;
    late LocalStore store;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = LocalStore(db);
    });
    tearDown(() => db.close());

    Future<DataSnapshot> snapshot() async => DataSnapshot({for (final t in EntityType.values) t: await store.all(t)});

    Future<(Json, Json, Json)> seed() async {
      final account = await store.save(EntityType.financialAccount, {'name': 'Bank', 'accountType': 'bank', 'openingBalanceMinor': 0, 'openingDate': '2026-01-01'});
      final client = await store.save(EntityType.client, {'name': 'Acme', 'paymentTermsDays': 10});
      final inv = await store.save(EntityType.invoice, {'clientId': client['id'], 'number': 'INV-${AppTime.today().year}-001', 'issuedOn': AppTime.isoDate(AppTime.today()), 'dueOn': AppTime.isoDate(AppTime.today().add(const Duration(days: 10))), 'status': 'sent'});
      await store.save(EntityType.billingLine, {'invoiceId': inv['id'], 'description': 'Build', 'quantityMilli': 1000, 'unitPriceMinor': 100000, 'taxRateBps': 1800});
      return (account, client, inv);
    }

    test('a payment records one income transaction with the server id and is removed with it', () async {
      final (account, _, inv) = await seed();
      final p = await store.save(EntityType.invoicePayment, {'invoiceId': inv['id'], 'amountMinor': 50000, 'receivedOn': '2026-03-10', 'accountId': account['id']});
      await store.save(EntityType.invoicePayment, {...p, 'reference': 'UTR1'});
      final txs = (await store.all(EntityType.transaction)).where((t) => t['sourceType'] == 'InvoicePayment').toList();
      expect(txs.length, 1);
      expect((txs.single['id'], txs.single['amountMinor'], txs.single['transactionType'], txs.single['merchant']), (BillingMath.paymentTransactionId(p['id'] as String), 50000, 'income', 'Acme'));
      final view = InvoiceView(inv, await snapshot(), AppTime.today());
      expect((view.totals.totalMinor, view.paidMinor, view.dueMinor, view.state), (118000, 50000, 68000, InvoiceState.partiallyPaid));
      await store.remove(EntityType.invoicePayment, p['id'] as String);
      expect((await store.all(EntityType.transaction)).where((t) => t['sourceType'] == 'InvoicePayment'), isEmpty);
    });

    test('quotation and milestone conversions, numbering and the freelance summary', () async {
      final (_, client, _) = await seed();
      final q = await store.save(EntityType.quotation, {'clientId': client['id'], 'number': 'QUO-2026-001', 'issuedOn': '2026-03-01', 'status': 'sent'});
      await store.save(EntityType.billingLine, {'quotationId': q['id'], 'description': 'Design', 'quantityMilli': 2000, 'unitPriceMinor': 50000, 'taxRateBps': 0});
      final inv2 = await invoiceFromQuotation(store, await snapshot(), q, 10);
      expect(inv2['number'], 'INV-${AppTime.today().year}-002');
      final s = await snapshot();
      expect(s[EntityType.billingLine].where((l) => l['invoiceId'] == inv2['id']).single['description'], 'Design');
      expect(s[EntityType.quotation].single['status'], 'accepted');

      final m = await store.save(EntityType.paymentMilestone, {'clientId': client['id'], 'title': 'Launch', 'amountMinor': 70000, 'status': 'pending'});
      final inv3 = await invoiceFromMilestone(store, await snapshot(), m, 10);
      final s2 = await snapshot();
      expect((s2[EntityType.paymentMilestone].single['status'], s2[EntityType.paymentMilestone].single['invoiceId']), ('invoiced', inv3['id']));
      final sum = freelanceSummary(s2, AppTime.today());
      expect((sum.outstanding, sum.pendingMilestones), (118000, 0)); // only the sent invoice is outstanding; the new ones are drafts
      expect(sum.invoices.length, 3);
    });

    test('invoice PDF renders', () async {
      final (_, _, inv) = await seed();
      final bytes = await billingPdf(inv, await snapshot(), invoice: true);
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    });

    testWidgets('record payment refuses more than is due and records the rest', (tester) async {
      final (_, _, inv) = (await tester.runAsync(seed))!;
      await tester.pumpWidget(ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
        child: MaterialApp(theme: AppTheme.light(), home: BillingDocScreen(id: inv['id'] as String, invoice: true)),
      ));
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(find.text(MoneyFmt.format(118000)), findsWidgets);
      await tester.tap(find.text('Record payment'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Amount received'), '2000');
      await tester.tap(find.text('Record'));
      await tester.pumpAndSettle();
      expect(find.text('More than the amount due'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Amount received'), '1180');
      await tester.tap(find.text('Record'));
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(find.text('Paid'), findsWidgets);
      final txs = (await tester.runAsync(() => store.all(EntityType.transaction)))!;
      expect(txs.where((t) => t['sourceType'] == 'InvoicePayment').single['amountMinor'], 118000);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
    });
  });
}
