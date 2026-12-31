import 'dart:convert';
import 'dart:io';

import 'package:core360/core/auth/token_storage.dart';
import 'package:core360/core/backup/backup_service.dart';
import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/network/api_client.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/reports/report_exports.dart';
import 'package:core360/features/reports/reports_screen.dart';
import 'package:core360/features/settings/settings_screens.dart';
import 'package:drift/native.dart';
import 'package:excel/excel.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _ExportApi extends ApiClient {
  _ExportApi(this.notes) : super(baseUrl: 'http://fake', tokens: TokenStorage(SecureStore()), onSessionExpired: () async {});

  final int notes;

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async => {
    'format': 'core360-export',
    'formatVersion': 1,
    'data': {
      'Note': [
        for (var i = 0; i < notes; i++) {'id': newId(), 'title': 'Note $i', 'content': 'Ordinary text for a note', 'entryDate': '2026-01-01'},
      ],
    },
  };
}

void main() {
  setUpAll(() => AppTime.init());

  test('backup restores missing records into an empty device without duplicates or hook side effects', () async {
    final source = LocalStore(AppDatabase(NativeDatabase.memory()));
    await source.seedDefaults();
    final company = await source.save(EntityType.company, {'name': 'Acme'});
    final app = await source.save(EntityType.jobApplication, {'companyId': company['id'], 'jobTitle': 'Dev', 'stage': 'applied'});
    final json = await BackupService.exportJson(source);
    expect(jsonDecode(json)['format'], 'core360-export');

    final target = LocalStore(AppDatabase(NativeDatabase.memory()));
    final report = await BackupService.restore(target, json);
    final stageChanges = (await source.all(EntityType.applicationStageChange)).length;
    expect(report.added, defaultCategories.length + 1 + 1 + 1 + stageChanges);
    expect((await target.get(EntityType.jobApplication, app['id'] as String))!['jobTitle'], 'Dev');
    expect(await target.all(EntityType.applicationStageChange), hasLength(stageChanges), reason: 'hooks are not re-run on restore');

    final again = await BackupService.restore(target, json);
    expect(again.added, 0);
    expect(() => BackupService.restore(target, '{"format":"other"}'), throwsFormatException);
  });

  test('the server export is saved in full and can be restored', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final folder = Directory.systemTemp.createTempSync('core360_export');
    addTearDown(() => folder.deleteSync(recursive: true));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => folder.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final file = await saveServerExport(_ExportApi(500));
    expect(file.lengthSync(), greaterThan(20000));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final report = await BackupService.restore(LocalStore(db), file.readAsStringSync());
    expect(report.added, 500);
  });

  test('Excel and PDF exports contain the review and exact amounts', () async {
    final s = DataSnapshot({
      EntityType.financialAccount: [
        {'id': 'a', 'name': 'Cash'},
      ],
      EntityType.transaction: [
        {'id': 't', 'transactionType': 'expense', 'amountMinor': 125050, 'accountId': 'a', 'status': 'cleared', 'occurredAtUtc': AppTime.isoUtc(AppTime.nowUtc())},
      ],
    });
    final (from, to) = periodRange(ReportPeriod.month, AppTime.today());
    final review = PersonalReview(s, from, to);

    final book = Excel.decodeBytes(buildExcel(review, s));
    expect(book.tables.keys, containsAll(['Review', 'Transactions', 'Budgets']));
    final amount = book.tables['Transactions']!.rows[1][2]!.value;
    expect(amount.toString(), '1250.5');

    final pdf = await buildPdf(review, s, 'Test');
    expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
  });
}
