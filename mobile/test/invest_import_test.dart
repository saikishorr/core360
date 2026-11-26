import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/calculators.dart';
import 'package:core360/core/domain/invest.dart';
import 'package:core360/core/domain/invest_import.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/invest/invest_import_screen.dart';
import 'package:drift/native.dart';
import 'package:excel/excel.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Header of a tradebook export as commonly produced by Indian discount brokers (column names only – no real data).
const _tradebookHeader = 'symbol,isin,trade_date,exchange,segment,series,trade_type,auction,quantity,price,trade_id,order_id,order_execution_time';

void main() {
  setUpAll(() => AppTime.init());

  test('CSV parsing: quotes, embedded delimiters, semicolons, BOM and CRLF', () {
    expect(parseCsv('﻿a,b,c\r\n1,"x, y","say ""hi"""\r\n\r\n2,,3'), [
      ['a', 'b', 'c'],
      ['1', 'x, y', 'say "hi"'],
      ['2', '', '3'],
    ]);
    expect(parseCsv('Date;Qty\n01-02-2026;5'), [
      ['Date', 'Qty'],
      ['01-02-2026', '5'],
    ]);
    expect(parseCsv('a\tb\n"multi\nline"\t2').last, ['multi\nline', '2']);
  });

  test('column detection, header row search and value parsing', () {
    final cols = detectColumns(_tradebookHeader.split(','));
    expect(cols, {
      ImportField.date: 2, ImportField.type: 6, ImportField.symbol: 0, ImportField.isin: 1, ImportField.exchange: 3,
      ImportField.quantity: 8, ImportField.price: 9, ImportField.reference: 10, // trade id, not order id (one order can have several fills)
    });
    expect(findHeaderRow([
      ['Tradebook for client XX1234'],
      ['From 01-04-2025 to 31-03-2026'],
      _tradebookHeader.split(','),
    ]), 2);
    expect(detectColumns(['Scheme Name', 'Units', 'Average Price']), {ImportField.name: 0, ImportField.quantity: 1, ImportField.price: 2, ImportField.avgPrice: 2});

    expect([for (final d in ['2026-03-02', '02-03-2026', '2/3/2026', '02.03.2026', '02-Mar-2026', '2 March 2026', '2026-03-02 09:15:03', '02-03-2026 10:00']) AppTime.isoDate(parseImportDate(d)!)],
        List.filled(8, '2026-03-02'));
    expect([parseImportDate('31-02-2026'), parseImportDate('2026/13/01'), parseImportDate('yesterday'), parseImportDate('')], [null, null, null, null]);
    expect([parseImportMoney('1,23,456.50'), parseImportMoney('₹ 99'), parseImportMoney('Rs. 10.5'), parseImportMoney('12.345'), parseImportMoney('abc'), parseImportMoney('')], [12345650, 9900, 1050, null, null, null]);
    expect([for (final t in ['B', 'buy', 'Purchase', 'SIP', 'Systematic Investment', 'S', 'SELL', 'Redemption', 'Dividend Payout', 'IDCW', 'bonus', '']) parseImportType(t)],
        ['buy', 'buy', 'buy', 'buy', 'buy', 'sell', 'sell', 'sell', 'dividend', 'dividend', null, null]);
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
      final bank = await store.save(EntityType.financialAccount, {'name': 'Bank', 'accountType': 'bank', 'openingBalanceMinor': 1000000, 'openingDate': '2025-01-01'});
      final acc = await store.save(EntityType.investmentAccount, {'name': 'Demat', 'kind': 'demat', 'cashAccountId': bank['id']});
      final apple = await store.save(EntityType.instrument, {'name': 'Example Co', 'assetClass': 'equity', 'exchange': 'nse', 'symbol': 'EXCO', 'isin': 'US0378331005'});
      await store.save(EntityType.investmentTransaction, {
        'investmentAccountId': acc['id'], 'instrumentId': apple['id'], 'txType': 'buy', 'tradeDate': '2025-06-02', 'quantityE4': 100000, 'amountMinor': 100000, 'externalRef': 'T-OLD',
      });
      return (bank, acc, apple);
    }

    List<List<String>> file() => parseCsv('''
$_tradebookHeader
EXCO,US0378331005,2026-01-10,NSE,EQ,EQ,buy,false,5,120.00,T-1,O-1,2026-01-10T09:20:00
EXCO,US0378331005,2026-01-10,NSE,EQ,EQ,buy,false,5,120.00,T-1,O-1,2026-01-10T09:20:00
EXCO,US0378331005,2025-06-02,NSE,EQ,EQ,buy,false,10,10.00,T-OLD,O-0,2025-06-02T09:20:00
NEWCO,,2026-02-01,BSE,EQ,EQ,buy,false,3,250.50,T-2,O-2,2026-02-01T10:00:00
NEWCO,,2026-02-10,BSE,EQ,EQ,sell,false,5,260.00,T-3,O-3,2026-02-10T10:00:00
NEWCO,,2026-01-20,BSE,EQ,EQ,buy,false,2,240.00,T-4,O-4,2026-01-20T10:00:00
EXCO,US0378331005,31-02-2026,NSE,EQ,EQ,buy,false,1,1.00,T-5,O-5,
EXCO,US0378331006,2026-01-12,NSE,EQ,EQ,buy,false,1,1.00,T-6,O-6,
EXCO,US0378331005,2026-01-13,NSE,EQ,EQ,hold,false,1,1.00,T-7,O-7,
EXCO,US0378331005,2026-01-14,NSE,EQ,EQ,sell,false,99,1.00,T-8,O-8,
''');

    test('plans an import: matches, new instruments, duplicates, oversells and unreadable rows are reported', () async {
      final (_, acc, apple) = await seed();
      final table = file();
      final plan = planTradeImport(table, 0, detectColumns(table[0]), await snapshot(), acc['id'] as String);
      String st(int line) {
        final r = plan.rows.singleWhere((r) => r.line == line);
        return '${r.status.name}${r.message == null ? '' : ': ${r.message}'}';
      }

      expect(st(2), 'ready');
      expect(st(3), startsWith('duplicate')); // same trade id twice in the file
      expect(st(4), startsWith('duplicate: Reference T-OLD was already recorded'));
      expect(st(5), 'ready');
      expect(st(6), 'ready'); // 5 sold on 10-Feb after 2 + 3 bought on 20-Jan / 1-Feb (rows are replayed by date, not file order)
      expect(st(7), 'ready');
      expect(st(8), contains('Unreadable date'));
      expect(st(9), contains('Invalid ISIN'));
      expect(st(10), contains('Unknown transaction type'));
      expect(st(11), contains('Sells more units than are held'));
      final first = plan.rows.first.tx!;
      expect((first['instrumentId'], first['quantityE4'], first['priceE4'], first['amountMinor'], first['externalRef'], first['source']), (apple['id'], 50000, 1200000, 60000, 'T-1', 'csvImport'));
      expect(plan.newInstruments.keys, ['bse:NEWCO']);
      expect(plan.newInstruments['bse:NEWCO']!['exchange'], 'bse');
      expect(plan.toImport.length, 4);
    });

    test('applies an import once, creates instruments, mirrors cash only when asked; re-importing finds only duplicates', () async {
      final (bank, acc, _) = await seed();
      final table = file();
      final cols = detectColumns(table[0]);
      final r = await applyImport(store, planTradeImport(table, 0, cols, await snapshot(), acc['id'] as String));
      expect((r.saved, r.instruments), (4, 1));
      final s = await snapshot();
      expect(s[EntityType.instrument].where((i) => i['symbol'] == 'NEWCO').length, 1);
      expect(s[EntityType.transaction].where((t) => t['sourceType'] == 'InvestmentTransaction'), isEmpty);
      final v = PortfolioView.of(s, AppTime.today());
      expect(v.open.map((h) => (v.name(h.instrumentId), h.position.quantityE4)).toSet(), {('Example Co', 150000)}); // NEWCO fully sold
      expect(v.result.holdings.every((h) => h.position.issues.isEmpty), isTrue);

      final again = planTradeImport(table, 0, cols, await snapshot(), acc['id'] as String);
      expect(again.toImport, isEmpty);
      expect(again.count(ImportRowStatus.duplicate), 6);

      // Trades without references: an identical recorded trade is a possible duplicate the user must opt into.
      final noRef = parseCsv('Date,Symbol,Type,Qty,Amount\n2026-01-10,EXCO,Buy,5,600\n2026-03-01,EXCO,Buy,1,130');
      final p3 = planTradeImport(noRef, 0, detectColumns(noRef[0]), await snapshot(), acc['id'] as String);
      expect(p3.rows.map((r) => r.status), [ImportRowStatus.possibleDuplicate, ImportRowStatus.ready]);
      final r3 = await applyImport(store, p3, cashAccountId: bank['id'] as String);
      expect(r3.saved, 1);
      final mirrors = (await store.all(EntityType.transaction)).where((t) => t['sourceType'] == 'InvestmentTransaction').toList();
      expect(mirrors.single['amountMinor'], -13000);
      expect(FinanceCalc.balance(bank, await store.all(EntityType.transaction)), 1000000 - 13000);
    });

    test('amount and price rules match the server: mismatch, missing values, dividends, negative quantities', () async {
      final (_, acc, _) = await seed();
      final t = parseCsv('Date,ISIN,Type,Quantity,Price,Amount,Charges\n'
          '2026-01-05,US0378331005,Buy,2,100,500,0\n'
          '2026-01-06,US0378331005,Buy,2,,,\n'
          '2026-01-07,US0378331005,Dividend,,,45.50,4.55\n'
          '2026-01-08,US0378331005,,-1,110,110,1\n'
          '2026-01-09,US0378331005,Buy,1.23456,10,,\n');
      final plan = planTradeImport(t, 0, detectColumns(t[0]), await snapshot(), acc['id'] as String);
      expect(plan.rows[0].message, contains('does not match the amount'));
      expect(plan.rows[1].message, 'No amount and no price to calculate it');
      expect((plan.rows[2].status, plan.rows[2].tx!['txType'], plan.rows[2].tx!['amountMinor'], plan.rows[2].tx!['chargesMinor']), (ImportRowStatus.ready, 'dividend', 4550, 455));
      expect(plan.rows[3].message, contains('Unknown transaction type')); // a type column exists but this row's type is blank
      expect(plan.rows[4].message, 'Quantity has more than 4 decimals');

      final signed = parseCsv('Date,ISIN,Quantity,Amount\n2026-01-08,US0378331005,-1,110');
      expect(planTradeImport(signed, 0, detectColumns(signed[0]), await snapshot(), acc['id'] as String).rows.single.tx!['txType'], 'sell');
    });

    testWidgets('import screen: paste a file, see detected columns and a preview, import', (tester) async {
      final (_, acc, _) = (await tester.runAsync(seed))!;
      Future<void> settle() async {
        for (var i = 0; i < 3; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
          await tester.pump(const Duration(milliseconds: 500));
        }
      }

      await tester.pumpWidget(ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
        child: MaterialApp(theme: AppTheme.light(), home: const InvestImportScreen()),
      ));
      await settle();
      expect(find.text('Import trades'), findsOneWidget);
      await tester.tap(find.text('Paste CSV'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Date,Symbol,Type,Qty,Price\n2026-03-02,EXCO,Buy,1,130\n2026-03-03,EXCO,Hold,1,130');
      await tester.tap(find.text('Use'));
      await settle();
      expect(find.text('Pasted text · 2 data row(s)'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('1 ready'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('1 not readable'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Import 1 transaction(s)'), 300, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('Import 1 transaction(s)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Import').last);
      await settle();
      final saved = (await tester.runAsync(() => store.all(EntityType.investmentTransaction)))!.where((t) => t['source'] == 'csvImport').toList();
      expect((saved.length, saved.single['investmentAccountId'], saved.single['amountMinor']), (1, acc['id'], 13000));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
    });

    test('holdings reconciliation reports matches, differences and gaps', () async {
      final (_, acc, apple) = await seed();
      final other = await store.save(EntityType.instrument, {'name': 'Fund A', 'assetClass': 'mutualFund', 'exchange': 'none', 'schemeCode': '135762'});
      await store.save(EntityType.investmentTransaction, {'investmentAccountId': acc['id'], 'instrumentId': other['id'], 'txType': 'buy', 'tradeDate': '2025-07-01', 'quantityE4': 123450, 'amountMinor': 300000});
      final statement = parseCsv('Instrument,ISIN,Qty.,Avg. cost\nExample Co,US0378331005,10,9.00\nUnknown Ltd,,4,50\n');
      final lines = reconcileHoldings(statement, 0, detectColumns(statement[0]), await snapshot(), acc['id'] as String);
      expect([for (final l in lines) (l.name, l.status, l.statementQtyE4, l.recordedQtyE4)], [
        ('Fund A', ReconStatus.notInStatement, null, 123450),
        ('Unknown Ltd', ReconStatus.notInCore360, 40000, 0),
        ('Example Co', ReconStatus.match, 100000, 100000),
      ]);
      expect(lines.last.averageDiffers, isTrue); // ₹9.00 on the statement vs ₹10.00 recorded
      expect(lines.last.instrumentId, apple['id']);
    });
  });

  test('Excel sheets become text cells with ISO dates and at most 4 decimals', () {
    final book = Excel.createExcel();
    final sheet = book['Sheet1'];
    sheet.appendRow([TextCellValue('Date'), TextCellValue('Scheme Name'), TextCellValue('Units'), TextCellValue('Amount')]);
    sheet.appendRow([DateCellValue(year: 2026, month: 3, day: 2), TextCellValue('Fund A'), DoubleCellValue(12.3456789), IntCellValue(5000)]);
    final table = tableFromExcel(book.encode()!);
    expect(table, [
      ['Date', 'Scheme Name', 'Units', 'Amount'],
      ['2026-03-02', 'Fund A', '12.3457', '5000'],
    ]);
  });
}
