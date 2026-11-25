import 'package:core360/core/domain/project_finance.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shared vectors with backend/tests/Core360.UnitTests/ProjectFinanceTests.cs.
void main() {
  setUpAll(() => AppTime.init());

  test('profit, margin and budget', () {
    expect(ProjectFinance.compute(500000, 1000000, 250000), const ProjectFinanceResult(1000000, 250000, 750000, 750, 500000, 500, false));
    expect(ProjectFinance.compute(400000, 300000, 450000), const ProjectFinanceResult(300000, 450000, -150000, -500, 400000, 1125, true));
    expect(ProjectFinance.compute(null, 0, 12000), const ProjectFinanceResult(0, 12000, -12000, null, null, null, false));
    expect(ProjectFinance.compute(0, 0, 0), const ProjectFinanceResult(0, 0, 0, null, 0, null, false));
    expect(ProjectFinance.compute(null, 300, 200).marginPermille, 333);
    expect(ProjectFinance.compute(null, 300, 400).marginPermille, -333);
  });

  test('project money counts invoice payments once, ignores expected entries and keeps infra separate', () {
    final s = DataSnapshot({
      EntityType.invoice: [
        {'id': 'i', 'projectId': 'p'},
      ],
      EntityType.invoicePayment: [
        {'invoiceId': 'i', 'amountMinor': 800000},
      ],
      EntityType.transaction: [
        {'transactionType': 'income', 'amountMinor': 800000, 'projectId': 'p', 'sourceType': 'InvoicePayment', 'status': 'cleared'},
        {'transactionType': 'income', 'amountMinor': 50000, 'projectId': 'p', 'status': 'cleared'},
        {'transactionType': 'expense', 'amountMinor': 600000, 'projectId': 'p', 'status': 'cleared'},
        {'transactionType': 'expense', 'amountMinor': 99999, 'projectId': 'p', 'status': 'expected'},
        {'transactionType': 'expense', 'amountMinor': 1, 'projectId': 'other', 'status': 'cleared'},
      ],
      EntityType.infraAsset: [
        {'projectId': 'p', 'costMinor': 120000, 'cycle': 'yearly'},
      ],
    });
    final m = projectMoney(s, {'id': 'p', 'budgetMinor': 500000});
    expect(m.finance, const ProjectFinanceResult(850000, 600000, 250000, 294, 500000, 1200, true));
    expect((m.invoicedIncomeMinor, m.otherIncomeMinor, m.recurringInfraMonthlyMinor, m.isEmpty), (800000, 50000, 10000, false));
    expect(projectMoney(DataSnapshot({}), {'id': 'x'}).isEmpty, isTrue);
  });
}
