import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/db/local_store.dart';
import '../../core/domain/billing.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/markdown_view.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import 'incident_screens.dart';
import '../reports/report_exports.dart';

final freelanceRoutes = <RouteBase>[
  GoRoute(path: '/dev/freelance', builder: (_, _) => const FreelanceScreen()),
  GoRoute(path: '/dev/clients/:id', builder: (_, s) => ClientScreen(id: s.pathParameters['id']!)),
  GoRoute(path: '/dev/invoices/:id', builder: (_, s) => BillingDocScreen(id: s.pathParameters['id']!, invoice: true)),
  GoRoute(path: '/dev/quotations/:id', builder: (_, s) => BillingDocScreen(id: s.pathParameters['id']!, invoice: false)),
];

Color invoiceStateColor(InvoiceState s) => switch (s) {
      InvoiceState.paid => AppColors.success,
      InvoiceState.overdue => AppColors.danger,
      InvoiceState.partiallyPaid => AppColors.warning,
      InvoiceState.sent => AppColors.info,
      _ => AppColors.mutedLight,
    };

int _terms(DataSnapshot s, String? clientId) => s[EntityType.client].where((c) => c.id == clientId).firstOrNull?.intOrNull('paymentTermsDays') ?? 15;

Json newInvoice(DataSnapshot s, {String? clientId, String? projectId}) {
  final today = AppTime.today();
  return {
    'clientId': ?clientId,
    'projectId': ?projectId,
    'number': nextInvoiceNumber(s, today),
    'issuedOn': AppTime.isoDate(today),
    'dueOn': AppTime.isoDate(today.add(Duration(days: _terms(s, clientId)))),
    'status': 'draft',
  };
}

Json newQuotation(DataSnapshot s, {String? clientId, String? projectId}) {
  final today = AppTime.today();
  return {'clientId': ?clientId, 'projectId': ?projectId, 'number': nextQuotationNumber(s, today), 'issuedOn': AppTime.isoDate(today), 'validUntil': AppTime.isoDate(today.add(const Duration(days: 30))), 'status': 'draft'};
}

class InvoiceTile extends StatelessWidget {
  const InvoiceTile({super.key, required this.view, required this.snapshot});

  final InvoiceView view;
  final DataSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final client = snapshot[EntityType.client].where((c) => c.id == view.invoice['clientId']).firstOrNull;
    return RecordTile(
      leading: Icon(Icons.receipt_long_outlined, color: invoiceStateColor(view.state)),
      title: '${view.invoice.str('number')} · ${client?.str('name') ?? 'Client'}',
      subtitle: [
        invoiceStateLabels[view.state]!,
        MoneyFmt.format(view.totals.totalMinor),
        if (view.isOpen) 'due ${MoneyFmt.format(view.dueMinor)} by ${DateFmt.shortDate(view.invoice.date('dueOn')!)}',
      ].join(' · '),
      onTap: () => context.push('/dev/invoices/${view.invoice.id}'),
    );
  }
}

class FreelanceScreen extends ConsumerWidget {
  const FreelanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    final c = context.accentOf(AppModule.dev);
    return Scaffold(
      appBar: AppBar(title: const Text('Freelance')),
      floatingActionButton: snap.value == null
          ? null
          : PopupMenuButton<String>(
              tooltip: 'New',
              onSelected: (v) => switch (v) {
                'client' => openEditor(context, EntityType.client),
                'quotation' => openEditor(context, EntityType.quotation, initial: newQuotation(snap.value!)),
                'milestone' => openEditor(context, EntityType.paymentMilestone),
                _ => openEditor(context, EntityType.invoice, initial: newInvoice(snap.value!)),
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'client', child: Text('Client')),
                PopupMenuItem(value: 'quotation', child: Text('Quotation')),
                PopupMenuItem(value: 'invoice', child: Text('Invoice')),
                PopupMenuItem(value: 'milestone', child: Text('Payment milestone')),
              ],
              child: FloatingActionButton(onPressed: null, backgroundColor: c, foregroundColor: context.onAccent, child: const Icon(Icons.add)),
            ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          if (s[EntityType.client].isEmpty) {
            return EmptyState(
              icon: Icons.handshake_outlined,
              title: 'Freelance workspace',
              message: 'Clients, quotations, invoices with GST, payment milestones and payments. Recording a payment adds the income to FinTrack once – never twice.',
              actionLabel: 'Add client',
              onAction: () => openEditor(context, EntityType.client),
            );
          }
          final sum = freelanceSummary(s, AppTime.today());
          final quotes = s[EntityType.quotation].toList()..sort((a, b) => b.str('issuedOn').compareTo(a.str('issuedOn')));
          final milestones = s[EntityType.paymentMilestone].where((m) => (m['status'] ?? 'pending') == 'pending').toList()..sort((a, b) => (a['dueOn'] as String? ?? '9').compareTo(b['dueOn'] as String? ?? '9'));
          final clients = s[EntityType.client].toList()..sort((a, b) => a.str('name').compareTo(b.str('name')));
          return ListView(padding: Spacing.page, children: [
            StatGrid(children: [
              StatTile(label: 'Outstanding', value: MoneyFmt.format(sum.outstanding), icon: Icons.hourglass_top_rounded, color: c, caption: sum.overdue > 0 ? '${MoneyFmt.format(sum.overdue)} overdue' : 'Nothing overdue'),
              StatTile(label: 'Received this month', value: MoneyFmt.format(sum.receivedThisMonth), icon: Icons.south_west_rounded, color: AppColors.success, caption: 'Pending milestones ${MoneyFmt.format(sum.pendingMilestones)}'),
            ]),
            const SectionHeader('Invoices'),
            if (sum.invoices.isEmpty) Text('No invoices yet.', style: Theme.of(context).textTheme.bodySmall),
            for (final v in [...sum.invoices.where((v) => v.isOpen), ...sum.invoices.where((v) => !v.isOpen).toList().reversed].take(20)) InvoiceTile(view: v, snapshot: s),
            if (milestones.isNotEmpty) ...[
              const SectionHeader('Pending milestones'),
              for (final m in milestones) MilestoneTile(milestone: m, snapshot: s),
            ],
            if (quotes.isNotEmpty) ...[
              const SectionHeader('Quotations'),
              for (final q in quotes.take(10))
                RecordTile(
                  leading: const Icon(Icons.request_quote_outlined),
                  title: '${q.str('number')}${q.strOrNull('title') == null ? '' : ' · ${q.str('title')}'}',
                  subtitle: '${q.str('status', 'draft').capitalized} · ${MoneyFmt.format(BillingMath.totals(s[EntityType.billingLine].where((l) => l['quotationId'] == q.id)).totalMinor)}',
                  onTap: () => context.push('/dev/quotations/${q.id}'),
                ),
            ],
            const SectionHeader('Clients'),
            for (final cl in clients)
              RecordTile(
                leading: CircleAvatar(radius: 16, child: Text(cl.str('name').isEmpty ? '?' : cl.str('name')[0].toUpperCase())),
                title: cl.str('name'),
                subtitle: [
                  if (cl.strOrNull('companyName') != null) cl.str('companyName'),
                  '${s[EntityType.project].where((p) => p['clientId'] == cl.id).length} project(s)',
                  () {
                    final owed = sum.invoices.where((v) => v.invoice['clientId'] == cl.id && v.isOpen).fold(0, (a, v) => a + v.dueMinor);
                    return owed == 0 ? 'nothing owed' : 'owes ${MoneyFmt.format(owed)}';
                  }(),
                ].join(' · '),
                onTap: () => context.push('/dev/clients/${cl.id}'),
              ),
            const SizedBox(height: 80),
          ]);
        },
      ),
    );
  }
}

class MilestoneTile extends ConsumerWidget {
  const MilestoneTile({super.key, required this.milestone, required this.snapshot});

  final Json milestone;
  final DataSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = milestone;
    final pending = (m['status'] ?? 'pending') == 'pending';
    return RecordTile(
      leading: Icon(pending ? Icons.flag_outlined : Icons.check_circle_outline, color: pending ? context.accentOf(AppModule.dev) : AppColors.success),
      title: m.str('title'),
      subtitle: [MoneyFmt.format(m.integer('amountMinor')), (m['status'] as String? ?? 'pending').capitalized, if (m.date('dueOn') != null) 'due ${DateFmt.shortDate(m.date('dueOn')!)}'].join(' · '),
      trailing: pending
          ? TextButton(
              onPressed: () async {
                if (!await confirmDestructive(context, title: 'Create an invoice?', message: 'A draft invoice for ${MoneyFmt.format(m.integer('amountMinor'))} is created and the milestone is marked invoiced.', confirm: 'Create')) return;
                final inv = await invoiceFromMilestone(ref.read(localStoreProvider), snapshot, m, _terms(snapshot, m['clientId'] as String?));
                if (context.mounted) context.push('/dev/invoices/${inv['id']}');
              },
              child: const Text('Invoice'),
            )
          : m['invoiceId'] == null
              ? null
              : TextButton(onPressed: () => context.push('/dev/invoices/${m['invoiceId']}'), child: const Text('Open')),
      onTap: () => openEditor(context, EntityType.paymentMilestone, id: m.id),
    );
  }
}

class ClientScreen extends ConsumerWidget {
  const ClientScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = ref.watch(entityProvider((EntityType.client, id)));
    final s = ref.watch(snapshotProvider).value;
    return Scaffold(
      appBar: AppBar(title: Text(client.value?.str('name') ?? 'Client'), actions: [
        IconButton(tooltip: 'Edit client', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.client, id: id)),
      ]),
      body: AsyncBody(
        value: client,
        builder: (cl) {
          if (cl == null || s == null) return const EmptyState(icon: Icons.delete_outline, title: 'This client was deleted');
          final text = Theme.of(context).textTheme;
          final views = freelanceSummary(s, AppTime.today()).invoices.where((v) => v.invoice['clientId'] == id).toList();
          final projects = s[EntityType.project].where((p) => p['clientId'] == id).toList();
          final infra = s[EntityType.infraAsset].where((a) => a['clientId'] == id).toList();
          final milestones = s[EntityType.paymentMilestone].where((m) => m['clientId'] == id).toList();
          final quotes = s[EntityType.quotation].where((q) => q['clientId'] == id).toList();
          final billed = views.where((v) => v.state != InvoiceState.cancelled && v.state != InvoiceState.draft).fold(0, (a, v) => a + v.totals.totalMinor);
          final received = views.fold(0, (a, v) => a + v.paidMinor);
          return ListView(padding: Spacing.page, children: [
            Text([if (cl.strOrNull('companyName') != null) cl.str('companyName'), if (cl.strOrNull('email') != null) cl.str('email'), if (cl.strOrNull('phone') != null) cl.str('phone')].join(' · '), style: text.bodySmall),
            if (cl.strOrNull('taxId') != null) Text('Tax ID ${cl.str('taxId')}', style: text.bodySmall),
            const SizedBox(height: Spacing.md),
            StatGrid(children: [
              StatTile(label: 'Billed', value: MoneyFmt.format(billed), icon: Icons.receipt_long_outlined, color: context.accentOf(AppModule.dev), caption: '${views.length} invoice(s)'),
              StatTile(label: 'Received', value: MoneyFmt.format(received), icon: Icons.south_west_rounded, color: AppColors.success, caption: 'Owes ${MoneyFmt.format(views.where((v) => v.isOpen).fold(0, (a, v) => a + v.dueMinor))}'),
            ]),
            ClientLog(clientId: id, snapshot: s, projectId: projects.firstOrNull?.id),
            SectionHeader('Invoices', action: 'New', onAction: () => openEditor(context, EntityType.invoice, initial: newInvoice(s, clientId: id, projectId: projects.firstOrNull?.id))),
            for (final v in views.reversed) InvoiceTile(view: v, snapshot: s),
            SectionHeader('Quotations', action: 'New', onAction: () => openEditor(context, EntityType.quotation, initial: newQuotation(s, clientId: id, projectId: projects.firstOrNull?.id))),
            for (final q in quotes) RecordTile(leading: const Icon(Icons.request_quote_outlined), title: q.str('number'), subtitle: q.str('status', 'draft').capitalized, onTap: () => context.push('/dev/quotations/${q.id}')),
            SectionHeader('Payment milestones', action: 'Add', onAction: () => openEditor(context, EntityType.paymentMilestone, initial: {'clientId': id, 'projectId': projects.firstOrNull?.id})),
            for (final m in milestones) MilestoneTile(milestone: m, snapshot: s),
            const SectionHeader('Projects'),
            if (projects.isEmpty) Text('Link a project to this client in the project editor.', style: text.bodySmall),
            for (final p in projects) RecordTile(leading: const Icon(Icons.folder_outlined), title: p.str('name'), subtitle: (p['status'] as String? ?? '').capitalized, onTap: () => context.push('/dev/projects/${p.id}')),
            if (infra.isNotEmpty) ...[
              const SectionHeader('Hosting & renewals for this client'),
              for (final a in infra) RecordTile(leading: const Icon(Icons.dns_outlined), title: a.str('name'), subtitle: a.date('renewalDate') == null ? a.str('kind') : 'renews ${DateFmt.date(a.date('renewalDate')!)}', onTap: () => context.push('/dev/infra/${a.id}')),
            ],
            if (cl.strOrNull('maintenanceTerms') != null) ...[const SectionHeader('Maintenance & responsibilities'), MarkdownView(text: cl.str('maintenanceTerms'))],
            const SizedBox(height: 40),
          ]);
        },
      ),
    );
  }
}

/// Invoice or quotation: lines, totals, actions (send, record payment, convert, PDF).
class BillingDocScreen extends ConsumerWidget {
  const BillingDocScreen({super.key, required this.id, required this.invoice});

  final String id;
  final bool invoice;

  EntityType get _type => invoice ? EntityType.invoice : EntityType.quotation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(entityProvider((_type, id)));
    final s = ref.watch(snapshotProvider).value;
    final store = ref.read(localStoreProvider);
    return Scaffold(
      appBar: AppBar(title: Text(doc.value?.str('number') ?? (invoice ? 'Invoice' : 'Quotation')), actions: [
        if (doc.value != null && s != null)
          IconButton(tooltip: 'Share as PDF', icon: const Icon(Icons.picture_as_pdf_outlined), onPressed: () async => saveAndShare(await billingPdf(doc.value!, s, invoice: invoice), '${doc.value!.str('number')}.pdf', 'application/pdf')),
        IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, _type, id: id)),
      ]),
      body: AsyncBody(
        value: doc,
        builder: (d) {
          if (d == null || s == null) return const EmptyState(icon: Icons.delete_outline, title: 'This document was deleted');
          final text = Theme.of(context).textTheme;
          final client = s[EntityType.client].where((c) => c.id == d['clientId']).firstOrNull;
          final lines = s[EntityType.billingLine].where((l) => l[invoice ? 'invoiceId' : 'quotationId'] == id).toList()..sort((a, b) => (a['sortOrder'] as num? ?? 0).compareTo(b['sortOrder'] as num? ?? 0));
          final totals = BillingMath.totals(lines);
          final view = invoice ? InvoiceView(d, s, AppTime.today()) : null;
          final status = d.str('status', 'draft');
          final editable = invoice ? status == 'draft' : status == 'draft' || status == 'sent';
          return ListView(padding: Spacing.page, children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              if (view != null) Pill(invoiceStateLabels[view.state]!, color: invoiceStateColor(view.state)) else Pill(status.capitalized),
              if (client != null) ActionChip(label: Text(client.str('name')), onPressed: () => context.push('/dev/clients/${client.id}')),
              Pill('Issued ${DateFmt.date(d.date('issuedOn')!)}'),
              if (invoice) Pill('Due ${DateFmt.date(d.date('dueOn')!)}') else if (d.date('validUntil') != null) Pill('Valid until ${DateFmt.date(d.date('validUntil')!)}'),
            ]),
            SectionHeader('Lines', action: editable ? 'Add' : null, onAction: () => openEditor(context, EntityType.billingLine, initial: {invoice ? 'invoiceId' : 'quotationId': id, 'sortOrder': lines.length})),
            if (lines.isEmpty) Text('Add the work, hours or items to bill.', style: text.bodySmall),
            for (final l in lines)
              RecordTile(
                title: l.str('description'),
                subtitle: '${formatQuantity(l.integer('quantityMilli', 1000))} × ${MoneyFmt.format(l.integer('unitPriceMinor'))}${l.integer('taxRateBps') > 0 ? ' + ${l.integer('taxRateBps') / 100}% tax' : ''}',
                trailing: Text(MoneyFmt.format(BillingMath.lineAmount(l.integer('quantityMilli', 1000), l.integer('unitPriceMinor')))),
                onTap: editable ? () => openEditor(context, EntityType.billingLine, id: l.id) : null,
              ),
            const Divider(),
            for (final (label, v) in [('Subtotal', totals.subtotalMinor), ('Tax', totals.taxMinor), ('Total', totals.totalMinor), if (view != null) ('Paid', view.paidMinor), if (view != null) ('Due', view.dueMinor)])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [Expanded(child: Text(label, style: label == 'Total' || label == 'Due' ? text.titleSmall : null)), Text(MoneyFmt.format(v), style: label == 'Total' || label == 'Due' ? text.titleSmall : null)]),
              ),
            const SizedBox(height: Spacing.md),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (status == 'draft' && lines.isNotEmpty) FilledButton.icon(onPressed: () => store.save(_type, {...d, 'status': 'sent'}), icon: const Icon(Icons.send_rounded), label: const Text('Mark as sent')),
              if (view != null && view.isOpen) FilledButton.tonalIcon(onPressed: () => recordPaymentDialog(context, store, s, view), icon: const Icon(Icons.payments_outlined), label: const Text('Record payment')),
              if (!invoice && (status == 'sent' || status == 'accepted') && !s[EntityType.invoice].any((i) => i['quotationId'] == id))
                OutlinedButton.icon(
                  onPressed: () async {
                    if (!await confirmDestructive(context, title: 'Create an invoice from this quotation?', message: 'The lines are copied to a new draft invoice and the quotation is marked accepted.', confirm: 'Create')) return;
                    final inv = await invoiceFromQuotation(store, s, d, _terms(s, d['clientId'] as String?));
                    if (context.mounted) context.push('/dev/invoices/${inv['id']}');
                  },
                  icon: const Icon(Icons.receipt_long_outlined),
                  label: const Text('Convert to invoice'),
                ),
              if (!invoice && status == 'sent') ...[
                TextButton(onPressed: () => store.save(_type, {...d, 'status': 'accepted'}), child: const Text('Accepted')),
                TextButton(onPressed: () => store.save(_type, {...d, 'status': 'rejected'}), child: const Text('Rejected')),
              ],
              if (view != null && view.payments.isEmpty && status != 'cancelled')
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: context.dangerText),
                  onPressed: () async {
                    if (await confirmDestructive(context, title: 'Cancel this invoice?', message: 'It stays in your records as cancelled.', confirm: 'Cancel invoice')) await store.save(_type, {...d, 'status': 'cancelled'});
                  },
                  child: const Text('Cancel invoice'),
                ),
            ]),
            if (view != null && view.payments.isNotEmpty) ...[
              const SectionHeader('Payments'),
              for (final p in view.payments)
                RecordTile(
                  leading: const Icon(Icons.south_west_rounded, color: AppColors.success),
                  title: MoneyFmt.format(p.integer('amountMinor')),
                  subtitle: [DateFmt.date(p.date('receivedOn')!), if (p.strOrNull('method') != null) p.str('method'), if (p.strOrNull('reference') != null) p.str('reference'), 'in FinTrack'].join(' · '),
                  trailing: IconButton(
                    tooltip: 'Remove payment',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      if (await confirmDestructive(context, title: 'Remove this payment?', message: 'Its income entry in FinTrack is removed too.')) await store.remove(EntityType.invoicePayment, p.id);
                    },
                  ),
                ),
            ],
            if ((d.strOrNull('terms') ?? d.strOrNull('notes')) != null) ...[const SectionHeader('Terms & notes'), MarkdownView(text: d.strOrNull('terms') ?? d.str('notes'))],
            const SizedBox(height: 40),
          ]);
        },
      ),
    );
  }
}

/// Records money received: amount defaults to what is due and may not exceed it; the income goes to FinTrack once.
Future<void> recordPaymentDialog(BuildContext context, LocalStore store, DataSnapshot s, InvoiceView view) async {
  final accounts = s[EntityType.financialAccount].where((a) => a['isArchived'] != true).toList();
  if (accounts.isEmpty) {
    showSnack(context, 'Add a FinTrack account first – the payment is recorded as income in it', error: true);
    return;
  }
  final amount = TextEditingController(text: MoneyFmt.toInput(view.dueMinor));
  final method = TextEditingController(text: 'Bank transfer');
  final reference = TextEditingController();
  var accountId = accounts.first.id;
  String? error;
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, setState) => AlertDialog(
        title: Text('Payment for ${view.invoice.str('number')}'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'Amount received', errorText: error, helperText: 'Due ${MoneyFmt.format(view.dueMinor)}')),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: accountId,
              decoration: const InputDecoration(labelText: 'Received in'),
              items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.str('name'), overflow: TextOverflow.ellipsis))],
              onChanged: (v) => accountId = v ?? accountId,
            ),
            TextField(controller: method, decoration: const InputDecoration(labelText: 'Method')),
            TextField(controller: reference, decoration: const InputDecoration(labelText: 'Reference (UTR, cheque no.)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final minor = MoneyFmt.parse(amount.text);
              if (minor == null || minor <= 0) {
                setState(() => error = 'Enter an amount');
              } else if (minor > view.dueMinor) {
                setState(() => error = 'More than the amount due');
              } else {
                Navigator.pop(d, true);
              }
            },
            child: const Text('Record'),
          ),
        ],
      ),
    ),
  );
  final minor = MoneyFmt.parse(amount.text);
  final m = method.text.trim(), ref = reference.text.trim();
  disposeAfterDialog([amount, method, reference]);
  if (ok != true || minor == null) return;
  await store.save(EntityType.invoicePayment, {
    'invoiceId': view.invoice.id,
    'amountMinor': minor,
    'receivedOn': AppTime.isoDate(AppTime.today()),
    'accountId': accountId,
    if (m.isNotEmpty) 'method': m,
    if (ref.isNotEmpty) 'reference': ref,
  });
  if (context.mounted) showSnack(context, 'Payment recorded – added to FinTrack income');
}

/// A simple, printable invoice / quotation PDF. The built-in PDF font has no ₹ glyph, so amounts use "Rs.".
Future<Uint8List> billingPdf(Json doc, DataSnapshot s, {required bool invoice}) async {
  String money(int v) => MoneyFmt.format(v).replaceAll('₹', 'Rs. ');
  final client = s[EntityType.client].where((c) => c.id == doc['clientId']).firstOrNull;
  final lines = s[EntityType.billingLine].where((l) => l[invoice ? 'invoiceId' : 'quotationId'] == doc['id']).toList()..sort((a, b) => (a['sortOrder'] as num? ?? 0).compareTo(b['sortOrder'] as num? ?? 0));
  final totals = BillingMath.totals(lines);
  final view = invoice ? InvoiceView(doc, s, AppTime.today()) : null;
  final pdf = pw.Document();
  pdf.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    build: (_) => [
      pw.Text(invoice ? 'INVOICE' : 'QUOTATION', style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#0D9488'))),
      pw.SizedBox(height: 4),
      pw.Text('${doc['number']}  ·  Issued ${doc['issuedOn']}${invoice ? '  ·  Due ${doc['dueOn']}' : doc['validUntil'] == null ? '' : '  ·  Valid until ${doc['validUntil']}'}'),
      pw.SizedBox(height: 16),
      pw.Text('Bill to', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
      pw.Text(client?.str('companyName') ?? client?.str('name') ?? ''),
      if (client?.strOrNull('companyName') != null) pw.Text(client!.str('name')),
      if (client?.strOrNull('address') != null) pw.Text(client!.str('address')),
      if (client?.strOrNull('taxId') != null) pw.Text('Tax ID: ${client!.str('taxId')}'),
      pw.SizedBox(height: 16),
      pw.TableHelper.fromTextArray(
        headers: ['Description', 'Qty', 'Rate', 'Tax', 'Amount'],
        data: [
          for (final l in lines)
            [
              l.str('description'),
              formatQuantity(l.integer('quantityMilli', 1000)),
              money(l.integer('unitPriceMinor')),
              l.integer('taxRateBps') == 0 ? '-' : '${l.integer('taxRateBps') / 100}%',
              money(BillingMath.lineAmount(l.integer('quantityMilli', 1000), l.integer('unitPriceMinor'))),
            ],
        ],
        cellAlignments: {1: pw.Alignment.centerRight, 2: pw.Alignment.centerRight, 3: pw.Alignment.centerRight, 4: pw.Alignment.centerRight},
      ),
      pw.SizedBox(height: 12),
      pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Text('Subtotal  ${money(totals.subtotalMinor)}'),
          pw.Text('Tax  ${money(totals.taxMinor)}'),
          pw.Text('Total  ${money(totals.totalMinor)}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 14)),
          if (view != null && view.paidMinor > 0) ...[pw.Text('Paid  ${money(view.paidMinor)}'), pw.Text('Due  ${money(view.dueMinor)}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold))],
        ]),
      ),
      if ((doc['terms'] ?? doc['notes']) is String) ...[pw.SizedBox(height: 16), pw.Text('Terms & notes', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)), pw.Text((doc['terms'] ?? doc['notes']) as String)],
    ],
  ));
  return pdf.save();
}
