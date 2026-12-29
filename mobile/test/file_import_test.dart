import 'package:core360/core/utils/file_import.dart';
import 'package:file_picker/file_picker.dart';
// ignore: depend_on_referenced_packages
import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeFile extends PlatformFile {
  _FakeFile(this.name);

  @override
  final String name;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _FakePicker extends FilePickerPlatform {
  String? name;
  bool fail = false;
  FileType? type;
  List<String>? extensions;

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
  }) async {
    this.type = type;
    extensions = allowedExtensions;
    if (fail) throw PlatformException(code: 'explorer_not_found', message: 'No file explorer');
    return [if (name != null) _FakeFile(name!)];
  }
}

void main() {
  late _FakePicker picker;
  setUp(() => FilePickerPlatform.instance = picker = _FakePicker());
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('Android shows every file, because old versions have no MIME type for JSON', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    picker.name = 'core360-starter.JSON';
    expect((await pickImportFile(const ['json', 'txt']))?.name, 'core360-starter.JSON');
    expect(picker.type, FileType.any);
    expect(picker.extensions, isNull);
  });

  test('other platforms keep the extension filter', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    picker.name = 'backup.json';
    expect(await pickImportFile(const ['json']), isNotNull);
    expect(picker.type, FileType.custom);
    expect(picker.extensions, ['json']);
  });

  test('cancelling returns null; a wrong file or a missing picker is explained', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(await pickImportFile(const ['json']), isNull);
    picker.name = 'photo.jpg';
    await expectLater(pickImportFile(const ['json', 'txt']), throwsA(isA<FormatException>().having((e) => e.message, 'message', allOf(contains('photo.jpg'), contains('.json, .txt')))));
    picker.fail = true;
    await expectLater(pickImportFile(const ['json']), throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('No file explorer'))));
  });

  test('a file without an extension is accepted', () => expect(isImportFile('core360-starter', const ['json']), isTrue));
}
