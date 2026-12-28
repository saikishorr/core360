import 'dart:convert';
import 'dart:io';
import '../home_widgets/widget_settings.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../../app.dart';
import '../../core/backup/backup_service.dart';
import '../onboarding/starter_import.dart';
import '../reports/report_exports.dart';
import '../media/live_radio_screen.dart';
import '../shiftwork/forecast_screens.dart';
import '../../core/domain/snapshot.dart';
import '../../core/config/app_config.dart';
import '../../core/db/app_database.dart';
import '../../core/network/api_client.dart';
import '../../core/notifications/notification_planner.dart';
import '../../core/notifications/notification_service.dart';
import '../../core/providers.dart';
import '../../core/security/app_lock.dart';
import '../../core/sync/sync_engine.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';

final settingsRoutes = <RouteBase>[
  ...actionWidgetRoutes,
  GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
  GoRoute(path: '/settings/sync', builder: (_, _) => const SyncScreen()),
  GoRoute(path: '/settings/pin', builder: (_, _) => const SetPinScreen()),
  GoRoute(path: '/settings/notifications', builder: (_, _) => const NotificationSettingsScreen()),
];

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final lock = ref.watch(appLockProvider);
    final theme = ref.watch(themeModeProvider);
    final sync = ref.watch(syncStatusProvider);
    final signedIn = session.mode == SessionMode.signedIn;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings & profile')),
      body: ListView(padding: Spacing.page, children: [
        AppCard(
          child: Row(children: [
            CircleAvatar(radius: 26, child: Text(session.displayName.characters.first.toUpperCase())),
            const SizedBox(width: Spacing.md),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(session.displayName, style: Theme.of(context).textTheme.titleMedium),
                Text(signedIn ? session.user['email'] as String? ?? '' : 'Local-only profile on this device', style: Theme.of(context).textTheme.bodySmall),
                Text('Time zone: ${session.timeZone} · Currency: INR', style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
            IconButton(tooltip: 'Edit profile', icon: const Icon(Icons.edit_outlined), onPressed: () => _editProfile(context, ref)),
          ]),
        ),
        const SectionHeader('Appearance'),
        SegmentedButton<ThemeMode>(
          segments: const [
            ButtonSegment(value: ThemeMode.system, label: Text('System'), icon: Icon(Icons.brightness_auto)),
            ButtonSegment(value: ThemeMode.light, label: Text('Light'), icon: Icon(Icons.light_mode_outlined)),
            ButtonSegment(value: ThemeMode.dark, label: Text('Dark'), icon: Icon(Icons.dark_mode_outlined)),
          ],
          selected: {theme},
          onSelectionChanged: (v) => ref.read(themeModeProvider.notifier).set(v.first),
        ),
        ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.dashboard_customize_outlined), title: const Text('Customise dashboard'), onTap: () => context.push('/dashboard/customize')),
        ListTile(title: const Text('Hide sensitive values on widgets'), subtitle: const Text('Widget privacy and quick actions'), onTap: () => context.push('/settings/widgets')),
        const SectionHeader('Security'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.pin_outlined),
          title: const Text('App lock with PIN'),
          subtitle: const Text('Required on launch and after inactivity'),
          value: lock.pinEnabled,
          onChanged: (v) async {
            if (v) {
              await context.push('/settings/pin');
            } else if (await confirmDestructive(context, title: 'Turn off app lock?', message: 'Anyone with your phone could open Core360.', confirm: 'Turn off')) {
              await ref.read(appLockProvider.notifier).disable();
            }
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.fingerprint),
          title: const Text('Biometric unlock'),
          value: lock.biometricEnabled,
          onChanged: lock.pinEnabled
              ? (v) async {
                  final ok = await ref.read(appLockProvider.notifier).setBiometric(v);
                  if (!ok && context.mounted) showSnack(context, 'Biometrics are not available on this device', error: true);
                }
              : null,
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.timer_outlined),
          title: const Text('Auto-lock after'),
          enabled: lock.pinEnabled,
          trailing: DropdownButton<int>(
            value: lock.autoLockMinutes,
            items: const [DropdownMenuItem(value: 0, child: Text('Immediately')), DropdownMenuItem(value: 1, child: Text('1 min')), DropdownMenuItem(value: 2, child: Text('2 min')), DropdownMenuItem(value: 5, child: Text('5 min')), DropdownMenuItem(value: 15, child: Text('15 min'))],
            onChanged: lock.pinEnabled ? (v) => ref.read(appLockProvider.notifier).setAutoLock(v ?? 2) : null,
          ),
        ),
        if (lock.pinEnabled) ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.lock_outline), title: const Text('Lock now'), onTap: ref.read(appLockProvider.notifier).lockNow),
        if (signedIn) ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.password), title: const Text('Change password'), onTap: () => _changePassword(context, ref)),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.tune),
          title: const Text('Planning settings'),
          subtitle: const Text('Sleep target and commute (sleep debt, energy forecast, weekly capacity)'),
          onTap: () async {
            final s = await ref.read(snapshotProvider.future);
            if (context.mounted) await openPlanningSettings(context, s);
          },
        ),
        ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.fitness_center), title: const Text('Fitness'), subtitle: const Text('Goal, workout program and diet targets'), onTap: () => context.push('/life/fitness/setup')),
        const SectionHeader('Media'),
        const RadioSettings(),
        const SectionHeader('Notifications'),
        ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.notifications_outlined), title: const Text('Notification preferences'), subtitle: const Text('Categories and quiet hours'), onTap: () => context.push('/settings/notifications')),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.sensors_outlined),
          title: const Text('Passive signals'),
          subtitle: const Text('Opt-in: sleep, study and shift times from your phone, payment capture'),
          onTap: () => context.push('/settings/signals'),
        ),
        const SectionHeader('Data & sync'),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.sync),
          title: const Text('Sync status'),
          subtitle: Text(signedIn ? _syncLabel(sync) : 'Local-only. Sign in to back up and sync across devices.'),
          onTap: () => context.push('/settings/sync'),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.upload_file_outlined),
          title: const Text('Import my starter file'),
          subtitle: const Text('Habits, goals, savings, projects, career… from a filled-in template'),
          onTap: () => _importStarter(context, ref),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.description_outlined),
          title: const Text('Get the starter template'),
          subtitle: const Text('Share the template to fill in (e.g. with ChatGPT), then import it'),
          onTap: () => _shareTemplate(context),
        ),
        ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.save_alt), title: const Text('Back up to a file'), subtitle: const Text('Every record on this device as JSON (save to Drive, email…)'), onTap: () => _backup(context, ref)),
        ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.settings_backup_restore), title: const Text('Restore from a backup file'), subtitle: const Text('Adds missing records; never overwrites existing ones'), onTap: () => _restore(context, ref)),
        if (!signedIn) ...[
          ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.cloud_upload_outlined), title: const Text('Create account & back up'), onTap: () => context.push('/welcome/register')),
          ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.login), title: const Text('Sign in to existing account'), onTap: () => context.push('/welcome/login')),
        ],
        if (signedIn) ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.download_outlined), title: const Text('Export all my data'), subtitle: const Text('Every record on the server as a JSON file (save to Drive, email…)'), onTap: () => _export(context, ref)),
        const SectionHeader('Account'),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.logout),
          title: Text(signedIn ? 'Sign out' : 'Reset this device'),
          subtitle: Text(signedIn ? 'Removes all Core360 data from this device' : 'Deletes your local-only data permanently'),
          onTap: () async {
            final pending = ref.read(syncStatusProvider).pending;
            final ok = await confirmDestructive(
              context,
              title: signedIn ? 'Sign out?' : 'Delete all local data?',
              message: signedIn
                  ? '${pending > 0 ? '$pending change(s) have not synced yet and will be lost. ' : ''}Local data on this device will be erased.'
                  : 'Nothing has been backed up. This cannot be undone.',
              confirm: signedIn ? 'Sign out' : 'Delete',
            );
            if (ok) await ref.read(sessionProvider.notifier).signOut();
          },
        ),
        if (signedIn)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.delete_forever_outlined, color: AppColors.danger),
            title: const Text('Delete account', style: TextStyle(color: AppColors.danger)),
            subtitle: const Text('Permanently deletes your account and all data on the server'),
            onTap: () => _deleteAccount(context, ref),
          ),
        const SizedBox(height: Spacing.xl),
        Center(child: Text('${AppConfig.appName} · ${AppConfig.tagline}', style: Theme.of(context).textTheme.bodySmall)),
        const SizedBox(height: Spacing.xl),
      ]),
    );
  }

  String _syncLabel(SyncStatus s) => switch (s.phase) {
        SyncPhase.syncing => 'Syncing…',
        SyncPhase.offline => 'Offline · ${s.pending} pending',
        SyncPhase.error => s.message ?? 'Error',
        _ => s.needsAttention ? '${s.conflicts} conflict(s), ${s.rejected} rejected' : s.lastSyncedAt == null ? 'Not synced yet' : 'Last synced ${DateFmt.dateTime(s.lastSyncedAt!)}',
      };

  Future<void> _backup(BuildContext context, WidgetRef ref) async {
    final json = await BackupService.exportJson(ref.read(localStoreProvider));
    final file = await saveAndShare(Uint8List.fromList(utf8.encode(json)), 'core360-backup-${AppTime.isoDate(AppTime.today())}.json', 'application/json');
    if (context.mounted) showSnack(context, 'Backup saved (${(file.lengthSync() / 1024).toStringAsFixed(0)} KB). Store it somewhere safe – it is not encrypted.');
  }

  Future<void> _importStarter(BuildContext context, WidgetRef ref) async {
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['json', 'txt']);
    if (picked.isEmpty) return;
    try {
      final report = await StarterImport.run(ref.read(localStoreProvider), utf8.decode(await picked.first.readAsBytes(), allowMalformed: true));
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Starter file imported'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(report.summary()),
              if (report.added.isNotEmpty) ...[const SizedBox(height: 8), Text(report.added.entries.map((e) => '${e.key}: ${e.value}').join('\n'))],
              if (report.problems.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text('Not imported (fix and import again):', style: TextStyle(fontWeight: FontWeight.w600)),
                Text(report.problems.join('\n'), style: const TextStyle(color: AppColors.danger)),
              ],
            ]),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
        ),
      );
    } on FormatException catch (e) {
      if (context.mounted) showSnack(context, e.message, error: true);
    }
  }

  Future<void> _shareTemplate(BuildContext context) async {
    final json = await rootBundle.loadString('assets/starter/core360-starter-template.json');
    await saveAndShare(Uint8List.fromList(utf8.encode(json)), 'core360-starter.json', 'application/json');
  }

  Future<void> _restore(BuildContext context, WidgetRef ref) async {
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['json']);
    if (picked.isEmpty) return;
    try {
      final report = await BackupService.restore(ref.read(localStoreProvider), utf8.decode(await picked.first.readAsBytes()));
      if (context.mounted) showSnack(context, 'Restored ${report.added} record(s); ${report.skipped} already existed.');
    } on FormatException catch (e) {
      if (context.mounted) showSnack(context, e.message, error: true);
    }
  }

  Future<void> _editProfile(BuildContext context, WidgetRef ref) async {
    final session = ref.read(sessionProvider);
    final name = TextEditingController(text: session.user['displayName'] as String? ?? '');
    final tz = TextEditingController(text: session.timeZone);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Profile'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Display name')),
          const SizedBox(height: 12),
          TextField(controller: tz, decoration: const InputDecoration(labelText: 'Time zone (IANA)', helperText: 'e.g. Asia/Kolkata')),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save'))],
      ),
    );
    if (ok != true) return;
    final update = {'displayName': name.text.trim(), 'timeZone': tz.text.trim().isEmpty ? AppConfig.defaultTimeZone : tz.text.trim()};
    final api = ref.read(apiClientProvider);
    try {
      if (session.mode == SessionMode.signedIn && api != null) {
        final user = await api.put('/api/v1/account/profile', update) as Map;
        await ref.read(sessionProvider.notifier).updateUser(user.cast<String, dynamic>());
      } else {
        await ref.read(sessionProvider.notifier).updateUser(update);
      }
    } on ApiException catch (e) {
      if (context.mounted) showSnack(context, e.fieldError('timeZone') ?? e.message, error: true);
    }
  }

  Future<void> _changePassword(BuildContext context, WidgetRef ref) async {
    final current = TextEditingController();
    final next = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Change password'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: current, obscureText: true, decoration: const InputDecoration(labelText: 'Current password')),
          const SizedBox(height: 12),
          TextField(controller: next, obscureText: true, decoration: const InputDecoration(labelText: 'New password', helperText: '8+ characters, letters and numbers')),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Change'))],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(sessionProvider.notifier).changePassword(current.text, next.text);
      if (context.mounted) showSnack(context, 'Password changed. Other devices will need to sign in again.');
    } on ApiException catch (e) {
      if (context.mounted) showSnack(context, e.fieldError('currentPassword') ?? e.fieldError('newPassword') ?? e.message, error: true);
    }
  }

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    try {
      final file = await saveServerExport(ref.read(apiClientProvider)!);
      await ref.read(databaseProvider).setValue('export.last', AppTime.isoUtc(AppTime.nowUtc()));
      if (context.mounted) showSnack(context, 'Export saved (${(file.lengthSync() / 1024).toStringAsFixed(0)} KB). Store it somewhere safe – it is not encrypted.');
    } on ApiException catch (e) {
      if (context.mounted) showSnack(context, e.message, error: true);
    }
  }

  Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
    final password = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete account permanently?'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('All your data will be deleted from the server and this device. This cannot be undone.'),
          const SizedBox(height: 12),
          TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'Confirm with your password')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: AppColors.danger), onPressed: () => Navigator.pop(c, true), child: const Text('Delete forever')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(apiClientProvider)!.post('/api/v1/account/delete', {'password': password.text});
      await ref.read(sessionProvider.notifier).signOut(revoke: false);
    } on ApiException catch (e) {
      if (context.mounted) showSnack(context, e.fieldError('password') ?? e.message, error: true);
    }
  }
}

/// Downloads everything the server holds into one file and offers to share it. "Restore from a backup file" accepts it.
Future<File> saveServerExport(ApiClient api) async {
  final data = await api.get('/api/v1/account/export');
  final json = const JsonEncoder.withIndent('  ').convert(data);
  return saveAndShare(Uint8List.fromList(utf8.encode(json)), 'core360-server-export-${AppTime.isoDate(AppTime.today())}.json', 'application/json');
}

/// Sync status plus side-by-side conflict resolution and rejected-change handling.
class SyncScreen extends ConsumerWidget {
  const SyncScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(syncStatusProvider);
    final db = ref.watch(databaseProvider);
    final engine = ref.watch(syncEngineProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Sync')),
      body: StreamBuilder<List<OutboxData>>(
        stream: db.select(db.outbox).watch(),
        builder: (context, snap) {
          final items = snap.data ?? const [];
          final attention = items.where((o) => o.status != OutboxStatus.pending).toList();
          return ListView(padding: Spacing.page, children: [
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(switch (status.phase) {
                  SyncPhase.disabled => 'Local-only mode – sign in to sync',
                  SyncPhase.syncing => 'Syncing…',
                  SyncPhase.offline => 'You are offline. Changes are saved on this device.',
                  SyncPhase.error => 'Sync error: ${status.message}',
                  SyncPhase.idle => status.pending == 0 ? 'Everything is up to date' : '${status.pending} change(s) waiting',
                }, style: Theme.of(context).textTheme.titleSmall),
                if (status.lastSyncedAt != null) Text('Last synced ${DateFmt.dateTime(status.lastSyncedAt!)}', style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: Spacing.md),
                FilledButton.icon(onPressed: status.phase == SyncPhase.disabled ? null : () => engine.sync(force: true), icon: const Icon(Icons.sync), label: const Text('Sync now')),
              ]),
            ),
            if (attention.isNotEmpty) const SectionHeader('Needs your decision'),
            for (final o in attention) _ConflictCard(item: o, engine: engine),
            SectionHeader('Pending changes (${items.where((o) => o.status == OutboxStatus.pending).length})'),
            for (final o in items.where((o) => o.status == OutboxStatus.pending).take(50))
              ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.cloud_upload_outlined, size: 18), title: Text('${o.operation == 'delete' ? 'Delete' : 'Save'} ${o.entityType}'), subtitle: Text(DateFmt.dateTime(DateTime.fromMillisecondsSinceEpoch(o.createdAtMs)))),
          ]);
        },
      ),
    );
  }
}

class _ConflictCard extends StatelessWidget {
  const _ConflictCard({required this.item, required this.engine});

  final OutboxData item;
  final SyncEngine engine;

  @override
  Widget build(BuildContext context) {
    final conflict = item.status == OutboxStatus.conflict;
    final local = item.payload == null ? const <String, dynamic>{} : jsonDecodeSafe(item.payload!);
    final server = item.serverPayload == null ? const <String, dynamic>{} : jsonDecodeSafe(item.serverPayload!);
    const ignore = {'version', 'updatedAtUtc', 'createdAtUtc', 'userId', 'isDeleted', 'deletedAtUtc'};
    final diffs = {...local.keys, ...server.keys}.where((k) => !ignore.contains(k) && '${local[k]}' != '${server[k]}').toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.sm),
      child: AppCard(
        accent: conflict ? AppColors.warning : AppColors.danger,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${conflict ? 'Conflict' : 'Rejected'}: ${item.entityType}', style: Theme.of(context).textTheme.titleSmall),
          if (item.lastError != null) Text(item.lastError!, style: Theme.of(context).textTheme.bodySmall),
          if (conflict && diffs.isNotEmpty) ...[
            const SizedBox(height: Spacing.sm),
            Table(columnWidths: const {0: FlexColumnWidth(1.2), 1: FlexColumnWidth(2), 2: FlexColumnWidth(2)}, children: [
              const TableRow(children: [Text('Field', style: TextStyle(fontWeight: FontWeight.w600)), Text('This device', style: TextStyle(fontWeight: FontWeight.w600)), Text('Server', style: TextStyle(fontWeight: FontWeight.w600))]),
              for (final k in diffs.take(8)) TableRow(children: [Text(k), Text('${local[k] ?? '—'}'), Text('${server[k] ?? '—'}')]),
            ]),
          ],
          const SizedBox(height: Spacing.sm),
          Wrap(spacing: 8, children: [
            if (conflict) ...[
              OutlinedButton(onPressed: () => engine.keepServer(item), child: const Text('Keep server')),
              FilledButton(onPressed: () => engine.keepMine(item), child: const Text('Keep mine')),
            ] else ...[
              OutlinedButton(onPressed: () => engine.discard(item), child: const Text('Discard change')),
              FilledButton(onPressed: () => engine.retry(item), child: const Text('Try again')),
            ],
          ]),
        ]),
      ),
    );
  }
}

class NotificationSettingsScreen extends ConsumerStatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  ConsumerState<NotificationSettingsScreen> createState() => _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState extends ConsumerState<NotificationSettingsScreen> {
  NotificationPrefs? _prefs;

  @override
  void initState() {
    super.initState();
    ref.read(notificationServiceProvider).prefs().then((p) => setState(() => _prefs = p));
  }

  Future<void> _save(NotificationPrefs p) async {
    setState(() => _prefs = p);
    await ref.read(notificationServiceProvider).savePrefs(p);
  }

  String _fmt(int? m) => m == null ? 'Off' : '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final p = _prefs;
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: p == null
          ? const SkeletonList()
          : ListView(padding: Spacing.page, children: [
              const SectionHeader('Quiet hours'),
              Text('Notifications that fall in quiet hours are delivered when they end.', style: Theme.of(context).textTheme.bodySmall),
              Row(children: [
                Expanded(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('From'),
                    subtitle: Text(_fmt(p.quietStartMinutes)),
                    onTap: () async {
                      final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 22, minute: 0));
                      if (t != null) await _save(p.copyWith(quietStartMinutes: t.hour * 60 + t.minute, quietEndMinutes: p.quietEndMinutes ?? 7 * 60));
                    },
                  ),
                ),
                Expanded(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Until'),
                    subtitle: Text(_fmt(p.quietEndMinutes)),
                    onTap: () async {
                      final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 7, minute: 0));
                      if (t != null) await _save(p.copyWith(quietEndMinutes: t.hour * 60 + t.minute, quietStartMinutes: p.quietStartMinutes ?? 22 * 60));
                    },
                  ),
                ),
                if (p.quietStartMinutes != null) IconButton(tooltip: 'Turn off quiet hours', icon: const Icon(Icons.close), onPressed: () => _save(p.copyWith(clearQuiet: true))),
              ]),
              const SectionHeader('Categories'),
              for (final c in NotifyCategory.values)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(c.label),
                  subtitle: NotifyCategory.optInOnly.contains(c) ? const Text('Off unless you switch it on · respects quiet hours') : null,
                  value: p.isEnabled(c),
                  onChanged: (on) => _save(NotifyCategory.optInOnly.contains(c)
                      ? p.copyWith(enabledOptIn: on ? {...p.enabledOptIn, c} : ({...p.enabledOptIn}..remove(c)))
                      : p.copyWith(disabled: on ? ({...p.disabled}..remove(c)) : {...p.disabled, c})),
                ),
            ]),
    );
  }
}
