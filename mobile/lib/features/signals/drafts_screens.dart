import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/drafts.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../shiftwork/closeout_screen.dart';

final draftRoutes = <RouteBase>[GoRoute(path: '/finance/drafts', builder: (_, _) => const DraftsScreen())];

const paydayChecklistKey = 'payday.checklist';

Future<List<String>> loadPaydayChecklist(WidgetRef ref) async {
  final raw = await ref.read(databaseProvider).getValue(paydayChecklistKey);
  if (raw == null) return Drafts.defaultPaydayChecklist;
  final list = (jsonDecode(raw) as List).cast<String>();
  return list.isEmpty ? Drafts.defaultPaydayChecklist : list;
}

String draftTitle(Json d) {
  final amount = MoneyFmt.format(d.integer('amountMinor'));
  final m = d.strOrNull('merchant');
  return d['direction'] == 'credit' ? '$amount received${m == null ? '' : ' from $m'}' : '$amount paid${m == null ? '' : ' to $m'}';
}

/// Confirm sheet: account, category (suggested), and for food orders an optional meal log. Nothing is posted before "Add".
Future<bool> confirmDraftSheet(BuildContext context, WidgetRef ref, DataSnapshot s, Json draft) async {
  final accounts = s[EntityType.financialAccount].where((a) => a['isArchived'] != true).toList()..sort((a, b) => a.dbl('sortOrder').compareTo(b.dbl('sortOrder')));
  if (accounts.isEmpty) {
    showSnack(context, 'Add an account first', error: true);
    return false;
  }
  final credit = draft['direction'] == 'credit';
  final cats = s[EntityType.financialCategory].where((c) => c['kind'] == (credit ? 'income' : 'expense') && c['isArchived'] != true).toList()..sort((a, b) => a.str('name').compareTo(b.str('name')));
  String account = CloseOut.defaultAccount(s)?.id ?? accounts.first.id;
  String? category = Drafts.suggestCategory(s, draft);
  var meal = draft['kind'] == 'foodDelivery';
  final checklist = await loadPaydayChecklist(ref);
  if (!context.mounted) return false;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(c).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(draftTitle(draft), style: Theme.of(c).textTheme.titleMedium),
          Text(DateFmt.relative(draft.utc('occurredAtUtc')!), style: Theme.of(c).textTheme.bodySmall),
          const SizedBox(height: Spacing.md),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: account,
            decoration: const InputDecoration(labelText: 'Account'),
            items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.str('name'), overflow: TextOverflow.ellipsis))],
            onChanged: (v) => set(() => account = v ?? account),
          ),
          DropdownButtonFormField<String?>(
            isExpanded: true,
            initialValue: cats.any((x) => x.id == category) ? category : null,
            decoration: const InputDecoration(labelText: 'Category'),
            items: [const DropdownMenuItem<String?>(value: null, child: Text('Uncategorised')), for (final x in cats) DropdownMenuItem<String?>(value: x.id, child: Text(x.str('name'), overflow: TextOverflow.ellipsis))],
            onChanged: (v) => set(() => category = v),
          ),
          if (draft['kind'] == 'foodDelivery')
            CheckboxListTile(contentPadding: EdgeInsets.zero, value: meal, onChanged: (v) => set(() => meal = v ?? false), title: const Text('Also log this as a meal')),
          if (Drafts.isPayday(draft)) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Looks like payday – a payday checklist task will be added.')),
          const SizedBox(height: Spacing.md),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(credit ? 'Add income' : 'Add expense')),
        ]),
      ),
    ),
  );
  if (ok != true) return false;
  await Drafts.confirm(ref.read(localStoreProvider), draft, accountId: account, categoryId: category, logMeal: meal, paydayChecklist: checklist);
  return true;
}

class DraftTile extends ConsumerWidget {
  const DraftTile({super.key, required this.draft, required this.snapshot});

  final Json draft;
  final DataSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(draft['kind'] == 'foodDelivery' ? Icons.delivery_dining_outlined : draft['direction'] == 'credit' ? Icons.south_west : Icons.north_east),
        title: Text(draftTitle(draft)),
        subtitle: Text(DateFmt.relative(draft.utc('occurredAtUtc')!)),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(tooltip: 'Ignore', icon: const Icon(Icons.close), onPressed: () => Drafts.dismiss(ref.read(localStoreProvider), draft)),
          IconButton.filledTonal(
            tooltip: 'Add',
            icon: const Icon(Icons.check),
            onPressed: () async {
              if (await confirmDraftSheet(context, ref, snapshot, draft) && context.mounted) showSnack(context, 'Added');
            },
          ),
        ]),
      );
}

class DraftsScreen extends ConsumerWidget {
  const DraftsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Payment drafts')),
      body: AsyncBody(
        value: snapshot,
        builder: (s) {
          final pending = Drafts.pending(s);
          final done = s[EntityType.transactionDraft].where((d) => d['status'] != 'pending').toList()..sort((a, b) => b.str('occurredAtUtc').compareTo(a.str('occurredAtUtc')));
          if (pending.isEmpty && done.isEmpty) {
            return const EmptyState(icon: Icons.receipt_long_outlined, title: 'No payment drafts', message: 'Turn on payment capture in Settings → Passive signals. Payments appear here for you to confirm.');
          }
          return ListView(padding: Spacing.page, children: [
            const Text('Captured from your payment app notifications. Nothing is added to your accounts until you confirm it.'),
            SectionHeader('Waiting (${pending.length})'),
            if (pending.isEmpty) const Text('All caught up.'),
            for (final d in pending) DraftTile(draft: d, snapshot: s),
            if (done.isNotEmpty) ...[
              const SectionHeader('Recent'),
              for (final d in done.take(20))
                ListTile(contentPadding: EdgeInsets.zero, dense: true, title: Text(draftTitle(d)), subtitle: Text(DateFmt.relative(d.utc('occurredAtUtc')!)), trailing: Pill(d.str('status').humanized)),
            ],
          ]);
        },
      ),
    );
  }
}

/// Close-out section: pending drafts to confirm or ignore.
Widget? draftsCloseOutSection(BuildContext context, WidgetRef ref, DataSnapshot s, DateTime date) {
  final pending = Drafts.pending(s);
  if (pending.isEmpty) return null;
  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    SectionHeader('Payments to confirm (${pending.length})', icon: Icons.receipt_long_outlined),
    for (final d in pending.take(8)) DraftTile(draft: d, snapshot: s),
    if (pending.length > 8) TextButton(onPressed: () => context.push('/finance/drafts'), child: const Text('See all')),
  ]);
}

/// Edit the payday checklist (one item per line).
Future<void> editPaydayChecklist(BuildContext context, WidgetRef ref) async {
  final controller = TextEditingController(text: (await loadPaydayChecklist(ref)).join('\n'));
  if (!context.mounted) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Payday checklist'),
      content: TextField(controller: controller, maxLines: 8, decoration: const InputDecoration(helperText: 'One step per line')),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save'))],
    ),
  );
  if (ok == true) {
    final items = controller.text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    await ref.read(databaseProvider).setValue(paydayChecklistKey, jsonEncode(items));
  }
  controller.dispose();
}
