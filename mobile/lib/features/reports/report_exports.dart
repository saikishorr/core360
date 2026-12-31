import 'dart:io';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import 'reports_screen.dart';

/// Rows of the review as (section, label, value) – shared by the Excel and PDF exports.
List<(String, String, String)> reviewRows(PersonalReview r, DataSnapshot s) {
  final categories = s.index(EntityType.financialCategory);
  final top = (r.byCategory.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(8);
  return [
    ('Productivity', 'Tasks completed', '${r.tasksCompleted}'),
    ('Productivity', 'Tasks due in period', '${r.tasksDue}'),
    ('Productivity', 'Overdue tasks', '${r.tasksOverdue}'),
    ('Productivity', 'Habit consistency', '${(r.habitConsistency * 100).round()}%'),
    ('Productivity', 'Working hours', DateFmt.duration(r.workMinutes)),
    ('Productivity', 'Overtime', DateFmt.duration(r.overtimeMinutes)),
    ('Productivity', 'Goals completed', '${r.goalsCompleted}'),
    ('Productivity', 'Milestones completed', '${r.milestonesCompleted}'),
    if (r.fitness case final f?) ...[for (final (label, value) in f.rows()) ('Fitness & diet', label, value)],
    ('Career', 'Learning time', DateFmt.duration(r.learningMinutes)),
    ('Career', 'Applications sent', '${r.applicationsSent}'),
    ('Career', 'Reached interview', '${r.interviewsReached}'),
    ('Career', 'Offers', '${r.offers}'),
    ('Career', 'Project tasks done', '${r.projectTasksDone}'),
    ('Career', 'Releases', '${r.releases}'),
    ('Finance', 'Income', MoneyFmt.format(r.income)),
    ('Finance', 'Expenses', MoneyFmt.format(r.expense)),
    ('Finance', 'Net savings', MoneyFmt.format(r.income - r.expense)),
    ('Finance', 'Savings rate', '${(r.savingsRate * 100).round()}%'),
    for (final e in top) ('Spending by category', categories[e.key]?.str('name') ?? 'Uncategorised', MoneyFmt.format(e.value)),
    if (r.invest case final inv?) ...[
      for (final (label, value) in inv.rows()) ('Investments', label, value),
      for (final d in inv.decisions) ('Investments', 'Decision', d),
      for (final a in inv.alertsTriggered) ('Investments', 'Price alert', a),
    ],
  ];
}

/// Excel workbook: Review sheet + Transactions sheet (amounts as exact decimals) + Budgets sheet.
Uint8List buildExcel(PersonalReview r, DataSnapshot s) {
  final book = Excel.createExcel();
  final review = book['Review'];
  review.appendRow([TextCellValue('Core360 review ${DateFmt.date(r.from)} – ${DateFmt.date(r.to.subtract(const Duration(days: 1)))}')]);
  review.appendRow([TextCellValue('Section'), TextCellValue('Metric'), TextCellValue('Value')]);
  for (final row in reviewRows(r, s)) {
    review.appendRow([TextCellValue(row.$1), TextCellValue(row.$2), TextCellValue(row.$3)]);
  }

  final accounts = s.index(EntityType.financialAccount);
  final categories = s.index(EntityType.financialCategory);
  final tx = book['Transactions'];
  tx.appendRow(['Date', 'Type', 'Amount (INR)', 'Account', 'To account', 'Category', 'Merchant', 'Status', 'Notes'].map(TextCellValue.new).toList());
  final rows = [...s[EntityType.transaction]]..sort((a, b) => a.str('occurredAtUtc').compareTo(b.str('occurredAtUtc')));
  for (final t in rows) {
    tx.appendRow([
      TextCellValue(DateFmt.dateTime(AppTime.local(t.utc('occurredAtUtc')!))),
      TextCellValue(t.str('transactionType')),
      // Built from integer paise so no binary rounding is introduced.
      DoubleCellValue(double.parse(MoneyFmt.toInput(t.integer('amountMinor')))),
      TextCellValue(accounts[t['accountId']]?.str('name') ?? ''),
      TextCellValue(accounts[t['toAccountId']]?.str('name') ?? ''),
      TextCellValue(categories[t['categoryId']]?.str('name') ?? ''),
      TextCellValue(t.str('merchant')),
      TextCellValue(t.str('status')),
      TextCellValue(t.str('notes')),
    ]);
  }

  final budgets = book['Budgets'];
  budgets.appendRow(['Budget', 'Category', 'Monthly limit (INR)', 'Alert %'].map(TextCellValue.new).toList());
  for (final b in s[EntityType.budget]) {
    budgets.appendRow([
      TextCellValue(b.str('name')),
      TextCellValue(categories[b['categoryId']]?.str('name') ?? 'All spending'),
      DoubleCellValue(double.parse(MoneyFmt.toInput(b.integer('limitMinor')))),
      IntCellValue(b.integer('alertThresholdPercent', 80)),
    ]);
  }
  // Home fitness and diet: one sheet per entity type, every field.
  for (final type in fitnessExportTypes) {
    final rows = s[type];
    if (rows.isEmpty) continue;
    final cols = exportColumns(rows);
    final sheet = book[type.label.length > 30 ? type.label.substring(0, 30) : type.label];
    sheet.appendRow(cols.map(TextCellValue.new).toList());
    for (final r in rows) {
      sheet.appendRow([for (final c in cols) TextCellValue(r[c] == null ? '' : '${r[c]}')]);
    }
  }
  book.delete('Sheet1');
  return Uint8List.fromList(book.encode()!);
}

/// The home fitness and diet entity types included in the Excel and CSV exports.
const fitnessExportTypes = [
  EntityType.equipmentItem, EntityType.exerciseDefinition, EntityType.workoutRoutine, EntityType.routineStep, EntityType.workoutSession,
  EntityType.workoutScheduleSlot, EntityType.foodItem, EntityType.mealPlan, EntityType.mealPlanDay, EntityType.mealSlot, EntityType.mealSlotItem, EntityType.dietRule,
];

/// Columns of a record set: id first, then every other field in a stable order (sync bookkeeping left out).
List<String> exportColumns(Iterable<Map<String, dynamic>> rows) {
  final keys = <String>{for (final r in rows) ...r.keys}..removeAll(const {'id', 'userId', 'version', 'isDeleted', 'deletedAtUtc'});
  return ['id', ...keys.toList()..sort()];
}

/// One CSV with every fitness and diet record (type column + all fields).
String fitnessCsv(DataSnapshot s) {
  String q(Object? v) => v == null ? '' : '"${'$v'.replaceAll('"', '""')}"';
  final all = [for (final t in fitnessExportTypes) for (final r in s[t]) (t, r)];
  final cols = exportColumns(all.map((e) => e.$2));
  return [
    ['type', ...cols].join(','),
    for (final (t, r) in all) [t.typeName, for (final c in cols) q(r[c])].join(','),
  ].join('\n');
}

/// One-page-or-more PDF of the personal review.
Future<Uint8List> buildPdf(PersonalReview r, DataSnapshot s, String name) async {
  final doc = pw.Document(title: 'Core360 review', author: name);
  final rows = reviewRows(r, s);
  final sections = <String, List<(String, String, String)>>{};
  for (final row in rows) {
    (sections[row.$1] ??= []).add(row);
  }
  // The built-in PDF font has no ₹ glyph; use "Rs." for portability.
  String safe(String v) => v.replaceAll('₹', 'Rs. ');
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(32),
    build: (context) => [
      pw.Text('Core360 – Personal review', style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#0B1B3F'))),
      pw.Text('$name · ${DateFmt.date(r.from)} – ${DateFmt.date(r.to.subtract(const Duration(days: 1)))}', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
      pw.SizedBox(height: 16),
      for (final entry in sections.entries) ...[
        pw.Text(entry.key, style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 4),
        pw.TableHelper.fromTextArray(
          data: [for (final row in entry.value) [row.$2, safe(row.$3)]],
          cellStyle: const pw.TextStyle(fontSize: 10),
          headerCount: 0,
          columnWidths: {0: const pw.FlexColumnWidth(3), 1: const pw.FlexColumnWidth(2)},
          cellAlignments: {1: pw.Alignment.centerRight},
          border: pw.TableBorder(horizontalInside: const pw.BorderSide(color: PdfColors.grey300, width: 0.5)),
        ),
        pw.SizedBox(height: 12),
      ],
      if (r.achievements.isNotEmpty) ...[
        pw.Text('Achievements', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
        for (final a in r.achievements) pw.Bullet(text: a, style: const pw.TextStyle(fontSize: 10)),
        pw.SizedBox(height: 12),
      ],
      pw.Text('Needs attention', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
      if (r.attentionAreas().isEmpty) pw.Text('Nothing flagged for this period.', style: const pw.TextStyle(fontSize: 10)),
      for (final a in r.attentionAreas()) pw.Bullet(text: safe(a), style: const pw.TextStyle(fontSize: 10)),
    ],
  ));
  return doc.save();
}

/// Saves bytes to the app documents folder and opens the share sheet (save to Files/Drive, email…).
Future<File> saveAndShare(Uint8List bytes, String fileName, String mime) async {
  final file = File(p.join((await exportsFolder()).path, fileName));
  await file.writeAsBytes(bytes, flush: true);
  await shareFile(file, mime);
  return file;
}

/// Private folder of the app for files made to be shared.
Future<Directory> exportsFolder() async {
  final dir = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'exports'));
  if (!dir.existsSync()) dir.createSync(recursive: true);
  return dir;
}

Future<void> shareFile(File file, String mime) async {
  try {
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: mime)], title: p.basename(file.path)));
  } on Object {
    // Sharing unavailable (e.g. tests); the file is still saved.
  }
}
