import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/invest/invest_history_screen.dart';
import 'package:core360/features/invest/invest_import_screen.dart';
import 'package:core360/features/invest/invest_journal_screens.dart';
import 'package:core360/features/invest/invest_paper_screens.dart';
import 'package:core360/features/invest/invest_screens.dart';
import 'package:core360/features/invest/invest_watch_screens.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Every Invest360 screen renders with data and meets tap-target, label and contrast guidelines, light and dark.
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
    final today = AppTime.isoDate(AppTime.today());
    final bank = await store.save(EntityType.financialAccount, {'name': 'Bank', 'accountType': 'bank', 'openingBalanceMinor': 1000000, 'openingDate': '2025-01-01'});
    final acc = await store.save(EntityType.investmentAccount, {'name': 'Groww demat', 'platform': 'Groww', 'kind': 'demat', 'cashAccountId': bank['id'], 'referenceLast4': '9F2K'});
    final stock = await store.save(EntityType.instrument, {'name': 'Example Industries', 'assetClass': 'equity', 'exchange': 'nse', 'symbol': 'EXIN', 'sector': 'Capital Goods', 'marketCap': 'small'});
    final fund = await store.save(EntityType.instrument, {'name': 'Index Fund Direct', 'assetClass': 'mutualFund', 'exchange': 'none', 'schemeCode': '135762', 'fundPlan': 'direct', 'expenseRatioBps': 20});
    await store.save(EntityType.investmentTransaction, {'investmentAccountId': acc['id'], 'instrumentId': stock['id'], 'txType': 'buy', 'tradeDate': '2025-06-02', 'quantityE4': 100000, 'amountMinor': 100000, 'chargesMinor': 2000, 'cashAccountId': bank['id']});
    await store.save(EntityType.investmentTransaction, {'investmentAccountId': acc['id'], 'instrumentId': stock['id'], 'txType': 'sell', 'tradeDate': '2025-09-02', 'quantityE4': 20000, 'amountMinor': 30000});
    await store.save(EntityType.investmentTransaction, {'investmentAccountId': acc['id'], 'instrumentId': stock['id'], 'txType': 'dividend', 'tradeDate': '2025-10-02', 'amountMinor': 1000, 'chargesMinor': 100});
    await store.save(EntityType.investmentTransaction, {'investmentAccountId': acc['id'], 'instrumentId': fund['id'], 'txType': 'buy', 'tradeDate': '2025-07-05', 'quantityE4': 123450, 'amountMinor': 300000});
    await store.save(EntityType.pricePoint, {'instrumentId': stock['id'], 'priceDate': '2025-11-01', 'priceE4': 1150000, 'basis': 'manual', 'source': 'manual'});
    await store.save(EntityType.pricePoint, {'instrumentId': stock['id'], 'priceDate': today, 'priceE4': 1200000, 'basis': 'manual', 'source': 'manual'});
    await store.save(EntityType.sipPlan, {'investmentAccountId': acc['id'], 'instrumentId': fund['id'], 'amountMinor': 500000, 'frequency': 'monthly', 'dayOfMonth': 5, 'startDate': '2025-07-05', 'status': 'active', 'stepUpBps': 1000});
    final w = await store.save(EntityType.watchlist, {'name': 'Research'});
    await store.save(EntityType.watchlistItem, {'watchlistId': w['id'], 'instrumentId': stock['id'], 'addedOn': '2025-11-01', 'note': 'Order book'});
    await store.save(EntityType.priceAlert, {'instrumentId': stock['id'], 'kind': 'atOrBelow', 'thresholdE4': 1000000, 'isActive': true});
    final note = await store.save(EntityType.researchNote, {'instrumentId': stock['id'], 'researchDate': '2025-06-01', 'thesis': 'Order book growth', 'risks': 'Delays', 'decision': 'invested', 'priceAtResearchE4': 1000000, 'plannedHorizonMonths': 24});
    final paper = await store.save(EntityType.paperPortfolio, {'name': 'Capex ideas', 'startingCashMinor': 1000000, 'startDate': today, 'strategy': 'Order wins'});
    await store.save(EntityType.paperTrade, {'paperPortfolioId': paper['id'], 'instrumentId': stock['id'], 'side': 'buy', 'tradeDate': today, 'quantityE4': 10000, 'priceE4': 1200000, 'chargesMinor': 0, 'priceDate': today, 'rationale': 'Order book'});
    return {'account': acc['id'] as String, 'stock': stock['id'] as String, 'note': note['id'] as String, 'paper': paper['id'] as String};
  }

  for (final dark in [false, true]) {
    testWidgets('Invest360 screens meet tap-target, label and contrast guidelines (${dark ? 'dark' : 'light'})', (tester) async {
      final ids = (await tester.runAsync(seed))!;
      final handle = tester.ensureSemantics();
      final screens = <Widget>[
        const InvestHubScreen(),
        const HoldingsScreen(),
        HoldingScreen(accountId: ids['account']!, instrumentId: ids['stock']!),
        const InvestmentTransactionsScreen(),
        const InstrumentsScreen(),
        InstrumentScreen(id: ids['stock']!),
        const InvestmentAccountsScreen(),
        const SipsScreen(),
        const SipCalculatorScreen(),
        const DataSourcesScreen(),
        const ValueHistoryScreen(),
        const PaperPortfoliosScreen(),
        PaperPortfolioScreen(id: ids['paper']!),
        const WatchlistsScreen(),
        const PriceAlertsScreen(),
        const InvestImportScreen(),
        const JournalScreen(),
        ResearchNoteScreen(id: ids['note']!),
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
        expect(tester.takeException(), isNull, reason: '${screen.runtimeType} threw');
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
