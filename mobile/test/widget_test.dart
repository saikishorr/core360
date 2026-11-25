import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/forms/form_engine.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/auth/auth_screens.dart';
import 'package:core360/features/forms/entity_forms.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() => AppTime.init());

  Widget host(AppDatabase db, Widget child) => ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(theme: AppTheme.light(), darkTheme: AppTheme.dark(), home: child),
      );

  testWidgets('welcome screen leads with local-only mode and offers sign in and registration', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(host(db, const WelcomeScreen()));

    expect(find.text('Core360'), findsOneWidget);
    expect(find.text('Life, Wealth and Career in Sync.'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Create account'), findsOneWidget);
    expect(find.text('Start using Core360'), findsOneWidget);
  });

  testWidgets('entity form validates required fields before saving', (tester) async {
    final store = _FakeStore();
    await tester.pumpWidget(ProviderScope(
      overrides: [localStoreProvider.overrideWithValue(store)],
      child: MaterialApp(home: EntityFormScreen(type: EntityType.taskItem, definition: entityForms[EntityType.taskItem]!)),
    ));
    await tester.pump();
    await tester.pump();
    expect(find.text('Title *'), findsOneWidget);

    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('Title is required'), findsOneWidget);
    expect(store.saved, isEmpty);

    await tester.enterText(find.widgetWithText(TextFormField, 'Title *'), 'Pay electricity bill');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(store.saved.single['title'], 'Pay electricity bill');
    expect(store.saved.single['priority'], 'medium', reason: 'defaults are applied');
  });

  test('every form field references a known enum value or entity', () {
    for (final entry in entityForms.entries) {
      final defaults = entry.value.defaults?.call() ?? const {};
      for (final f in entry.value.fields.whereType<EnumSpec>()) {
        final v = defaults[f.key];
        if (v != null) expect(f.options, contains(v), reason: '${entry.key.typeName}.${f.key} default must be a valid option');
      }
    }
  });
}

/// In-memory store: the form engine is tested without real database I/O.
class _FakeStore extends LocalStore {
  _FakeStore() : super(AppDatabase(NativeDatabase.memory()));

  final saved = <Json>[];

  @override
  Future<Json?> get(EntityType type, String? id) async => null;

  @override
  Stream<List<Json>> watch(EntityType type, {String? parentId, bool descending = false, int? limit}) => Stream.value(const []);

  @override
  Future<Json> save(EntityType type, Json input, {bool runHooks = true}) async {
    saved.add(input);
    return input;
  }
}
