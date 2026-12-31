import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/invest.dart';
import '../../core/domain/invest_import.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/file_import.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';

const _tradeFields = [
  ImportField.date, ImportField.type, ImportField.symbol, ImportField.isin, ImportField.name, ImportField.exchange, ImportField.schemeCode,
  ImportField.quantity, ImportField.price, ImportField.amount, ImportField.charges, ImportField.reference,
];

const _holdingFields = [ImportField.symbol, ImportField.isin, ImportField.name, ImportField.exchange, ImportField.schemeCode, ImportField.quantity, ImportField.avgPrice];

const _reconLabels = {
  ReconStatus.match: 'Matches',
  ReconStatus.quantityDiffers: 'Quantity differs',
  ReconStatus.notInCore360: 'Missing in Core360',
  ReconStatus.notInStatement: 'Not in the statement',
};

/// Missing-column problems for the selected mode; empty when the file can be read.
List<String> missingColumns(Map<ImportField, int> cols, {required bool holdings}) => [
      if (!cols.keys.any((f) => const {ImportField.symbol, ImportField.isin, ImportField.name, ImportField.schemeCode}.contains(f))) 'a symbol, ISIN, scheme code or name column',
      if (!cols.containsKey(ImportField.quantity)) 'a quantity column',
      if (!holdings && !cols.containsKey(ImportField.date)) 'a date column',
      if (!holdings && !cols.containsKey(ImportField.amount) && !cols.containsKey(ImportField.price)) 'an amount or price column',
    ];

/// Import trades from a broker / registrar CSV or Excel export, or check holdings against a statement.
class InvestImportScreen extends ConsumerStatefulWidget {
  const InvestImportScreen({super.key});

  @override
  ConsumerState<InvestImportScreen> createState() => _InvestImportScreenState();
}

class _InvestImportScreenState extends ConsumerState<InvestImportScreen> {
  bool _holdings = false;
  String? _accountId;
  String? _fileName;
  List<List<String>> _table = const [];
  int _headerRow = 0;
  Map<ImportField, int> _cols = {};
  ImportPlan? _plan;
  List<ReconLine>? _recon;
  bool _mirrorCash = false;
  String? _cashAccountId;
  bool _busy = false;

  void _load(List<List<String>> table, String name) {
    final header = findHeaderRow(table);
    setState(() {
      _table = table;
      _fileName = name;
      _headerRow = header;
      _cols = table.isEmpty ? {} : detectColumns(table[header]);
    });
    _replan();
  }

  void _replan() {
    final s = ref.read(snapshotProvider).value;
    if (s == null || _accountId == null || _table.isEmpty || missingColumns(_cols, holdings: _holdings).isNotEmpty) {
      setState(() {
        _plan = null;
        _recon = null;
      });
      return;
    }
    setState(() {
      if (_holdings) {
        _recon = reconcileHoldings(_table, _headerRow, _cols, s, _accountId!);
        _plan = null;
      } else {
        _plan = planTradeImport(_table, _headerRow, _cols, s, _accountId!);
        _recon = null;
      }
    });
  }

  Future<void> _pickFile() async {
    final PlatformFile? f;
    try {
      f = await pickImportFile(const ['csv', 'txt', 'xlsx']);
    } on FormatException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
      return;
    }
    if (f == null) return;
    final bytes = await f.readAsBytes();
    try {
      final table = f.name.toLowerCase().endsWith('.xlsx') ? tableFromExcel(bytes) : parseCsv(utf8.decode(bytes, allowMalformed: true));
      if (!mounted) return;
      if (table.length < 2) {
        showSnack(context, 'No data rows found in ${f.name}', error: true);
        return;
      }
      _load(table, f.name);
    } on Object {
      if (mounted) showSnack(context, 'Could not read ${f.name}. Export it as CSV or .xlsx (password-protected PDF statements cannot be read).', error: true);
    }
  }

  Future<void> _paste() async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paste CSV'),
        content: TextField(controller: controller, maxLines: 10, decoration: const InputDecoration(hintText: 'Header row first, one trade per line')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Use')),
        ],
      ),
    );
    disposeAfterDialog([controller]);
    if (text == null || text.trim().isEmpty) return;
    final table = parseCsv(text);
    if (table.length < 2 && mounted) {
      showSnack(context, 'Paste a header row and at least one data row', error: true);
      return;
    }
    _load(table, 'Pasted text');
  }

  Future<void> _import() async {
    final plan = _plan;
    if (plan == null || plan.toImport.isEmpty) return;
    final ok = await confirmDestructive(
      context,
      title: 'Import ${plan.toImport.length} transaction(s)?',
      message: [
        if (plan.newInstruments.isNotEmpty) '${plan.toImport.map((r) => r.instrumentKey).where(plan.newInstruments.containsKey).toSet().length} new instrument(s) will be created.',
        _mirrorCash && _cashAccountId != null ? 'Cash movements will be recorded in FinTrack.' : 'No FinTrack cash movements will be recorded.',
        'Imported transactions can be edited or deleted afterwards.',
      ].join(' '),
      confirm: 'Import',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      final r = await applyImport(ref.read(localStoreProvider), plan, cashAccountId: _mirrorCash ? _cashAccountId : null);
      if (!mounted) return;
      showSnack(context, 'Imported ${r.saved} transaction(s)${r.instruments > 0 ? ' and ${r.instruments} instrument(s)' : ''}');
      await Future<void>.delayed(const Duration(milliseconds: 400)); // let the snapshot refresh before re-planning
      _replan();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Import & reconcile')),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final accounts = s[EntityType.investmentAccount].where((a) => a['isArchived'] != true).toList();
          if (accounts.isEmpty) {
            return EmptyState(icon: Icons.account_balance_outlined, title: 'Add an investment account first', message: 'Imports and checks belong to one broker account or folio.', actionLabel: 'Back', onAction: () => Navigator.pop(context));
          }
          _accountId ??= accounts.length == 1 ? accounts.first.id : null;
          final missing = _table.isEmpty ? const <String>[] : missingColumns(_cols, holdings: _holdings);
          return ListView(padding: Spacing.page, children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Import trades'), icon: Icon(Icons.upload_file_outlined)),
                ButtonSegment(value: true, label: Text('Check holdings'), icon: Icon(Icons.fact_check_outlined)),
              ],
              selected: {_holdings},
              onSelectionChanged: (v) {
                _holdings = v.first;
                if (_table.isNotEmpty) _cols = detectColumns(_table[_headerRow]);
                _replan();
              },
            ),
            const SizedBox(height: Spacing.md),
            Text(
              _holdings
                  ? 'Compare a holdings statement (broker holdings export or CAS converted to CSV/Excel) with the holdings Core360 calculates from your transactions. Nothing is changed.'
                  : 'Import a tradebook or transaction export (CSV or .xlsx). Rows that cannot be read, would sell more than you held, or were already recorded are listed and not imported.',
              style: text.bodySmall,
            ),
            const SizedBox(height: Spacing.md),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _accountId,
              decoration: const InputDecoration(labelText: 'Account / folio'),
              items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.str('name'), overflow: TextOverflow.ellipsis))],
              onChanged: (v) {
                _accountId = v;
                _cashAccountId ??= s.byId(EntityType.investmentAccount, v)?['cashAccountId'] as String?;
                _replan();
              },
            ),
            const SizedBox(height: Spacing.md),
            Wrap(spacing: Spacing.sm, runSpacing: Spacing.sm, children: [
              FilledButton.icon(onPressed: _pickFile, icon: const Icon(Icons.folder_open_outlined), label: const Text('Choose file')),
              OutlinedButton.icon(onPressed: _paste, icon: const Icon(Icons.content_paste_rounded), label: const Text('Paste CSV')),
            ]),
            if (_fileName != null) Padding(padding: const EdgeInsets.only(top: Spacing.sm), child: Text('$_fileName · ${_table.length - _headerRow - 1} data row(s)', style: text.bodySmall)),
            if (_table.isNotEmpty) ...[
              const SectionHeader('Columns'),
              Text('Detected from the header row – adjust if needed.', style: text.bodySmall),
              for (final f in _holdings ? _holdingFields : _tradeFields)
                Padding(
                  padding: const EdgeInsets.only(top: Spacing.sm),
                  child: DropdownButtonFormField<int?>(
                    isExpanded: true,
                    initialValue: _cols[f],
                    key: ValueKey('col-$f-$_holdings-$_fileName'),
                    decoration: InputDecoration(labelText: importFieldLabels[f]),
                    items: [
                      const DropdownMenuItem<int?>(value: null, child: Text('Not in file')),
                      for (var i = 0; i < _table[_headerRow].length; i++) DropdownMenuItem<int?>(value: i, child: Text(_table[_headerRow][i].isEmpty ? 'Column ${i + 1}' : _table[_headerRow][i], overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) {
                      if (v == null) {
                        _cols.remove(f);
                      } else {
                        _cols[f] = v;
                      }
                      _replan();
                    },
                  ),
                ),
              if (missing.isNotEmpty) Padding(padding: const EdgeInsets.only(top: Spacing.md), child: Text('The file needs ${missing.join(', ')}.', style: text.bodySmall?.copyWith(color: AppColors.danger))),
              if (_accountId == null) Padding(padding: const EdgeInsets.only(top: Spacing.md), child: Text('Choose the account the file belongs to.', style: text.bodySmall)),
            ],
            if (_plan != null) ..._planSection(context, _plan!, s),
            if (_recon != null) ..._reconSection(context, _recon!),
            const SizedBox(height: 48),
          ]);
        },
      ),
    );
  }

  List<Widget> _planSection(BuildContext context, ImportPlan plan, DataSnapshot s) {
    final text = Theme.of(context).textTheme;
    final cash = s[EntityType.financialAccount].where((a) => a['isArchived'] != true).toList();
    IconData icon(ImportRowStatus st) => switch (st) {
          ImportRowStatus.ready => Icons.check_circle_outline,
          ImportRowStatus.duplicate => Icons.copy_all_rounded,
          ImportRowStatus.possibleDuplicate => Icons.help_outline,
          ImportRowStatus.error => Icons.error_outline,
        };
    Color color(ImportRowStatus st) => switch (st) {
          ImportRowStatus.ready => AppColors.success,
          ImportRowStatus.error => AppColors.danger,
          _ => AppColors.warning,
        };
    return [
      const SectionHeader('Preview'),
      Wrap(spacing: Spacing.sm, runSpacing: Spacing.sm, children: [
        Pill('${plan.count(ImportRowStatus.ready)} ready', color: AppColors.success),
        Pill('${plan.count(ImportRowStatus.duplicate)} already recorded', color: AppColors.warning),
        Pill('${plan.count(ImportRowStatus.possibleDuplicate)} possible duplicates', color: AppColors.warning),
        Pill('${plan.count(ImportRowStatus.error)} not readable', color: AppColors.danger),
        if (plan.newInstruments.isNotEmpty) Pill('${plan.newInstruments.length} new instrument(s)', color: AppColors.info),
      ]),
      const SizedBox(height: Spacing.md),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Also record the cash in FinTrack'),
        subtitle: const Text('Leave off for past trades whose payments are already in your bank records – otherwise they are counted twice.'),
        value: _mirrorCash,
        onChanged: (v) => setState(() => _mirrorCash = v),
      ),
      if (_mirrorCash)
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: _cashAccountId,
          decoration: const InputDecoration(labelText: 'Paid from / received in'),
          items: [for (final a in cash) DropdownMenuItem(value: a.id, child: Text(a.str('name'), overflow: TextOverflow.ellipsis))],
          onChanged: (v) => setState(() => _cashAccountId = v),
        ),
      const SizedBox(height: Spacing.md),
      FilledButton.icon(
        onPressed: _busy || plan.toImport.isEmpty || (_mirrorCash && _cashAccountId == null) ? null : _import,
        icon: const Icon(Icons.download_done_rounded),
        label: Text(_busy ? 'Importing…' : 'Import ${plan.toImport.length} transaction(s)'),
      ),
      const SizedBox(height: Spacing.md),
      for (final r in plan.rows.take(300))
        r.status == ImportRowStatus.possibleDuplicate
            ? CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: r.include,
                onChanged: (v) => setState(() => r.include = v ?? false),
                secondary: Icon(icon(r.status), color: color(r.status)),
                title: Text('Line ${r.line}: ${_summary(r)}'),
                subtitle: Text('${r.message} – tick to import anyway'),
              )
            : ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(icon(r.status), color: color(r.status), semanticLabel: r.status.name),
                title: Text('Line ${r.line}: ${_summary(r)}'),
                subtitle: r.message == null ? null : Text(r.message!),
              ),
      if (plan.rows.length > 300) Text('${plan.rows.length - 300} more row(s) not shown.', style: text.bodySmall),
    ];
  }

  String _summary(ImportRow r) {
    final t = r.tx;
    if (t == null) return r.label;
    return [
      r.label,
      t.str('txType'),
      if (t.integer('quantityE4') > 0) '${InvestMath.formatQuantity(t.integer('quantityE4'))} units',
      MoneyFmt.format(t.integer('amountMinor')),
    ].join(' · ');
  }

  List<Widget> _reconSection(BuildContext context, List<ReconLine> lines) {
    final text = Theme.of(context).textTheme;
    final issues = lines.where((l) => l.status != ReconStatus.match || l.averageDiffers).length;
    return [
      const SectionHeader('Holdings check'),
      AppCard(
        accent: issues == 0 ? AppColors.success : AppColors.warning,
        child: Text(
          issues == 0
              ? 'All ${lines.length} holding(s) match the statement.'
              : '$issues of ${lines.length} holding(s) need attention. Missing trades can be imported or entered; Core360 does not change records automatically.',
          style: text.bodyMedium,
        ),
      ),
      for (final l in lines)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            l.status == ReconStatus.match ? (l.averageDiffers ? Icons.info_outline : Icons.check_circle_outline) : Icons.warning_amber_rounded,
            color: l.status == ReconStatus.match ? (l.averageDiffers ? AppColors.info : AppColors.success) : AppColors.warning,
          ),
          title: Text(l.name),
          subtitle: Text([
            _reconLabels[l.status]!,
            'statement ${l.statementQtyE4 == null ? '—' : InvestMath.formatQuantity(l.statementQtyE4!)}',
            'Core360 ${l.recordedQtyE4 == null ? '—' : InvestMath.formatQuantity(l.recordedQtyE4!)}',
            if (l.averageDiffers) 'average ${InvestMath.formatPrice(l.statementAvgE4!)} vs ${InvestMath.formatPrice(l.recordedAvgE4!)}',
          ].join(' · ')),
        ),
    ];
  }
}
