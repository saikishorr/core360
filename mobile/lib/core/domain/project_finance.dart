import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/json.dart';
import 'infra.dart';
import 'snapshot.dart';

/// Project profitability. Mirrors backend `Core360.Domain/Common/ProjectFinanceServices.cs` – same vectors.

final class ProjectFinanceResult {
  const ProjectFinanceResult(this.incomeMinor, this.expenseMinor, this.profitMinor, this.marginPermille, this.budgetMinor, this.budgetUsedPermille, this.overBudget);

  final int incomeMinor;
  final int expenseMinor;
  final int profitMinor;
  final int? marginPermille;
  final int? budgetMinor;
  final int? budgetUsedPermille;
  final bool overBudget;

  @override
  bool operator ==(Object other) =>
      other is ProjectFinanceResult &&
      other.incomeMinor == incomeMinor &&
      other.expenseMinor == expenseMinor &&
      other.profitMinor == profitMinor &&
      other.marginPermille == marginPermille &&
      other.budgetMinor == budgetMinor &&
      other.budgetUsedPermille == budgetUsedPermille &&
      other.overBudget == overBudget;

  @override
  int get hashCode => Object.hash(incomeMinor, expenseMinor, profitMinor, marginPermille, budgetMinor, budgetUsedPermille, overBudget);

  @override
  String toString() => 'ProjectFinanceResult($incomeMinor, $expenseMinor, $profitMinor, $marginPermille, $budgetMinor, $budgetUsedPermille, $overBudget)';
}

abstract final class ProjectFinance {
  static ProjectFinanceResult compute(int? budgetMinor, int incomeMinor, int expenseMinor) {
    final profit = incomeMinor - expenseMinor;
    final margin = incomeMinor <= 0 ? null : (profit * 1000 / incomeMinor).truncate();
    final hasBudget = budgetMinor != null && budgetMinor > 0;
    return ProjectFinanceResult(incomeMinor, expenseMinor, profit, margin, budgetMinor, hasBudget ? expenseMinor * 1000 ~/ budgetMinor : null, hasBudget && expenseMinor > budgetMinor);
  }
}

final class ProjectMoney {
  const ProjectMoney(this.finance, this.invoicedIncomeMinor, this.otherIncomeMinor, this.recurringInfraMonthlyMinor, this.transactions);

  final ProjectFinanceResult finance;
  final int invoicedIncomeMinor;
  final int otherIncomeMinor;
  final int recurringInfraMonthlyMinor;
  final int transactions;

  /// Nothing recorded at all – shown as "no data", not as ₹0 profit.
  bool get isEmpty => invoicedIncomeMinor == 0 && transactions == 0 && finance.budgetMinor == null && recurringInfraMonthlyMinor == 0;
}

/// Same selection as `GET /devdesk/projects/{id}/finance`.
ProjectMoney projectMoney(DataSnapshot s, Json project) {
  final invoiceIds = {for (final i in s[EntityType.invoice]) if (i['projectId'] == project['id']) i['id']};
  final invoiced = s[EntityType.invoicePayment].where((p) => invoiceIds.contains(p['invoiceId'])).fold<int>(0, (a, p) => a + p.integer('amountMinor'));
  final txs = s[EntityType.transaction].where((t) => t['projectId'] == project['id'] && t['status'] != 'expected').toList();
  final other = txs.where((t) => t['transactionType'] == 'income' && t['sourceType'] != 'InvoicePayment').fold<int>(0, (a, t) => a + t.integer('amountMinor'));
  final expenses = txs.where((t) => t['transactionType'] == 'expense').fold<int>(0, (a, t) => a + t.integer('amountMinor'));
  final monthly = s[EntityType.infraAsset]
      .where((a) => a['projectId'] == project['id'] && (a['status'] ?? 'active') == 'active')
      .map((a) => InfraMath.monthlyCostMinor(a.intOrNull('costMinor'), a['cycle'] as String?))
      .whereType<int>()
      .fold<int>(0, (a, b) => a + b);
  return ProjectMoney(ProjectFinance.compute(project.intOrNull('budgetMinor'), invoiced + other, expenses), invoiced, other, monthly, txs.length);
}
