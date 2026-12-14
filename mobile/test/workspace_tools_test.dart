import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/features/devdesk/workspace_tools.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final tool in workspaceTools) {
    testWidgets('$tool shows an empty state without network access', (tester) async {
      await tester.pumpWidget(ProviderScope(overrides: [snapshotProvider.overrideWith((ref) => Stream.value(DataSnapshot({})))], child: MaterialApp(theme: AppTheme.light(), home: WorkspaceToolScreen(tool: tool))));
      await tester.pumpAndSettle();
      expect(find.text(tool), findsOneWidget);
      expect(find.text('No saved entries yet.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  test(
    'handover scopes context, counts progress and masks detected credentials',
    () {
      final s = DataSnapshot({
        EntityType.taskItem: [
          {'id': 't1', 'projectId': 'p', 'title': 'Finished', 'status': 'done'},
          {'id': 't2', 'projectId': 'p', 'title': 'Next', 'status': 'todo'},
          {
            'id': 't3',
            'projectId': 'other',
            'title': 'Unrelated',
            'status': 'todo',
          },
        ],
        EntityType.note: [
          {
            'projectId': 'p',
            'category': 'ProjectRelay',
            'content': 'password=synthetic_example_only',
          },
        ],
        EntityType.devIssue: [
          {
            'projectId': 'p',
            'title': 'Blocker',
            'status': 'open',
            'severity': 'high',
          },
        ],
      });
      final text = projectHandover(s, {'id': 'p', 'name': 'Example'});
      expect(text, contains('1/2 tasks completed'));
      expect(text, contains('Next'));
      expect(text, contains('Blocker'));
      expect(text, isNot(contains('Unrelated')));
      expect(text, isNot(contains('synthetic_example_only')));
    },
  );
}
