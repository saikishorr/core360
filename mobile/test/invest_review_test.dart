import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/invest.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/reports/report_exports.dart';
import 'package:core360/features/reports/reports_screen.dart';
import 'package:flutter_test/flutter_test.dart';

Json _tx(String id, String instrument, String type, String date, {int qty = 0, int amount = 0, int charges = 0, String? sip}) => {
      'id': id, 'investmentAccountId': 'a', 'instrumentId': instrument, 'txType': type, 'tradeDate': date, 'quantityE4': qty, 'amountMinor': amount, 'chargesMinor': charges, 'sipPlanId': ?sip,
    };

DataSnapshot _snapshot() => DataSnapshot({
      EntityType.instrument: [
        {'id': 'x', 'name': 'Gamma Ltd'},
        {'id': 'f', 'name': 'Index Fund'},
      ],
      EntityType.investmentAccount: [{'id': 'a', 'name': 'Demat'}],
      EntityType.investmentTransaction: [
        _tx('t1', 'x', 'buy', '2026-02-10', qty: 100000, amount: 100000, charges: 2000), // before the period
        _tx('t2', 'x', 'buy', '2026-03-05', qty: 50000, amount: 60000, charges: 1000),
        _tx('t3', 'x', 'sell', '2026-03-20', qty: 60000, amount: 90000, charges: 1500), // FIFO: 6 of the February units (cost 61,200)
        _tx('t4', 'x', 'sell', '2026-04-02', qty: 20000, amount: 30000), // after the period
        _tx('t5', 'x', 'dividend', '2026-03-25', amount: 5000, charges: 500),
        _tx('t6', 'f', 'buy', '2026-03-06', qty: 10000, amount: 500000, sip: 's1'),
      ],
      EntityType.sipPlan: [
        {'id': 's1', 'instrumentId': 'f', 'amountMinor': 500000, 'frequency': 'monthly', 'dayOfMonth': 5, 'startDate': '2026-01-05', 'status': 'active'},
        {'id': 's2', 'instrumentId': 'f', 'amountMinor': 200000, 'frequency': 'monthly', 'dayOfMonth': 15, 'startDate': '2026-03-01', 'status': 'active'},
      ],
      EntityType.researchNote: [
        {'id': 'n1', 'instrumentId': 'x', 'title': 'Order book', 'researchDate': '2026-03-03', 'decision': 'invested', 'decisionDate': '2026-03-05', 'lastReviewedOn': '2026-03-28'},
        {'id': 'n2', 'instrumentId': 'x', 'title': 'Old thesis', 'researchDate': '2025-12-01', 'decision': 'watching'},
      ],
      EntityType.priceAlert: [{'id': 'al', 'instrumentId': 'x', 'kind': 'atOrAbove', 'thresholdE4': 1400000, 'isActive': true, 'createdAtUtc': '2026-03-01T00:00:00Z'}],
      EntityType.pricePoint: [
        {'id': 'p1', 'instrumentId': 'x', 'priceDate': '2026-03-29', 'priceE4': 1350000, 'basis': 'manual', 'source': 'manual', 'retrievedAtUtc': '2026-03-29T10:00:00Z'},
        {'id': 'p2', 'instrumentId': 'x', 'priceDate': '2026-03-30', 'priceE4': 1450000, 'basis': 'manual', 'source': 'manual', 'retrievedAtUtc': '2026-03-30T10:00:00Z'},
      ],
    });

void main() {
  setUpAll(() => AppTime.init());

  test('period activity, FIFO realised gain of sales in the period, SIPs, journal and alerts', () {
    final r = InvestReview.of(_snapshot(), DateTime(2026, 3), DateTime(2026, 4), DateTime(2026, 4, 10))!;
    expect((r.investedMinor, r.purchases, r.proceedsMinor, r.sales, r.dividendsMinor), (561000, 2, 88500, 1, 4500));
    expect(r.realizedMinor, 88500 - 61200);
    expect((r.sipRecorded, r.sipPending), (1, 0));
    expect(r.sipNotRecorded, ['Index Fund – 15 Mar']);
    expect((r.notesWritten, r.reviewsDone), (1, 1));
    expect(r.reviewsDue, ['Old thesis']); // the other was reviewed on 28 Mar (next review in June)
    expect(r.decisions, ['Gamma Ltd: invested']);
    expect(r.alertsTriggered, ['Gamma Ltd at or above ₹140.00']);
    expect((r.unpricedToday, r.valueTodayMinor > 0), (1, true)); // the fund has no price – valued at cost
    expect(r.attention().take(3).toList(), [
      '1 SIP instalment(s) without a recorded purchase – check for failed debits',
      '1 investment thesis review(s) due',
      '1 holding(s) have no price (valued at cost)',
    ]);
    // Start (28 Feb): Gamma at cost (no price yet) 102,000. End (31 Mar): 9 Gamma units at ₹145 + the unpriced fund at cost 500,000.
    expect((r.valueStart!.valueMinor, r.valueEnd!.valueMinor, r.valueChange!.gainMinor), (102000, 630500, null));
    expect(r.rows(), contains(('Market gain (excl. money added or withdrawn)', 'Not measurable – a holding had no price')));
    expect(r.rows().first, ('Invested (purchases incl. charges)', '${MoneyFmt.format(561000)} in 2 purchase(s)'));
  });

  test('the personal review and its exports include the investment section only when there is investment data', () {
    final s = _snapshot();
    final review = PersonalReview(s, DateTime(2026, 3), DateTime(2026, 4));
    expect(review.invest, isNotNull);
    expect(review.attentionAreas(), anyElement(contains('investment thesis review(s) due')));
    final rows = reviewRows(review, s).where((row) => row.$1 == 'Investments').toList();
    expect(rows.map((r) => r.$2), containsAll(['Realised gain on sales (FIFO)', 'Decision', 'Price alert']));
    expect(InvestReview.of(DataSnapshot({}), DateTime(2026, 3), DateTime(2026, 4), DateTime(2026, 4, 10)), isNull);
    expect(PersonalReview(DataSnapshot({}), DateTime(2026, 3), DateTime(2026, 4)).invest, isNull);
  });
}
