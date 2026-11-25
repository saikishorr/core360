import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/release.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/devdesk/release_screens.dart';
import 'package:core360/features/forms/entity_forms.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Shared vectors with backend/tests/Core360.UnitTests/ReleaseTests.cs.
void main() {
  setUpAll(() => AppTime.init());

  test('parses and rejects semantic versions', () {
    expect(SemVersion.parse('1.2.3'), const SemVersion(1, 2, 3));
    expect(SemVersion.parse('v2.0.0-beta.1'), const SemVersion(2, 0, 0, 'beta.1'));
    expect(SemVersion.parse('0.9.12+build.7'), const SemVersion(0, 9, 12));
    for (final bad in ['1.2', '01.2.3', '1.2.3-', 'release one', '']) {
      expect(SemVersion.parse(bad), isNull, reason: bad);
    }
  });

  test('orders by semver precedence', () {
    const sorted = ['1.0.0-alpha', '1.0.0-alpha.1', '1.0.0-alpha.beta', '1.0.0-beta', '1.0.0-beta.2', '1.0.0-beta.11', '1.0.0-rc.1', '1.0.0', '1.0.1', '1.1.0', '2.0.0'];
    for (var i = 0; i < sorted.length - 1; i++) {
      expect(SemVersion.compare(SemVersion.parse(sorted[i])!, SemVersion.parse(sorted[i + 1])!), -1, reason: '${sorted[i]} < ${sorted[i + 1]}');
      expect(SemVersion.compare(SemVersion.parse(sorted[i + 1])!, SemVersion.parse(sorted[i])!), 1);
    }
    expect(SemVersion.compare(SemVersion.parse('1.0.0+a')!, SemVersion.parse('1.0.0+b')!), 0);
    expect(SemVersion.latest(['1.9.0', 'Spring drop', '1.10.0', '1.10.0-rc.1']), '1.10.0');
  });

  test('suggests the next version', () {
    const vectors = [
      ('1.4.2', 'major', '2.0.0'),
      ('1.4.2', 'minor', '1.5.0'),
      ('1.4.2', 'patch', '1.4.3'),
      ('1.4.2', 'hotfix', '1.4.3'),
      ('1.4.2', 'preRelease', '1.5.0-beta.1'),
      ('2.0.0-beta.9', 'preRelease', '2.0.0-beta.10'),
      ('2.0.0-rc', 'preRelease', '2.0.0-rc.1'),
      ('2.0.0-rc.2', 'patch', '2.0.0'),
      (null, 'minor', '0.1.0'),
      ('first', 'major', '1.0.0'),
      (null, 'preRelease', '0.1.0-beta.1'),
    ];
    for (final (current, type, expected) in vectors) {
      expect(SemVersion.next(current, type), expected, reason: '$current $type');
    }
  });

  test('changelog groups completed work and known issues', () {
    final tasks = [
      {'title': 'Seat map', 'kind': 'feature', 'status': 'done'},
      {'title': 'Booking history', 'kind': 'userStory', 'status': 'done'},
      {'title': 'Faster search', 'kind': 'improvement', 'status': 'done'},
      {'title': 'Upgrade EF Core', 'kind': 'techDebt', 'status': 'done'},
      {'title': 'Fix timezone on tickets', 'kind': 'bug', 'status': 'done'},
      {'title': 'Not finished', 'kind': 'feature', 'status': 'inProgress'},
      {'title': 'Deleted', 'kind': 'feature', 'status': 'done', 'isDeleted': true},
    ];
    final fixedBugs = [
      {'title': 'Double booking', 'status': 'resolved'},
      {'title': 'Still open', 'status': 'inProgress'},
    ];
    final affecting = [
      {'title': 'Slow on Android 9', 'status': 'open'},
      {'title': 'Old, fixed', 'status': 'closed'},
    ];
    final md = ChangelogBuilder.build(
        {'versionName': '2.1.0', 'title': 'Seats', 'releasedOn': '2026-03-20', 'breakingChanges': '- Removed v1 API\n\n* Node 18 required', 'knownIssues': 'Dark mode flicker'}, tasks, fixedBugs, affecting);
    expect(
        md,
        '## 2.1.0 – Seats (2026-03-20)\n'
        '\n### New features\n- Booking history\n- Seat map\n'
        '\n### Improvements\n- Faster search\n- Upgrade EF Core\n'
        '\n### Bug fixes\n- Double booking\n- Fix timezone on tickets\n'
        '\n### Breaking changes\n- Node 18 required\n- Removed v1 API\n'
        '\n### Known issues\n- Dark mode flicker\n- Slow on Android 9\n');
    expect(ChangelogBuilder.build({'versionName': ' 0.1.0 ', 'title': ' ', 'releasedOn': '2026-01-02'}, const [], const [], const []),
        '## 0.1.0 (2026-01-02)\n\n_No completed tasks or resolved bugs are linked to this release yet._\n');
  });

  test('release form requires semver only when a type is chosen', () {
    final def = entityForms[EntityType.projectRelease]!;
    expect(def.validate!({'versionName': 'Spring drop'}), isEmpty);
    expect(def.validate!({'versionName': 'Spring drop', 'releaseType': 'minor'}).keys, ['versionName']);
    expect(def.validate!({'versionName': '1.2.0', 'releaseType': 'minor', 'gitHubReleaseUrl': 'github.com/x'}).keys, ['gitHubReleaseUrl']);
  });

  group('device', () {
    late AppDatabase db;
    late LocalStore store;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = LocalStore(db);
    });
    tearDown(() => db.close());

    test('published time follows the status', () async {
      final r = await store.save(EntityType.projectRelease, {'projectId': 'p', 'versionName': '1.0.0', 'releasedOn': '2026-03-01', 'status': 'planned'});
      expect(r['publishedAtUtc'], isNull);
      final published = await store.save(EntityType.projectRelease, {...r, 'status': 'released'});
      expect(published['publishedAtUtc'], isNotNull);
      final legacy = await store.save(EntityType.projectRelease, {'projectId': 'p', 'versionName': '0.9.0', 'releasedOn': '2026-02-01'});
      expect((legacy['status'], legacy['publishedAtUtc'] != null), ('released', true));
    });

    Widget app(Widget home) => ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
          child: MaterialApp(theme: AppTheme.light(), home: home),
        );

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    testWidgets('release screen: add completed work after confirming, review the draft, publish', (tester) async {
      final project = await tester.runAsync(() => store.save(EntityType.project, {'name': 'ChitLAN', 'status': 'active'}));
      final release = await tester.runAsync(() => store.save(EntityType.projectRelease, {'projectId': project!['id'], 'versionName': '1.1.0', 'releasedOn': '2026-12-01', 'status': 'planned'}));
      await tester.runAsync(() => store.save(EntityType.taskItem, {'title': 'Group chat', 'projectId': project!['id'], 'kind': 'feature', 'status': 'done'}));
      await tester.pumpWidget(app(ReleaseScreen(id: release!['id'] as String)));
      await settle(tester);
      expect(find.text('Completed tasks · 0'), findsOneWidget);

      await tester.tap(find.textContaining('Add completed work'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add 1'));
      await settle(tester);
      expect(find.text('Completed tasks · 1'), findsOneWidget);
      expect((await tester.runAsync(() => store.get(EntityType.projectRelease, release['id'] as String)))!['changelog'], isNull, reason: 'nothing saved yet');

      await tester.tap(find.text('Generate draft'));
      await tester.pumpAndSettle();
      expect(find.textContaining('### New features\n- Group chat'), findsOneWidget);
      await tester.tap(find.text('Publish release'));
      await settle(tester);
      final saved = (await tester.runAsync(() => store.get(EntityType.projectRelease, release['id'] as String)))!;
      expect((saved['status'], saved['changelog'], saved['publishedAtUtc'] != null), ('released', '## 1.1.0 (2026-12-01)\n\n### New features\n- Group chat\n', true));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
    });
  });
}
