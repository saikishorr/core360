import 'dart:math' as math;

import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/calculators.dart';
import 'package:core360/core/domain/invest.dart';
import 'package:core360/core/domain/safe_to_spend.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/forms/entity_forms.dart';
import 'package:core360/features/invest/invest_screens.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Shared vectors with backend/tests/Core360.UnitTests/InvestMathTests.cs (same hand-worked ledger, Excel XIRR example,
/// closed-form references and deterministic ids).
var _seq = 0;

Json _tx(String type, String date, {int qty = 0, int amount = 0, int charges = 0, int? ratioNew, int? ratioOld, String instrument = 'x', String? sip}) => {
      'id': '00000000-0000-0000-0000-${(++_seq).toRadixString(16).padLeft(12, '0')}',
      'investmentAccountId': 'a',
      'instrumentId': instrument,
      'txType': type,
      'tradeDate': date,
      'quantityE4': qty,
      'amountMinor': amount,
      'chargesMinor': charges,
      'ratioNew': ?ratioNew,
      'ratioOld': ?ratioOld,
      'sipPlanId': ?sip,
    };

List<Json> _ledger() => [
      _tx('dividend', '2024-09-01', amount: 5000, charges: 500),
      _tx('bonus', '2024-08-01', ratioNew: 1, ratioOld: 1),
      _tx('sell', '2024-07-01', qty: 250000, amount: 400000, charges: 3000),
      _tx('split', '2024-06-01', ratioNew: 2, ratioOld: 1),
      _tx('buy', '2024-03-05', qty: 50000, amount: 60000, charges: 1000),
      _tx('buy', '2024-01-10', qty: 100000, amount: 100000, charges: 2000),
    ];

DateTime _d(String s) => DateTime.parse(s);

void main() {
  setUpAll(() => AppTime.init());

  test('trade values round half away from zero', () {
    expect([for (final (q, p) in const [(100000, 12345000), (123450, 316224), (5000, 100), (-5000, 100), (1, 1)]) InvestMath.tradeValueMinor(q, p)], [1234500, 39038, 1, -1, 0]);
  });

  test('FIFO ledger with split, bonus and dividend', () {
    final p = InvestMath.position(_ledger());
    expect((p.quantityE4, p.costMinor, p.investedMinor, p.proceedsMinor, p.realizedMinor, p.dividendsMinor, p.chargesMinor), (100000, 30500, 163000, 397000, 264500, 4500, 6000));
    expect(p.averageCostE4, 305000);
    expect(p.lots, [InvestLot(DateTime(2024, 3, 5), 50000, 30500), InvestLot(DateTime(2024, 8, 1), 50000, 0)]);
    expect(p.issues, isEmpty);
  });

  test('partial sales never lose a paisa; oversells and back-dated sales are flagged', () {
    final txs = [_tx('buy', '2024-01-01', qty: 30000, amount: 1000)];
    final costs = <int>[];
    for (var i = 0; i < 3; i++) {
      final before = InvestMath.position(txs).costMinor;
      txs.add(_tx('sell', '2024-02-0${i + 1}', qty: 10000, amount: 500));
      costs.add(before - InvestMath.position(txs).costMinor);
    }
    expect(costs, [333, 334, 333]);
    expect(InvestMath.position(txs).realizedMinor, 500);

    expect(InvestMath.position([_tx('buy', '2024-01-01', qty: 100000, amount: 1000), _tx('sell', '2024-02-01', qty: 200000, amount: 1000), _tx('split', '2024-02-01', ratioNew: 2, ratioOld: 1)]).issues, isEmpty);
    final buy = _tx('buy', '2024-01-01', qty: 10000, amount: 1000);
    final sell = _tx('sell', '2024-03-01', qty: 10000, amount: 1200);
    expect(InvestMath.oversells([buy], sell), isFalse);
    expect(InvestMath.oversells([buy], _tx('sell', '2024-03-01', qty: 20000, amount: 1200)), isTrue);
    expect(InvestMath.oversells([buy, sell], _tx('sell', '2024-02-01', qty: 5000, amount: 600)), isTrue);
    expect(InvestMath.oversells([sell], {'id': buy['id'], 'isDeleted': true}), isTrue);
    expect(InvestMath.position([buy, _tx('sell', '2024-03-01', qty: 25000, amount: 1)]).issues.single, contains('exceeds the units held by 1.5'));
  });

  test('XIRR matches the Excel reference and closed forms; CAGR and bps', () {
    final excel = [('2008-01-01', -10000), ('2008-03-01', 2750), ('2008-10-30', 4250), ('2009-02-15', 3250), ('2009-04-01', 2750)].map((f) => CashFlow(_d(f.$1), f.$2 * 100)).toList();
    expect(InvestMath.xirr(excel), closeTo(0.373362535, 1e-6));
    expect(InvestMath.xirr([CashFlow(_d('2020-01-01'), -100000), CashFlow(_d('2021-01-01'), 110000)]), closeTo(math.pow(1.1, 365 / 366) - 1, 1e-9));
    expect(InvestMath.xirr([CashFlow(_d('2023-01-01'), -100000), CashFlow(_d('2024-01-01'), 80000)]), closeTo(-0.2, 1e-9));
    expect(InvestMath.xirr([CashFlow(_d('2023-01-01'), -100), CashFlow(_d('2024-01-01'), -100)]), isNull);
    expect(InvestMath.xirr(const []), isNull);
    expect(InvestMath.cagr(100000, 200000, _d('2021-01-01'), _d('2024-01-01')), closeTo(math.pow(2, 1 / 3) - 1, 1e-12));
    expect(InvestMath.cagr(0, 1, _d('2021-01-01'), _d('2024-01-01')), isNull);
    expect([InvestMath.returnBps(9500, 30500), InvestMath.returnBps(-1, 6), InvestMath.returnBps(5, 0), InvestMath.weightBps(1, 2), InvestMath.weightBps(1, 0)], [3115, -1667, null, 5000, 0]);
  });

  test('SIP projection against the annuity-due formula and the server vector', () {
    final p = InvestMath.projectSip(1000000, 12, 1200, 0, 0);
    final closedForm = 1000000 * ((math.pow(1.01, 12) - 1) / 0.01) * 1.01;
    expect(p.investedMinor, 12000000);
    expect((p.valueMinor - closedForm).abs(), lessThanOrEqualTo(12));
    expect(p.valueMinor, 12809327); // same as SharedVectors.Sip12 on the server
    final stepped = InvestMath.projectSip(1000000, 24, 0, 1000, 600);
    expect((stepped.investedMinor, stepped.valueMinor, stepped.finalInstalmentMinor, stepped.realValueMinor), (25200000, 25200000, 1100000, (25200000 / 1.1236).round()));
    expect(InvestMath.projectSip(1000000, 0, 1200, 0, 0).valueMinor, 0);
    expect(() => InvestMath.projectSip(-1, 12, 0, 0, 0), throwsRangeError);
    expect([InvestMath.requiredMonthlySip(p.valueMinor, 12, 1200, 0), InvestMath.requiredMonthlySip(p.valueMinor + 1, 12, 1200, 0), InvestMath.requiredMonthlySip(0, 12, 1200, 0), InvestMath.requiredMonthlySip(1200000, 12, 0, 0)],
        [1000000, 1000100, 0, 100000]);
  });

  test('SIP schedules, step-up amounts and instalment matching', () {
    List<String> iso(Iterable<DateTime> ds) => ds.map(AppTime.isoDate).toList();
    expect(iso(InvestMath.sipDates('monthly', 5, _d('2026-01-15'), null, _d('2026-01-01'), _d('2026-05-31'))), ['2026-02-05', '2026-03-05', '2026-04-05', '2026-05-05']);
    expect(InvestMath.sipDates('monthly', 20, _d('2026-01-15'), null, _d('2026-01-01'), _d('2026-05-31')).length, 5);
    expect(iso(InvestMath.sipDates('quarterly', 10, _d('2026-01-10'), null, _d('2026-06-01'), _d('2026-12-31'))), ['2026-07-10', '2026-10-10']);
    expect(iso(InvestMath.sipDates('weekly', 1, _d('2026-01-01'), null, _d('2026-01-10'), _d('2026-01-31'))), ['2026-01-15', '2026-01-22', '2026-01-29']);
    expect(iso(InvestMath.sipDates('weekly', 1, _d('2026-01-01'), _d('2026-01-20'), _d('2026-01-10'), _d('2026-01-31'))), ['2026-01-15']);
    expect(InvestMath.sipDates('monthly', 5, _d('2027-01-01'), null, _d('2026-01-01'), _d('2026-12-31')), isEmpty);

    final plan = {'id': 'p', 'amountMinor': 1000000, 'frequency': 'monthly', 'dayOfMonth': 15, 'startDate': '2026-01-15', 'stepUpBps': 1000, 'status': 'active'};
    expect([for (final d in ['2027-01-14', '2027-01-15', '2028-02-01']) InvestMath.sipAmountOn(plan, _d(d))], [1000000, 1100000, 1210000]);
    expect(AppTime.isoDate(InvestMath.nextSipDate(plan, _d('2026-01-16'))!), '2026-02-15');
    expect(InvestMath.nextSipDate({...plan, 'status': 'paused'}, _d('2026-01-16')), isNull);

    final monthly = {'id': 'm', 'amountMinor': 500000, 'frequency': 'monthly', 'dayOfMonth': 5, 'startDate': '2026-01-01', 'status': 'active'};
    final buys = [_tx('buy', '2026-01-06', qty: 10000, amount: 500000, sip: 'm'), _tx('buy', '2026-03-02', qty: 10000, amount: 500000, sip: 'm'), _tx('buy', '2026-02-05', qty: 10000, amount: 500000)];
    expect(InvestMath.instalments(monthly, buys, _d('2026-01-01'), _d('2026-05-31'), _d('2026-04-09')).map((i) => i.state),
        [InstalmentState.recorded, InstalmentState.notRecorded, InstalmentState.recorded, InstalmentState.due, InstalmentState.upcoming]);
    expect([
      InvestMath.monthlyCommitment({'amountMinor': 100000, 'frequency': 'weekly', 'status': 'active'}),
      InvestMath.monthlyCommitment({'amountMinor': 300001, 'frequency': 'quarterly', 'status': 'active'}),
      InvestMath.monthlyCommitment({'amountMinor': 300001, 'status': 'cancelled'}),
    ], [433333, 100000, 0]);
  });

  test('ISIN check digits, freshness, ids and number formats', () {
    expect([for (final i in ['US0378331005', 'INF846K01WO1', 'INF109KC12K1', 'US0378331006', 'INE009A0102', 'us0378331005', '1N0378331005', null]) InvestMath.isValidIsin(i)],
        [true, true, true, false, false, false, false, false]);
    final today = _d('2026-11-26');
    PriceFreshness f(String? b, int ago) => InvestMath.freshness(b, today.subtract(Duration(days: ago)), today);
    expect([f('nav', 1), f('manual', 4), f('endOfDay', 5), f('nav', 10), f('nav', 11), f('realTime', 0), f('delayed', 1), f('realTime', 5), f(null, 0)], [
      PriceFreshness.current, PriceFreshness.current, PriceFreshness.stale, PriceFreshness.stale, PriceFreshness.outdated, PriceFreshness.current, PriceFreshness.stale, PriceFreshness.outdated, PriceFreshness.unavailable,
    ]);
    expect(InvestMath.cashTransactionId('00000000-0000-0000-0000-00000000c0de'), 'b65124a8-a5df-5fc1-a841-f9a1fd0d65c5');
    expect(InvestMath.pricePointId('00000000-0000-0000-0000-00000000c0de', _d('2026-11-25'), 'amfi'), '1c5685c9-4a71-5563-88cc-6387c126ed54');
    expect([for (final q in [125000, 30000, 125, -15000]) InvestMath.formatQuantity(q)], ['12.5', '3', '0.0125', '-1.5']);
    expect([InvestMath.parseScaled('12.5'), InvestMath.parseScaled('0,0125'), InvestMath.parseScaled('1.23456'), InvestMath.parseScaled('x'), InvestMath.parseScaled('₹1234.5', decimals: 2)], [125000, 125, null, null, 123450]);
    expect([InvestMath.formatPrice(12345000), InvestMath.formatPrice(316224), InvestMath.formatBps(3115, signed: true), InvestMath.formatBps(-1667), InvestMath.formatBps(null)], ['₹1234.50', '₹31.6224', '+31.15 %', '-16.67 %', '—']);
  });

  test('portfolio values priced holdings and never invents prices', () {
    final txs = [..._ledger(), _tx('buy', '2024-08-15', qty: 10000, amount: 50000, instrument: 'y')];
    final prices = [
      {'id': 'p1', 'instrumentId': 'x', 'priceDate': '2024-09-01', 'priceE4': 400000, 'basis': 'manual', 'source': 'manual'},
      {'id': 'p2', 'instrumentId': 'x', 'priceDate': '2024-08-30', 'priceE4': 380000, 'basis': 'manual', 'source': 'manual'},
      {'id': 'p3', 'instrumentId': 'x', 'priceDate': '2024-09-02', 'priceE4': 999, 'basis': 'manual', 'isDeleted': true},
    ];
    final r = PortfolioMath.build(txs, prices, _d('2024-09-03'));
    final t = r.totals;
    expect((t.costMinor, t.valueMinor, t.unrealizedMinor, t.realizedMinor, t.dividendsMinor, t.investedMinor, t.changeMinor, t.openHoldings, t.unpricedHoldings, t.staleHoldings),
        (80500, 90000, 9500, 264500, 4500, 213000, 2000, 2, 1, 0));
    expect(t.xirr, isNull);
    expect(t.xirrNote, contains('no price'));
    final y = r.holdings.singleWhere((h) => h.instrumentId == 'y');
    expect((y.valueMinor, y.unrealizedMinor, y.freshness, y.isPriced), (50000, null, PriceFreshness.unavailable, false));
    final priced = PortfolioMath.build(_ledger(), prices, _d('2024-09-03'));
    expect(priced.totals.xirr, isNotNull);
    expect(priced.totals.xirrNote, contains('less than a year'));
    expect(PortfolioMath.build(_ledger(), prices, _d('2024-10-03')).holdings.first.freshness, PriceFreshness.outdated);
    expect(PortfolioMath.allocation(const [('Equity', 300), ('Debt', 100), ('Equity', 100), ('Zero', 0)]), [('Equity', 400, 8000), ('Debt', 100, 2000)]);
  });

  test('cash flows never count as spending; balances include them', () {
    expect([InvestCashFlow.of('buy', 100000, 2000), InvestCashFlow.of('sell', 400000, 3000), InvestCashFlow.of('dividend', 5000, 500), InvestCashFlow.of('split', 0, 0)],
        [('investment', -102000), ('investment', 397000), ('income', 4500), (null, 0)]);
    final tx = {'accountId': 'bank', 'transactionType': 'investment', 'amountMinor': -102000, 'status': 'cleared', 'occurredAtUtc': '2026-03-05T12:00:00Z'};
    expect(FinanceCalc.balance({'id': 'bank', 'openingBalanceMinor': 500000}, [tx]), 398000);
    expect(FinanceCalc.month([tx], 2026, 3).expense, 0);
  });

  test('safe-to-spend keeps SIP instalments of the cycle reserved', () {
    final base = SafeToSpend.compute(1, _d('2026-03-11'), transactions: const []);
    final r = SafeToSpend.compute(1, _d('2026-03-11'), transactions: const [], sipPlans: const [
      {'amountMinor': 400000, 'frequency': 'monthly', 'dayOfMonth': 5, 'startDate': '2025-03-05', 'stepUpBps': 1000, 'status': 'active'},
      {'amountMinor': 100000, 'frequency': 'weekly', 'startDate': '2026-03-02', 'status': 'active'},
      {'amountMinor': 999999, 'frequency': 'monthly', 'dayOfMonth': 10, 'startDate': '2026-01-01', 'status': 'paused'},
    ]);
    expect(r.committedMinor - base.committedMinor, 440000 + 5 * 100000);
  });

  test('transaction form converts quantities and prices and mirrors the server rules', () {
    final def = entityForms[EntityType.investmentTransaction]!;
    final d = {...def.defaults!(), 'investmentAccountId': 'a', 'instrumentId': 'x', '_qty': '12.345', '_price': '31.6224'};
    expect(def.validate!(d), isEmpty);
    final saved = def.beforeSave!(d);
    expect((saved['quantityE4'], saved['priceE4'], saved['amountMinor'], saved.containsKey('_qty')), (123450, 316224, 39038, false));
    expect(def.prepare!(saved)['_qty'], '12.345');
    expect(def.validate!({...d, 'amountMinor': 100000}).keys, ['_price']); // qty × price ≠ amount
    expect(def.validate!({...d, '_qty': '0'}).keys, contains('_qty'));
    expect(def.validate!({...d, 'txType': 'split', 'ratioNew': 2, 'ratioOld': 2}).keys, ['ratioNew']);
    final split = def.beforeSave!({...d, 'txType': 'split', 'ratioNew': 5, 'ratioOld': 1, 'cashAccountId': 'bank', 'amountMinor': 9});
    expect((split['quantityE4'], split['amountMinor'], split['cashAccountId'], split['priceE4']), (0, 0, null, null));
    expect(entityForms[EntityType.instrument]!.validate!({'assetClass': 'equity', 'exchange': 'nse', 'symbol': 'X', 'isin': 'us0378331006'}).keys, ['isin']);
    final price = entityForms[EntityType.pricePoint]!.beforeSave!({'instrumentId': 'x', 'priceDate': '2026-11-25', '_price': '29.185'});
    expect((price['priceE4'], price['basis'], price['source']), (291850, 'manual', 'manual'));
  });

  group('device', () {
    late AppDatabase db;
    late LocalStore store;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = LocalStore(db);
    });
    tearDown(() => db.close());

    Future<(Json, Json, Json)> seed() async {
      final bank = await store.save(EntityType.financialAccount, {'name': 'Bank', 'accountType': 'bank', 'openingBalanceMinor': 1000000, 'openingDate': '2026-01-01'});
      final acc = await store.save(EntityType.investmentAccount, {'name': 'Groww demat', 'kind': 'demat', 'cashAccountId': bank['id']});
      final inst = await store.save(EntityType.instrument, {'name': 'Test Industries', 'assetClass': 'equity', 'exchange': 'nse', 'symbol': 'TESTCO', 'sector': 'Capital Goods'});
      return (bank, acc, inst);
    }

    test('one FinTrack cash movement per trade, updated on edit and removed on delete', () async {
      final (bank, acc, inst) = await seed();
      final buy = await store.save(EntityType.investmentTransaction, {'investmentAccountId': acc['id'], 'instrumentId': inst['id'], 'txType': 'buy', 'tradeDate': '2026-03-02', 'quantityE4': 100000, 'amountMinor': 100000, 'chargesMinor': 2000, 'cashAccountId': bank['id']});
      final div = await store.save(EntityType.investmentTransaction, {'investmentAccountId': acc['id'], 'instrumentId': inst['id'], 'txType': 'dividend', 'tradeDate': '2026-03-10', 'amountMinor': 1000, 'chargesMinor': 100, 'cashAccountId': bank['id']});
      Future<List<Json>> mirrors() async => (await store.all(EntityType.transaction)).where((t) => t['sourceType'] == 'InvestmentTransaction').toList();
      var m = await mirrors();
      expect(m.length, 2);
      final cash = m.singleWhere((t) => t['sourceId'] == buy['id']);
      expect((cash['id'], cash['transactionType'], cash['amountMinor'], cash['merchant']), (InvestMath.cashTransactionId(buy['id'] as String), 'investment', -102000, 'Test Industries'));
      expect(m.singleWhere((t) => t['sourceId'] == div['id'])['transactionType'], 'income');

      await store.save(EntityType.investmentTransaction, {...buy, 'chargesMinor': 3000});
      await store.save(EntityType.investmentTransaction, {...buy, 'chargesMinor': 3000, 'notes': 'same cash'});
      m = await mirrors();
      expect((m.length, m.singleWhere((t) => t['sourceId'] == buy['id'])['amountMinor']), (2, -103000));
      expect(FinanceCalc.balance(bank, await store.all(EntityType.transaction)), 1000000 - 103000 + 900);

      await store.remove(EntityType.investmentTransaction, div['id'] as String);
      await store.save(EntityType.investmentTransaction, {...buy, 'chargesMinor': 3000, 'cashAccountId': null});
      expect(await mirrors(), isEmpty);
    });

    testWidgets('Invest360 dashboard: empty state, then holdings at cost with an explicit no-price note', (tester) async {
      Future<void> settle() async {
        for (var i = 0; i < 3; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
          await tester.pump(const Duration(milliseconds: 500));
        }
      }

      await tester.pumpWidget(ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
        child: MaterialApp(theme: AppTheme.dark(), home: const InvestHubScreen()),
      ));
      await settle();
      expect(find.text('Add investment account'), findsOneWidget);

      final (bank, acc, inst) = (await tester.runAsync(seed))!;
      await tester.runAsync(() => store.save(EntityType.investmentTransaction, {'investmentAccountId': acc['id'], 'instrumentId': inst['id'], 'txType': 'buy', 'tradeDate': '2026-03-02', 'quantityE4': 100000, 'amountMinor': 100000, 'cashAccountId': bank['id']}));
      await settle();
      expect(find.textContaining('1 at cost (no price)'), findsOneWidget);
      expect(find.textContaining('no recorded price and are shown at cost'), findsOneWidget);
      expect(find.textContaining('nothing here is investment advice'), findsOneWidget);
      await tester.scrollUntilVisible(find.textContaining('unavailable – no licensed exchange data source'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('unavailable – no licensed exchange data source'), findsOneWidget);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pumpAndSettle();

      await tester.runAsync(() => store.save(EntityType.pricePoint, {'instrumentId': inst['id'], 'priceDate': AppTime.isoDate(AppTime.today()), 'priceE4': 1200000, 'basis': 'manual', 'source': 'manual'}));
      await settle();
      expect(find.textContaining('Gain ${MoneyFmt.format(20000)}'), findsWidgets);
      expect(find.textContaining('above your 20.00 % limit'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
    });

    testWidgets('SIP calculator shows principal and growth separately with the assumption disclaimer', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: const SipCalculatorScreen()));
      await tester.enterText(find.widgetWithText(TextField, 'Duration'), '1');
      await tester.enterText(find.widgetWithText(TextField, 'Conservative'), '12');
      await tester.pump();
      expect(find.text('You invest ${MoneyFmt.format(12000000)}'), findsWidgets);
      expect(find.textContaining('Estimated value ${MoneyFmt.format(12809327)}'), findsOneWidget);
      await tester.scrollUntilVisible(find.textContaining('not expected or guaranteed'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('not expected or guaranteed'), findsOneWidget);
    });
  });
}
