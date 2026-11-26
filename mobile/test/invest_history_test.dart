import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/invest.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/invest/invest_history_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Value history and drawdown. Shared vectors with backend/tests/Core360.UnitTests/PortfolioHistoryTests.cs (hand-worked):
/// 10 units bought at ₹100 on 10 Jan, 5 more at ₹100 on 15 Feb, a ₹20 dividend on 20 Mar; prices ₹110 (31 Jan), ₹90 (27 Feb), ₹99 (31 Mar), ₹120 (15 Apr).
Json _tx(String type, String date, int qty, int amount, {String instrument = 'x'}) =>
    {'id': '$type$date$instrument', 'investmentAccountId': 'a', 'instrumentId': instrument, 'txType': type, 'tradeDate': date, 'quantityE4': qty, 'amountMinor': amount};
Json _price(String date, int e4) => {'id': 'p$date', 'instrumentId': 'x', 'priceDate': date, 'priceE4': e4, 'basis': 'manual', 'source': 'manual', 'retrievedAtUtc': '${date}T00:00:00Z'};

List<Json> _trades() => [_tx('buy', '2026-01-10', 100000, 100000), _tx('buy', '2026-02-15', 50000, 50000), _tx('dividend', '2026-03-20', 0, 2000)];
List<Json> _prices() => [_price('2026-01-31', 1100000), _price('2026-02-27', 900000), _price('2026-03-31', 990000), _price('2026-04-15', 1200000)];
final _today = DateTime(2026, 4, 20);

void main() {
  setUpAll(() => AppTime.init());

  test('month ends are the previous months, then today', () {
    expect(PortfolioHistory.monthEnds(_today, 4).map(AppTime.isoDate), ['2025-12-31', '2026-01-31', '2026-02-28', '2026-03-31', '2026-04-20']);
    expect(PortfolioHistory.monthEnds(DateTime(2024, 3, 5), 1).map(AppTime.isoDate), ['2024-02-29', '2024-03-05']);
  });

  test('values, returns and drawdown match the hand-worked vector', () {
    final r = PortfolioHistory.build(_trades(), _prices(), PortfolioHistory.monthEnds(_today, 4));
    expect(r.points.map((p) => p.valueMinor), [0, 110000, 135000, 148500, 180000]);
    expect(r.points.last.staleHoldings, 1);
    expect(r.periods.map((p) => p.netFlowMinor), [100000, 50000, -2000, 0]);
    expect(r.periods.map((p) => p.gainMinor), [10000, -25000, 15500, 31500]);
    expect(r.periods.map((p) => p.returnBps), [2000, -1852, 1157, 2121]);
    expect((r.maxDrawdownBps, r.peakDate, r.troughDate, r.periodsMeasured, r.periodsExcluded), (-1852, DateTime(2026, 1, 31), DateTime(2026, 2, 28), 4, 0));
  });

  test('a holding without a price is shown at cost and its periods are excluded', () {
    final r = PortfolioHistory.build([..._trades(), _tx('buy', '2026-03-05', 10000, 30000, instrument: 'y')], _prices(), PortfolioHistory.monthEnds(_today, 4));
    expect((r.points[3].valueMinor, r.points[3].unpricedHoldings), (178500, 1));
    expect((r.periods[2].gainMinor, r.periods[3].returnBps), (null, null));
    expect((r.maxDrawdownBps, r.periodsMeasured, r.periodsExcluded), (-1852, 2, 2));
  });

  test('no history without trades', () {
    final r = PortfolioHistory.build([], [], PortfolioHistory.monthEnds(_today, 2));
    expect(r.points.every((p) => p.valueMinor == 0), isTrue);
    expect((r.maxDrawdownBps, r.periodsMeasured, r.periodsExcluded), (null, 0, 0));
  });

  testWidgets('the screen shows month-end values, the largest drawdown and the missing-price warning', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    final store = LocalStore(db);
    final today = AppTime.today();
    final me1 = DateTime(today.year, today.month, 0), me2 = DateTime(today.year, today.month - 1, 0);
    await tester.runAsync(() async {
      final acc = await store.save(EntityType.investmentAccount, {'name': 'Demat', 'kind': 'demat'});
      final x = await store.save(EntityType.instrument, {'name': 'History Co', 'assetClass': 'equity', 'exchange': 'nse', 'symbol': 'HIST'});
      final y = await store.save(EntityType.instrument, {'name': 'Unpriced Co', 'assetClass': 'equity', 'exchange': 'nse', 'symbol': 'UNPR'});
      await store.save(EntityType.investmentTransaction, {'investmentAccountId': acc['id'], 'instrumentId': x['id'], 'txType': 'buy', 'tradeDate': AppTime.isoDate(me2.subtract(const Duration(days: 5))), 'quantityE4': 100000, 'amountMinor': 100000});
      await store.save(EntityType.investmentTransaction, {'investmentAccountId': acc['id'], 'instrumentId': y['id'], 'txType': 'buy', 'tradeDate': AppTime.isoDate(today), 'quantityE4': 10000, 'amountMinor': 5000});
      await store.save(EntityType.pricePoint, {'instrumentId': x['id'], 'priceDate': AppTime.isoDate(me2), 'priceE4': 1100000, 'basis': 'manual', 'source': 'manual'});
      await store.save(EntityType.pricePoint, {'instrumentId': x['id'], 'priceDate': AppTime.isoDate(me1), 'priceE4': 990000, 'basis': 'manual', 'source': 'manual'});
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
      child: MaterialApp(theme: AppTheme.light(), home: const ValueHistoryScreen()),
    ));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(find.text('Value history'), findsOneWidget);
    expect(find.textContaining('without a recorded price'), findsOneWidget); // Unpriced Co, bought today
    expect(find.textContaining('-10.00 %'), findsWidgets); // ₹1,100 → ₹990 with nothing added before Unpriced Co: the largest drawdown
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(db.close);
  });
}
