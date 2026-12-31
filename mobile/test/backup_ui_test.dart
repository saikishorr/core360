import 'dart:convert';
import 'dart:io';

import 'package:core360/core/backup/backup_service.dart';
import 'package:core360/core/backup/encrypted_backup.dart';
import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/documents/document_files.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:core360/features/settings/backup_screen.dart';
import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart';
// ignore: depend_on_referenced_packages
import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/screen_checks.dart';

/// A file of another app: only its content can be read, there is no path.
final class _ForeignFile extends PlatformFile {
  _ForeignFile(this.name, this.bytes);

  @override
  final String name;
  final Uint8List bytes;

  @override
  Uri get uri => Uri.parse('content://other/$name');

  @override
  Future<Uint8List> readAsBytes() async => bytes;

  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(bytes);

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Picker extends FilePickerPlatform {
  PlatformFile? next;

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => [?next];
}

const _password = 'a long pass phrase';

void main() {
  setUpAll(AppTime.init);
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late AppDatabase db;
  late LocalStore store;
  late _Picker picker;
  const channel = MethodChannel('plugins.flutter.io/path_provider');

  setUp(() {
    folder = Directory.systemTemp.createTempSync('core360_backup_ui');
    db = AppDatabase(NativeDatabase.memory());
    store = LocalStore(db);
    FilePickerPlatform.instance = picker = _Picker();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      final name = call.method == 'getTemporaryDirectory' ? 'cache' : 'files';
      return (Directory('${folder.path}/$name')..createSync(recursive: true)).path;
    });
  });
  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    await db.close();
    folder.deleteSync(recursive: true);
  });

  List<File> filesIn(String name) => Directory('${folder.path}/$name').existsSync() ? Directory('${folder.path}/$name').listSync(recursive: true).whereType<File>().toList() : [];

  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 80 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(finder, findsWidgets);
  }

  Future<Json> addDocument(String name, String content) async {
    final doc = await store.save(EntityType.document, {'title': name, 'category': 'attachment', 'fileName': name, 'contentType': 'application/pdf'});
    final file = File('${folder.path}/${doc.id}.pdf')..writeAsStringSync(content);
    await db.setValue('doc.local.${doc.id}', file.path);
    return doc;
  }

  for (final dark in [false, true]) {
    testWidgets('the backup screen is accessible (${dark ? 'dark' : 'light'})', (tester) async {
      await tester.runAsync(() => addDocument('contract.pdf', 'text'));
      await checkScreens(tester, db, store, {'backup': const BackupScreen()}, dark: dark, size: const Size(320, 640));
    });
  }

  testWidgets('a backup needs a long, repeated password, is checked, and only the newest stays in the app', (tester) async {
    await tester.runAsync(() async {
      await store.save(EntityType.note, {'title': 'Private note'});
      await addDocument('contract.pdf', 'contract text');
    });
    Directory('${folder.path}/files/exports').createSync(recursive: true);
    final older = File('${folder.path}/files/exports/core360-2026-01-01-000000.core360backup')..writeAsStringSync('old');
    final report = File('${folder.path}/files/exports/review.pdf')..writeAsStringSync('report');

    await showScreen(tester, db, store, const BackupScreen());
    expect(find.text('No backup made on this device yet'), findsOneWidget);
    await tester.tap(find.text('Make encrypted backup'));
    await tester.pumpAndSettle();
    FilledButton confirm() => tester.widget(find.widgetWithText(FilledButton, 'Make backup'));
    await tester.enterText(find.byType(TextField).first, 'short');
    await tester.enterText(find.byType(TextField).last, 'short');
    await tester.pump();
    expect(confirm().onPressed, isNull);
    await tester.enterText(find.byType(TextField).first, _password);
    await tester.pump();
    expect(find.text('The passwords differ'), findsOneWidget);
    expect(confirm().onPressed, isNull);
    await tester.enterText(find.byType(TextField).last, _password);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Make backup'));
    await waitFor(tester, find.textContaining('Backup made and checked: 2 records and 1 file'));
    await waitFor(tester, find.textContaining('2 records, encrypted and checked'));

    final made = filesIn('files/exports').where((f) => f.path.endsWith('.core360backup')).single;
    expect(older.existsSync(), isFalse);
    expect(report.existsSync(), isTrue, reason: 'other exports are not touched');
    final content = (await tester.runAsync(() => EncryptedBackup.read(made.path, _password)))!;
    expect((content.info.records, content.info.files.values.single), (2, 'contract.pdf'));
    await closeScreen(tester);
  });

  testWidgets('restore shows what a file contains, refuses a wrong password and puts records and files back', (tester) async {
    late Uint8List bytes;
    late Json doc;
    await tester.runAsync(() async {
      await store.save(EntityType.note, {'title': 'From the backup'});
      doc = await addDocument('contract.pdf', 'contract text');
      final path = '${folder.path}/made.core360backup';
      await BackupService.exportEncrypted(store, path, _password, files: await DocumentFiles(db, store, null).localFiles());
      bytes = File(path).readAsBytesSync();
      await db.wipe();
    });
    picker.next = _ForeignFile('made.core360backup', bytes);
    await showScreen(tester, db, store, const BackupScreen());

    Future<void> open(String password) async {
      await tester.tap(find.text('Choose a file'));
      await waitFor(tester, find.text('Password of the backup'));
      await tester.enterText(find.byType(TextField), password);
      await tester.tap(find.text('Open'));
    }

    await open('something else here');
    await waitFor(tester, find.textContaining('The password is wrong'));
    expect(filesIn('cache'), isEmpty, reason: 'the copy is removed');
    await open(_password);
    await waitFor(tester, find.text('2 records not on this phone'));
    expect((await tester.runAsync(() => store.all(EntityType.note)))!, isEmpty, reason: 'nothing changes before the confirmation');
    await tester.ensureVisible(find.text('Restore 2 records'));
    await tester.tap(find.text('Restore 2 records'));
    await waitFor(tester, find.textContaining('Restored 2 records and 1 file. Each one was read back'));

    expect((await tester.runAsync(() => store.all(EntityType.note)))!.single['title'], 'From the backup');
    final restored = (await tester.runAsync(() => DocumentFiles(db, store, null).localPath(doc.id)))!;
    expect(File(restored).readAsStringSync(), 'contract text');
    expect(filesIn('cache'), isEmpty);
    await closeScreen(tester);
  });

  testWidgets('a readable copy can be restored too, and a foreign file is refused', (tester) async {
    final json = (await tester.runAsync(() async {
      await store.save(EntityType.note, {'title': 'Readable'});
      final json = await BackupService.exportJson(store);
      await db.wipe();
      return json;
    }))!;
    await showScreen(tester, db, store, const BackupScreen());
    picker.next = _ForeignFile('other.json', utf8.encode('{"a": 1}'));
    await tester.tap(find.text('Choose a file'));
    await waitFor(tester, find.text('This is not a Core360 backup file.'));
    picker.next = _ForeignFile('core360-readable.json', utf8.encode(json));
    await tester.tap(find.text('Choose a file'));
    await waitFor(tester, find.text('Restore 1 record'));
    await tester.tap(find.text('Restore 1 record'));
    await waitFor(tester, find.textContaining('Restored 1 record.'));
    await closeScreen(tester);
  });

  test('a crafted backup cannot write outside the documents folder or replace a file', () async {
    final source = File('${folder.path}/evil')..writeAsStringSync('evil');
    final mine = await addDocument('mine.pdf', 'my file');
    final missing = await store.save(EntityType.document, {'title': 'x', 'fileName': 'x.pdf'});
    final noFile = await store.save(EntityType.document, {'title': 'y', 'fileName': 'y.pdf'});
    await store.save(EntityType.document, {'id': '../../escape', 'title': 'z', 'fileName': 'z.pdf'});
    final path = '${folder.path}/crafted.core360backup';
    final names = {'../../escape': 'z.pdf', mine.id: 'mine.pdf', missing.id: '../../../x.pdf', noFile.id: 'run.exe', '11111111-1111-4111-8111-111111111111': 'no-record.pdf'};
    await EncryptedBackup.write(path, _password, rows: const [], files: [for (final e in names.entries) (id: e.key, name: e.value, path: source.path)], nowUtc: AppTime.nowUtc());

    final files = DocumentFiles(db, store, null);
    expect(await files.restoreFiles(path, _password, names), 1);
    expect([for (final f in filesIn('files')) f.path.replaceAll(r'\', '/').split('/files/').last], ['documents/${missing.id}.pdf']);
    expect(File((await files.localPath(mine.id))!).readAsStringSync(), 'my file');
  });

  test('signing out removes documents, exports and shared copies', () async {
    for (final f in ['files/documents/a.pdf', 'files/exports/core360-backup.json', 'cache/share_plus/core360-backup.json', 'files/other/keep.txt']) {
      File('${folder.path}/$f')
        ..createSync(recursive: true)
        ..writeAsStringSync('x');
    }
    await deleteLocalDocumentFiles();
    expect([...filesIn('files'), ...filesIn('cache')].map((f) => f.path.replaceAll(r'\', '/').split('/').last), ['keep.txt']);
  });
}
