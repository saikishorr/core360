import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/personal_finance.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shared vectors with backend/tests/Core360.UnitTests/PersonalFinanceTests.cs.
void main() {
  setUpAll(AppTime.init);

  test('unusual spending threshold', () {
    expect(SpendingAnomalies.median(const []), 0);
    expect(SpendingAnomalies.median([40, 10, 30, 20]), 25);
    expect(SpendingAnomalies.threshold([100, 100, 100, 100]), isNull);
    expect(SpendingAnomalies.threshold([10000, 10000, 10000, 10000, 10000]), 60000);
    expect(SpendingAnomalies.threshold([100000, 90000, 110000, 100000, 105000]), 300000);
    expect(SpendingAnomalies.threshold([100000, 200000, 300000, 50000, 200000, 100000, 400000]), 700000);
  });

  test('emergency months, shares and gap', () {
    expect(FinancialHealth.emergencyMonths(600000, 100000), 6.0);
    expect(FinancialHealth.emergencyMonths(199999, 100000), 1.9);
    expect(FinancialHealth.emergencyMonths(-5, 100000), 0.0);
    expect(FinancialHealth.emergencyMonths(5, 0), isNull);
    expect(FinancialHealth.shareBps(1, 3), 3333);
    expect(FinancialHealth.shareBps(-25, 100), -2500);
    expect(FinancialHealth.shareBps(1, 0), isNull);
    expect(FinancialHealth.emergencyGap(200000, 100000, 6), 400000);
    expect(FinancialHealth.emergencyGap(900000, 100000, 6), 0);
    expect(FinancialHealth.emergencyGap(-1, 100000, 6), 600000);
  });

  test('salary plan suggestion', () {
    SalaryPlanResult plan(int salary, int c, int e, int gap, int g) => suggestSalaryPlan(salary: salary, commitments: c, essentials: e, emergencyGap: gap, goals: g);
    expect(plan(100000, 20000, 30000, 300000, 10000), (commitments: 20000, essentials: 30000, emergency: 25000, goals: 10000, flexible: 15000, shortfall: 0));
    expect(plan(100000, 20000, 30000, 5000, 10000), (commitments: 20000, essentials: 30000, emergency: 5000, goals: 10000, flexible: 35000, shortfall: 0));
    expect(plan(100000, 80000, 30000, 5000, 10000), (commitments: 80000, essentials: 20000, emergency: 0, goals: 0, flexible: 0, shortfall: 10000));
    expect(plan(0, 0, 0, 5, 5), (commitments: 0, essentials: 0, emergency: 0, goals: 0, flexible: 0, shortfall: 0));
  });

  test('income tax 2026-27', () {
    for (final (gross, newTotal, oldTotal) in [(400000, 0, 0), (1275000, 0, 140400), (1285000, 10400, 143520), (1500000, 97500, 210600), (2500000, 319800, 522600)]) {
      expect(IndiaTax.newRegime(gross * 100).totalMinor, newTotal * 100, reason: 'new regime $gross');
      expect(IndiaTax.oldRegime(gross * 100, section80C: 20000000).totalMinor, oldTotal * 100, reason: 'old regime $gross');
    }
    expect(IndiaTax.newRegime(507500000).surchargeApplies, isFalse);
    expect(IndiaTax.newRegime(507500100).surchargeApplies, isTrue);
  });

  test('net worth, health and anomalies come from the records', () {
    final now = DateTime.utc(2026, 6, 15, 6);
    Json tx(String id, String type, int amount, DateTime at, {String? category}) =>
        {'id': id, 'accountId': 'bank', 'transactionType': type, 'amountMinor': amount, 'status': 'cleared', 'occurredAtUtc': at.toIso8601String(), 'categoryId': category};
    final s = DataSnapshot({
      EntityType.financialAccount: [
        {'id': 'bank', 'accountType': 'bank', 'openingBalanceMinor': 30000000, 'includeInNetWorth': true},
        {'id': 'card', 'accountType': 'creditCard', 'openingBalanceMinor': -100000, 'includeInNetWorth': true},
      ],
      EntityType.financialCategory: [{'id': 'food', 'name': 'Food'}],
      EntityType.transaction: [
        tx('i', 'income', 5000000, DateTime.utc(2026, 5, 2)),
        for (var i = 0; i < 5; i++) tx('f$i', 'expense', 20000, DateTime.utc(2026, 5, 3 + i), category: 'food'),
        tx('ok', 'expense', 70000, DateTime.utc(2026, 6, 10), category: 'food'),
        tx('big', 'expense', 500000, DateTime.utc(2026, 6, 11), category: 'food'),
        {...tx('planned', 'expense', 900000, DateTime.utc(2026, 6, 12), category: 'food'), 'status': 'expected'},
      ],
      EntityType.loan: [
        {'id': 'l', 'status': 'active', 'direction': 'borrowed', 'principalMinor': 1000000, 'emiAmountMinor': 500000},
      ],
      EntityType.assetItem: [
        {'id': 'a', 'kind': 'vehicle', 'valueMinor': 8000000, 'includeInNetWorth': true},
        {'id': 'b', 'kind': 'otherLiability', 'valueMinor': 500000, 'includeInNetWorth': true},
        {'id': 'c', 'kind': 'gold', 'valueMinor': 700000, 'includeInNetWorth': false},
        {'id': 'd', 'kind': 'gold', 'valueMinor': 700000, 'includeInNetWorth': true, 'isClosed': true},
      ],
    });
    final n = FinanceView.netWorth(s, now);
    expect(n.assets, 8000000);
    expect(n.liabilities, 1500000);
    expect(n.total, n.accounts + 8000000 - 1500000);

    final h = FinanceView.health(s, DateTime(2026, 6, 15));
    expect(h.months, 1); // only May has transactions
    expect((h.income, h.expense, h.emiShareBps), (5000000, 100000, 1000));

    final a = FinanceView.anomalies(s, now).single;
    expect((a.transaction['id'], a.category, a.usualMinor), ('big', 'Food', 20000));
  });
}
