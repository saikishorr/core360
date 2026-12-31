import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/automation.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';

final automationRoutes = <RouteBase>[GoRoute(path: '/automation', builder: (_, _) => const AutomationScreen())];

class AutomationSettingsNotifier extends Notifier<AutomationSettings> {
  @override
  AutomationSettings build() {
    unawaited(_load());
    return const AutomationSettings();
  }

  Future<void> _load() async => state = AutomationSettings.decode(await ref.read(databaseProvider).getValue(AutomationSettings.key));

  Future<void> set(AutomationSettings next) async {
    state = next;
    await ref.read(databaseProvider).setValue(AutomationSettings.key, next.encode());
  }
}

final automationSettingsProvider = NotifierProvider<AutomationSettingsNotifier, AutomationSettings>(AutomationSettingsNotifier.new);

/// Runs the enabled rules once on the current records.
Future<int> runAutomation(LocalStore store) async {
  final settings = AutomationSettings.decode(await store.db.getValue(AutomationSettings.key));
  if (!settings.anyOn) return 0;
  final s = await loadSnapshot(store.db);
  return AutomationRunner(store).run(s, settings, AppTime.nowUtc());
}

/// Steps the rules would carry out now, for the preview.
final automationPendingProvider = FutureProvider<List<AutomationStep>>((ref) async {
  final s = await ref.watch(snapshotProvider.future);
  final settings = ref.watch(automationSettingsProvider);
  return AutomationRunner(ref.watch(localStoreProvider)).pending(s, settings, AppTime.nowUtc());
});

class AutomationScreen extends ConsumerWidget {
  const AutomationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(automationSettingsProvider);
    final notifier = ref.read(automationSettingsProvider.notifier);
    final pending = ref.watch(automationPendingProvider).value ?? const [];
    final runs = (ref.watch(entityListProvider(EntityType.automationRun)).value ?? const []).toList()..sort((a, b) => b.str('ranAtUtc').compareTo(a.str('ranAtUtc')));
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Automation')),
      body: ListView(padding: pagePadding(context), children: [
        Text('Rules add tasks and reminders when something happens. They never change or delete your records, and you can undo every step.', style: text.bodyMedium),
        const SizedBox(height: Spacing.sm),
        Text('Runs on this phone when you open the app. The rules are the same on every device only if you set them there too.', style: text.bodySmall),
        const SectionHeader('Rules'),
        for (final rule in AutomationRule.values)
          Padding(
            padding: const EdgeInsets.only(bottom: Spacing.sm),
            child: AppCard(
              padding: const EdgeInsets.symmetric(vertical: Spacing.xs),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SwitchListTile(
                  secondary: Icon(rule.module.icon, color: context.accentOf(rule.module)),
                  title: Text(rule.label),
                  subtitle: Text(rule.description),
                  value: settings[rule].on,
                  onChanged: (v) => notifier.set(settings.set(rule, on: v)),
                ),
                if (rule.days != null && settings[rule].on)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(72, 0, 8, 4),
                    child: Row(children: [
                      Expanded(child: Text('${settings[rule].days} ${rule.unit}')),
                      IconButton(tooltip: 'Fewer days for ${rule.label}', icon: const Icon(Icons.remove_rounded), onPressed: () => notifier.set(settings.set(rule, days: settings[rule].days - 1))),
                      IconButton(tooltip: 'More days for ${rule.label}', icon: const Icon(Icons.add_rounded), onPressed: () => notifier.set(settings.set(rule, days: settings[rule].days + 1))),
                    ]),
                  ),
              ]),
            ),
          ),
        if (pending.isNotEmpty) ...[
          SectionHeader('Next run will add ${pending.length}', action: 'Run now', onAction: () async {
            final n = await runAutomation(ref.read(localStoreProvider));
            if (context.mounted) showSnack(context, n == 1 ? 'Added 1 item' : 'Added $n items');
          }),
          for (final step in pending.take(10))
            Padding(
              padding: const EdgeInsets.only(bottom: Spacing.sm),
              child: RecordTile(leading: Icon(step.type == EntityType.reminder ? Icons.alarm_outlined : Icons.task_alt_rounded), title: step.title, subtitle: step.reason),
            ),
        ],
        const SectionHeader('What it did'),
        if (runs.isEmpty)
          const EmptyState(icon: Icons.history_rounded, title: 'Nothing yet', message: 'Every task or reminder the rules add is listed here with the reason.')
        else
          for (final r in runs.take(100))
            Padding(
              padding: const EdgeInsets.only(bottom: Spacing.sm),
              child: RecordTile(
                title: r.str('title'),
                subtitle: '${DateFmt.dateTime(AppTime.local(r.utc('ranAtUtc')!))} · ${r.str('reason')}',
                onTap: r['undoneAtUtc'] != null ? null : () => openEditor(context, EntityType.fromName(r.str('entityType'))!, id: r.str('recordId')),
                trailing: r['undoneAtUtc'] != null ? const Pill('Undone') : TextButton(onPressed: () => _undo(context, ref, r), child: const Text('Undo')),
              ),
            ),
      ]),
    );
  }

  Future<void> _undo(BuildContext context, WidgetRef ref, Json run) async {
    final runner = AutomationRunner(ref.read(localStoreProvider));
    var result = await runner.undo(run);
    if (result == UndoResult.changed) {
      if (!context.mounted) return;
      final ok = await confirmDestructive(context, title: 'You changed this item', message: '"${run.str('title')}" was edited or finished after it was added. Remove it anyway?', confirm: 'Remove');
      if (!ok) return;
      result = await runner.undo(run, force: true);
    }
    if (context.mounted) showSnack(context, result == UndoResult.gone ? 'It was already removed' : 'Removed');
  }
}
