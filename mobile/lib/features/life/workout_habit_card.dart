import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/utils/json.dart';
import '../../core/utils/formatters.dart';

bool suggestsWorkoutLink(Json habit) =>
    !habit.flag('isArchived') &&
    habit['autoCompleteSource'] == null &&
    !(habit.date('startDate')?.isAfter(AppTime.today()) ?? false) &&
    RegExp(r'exercise|workout|gym|fitness|yoga|walk|run|व्यायाम', caseSensitive: false).hasMatch(habit.str('name'));

class WorkoutHabitCard extends ConsumerStatefulWidget {
  const WorkoutHabitCard({super.key, required this.habit});
  final Json habit;
  @override
  ConsumerState<WorkoutHabitCard> createState() => _WorkoutHabitCardState();
}

class _WorkoutHabitCardState extends ConsumerState<WorkoutHabitCard> {
  bool _visible = false;
  bool _busy = false;
  String? _error;
  String get _key => 'habits.workoutLink.dismissed.${widget.habit.id}';
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final dismissed = await ref.read(databaseProvider).getValue(_key);
      if (mounted) setState(() => _visible = dismissed != 'true');
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load workout suggestion.');
    }
  }

  Future<void> _act(bool link) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (link) {
        final store = ref.read(localStoreProvider);
        final current = await store.get(EntityType.habit, widget.habit.id);
        if (current != null) {
          await store.save(EntityType.habit, {
            ...current,
            'autoCompleteSource': 'workout',
            'autoCompleteMinMinutes': current.integer('autoCompleteMinMinutes', 10),
          });
        }
      }
      await ref.read(databaseProvider).setValue(_key, 'true');
      if (mounted) setState(() => _visible = false);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not save. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible && _error == null) return const SizedBox.shrink();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("Tick '${widget.habit.str('name')}' automatically after workouts?"),
            if (_error != null) Text(_error!),
            Row(
              children: [
                FilledButton(onPressed: _busy ? null : () => _act(true), child: const Text('Link')),
                TextButton(onPressed: _busy ? null : () => _act(false), child: const Text('Dismiss')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
