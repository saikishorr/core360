import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/invest.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/notifications/notification_planner.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/invest/invest_journal_screens.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Shared vectors with backend/tests/Core360.UnitTests/JournalMathTests.cs.
Json _n(String research, {String? next, String? last, String decision = 'researching', int? months}) =>
    {'researchDate': research, 'nextReviewOn': ?next, 'lastReviewedOn': ?last, 'decision': decision, 'plannedHorizonMonths': ?months};

void main() {
  setUpAll(() => AppTime.init());

  test('review dates, due state, horizon and thesis changes match the server', () {
    final today = DateTime(2026, 11, 26);
    expect(AppTime.isoDate(JournalMath.nextReview(_n('2026-08-28'))), '2026-11-26');
    expect([JournalMath.reviewDue(_n('2026-08-28'), today), JournalMath.reviewDue(_n('2026-08-29'), today)], [true, false]);
    expect(AppTime.isoDate(JournalMath.nextReview(_n('2026-01-01', next: '2027-01-01', last: '2026-06-01'))), '2027-01-01');
    expect(AppTime.isoDate(JournalMath.nextReview(_n('2026-01-01', last: '2026-06-01'))), '2026-08-30');
    expect([for (final d in ['rejected', 'exited', 'invested']) JournalMath.reviewDue(_n('2026-01-01', decision: d), today)], [false, false, true]);
    expect([
      JournalMath.horizonElapsedBps(_n('2026-01-01'), today),
      JournalMath.horizonElapsedBps(_n('2026-01-01', months: 12), DateTime(2026, 7, 2)),
      JournalMath.horizonElapsedBps(_n('2024-01-01', months: 12), today),
      JournalMath.horizonElapsedBps(_n('2026-12-01', months: 12), today),
    ], [null, 4986, 10000, 0]);
    final a = {'thesis': 'Margins expand', 'risks': 'Input costs', 'decision': 'researching'};
    expect(JournalMath.thesisChanged(a, {...a, 'reviewNotes': 'Q2 in line'}), isFalse);
    expect(JournalMath.thesisChanged(a, {...a, 'risks': 'Input costs, FX'}), isTrue);
    expect(JournalMath.thesisChanged(a, {...a, 'decision': 'invested'}), isTrue);
  });

  test('review reminder on the review date at 10:00 for open theses only', () {
    final now = DateTime.utc(2026, 11, 26, 4, 30);
    final data = {
      EntityType.instrument: [{'id': 'x', 'name': 'Gamma Ltd'}],
      EntityType.researchNote: [
        {'id': 'open', 'instrumentId': 'x', ..._n('2026-09-01', next: '2026-11-28')},
        {'id': 'closed', 'instrumentId': 'x', ..._n('2026-09-01', next: '2026-11-28', decision: 'rejected')},
      ],
    };
    final r = planNotifications(data, const NotificationPrefs(), now).where((n) => n.key.startsWith('journal-')).single;
    expect((r.title, r.route, AppTime.local(r.whenUtc).day, AppTime.local(r.whenUtc).hour), ('Review your thesis: Gamma Ltd', '/invest/journal/open', 28, 10));
  });

  group('device', () {
    late AppDatabase db;
    late LocalStore store;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = LocalStore(db);
    });
    tearDown(() => db.close());

    Future<(Json, Json)> seed() async {
      final inst = await store.save(EntityType.instrument, {'name': 'Gamma Ltd', 'assetClass': 'equity', 'exchange': 'nse', 'symbol': 'GAMMA'});
      await store.save(EntityType.pricePoint, {'instrumentId': inst['id'], 'priceDate': '2026-08-18', 'priceE4': 1000000, 'basis': 'manual', 'source': 'manual'});
      final s = DataSnapshot({for (final t in EntityType.values) t: await store.all(t)});
      final initial = newResearchNote(s, inst['id'] as String);
      final note = await store.save(EntityType.researchNote, {
        ...initial, 'researchDate': '2026-08-18', 'thesis': 'Order book doubles', 'risks': 'Execution delays', 'reconsiderIf': 'Order inflow falls two quarters', 'plannedHorizonMonths': 24,
      });
      await store.save(EntityType.pricePoint, {'instrumentId': inst['id'], 'priceDate': AppTime.isoDate(AppTime.today()), 'priceE4': 1150000, 'basis': 'manual', 'source': 'manual'});
      return (inst, note);
    }

    test('a new note snapshots the latest price; thesis edits keep the previous version, review notes do not', () async {
      final (_, note) = await seed();
      expect((note['priceAtResearchE4'], note['priceAtResearchDate']), (1000000, '2026-08-18'));
      await store.save(EntityType.researchNote, {...note, 'reviewNotes': 'Q2 orders +18 %'});
      expect(await store.all(EntityType.researchNoteRevision), isEmpty);
      final edited = (await store.get(EntityType.researchNote, note['id'] as String))!;
      await store.save(EntityType.researchNote, {...edited, 'risks': 'Execution delays; customer concentration', 'decision': 'invested'});
      final rev = (await store.all(EntityType.researchNoteRevision)).single;
      expect((rev['researchNoteId'], rev['risks'], rev['decision'], rev['thesis']), (note['id'], 'Execution delays', 'researching', 'Order book doubles'));
    });

    testWidgets('note screen: then vs now, review due, mark reviewed, earlier versions', (tester) async {
      final (_, note) = (await tester.runAsync(seed))!;
      await tester.runAsync(() async => store.save(EntityType.researchNote, {...(await store.get(EntityType.researchNote, note['id'] as String))!, 'risks': 'Changed'}));
      await tester.pumpWidget(ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
        child: MaterialApp(theme: AppTheme.light(), home: ResearchNoteScreen(id: note['id'] as String)),
      ));
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(find.text('Price at research: ₹100.00 (2026-08-18)'), findsOneWidget);
      expect(find.text('Up 15.00 % since research'), findsOneWidget);
      expect(find.text('Not currently held.'), findsOneWidget);
      expect(find.text('Review due'), findsOneWidget); // researched more than 90 days ago
      await tester.tap(find.text('Mark reviewed'));
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump(const Duration(milliseconds: 500));
      }
      final saved = (await tester.runAsync(() => store.get(EntityType.researchNote, note['id'] as String)))!;
      expect(saved['lastReviewedOn'], AppTime.isoDate(AppTime.today()));
      await tester.scrollUntilVisible(find.text('Earlier versions (1)'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('Earlier versions (1)'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
    });
  });
}
