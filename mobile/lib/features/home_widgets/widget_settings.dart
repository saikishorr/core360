import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/domain/snapshot.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../media/live_radio.dart';
import '../devdesk/time_screens.dart';
import '../media/live_radio_screen.dart';
import '../media/music_handler.dart';
import '../common/entity_list_screen.dart';
import '../../core/entities/entity_types.dart';
import 'action_widgets.dart';
import 'home_widget_sync.dart';

final actionWidgetRoutes = <RouteBase>[
  GoRoute(
    path: '/widget-focus',
    builder: (_, _) => const WidgetExpenseScreen(focus: true),
  ),
  GoRoute(
    path: '/settings/widgets',
    builder: (_, _) => const WidgetSettingsScreen(),
  ),
  GoRoute(
    path: '/widget-radio',
    builder: (_, s) =>
        WidgetRadioScreen(action: s.uri.queryParameters['action'] ?? ''),
  ),
  GoRoute(
    path: '/widget-expense',
    builder: (_, _) => const WidgetExpenseScreen(),
  ),
];

final widgetPreferencesProvider = StreamProvider(
  (ref) => ref
      .watch(databaseProvider)
      .select(ref.watch(databaseProvider).keyValues)
      .watch(),
);

class WidgetSettingsScreen extends ConsumerWidget {
  const WidgetSettingsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(widgetPreferencesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Home widgets')),
      body: prefs.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) =>
            const Center(child: Text('Unable to load widget settings')),
        data: (rows) {
          final values = {for (final row in rows) row.key: row.value};
          final tiles = decodeWidgetTiles(values['widgets.tiles']);
          Future<void> save(String key, String value) async {
            try {
              final db = ref.read(databaseProvider);
              await db.setValue(key, value);
              await pushHomeWidgets(
                ref.read(snapshotProvider).value ?? DataSnapshot({}),
                db: db,
              );
            } catch (_) {
              if (context.mounted) {
                showSnack(
                  context,
                  'Could not save widget settings',
                  error: true,
                );
              }
            }
          }

          return ListView(
            padding: Spacing.page,
            children: [
              SwitchListTile(
                title: const Text('Hide sensitive values on widgets'),
                value: values['widgets.hideSensitive'] == 'true',
                onChanged: (v) => save('widgets.hideSensitive', '$v'),
              ),
              const Text(
                'Quick actions: choose 2–8 tiles. This selection applies to all Quick actions widgets. Resize to 4x2 for eight tiles. Start focus opens the project timer.',
              ),
              for (final tile in quickWidgetTiles.entries)
                CheckboxListTile(
                  title: Text(tile.value),
                  value: tiles.contains(tile.key),
                  onChanged: (selected) {
                    if (selected == true && tiles.length < 8) {
                      tiles.add(tile.key);
                    } else if (selected == false && tiles.length > 2) {
                      tiles.remove(tile.key);
                    } else {
                      showSnack(context, 'Choose between 2 and 8 tiles');
                      return;
                    }
                    save('widgets.tiles', jsonEncode(tiles));
                  },
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Foreground activity launch is the conservative fallback for audio FGS restrictions.
class WidgetRadioScreen extends ConsumerStatefulWidget {
  const WidgetRadioScreen({super.key, required this.action});
  final String action;
  @override
  ConsumerState<WidgetRadioScreen> createState() => _WidgetRadioScreenState();
}

class _WidgetRadioScreenState extends ConsumerState<WidgetRadioScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _act());
  }

  Future<void> _act() async {
    if (!mounted ||
        !ref.read(sessionProvider).isReady ||
        widget.action.isEmpty) {
      return;
    }
    await radioAction(context, () async {
      final db = ref.read(databaseProvider);
      if (await db.getValue('media.radioEnabled') != 'true') return;
      final handler = ref.read(musicHandlerProvider);
      if (handler == null) return;
      if (widget.action != 'next' && handler.isLive) {
        if (handler.player.playing && widget.action == 'toggle') {
          await handler.pause();
        } else {
          await handler.play();
        }
        return;
      }
      final favourites = await RadioFavourites(db).stations();
      if (favourites.isEmpty) return;
      final current = handler.mediaItem.value?.extras?['stationId'];
      final index = favourites.indexWhere((s) => s['id'] == current);
      final next = favourites[(index + 1) % favourites.length];
      final station = await ref
          .read(radioServiceProvider)
          .station(next['id'] as String);
      if (mounted && ref.read(sessionProvider).isReady && station != null) {
        await playStation(context, ref, station);
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Live radio')),
    body: ref.watch(radioEnabledProvider).value == true
        ? const RadioScreen()
        : const RadioSettings(),
  );
}

class WidgetExpenseScreen extends ConsumerStatefulWidget {
  const WidgetExpenseScreen({super.key, this.focus = false});
  final bool focus;
  @override
  ConsumerState<WidgetExpenseScreen> createState() =>
      _WidgetExpenseScreenState();
}

class _WidgetExpenseScreenState extends ConsumerState<WidgetExpenseScreen> {
  bool _busy = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    if (!mounted || _busy || !ref.read(sessionProvider).isReady) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (widget.focus) {
        final snapshot = await ref.read(snapshotProvider.future);
        if (mounted && ref.read(sessionProvider).isReady) {
          await pickAndStartTimer(
            context,
            ref.read(localStoreProvider),
            snapshot,
          );
        }
      } else {
        await openEditor(
          context,
          EntityType.transaction,
          initial: {'transactionType': 'expense'},
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not load this action. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.focus ? 'Start focus' : 'Log expense')),
    body: Center(
      child: _busy
          ? const CircularProgressIndicator()
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _error ??
                      (widget.focus
                          ? 'Choose a project to start its timer'
                          : 'Record an expense'),
                ),
                const SizedBox(height: Spacing.md),
                FilledButton(
                  onPressed: _start,
                  child: Text(widget.focus ? 'Choose project' : 'Log expense'),
                ),
              ],
            ),
    ),
  );
}
