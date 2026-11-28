import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/platform/signals.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../reports/report_exports.dart';
import 'drafts_screens.dart';

final signalsRoutes = <RouteBase>[
  GoRoute(path: '/settings/signals', builder: (_, _) => const SignalsScreen()),
  GoRoute(path: '/settings/signals/explain/:kind', builder: (_, s) => SignalExplainScreen(kind: SignalKind.values.byName(s.pathParameters['kind']!))),
  GoRoute(path: '/settings/signals/data', builder: (_, _) => const SignalDataScreen()),
  GoRoute(path: '/settings/signals/apps/:list', builder: (_, s) => AppPickerScreen(list: s.pathParameters['list']!)),
];

enum SignalKind {
  usage(
    'Screen & app usage',
    Icons.phone_android,
    reads: 'When the screen turns on and off, when you unlock, and how long the apps you choose ("distraction" and "study" apps) are in the foreground.',
    keeps: 'Daily totals only: screen-on minutes, unlocks, your longest phone-free stretch, a sleep estimate, late-night screen time and minutes in your chosen apps.',
    gives: 'A pre-filled sleep entry to confirm, sleep disruptions, study time suggestions and distraction insights.',
    permission: 'Usage access (you switch it on for Core360 in system settings).',
  ),
  steps(
    'Steps & movement',
    Icons.directions_walk,
    reads: "The phone's step counter, once every few hours.",
    keeps: 'Steps per day and the longest still stretch during your shift.',
    gives: 'Movement on shift days and step totals without a fitness app.',
    permission: 'Physical activity.',
  ),
  location(
    'Workplace arrival & departure',
    Icons.location_on_outlined,
    reads: 'Only whether you enter or leave one place you set as your workplace (a 150 m circle). The workplace position stays on this phone.',
    keeps: 'Your first arrival and last departure time each day – no other locations, ever.',
    gives: 'Suggested actual shift start and end, overtime against your planned shift, and commute time. If you say no, shift times stay manual.',
    permission: 'Location "Allow all the time" – Android needs it to notice arrivals while Core360 is closed.',
  ),
  payments(
    'Payment capture',
    Icons.receipt_long_outlined,
    reads: 'Notifications from the payment, bank, UPI and food-delivery apps on your allow-list only. The text is read once to find the amount, merchant, debit/credit and time, then thrown away.',
    keeps: 'Only those parsed fields, as a draft. Nothing is posted until you confirm it (in the close-out, the drafts list or the notification).',
    gives: 'Expenses that fill themselves in, meal suggestions for food orders, subscription suggestions and a payday checklist.',
    permission: 'Notification access (you switch it on for Core360 in system settings).',
  ),
  interruptions(
    'Interruption counts',
    Icons.notifications_paused_outlined,
    reads: 'That a notification arrived – from any app.',
    keeps: 'How many notifications arrived in each hour of the day. Never the app, the content or who it was from.',
    gives: 'Insights about interruption peaks during your study blocks and sleep.',
    permission: 'Notification access (shared with payment capture).',
  );

  const SignalKind(this.title, this.icon, {required this.reads, required this.keeps, required this.gives, required this.permission});

  final String title;
  final IconData icon;
  final String reads;
  final String keeps;
  final String gives;
  final String permission;
}

bool _enabled(SignalSettings s, SignalKind k) => switch (k) {
      SignalKind.usage => s.usage,
      SignalKind.steps => s.steps,
      SignalKind.location => s.location,
      SignalKind.payments => s.payments,
      SignalKind.interruptions => s.interruptions,
    };

SignalSettings _set(SignalSettings s, SignalKind k, bool on) => switch (k) {
      SignalKind.usage => s.copyWith(usage: on),
      SignalKind.steps => s.copyWith(steps: on),
      SignalKind.location => s.copyWith(location: on),
      SignalKind.payments => s.copyWith(payments: on),
      SignalKind.interruptions => s.copyWith(interruptions: on),
    };

const _unavailableExplanation = 'The lite build does not include notification access; manual transaction entry is still available.';

bool _available(SignalsState st, SignalKind k) =>
    (k != SignalKind.payments && k != SignalKind.interruptions) || st.notificationCaptureAvailable;

bool _permitted(SignalsState st, SignalKind k) => switch (k) {
      SignalKind.usage => st.can('usageAccess'),
      SignalKind.steps => st.can('activityRecognition') && st.can('stepSensor'),
      SignalKind.location => st.can('backgroundLocation'),
      SignalKind.payments || SignalKind.interruptions => st.can('notificationAccess'),
    };

/// Optional sections added by later features (payment capture). Each receives the current state.
final signalsExtraSections = <Widget Function(BuildContext context, WidgetRef ref, SignalsState state)>[];

class SignalsScreen extends ConsumerStatefulWidget {
  const SignalsScreen({super.key});

  @override
  ConsumerState<SignalsScreen> createState() => _SignalsScreenState();
}

class _SignalsScreenState extends ConsumerState<SignalsScreen> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Permissions are granted in system settings: re-check when the user comes back.
    _lifecycle = AppLifecycleListener(onResume: () => ref.read(signalsProvider.notifier).refreshStatus());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(signalsProvider);
    final n = ref.read(signalsProvider.notifier);
    final s = st.settings;
    return Scaffold(
      appBar: AppBar(title: const Text('Passive signals')),
      body: !st.supported
          ? const EmptyState(icon: Icons.phone_android, title: 'Android only', message: 'Passive signals use Android system features.')
          : ListView(padding: Spacing.page, children: [
              const AppCard(
                child: Text('Let your phone fill in sleep, study and shift times for you to confirm. Every signal is off until you turn it on. '
                    'Core360 reads them when you open the app and once every few hours (only when the battery is not low) – no background service, no polling. '
                    'Only daily totals are kept; raw activity never leaves your phone.'),
              ),
              if (st.can('approximateScreen'))
                const Padding(
                  padding: EdgeInsets.only(top: Spacing.sm),
                  child: Text('On this Android version screen sessions are estimated from app activity and are marked "approximate".'),
                ),
              const SectionHeader('Signals'),
              for (final k in SignalKind.values)
                if (!_available(st, k))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(k.icon),
                    title: Text(k.title),
                    subtitle: const Text('Not available in this build\n$_unavailableExplanation'),
                  )
                else
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: Icon(k.icon),
                    title: Text(k.title),
                    subtitle: Text(_enabled(s, k) && !_permitted(st, k) ? 'Permission missing – tap to fix' : k.gives),
                    value: _enabled(s, k),
                    onChanged: (on) async {
                      if (!on) return n.update(_set(s, k, false));
                      await context.push('/settings/signals/explain/${k.name}');
                    },
                  ),
              if (s.usage) ...[
                const SectionHeader('Your apps'),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.sentiment_dissatisfied_outlined),
                  title: const Text('Distraction apps'),
                  subtitle: Text(s.distractionApps.isEmpty ? 'None chosen' : '${s.distractionApps.length} app(s)'),
                  onTap: () => context.push('/settings/signals/apps/distraction'),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.school_outlined),
                  title: const Text('Study apps'),
                  subtitle: Text(s.studyApps.isEmpty ? 'None chosen' : '${s.studyApps.length} app(s) – their minutes in study blocks are suggested as study time'),
                  onTap: () => context.push('/settings/signals/apps/study'),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.timer_outlined),
                  title: const Text('Doomscroll threshold'),
                  subtitle: Text('Unbroken distraction sessions longer than ${s.doomscrollMinutes} min during study blocks'),
                  trailing: DropdownButton<int>(
                    value: s.doomscrollMinutes,
                    items: [for (final m in const [15, 20, 30, 45, 60]) DropdownMenuItem(value: m, child: Text('$m min'))],
                    onChanged: (m) => n.update(s.copyWith(doomscrollMinutes: m)),
                  ),
                ),
              ],
              if (s.location) ...[
                const SectionHeader('Workplace'),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.business_outlined),
                  title: Text(st.can('workplaceSet') ? 'Workplace is set' : 'Set your workplace'),
                  subtitle: const Text('Stand at work and tap to use your current position (kept on this phone only)'),
                  onTap: () async {
                    final ok = await n.setWorkplaceHere();
                    if (context.mounted) showSnack(context, ok ? 'Workplace saved' : 'Could not get your location', error: !ok);
                  },
                  trailing: st.can('workplaceSet') ? IconButton(tooltip: 'Clear workplace', icon: const Icon(Icons.close), onPressed: n.clearWorkplace) : null,
                ),
              ],
              if (s.payments && st.notificationCaptureAvailable) ...[
                const SectionHeader('Payment capture'),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.playlist_add_check),
                  title: const Text('Allowed apps'),
                  subtitle: Text('${s.paymentApps.length} payment, bank, UPI and food apps'),
                  onTap: () => context.push('/settings/signals/apps/payment'),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.notifications_active_outlined),
                  title: const Text('Ask right after each payment'),
                  subtitle: const Text('A notification with Add / Ignore'),
                  value: s.askAfterPayment,
                  onChanged: (v) => n.update(s.copyWith(askAfterPayment: v)),
                ),
                ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.checklist), title: const Text('Payday checklist'), subtitle: const Text('Steps added when your salary arrives'), onTap: () => editPaydayChecklist(context, ref)),
                ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.receipt_long_outlined), title: const Text('Payment drafts'), onTap: () => context.push('/finance/drafts')),
              ],
              for (final section in signalsExtraSections) section(context, ref, st),
              const SectionHeader('Your data'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.cloud_sync_outlined),
                title: const Text('Sync signal data to my server'),
                subtitle: const Text('Off: daily totals stay on this phone only'),
                value: s.syncToServer,
                onChanged: (v) => n.update(s.copyWith(syncToServer: v)),
              ),
              ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.table_chart_outlined), title: const Text('View signal data'), onTap: () => context.push('/settings/signals/data')),
              ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.ios_share), title: const Text('Export signal data (JSON)'), onTap: () => exportSignalData(context, ref)),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.delete_outline, color: AppColors.danger),
                title: const Text('Delete all signal data'),
                subtitle: const Text('Removes daily totals here (and on the server if synced) and resets the phone-side state'),
                onTap: () async {
                  final ok = await confirmDestructive(context, title: 'Delete all signal data?', message: 'Confirmed records such as sleep entries are kept.');
                  if (!ok) return;
                  await n.deleteAll();
                  if (context.mounted) showSnack(context, 'Signal data deleted');
                },
              ),
              const SizedBox(height: 40),
            ]),
    );
  }
}

Future<void> exportSignalData(BuildContext context, WidgetRef ref) async {
  final days = await ref.read(localStoreProvider).all(EntityType.signalDay);
  final bytes = Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ').convert({'exportedAtUtc': AppTime.isoUtc(AppTime.nowUtc()), 'signalDays': days})));
  try {
    await saveAndShare(bytes, 'core360-signals-${AppTime.isoDate(AppTime.today())}.json', 'application/json');
  } on Object catch (e) {
    if (context.mounted) showSnack(context, 'Export failed: $e', error: true);
  }
}

/// What a signal reads, keeps and never stores – shown before any permission is requested.
class SignalExplainScreen extends ConsumerStatefulWidget {
  const SignalExplainScreen({super.key, required this.kind});

  final SignalKind kind;

  @override
  ConsumerState<SignalExplainScreen> createState() => _SignalExplainScreenState();
}

class _SignalExplainScreenState extends ConsumerState<SignalExplainScreen> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => ref.read(signalsProvider.notifier).refreshStatus());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _grant() async {
    if (!_available(ref.read(signalsProvider), widget.kind)) return;
    final n = ref.read(signalsProvider.notifier);
    switch (widget.kind) {
      case SignalKind.usage:
        await n.openUsageAccessSettings();
      case SignalKind.steps:
        await n.requestPermission('activityRecognition');
      case SignalKind.location:
        if (!ref.read(signalsProvider).can('fineLocation') && !await n.requestPermission('fineLocation')) return;
        if (!await n.requestPermission('backgroundLocation')) await n.openAppSettings();
      case SignalKind.payments || SignalKind.interruptions:
        await n.openNotificationAccessSettings();
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.kind;
    final st = ref.watch(signalsProvider);
    if (!_available(st, k)) {
      return Scaffold(
        appBar: AppBar(title: Text(k.title)),
        body: const EmptyState(icon: Icons.notifications_off_outlined, title: 'Not available in this build', message: _unavailableExplanation),
      );
    }
    final permitted = _permitted(st, k);
    Widget block(String title, String text, IconData icon) => Padding(
          padding: const EdgeInsets.only(bottom: Spacing.md),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 20),
            const SizedBox(width: Spacing.md),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: Theme.of(context).textTheme.titleSmall), Text(text)])),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: Text(k.title)),
      body: ListView(padding: Spacing.page, children: [
        block('What it reads', k.reads, Icons.visibility_outlined),
        block('What is kept', k.keeps, Icons.inventory_2_outlined),
        block('What you get', k.gives, Icons.auto_awesome_outlined),
        block('Never stored or synced', 'Raw activity logs, website addresses, other locations or notification text. Daily totals stay on this phone unless you turn on syncing.',
            Icons.block),
        block('Battery', 'Read when you open the app and once every few hours when the battery is not low. No background service.', Icons.battery_charging_full),
        block('Permission', k.permission, Icons.key_outlined),
        if (k == SignalKind.steps && !st.can('stepSensor')) const Text('This phone has no step counter sensor, so this signal cannot be used.'),
        const SizedBox(height: Spacing.lg),
        if (!permitted) FilledButton.icon(onPressed: _grant, icon: const Icon(Icons.lock_open), label: const Text('Grant permission')),
        if (!permitted) const SizedBox(height: Spacing.sm),
        FilledButton.tonal(
          onPressed: !permitted
              ? null
              : () async {
                  await ref.read(signalsProvider.notifier).update(_set(st.settings, k, true));
                  unawaitedImport(ref);
                  if (context.mounted) context.pop(true);
                },
          child: const Text('Turn on'),
        ),
        TextButton(onPressed: () => context.pop(false), child: const Text('Not now')),
      ]),
    );
  }
}

void unawaitedImport(WidgetRef ref) => ref.read(signalsProvider.notifier).refreshAndImport().catchError((Object _) {});

/// Choose "distraction" or "study" apps from the launcher apps on this phone.
class AppPickerScreen extends ConsumerStatefulWidget {
  const AppPickerScreen({super.key, required this.list});

  /// distraction | study | payment
  final String list;

  @override
  ConsumerState<AppPickerScreen> createState() => _AppPickerScreenState();
}

class _AppPickerScreenState extends ConsumerState<AppPickerScreen> {
  late final Future<List<(String, String)>> _apps = ref.read(signalsProvider.notifier).launcherApps();

  Set<String> _current(SignalSettings s) => switch (widget.list) {
        'distraction' => s.distractionApps,
        'study' => s.studyApps,
        _ => s.paymentApps,
      };

  SignalSettings _with(SignalSettings s, Set<String> v) => switch (widget.list) {
        'distraction' => s.copyWith(distractionApps: v),
        'study' => s.copyWith(studyApps: v),
        _ => s.copyWith(paymentApps: v),
      };

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(signalsProvider).settings;
    final selected = _current(s);
    return Scaffold(
      appBar: AppBar(title: Text(switch (widget.list) { 'distraction' => 'Distraction apps', 'study' => 'Study apps', _ => 'Payment apps' })),
      body: FutureBuilder<List<(String, String)>>(
        future: _apps,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const SkeletonList(count: 6);
          if (snap.hasError) return EmptyState(icon: Icons.error_outline, title: 'Could not list apps', message: '${snap.error}');
          final apps = snap.data!;
          if (apps.isEmpty) return const EmptyState(icon: Icons.apps, title: 'No apps found');
          return ListView(children: [
            for (final (pkg, label) in apps)
              CheckboxListTile(
                title: Text(label),
                subtitle: Text(pkg, style: Theme.of(context).textTheme.bodySmall),
                value: selected.contains(pkg),
                onChanged: (v) => ref.read(signalsProvider.notifier).update(_with(s, v == true ? {...selected, pkg} : ({...selected}..remove(pkg)))),
              ),
          ]);
        },
      ),
    );
  }
}

/// Daily totals stored on this device.
class SignalDataScreen extends ConsumerWidget {
  const SignalDataScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Signal data')),
      body: AsyncBody(
        value: snapshot,
        builder: (DataSnapshot s) {
          final days = [...s[EntityType.signalDay]]..sort((a, b) => b.str('date').compareTo(a.str('date')));
          if (days.isEmpty) return const EmptyState(icon: Icons.insights_outlined, title: 'No signal data yet', message: 'Turn on a signal, then open the app again later.');
          return ListView(padding: Spacing.page, children: [for (final d in days) _DayTile(day: d)]);
        },
      ),
    );
  }
}

class _DayTile extends StatelessWidget {
  const _DayTile({required this.day});

  final Json day;

  @override
  Widget build(BuildContext context) {
    String? t(String k) => day.utc(k) == null ? null : DateFmt.time(AppTime.local(day.utc(k)!));
    final lines = [
      if (day['screenOnMinutes'] != null) 'Screen ${DateFmt.duration(day.integer('screenOnMinutes'))} · ${day.integer('unlockCount')} unlocks',
      if (day['longestFreeMinutes'] != null) 'Longest phone-free ${DateFmt.duration(day.integer('longestFreeMinutes'))} (${t('longestFreeStartUtc')}–${t('longestFreeEndUtc')})',
      if (day['sleepEstimateEndUtc'] != null) 'Sleep estimate ${t('sleepEstimateStartUtc')}–${t('sleepEstimateEndUtc')}',
      if ((day['lateNightScreenMinutes'] as int? ?? 0) > 0) 'Late-night screen ${DateFmt.duration(day.integer('lateNightScreenMinutes'))}',
      if ((day['distractionMinutes'] as int? ?? 0) > 0) 'Distraction ${DateFmt.duration(day.integer('distractionMinutes'))} (${DateFmt.duration(day.integer('distractionDuringStudyMinutes'))} in study blocks)',
      if ((day['studyAppMinutes'] as int? ?? 0) > 0) 'Study apps ${DateFmt.duration(day.integer('studyAppMinutes'))}',
      if (day['steps'] != null) '${day.integer('steps')} steps',
      if (day['workplaceArrivalUtc'] != null || day['workplaceDepartureUtc'] != null) 'At work ${t('workplaceArrivalUtc') ?? '?'}–${t('workplaceDepartureUtc') ?? '?'}',
      if (day['notificationsByHour'] != null) '${day.str('notificationsByHour').split(',').map(int.parse).fold(0, (a, b) => a + b)} notifications',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.sm),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(DateFmt.day(day.date('date')!), style: Theme.of(context).textTheme.titleSmall)),
            if (day.flag('isApproximate')) const Pill('approximate'),
          ]),
          for (final l in lines) Text(l),
        ]),
      ),
    );
  }
}
