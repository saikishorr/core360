import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show StringExpressionOperators;
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../backup/encrypted_backup.dart';
import '../db/app_database.dart';
import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../network/api_client.dart';
import '../utils/file_import.dart';
import '../utils/json.dart';

/// Removes every file with the user's data from this device (sign-out / device reset): documents, exports and backups made
/// here, and the copies the share sheet keeps.
Future<void> deleteLocalDocumentFiles() async {
  for (final (folder, name) in [(getApplicationDocumentsDirectory, 'documents'), (getApplicationDocumentsDirectory, 'exports'), (getTemporaryDirectory, 'share_plus')]) {
    try {
      final dir = Directory(p.join((await folder()).path, name));
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } on Object {
      // No file system access (tests) – nothing to delete.
    }
  }
}

/// Files are kept in the app's private documents folder; the Document record (metadata) syncs like any entity
/// and the binary is uploaded to the server once the record exists there.
class DocumentFiles {
  DocumentFiles(this.db, this.store, this.api);

  final AppDatabase db;
  final LocalStore store;
  final ApiClient? api;

  static const maxBytes = 25 * 1024 * 1024;
  static const _pendingPrefix = 'doc.pending.';
  static const _localPrefix = 'doc.local.';

  static const mimeByExtension = {
    'pdf': 'application/pdf',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'heic': 'image/heic',
    'txt': 'text/plain',
    'csv': 'text/csv',
    'doc': 'application/msword',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls': 'application/vnd.ms-excel',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'zip': 'application/zip',
  };

  static String? mimeFor(String fileName) => mimeByExtension[p.extension(fileName).replaceFirst('.', '').toLowerCase()];

  static Future<Directory> _dir() async {
    final dir = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'documents'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  /// Lets the user pick a file and stores it as a new document (optionally a new version of [previous]).
  /// Returns null when cancelled. Throws [ArgumentError] for unsupported or oversized files.
  Future<Json?> pickAndAdd({String category = 'attachment', String? linkedEntityType, String? linkedEntityId, Json? previous, String? title}) async {
    final PlatformFile? file;
    try {
      file = await pickImportFile(mimeByExtension.keys.toList());
    } on FormatException catch (e) {
      throw ArgumentError(e.message);
    }
    if (file == null) return null;
    final mime = mimeFor(file.name);
    if (mime == null) throw ArgumentError('This file type is not supported.');
    final size = await file.length() ?? 0;
    if (size > maxBytes) throw ArgumentError('Files must be at most 25 MB.');

    final id = newId();
    final target = File(p.join((await _dir()).path, '$id${p.extension(file.name).toLowerCase()}'));
    await target.writeAsBytes(await file.readAsBytes(), flush: true);

    final doc = await store.save(EntityType.document, {
      'id': id,
      'title': title ?? previous?.str('title') ?? p.basenameWithoutExtension(file.name),
      'category': previous?['category'] ?? category,
      'fileName': file.name,
      'contentType': mime,
      'sizeBytes': size,
      'versionLabel': previous == null ? 'v1' : 'v${(int.tryParse(previous.str('versionLabel').replaceAll(RegExp(r'\D'), '')) ?? 1) + 1}',
      'previousVersionId': previous?['id'],
      'linkedEntityType': previous?['linkedEntityType'] ?? linkedEntityType,
      'linkedEntityId': previous?['linkedEntityId'] ?? linkedEntityId,
    });
    await db.setValue('$_localPrefix$id', target.path);
    await db.setValue('$_pendingPrefix$id', '1');
    return doc;
  }

  Future<String?> localPath(String id) async {
    final path = await db.getValue('$_localPrefix$id');
    return path != null && File(path).existsSync() ? path : null;
  }

  /// Returns a local copy, downloading it from the server if this device does not have it yet.
  Future<String> ensureLocal(Json doc) async {
    final existing = await localPath(doc.id);
    if (existing != null) return existing;
    if (api == null) throw ApiException('This file is stored on another device. Sign in to download it.');
    final target = p.join((await _dir()).path, '${doc.id}${p.extension(doc.str('fileName'))}');
    try {
      await api!.dio.download('/api/v1/documents/${doc.id}/content', target);
    } catch (e) {
      throw ApiException.from(e);
    }
    await db.setValue('$_localPrefix${doc.id}', target);
    return target;
  }

  /// Opens the system share sheet (view, save to Files/Drive, send) for a document.
  Future<void> open(Json doc) async {
    final path = await ensureLocal(doc);
    await SharePlus.instance.share(ShareParams(files: [XFile(path, mimeType: doc.strOrNull('contentType'), name: doc.str('fileName'))], title: doc.str('title')));
  }

  /// Uploads binaries whose metadata already reached the server. Called by the sync engine after each push.
  Future<void> uploadPending() async {
    if (api == null) return;
    final pending = await (db.select(db.keyValues)..where((k) => k.key.like('$_pendingPrefix%'))).get();
    for (final row in pending) {
      final id = row.key.substring(_pendingPrefix.length);
      final doc = await store.get(EntityType.document, id);
      final path = await localPath(id);
      if (doc == null || path == null) {
        await db.removeValue(row.key);
        continue;
      }
      if ((doc['version'] as num? ?? 0) == 0) continue; // record not on the server yet
      try {
        await api!.dio.put(
          '/api/v1/documents/$id/content',
          data: FormData.fromMap({'file': await MultipartFile.fromFile(path, filename: doc.str('fileName'), contentType: DioMediaType.parse(doc.str('contentType', 'application/octet-stream')))}),
        );
        await db.removeValue(row.key);
      } catch (e) {
        final err = ApiException.from(e);
        if (err.status == 400) await db.removeValue(row.key); // rejected permanently (type/size); keep local copy
        if (err.isNetwork) return;
      }
    }
  }

  /// Files on this device whose document still exists, for a backup.
  Future<List<BackupFileSource>> localFiles() async {
    final out = <BackupFileSource>[];
    for (final d in await store.all(EntityType.document)) {
      final path = await localPath(d.id);
      if (path != null) out.add((id: d.id, name: d.str('fileName'), path: path));
    }
    return out;
  }

  static final _uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$', caseSensitive: false);

  /// Puts files of a backup back whose document exists and has no file here. The target name comes from the checked record id
  /// and a known file type, never from a name inside the backup. Returns the number of files.
  Future<int> restoreFiles(String backup, String password, Map<String, String> files) async {
    final targets = <String, String>{};
    for (final MapEntry(key: id, value: name) in files.entries) {
      if (!_uuid.hasMatch(id) || mimeFor(name) == null || await localPath(id) != null || await store.get(EntityType.document, id) == null) continue;
      targets[id] = p.join((await _dir()).path, '$id${p.extension(name).toLowerCase()}');
    }
    if (targets.isEmpty) return 0;
    final done = await EncryptedBackup.extract(backup, password, targets);
    for (final id in done) {
      await db.setValue('$_localPrefix$id', targets[id]!);
      await db.setValue('$_pendingPrefix$id', '1');
    }
    return done.length;
  }

  Future<void> deleteLocal(String id) async {
    final path = await localPath(id);
    if (path != null) File(path).deleteSync();
    await db.removeValue('$_localPrefix$id');
    await db.removeValue('$_pendingPrefix$id');
  }
}
