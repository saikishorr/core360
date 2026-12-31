import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/backup/backup_service.dart';
import '../../core/backup/encrypted_backup.dart';
import '../../core/db/local_store.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/file_import.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/widgets.dart';
import '../reports/report_exports.dart';

final lastBackupProvider = FutureProvider.autoDispose<LastBackup?>((ref) => BackupService.last(ref.watch(localStoreProvider)));

String lastBackupLabel(LastBackup? last) => last == null ? 'No backup made on this device yet' : 'Last backup ${DateFmt.relative(last.atUtc)}: ${_count(last.records, 'record')}, encrypted and checked';

String _count(int n, String noun) => '${NumberFormat.decimalPattern().format(n)} $noun${n == 1 ? '' : 's'}';

String _size(int bytes) => bytes < 1024 * 1024 ? '${(bytes / 1024).ceil()} KB' : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';

/// A backup that was opened and checked, and what restoring it would do.
typedef _Plan = ({Map<String, List<Json>> data, RestorePreview preview, DateTime? createdAtUtc, Map<String, String> files, String? path, String? password, bool temporary});

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  /// What is being done now. Buttons are off meanwhile.
  String? _busy;
  String? _done;
  String? _error;
  bool _withFiles = true;
  bool _withDeleted = true;
  _Plan? _plan;
  late final Future<List<BackupFileSource>> _files = ref.read(documentFilesProvider).localFiles();

  @override
  void dispose() {
    _dropTemporary();
    super.dispose();
  }

  void _dropTemporary() {
    if (_plan case (:final path?, temporary: true, data: _, preview: _, createdAtUtc: _, files: _, password: _)) {
      _delete(File(path));
    }
  }

  static void _delete(File file) {
    try {
      if (file.existsSync()) file.deleteSync();
    } on FileSystemException {
      // A copy in the cache folder; the system clears it later.
    }
  }

  Future<void> _run(String label, Future<void> Function() work) async {
    setState(() {
      _busy = label;
      _done = _error = null;
    });
    try {
      await work();
    } on FormatException catch (e) {
      _error = e.message;
    } on FileSystemException catch (e) {
      _error = 'The file could not be read or written${e.osError == null ? '' : ' (${e.osError!.message})'}. Check the free storage and try again.';
    } on BackupLockedException catch (e) {
      _error = '$e';
    } on Object {
      _error = 'This did not work. Nothing was changed.';
    }
    if (mounted) setState(() => _busy = null);
  }

  Future<void> _create() async {
    final password = await showDialog<String>(context: context, builder: (_) => const _NewPasswordDialog());
    if (password == null || !mounted) return;
    File? file;
    await _run('Encrypting and checking the backup…', () async {
      final folder = await exportsFolder();
      final target = File(p.join(folder.path, 'core360-${DateFormat('yyyy-MM-dd-HHmmss').format(AppTime.now())}.${EncryptedBackup.extension}'));
      final info = await BackupService.exportEncrypted(ref.read(localStoreProvider), target.path, password, files: _withFiles ? await _files : const []);
      // Only the newest backup stays inside the app.
      for (final old in folder.listSync().whereType<File>()) {
        if (old.path.endsWith('.${EncryptedBackup.extension}') && !p.equals(old.path, target.path)) old.deleteSync();
      }
      file = target;
      _done = 'Backup made and checked: ${_count(info.records, 'record')}${info.files.isEmpty ? '' : ' and ${_count(info.files.length, 'file')}'}, ${_size(target.lengthSync())}. Save it outside this phone.';
    });
    ref.invalidate(lastBackupProvider);
    if (file != null && mounted) await shareFile(file!, 'application/octet-stream');
  }

  Future<void> _readableCopy() async {
    final ok = await confirmDestructive(
      context,
      title: 'Export without encryption?',
      message: 'Anyone who gets this file can read everything in it: money, health, journal and notes. Use it to look at your data on a computer, not as a backup.',
      confirm: 'Export readable copy',
    );
    if (!ok || !mounted) return;
    await _run('Writing the readable copy…', () async {
      final file = File(p.join((await exportsFolder()).path, 'core360-readable-${AppTime.isoDate(AppTime.today())}.json'));
      await file.writeAsString(await BackupService.exportJson(ref.read(localStoreProvider)), flush: true);
      try {
        await shareFile(file, 'application/json');
      } finally {
        if (file.existsSync()) file.deleteSync();
      }
      _done = 'Readable copy exported. It is not encrypted: delete it when you no longer need it.';
    });
  }

  Future<void> _pick() async {
    PlatformFile? picked;
    await _run('Opening the file…', () async => picked = await pickImportFile(const [EncryptedBackup.extension, 'json']));
    final file = picked;
    if (file == null || !mounted) return;
    _dropTemporary();
    setState(() => _plan = null);
    if (p.extension(file.name).toLowerCase() == '.json') {
      await _run('Checking the file…', () async {
        final data = BackupService.parse(utf8.decode(await file.readAsBytes(), allowMalformed: true));
        await _show(data, null, const {}, null, null, false);
      });
      return;
    }
    // Encrypted files are read from a path; a file of another app is copied first.
    var path = file.path;
    final temporary = path == null;
    if (temporary) {
      final copy = File(p.join((await getTemporaryDirectory()).path, 'restore-${DateTime.now().microsecondsSinceEpoch}.${EncryptedBackup.extension}'));
      await _run('Opening the file…', () async {
        final sink = copy.openWrite();
        try {
          await sink.addStream(file.readAsByteStream());
        } finally {
          await sink.close();
        }
      });
      if (_error != null) return _delete(copy);
      path = copy.path;
    }
    if (!mounted) return;
    final password = await showDialog<String>(context: context, builder: (_) => const _PasswordDialog());
    final source = path;
    if (password == null || !mounted) return temporary ? _delete(File(source)) : null;
    await _run('Decrypting and checking the backup…', () async {
      final content = await EncryptedBackup.read(source, password);
      await _show(BackupService.decodeRows(content.rows), content.info.createdAtUtc, content.info.files, source, password, temporary);
    });
    if (_plan == null && temporary) _delete(File(source));
  }

  Future<void> _show(Map<String, List<Json>> data, DateTime? createdAtUtc, Map<String, String> files, String? path, String? password, bool temporary) async {
    final preview = await BackupService.preview(ref.read(localStoreProvider), data);
    _plan = (data: data, preview: preview, createdAtUtc: createdAtUtc, files: files, path: path, password: password, temporary: temporary);
    _withDeleted = true;
  }

  Future<void> _restore(_Plan plan) => _run('Restoring and checking…', () async {
        final report = await BackupService.restoreRecords(ref.read(localStoreProvider), plan.data, includeDeleted: _withDeleted);
        final files = plan.path == null ? 0 : await ref.read(documentFilesProvider).restoreFiles(plan.path!, plan.password!, plan.files);
        _dropTemporary();
        _plan = null;
        _done = [
          'Restored ${_count(report.added, 'record')}${files == 0 ? '' : ' and ${_count(files, 'file')}'}. Each one was read back from this phone.',
          if (report.verified < report.added) '${_count(report.added - report.verified, 'record')} got values filled in by the current rules.',
          if (report.skipped > 0) '${_count(report.skipped, 'record')} stayed as they were.',
        ].join(' ');
      });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final last = ref.watch(lastBackupProvider);
    final plan = _plan;
    return Scaffold(
      appBar: AppBar(title: const Text('Backup and restore')),
      body: ListView(padding: pagePadding(context), children: [
        if (_busy != null)
          AppCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Text(_busy!), const SizedBox(height: Spacing.sm), LinearProgressIndicator(semanticsLabel: _busy)])),
        if (_error != null) AppCard(accent: AppColors.danger, child: Text(_error!)),
        if (_done != null) AppCard(accent: AppColors.success, child: Text(_done!)),
        const SectionHeader('Backup'),
        Text(lastBackupLabel(last.value), style: text.bodyMedium),
        const SizedBox(height: Spacing.xs),
        Text('The file is encrypted with a password you choose and is opened again to check it. Keep it outside this phone, e.g. on Drive or a computer. Settings and sign-in are not part of it.', style: text.bodySmall),
        FutureBuilder(
          future: _files,
          builder: (context, files) => files.data?.isNotEmpty != true
              ? const SizedBox.shrink()
              : SwitchListTile(contentPadding: EdgeInsets.zero, title: Text('Include ${_count(files.data!.length, 'document file')}'), value: _withFiles, onChanged: _busy != null ? null : (v) => setState(() => _withFiles = v)),
        ),
        const SizedBox(height: Spacing.sm),
        Wrap(spacing: Spacing.sm, runSpacing: Spacing.sm, children: [
          FilledButton.icon(onPressed: _busy != null ? null : _create, icon: const Icon(Icons.lock_outline_rounded), label: const Text('Make encrypted backup')),
          OutlinedButton.icon(onPressed: _busy != null ? null : _readableCopy, icon: const Icon(Icons.description_outlined), label: const Text('Readable copy (JSON)')),
        ]),
        const SectionHeader('Restore'),
        Text('Choose a backup, a readable copy or a server export. You see what it contains before anything changes. Nothing on this phone is overwritten or deleted.', style: text.bodySmall),
        const SizedBox(height: Spacing.sm),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(onPressed: _busy != null ? null : _pick, icon: const Icon(Icons.folder_open_rounded), label: Text(plan == null ? 'Choose a file' : 'Choose another file')),
        ),
        if (plan != null) ...[const SizedBox(height: Spacing.md), _planCard(plan, text)],
        const SizedBox(height: 40),
      ]),
    );
  }

  Widget _planCard(_Plan plan, TextTheme text) {
    final v = plan.preview;
    final count = v.missingCount + (_withDeleted ? v.deleted : 0);
    final types = v.missing.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return AppCard(
      accent: AppColors.success,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(plan.createdAtUtc == null ? 'This file can be restored' : 'Backup of ${DateFmt.dateTime(AppTime.local(plan.createdAtUtc!))}, checked', style: text.titleMedium),
        const SizedBox(height: Spacing.sm),
        Text('${_count(v.missingCount, 'record')} not on this phone'),
        if (types.isNotEmpty) Text(types.map((e) => '${e.key.label}: ${e.value}').join(', '), style: text.bodySmall),
        if (v.same > 0) Text('${_count(v.same, 'record')} here already, the same'),
        if (v.different > 0) Text('${_count(v.different, 'record')} changed since: this phone keeps its version'),
        if (plan.files.isNotEmpty) Text(_count(plan.files.length, 'document file')),
        if (v.unknownTypes.isNotEmpty) Text('Not known to this version and left out: ${v.unknownTypes.join(', ')}'),
        if (v.invalid > 0) Text('${_count(v.invalid, 'record')} with an invalid id, left out'),
        if (v.deleted > 0)
          SwitchListTile(contentPadding: EdgeInsets.zero, title: Text('Bring back ${_count(v.deleted, 'record')} deleted on this phone'), value: _withDeleted, onChanged: _busy != null ? null : (x) => setState(() => _withDeleted = x)),
        const SizedBox(height: Spacing.sm),
        FilledButton(
          onPressed: _busy != null || (count == 0 && plan.files.isEmpty) ? null : () => _restore(plan),
          child: Text(count == 0 && plan.files.isEmpty ? 'Everything is here already' : count == 0 ? 'Restore missing files' : 'Restore ${_count(count, 'record')}'),
        ),
      ]),
    );
  }
}

class _NewPasswordDialog extends StatefulWidget {
  const _NewPasswordDialog();

  @override
  State<_NewPasswordDialog> createState() => _NewPasswordDialogState();
}

class _NewPasswordDialogState extends State<_NewPasswordDialog> {
  final _first = TextEditingController(), _second = TextEditingController();
  bool _show = false;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final long = _first.text.length >= EncryptedBackup.minPasswordLength;
    final ok = long && _first.text == _second.text;
    return AlertDialog(
      title: const Text('Password for this backup'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Without it nobody can open the backup, and it cannot be reset. Keep it in your password manager.'),
          const SizedBox(height: Spacing.md),
          TextField(
            controller: _first,
            autofocus: true,
            obscureText: !_show,
            enableSuggestions: false,
            autocorrect: false,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: 'Password',
              helperText: 'At least ${EncryptedBackup.minPasswordLength} characters. A sentence works well.',
              helperMaxLines: 2,
              suffixIcon: IconButton(tooltip: _show ? 'Hide password' : 'Show password', icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined), onPressed: () => setState(() => _show = !_show)),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Spacing.sm),
          TextField(
            controller: _second,
            obscureText: !_show,
            enableSuggestions: false,
            autocorrect: false,
            decoration: InputDecoration(labelText: 'Repeat password', errorText: _second.text.isNotEmpty && _first.text != _second.text ? 'The passwords differ' : null),
            onChanged: (_) => setState(() {}),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: ok ? () => Navigator.pop(context, _first.text) : null, child: const Text('Make backup')),
      ],
    );
  }
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog();

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Password of the backup'),
        content: TextField(controller: _password, autofocus: true, obscureText: true, enableSuggestions: false, autocorrect: false, decoration: const InputDecoration(labelText: 'Password'), onSubmitted: (v) => Navigator.pop(context, v)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, _password.text), child: const Text('Open')),
        ],
      );
}
