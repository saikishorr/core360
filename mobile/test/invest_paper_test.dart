import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/invest.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/forms/entity_forms.dart';
import 'package:core360/features/invest/invest_paper_screens.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Paper portfolio maths. Shared vectors with backend/tests/Core360.UnitTests/PaperMathTests.cs (hand-worked): ₹10,000 notional cash; buy 10 X at ₹100 + ₹20
/// charges, buy 5 Y at ₹200, sell 4 X at ₹120 − ₹5 charges; X later recorded at ₹130, Y never priced.
Json _t(String id, String side, String instrument, String date, int qty, int price, {int charges = 0}) =>
    {'id': id, 'paperPortfolioId': 'pf', 'instrumentId': instrument, 'side': side, 'tradeDate': date, 'quantityE4': qty, 'priceE4': price, 'chargesMinor': charges};
List<Json> _trades() => [
      _t('t1', 'buy', 'x', '2026-03-02', 100000, 1000000, charges: 2000),
      _t('t2', 'buy', 'y', '2026-03-03', 50000, 2000000),
      _t('t3', 'sell', 'x', '2026-03-10', 40000, 1200000, charges: 500),
    ];
const Json _portfolio = {'id': 'pf', 'name': 'Ideas', 'startingCashMinor': 1000000, 'startDate': '2026-03-01'};

void main() {
  setUpAll(() => AppTime.init());

  test('cash, value, gain and unpriced positions match the hand-worked vector', () {
    final prices = [{'id': 'p', 'instrumentId': 'x', 'priceDate': '2026-03-20', 'priceE4': 1300000, 'basis': 'manual', 'source': 'manual'}];
    final r = PaperMath.evaluate(_portfolio, _trades(), prices, DateTime(2026, 3, 21));
    expect((r.cashMinor, r.holdingsValueMinor, r.totalMinor, r.gainMinor, r.returnBps, r.openPositions, r.unpricedPositions), (845500, 178000, 1023500, 23500, 235, 2, 1));
    expect(r.holdings.singleWhere((h) => h.instrumentId == 'x').position.realizedMinor, 6700);
    expect(r.issues, isEmpty);
    expect(PaperMath.sinceEntryBps(_trades().first, prices.first), 3000);
    expect(PaperMath.sinceEntryBps(_trades().first, {'priceDate': '2026-03-01', 'priceE4': 1}), isNull); // a price before the trade says nothing
  });

  test('spending more notional cash than available or overselling is reported', () {
    expect(PaperMath.cashIssues(150000, _trades()), ['The purchase on 2026-03-03 needs more notional cash than is available.']);
    final r = PaperMath.evaluate(_portfolio, [..._trades(), _t('t4', 'sell', 'y', '2026-03-11', 60000, 2000000)], const [], DateTime(2026, 3, 21));
    expect(r.issues, anyElement(contains('exceeds the units held')));
  });

  group('device rules', () {
    late AppDatabase db;
    late LocalStore store;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = LocalStore(db);
    });
    tearDown(() => db.close());

    test('trades are entered today, keep their price, respect cash and holdings; starting cash is fixed once traded', () async {
      final today = AppTime.isoDate(AppTime.today());
      final old = AppTime.isoDate(AppTime.today().subtract(const Duration(days: 30)));
      final pf = await store.save(EntityType.paperPortfolio, {'name': 'Test', 'startingCashMinor': 100000, 'startDate': old});
      Json trade(String side, int qty, int price, {String? date}) => {'paperPortfolioId': pf['id'], 'instrumentId': 'x', 'side': side, 'tradeDate': date ?? today, 'quantityE4': qty, 'priceE4': price, 'chargesMinor': 0};

      expect(await paperTradeStoredErrors(trade('buy', 10000, 1000000, date: old), store), contains('_qty')); // backdated
      expect((await paperTradeStoredErrors(trade('buy', 200000, 1000000), store))['_qty'], contains('notional cash')); // ₹2,000 > ₹1,000
      expect((await paperTradeStoredErrors(trade('sell', 10000, 1000000), store))['_qty'], contains('more units'));
      expect(await paperTradeStoredErrors(trade('buy', 5000, 1000000), store), isEmpty);
      final saved = await store.save(EntityType.paperTrade, trade('buy', 5000, 1000000));

      expect(await paperTradeStoredErrors({...saved, 'priceE4': 900000}, store), contains('rationale'));
      expect(await paperTradeStoredErrors({...saved, 'rationale': 'Updated reasoning'}, store), isEmpty);
      expect(await paperPortfolioStoredErrors({...pf, 'startingCashMinor': 900000}, store), contains('startingCashMinor'));
      await store.save(EntityType.paperPortfolio, {...pf, 'isClosed': true});
      expect(await paperTradeStoredErrors(trade('buy', 1000, 1000000), store), contains('paperPortfolioId'));
    });

    test('the form fixes the trade date to today and drops the recorded-price date when the price is typed over', () {
      final def = entityForms[EntityType.paperTrade]!;
      final out = def.beforeSave!({'paperPortfolioId': 'pf', 'instrumentId': 'x', 'side': 'buy', '_qty': '2', '_price': '101.5', '_recordedPriceE4': 1000000, 'priceDate': '2026-03-01'});
      expect((out['tradeDate'], out['quantityE4'], out['priceE4'], out['priceDate'], out.containsKey('_qty')), (AppTime.isoDate(AppTime.today()), 20000, 1015000, null, false));
      final kept = def.beforeSave!({'side': 'buy', '_qty': '2', '_price': '100', '_recordedPriceE4': 1000000, 'priceDate': '2026-03-01'});
      expect(kept['priceDate'], '2026-03-01');
    });
  });

  testWidgets('the portfolio screen shows totals, entry prices with the move since, and the disclaimer', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    final store = LocalStore(db);
    final today = AppTime.isoDate(AppTime.today());
    late String id;
    await tester.runAsync(() async {
      final x = await store.save(EntityType.instrument, {'name': 'Paper Co', 'assetClass': 'equity', 'exchange': 'nse', 'symbol': 'PAPR'});
      final pf = await store.save(EntityType.paperPortfolio, {'name': 'Capex ideas', 'startingCashMinor': 1000000, 'startDate': today, 'strategy': 'Order wins'});
      id = pf['id'] as String;
      await store.save(EntityType.paperTrade, {'paperPortfolioId': id, 'instrumentId': x['id'], 'side': 'buy', 'tradeDate': today, 'quantityE4': 50000, 'priceE4': 1000000, 'chargesMinor': 0, 'rationale': 'Order book'});
      await store.save(EntityType.pricePoint, {'instrumentId': x['id'], 'priceDate': today, 'priceE4': 1100000, 'basis': 'manual', 'source': 'manual'});
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
      child: MaterialApp(theme: AppTheme.light(), home: PaperPortfolioScreen(id: id)),
    ));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(find.text(MoneyFmt.format(1005000)), findsOneWidget); // ₹9,500 cash + 5 × ₹110
    expect(find.text('+10.00 %'), findsOneWidget); // since entry
    await tester.scrollUntilVisible(find.textContaining('Notional money'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Notional money'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(db.close);
  });
}
