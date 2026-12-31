import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:core360/core/backup/backup_service.dart';
import 'package:core360/core/backup/encrypted_backup.dart';
import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/routine.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'support/personal_seed.dart';

const _password = "it's a long \"passphrase\" – ök";

void main() {
  setUpAll(AppTime.init);
  late Directory folder;
  late AppDatabase db;
  late LocalStore store;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('core360_backup');
    db = AppDatabase(NativeDatabase.memory());
    store = LocalStore(db);
  });
  tearDown(() async {
    await db.close();
    folder.deleteSync(recursive: true);
  });

  String path(String name) => '${folder.path}/$name.${EncryptedBackup.extension}';
  LocalStore emptyStore() {
    final other = AppDatabase(NativeDatabase.memory());
    addTearDown(other.close);
    return LocalStore(other);
  }

  test('every record and file comes back, and nothing is readable without the password', () async {
    await seedPersonal(store);
    final scan = File('${folder.path}/scan.pdf')..writeAsStringSync('%PDF secret contract text');
    final info = await BackupService.exportEncrypted(store, path('a'), _password, files: [(id: 'doc-1', name: 'scan.pdf', path: scan.path)]);
    final rows = await db.select(db.records).get();
    expect(info.files, {'doc-1': 'scan.pdf'});
    expect((info.records, info.fileBytes), (rows.where((r) => !r.isDeleted).length, scan.lengthSync()));

    final raw = latin1.decode(File(path('a')).readAsBytesSync());
    for (final known in ['SQLite format 3', 'CREATE TABLE', 'secret contract text', 'scan.pdf', 'Web server', 'createdAtUtc']) {
      expect(raw.contains(known), isFalse, reason: known);
    }
    await expectLater(EncryptedBackup.read(path('a'), 'a different password'), throwsA(isA<BackupLockedException>()));
    final last = (await BackupService.last(store))!;
    expect((last.records, last.files), (info.records, 1));

    final target = emptyStore();
    final data = BackupService.decodeRows((await EncryptedBackup.read(path('a'), _password)).rows);
    final preview = await BackupService.preview(target, data);
    expect((preview.missingCount, preview.same, preview.different, preview.deleted), (info.records, 0, 0, 0));
    final report = await BackupService.restoreRecords(target, data);
    expect((report.added, report.verified, report.skipped), (info.records, info.records, 0), reason: 'every record is read back with the same content');

    final out = '${folder.path}/restored.pdf';
    expect(await EncryptedBackup.extract(path('a'), _password, {'doc-1': out, 'unknown': '${folder.path}/x'}), {'doc-1'});
    expect(File(out).readAsStringSync(), '%PDF secret contract text');
  });

  test('changed, cut, foreign and newer files are refused with a clear reason', () async {
    await store.save(EntityType.note, {'title': 'A', 'content': 'text ' * 4000});
    await BackupService.exportEncrypted(store, path('a'), _password);
    final bytes = File(path('a')).readAsBytesSync();

    final changed = Uint8List.fromList(bytes)..[bytes.length ~/ 2] ^= 1;
    File(path('changed')).writeAsBytesSync(changed);
    await expectLater(EncryptedBackup.read(path('changed'), _password), throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('damaged'))));

    File(path('cut')).writeAsBytesSync(bytes.sublist(0, bytes.length ~/ 2));
    await expectLater(EncryptedBackup.read(path('cut'), _password), throwsA(anyOf(isA<FormatException>(), isA<BackupLockedException>())));

    File(path('other')).writeAsStringSync('{"format":"core360-export"}' * 200);
    await expectLater(EncryptedBackup.read(path('other'), _password), throwsA(isA<BackupLockedException>()));

    void edit(String name, String sql) {
      File(path(name)).writeAsBytesSync(bytes);
      final raw = sqlite3.open(path(name));
      final key = [for (final b in utf8.encode('core360:$_password')) b.toRadixString(16).padLeft(2, '0')].join();
      raw
        ..execute("PRAGMA cipher = 'chacha20'")
        ..execute('PRAGMA kdf_iter = 600000')
        ..execute("PRAGMA hexkey = '$key'")
        ..execute(sql)
        ..close();
    }

    edit('newer', "UPDATE info SET value = '2' WHERE key = 'formatVersion'");
    await expectLater(EncryptedBackup.read(path('newer'), _password), throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('newer version'))));
    edit('missing', 'DELETE FROM records');
    await expectLater(EncryptedBackup.read(path('missing'), _password), throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('incomplete'))));
    edit('extra', "CREATE TRIGGER t AFTER INSERT ON records BEGIN DELETE FROM records; END");
    await expectLater(EncryptedBackup.read(path('extra'), _password), throwsA(isA<FormatException>()));
  });

  test('a short password is refused, an existing file is kept, a failed backup leaves nothing behind', () async {
    expect(() => EncryptedBackup.write(path('a'), 'short', rows: const [], nowUtc: AppTime.nowUtc()), throwsArgumentError);
    File(path('a')).writeAsStringSync('mine');
    await expectLater(EncryptedBackup.write(path('a'), _password, rows: const [], nowUtc: AppTime.nowUtc()), throwsStateError);
    expect(File(path('a')).readAsStringSync(), 'mine');
    await expectLater(
      EncryptedBackup.write(path('b'), _password, rows: const [], files: [(id: 'x', name: 'gone.pdf', path: '${folder.path}/gone.pdf')], nowUtc: AppTime.nowUtc()),
      throwsA(isA<FileSystemException>()),
    );
    expect(File(path('b')).existsSync(), isFalse);
  });

  test('restore keeps newer changes and only brings deleted records back when asked', () async {
    final kept = await store.save(EntityType.note, {'title': 'Unchanged', 'content': '1'});
    final edited = await store.save(EntityType.note, {'title': 'Edited later', 'content': 'old'});
    final removed = await store.save(EntityType.note, {'title': 'Deleted later', 'content': '3'});
    // As after a sync: the server confirmed version 4 and nothing is waiting.
    await store.markSynced(EntityType.note, removed.id, 4);
    await db.delete(db.outbox).go();
    await BackupService.exportEncrypted(store, path('a'), _password);
    await store.save(EntityType.note, {...edited, 'content': 'new'});
    await store.remove(EntityType.note, removed.id);

    final data = BackupService.decodeRows((await EncryptedBackup.read(path('a'), _password)).rows);
    final preview = await BackupService.preview(store, data);
    expect((preview.missingCount, preview.same, preview.different, preview.deleted), (0, 1, 1, 1));

    expect((await BackupService.restoreRecords(store, data, includeDeleted: false)).added, 0);
    expect(await store.get(EntityType.note, removed.id), isNull);

    final report = await BackupService.restoreRecords(store, data);
    expect((report.added, report.verified, report.skipped), (1, 1, 2));
    expect((await store.get(EntityType.note, removed.id))!['title'], 'Deleted later');
    expect((await store.get(EntityType.note, edited.id))!['content'], 'new');
    expect((await store.get(EntityType.note, kept.id))!['content'], '1');
    final queued = (await db.select(db.outbox).get()).where((o) => o.entityId == removed.id).toList();
    expect((queued.single.operation, queued.single.baseVersion), ('upsert', 4), reason: 'the server accepts it with the version of the deletion');
  });

  test('a record with an id that Core360 never makes is left out, because the server would refuse everything sent with it', () async {
    final good = newId();
    final data = {
      'Note': [
        for (final id in <Object?>[good, 'note-1', '../../escape', good.toUpperCase(), 7, null]) {'id': id, 'title': '$id'},
      ],
    };
    final preview = await BackupService.preview(store, data);
    expect((preview.missingCount, preview.invalid), (1, 5));
    final report = await BackupService.restoreRecords(store, data);
    expect((report.added, report.skipped), (1, 5));
    expect([for (final o in await db.select(db.outbox).get()) o.entityId], [good]);
    expect([newId(), DeterministicId.create('core360:x')].every(isRecordId), isTrue);
  });

  test('a restore that fails half way changes nothing', () async {
    final data = {
      'Note': [
        {'id': newId(), 'title': 'First'},
        {'id': newId(), 'title': 'Second', 'bad': Object()},
      ],
    };
    await expectLater(BackupService.restoreRecords(store, data), throwsA(anything));
    expect(await store.all(EntityType.note), isEmpty);
    expect(await db.select(db.outbox).get(), isEmpty);
  });

  test('device schema v4 → v5 adds the outbox index and keeps records and unsent changes', () async {
    final file = File('${folder.path}/v4.sqlite');
    final v4 = AppDatabase(NativeDatabase(file));
    final note = await LocalStore(v4).save(EntityType.note, {'title': 'kept'});
    await v4.customStatement('DROP INDEX idx_outbox_entity');
    await v4.customStatement('PRAGMA user_version = 4');
    await v4.close();
    // The second time stands for an update that was interrupted after the index and before the version number.
    for (var run = 0; run < 2; run++) {
      final v5 = AppDatabase(NativeDatabase(file));
      expect((await LocalStore(v5).all(EntityType.note)).single['title'], 'kept');
      expect((await v5.select(v5.outbox).get()).single.entityId, note.id);
      expect((await v5.customSelect('PRAGMA user_version').getSingle()).data.values.single, 5);
      final plan = await v5.customSelect("EXPLAIN QUERY PLAN SELECT * FROM outbox WHERE entity_type = 'Note' AND entity_id = 'x'").get();
      expect('${plan.map((r) => r.data)}', contains('idx_outbox_entity'));
      await v5.customStatement('PRAGMA user_version = 4');
      await v5.close();
    }
  });

  test('20 000 records are backed up, checked and restored in reasonable time', () async {
    final now = AppTime.nowUtc();
    await db.batch((b) {
      for (var i = 0; i < 20000; i++) {
        final id = '00000000-0000-4000-8000-${i.toRadixString(16).padLeft(12, '0')}';
        b.insert(
          db.records,
          RecordsCompanion.insert(
            entityType: 'Transaction',
            id: id,
            data: jsonEncode({'id': id, 'transactionType': 'expense', 'amountMinor': i * 100, 'currency': 'INR', 'status': 'cleared', 'occurredAtUtc': AppTime.isoUtc(now.subtract(Duration(hours: i))), 'description': 'Groceries and other things number $i'}),
            updatedAtMs: now.millisecondsSinceEpoch,
          ),
        );
      }
    });
    final watch = Stopwatch()..start();
    await BackupService.exportEncrypted(store, path('big'), _password);
    final written = watch.elapsed;
    final target = emptyStore();
    final data = BackupService.decodeRows((await EncryptedBackup.read(path('big'), _password)).rows);
    final read = watch.elapsed - written;
    final report = await BackupService.restoreRecords(target, data);
    final restored = watch.elapsed - written - read;
    // ignore: avoid_print
    print('PERF 20 000 records: write and check ${written.inMilliseconds} ms, read ${read.inMilliseconds} ms, restore ${restored.inMilliseconds} ms, file ${File(path('big')).lengthSync() ~/ 1024} KB');
    expect((report.added, report.verified), (20000, 20000));
    expect(written, lessThan(const Duration(seconds: 20)));
  }, timeout: const Timeout(Duration(seconds: 90)));
}
