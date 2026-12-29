import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// Lets the user pick one file to import; null when cancelled. Throws a [FormatException] with a message for the user when the file
/// has another extension or the picker cannot be used.
///
/// The Android picker filters by MIME type, not by extension, and before Android 10 the system does not know types such as JSON, so
/// those files were greyed out. On Android every file can therefore be chosen and the extension is checked here instead.
Future<PlatformFile?> pickImportFile(List<String> extensions) async {
  final List<PlatformFile> picked;
  try {
    picked = defaultTargetPlatform == TargetPlatform.android
        ? await FilePicker.pickFiles()
        : await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: extensions);
  } on PlatformException catch (e) {
    throw FormatException('Could not open the file${e.message == null ? '.' : ': ${e.message}'}');
  }
  if (picked.isEmpty) return null;
  final file = picked.first;
  if (!isImportFile(file.name, extensions)) {
    final names = [for (final e in extensions) '.$e'].join(', ');
    throw FormatException('"${file.name}" cannot be used here. Choose a file of this type: $names');
  }
  return file;
}

/// Some apps hand over files without an extension; those are accepted and checked when they are read.
bool isImportFile(String name, List<String> extensions) {
  final extension = p.extension(name).toLowerCase();
  return extension.isEmpty || extensions.contains(extension.substring(1));
}
