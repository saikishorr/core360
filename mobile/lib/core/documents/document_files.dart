import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show StringExpressionOperators;
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../db/app_database.dart';
import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../network/api_client.dart';
import '../utils/file_import.dart';
import '../utils/json.dart';

/// Removes every locally stored document file (sign-out / device reset).
Future<void> deleteLocalDocumentFiles() async {
  try {
    final dir = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'documents'));
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  } on Object {
    // No file system access (tests) – nothing to delete.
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

  Future<void> deleteLocal(String id) async {
    final path = await localPath(id);
    if (path != null) File(path).deleteSync();
    await db.removeValue('$_localPrefix$id');
    await db.removeValue('$_pendingPrefix$id');
  }
}
