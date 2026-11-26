import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/entities/entity_types.dart';
import '../../core/theme/tokens.dart';
import '../common/entity_list_screen.dart';

final class QuickAction {
  const QuickAction(this.label, this.icon, this.type, this.module, [this.initial, this.route]);

  final String label;
  final IconData icon;
  final EntityType type;
  final AppModule module;
  final Map<String, dynamic>? initial;

  /// Opens a screen instead of the generic editor.
  final String? route;
}

const quickActions = [
  QuickAction('Expense', Icons.remove_circle_outline, EntityType.transaction, AppModule.finance, {'transactionType': 'expense'}),
  QuickAction('Income', Icons.add_circle_outline, EntityType.transaction, AppModule.finance, {'transactionType': 'income'}),
  QuickAction('Transfer', Icons.swap_horiz_rounded, EntityType.transaction, AppModule.finance, {'transactionType': 'transfer'}),
  QuickAction('Subscription', Icons.autorenew_rounded, EntityType.subscription, AppModule.finance),
  QuickAction('Task', Icons.check_circle_outline, EntityType.taskItem, AppModule.life),
  QuickAction('Reminder', Icons.alarm_add_outlined, EntityType.reminder, AppModule.life),
  QuickAction('Event', Icons.event_outlined, EntityType.calendarEvent, AppModule.life),
  QuickAction('Habit', Icons.repeat_rounded, EntityType.habit, AppModule.life),
  QuickAction('Log food', Icons.restaurant_outlined, EntityType.healthRecord, AppModule.life, null, '/life/diet/log'),
  QuickAction('Workout', Icons.fitness_center, EntityType.workoutSession, AppModule.life, null, '/life/fitness'),
  QuickAction('Note', Icons.sticky_note_2_outlined, EntityType.note, AppModule.life),
  QuickAction('Shift', Icons.schedule_rounded, EntityType.workShift, AppModule.life),
  QuickAction('Job application', Icons.send_outlined, EntityType.jobApplication, AppModule.career),
  QuickAction('Interview', Icons.record_voice_over_outlined, EntityType.interview, AppModule.career),
  QuickAction('Work log', Icons.edit_note_rounded, EntityType.workJournalEntry, AppModule.career),
  QuickAction('Study session', Icons.timer_outlined, EntityType.studySession, AppModule.career),
  QuickAction('Dev task', Icons.add_task_rounded, EntityType.taskItem, AppModule.dev, {'kind': 'task', 'devStage': 'backlog'}),
  QuickAction('Bug', Icons.bug_report_outlined, EntityType.devIssue, AppModule.dev),
  QuickAction('Snippet', Icons.code_rounded, EntityType.codeSnippet, AppModule.dev),
  QuickAction('Tech note', Icons.menu_book_outlined, EntityType.note, AppModule.dev, {'kind': 'knowledge', 'knowledgeType': 'concept'}),
];

/// Context-aware quick add: actions of the module the user is in come first.
Future<void> showQuickAdd(BuildContext context, int branchIndex) {
  final preferred = switch (branchIndex) { 1 => AppModule.life, 2 => AppModule.finance, 3 => AppModule.career, 4 => AppModule.dev, _ => null };
  final ordered = [...quickActions]..sort((a, b) => (a.module == preferred ? 0 : 1).compareTo(b.module == preferred ? 0 : 1));

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Quick add', style: Theme.of(sheet).textTheme.titleLarge),
          const SizedBox(height: Spacing.md),
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            mainAxisSpacing: Spacing.sm,
            crossAxisSpacing: Spacing.sm,
            childAspectRatio: 0.85,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (final a in ordered)
                InkWell(
                  borderRadius: BorderRadius.circular(Radii.md),
                  onTap: () {
                    Navigator.pop(sheet);
                    if (a.route != null) {
                      context.push(a.route!);
                    } else {
                      openEditor(context, a.type, initial: a.initial);
                    }
                  },
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: sheet.accentOf(a.module).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(Radii.md)),
                      child: Icon(a.icon, color: sheet.accentOf(a.module)),
                    ),
                    const SizedBox(height: 6),
                    Text(a.label, textAlign: TextAlign.center, maxLines: 2, style: Theme.of(sheet).textTheme.labelSmall),
                  ]),
                ),
            ],
          ),
        ]),
      ),
    ),
  );
}
