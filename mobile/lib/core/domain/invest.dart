import 'dart:math' as math;

import 'package:uuid/uuid.dart';

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'snapshot.dart';

/// Invest360 maths in scaled integers (quantity and price × 10,000; amounts in paise).
/// Mirrors backend/src/Core360.Domain/Common/InvestServices.cs – keep the vectors in mobile/test/invest_test.dart and
/// backend/tests/Core360.UnitTests/InvestMathTests.cs identical.

int _day(DateTime d) => DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

DateTime _addMonths(DateTime d, int months) => DateTime(d.year, d.month + months, d.day);

String _iso(DateTime d) => AppTime.isoDate(d);

final class InvestLot {
  const InvestLot(this.acquired, this.quantityE4, this.costMinor);

  final DateTime acquired;
  final int quantityE4;
  final int costMinor;

  @override
  bool operator ==(Object other) => other is InvestLot && _day(other.acquired) == _day(acquired) && other.quantityE4 == quantityE4 && other.costMinor == costMinor;

  @override
  int get hashCode => Object.hash(_day(acquired), quantityE4, costMinor);

  @override
  String toString() => 'InvestLot(${_iso(acquired)}, $quantityE4, $costMinor)';
}

final class PositionResult {
  const PositionResult(this.quantityE4, this.costMinor, this.investedMinor, this.proceedsMinor, this.realizedMinor, this.dividendsMinor, this.chargesMinor, this.lots, this.issues);

  final int quantityE4;
  final int costMinor;
  final int investedMinor;
  final int proceedsMinor;
  final int realizedMinor;
  final int dividendsMinor;
  final int chargesMinor;
  final List<InvestLot> lots;
  final List<String> issues;

  /// Average cost per unit × 10,000 rupees; null when nothing is held.
  int? get averageCostE4 => quantityE4 <= 0 ? null : InvestMath.divRound(BigInt.from(costMinor) * BigInt.from(1000000), quantityE4);
}

enum PriceFreshness { current, stale, outdated, unavailable }

enum InstalmentState { recorded, due, notRecorded, upcoming }

final class CashFlow {
  const CashFlow(this.date, this.amountMinor);

  final DateTime date;
  final int amountMinor;
}

final class SipProjection {
  const SipProjection(this.investedMinor, this.valueMinor, this.gainMinor, this.realValueMinor, this.finalInstalmentMinor);

  final int investedMinor;
  final int valueMinor;
  final int gainMinor;
  final int realValueMinor;
  final int finalInstalmentMinor;
}

final class SipInstalment {
  const SipInstalment(this.dueDate, this.state, this.transactionId);

  final DateTime dueDate;
  final InstalmentState state;
  final String? transactionId;
}

/// The FinTrack side of an investment transaction: buys move cash into holdings (negative `investment` movement), sells move it back,
/// dividends are income. Never an expense.
abstract final class InvestCashFlow {
  static (String?, int) of(String txType, int amountMinor, int chargesMinor) => switch (txType) {
        'buy' => ('investment', -(amountMinor + chargesMinor)),
        'sell' => ('investment', amountMinor - chargesMinor),
        'dividend' => ('income', amountMinor - chargesMinor),
        _ => (null, 0),
      };

  static String note(String txType, String instrument) => switch (txType) {
        'buy' => 'Invest360: bought $instrument',
        'sell' => 'Invest360: sold $instrument',
        _ => 'Invest360: dividend from $instrument',
      };
}

abstract final class InvestMath {
  static const unitScale = 10000;

  /// a / b rounded half away from zero (b > 0).
  static int divRound(BigInt a, int b) {
    final bb = BigInt.from(b);
    final r = (a.abs() * BigInt.two + bb) ~/ (BigInt.two * bb);
    return (a.isNegative ? -r : r).toInt();
  }

  static int tradeValueMinor(int quantityE4, int priceE4) => divRound(BigInt.from(quantityE4) * BigInt.from(priceE4), 1000000);

  static int rank(String? type) => switch (type) { 'split' => 0, 'bonus' => 1, 'buy' => 2, 'sell' => 3, _ => 4 };

  static List<Json> ordered(Iterable<Json> txs) => txs.where((t) => t['isDeleted'] != true).toList()
    ..sort((a, b) {
      final d = a.str('tradeDate').compareTo(b.str('tradeDate'));
      if (d != 0) return d;
      final r = rank(a.strOrNull('txType')).compareTo(rank(b.strOrNull('txType')));
      return r != 0 ? r : a.str('id').compareTo(b.str('id'));
    });

  /// FIFO replay of one account's transactions in one instrument (buy charges are cost, sell charges reduce proceeds).
  static PositionResult position(Iterable<Json> transactions) {
    final lots = <(DateTime, int, int)>[];
    var invested = 0, proceeds = 0, realized = 0, dividends = 0, charges = 0;
    final issues = <String>[];
    for (final t in ordered(transactions)) {
      final date = t.date('tradeDate') ?? DateTime(2000);
      final amount = t.integer('amountMinor');
      final fee = t.integer('chargesMinor');
      final ratioNew = t.integer('ratioNew');
      final ratioOld = t.integer('ratioOld');
      switch (t['txType']) {
        case 'buy':
          lots.add((date, t.integer('quantityE4'), amount + fee));
          invested += amount + fee;
          charges += fee;
        case 'sell':
          final net = amount - fee;
          proceeds += net;
          charges += fee;
          var remaining = t.integer('quantityE4');
          var soldCost = 0;
          for (var i = 0; i < lots.length && remaining > 0; i++) {
            final (d, qty, cost) = lots[i];
            if (qty <= 0) continue;
            final take = math.min(qty, remaining);
            final part = take == qty ? cost : divRound(BigInt.from(cost) * BigInt.from(take), qty);
            lots[i] = (d, qty - take, cost - part);
            soldCost += part;
            remaining -= take;
          }
          if (remaining > 0) issues.add('Sell on ${_iso(date)} exceeds the units held by ${formatQuantity(remaining)}.');
          realized += net - soldCost;
          lots.removeWhere((l) => l.$2 <= 0);
        case 'dividend':
          dividends += amount - fee;
        case 'split' when ratioNew > 0 && ratioOld > 0:
          for (var i = 0; i < lots.length; i++) {
            lots[i] = (lots[i].$1, (BigInt.from(lots[i].$2) * BigInt.from(ratioNew) ~/ BigInt.from(ratioOld)).toInt(), lots[i].$3);
          }
        case 'bonus' when ratioNew > 0 && ratioOld > 0:
          final held = lots.fold(0, (a, l) => a + l.$2);
          final bonus = (BigInt.from(held) * BigInt.from(ratioNew) ~/ BigInt.from(ratioOld)).toInt();
          if (bonus > 0) lots.add((date, bonus, 0));
        default:
          issues.add('${_label(t.str('txType'))} on ${_iso(date)} has no valid ratio and was ignored.');
      }
    }
    return PositionResult(lots.fold(0, (a, l) => a + l.$2), lots.fold(0, (a, l) => a + l.$3), invested, proceeds, realized, dividends, charges,
        [for (final l in lots) InvestLot(l.$1, l.$2, l.$3)], issues);
  }

  static String _label(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  /// True when the position, with [candidate] applied (replacing its old version, or removed when deleted), sells more than is held.
  static bool oversells(Iterable<Json> others, Json candidate) {
    final list = others.where((t) => t['id'] != candidate['id']).toList();
    if (candidate['isDeleted'] != true) list.add(candidate);
    return position(list).issues.any((i) => i.contains('exceeds the units held'));
  }

  static PriceFreshness freshness(String? basis, DateTime? priceDate, DateTime today) {
    if (basis == null || priceDate == null) return PriceFreshness.unavailable;
    final age = _day(today) - _day(priceDate);
    if (basis == 'realTime' || basis == 'delayed') {
      return age <= 0 ? PriceFreshness.current : age <= 4 ? PriceFreshness.stale : PriceFreshness.outdated;
    }
    return age <= 4 ? PriceFreshness.current : age <= 10 ? PriceFreshness.stale : PriceFreshness.outdated;
  }

  static int? returnBps(int gainMinor, int baseMinor) => baseMinor <= 0 ? null : divRound(BigInt.from(gainMinor) * BigInt.from(10000), baseMinor);

  static int weightBps(int partMinor, int totalMinor) => totalMinor <= 0 ? 0 : divRound(BigInt.from(partMinor) * BigInt.from(10000), totalMinor);

  /// XIRR (actual days / 365) by bisection on [-0.9999, 100]; null without both an outflow and an inflow or without a root.
  static double? xirr(List<CashFlow> flows) {
    final list = flows.where((f) => f.amountMinor != 0).toList()..sort((a, b) => _day(a.date).compareTo(_day(b.date)));
    if (list.length < 2 || !list.any((f) => f.amountMinor < 0) || !list.any((f) => f.amountMinor > 0)) return null;
    final first = _day(list.first.date);
    double npv(double rate) => list.fold(0.0, (s, f) => s + f.amountMinor / math.pow(1 + rate, (_day(f.date) - first) / 365.0));
    var lo = -0.9999, hi = 100.0;
    var fLo = npv(lo);
    final fHi = npv(hi);
    if (fLo.isNaN || fHi.isNaN || fLo.sign == fHi.sign) return null;
    for (var i = 0; i < 200 && hi - lo > 1e-12; i++) {
      final mid = (lo + hi) / 2;
      final fMid = npv(mid);
      if (fMid == 0) return mid;
      if (fMid.sign == fLo.sign) {
        lo = mid;
        fLo = fMid;
      } else {
        hi = mid;
      }
    }
    return (lo + hi) / 2;
  }

  static double? cagr(int startMinor, int endMinor, DateTime from, DateTime to) {
    final days = _day(to) - _day(from);
    if (startMinor <= 0 || endMinor <= 0 || days <= 0) return null;
    return math.pow(endMinor / startMinor, 365.0 / days).toDouble() - 1;
  }

  /// Instalments at the start of each month, monthly compounding at rate / 12, annual step-up, rounded to the paisa each month.
  static SipProjection projectSip(int monthlyMinor, int months, int annualReturnBps, int stepUpBps, int inflationBps) {
    if (monthlyMinor < 0 || months < 0 || months > 600) throw RangeError('Invalid SIP projection input');
    final i = annualReturnBps / 10000.0 / 12;
    var balance = 0.0;
    var invested = 0, payment = monthlyMinor;
    for (var m = 0; m < months; m++) {
      if (m > 0 && m % 12 == 0) payment = (payment * (1 + stepUpBps / 10000.0)).round();
      balance += payment;
      invested += payment;
      balance = (balance * (1 + i)).roundToDouble();
    }
    final value = balance.toInt();
    final real = (value / math.pow(1 + inflationBps / 10000.0, months / 12.0)).round();
    return SipProjection(invested, value, value - invested, real, months == 0 ? 0 : payment);
  }

  /// Smallest whole-rupee monthly SIP whose projection reaches [targetMinor].
  static int requiredMonthlySip(int targetMinor, int months, int annualReturnBps, int stepUpBps) {
    if (targetMinor <= 0 || months <= 0) return 0;
    var lo = 0, hi = (targetMinor + 99) ~/ 100;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (projectSip(mid * 100, months, annualReturnBps, stepUpBps, 0).valueMinor >= targetMinor) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return lo * 100;
  }

  static Iterable<DateTime> sipDates(String frequency, int dayOfMonth, DateTime start, DateTime? end, DateTime from, DateTime to) sync* {
    final last = end != null && end.isBefore(to) ? end : to;
    if (_day(last) < _day(start)) return;
    if (frequency == 'weekly') {
      final skip = math.max(0, (_day(from) - _day(start) + 6) ~/ 7);
      for (var d = DateTime(start.year, start.month, start.day + skip * 7); _day(d) <= _day(last); d = DateTime(d.year, d.month, d.day + 7)) {
        if (_day(d) >= _day(from)) yield DateTime(d.year, d.month, d.day);
      }
      return;
    }
    final step = frequency == 'quarterly' ? 3 : 1;
    final day = dayOfMonth.clamp(1, 28);
    var first = DateTime(start.year, start.month, day);
    if (_day(first) < _day(start)) first = _addMonths(first, step);
    if (_day(from) > _day(first)) {
      final monthsAhead = (from.year - first.year) * 12 + from.month - first.month;
      final periods = math.max(0, monthsAhead ~/ step - 1);
      first = _addMonths(first, periods * step);
    }
    for (var d = first; _day(d) <= _day(last); d = _addMonths(d, step)) {
      if (_day(d) >= _day(from)) yield d;
    }
  }

  static Iterable<DateTime> planDates(Json plan, DateTime from, DateTime to) {
    final start = plan.date('startDate');
    if (start == null) return const [];
    return sipDates(plan.str('frequency', 'monthly'), plan.integer('dayOfMonth', 1), start, plan.date('endDate'), from, to);
  }

  static DateTime? nextSipDate(Json plan, DateTime today) =>
      (plan['status'] ?? 'active') != 'active' ? null : planDates(plan, today, DateTime(today.year + 1, today.month, today.day)).firstOrNull;

  static int sipAmountOn(Json plan, DateTime due) {
    final start = plan.date('startDate') ?? due;
    final years = math.max(0, ((due.year - start.year) * 12 + due.month - start.month - (due.day < start.day ? 1 : 0)) ~/ 12);
    var amount = plan.integer('amountMinor');
    for (var y = 0; y < years && y < 50; y++) {
      amount = (amount * (1 + plan.integer('stepUpBps') / 10000.0)).round();
    }
    return amount;
  }

  /// A recorded SIP purchase within 3 days before to 7 days after a due date counts for it; older unmatched dates are "not recorded".
  static List<SipInstalment> instalments(Json plan, Iterable<Json> purchases, DateTime from, DateTime to, DateTime today) {
    final pool = purchases.where((t) => t['isDeleted'] != true && t['sipPlanId'] == plan['id'] && t['txType'] == 'buy' && t.date('tradeDate') != null).toList()
      ..sort((a, b) {
        final d = a.str('tradeDate').compareTo(b.str('tradeDate'));
        return d != 0 ? d : a.str('id').compareTo(b.str('id'));
      });
    final result = <SipInstalment>[];
    for (final due in planDates(plan, from, to)) {
      final match = pool.where((t) {
        final d = _day(t.date('tradeDate')!);
        return d >= _day(due) - 3 && d <= _day(due) + 7;
      }).firstOrNull;
      if (match != null) {
        pool.remove(match);
        result.add(SipInstalment(due, InstalmentState.recorded, match.id));
      } else {
        final state = _day(due) > _day(today) ? InstalmentState.upcoming : _day(today) - _day(due) > 7 ? InstalmentState.notRecorded : InstalmentState.due;
        result.add(SipInstalment(due, state, null));
      }
    }
    return result;
  }

  static int monthlyCommitment(Json plan) {
    if ((plan['status'] ?? 'active') != 'active') return 0;
    final a = plan.integer('amountMinor');
    return switch (plan['frequency']) {
      'weekly' => divRound(BigInt.from(a) * BigInt.from(52), 12),
      'quarterly' => divRound(BigInt.from(a), 3),
      _ => a,
    };
  }

  static bool isValidIsin(String? isin) {
    if (isin == null || !RegExp(r'^[A-Z]{2}[A-Z0-9]{9}[0-9]$').hasMatch(isin)) return false;
    final digits = StringBuffer();
    for (final c in isin.codeUnits) {
      digits.write(c >= 65 ? (c - 65 + 10).toString() : String.fromCharCode(c));
    }
    final s = digits.toString();
    var sum = 0;
    for (var i = 0; i < s.length; i++) {
      var d = s.codeUnitAt(s.length - 1 - i) - 48;
      if (i.isOdd) {
        d *= 2;
        if (d > 9) d -= 9;
      }
      sum += d;
    }
    return sum % 10 == 0;
  }

  static String cashTransactionId(String investmentTransactionId) => const Uuid().v5(Namespace.url.value, 'core360:invest-cash-tx:$investmentTransactionId');

  static String pricePointId(String instrumentId, DateTime date, String source) => const Uuid().v5(Namespace.url.value, 'core360:price:$instrumentId:${_iso(date)}:$source');

  static String formatQuantity(int quantityE4) {
    final whole = quantityE4.abs() ~/ unitScale;
    final frac = (quantityE4.abs() % unitScale).toString().padLeft(4, '0').replaceFirst(RegExp(r'0+$'), '');
    return '${quantityE4 < 0 ? '-' : ''}$whole${frac.isEmpty ? '' : '.$frac'}';
  }

  /// Parses "12.5" / "12,5" into a value × 10^[decimals]; null when invalid or more precise than [decimals].
  static int? parseScaled(String? input, {int decimals = 4}) {
    final s = (input ?? '').trim().replaceAll(',', '.').replaceAll('₹', '').replaceAll(' ', '');
    final m = RegExp(r'^(\d{1,15})(?:\.(\d+))?$').firstMatch(s);
    if (m == null) return null;
    final frac = m.group(2) ?? '';
    if (frac.length > decimals) return null;
    final padded = frac.padRight(decimals, '0');
    return int.parse(m.group(1)!) * math.pow(10, decimals).toInt() + (padded.isEmpty ? 0 : int.parse(padded));
  }

  /// Price per unit × 10,000 → "1,234.50" style text (2–4 decimals).
  static String formatPrice(int priceE4) {
    final rupees = priceE4 ~/ unitScale;
    final frac = (priceE4 % unitScale).toString().padLeft(4, '0');
    final trimmed = frac.endsWith('00') ? frac.substring(0, 2) : frac.replaceFirst(RegExp(r'0+$'), '');
    return '₹$rupees.$trimmed';
  }

  /// "12.34 %" from basis points.
  static String formatBps(int? bps, {bool signed = false}) {
    if (bps == null) return '—';
    final sign = bps < 0 ? '-' : (signed && bps > 0 ? '+' : '');
    final a = bps.abs();
    return '$sign${a ~/ 100}.${(a % 100).toString().padLeft(2, '0')} %';
  }
}

/// One holding (account × instrument) with its valuation. Unpriced holdings are valued at cost and flagged.
final class HoldingView {
  const HoldingView(this.accountId, this.instrumentId, this.position, this.price, this.previousPrice, this.freshness, this.valueMinor, this.unrealizedMinor, this.changeMinor, this.transactions);

  final String accountId;
  final String instrumentId;
  final PositionResult position;
  final Json? price;
  final Json? previousPrice;
  final PriceFreshness freshness;
  final int valueMinor;
  final int? unrealizedMinor;
  final int? changeMinor;
  final List<Json> transactions;

  bool get isOpen => position.quantityE4 > 0;

  bool get isPriced => price != null;
}

final class PortfolioTotals {
  const PortfolioTotals({
    required this.costMinor,
    required this.valueMinor,
    required this.unrealizedMinor,
    required this.realizedMinor,
    required this.dividendsMinor,
    required this.chargesMinor,
    required this.investedMinor,
    required this.changeMinor,
    required this.openHoldings,
    required this.unpricedHoldings,
    required this.staleHoldings,
    required this.xirr,
    required this.xirrNote,
  });

  final int costMinor, valueMinor, unrealizedMinor, realizedMinor, dividendsMinor, chargesMinor, investedMinor, changeMinor;
  final int openHoldings, unpricedHoldings, staleHoldings;
  final double? xirr;
  final String? xirrNote;
}

final class PortfolioResult {
  const PortfolioResult(this.holdings, this.totals);

  final List<HoldingView> holdings;
  final PortfolioTotals totals;
}

abstract final class PortfolioMath {
  /// Latest price per instrument (newest market date, then newest retrieval, then id) and the latest earlier-dated one.
  static Map<String, (Json, Json?)> latestPrices(Iterable<Json> prices) {
    final groups = <String, List<Json>>{};
    for (final p in prices) {
      if (p['isDeleted'] == true || p.integer('priceE4') <= 0 || p['instrumentId'] == null) continue;
      (groups[p['instrumentId'] as String] ??= []).add(p);
    }
    return groups.map((k, list) {
      list.sort((a, b) {
        final d = b.str('priceDate').compareTo(a.str('priceDate'));
        if (d != 0) return d;
        final r = (b.utc('retrievedAtUtc')?.millisecondsSinceEpoch ?? 0).compareTo(a.utc('retrievedAtUtc')?.millisecondsSinceEpoch ?? 0);
        return r != 0 ? r : a.str('id').compareTo(b.str('id'));
      });
      final latest = list.first;
      return MapEntry(k, (latest, list.where((p) => p.str('priceDate').compareTo(latest.str('priceDate')) < 0).firstOrNull));
    });
  }

  static PortfolioResult build(Iterable<Json> transactions, Iterable<Json> prices, DateTime today) {
    final txs = transactions.where((t) => t['isDeleted'] != true).toList();
    final latest = latestPrices(prices);
    final groups = <(String, String), List<Json>>{};
    for (final t in txs) {
      (groups[(t.str('investmentAccountId'), t.str('instrumentId'))] ??= []).add(t);
    }
    final keys = groups.keys.toList()..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    final holdings = <HoldingView>[];
    for (final key in keys) {
      final pos = InvestMath.position(groups[key]!);
      final p = latest[key.$2];
      final price = p?.$1;
      int value;
      int? unrealized, change;
      if (pos.quantityE4 > 0 && price != null) {
        value = InvestMath.tradeValueMinor(pos.quantityE4, price.integer('priceE4'));
        unrealized = value - pos.costMinor;
        if (p!.$2 != null) change = value - InvestMath.tradeValueMinor(pos.quantityE4, p.$2!.integer('priceE4'));
      } else {
        value = pos.quantityE4 > 0 ? pos.costMinor : 0;
      }
      holdings.add(HoldingView(key.$1, key.$2, pos, price, p?.$2, InvestMath.freshness(price?.strOrNull('basis'), price?.date('priceDate'), today), value, unrealized, change, groups[key]!));
    }

    final open = holdings.where((h) => h.isOpen).toList();
    final unpriced = open.where((h) => !h.isPriced).length;
    final flows = <CashFlow>[];
    for (final t in txs) {
      final d = t.date('tradeDate');
      if (d == null) continue;
      switch (t['txType']) {
        case 'buy':
          flows.add(CashFlow(d, -(t.integer('amountMinor') + t.integer('chargesMinor'))));
        case 'sell' || 'dividend':
          flows.add(CashFlow(d, t.integer('amountMinor') - t.integer('chargesMinor')));
      }
    }
    double? xirr;
    String? note;
    if (unpriced > 0) {
      note = '$unpriced open holding(s) have no price, so the portfolio return cannot be calculated.';
    } else if (flows.isEmpty) {
      note = 'No purchases recorded yet.';
    } else {
      final value = open.fold(0, (a, h) => a + h.valueMinor);
      if (value > 0) flows.add(CashFlow(today, value));
      xirr = InvestMath.xirr(flows);
      if (xirr == null) {
        note = 'Not enough cash flows (or no solution) for an annualised return.';
      } else if (flows.map((f) => _day(f.date)).reduce(math.min) > _day(today) - 365) {
        note = 'Held for less than a year – the annualised figure is extrapolated and volatile.';
      }
    }
    int sum(Iterable<HoldingView> hs, int Function(HoldingView) f) => hs.fold(0, (a, h) => a + f(h));
    return PortfolioResult(
      holdings,
      PortfolioTotals(
        costMinor: sum(open, (h) => h.position.costMinor),
        valueMinor: sum(open, (h) => h.valueMinor),
        unrealizedMinor: sum(open, (h) => h.unrealizedMinor ?? 0),
        realizedMinor: sum(holdings, (h) => h.position.realizedMinor),
        dividendsMinor: sum(holdings, (h) => h.position.dividendsMinor),
        chargesMinor: sum(holdings, (h) => h.position.chargesMinor),
        investedMinor: sum(holdings, (h) => h.position.investedMinor),
        changeMinor: sum(open, (h) => h.changeMinor ?? 0),
        openHoldings: open.length,
        unpricedHoldings: unpriced,
        staleHoldings: open.where((h) => h.isPriced && h.freshness != PriceFreshness.current).length,
        xirr: xirr,
        xirrNote: note,
      ),
    );
  }

  static List<(String, int, int)> allocation(Iterable<(String, int)> parts) {
    final grouped = <String, int>{};
    for (final (k, v) in parts) {
      grouped.update(k, (x) => x + v, ifAbsent: () => v);
    }
    final list = grouped.entries.where((e) => e.value > 0).toList();
    final total = list.fold(0, (a, e) => a + e.value);
    list.sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key));
    return [for (final e in list) (e.key, e.value, InvestMath.weightBps(e.value, total))];
  }
}

/// Everything the Invest360 screens show, computed from local records (same rules as `GET /invest/portfolio`).
final class PortfolioView {
  PortfolioView._(this.result, this.today, this.instruments, this.accounts, this.profile, this.sips);

  factory PortfolioView.of(DataSnapshot s, DateTime today) {
    final result = PortfolioMath.build(s[EntityType.investmentTransaction], s[EntityType.pricePoint], today);
    return PortfolioView._(result, today, s.index(EntityType.instrument), s.index(EntityType.investmentAccount), s[EntityType.investmentProfile].firstOrNull ?? const {}, s[EntityType.sipPlan]);
  }

  final PortfolioResult result;
  final DateTime today;
  final Map<String, Json> instruments;
  final Map<String, Json> accounts;
  final Json profile;
  final List<Json> sips;

  PortfolioTotals get totals => result.totals;

  List<HoldingView> get open => result.holdings.where((h) => h.isOpen).toList()..sort((a, b) => b.valueMinor.compareTo(a.valueMinor));

  String name(String instrumentId) => instruments[instrumentId]?.str('name', 'Instrument') ?? 'Instrument';

  int weightBps(HoldingView h) => h.isOpen ? InvestMath.weightBps(h.valueMinor, totals.valueMinor) : 0;

  int? unrealizedBps() {
    final cost = open.where((h) => h.unrealizedMinor != null).fold(0, (a, h) => a + h.position.costMinor);
    return InvestMath.returnBps(totals.unrealizedMinor, cost);
  }

  List<(String, int, int)> by(String Function(Json instrument) key) => PortfolioMath.allocation([for (final h in open) (key(instruments[h.instrumentId] ?? const {}), h.valueMinor)]);

  List<(String, int, int)> get byAssetClass => by((i) => i.str('assetClass', 'other'));

  List<(String, int, int)> get bySector => by((i) {
        final sector = i.strOrNull('sector');
        if (sector != null) return sector;
        return i['assetClass'] == 'mutualFund' ? 'Mutual funds (see fund factsheet)' : 'Unclassified';
      });

  List<(String, int, int)> get byMarketCap => by((i) => i.str('marketCap', 'unknown'));

  /// Concentration alerts against the profile limits (defaults 20 % per holding, 35 % per sector).
  List<({String kind, String key, int weightBps, int limitBps})> get alerts {
    final maxPos = profile.integer('maxPositionBps', 2000);
    final maxSector = profile.integer('maxSectorBps', 3500);
    return [
      for (final a in PortfolioMath.allocation([for (final h in open) (name(h.instrumentId), h.valueMinor)]))
        if (a.$3 > maxPos) (kind: 'position', key: a.$1, weightBps: a.$3, limitBps: maxPos),
      for (final s in bySector)
        if (s.$3 > maxSector && s.$1 != 'Unclassified' && !s.$1.startsWith('Mutual funds')) (kind: 'sector', key: s.$1, weightBps: s.$3, limitBps: maxSector),
    ];
  }

  int get sipMonthlyCommitment => sips.fold(0, (a, p) => a + InvestMath.monthlyCommitment(p));

  /// Active SIPs ordered by next instalment.
  List<({Json plan, DateTime? next, int? amount, int notRecorded})> get sipRows {
    final txs = result.holdings.expand((h) => h.transactions).toList();
    final rows = [
      for (final p in sips)
        (
          plan: p,
          next: InvestMath.nextSipDate(p, today),
          amount: switch (InvestMath.nextSipDate(p, today)) { final d? => InvestMath.sipAmountOn(p, d), null => null },
          notRecorded: InvestMath.instalments(p, txs, DateTime(today.year - 1, today.month, today.day), today, today).where((i) => i.state == InstalmentState.notRecorded).length,
        ),
    ];
    rows.sort((a, b) => (a.next ?? DateTime(9999)).compareTo(b.next ?? DateTime(9999)));
    return rows;
  }
}

/// Device hook (mirrors the server's InvestmentCashHook): keeps exactly one FinTrack transaction per investment transaction
/// that names a cash account, with the same deterministic id as the server.
Future<void> syncInvestmentCash(LocalStore store, Json? previous, Json saved) async {
  final txId = InvestMath.cashTransactionId(saved['id'] as String);
  final existing = await store.get(EntityType.transaction, txId);
  final cash = saved['cashAccountId'] as String?;
  final (type, amount) = InvestCashFlow.of(saved.str('txType'), saved.integer('amountMinor'), saved.integer('chargesMinor'));
  if (saved['isDeleted'] == true || cash == null || type == null || amount == 0) {
    if (existing != null) await store.remove(EntityType.transaction, txId, runHooks: false);
    return;
  }
  final instrument = await store.get(EntityType.instrument, saved['instrumentId'] as String?);
  final name = instrument?.str('name', 'Investment') ?? 'Investment';
  final date = saved.date('tradeDate') ?? AppTime.today();
  final wanted = {
    'id': txId,
    'transactionType': type,
    'status': 'cleared',
    'amountMinor': amount,
    'currency': 'INR',
    'accountId': cash,
    'merchant': name,
    'occurredAtUtc': AppTime.isoUtc(DateTime.utc(date.year, date.month, date.day, 12)),
    'notes': InvestCashFlow.note(saved.str('txType'), name),
    'sourceType': 'InvestmentTransaction',
    'sourceId': saved['id'],
  };
  if (existing != null && const ['transactionType', 'amountMinor', 'accountId', 'occurredAtUtc', 'notes'].every((k) => existing[k] == wanted[k])) return;
  await store.save(EntityType.transaction, {...?existing, ...wanted}, runHooks: false);
}

final class AlertEvaluation {
  const AlertEvaluation(this.conditionMet, this.fired, this.latest, this.previous);

  final bool conditionMet;
  final bool fired;
  final Json? latest;
  final Json? previous;
}

/// Price alert rules – mirrors `AlertMath` in InvestServices.cs (same vectors in invest_alerts_test.dart / AlertMathTests.cs).
abstract final class AlertMath {
  static bool condition(Json a, int price, int? previous) {
    final t = a.intOrNull('thresholdE4'), lo = a.intOrNull('rangeLowE4'), hi = a.intOrNull('rangeHighE4'), m = a.intOrNull('moveBps');
    return switch (a['kind']) {
      'atOrAbove' => t != null && price >= t,
      'atOrBelow' => t != null && price <= t,
      'entersRange' => lo != null && hi != null && price >= lo && price <= hi,
      'movesBy' => m != null && previous != null && previous > 0 && BigInt.from((price - previous).abs()) * BigInt.from(10000) >= BigInt.from(m) * BigInt.from(previous),
      _ => false,
    };
  }

  /// Fired = the latest price was recorded after the alert was created and made the condition become true (a crossing).
  static AlertEvaluation evaluate(Json a, Json? latest, Json? previous) {
    if (latest == null) return AlertEvaluation(false, false, null, previous);
    final met = condition(a, latest.integer('priceE4'), previous?.integer('priceE4'));
    final wasMet = a['kind'] != 'movesBy' && previous != null && condition(a, previous.integer('priceE4'), null);
    final retrieved = latest.utc('retrievedAtUtc');
    final created = a.utc('createdAtUtc');
    // A device-created alert has no server timestamp until it syncs: it counts as created now.
    final fresh = retrieved != null && retrieved.isAfter(created ?? AppTime.nowUtc());
    return AlertEvaluation(met, a['isActive'] != false && a['isDeleted'] != true && met && !wasMet && fresh, latest, previous);
  }

  static String eventKey(String alertId, Json latest) => 'invest-alert-$alertId-${latest.str('priceDate')}-${latest.str('source')}';

  static String describe(Json a) => switch (a['kind']) {
        'atOrAbove' => 'at or above ${InvestMath.formatPrice(a.integer('thresholdE4'))}',
        'atOrBelow' => 'at or below ${InvestMath.formatPrice(a.integer('thresholdE4'))}',
        'entersRange' => 'enters ${InvestMath.formatPrice(a.integer('rangeLowE4'))} – ${InvestMath.formatPrice(a.integer('rangeHighE4'))}',
        'movesBy' => 'moves ${InvestMath.formatBps(a.integer('moveBps'))} between two prices',
        _ => a.str('kind'),
      };

  /// Every alert with its evaluation at the latest recorded prices.
  static List<(Json, AlertEvaluation)> states(Iterable<Json> alerts, Iterable<Json> prices) {
    final latest = PortfolioMath.latestPrices(prices);
    return [
      for (final a in alerts.where((a) => a['isDeleted'] != true))
        (a, evaluate(a, latest[a['instrumentId']]?.$1, latest[a['instrumentId']]?.$2)),
    ];
  }
}

/// Device-side replay check for the transaction editor (the same rule the server applies): would saving [tx] – new, edited or moved
/// to another holding – leave any sale uncovered? Returns field -> message.
Future<Map<String, String>> investmentTxStoredErrors(Json tx, LocalStore store) async {
  Future<List<Json>> holding(String? account, String? instrument) async =>
      instrument == null ? <Json>[] : (await store.all(EntityType.investmentTransaction, parentId: instrument)).where((t) => t['investmentAccountId'] == account).toList();
  final id = tx['id'] as String? ?? '_new';
  final candidate = {...tx, 'id': id};
  if (InvestMath.oversells(await holding(tx['investmentAccountId'] as String?, tx['instrumentId'] as String?), candidate)) {
    return {'_qty': 'This would sell more units than are held at that date (including sales recorded later).'};
  }
  final previous = tx['id'] == null ? null : await store.get(EntityType.investmentTransaction, id);
  if (previous != null && (previous['investmentAccountId'] != tx['investmentAccountId'] || previous['instrumentId'] != tx['instrumentId'])) {
    final old = await holding(previous['investmentAccountId'] as String?, previous['instrumentId'] as String?);
    if (InvestMath.oversells(old, {'id': id, 'isDeleted': true})) return {'instrumentId': 'Moving this would leave sales of the original holding uncovered.'};
  }
  return const {};
}

/// Delete confirmation text for an investment transaction whose removal would leave later sales uncovered.
Future<String?> investmentTxDeleteWarning(Json tx, LocalStore store) async {
  final others = (await store.all(EntityType.investmentTransaction, parentId: tx['instrumentId'] as String?)).where((t) => t['investmentAccountId'] == tx['investmentAccountId']).toList();
  if (!InvestMath.oversells(others, {'id': tx['id'], 'isDeleted': true})) return null;
  return 'Later sales of this holding depend on these units. After deleting, the holding will be marked "Needs review" until you fix or remove those sales.';
}


/// Research journal rules – mirrors `JournalMath` in InvestServices.cs (same vectors in invest_journal_test.dart / JournalMathTests.cs).
abstract final class JournalMath {
  static const defaultReviewDays = 90;

  static const thesisFields = ['thesis', 'expectedDevelopments', 'risks', 'valuationAssumptions', 'reconsiderIf', 'decision'];

  static bool isOpen(String? decision) => const {'researching', 'watching', 'invested', null}.contains(decision);

  static DateTime nextReview(Json n) {
    final next = n.date('nextReviewOn');
    if (next != null) return next;
    final base = n.date('lastReviewedOn') ?? n.date('researchDate') ?? AppTime.today();
    return DateTime(base.year, base.month, base.day + defaultReviewDays);
  }

  static bool reviewDue(Json n, DateTime today) => n['isDeleted'] != true && isOpen(n.strOrNull('decision')) && _day(nextReview(n)) <= _day(today);

  static int? horizonElapsedBps(Json n, DateTime today) {
    final months = n.intOrNull('plannedHorizonMonths');
    final start = n.date('researchDate');
    if (months == null || months <= 0 || start == null) return null;
    final total = _day(DateTime(start.year, start.month + months, start.day)) - _day(start);
    final elapsed = math.max(0, _day(today) - _day(start));
    return InvestMath.divRound(BigInt.from(elapsed) * BigInt.from(10000), total).clamp(0, 10000);
  }

  static bool thesisChanged(Json before, Json after) => thesisFields.any((f) => (before[f] ?? '') != (after[f] ?? ''));
}

/// Device hook (mirrors the server's ResearchNoteRevisionHook): keeps the previous thesis when a thesis field changes.
Future<void> keepThesisRevision(LocalStore store, Json? previous, Json saved) async {
  if (previous == null || saved['isDeleted'] == true || !JournalMath.thesisChanged(previous, saved)) return;
  await store.save(EntityType.researchNoteRevision, {
    'researchNoteId': saved['id'],
    'capturedAtUtc': AppTime.isoUtc(AppTime.nowUtc()),
    for (final f in JournalMath.thesisFields) f: previous[f],
  }, runHooks: false);
}


/// Invest360 part of the weekly / monthly / quarterly / yearly review for [from] (inclusive) – [to] (exclusive), local dates.
/// Period figures come from transactions dated in the period; portfolio value and price freshness describe today (no historical
/// valuations are stored), and are labelled that way.
final class InvestReview {
  InvestReview._(this.from, this.to);

  /// Null when the user has no Invest360 records.
  static InvestReview? of(DataSnapshot s, DateTime from, DateTime to, DateTime today) {
    if (s[EntityType.investmentTransaction].isEmpty && s[EntityType.sipPlan].isEmpty && s[EntityType.researchNote].isEmpty) return null;
    final r = InvestReview._(from, to);
    bool inPeriod(DateTime? d) => d != null && !d.isBefore(from) && d.isBefore(to);
    final txs = s[EntityType.investmentTransaction].where((t) => t['isDeleted'] != true).toList();
    for (final t in txs.where((t) => inPeriod(t.date('tradeDate')))) {
      final gross = t.integer('amountMinor'), fee = t.integer('chargesMinor');
      switch (t['txType']) {
        case 'buy':
          r.investedMinor += gross + fee;
          r.purchases++;
        case 'sell':
          r.proceedsMinor += gross - fee;
          r.sales++;
        case 'dividend':
          r.dividendsMinor += gross - fee;
      }
    }
    // Realised gain of sales inside the period = realised up to the end minus realised before the start (FIFO, per holding).
    final groups = <(String, String), List<Json>>{};
    for (final t in txs) {
      (groups[(t.str('investmentAccountId'), t.str('instrumentId'))] ??= []).add(t);
    }
    final fromIso = AppTime.isoDate(from), toIso = AppTime.isoDate(to);
    for (final g in groups.values) {
      final upToEnd = InvestMath.position(g.where((t) => t.str('tradeDate').compareTo(toIso) < 0)).realizedMinor;
      final beforeStart = InvestMath.position(g.where((t) => t.str('tradeDate').compareTo(fromIso) < 0)).realizedMinor;
      r.realizedMinor += upToEnd - beforeStart;
    }

    final last = to.subtract(const Duration(days: 1));
    final until = last.isAfter(today) ? today : last;
    final instruments = s.index(EntityType.instrument);
    for (final p in s[EntityType.sipPlan].where((p) => p['isDeleted'] != true)) {
      for (final i in InvestMath.instalments(p, txs, from, until, today)) {
        switch (i.state) {
          case InstalmentState.recorded:
            r.sipRecorded++;
          case InstalmentState.notRecorded:
            r.sipNotRecorded.add('${instruments[p['instrumentId']]?.str('name') ?? 'SIP'} – ${DateFmt.shortDate(i.dueDate)}');
          case InstalmentState.due || InstalmentState.upcoming:
            r.sipPending++;
        }
      }
    }

    for (final n in s[EntityType.researchNote].where((n) => n['isDeleted'] != true)) {
      if (inPeriod(n.date('researchDate'))) r.notesWritten++;
      if (inPeriod(n.date('lastReviewedOn'))) r.reviewsDone++;
      if (JournalMath.reviewDue(n, today)) r.reviewsDue.add(n.strOrNull('title') ?? instruments[n['instrumentId']]?.str('name') ?? 'Research note');
      if (inPeriod(n.date('decisionDate'))) r.decisions.add('${instruments[n['instrumentId']]?.str('name') ?? 'Note'}: ${n.str('decision')}');
    }
    for (final (a, e) in AlertMath.states(s[EntityType.priceAlert], s[EntityType.pricePoint])) {
      if (e.fired && inPeriod(e.latest!.date('priceDate'))) r.alertsTriggered.add('${instruments[a['instrumentId']]?.str('name') ?? 'Instrument'} ${AlertMath.describe(a)}');
    }

    // Value at the day before the period and at its last day (or today), from recorded trades and prices.
    final startDay = DateTime(from.year, from.month, from.day - 1);
    if (!until.isBefore(startDay)) {
      final h = PortfolioHistory.build(txs, s[EntityType.pricePoint], [startDay, until]);
      r.valueStart = h.points.first;
      r.valueEnd = h.points.last;
      r.valueChange = h.periods.first;
    }

    final view = PortfolioView.of(s, today);
    r.valueTodayMinor = view.totals.valueMinor;
    r.unpricedToday = view.totals.unpricedHoldings;
    r.staleToday = view.totals.staleHoldings;
    r.exposureAlerts = view.alerts.map((a) => '${a.key} ${InvestMath.formatBps(a.weightBps)} (limit ${InvestMath.formatBps(a.limitBps)})').toList();
    return r;
  }

  final DateTime from;
  final DateTime to;
  int investedMinor = 0, proceedsMinor = 0, dividendsMinor = 0, realizedMinor = 0, purchases = 0, sales = 0;
  int sipRecorded = 0, sipPending = 0;
  final List<String> sipNotRecorded = [];
  int notesWritten = 0, reviewsDone = 0;
  final List<String> reviewsDue = [];
  final List<String> decisions = [];
  final List<String> alertsTriggered = [];
  int valueTodayMinor = 0, unpricedToday = 0, staleToday = 0;
  List<String> exposureAlerts = const [];
  ValuationPoint? valueStart, valueEnd;
  HistoryPeriod? valueChange;

  /// Items for the review's "Needs attention" list.
  List<String> attention() => [
        if (sipNotRecorded.isNotEmpty) '${sipNotRecorded.length} SIP instalment(s) without a recorded purchase – check for failed debits',
        if (reviewsDue.isNotEmpty) '${reviewsDue.length} investment thesis review(s) due',
        if (unpricedToday > 0) '$unpricedToday holding(s) have no price (valued at cost)',
        if (staleToday > 0) '$staleToday holding(s) use a price older than 4 days',
        for (final e in exposureAlerts) 'Concentration: $e',
      ];

  /// (label, value) rows shared by the screen and the exports.
  List<(String, String)> rows() => [
        ('Invested (purchases incl. charges)', purchases == 0 ? '—' : '${MoneyFmt.format(investedMinor)} in $purchases purchase(s)'),
        ('Sale proceeds (after charges)', sales == 0 ? '—' : '${MoneyFmt.format(proceedsMinor)} from $sales sale(s)'),
        ('Realised gain on sales (FIFO)', sales == 0 ? '—' : MoneyFmt.format(realizedMinor, signed: true)),
        ('Dividends (after TDS)', MoneyFmt.format(dividendsMinor)),
        ('SIP instalments recorded', '$sipRecorded${sipNotRecorded.isEmpty ? '' : ' · ${sipNotRecorded.length} not recorded'}${sipPending == 0 ? '' : ' · $sipPending still due'}'),
        ('Research notes written / reviews done', '$notesWritten / $reviewsDone'),
        ('Price alerts triggered', '${alertsTriggered.length}'),
        if ((valueStart, valueEnd, valueChange) case (final a?, final b?, final p?)) ...[
          ('Value at start → end', '${MoneyFmt.format(a.valueMinor)} → ${MoneyFmt.format(b.valueMinor)}${a.unpricedHoldings + b.unpricedHoldings == 0 ? '' : ' (some holdings at cost)'}'),
          ('Market gain (excl. money added or withdrawn)', p.gainMinor == null ? 'Not measurable – a holding had no price' : '${MoneyFmt.format(p.gainMinor!, signed: true)}${p.returnBps == null ? '' : ' (${InvestMath.formatBps(p.returnBps, signed: true)})'}'),
        ],
        ('Portfolio value today', '${MoneyFmt.format(valueTodayMinor)}${unpricedToday == 0 ? '' : ' ($unpricedToday at cost)'}'),
      ];
}


/// Portfolio value on a past date: trades dated on or before it, valued at the latest price recorded on or before it (at cost without one).
final class ValuationPoint {
  const ValuationPoint(this.date, this.valueMinor, this.costMinor, this.openHoldings, this.unpricedHoldings, this.staleHoldings);
  final DateTime date;
  final int valueMinor, costMinor, openHoldings, unpricedHoldings, staleHoldings;
}

/// One period between two valuation points. [gainMinor] is null when either end has an unpriced holding; [returnBps] is the
/// simple Dietz return (flows at mid-period), null when the gain is unknown or nothing was invested.
final class HistoryPeriod {
  const HistoryPeriod(this.from, this.to, this.startMinor, this.endMinor, this.netFlowMinor, this.gainMinor, this.returnBps);
  final DateTime from, to;
  final int startMinor, endMinor, netFlowMinor;
  final int? gainMinor, returnBps;
}

final class PortfolioHistoryResult {
  const PortfolioHistoryResult(this.points, this.periods, this.maxDrawdownBps, this.peakDate, this.troughDate, this.periodsMeasured, this.periodsExcluded);
  final List<ValuationPoint> points;
  final List<HistoryPeriod> periods;

  /// Largest fall of the chained return index from an earlier peak (0 or negative); null when no period could be measured.
  final int? maxDrawdownBps;
  final DateTime? peakDate, troughDate;
  final int periodsMeasured;

  /// Periods without a return because a holding had no price; the index restarts after each.
  final int periodsExcluded;
}

/// Value history derived from stored records (mirrors `PortfolioHistory` in InvestServices.cs, same vectors). Nothing is stored or
/// estimated: a holding without a recorded price on a date is shown at cost and the affected periods are left out of returns and drawdown.
abstract final class PortfolioHistory {
  static const indexBase = 100000000;
  static const method = 'Values use trades dated on or before each date and the latest price recorded on or before it. Returns are simple Dietz per period '
      '(money added or withdrawn counted at mid-period) and are approximate; past performance does not indicate future results.';

  static ValuationPoint valueOn(List<Json> txs, List<Json> prices, DateTime date) {
    final iso = _iso(date);
    final t = PortfolioMath.build(txs.where((x) => x.str('tradeDate').compareTo(iso) <= 0), prices.where((p) => p.str('priceDate').compareTo(iso) <= 0), date).totals;
    return ValuationPoint(date, t.valueMinor, t.costMinor, t.openHoldings, t.unpricedHoldings, t.staleHoldings);
  }

  /// The last day of each of the [months] months before today's month, then today.
  static List<DateTime> monthEnds(DateTime today, int months) => [
        for (var i = months; i >= 1; i--) DateTime(today.year, today.month - i + 1, 0),
        DateTime(today.year, today.month, today.day),
      ];

  /// Net money added for trades dated after [after] up to and including [upTo]: purchases (incl. charges) minus sale proceeds and dividends (after charges).
  static int netFlow(Iterable<Json> txs, DateTime after, DateTime upTo) {
    final a = _iso(after), b = _iso(upTo);
    var sum = 0;
    for (final t in txs) {
      final d = t.str('tradeDate');
      if (t['isDeleted'] == true || d.compareTo(a) <= 0 || d.compareTo(b) > 0) continue;
      sum += switch (t['txType']) {
        'buy' => t.integer('amountMinor') + t.integer('chargesMinor'),
        'sell' || 'dividend' => -(t.integer('amountMinor') - t.integer('chargesMinor')),
        _ => 0,
      };
    }
    return sum;
  }

  static HistoryPeriod period(Iterable<Json> txs, ValuationPoint s, ValuationPoint e) {
    final flow = netFlow(txs, s.date, e.date);
    final gain = s.unpricedHoldings == 0 && e.unpricedHoldings == 0 ? e.valueMinor - s.valueMinor - flow : null;
    final denominator = 2 * s.valueMinor + flow;
    final bps = gain != null && denominator > 0 ? InvestMath.divRound(BigInt.from(gain) * BigInt.from(20000), denominator) : null;
    return HistoryPeriod(s.date, e.date, s.valueMinor, e.valueMinor, flow, gain, bps);
  }

  static PortfolioHistoryResult build(Iterable<Json> transactions, Iterable<Json> prices, List<DateTime> dates) {
    final txs = transactions.where((t) => t['isDeleted'] != true).toList();
    final px = prices.toList();
    final points = [for (final d in dates) valueOn(txs, px, d)];
    final periods = [for (var i = 1; i < points.length; i++) period(txs, points[i - 1], points[i])];

    var index = indexBase, peak = indexBase;
    DateTime? peakDate = points.firstOrNull?.date, maxPeak, trough;
    int? maxDd;
    var measured = 0, excluded = 0;
    for (var i = 0; i < periods.length; i++) {
      final p = periods[i];
      final r = p.returnBps;
      if (r == null) {
        if (points[i].unpricedHoldings > 0 || points[i + 1].unpricedHoldings > 0) excluded++;
        index = peak = indexBase;
        peakDate = p.to;
        continue;
      }
      measured++;
      index = math.max(0, InvestMath.divRound(BigInt.from(index) * BigInt.from(10000 + r), 10000));
      if (index >= peak) {
        peak = index;
        peakDate = p.to;
        maxDd ??= 0;
        continue;
      }
      final dd = InvestMath.divRound(BigInt.from(index - peak) * BigInt.from(10000), peak);
      if (maxDd == null || dd < maxDd) {
        maxDd = dd;
        maxPeak = peakDate;
        trough = p.to;
      }
    }
    return PortfolioHistoryResult(points, periods, maxDd, maxPeak, trough, measured, excluded);
  }

  static PortfolioHistoryResult of(DataSnapshot s, DateTime today, {int months = 12}) =>
      build(s[EntityType.investmentTransaction], s[EntityType.pricePoint], monthEnds(today, months));
}


/// Result of a paper portfolio (notional cash). [returnBps] is the total gain as basis points of the starting cash.
final class PaperResult {
  const PaperResult(this.startingCashMinor, this.cashMinor, this.holdingsValueMinor, this.gainMinor, this.returnBps, this.openPositions, this.unpricedPositions, this.holdings, this.issues);
  final int startingCashMinor, cashMinor, holdingsValueMinor, gainMinor, openPositions, unpricedPositions;
  final int? returnBps;
  final List<HoldingView> holdings;
  final List<String> issues;
  int get totalMinor => cashMinor + holdingsValueMinor;
}

/// Paper portfolio maths – mirrors `PaperMath` in InvestServices.cs (same vectors in invest_paper_test.dart / PaperMathTests.cs).
/// Positions reuse the FIFO rules of real holdings; nothing here touches FinTrack, net worth or the real portfolio.
abstract final class PaperMath {
  static const disclaimer = 'Notional money. Paper results ignore taxes, slippage, liquidity and the emotions of real money, and are not evidence of future returns.';
  static const maxBackdateDays = 7;

  static Json toTransaction(Json t) => {
        'id': t['id'],
        'investmentAccountId': t['paperPortfolioId'],
        'instrumentId': t['instrumentId'],
        'txType': t.str('side', 'buy'),
        'tradeDate': t['tradeDate'],
        'quantityE4': t.integer('quantityE4'),
        'priceE4': t.integer('priceE4'),
        'amountMinor': InvestMath.tradeValueMinor(t.integer('quantityE4'), t.integer('priceE4')),
        'chargesMinor': t.integer('chargesMinor'),
        'isDeleted': t['isDeleted'] == true,
      };

  static int _cash(Json tx) => tx['txType'] == 'buy' ? -(tx.integer('amountMinor') + tx.integer('chargesMinor')) : tx.integer('amountMinor') - tx.integer('chargesMinor');

  /// Running notional cash in trade order (date, buys before sells, id); one issue per purchase that leaves it below zero.
  static List<String> cashIssues(int startingCashMinor, Iterable<Json> trades) {
    var cash = startingCashMinor;
    final issues = <String>[];
    for (final t in InvestMath.ordered(trades.map(toTransaction))) {
      cash += _cash(t);
      if (cash < 0 && t['txType'] == 'buy') issues.add('The purchase on ${t.str('tradeDate')} needs more notional cash than is available.');
    }
    return issues;
  }

  static PaperResult evaluate(Json portfolio, Iterable<Json> trades, Iterable<Json> prices, DateTime today) {
    final list = trades.where((t) => t['isDeleted'] != true && t['paperPortfolioId'] == portfolio['id']).toList();
    final txs = list.map(toTransaction).toList();
    final built = PortfolioMath.build(txs, prices, today);
    final start = portfolio.integer('startingCashMinor');
    final cash = start + txs.fold<int>(0, (a, t) => a + _cash(t));
    final value = built.totals.valueMinor;
    final gain = cash + value - start;
    return PaperResult(start, cash, value, gain, InvestMath.returnBps(gain, start), built.totals.openHoldings, built.totals.unpricedHoldings, built.holdings,
        [for (final h in built.holdings) ...h.position.issues, ...cashIssues(start, list)]);
  }

  /// Latest recorded price vs the entry price; null without a recorded price on or after the trade date.
  static int? sinceEntryBps(Json trade, Json? latest) {
    if (latest == null || latest.str('priceDate').compareTo(trade.str('tradeDate')) < 0) return null;
    return InvestMath.returnBps(latest.integer('priceE4') - trade.integer('priceE4'), trade.integer('priceE4'));
  }
}

/// Device-side checks for a paper trade (same rules as `PaperTradeValidator` on the server).
Future<Map<String, String>> paperTradeStoredErrors(Json t, LocalStore store) async {
  final id = t['id'] as String?;
  final previous = id == null ? null : await store.get(EntityType.paperTrade, id);
  if (previous != null) {
    const fixed = ['paperPortfolioId', 'instrumentId', 'side', 'tradeDate', 'quantityE4', 'priceE4', 'chargesMinor', 'priceDate'];
    if (fixed.any((k) => (previous[k] ?? (k == 'chargesMinor' ? 0 : null)) != (t[k] ?? (k == 'chargesMinor' ? 0 : null)))) {
      return {'rationale': 'A paper trade keeps its original price, size and date. Delete it and enter a new one instead.'};
    }
    return const {};
  }
  final today = AppTime.today();
  final date = t.date('tradeDate');
  if (date == null || date.isAfter(today.add(const Duration(days: 1))) || date.isBefore(today.subtract(const Duration(days: PaperMath.maxBackdateDays)))) {
    return {'_qty': 'Paper trades use the day you enter them – backdating would let hindsight in.'};
  }
  final portfolio = await store.get(EntityType.paperPortfolio, t.str('paperPortfolioId'));
  if (portfolio == null) return {'paperPortfolioId': 'Choose a paper portfolio'};
  if (portfolio['isClosed'] == true) return {'paperPortfolioId': 'This paper portfolio is closed.'};
  if (t.str('tradeDate').compareTo(portfolio.str('startDate')) < 0) return {'_qty': "The trade is before the portfolio's start date."};
  final others = (await store.all(EntityType.paperTrade, parentId: portfolio.id)).where((x) => x['isDeleted'] != true).toList();
  final candidate = {...t, 'id': '_new'};
  final mine = others.where((x) => x['instrumentId'] == t['instrumentId']).map(PaperMath.toTransaction);
  if (InvestMath.oversells(mine, PaperMath.toTransaction(candidate))) return {'_qty': 'This would sell more units than the paper portfolio holds.'};
  if (PaperMath.cashIssues(portfolio.integer('startingCashMinor'), [...others, candidate]).isNotEmpty) return {'_qty': 'Not enough notional cash for this purchase.'};
  return const {};
}

/// Starting cash and start date are fixed once a paper portfolio has trades.
Future<Map<String, String>> paperPortfolioStoredErrors(Json p, LocalStore store) async {
  final id = p['id'] as String?;
  final previous = id == null ? null : await store.get(EntityType.paperPortfolio, id);
  if (previous == null || (previous['startingCashMinor'] == p['startingCashMinor'] && previous['startDate'] == p['startDate'])) return const {};
  final trades = (await store.all(EntityType.paperTrade, parentId: id)).where((t) => t['isDeleted'] != true);
  return trades.isEmpty ? const {} : {'startingCashMinor': 'Starting cash and start date are fixed once the portfolio has trades.'};
}
