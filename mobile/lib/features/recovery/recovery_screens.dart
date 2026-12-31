import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/calculators.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/platform/focus_shield.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';

final recoveryRoutes = <RouteBase>[
  GoRoute(path: '/recovery', builder: (_, _) => const RecoveryScreen()),
  GoRoute(path: '/recovery/sos', builder: (_, _) => const UrgeSosScreen()),
];

/// Recovery data derived from the habit marked with icon "recovery" and journal notes in category "Recovery".
abstract final class RecoveryCalc {
  static const marker = 'recovery';
  static const category = 'Recovery';

  static Json? habit(DataSnapshot s) => s[EntityType.habit].where((h) => h['icon'] == marker && h['isArchived'] != true).firstOrNull;

  static List<Json> logs(DataSnapshot s, Json habit) => s[EntityType.habitLog].where((l) => l['habitId'] == habit.id).toList();

  /// Consecutive clean days, never counting the day of the last slip or anything before it.
  static int currentStreak(DataSnapshot s, Json habit, DateTime today) {
    final streak = HabitCalc.streak(habit, logs(s, habit), today);
    final slip = lastSlip(s);
    if (slip == null) return streak;
    final cap = DateTime.utc(today.year, today.month, today.day).difference(DateTime.utc(slip.year, slip.month, slip.day)).inDays - (checkedInToday(s, habit, today) ? 0 : 1);
    return streak.clamp(0, cap < 0 ? 0 : cap);
  }

  static DateTime? lastSlip(DataSnapshot s) => s[EntityType.note]
      .where((n) => n['category'] == category && n.str('tags').contains('slip'))
      .map((n) => n.date('entryDate'))
      .whereType<DateTime>()
      .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);

  static int bestStreak(DataSnapshot s, Json habit, DateTime today) {
    final done = logs(s, habit).map((l) => l['date']).whereType<String>().toSet();
    final start = habit.date('startDate') ?? today;
    var best = 0;
    var run = 0;
    for (var d = AppTime.dateOnly(start); !d.isAfter(today); d = DateTime(d.year, d.month, d.day + 1)) {
      run = done.contains(AppTime.isoDate(d)) ? run + 1 : 0;
      if (run > best) best = run;
    }
    return best;
  }

  static bool checkedInToday(DataSnapshot s, Json habit, DateTime today) => HabitCalc.countOn(logs(s, habit), today) > 0;

  static List<Json> journal(DataSnapshot s) => s[EntityType.note].where((n) => n['category'] == category).toList()
    ..sort((a, b) => '${b['entryDate']}${b['createdAtUtc']}'.compareTo('${a['entryDate']}${a['createdAtUtc']}'));

  static String? reasons(DataSnapshot s, Json? habit) {
    final note = s[EntityType.note].where((n) => n['category'] == category && n.str('title').toLowerCase().contains('reason')).firstOrNull;
    final parts = [habit?.strOrNull('description'), note?.strOrNull('content')].whereType<String>().where((t) => t.trim().isNotEmpty);
    return parts.isEmpty ? null : parts.join('\n\n');
  }

  static Future<Json> startRecovery(LocalStore store) => store.save(EntityType.habit, {
        'name': 'Porn-free today',
        'description': 'I want my time, focus and self-respect back. Every clean day counts.',
        'frequency': 'daily',
        'targetCount': 1,
        'daysOfWeekMask': 0,
        'reminderTime': AppTime.isoTime(22, 0),
        'startDate': AppTime.isoDate(AppTime.today()),
        'icon': marker,
        'isArchived': false,
      });

  static Future<void> checkIn(LocalStore store, Json habit) =>
      store.save(EntityType.habitLog, {'habitId': habit.id, 'date': AppTime.isoDate(AppTime.today()), 'count': 1, 'note': 'Clean today'});

  /// Logs a journal entry; a slip also removes today's check-in so the streak restarts honestly.
  static Future<void> logUrge(LocalStore store, DataSnapshot s, {required bool slipped, required int intensity, String? trigger, String? note}) async {
    final today = AppTime.today();
    await store.save(EntityType.note, {
      'kind': 'journal',
      'title': slipped ? 'Slip – starting again' : 'Urge resisted',
      'content': [
        'Urge intensity: $intensity/10',
        if (trigger != null) 'Trigger: $trigger',
        if (note != null && note.trim().isNotEmpty) note.trim(),
      ].join('\n'),
      'category': category,
      'tags': slipped ? 'recovery,slip' : 'recovery,urge',
      'entryDate': AppTime.isoDate(today),
      'mood': slipped ? 2 : 4,
      'isFavorite': false,
    });
    final habit = RecoveryCalc.habit(s);
    if (slipped && habit != null) {
      for (final log in logs(s, habit).where((l) => l['date'] == AppTime.isoDate(today))) {
        await store.remove(EntityType.habitLog, log.id);
      }
    }
  }
}

// =====================================================================================================  Recovery

class RecoveryScreen extends ConsumerWidget {
  const RecoveryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Recovery')),
      body: AsyncBody(
        value: ref.watch(snapshotProvider),
        builder: (s) {
          final habit = RecoveryCalc.habit(s);
          final store = ref.read(localStoreProvider);
          final today = AppTime.today();
          final journal = RecoveryCalc.journal(s);
          return ListView(padding: Spacing.page, children: [
            if (habit == null)
              AppCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Start your recovery', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: Spacing.sm),
                  const Text('Creates a private daily check-in ("Porn-free today") with a 10 pm reminder. Your streak shows here and on the home-screen widget.'),
                  const SizedBox(height: Spacing.md),
                  FilledButton.icon(onPressed: () => RecoveryCalc.startRecovery(store), icon: const Icon(Icons.flag_outlined), label: const Text('Start today')),
                ]),
              )
            else
              _StreakCard(snapshot: s, habit: habit, today: today),
            const SizedBox(height: Spacing.md),
            SizedBox(
              height: 56,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
                onPressed: () => context.push('/recovery/sos'),
                icon: const Icon(Icons.sos_outlined),
                label: const Text("I'm having an urge"),
              ),
            ),
            const SectionHeader('Focus Shield', icon: Icons.shield_outlined),
            const _ShieldCard(),
            const SectionHeader('Make it hard to relapse', icon: Icons.checklist_rtl),
            const _SetupChecklist(),
            SectionHeader('Journal', icon: Icons.menu_book_outlined, action: journal.isEmpty ? null : 'All notes', onAction: () => context.push('/life/notes')),
            if (journal.isEmpty)
              const EmptyState(icon: Icons.edit_note, title: 'No entries yet', message: 'Each urge you get through is logged here, with what triggered it, so you can spot patterns.')
            else
              for (final n in journal.take(10))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(n.str('tags').contains('slip') ? Icons.refresh : Icons.verified_outlined, color: n.str('tags').contains('slip') ? AppColors.warning : AppColors.success),
                  title: Text(n.str('title')),
                  subtitle: Text('${DateFmt.date(n.date('entryDate') ?? today)} · ${n.str('content').split('\n').join(' · ')}', maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
            const SizedBox(height: Spacing.xl),
          ]);
        },
      ),
    );
  }
}

class _StreakCard extends ConsumerWidget {
  const _StreakCard({required this.snapshot, required this.habit, required this.today});

  final DataSnapshot snapshot;
  final Json habit;
  final DateTime today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final streak = RecoveryCalc.currentStreak(snapshot, habit, today);
    final best = RecoveryCalc.bestStreak(snapshot, habit, today);
    final total = RecoveryCalc.logs(snapshot, habit).length;
    final done = RecoveryCalc.checkedInToday(snapshot, habit, today);
    final next = const [1, 3, 7, 14, 30, 60, 90, 180, 365].firstWhere((m) => m > streak, orElse: () => streak + 30);
    final text = Theme.of(context).textTheme;
    return AppCard(
      accent: AppColors.success,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('$streak', style: text.displaySmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(width: Spacing.sm),
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(streak == 1 ? 'clean day' : 'clean days', style: text.titleMedium)),
        ]),
        Text('Best streak $best · $total clean day(s) in total', style: text.bodySmall),
        const SizedBox(height: Spacing.md),
        ProgressLine(value: streak / next, color: AppColors.success, label: 'Progress to $next days'),
        const SizedBox(height: 4),
        Text('Next milestone: $next days', style: text.bodySmall),
        const SizedBox(height: Spacing.md),
        if (done)
          const Row(children: [Icon(Icons.check_circle, color: AppColors.success), SizedBox(width: Spacing.sm), Expanded(child: Text('Checked in for today. Proud of you.'))])
        else
          FilledButton.icon(
            onPressed: () => RecoveryCalc.checkIn(ref.read(localStoreProvider), habit),
            icon: const Icon(Icons.check),
            label: const Text('I stayed clean today'),
          ),
      ]),
    );
  }
}

class _ShieldCard extends ConsumerStatefulWidget {
  const _ShieldCard();

  @override
  ConsumerState<_ShieldCard> createState() => _ShieldCardState();
}

class _ShieldCardState extends ConsumerState<_ShieldCard> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && ref.read(focusShieldProvider).offRequestedAt != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shield = ref.watch(focusShieldProvider);
    final notifier = ref.read(focusShieldProvider.notifier);
    final text = Theme.of(context).textTheme;
    if (!shield.supported) {
      return const AppCard(child: Text('Focus Shield is available in the Android app.'));
    }
    final wait = shield.waitLeft(DateTime.now());
    return AppCard(
      accent: shield.active ? AppColors.success : AppColors.warning,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(shield.active ? Icons.shield : Icons.shield_outlined, color: shield.active ? AppColors.success : AppColors.warning),
          const SizedBox(width: Spacing.sm),
          Expanded(child: Text(shield.active ? 'Shield is ON' : 'Shield is OFF', style: text.titleMedium)),
        ]),
        const SizedBox(height: Spacing.sm),
        const Text('Blocks adult websites in every browser and app on this phone, using a filter that runs on the phone itself. It uses Android\'s VPN slot, so another VPN app (like UltraSurf) switches it off – you will get a notification if that happens.'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: shield.blockSocial,
          title: const Text('Also block X (Twitter), Reddit and Tumblr'),
          subtitle: const Text('Recommended – adult content is one tap away there'),
          onChanged: (v) async {
            if (!v && shield.active) {
              showSnack(context, 'Turn the shield off first (with the 15-minute wait) to loosen it.');
              return;
            }
            if (shield.active) {
              await notifier.start(blockSocial: v);
            } else {
              notifier.configure(blockSocial: v);
            }
          },
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.block),
          title: const Text('My extra blocked sites'),
          subtitle: Text(shield.customDomains.trim().isEmpty ? 'None' : shield.customDomains.trim().split(RegExp(r'[\n, ]+')).join(', '), maxLines: 2, overflow: TextOverflow.ellipsis),
          onTap: () => _editDomains(shield),
        ),
        const SizedBox(height: Spacing.sm),
        if (!shield.active)
          FilledButton.icon(
            onPressed: () async {
              final ok = await notifier.start();
              if (!ok && context.mounted) showSnack(context, 'Android needs your OK to start the shield. Tap again and choose "OK".', error: true);
            },
            icon: const Icon(Icons.shield),
            label: const Text('Turn on Focus Shield'),
          )
        else ...[
          OutlinedButton.icon(onPressed: notifier.openVpnSettings, icon: const Icon(Icons.settings_outlined), label: const Text('Set as Always-on VPN')),
          const SizedBox(height: Spacing.xs),
          if (wait == null)
            TextButton(onPressed: notifier.requestOff, child: const Text('Turn off…'))
          else if (wait > Duration.zero)
            Row(children: [
              Expanded(child: Text('You can turn it off in ${wait.inMinutes}:${(wait.inSeconds % 60).toString().padLeft(2, '0')}. Most urges fade in 15 minutes.', style: text.bodySmall)),
              TextButton(onPressed: notifier.cancelOffRequest, child: const Text('Keep it on')),
            ])
          else
            Row(children: [
              Expanded(child: Text('Still want to turn it off?', style: text.bodySmall)),
              TextButton(onPressed: notifier.cancelOffRequest, child: const Text('Keep it on')),
              TextButton(
                onPressed: () async {
                  final ok = await confirmDestructive(context, title: 'Turn off Focus Shield?', message: 'Adult sites will open again on this phone.', confirm: 'Turn off');
                  if (ok) await notifier.stop();
                },
                child: const Text('Turn off', style: TextStyle(color: AppColors.danger)),
              ),
            ]),
        ],
      ]),
    );
  }

  Future<void> _editDomains(ShieldState shield) async {
    final controller = TextEditingController(text: shield.customDomains);
    final value = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Extra blocked sites'),
        content: TextField(controller: controller, maxLines: 6, decoration: const InputDecoration(hintText: 'one per line, e.g.\ninstagram.com\nexample.com')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, controller.text), child: const Text('Save')),
        ],
      ),
    );
    controller.dispose();
    if (value == null) return;
    final removed = shield.customDomains.split(RegExp(r'[\n, ]+')).where((d) => d.isNotEmpty).toSet().difference(value.split(RegExp(r'[\n, ]+')).toSet());
    if (shield.active && removed.isNotEmpty) {
      if (mounted) showSnack(context, 'Removing sites needs the shield turned off first (15-minute wait). Adding is always allowed.');
      return;
    }
    final notifier = ref.read(focusShieldProvider.notifier);
    if (shield.active) {
      await notifier.start(customDomains: value);
    } else {
      notifier.configure(customDomains: value);
    }
  }
}

class _SetupChecklist extends StatelessWidget {
  const _SetupChecklist();

  static const _steps = [
    ('Uninstall UltraSurf and every other VPN / proxy app', 'They exist to get around filters. Settings › Apps › UltraSurf › Uninstall.'),
    ('Turn on Focus Shield and make it Always-on', 'Tap "Set as Always-on VPN" › ⚙ next to Core360 › Always-on VPN. On Android 8+ also enable "Block connections without VPN".'),
    ('Add a second layer: Private DNS (Android 9+)', 'Settings › Network & internet › Private DNS › hostname: family.cloudflare-dns.com. Blocks adult sites even if the shield is off.'),
    ('Remove X from the phone', 'Uninstall the X app. On the website: Settings › Privacy and safety › Content you see › turn off "Display media that may contain sensitive content".'),
    ('Turn on Google SafeSearch', 'google.com/safesearch › Filter. Also YouTube › Settings › Restricted mode.'),
    ('Let someone else hold the keys', 'Google Family Link or Digital Wellbeing app limits with a PIN that a trusted person keeps.'),
    ('Change the setting, not just the willpower', 'Phone charges outside the bedroom at night; no phone in the bathroom; when bored, go for a walk.'),
  ];

  @override
  Widget build(BuildContext context) => AppCard(
        child: Column(children: [
          for (final (i, s) in _steps.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(radius: 14, child: Text('${i + 1}', style: const TextStyle(fontSize: 13))),
              title: Text(s.$1),
              subtitle: Text(s.$2),
            ),
        ]),
      );
}

// =====================================================================================================  SOS

class UrgeSosScreen extends ConsumerStatefulWidget {
  const UrgeSosScreen({super.key});

  @override
  ConsumerState<UrgeSosScreen> createState() => _UrgeSosScreenState();
}

class _UrgeSosScreenState extends ConsumerState<UrgeSosScreen> {
  static const _total = Duration(minutes: 3);
  static const _triggers = ['Bored', 'Stressed', 'Lonely', 'Tired', 'Late night', 'Social media', 'Alone at home', 'Other'];
  static const _actions = [
    (Icons.directions_walk, 'Stand up and leave the room right now'),
    (Icons.water_drop_outlined, 'Splash cold water on your face'),
    (Icons.fitness_center, 'Do 20 push-ups or squats'),
    (Icons.call_outlined, 'Call or text someone you trust'),
    (Icons.phonelink_erase, 'Put the phone in another room for 15 minutes'),
  ];

  late final Stopwatch _watch = Stopwatch()..start();
  Timer? _timer;
  int _intensity = 6;
  String? _trigger;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// 4 s in, 4 s hold, 6 s out.
  (String, double) _breath(Duration t) {
    final ms = t.inMilliseconds % 14000;
    if (ms < 4000) return ('Breathe in', ms / 4000);
    if (ms < 8000) return ('Hold', 1);
    return ('Breathe out', 1 - (ms - 8000) / 6000);
  }

  Future<void> _finish({required bool slipped}) async {
    final s = ref.read(snapshotProvider).value;
    if (s == null) return;
    setState(() => _saving = true);
    await RecoveryCalc.logUrge(ref.read(localStoreProvider), s, slipped: slipped, intensity: _intensity, trigger: _trigger);
    if (!mounted) return;
    if (slipped) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('One slip is not a failure'),
          content: const Text('Recovery is rarely a straight line. What matters is what you do next: close the app, drink some water, and start day one again tonight. Look at what triggered it and plan for it next time.'),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Start again'))],
        ),
      );
    } else {
      showSnack(context, 'You beat that urge. That is real strength.');
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = _watch.elapsed;
    final left = _total - elapsed;
    final (phase, scale) = _breath(elapsed);
    final text = Theme.of(context).textTheme;
    final snapshot = ref.watch(snapshotProvider).value;
    final reasons = snapshot == null ? null : RecoveryCalc.reasons(snapshot, RecoveryCalc.habit(snapshot));
    return Scaffold(
      appBar: AppBar(title: const Text('Ride out the urge')),
      body: ListView(padding: Spacing.page, children: [
        Text('This feeling will pass. Urges rise, peak and fade – usually within 15 to 20 minutes. You do not have to act on it.', style: text.titleMedium),
        const SizedBox(height: Spacing.xl),
        Center(
          child: SizedBox(
            width: 200,
            height: 200,
            child: Stack(alignment: Alignment.center, children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                width: 90 + 110 * scale,
                height: 90 + 110 * scale,
                decoration: BoxDecoration(shape: BoxShape.circle, color: context.accentOf(AppModule.life).withValues(alpha: 0.18)),
              ),
              Column(mainAxisSize: MainAxisSize.min, children: [
                Text(phase, style: text.titleLarge),
                Text(left.isNegative ? 'Well done' : '${left.inMinutes}:${(left.inSeconds % 60).toString().padLeft(2, '0')}', style: text.bodyMedium),
              ]),
            ]),
          ),
        ),
        if (reasons != null) ...[
          const SectionHeader('Why you are doing this', icon: Icons.favorite_outline),
          AppCard(child: Text(reasons)),
        ],
        const SectionHeader('Do one of these now', icon: Icons.bolt_outlined),
        for (final a in _actions) ListTile(contentPadding: EdgeInsets.zero, leading: Icon(a.$1), title: Text(a.$2)),
        const SectionHeader('How strong is the urge?'),
        Slider(value: _intensity.toDouble(), min: 1, max: 10, divisions: 9, label: '$_intensity', onChanged: (v) => setState(() => _intensity = v.round())),
        const SectionHeader('What triggered it?'),
        Wrap(spacing: Spacing.sm, runSpacing: Spacing.sm, children: [
          for (final t in _triggers) ChoiceChip(label: Text(t), selected: _trigger == t, onSelected: (on) => setState(() => _trigger = on ? t : null)),
        ]),
        const SizedBox(height: Spacing.xl),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: context.accentOf(AppModule.finance), foregroundColor: context.onAccent, minimumSize: const Size.fromHeight(52)),
          onPressed: _saving ? null : () => _finish(slipped: false),
          icon: const Icon(Icons.emoji_events_outlined),
          label: const Text('I got through it'),
        ),
        const SizedBox(height: Spacing.sm),
        TextButton(onPressed: _saving ? null : () => _finish(slipped: true), child: const Text('I slipped – log it and start again')),
        const SizedBox(height: Spacing.xl),
      ]),
    );
  }
}
