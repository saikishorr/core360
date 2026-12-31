import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';

/// One record: type name, id and its JSON text.
typedef BackupRow = (String type, String id, String data);

/// A file that belongs to the Document record [id].
typedef BackupFileSource = ({String id, String name, String path});

final class BackupInfo {
  const BackupInfo({required this.createdAtUtc, required this.records, required this.files, required this.fileBytes});

  final DateTime createdAtUtc;
  final int records;

  /// Document id → file name.
  final Map<String, String> files;
  final int fileBytes;
}

final class BackupContent {
  const BackupContent(this.info, this.rows);

  final BackupInfo info;
  final List<BackupRow> rows;
}

/// The password is wrong or the file is not a readable backup. An encrypted file cannot tell the two apart.
final class BackupLockedException implements Exception {
  const BackupLockedException();

  @override
  String toString() => 'The password is wrong, or this file is not a Core360 backup.';
}

/// Backup file: an SQLite database encrypted as a whole with ChaCha20-Poly1305 by SQLite3MultipleCiphers, the library that also
/// encrypts the app's own database. The key comes from the password (PBKDF2-HMAC-SHA256 with a random salt); nothing in the
/// file is readable without it and changed bytes are detected. All work runs in a background isolate.
abstract final class EncryptedBackup {
  static const extension = 'core360backup';
  static const format = 'core360-encrypted-backup';
  static const formatVersion = 1;
  static const minPasswordLength = 10;

  /// Part of the format: the file cannot be opened with another number.
  static const _keyRounds = 600000;

  /// Writes the file, then opens it again with the password and compares everything with the source.
  /// Throws and leaves no file behind when that check fails.
  static Future<BackupInfo> write(String path, String password, {required List<BackupRow> rows, List<BackupFileSource> files = const [], required DateTime nowUtc}) {
    if (password.length < minPasswordLength) throw ArgumentError('Use at least $minPasswordLength characters.');
    return Isolate.run(() {
      if (File(path).existsSync()) throw StateError('The backup file already exists.');
      try {
        final digest = _write(path, password, rows, files, nowUtc);
        final check = _read(path, password);
        if (check.info.records != rows.length || check.info.files.length != files.length || _digest(check.rows) != digest) throw const FormatException('The backup could not be verified.');
        return check.info;
      } on Object {
        if (File(path).existsSync()) File(path).deleteSync();
        rethrow;
      }
    });
  }

  /// Opens and checks a backup. Throws [BackupLockedException] or a [FormatException] that says what is wrong.
  static Future<BackupContent> read(String path, String password) => Isolate.run(() => _read(path, password));

  /// Copies files out of the backup to [targets] (document id → path). Returns the ids that were written completely.
  static Future<Set<String>> extract(String path, String password, Map<String, String> targets) => Isolate.run(() {
        final db = _open(path, password, OpenMode.readOnly);
        try {
          final done = <String>{};
          for (final MapEntry(key: id, value: target) in targets.entries) {
            final row = db.select('SELECT sha256, bytes FROM files WHERE id = ?', [id]).firstOrNull;
            if (row == null) continue;
            final bytes = row['bytes'] as Uint8List;
            if (sha256.convert(bytes).toString() != row['sha256']) continue;
            File(target).writeAsBytesSync(bytes, flush: true);
            done.add(id);
          }
          return done;
        } finally {
          db.close();
        }
      });

  static Database _open(String path, String password, OpenMode mode) {
    final db = sqlite3.open(path, mode: mode);
    try {
      // The prefix keeps a password such as "raw:..." from being taken as a finished key.
      final key = [for (final b in utf8.encode('core360:$password')) b.toRadixString(16).padLeft(2, '0')].join();
      db
        ..execute("PRAGMA cipher = 'chacha20'")
        ..execute('PRAGMA kdf_iter = $_keyRounds')
        ..execute("PRAGMA hexkey = '$key'")
        ..execute('PRAGMA trusted_schema = OFF')
        ..execute('PRAGMA temp_store = MEMORY')
        ..select('SELECT count(*) FROM sqlite_master');
      return db;
    } on SqliteException catch (e) {
      db.close();
      // 26 = not a database, 11 = damaged: what a wrong key looks like.
      if (e.resultCode == 26 || e.resultCode == 11) throw const BackupLockedException();
      rethrow;
    }
  }

  static String _write(String path, String password, List<BackupRow> rows, List<BackupFileSource> files, DateTime nowUtc) {
    final db = _open(path, password, OpenMode.readWriteCreate);
    try {
      db
        ..execute('PRAGMA journal_mode = MEMORY')
        ..execute('CREATE TABLE info (key TEXT PRIMARY KEY, value TEXT NOT NULL)')
        ..execute('CREATE TABLE records (type TEXT NOT NULL, id TEXT NOT NULL, data TEXT NOT NULL, PRIMARY KEY (type, id))')
        ..execute('CREATE TABLE files (id TEXT PRIMARY KEY, name TEXT NOT NULL, sha256 TEXT NOT NULL, bytes BLOB NOT NULL)')
        ..execute('BEGIN');
      _insertAll(db, 'INSERT INTO records VALUES (?, ?, ?)', [for (final (type, id, data) in rows) [type, id, data]]);
      for (final f in files) {
        final bytes = File(f.path).readAsBytesSync();
        db.execute('INSERT INTO files VALUES (?, ?, ?, ?)', [f.id, f.name, sha256.convert(bytes).toString(), bytes]);
      }
      final digest = _digest([...rows]..sort(_byTypeAndId));
      final info = {'format': format, 'formatVersion': '$formatVersion', 'createdAtUtc': nowUtc.toIso8601String(), 'records': '${rows.length}', 'files': '${files.length}', 'sha256': digest};
      _insertAll(db, 'INSERT INTO info VALUES (?, ?)', [for (final e in info.entries) [e.key, e.value]]);
      db.execute('COMMIT');
      return digest;
    } finally {
      db.close();
    }
  }

  /// The statement is closed in any case: an open one keeps the file locked.
  static void _insertAll(Database db, String sql, List<List<Object?>> rows) {
    final statement = db.prepare(sql);
    try {
      rows.forEach(statement.execute);
    } finally {
      statement.close();
    }
  }

  static BackupContent _read(String path, String password) {
    final db = _open(path, password, OpenMode.readOnly);
    try {
      final objects = {for (final r in db.select("SELECT name FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'")) r['name'] as String};
      if (objects.length != 3 || !objects.containsAll(const {'info', 'records', 'files'})) throw const FormatException('This is not a Core360 backup file.');
      final info = {for (final r in db.select('SELECT key, value FROM info')) r['key'] as String: r['value'] as String};
      final created = DateTime.tryParse(info['createdAtUtc'] ?? '');
      final version = int.tryParse(info['formatVersion'] ?? '');
      if (info['format'] != format || created == null || version == null) throw const FormatException('This is not a Core360 backup file.');
      if (version > formatVersion) throw const FormatException('This backup was made by a newer version of Core360. Update the app first.');
      if (db.select('PRAGMA integrity_check(1)').first.values.first != 'ok') throw const FormatException('The backup file is damaged.');

      final rows = [for (final r in db.select('SELECT type, id, data FROM records')) (r['type'] as String, r['id'] as String, r['data'] as String)]..sort(_byTypeAndId);
      final files = <String, String>{};
      var fileBytes = 0;
      // One at a time, so that large files are not all in memory.
      for (final id in [for (final r in db.select('SELECT id FROM files')) r['id'] as String]) {
        final r = db.select('SELECT name, sha256, bytes FROM files WHERE id = ?', [id]).first;
        final bytes = r['bytes'] as Uint8List;
        if (sha256.convert(bytes).toString() != r['sha256']) throw FormatException('The file "${r['name']}" in this backup is damaged.');
        files[id] = r['name'] as String;
        fileBytes += bytes.length;
      }
      if ('${rows.length}' != info['records'] || '${files.length}' != info['files'] || _digest(rows) != info['sha256']) throw const FormatException('The backup file is incomplete.');
      return BackupContent(BackupInfo(createdAtUtc: created.toUtc(), records: rows.length, files: files, fileBytes: fileBytes), rows);
    } on SqliteException {
      throw const FormatException('The backup file is damaged.');
    } finally {
      db.close();
    }
  }

  static int _byTypeAndId(BackupRow a, BackupRow b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1);

  static String _digest(List<BackupRow> rows) {
    final out = _DigestSink();
    final input = sha256.startChunkedConversion(out);
    for (final (type, id, data) in rows) {
      input.add(utf8.encode('$type\u0000$id\u0000$data\u0000'));
    }
    input.close();
    return out.value.toString();
  }
}

final class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
