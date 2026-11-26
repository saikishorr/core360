import 'package:excel/excel.dart';

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'invest.dart';
import 'snapshot.dart';

/// Invest360 CSV import (broker tradebooks, exported statements) and holdings reconciliation. Runs on the device; every imported
/// record still goes through `LocalStore.save` and the server's validators on sync. Nothing is guessed silently: rows that cannot
/// be read are reported with the reason and never imported.

enum ImportField { date, type, symbol, isin, name, exchange, schemeCode, quantity, price, amount, charges, reference, avgPrice }

const importFieldLabels = {
  ImportField.date: 'Date',
  ImportField.type: 'Buy / sell',
  ImportField.symbol: 'Symbol',
  ImportField.isin: 'ISIN',
  ImportField.name: 'Name',
  ImportField.exchange: 'Exchange',
  ImportField.schemeCode: 'AMFI scheme code',
  ImportField.quantity: 'Quantity',
  ImportField.price: 'Price / NAV',
  ImportField.amount: 'Amount',
  ImportField.charges: 'Charges',
  ImportField.reference: 'Trade / order reference',
  ImportField.avgPrice: 'Average price',
};

/// Normalised header names (lower case, letters and digits only) that commonly appear in broker and registrar exports.
/// The first alias that matches wins, so more specific names come first (a trade id identifies a fill; an order id may repeat).
const _aliases = <ImportField, List<String>>{
  ImportField.date: ['tradedate', 'transactiondate', 'date', 'executiondate', 'executiondateandtime', 'orderexecutiontime', 'navdate', 'txndate'],
  ImportField.type: ['tradetype', 'transactiontype', 'type', 'buysell', 'side', 'action', 'txntype', 'ordertype'],
  ImportField.symbol: ['symbol', 'tradingsymbol', 'scripcode', 'ticker', 'nsesymbol', 'scrip', 'stocksymbol'],
  ImportField.isin: ['isin', 'isincode'],
  ImportField.name: ['name', 'stockname', 'companyname', 'schemename', 'scheme', 'security', 'instrument', 'fundname'],
  ImportField.exchange: ['exchange', 'exch'],
  ImportField.schemeCode: ['schemecode', 'amficode', 'amfischemecode'],
  ImportField.quantity: ['quantity', 'qty', 'units', 'shares', 'noofshares', 'quantityavailable'],
  ImportField.price: ['price', 'tradeprice', 'rate', 'nav', 'averageprice', 'avgprice', 'purchaseprice'],
  ImportField.amount: ['amount', 'value', 'tradevalue', 'netamount', 'grossamount', 'totalamount', 'investedamount', 'investedvalue'],
  ImportField.charges: ['charges', 'brokerage', 'totalcharges', 'fees', 'stampduty'],
  ImportField.reference: ['tradeid', 'tradeno', 'referenceno', 'reference', 'orderid', 'exchangeorderid', 'contractnoteno', 'transactionid', 'folioreference'],
  ImportField.avgPrice: ['averageprice', 'avgprice', 'avgcost', 'averagecost', 'buyaverage', 'avgbuyprice', 'averagebuyprice'],
};

String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

/// RFC 4180 CSV (quotes, escaped quotes, newlines in quotes). The delimiter (comma, semicolon or tab) is taken from the first line.
List<List<String>> parseCsv(String text) {
  var t = text.startsWith('﻿') ? text.substring(1) : text;
  t = t.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final firstLine = t.split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
  final counts = {',': ','.allMatches(firstLine).length, ';': ';'.allMatches(firstLine).length, '\t': '\t'.allMatches(firstLine).length};
  final delim = (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  for (var i = 0; i < t.length; i++) {
    final c = t[i];
    if (quoted) {
      if (c == '"') {
        if (i + 1 < t.length && t[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(c);
      }
    } else if (c == '"' && cell.isEmpty) {
      quoted = true;
    } else if (c == delim) {
      row.add(cell.toString().trim());
      cell.clear();
    } else if (c == '\n') {
      row.add(cell.toString().trim());
      cell.clear();
      if (row.any((x) => x.isNotEmpty)) rows.add(row);
      row = <String>[];
    } else {
      cell.write(c);
    }
  }
  row.add(cell.toString().trim());
  if (row.any((x) => x.isNotEmpty)) rows.add(row);
  return rows;
}

String _num(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(4).replaceFirst(RegExp(r'0+$'), '');

String _two(int v) => v.toString().padLeft(2, '0');

/// First non-empty sheet of an .xlsx file as text cells. Dates become yyyy-MM-dd; numbers are written with at most 4 decimals
/// (the precision Core360 stores for units and prices).
List<List<String>> tableFromExcel(List<int> bytes) {
  final book = Excel.decodeBytes(bytes);
  for (final sheet in book.tables.values) {
    final rows = <List<String>>[
      for (final r in sheet.rows)
        [
          for (final c in r)
            switch (c?.value) {
              null => '',
              TextCellValue(:final value) => value.toString().trim(),
              IntCellValue(:final value) => '$value',
              DoubleCellValue(:final value) => _num(value),
              DateCellValue(:final year, :final month, :final day) => '$year-${_two(month)}-${_two(day)}',
              DateTimeCellValue(:final year, :final month, :final day) => '$year-${_two(month)}-${_two(day)}',
              BoolCellValue(:final value) => '$value',
              final other => other.toString(),
            },
        ],
    ].where((r) => r.any((x) => x.isNotEmpty)).toList();
    if (rows.isNotEmpty) return rows;
  }
  return const [];
}

/// Index of the header row: the first row (within the first 15) that names at least two known fields – exports often start with a title block.
int findHeaderRow(List<List<String>> table) {
  for (var i = 0; i < table.length && i < 15; i++) {
    if (detectColumns(table[i]).length >= 2) return i;
  }
  return 0;
}

Map<ImportField, int> detectColumns(List<String> header) {
  final normalised = [for (final h in header) _norm(h)];
  final result = <ImportField, int>{};
  final used = <int>{};
  for (final field in ImportField.values) {
    for (final alias in _aliases[field]!) {
      final i = normalised.indexWhere((h) => h == alias);
      if (i >= 0 && !used.contains(i)) {
        result[field] = i;
        if (field != ImportField.price && field != ImportField.avgPrice) used.add(i); // the same "Average price" column may serve both
        break;
      }
    }
  }
  return result;
}

const _months = {'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, 'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12};

/// yyyy-MM-dd, dd-MM-yyyy, dd/MM/yyyy, dd.MM.yyyy, dd-MMM-yyyy, dd MMM yyyy – optionally followed by a time. Day-first for
/// numeric dates (Indian exports). Returns null for anything else or an impossible date.
DateTime? parseImportDate(String raw) {
  final s = raw.trim().split(RegExp(r'[ T](?=\d{1,2}:)')).first.trim();
  RegExpMatch? m;
  int? y, mo, d;
  if ((m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(s)) != null) {
    (y, mo, d) = (int.parse(m!.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
  } else if ((m = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})$').firstMatch(s)) != null) {
    (y, mo, d) = (int.parse(m!.group(3)!), int.parse(m.group(2)!), int.parse(m.group(1)!));
  } else if ((m = RegExp(r'^(\d{1,2})[- ]([A-Za-z]{3})[A-Za-z]*[- ,]+(\d{4})$').firstMatch(s)) != null) {
    (y, mo, d) = (int.parse(m!.group(3)!), _months[m.group(2)!.toLowerCase()], int.parse(m.group(1)!));
  }
  if (y == null || mo == null || d == null) return null;
  final date = DateTime(y, mo, d);
  return date.year == y && date.month == mo && date.day == d ? date : null;
}

/// "1,23,456.50", "₹ 1234.5", "Rs. 99" → paise. Null when not a plain non-negative number with at most 2 decimals.
int? parseImportMoney(String raw) {
  final s = raw.replaceAll(RegExp(r'(₹|Rs\.?|INR|,|\s)', caseSensitive: false), '');
  if (s.isEmpty) return null;
  return InvestMath.parseScaled(s, decimals: 2);
}

/// buy / sell / dividend from common spellings; null when unknown.
String? parseImportType(String raw) {
  final s = _norm(raw);
  if (s.isEmpty) return null;
  if (const {'b', 'buy', 'bought', 'purchase', 'sip', 'sippurchase', 'systematicinvestment', 'switchin', 'additionalpurchase', 'newpurchase'}.contains(s) || s.startsWith('purchase') || s.startsWith('buy')) return 'buy';
  if (const {'s', 'sell', 'sold', 'redemption', 'redeem', 'switchout'}.contains(s) || s.startsWith('redemption') || s.startsWith('sell')) return 'sell';
  if (s.contains('dividend') || s.contains('idcw')) return 'dividend';
  return null;
}

enum ImportRowStatus { ready, duplicate, possibleDuplicate, error }

final class ImportRow {
  ImportRow(this.line, this.cells);

  final int line;
  final List<String> cells;
  Json? tx;
  String? instrumentKey;
  String label = '';
  ImportRowStatus status = ImportRowStatus.ready;
  String? message;

  /// The user may include a possible duplicate explicitly (e.g. two genuine identical fills without references).
  bool include = true;
}

final class ImportPlan {
  ImportPlan(this.accountId, this.rows, this.newInstruments);

  final String accountId;
  final List<ImportRow> rows;

  /// Instruments that do not exist yet, keyed like [ImportRow.instrumentKey]; created on apply.
  final Map<String, Json> newInstruments;

  int count(ImportRowStatus s) => rows.where((r) => r.status == s).length;

  List<ImportRow> get toImport => rows.where((r) => r.include && (r.status == ImportRowStatus.ready || r.status == ImportRowStatus.possibleDuplicate)).toList();
}

String _cell(List<String> cells, Map<ImportField, int> cols, ImportField f) {
  final i = cols[f];
  return i == null || i >= cells.length ? '' : cells[i].trim();
}

/// Finds the instrument a row refers to: ISIN, then exchange + symbol (any exchange if none given), then AMFI code, then exact name.
Json? matchInstrument(Iterable<Json> instruments, {String? isin, String? symbol, String? exchange, String? schemeCode, String? name}) {
  final list = instruments.where((i) => i['isDeleted'] != true).toList();
  if (isin != null && isin.isNotEmpty) {
    final hit = list.where((i) => i.strOrNull('isin') == isin).firstOrNull;
    if (hit != null) return hit;
  }
  if (symbol != null && symbol.isNotEmpty) {
    final hits = list.where((i) => i.strOrNull('symbol') == symbol && (exchange == null || i['exchange'] == exchange)).toList();
    if (hits.length == 1 || (hits.isNotEmpty && exchange != null)) return hits.first;
    if (hits.isNotEmpty) return hits.where((i) => i['exchange'] == 'nse').firstOrNull ?? hits.first;
  }
  if (schemeCode != null && schemeCode.isNotEmpty) {
    final hit = list.where((i) => i.strOrNull('schemeCode') == schemeCode).firstOrNull;
    if (hit != null) return hit;
  }
  if (name != null && name.isNotEmpty) {
    final hits = list.where((i) => i.str('name').toLowerCase() == name.toLowerCase()).toList();
    if (hits.length == 1) return hits.first;
  }
  return null;
}

({String? isin, String? symbol, String? exchange, String? schemeCode, String? name}) _identity(List<String> cells, Map<ImportField, int> cols) {
  final isinRaw = _cell(cells, cols, ImportField.isin).toUpperCase();
  final ex = _norm(_cell(cells, cols, ImportField.exchange));
  final symbol = _cell(cells, cols, ImportField.symbol).toUpperCase();
  final code = _cell(cells, cols, ImportField.schemeCode);
  final name = _cell(cells, cols, ImportField.name);
  return (
    isin: InvestMath.isValidIsin(isinRaw) ? isinRaw : null,
    symbol: symbol.isEmpty ? null : symbol,
    exchange: ex.startsWith('nse') ? 'nse' : ex.startsWith('bse') ? 'bse' : null,
    schemeCode: RegExp(r'^\d{1,10}$').hasMatch(code) ? code : null,
    name: name.isEmpty ? null : name,
  );
}

String _key(({String? isin, String? symbol, String? exchange, String? schemeCode, String? name}) id) =>
    id.isin ?? (id.symbol != null ? '${id.exchange ?? 'nse'}:${id.symbol}' : id.schemeCode != null ? 'amfi:${id.schemeCode}' : 'name:${(id.name ?? '').toLowerCase()}');

Json _draftInstrument(({String? isin, String? symbol, String? exchange, String? schemeCode, String? name}) id) {
  final fund = id.schemeCode != null || (id.symbol == null && (id.isin?.startsWith('INF') ?? false));
  return {
    'name': id.name ?? id.symbol ?? id.isin ?? 'Imported instrument',
    'assetClass': fund ? 'mutualFund' : 'equity',
    'exchange': fund ? 'none' : (id.exchange ?? 'nse'),
    'symbol': fund ? null : id.symbol,
    'isin': id.isin,
    'schemeCode': fund ? id.schemeCode : null,
    'marketCap': 'unknown',
  };
}

bool _sameTrade(Json a, Json b) =>
    a['instrumentId'] == b['instrumentId'] && a['txType'] == b['txType'] && a['tradeDate'] == b['tradeDate'] && a.integer('quantityE4') == b.integer('quantityE4') && a.integer('amountMinor') == b.integer('amountMinor');

/// Reads every data row below the header into a transaction for [accountId] and classifies it. Existing records are never changed here.
ImportPlan planTradeImport(List<List<String>> table, int headerRow, Map<ImportField, int> cols, DataSnapshot s, String accountId) {
  final instruments = s[EntityType.instrument];
  final existing = s[EntityType.investmentTransaction].where((t) => t['investmentAccountId'] == accountId && t['isDeleted'] != true).toList();
  final refs = {for (final t in existing) if (t.strOrNull('externalRef') != null) t.str('externalRef')};
  final newInstruments = <String, Json>{};
  final rows = <ImportRow>[];
  final today = AppTime.today();

  for (var i = headerRow + 1; i < table.length; i++) {
    final cells = table[i];
    final row = ImportRow(i + 1, cells);
    rows.add(row);
    void fail(String m) {
      row.status = ImportRowStatus.error;
      row.message = m;
      row.include = false;
    }

    final id = _identity(cells, cols);
    row.label = [id.name ?? id.symbol ?? id.isin ?? id.schemeCode ?? '?', _cell(cells, cols, ImportField.date)].join(' · ');
    if (id.isin == null && id.symbol == null && id.schemeCode == null && id.name == null) {
      fail('No symbol, ISIN, scheme code or name');
      continue;
    }
    if (_cell(cells, cols, ImportField.isin).isNotEmpty && id.isin == null) {
      fail('Invalid ISIN "${_cell(cells, cols, ImportField.isin)}"');
      continue;
    }
    final date = parseImportDate(_cell(cells, cols, ImportField.date));
    if (date == null) {
      fail('Unreadable date "${_cell(cells, cols, ImportField.date)}"');
      continue;
    }
    if (date.isAfter(today)) {
      fail('Date is in the future');
      continue;
    }
    var qtyText = _cell(cells, cols, ImportField.quantity).replaceAll(',', '');
    final negative = qtyText.startsWith('-');
    if (negative) qtyText = qtyText.substring(1);
    var type = parseImportType(_cell(cells, cols, ImportField.type)) ?? (cols.containsKey(ImportField.type) ? null : (negative ? 'sell' : 'buy'));
    if (type == null) {
      fail('Unknown transaction type "${_cell(cells, cols, ImportField.type)}"');
      continue;
    }
    if (negative && type == 'buy') type = 'sell';
    final qty = type == 'dividend' ? 0 : InvestMath.parseScaled(qtyText);
    if (type != 'dividend' && (qty == null || qty <= 0)) {
      fail(qtyText.contains('.') && qtyText.split('.').last.length > 4 ? 'Quantity has more than 4 decimals' : 'Unreadable quantity "$qtyText"');
      continue;
    }
    final priceText = _cell(cells, cols, ImportField.price).replaceAll(RegExp(r'(₹|Rs\.?|,|\s)', caseSensitive: false), '');
    final price = priceText.isEmpty ? null : InvestMath.parseScaled(priceText);
    if (priceText.isNotEmpty && (price == null || price <= 0)) {
      fail('Unreadable price "$priceText"');
      continue;
    }
    final amountText = _cell(cells, cols, ImportField.amount);
    var amount = amountText.isEmpty ? null : parseImportMoney(amountText.replaceFirst('-', ''));
    if (amountText.isNotEmpty && amount == null) {
      fail('Unreadable amount "$amountText"');
      continue;
    }
    if (amount == null && qty != null && price != null && qty > 0) amount = InvestMath.tradeValueMinor(qty, price);
    if (amount == null || amount <= 0) {
      fail('No amount and no price to calculate it');
      continue;
    }
    if (qty != null && qty > 0 && price != null) {
      final implied = InvestMath.tradeValueMinor(qty, price);
      final tolerance = amount ~/ 200 > 100 ? amount ~/ 200 : 100;
      if ((implied - amount).abs() > tolerance) {
        fail('Quantity × price (${MoneyFmt.format(implied)}) does not match the amount (${MoneyFmt.format(amount)})');
        continue;
      }
    }
    final chargesText = _cell(cells, cols, ImportField.charges);
    final charges = chargesText.isEmpty ? 0 : parseImportMoney(chargesText);
    if (charges == null) {
      fail('Unreadable charges "$chargesText"');
      continue;
    }

    final key = _key(id);
    row.instrumentKey = key;
    final match = matchInstrument(instruments, isin: id.isin, symbol: id.symbol, exchange: id.exchange, schemeCode: id.schemeCode, name: id.name);
    if (match == null) newInstruments.putIfAbsent(key, () => _draftInstrument(id));
    final reference = _cell(cells, cols, ImportField.reference);
    row.tx = {
      'investmentAccountId': accountId,
      'instrumentId': match?.id,
      'txType': type,
      'tradeDate': AppTime.isoDate(date),
      'quantityE4': qty ?? 0,
      'priceE4': type == 'dividend' ? null : price,
      'amountMinor': amount,
      'chargesMinor': charges,
      'externalRef': reference.isEmpty ? null : reference,
      'source': 'csvImport',
    };
    if (reference.isNotEmpty && refs.contains(reference)) {
      row.status = ImportRowStatus.duplicate;
      row.message = 'Reference $reference was already recorded';
      row.include = false;
      continue;
    }
    if (reference.isNotEmpty) refs.add(reference);
    if (reference.isEmpty && match != null && existing.any((t) => _sameTrade(t, row.tx!))) {
      row.status = ImportRowStatus.possibleDuplicate;
      row.message = 'Same date, type, quantity and amount as a recorded trade';
      row.include = false;
    }
  }

  // Replay in date order per instrument: a sale that is not covered by holdings (existing + earlier imported rows) is not imported.
  final byKey = <String, List<ImportRow>>{};
  for (final r in rows.where((r) => r.tx != null && r.include)) {
    (byKey[r.instrumentKey!] ??= []).add(r);
  }
  for (final group in byKey.values) {
    final instrumentId = group.first.tx!['instrumentId'] as String?;
    final accepted = [if (instrumentId != null) ...existing.where((t) => t['instrumentId'] == instrumentId)];
    group.sort((a, b) => a.tx!.str('tradeDate').compareTo(b.tx!.str('tradeDate')));
    var n = 0;
    for (final r in group) {
      final candidate = {...r.tx!, 'id': 'import-${n++}', 'instrumentId': instrumentId ?? r.instrumentKey};
      final base = [for (final t in accepted) {...t, 'instrumentId': instrumentId ?? r.instrumentKey}];
      if (r.tx!['txType'] == 'sell' && InvestMath.oversells(base, candidate)) {
        r.status = ImportRowStatus.error;
        r.message = 'Sells more units than are held on that date (import the earlier purchases first)';
        r.include = false;
      } else {
        accepted.add(candidate);
      }
    }
  }
  return ImportPlan(accountId, rows, newInstruments);
}

/// Creates the missing instruments, then saves the selected rows (oldest first). [cashAccountId] mirrors each trade's cash into FinTrack –
/// leave it null for history whose payments are already in your bank records. Returns how many transactions were saved.
Future<({int saved, int instruments})> applyImport(LocalStore store, ImportPlan plan, {String? cashAccountId}) async {
  final created = <String, String>{};
  final rows = plan.toImport..sort((a, b) => a.tx!.str('tradeDate').compareTo(b.tx!.str('tradeDate')));
  for (final key in {for (final r in rows) if (r.tx!['instrumentId'] == null) r.instrumentKey!}) {
    final draft = plan.newInstruments[key];
    if (draft == null) continue;
    created[key] = (await store.save(EntityType.instrument, {...draft}))['id'] as String;
  }
  var saved = 0;
  for (final r in rows) {
    await store.save(EntityType.investmentTransaction, {
      ...r.tx!,
      'instrumentId': r.tx!['instrumentId'] ?? created[r.instrumentKey],
      'cashAccountId': ?cashAccountId,
    });
    saved++;
  }
  return (saved: saved, instruments: created.length);
}

enum ReconStatus { match, quantityDiffers, notInCore360, notInStatement }

final class ReconLine {
  const ReconLine(this.name, this.status, this.statementQtyE4, this.recordedQtyE4, this.statementAvgE4, this.recordedAvgE4, {this.instrumentId});

  final String name;
  final ReconStatus status;
  final int? statementQtyE4;
  final int? recordedQtyE4;
  final int? statementAvgE4;
  final int? recordedAvgE4;
  final String? instrumentId;

  /// Average prices differing by more than 0.5 % (brokers may average differently, e.g. after corporate actions).
  bool get averageDiffers =>
      statementAvgE4 != null && recordedAvgE4 != null && statementAvgE4! > 0 && (statementAvgE4! - recordedAvgE4!).abs() * 200 > statementAvgE4!;
}

/// Compares a holdings statement (one row per holding: identity + quantity, optional average price) with the holdings Core360
/// derives for [accountId]. Rows without a readable quantity are ignored; zero-quantity statement rows count as "not held".
List<ReconLine> reconcileHoldings(List<List<String>> table, int headerRow, Map<ImportField, int> cols, DataSnapshot s, String accountId) {
  final instruments = s[EntityType.instrument];
  final view = PortfolioView.of(s, AppTime.today());
  final held = {for (final h in view.result.holdings.where((h) => h.accountId == accountId && h.isOpen)) h.instrumentId: h};
  final seen = <String>{};
  final lines = <ReconLine>[];
  for (var i = headerRow + 1; i < table.length; i++) {
    final cells = table[i];
    final id = _identity(cells, cols);
    final qty = InvestMath.parseScaled(_cell(cells, cols, ImportField.quantity).replaceAll(',', ''));
    if (qty == null || (id.isin == null && id.symbol == null && id.schemeCode == null && id.name == null)) continue;
    final avgText = _cell(cells, cols, cols.containsKey(ImportField.avgPrice) ? ImportField.avgPrice : ImportField.price).replaceAll(RegExp(r'(₹|,|\s)'), '');
    final avg = avgText.isEmpty ? null : InvestMath.parseScaled(avgText);
    final name = id.name ?? id.symbol ?? id.isin ?? id.schemeCode!;
    final match = matchInstrument(instruments, isin: id.isin, symbol: id.symbol, exchange: id.exchange, schemeCode: id.schemeCode, name: id.name);
    final h = match == null ? null : held[match.id];
    if (match != null) seen.add(match.id);
    if (h == null) {
      if (qty > 0) lines.add(ReconLine(name, ReconStatus.notInCore360, qty, 0, avg, null, instrumentId: match?.id));
      continue;
    }
    lines.add(ReconLine(view.name(h.instrumentId), h.position.quantityE4 == qty ? ReconStatus.match : ReconStatus.quantityDiffers, qty, h.position.quantityE4, avg, h.position.averageCostE4, instrumentId: h.instrumentId));
  }
  for (final h in held.values.where((h) => !seen.contains(h.instrumentId))) {
    lines.add(ReconLine(view.name(h.instrumentId), ReconStatus.notInStatement, null, h.position.quantityE4, null, h.position.averageCostE4, instrumentId: h.instrumentId));
  }
  lines.sort((a, b) => a.status == b.status ? a.name.compareTo(b.name) : b.status.index.compareTo(a.status.index));
  return lines;
}
