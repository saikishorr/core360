import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/assistant/ai_provider.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/integrations/github.dart';
import '../../core/integrations/ics.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/widgets.dart';
import '../assistant/assistant_screens.dart';
import '../reports/report_exports.dart';

final gitHubStatusProvider = FutureProvider.autoDispose<GitHubStatus>((ref) => ref.watch(gitHubProvider).status());

/// Every connection to the outside with its real state. What cannot be connected says why and what works instead.
class IntegrationsScreen extends ConsumerWidget {
  const IntegrationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final session = ref.watch(sessionProvider);
    final server = ref.watch(serverUrlProvider);
    final signedIn = session.mode == SessionMode.signedIn;
    final ai = ref.watch(aiSettingsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Integrations')),
      body: ListView(padding: pagePadding(context), children: [
        Text('All of these are optional. Core360 works without any of them.', style: text.bodySmall),
        const SectionHeader('Available'),
        const _GitHubCard(),
        const _CalendarCard(),
        _Integration(
          icon: Icons.smart_toy_outlined,
          name: 'Language model for the assistant',
          state: ai.provider == AiProviderKind.off ? _State.off : _State.on,
          status: ai.provider == AiProviderKind.off ? 'Off. The assistant answers on this phone from your records.' : '${ai.provider.label}, ${ai.activeModel}. Questions and the areas you allowed go to ${ai.destination}.',
          action: ('Assistant settings', () => context.push('/assistant/settings')),
        ),
        _Integration(
          icon: Icons.cloud_sync_outlined,
          name: 'Core360 server',
          state: signedIn ? _State.on : _State.off,
          status: signedIn ? 'Signed in to ${Uri.tryParse(server)?.host ?? 'your server'}. Used for sync, website checks and fund prices.' : 'Not signed in. Everything stays on this phone; website checks and fund prices need the server.',
          action: signedIn ? ('Sync status', () => context.push('/settings/sync')) : ('Sign in', () => context.push('/welcome/login')),
        ),
        _Integration(
          icon: Icons.dataset_outlined,
          name: 'Mutual fund prices (AMFI)',
          state: signedIn ? _State.on : _State.off,
          status: signedIn ? 'The server downloads the published NAV file. Each price shows its date.' : 'Needs the Core360 server. You can enter prices yourself; they are marked as manual.',
          action: ('Data sources', () => context.push('/invest/data-sources')),
        ),
        _Integration(icon: Icons.notifications_outlined, name: 'Notifications', state: _State.on, status: 'Planned and shown by this phone, without a push service. Android must allow them for Core360.', action: ('Notification settings', () => context.push('/settings/notifications'))),
        const SectionHeader('Not available'),
        const _Integration(
          icon: Icons.event_outlined,
          name: 'Google Calendar sync',
          state: _State.missing,
          status: 'Needs an OAuth client that Google issues to the app publisher; Core360 has none. The calendar file above can be imported there instead.',
        ),
        const _Integration(
          icon: Icons.cloud_outlined,
          name: 'AWS',
          state: _State.missing,
          status: 'Needs a read-only role in your AWS account and a part on the server that uses it, which does not exist yet. Accounts, servers and costs can be recorded under Infrastructure. Core360 never asks for AWS keys.',
        ),
        const _Integration(
          icon: Icons.show_chart_rounded,
          name: 'Live share prices and broker accounts',
          state: _State.missing,
          status: 'Exchange prices need a licensed data vendor, broker data a paid API. Prices you enter keep their date and are never shown as live.',
        ),
        const SizedBox(height: 40),
      ]),
    );
  }
}

enum _State {
  on('On', Icons.check_circle_outline_rounded),
  off('Off', Icons.power_settings_new_rounded),
  attention('Needs attention', Icons.warning_amber_rounded),
  missing('Not available', Icons.block_rounded);

  const _State(this.label, this.icon);

  final String label;
  final IconData icon;
}

class _Integration extends StatelessWidget {
  const _Integration({required this.icon, required this.name, required this.state, required this.status, this.action, this.children = const []});

  final IconData icon;
  final String name;
  final _State state;
  final String status;
  final (String, VoidCallback)? action;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Spacing.sm),
        child: AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(icon, color: context.mutedText),
              const SizedBox(width: Spacing.sm),
              Expanded(child: Text(name, style: Theme.of(context).textTheme.titleMedium)),
              const SizedBox(width: Spacing.sm),
              Pill(state.label, icon: state.icon, color: switch (state) { _State.on => AppColors.success, _State.attention => AppColors.warning, _ => null }),
            ]),
            const SizedBox(height: 6),
            Text(status),
            ...children,
            if (action case (final label, final onPressed)) Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: onPressed, child: Text(label))),
          ]),
        ),
      );
}

class _GitHubCard extends ConsumerWidget {
  const _GitHubCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(gitHubStatusProvider).value ?? const GitHubStatus();
    final service = ref.read(gitHubProvider);
    final now = AppTime.nowUtc();
    final expires = s.tokenExpiresUtc;
    final expired = expires != null && expires.isBefore(now);
    Future<void> change(Future<void> Function() work) async {
      await work();
      ref.invalidate(gitHubStatusProvider);
    }

    return _Integration(
      icon: Icons.code_rounded,
      name: 'GitHub',
      state: !s.enabled ? _State.off : s.lastError != null || expired ? _State.attention : _State.on,
      status: !s.enabled
          ? 'Shows commits, issues and the latest release of repositories linked to your projects. Read-only.'
          : s.lastError ?? (s.lastOkUtc == null ? 'On. Nothing has been fetched yet: open a project with a GitHub repository.' : 'Last answer ${DateFmt.dateTime(AppTime.local(s.lastOkUtc!))}.'),
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Use GitHub'),
          subtitle: const Text('Sends only the repository name to api.github.com, when you open the project.'),
          value: s.enabled,
          onChanged: (v) => change(() => service.setEnabled(v)),
        ),
        if (s.enabled) ...[
          Text(
            !s.hasToken
                ? 'No token. Public repositories work, about 12 refreshes an hour.'
                : expires == null
                    ? 'Token saved in the phone\'s secure storage.'
                    : expired
                        ? 'The token expired on ${DateFmt.date(AppTime.local(expires))}. Create a new one on GitHub.'
                        : 'Token saved in the phone\'s secure storage, valid until ${DateFmt.date(AppTime.local(expires))}.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Wrap(spacing: Spacing.sm, children: [
            TextButton(
              onPressed: () async {
                final token = await showDialog<String>(context: context, builder: (_) => const _TokenDialog());
                if (token != null) await change(() => service.setToken(token));
              },
              child: Text(s.hasToken ? 'Replace token' : 'Add token'),
            ),
            if (s.hasToken) TextButton(onPressed: () => change(() => service.setToken('')), child: const Text('Remove token')),
            TextButton(
              onPressed: () async {
                if (await confirmDestructive(context, title: 'Disconnect GitHub?', message: 'Removes the token and the saved results from this phone. Your projects stay as they are.', confirm: 'Disconnect')) await change(service.clear);
              },
              child: const Text('Disconnect'),
            ),
          ]),
        ],
      ],
    );
  }
}

class _TokenDialog extends StatefulWidget {
  const _TokenDialog();

  @override
  State<_TokenDialog> createState() => _TokenDialogState();
}

class _TokenDialogState extends State<_TokenDialog> {
  final _token = TextEditingController();

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('GitHub token'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Only needed for private repositories. On GitHub, create a fine-grained token for just these repositories with read access to Contents, Issues and Pull requests, and give it an expiry date.'),
            const SizedBox(height: Spacing.md),
            TextField(controller: _token, autofocus: true, obscureText: true, enableSuggestions: false, autocorrect: false, decoration: const InputDecoration(labelText: 'Token'), onChanged: (_) => setState(() {})),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: _token.text.trim().isEmpty ? null : () => Navigator.pop(context, _token.text), child: const Text('Save')),
        ],
      );
}

class _CalendarCard extends ConsumerStatefulWidget {
  const _CalendarCard();

  @override
  ConsumerState<_CalendarCard> createState() => _CalendarCardState();
}

class _CalendarCardState extends ConsumerState<_CalendarCard> {
  bool _shifts = true;
  bool _details = false;

  Future<void> _export() async {
    final s = await ref.read(snapshotProvider.future);
    final now = AppTime.nowUtc();
    final picked = icsSelection(s[EntityType.calendarEvent], _shifts ? s[EntityType.workShift] : const [], now);
    final count = picked.events.length + picked.shifts.length;
    if (count == 0) {
      if (mounted) showSnack(context, 'No events in the next 90 days');
      return;
    }
    await saveAndShare(Uint8List.fromList(utf8.encode(icsCalendar(events: picked.events, shifts: picked.shifts, nowUtc: now, details: _details))), 'core360-calendar-${AppTime.isoDate(AppTime.today())}.ics', 'text/calendar');
    if (mounted) showSnack(context, '$count entr${count == 1 ? 'y' : 'ies'} exported');
  }

  @override
  Widget build(BuildContext context) => _Integration(
        icon: Icons.edit_calendar_outlined,
        name: 'Calendar file',
        state: _State.on,
        status: 'Exports the next 90 days as an .ics file for Google Calendar, Outlook or a phone calendar. It is a copy: later changes are not transferred.',
        action: ('Export calendar file', _export),
        children: [
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Include work shifts'), value: _shifts, onChanged: (v) => setState(() => _shifts = v)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Include places and descriptions'), value: _details, onChanged: (v) => setState(() => _details = v)),
        ],
      );
}
