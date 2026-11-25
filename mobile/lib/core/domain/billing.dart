import 'package:uuid/uuid.dart';

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'snapshot.dart';

/// Invoice and quotation maths in integer minor units. Mirrors backend `Core360.Domain/Common/BillingServices.cs` –
/// keep the vectors identical.

enum InvoiceState { draft, sent, partiallyPaid, paid, overdue, cancelled }

const invoiceStateLabels = {
  InvoiceState.draft: 'Draft',
  InvoiceState.sent: 'Sent',
  InvoiceState.partiallyPaid: 'Partly paid',
  InvoiceState.paid: 'Paid',
  InvoiceState.overdue: 'Overdue',
  InvoiceState.cancelled: 'Cancelled',
};

final class BillingTotals {
  const BillingTotals(this.subtotalMinor, this.taxMinor, this.totalMinor);

  final int subtotalMinor;
  final int taxMinor;
  final int totalMinor;

  @override
  bool operator ==(Object other) => other is BillingTotals && other.subtotalMinor == subtotalMinor && other.taxMinor == taxMinor && other.totalMinor == totalMinor;

  @override
  int get hashCode => Object.hash(subtotalMinor, taxMinor, totalMinor);

  @override
  String toString() => 'BillingTotals($subtotalMinor, $taxMinor, $totalMinor)';
}

abstract final class BillingMath {
  static int lineAmount(int quantityMilli, int unitPriceMinor) {
    final raw = quantityMilli * unitPriceMinor;
    return raw >= 0 ? (raw + 500) ~/ 1000 : -((-raw + 500) ~/ 1000);
  }

  static int lineTax(int amountMinor, int taxRateBps) {
    final raw = amountMinor * taxRateBps;
    return raw >= 0 ? (raw + 5000) ~/ 10000 : -((-raw + 5000) ~/ 10000);
  }

  static BillingTotals totals(Iterable<Json> lines) {
    var sub = 0, tax = 0;
    for (final l in lines.where((l) => l['isDeleted'] != true)) {
      final amount = lineAmount(l.integer('quantityMilli', 1000), l.integer('unitPriceMinor'));
      sub += amount;
      tax += lineTax(amount, l.integer('taxRateBps'));
    }
    return BillingTotals(sub, tax, sub + tax);
  }

  static InvoiceState state(String? status, int totalMinor, int paidMinor, DateTime dueOn, DateTime today) {
    if (status == 'cancelled') return InvoiceState.cancelled;
    if (totalMinor > 0 && paidMinor >= totalMinor) return InvoiceState.paid;
    if ((status ?? 'draft') == 'draft') return InvoiceState.draft;
    if (dueOn.isBefore(today)) return InvoiceState.overdue;
    return paidMinor > 0 ? InvoiceState.partiallyPaid : InvoiceState.sent;
  }

  static String nextNumber(String prefix, int year, Iterable<String> existing) {
    final start = '$prefix-$year-';
    var max = 0;
    for (final n in existing) {
      if (!n.toLowerCase().startsWith(start.toLowerCase())) continue;
      final m = RegExp(r'(\d+)\s*$').firstMatch(n.substring(start.length));
      final v = m == null ? 0 : int.parse(m[1]!);
      if (v > max) max = v;
    }
    return '$start${(max + 1).toString().padLeft(3, '0')}';
  }

  /// Same id as the server's `BillingMath.PaymentTransactionId`, so the income is recorded exactly once.
  static String paymentTransactionId(String paymentId) => const Uuid().v5(Namespace.url.value, 'core360:invoice-payment-tx:$paymentId');
}

/// An invoice with its lines, payments and derived state.
final class InvoiceView {
  InvoiceView(this.invoice, DataSnapshot s, DateTime today)
      : lines = s[EntityType.billingLine].where((l) => l['invoiceId'] == invoice['id']).toList()..sort((a, b) => (a['sortOrder'] as num? ?? 0).compareTo(b['sortOrder'] as num? ?? 0)),
        payments = s[EntityType.invoicePayment].where((p) => p['invoiceId'] == invoice['id']).toList()..sort((a, b) => a.str('receivedOn').compareTo(b.str('receivedOn'))) {
    totals = BillingMath.totals(lines);
    paidMinor = payments.fold<int>(0, (a, p) => a + p.integer('amountMinor'));
    state = BillingMath.state(invoice['status'] as String?, totals.totalMinor, paidMinor, invoice.date('dueOn') ?? today, today);
  }

  final Json invoice;
  final List<Json> lines;
  final List<Json> payments;
  late final BillingTotals totals;
  late final int paidMinor;
  late final InvoiceState state;

  int get dueMinor => totals.totalMinor - paidMinor < 0 ? 0 : totals.totalMinor - paidMinor;

  bool get isOpen => state == InvoiceState.sent || state == InvoiceState.partiallyPaid || state == InvoiceState.overdue;
}

String nextInvoiceNumber(DataSnapshot s, DateTime today) => BillingMath.nextNumber('INV', today.year, s[EntityType.invoice].map((i) => i.str('number')));

String nextQuotationNumber(DataSnapshot s, DateTime today) => BillingMath.nextNumber('QUO', today.year, s[EntityType.quotation].map((q) => q.str('number')));

/// Creates an invoice from an accepted quotation (copying its lines) – after the user confirmed.
Future<Json> invoiceFromQuotation(LocalStore store, DataSnapshot s, Json quotation, int termsDays) async {
  final today = AppTime.today();
  final inv = await store.save(EntityType.invoice, {
    'clientId': quotation['clientId'],
    'projectId': quotation['projectId'],
    'quotationId': quotation['id'],
    'number': nextInvoiceNumber(s, today),
    'issuedOn': AppTime.isoDate(today),
    'dueOn': AppTime.isoDate(today.add(Duration(days: termsDays))),
    'status': 'draft',
    'currency': quotation['currency'] ?? 'INR',
  });
  final lines = s[EntityType.billingLine].where((l) => l['quotationId'] == quotation['id']).toList();
  for (final l in lines) {
    await store.save(EntityType.billingLine, {
      for (final e in l.entries)
        if (!const {'id', 'createdAtUtc', 'updatedAtUtc', 'version', 'quotationId'}.contains(e.key)) e.key: e.value,
      'invoiceId': inv['id'],
    });
  }
  if (quotation['status'] != 'accepted') await store.save(EntityType.quotation, {...quotation, 'status': 'accepted'});
  return inv;
}

/// Creates a one-line draft invoice for a payment milestone and marks the milestone invoiced.
Future<Json> invoiceFromMilestone(LocalStore store, DataSnapshot s, Json milestone, int termsDays) async {
  final today = AppTime.today();
  final inv = await store.save(EntityType.invoice, {
    'clientId': milestone['clientId'],
    'projectId': milestone['projectId'],
    'number': nextInvoiceNumber(s, today),
    'issuedOn': AppTime.isoDate(today),
    'dueOn': AppTime.isoDate(today.add(Duration(days: termsDays))),
    'status': 'draft',
    'currency': 'INR',
  });
  await store.save(EntityType.billingLine, {'invoiceId': inv['id'], 'description': milestone.str('title'), 'quantityMilli': 1000, 'unitPriceMinor': milestone.integer('amountMinor'), 'taxRateBps': 0, 'sortOrder': 0});
  await store.save(EntityType.paymentMilestone, {...milestone, 'status': 'invoiced', 'invoiceId': inv['id']});
  return inv;
}

/// Local hook for payments (server: InvoicePaymentHook): one income transaction per payment, removed with it.
Future<void> syncPaymentTransaction(LocalStore store, Json? previous, Json payment) async {
  final txId = BillingMath.paymentTransactionId(payment['id'] as String);
  final existing = await store.get(EntityType.transaction, txId);
  if (payment['isDeleted'] == true) {
    if (existing != null) await store.remove(EntityType.transaction, txId, runHooks: false);
    return;
  }
  if (existing != null) return;
  final invoice = await store.get(EntityType.invoice, payment['invoiceId'] as String?);
  final client = invoice == null ? null : await store.get(EntityType.client, invoice['clientId'] as String?);
  final received = payment.date('receivedOn') ?? AppTime.today();
  await store.save(EntityType.transaction, {
    'id': txId,
    'transactionType': 'income',
    'status': 'cleared',
    'amountMinor': payment.integer('amountMinor'),
    'currency': invoice?['currency'] ?? 'INR',
    'accountId': payment['accountId'],
    'merchant': client?['name'],
    'occurredAtUtc': AppTime.isoUtc(DateTime.utc(received.year, received.month, received.day, 12)),
    'notes': 'Payment for invoice ${invoice?.str('number') ?? ''}'.trim(),
    'sourceType': 'InvoicePayment',
    'sourceId': payment['id'],
  });
}

/// Freelance overview from local records (same figures as `GET /devdesk/freelance`).
({int outstanding, int overdue, int receivedThisMonth, int pendingMilestones, List<InvoiceView> invoices}) freelanceSummary(DataSnapshot s, DateTime today) {
  final views = [for (final i in s[EntityType.invoice]) InvoiceView(i, s, today)]
    ..sort((a, b) {
      final d = a.invoice.str('dueOn').compareTo(b.invoice.str('dueOn'));
      return d != 0 ? d : a.invoice.str('number').compareTo(b.invoice.str('number'));
    });
  final open = views.where((v) => v.isOpen).toList();
  final monthStart = DateTime(today.year, today.month, 1);
  return (
    outstanding: open.fold(0, (a, v) => a + v.totals.totalMinor - v.paidMinor),
    overdue: open.where((v) => v.state == InvoiceState.overdue).fold(0, (a, v) => a + v.totals.totalMinor - v.paidMinor),
    receivedThisMonth: s[EntityType.invoicePayment].where((p) {
      final d = p.date('receivedOn');
      return d != null && !d.isBefore(monthStart) && !d.isAfter(today);
    }).fold(0, (a, p) => a + p.integer('amountMinor')),
    pendingMilestones: s[EntityType.paymentMilestone].where((m) => (m['status'] ?? 'pending') == 'pending').fold(0, (a, m) => a + m.integer('amountMinor')),
    invoices: views,
  );
}

/// "1.5" → 1500 (thousandths); null when not a number.
int? parseQuantityMilli(String text) {
  final v = double.tryParse(text.trim().replaceAll(',', '.'));
  return v == null ? null : (v * 1000).round();
}

String formatQuantity(int milli) => milli % 1000 == 0 ? '${milli ~/ 1000}' : (milli / 1000).toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');
