import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/home_widgets/action_widgets.dart';
import 'package:core360/features/home_widgets/widget_data.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late LocalStore store;
  late DateTime now;
  var refreshes = 0;
  Future<bool> run(String action) => runWidgetAction(
    db,
    Uri.parse('core360://$action'),
    now: now,
    refresh: (_) async {
      refreshes++;
    },
  );
  setUp(() async {
    AppTime.init();
    db = AppDatabase(NativeDatabase.memory());
    store = LocalStore(db);
    now = DateTime.utc(2026, 11, 30, 20);
    refreshes = 0;
    await db.setValue('session.mode', 'localOnly');
  });
  test(
    'privacy removes values but retains valid lists and fitness actions',
    () {
      final values = {
        'widget_water': '500 / 2500 ml',
        'widget_tasks': '[{"title":"Private"}]',
        'widget_fitness_action': 'Start',
        'widget_fitness_uri': 'core360://life/fitness',
      };
      final hidden = widgetPrivacy(values, active: true, hidden: true);
      expect(hidden['widget_water'], 'Hidden');
      expect(hidden['widget_tasks'], '[]');
      expect(hidden['widget_fitness_action'], 'Start');
      final signedOut = widgetPrivacy(values, active: false, hidden: false);
      expect(signedOut['widget_water'], 'Sign in to Core360');
      expect(signedOut['widget_tasks'], '[]');
    },
  );
  tearDown(() => db.close());
  for (final ml in [250, 500]) {
    test(
      'water $ml saves local date, queues sync, debounces and refreshes',
      () async {
        expect(await run('water-add?ml=$ml'), isTrue);
        expect(await run('water-add?ml=$ml'), isFalse);
        final rows = await store.all(EntityType.healthRecord);
        expect(rows.single['value'], ml);
        expect(rows.single['date'], '2026-12-01');
        expect(rows.single['metric'], 'water');
        expect(rows.single['unit'], 'ml');
        expect((await db.select(db.outbox).get()).length, 1);
        expect(refreshes, 1);
        now = now.add(const Duration(seconds: 1));
        expect(await run('water-add?ml=$ml'), isTrue);
      },
    );
  }
  test(
    'undo removes only the last widget-added record and refreshes once',
    () async {
      final manual = await store.save(EntityType.healthRecord, {
        'metric': 'water',
        'value': 750,
      });
      await run('water-add?ml=250');
      now = now.add(const Duration(seconds: 2));
      await run('water-add?ml=500');
      expect(await run('water-undo'), isTrue);
      expect(await run('water-undo'), isFalse);
      expect(
        (await store.all(EntityType.healthRecord)).map((r) => r['value']),
        containsAll([750, 250]),
      );
      expect(await store.get(EntityType.healthRecord, manual['id']), isNotNull);
      expect(refreshes, 3);
      now = now.add(const Duration(seconds: 2));
      expect(await run('water-undo'), isFalse);
    },
  );
  for (var level = 1; level <= 5; level++) {
    test(
      'energy $level uses check-in entity, debounces and refreshes',
      () async {
        expect(await run('energy-save?level=$level'), isTrue);
        expect(
          await run('energy-save?level=${level == 5 ? 1 : level + 1}'),
          isFalse,
        );
        final row = (await store.all(EntityType.energyCheckIn)).single;
        expect(row['level'], level);
        expect(row['atUtc'], AppTime.isoUtc(now));
        expect(row['context'], 'manual');
        expect(refreshes, 1);
      },
    );
  }
  for (final action in [
    'water-add?ml=250',
    'water-add?ml=500',
    'water-undo',
    'energy-save?level=3',
    'habit-check?id=missing&date=2026-11-30',
  ]) {
    test('$action is ignored signed out without refresh', () async {
      await db.setValue('session.mode', 'signedOut');
      expect(await run(action), isFalse);
      expect(await db.select(db.outbox).get(), isEmpty);
      expect(refreshes, 0);
    });
  }
  test('reject malformed actions and invalid amounts/levels', () async {
    for (final action in [
      'water-add?ml=999',
      'energy-save?level=0',
      'energy-save?level=6',
      'energy-save',
      'unknown',
    ]) {
      expect(await run(action), isFalse);
    }
    expect(refreshes, 0);
  });
  test('data builders use today only, target and completed minutes', () {
    final snapshot = DataSnapshot({
      EntityType.healthRecord: [
        {'metric': 'water', 'date': '2026-11-30', 'value': 500},
        {'metric': 'water', 'date': '2026-11-29', 'value': 800},
        {'metric': 'weight', 'date': '2026-11-30', 'value': 60},
      ],
      EntityType.workoutSession: [
        {
          'date': '2026-11-30',
          'status': 'completed',
          'activeSeconds': 1200,
          'estimatedKcal': 100,
        },
      ],
    });
    expect(
      actionWidgetData(snapshot, DateTime(2026, 11, 30))['widget_water'],
      startsWith('500 / '),
    );
    final fitness = extraWidgetData(snapshot, DateTime(2026, 11, 30));
    expect(fitness['widget_fitness'], contains('100 kcal'));
    expect(fitness['widget_fitness'], contains('20 min'));
  });
  test(
    'configuration rejects corrupt/unknown/duplicate tiles and caps at eight',
    () {
      expect(decodeWidgetTiles('invalid').length, 4);
      expect(decodeWidgetTiles('["unknown"]'), hasLength(4));
      expect(decodeWidgetTiles('["quickadd","quickadd","checkin"]'), [
        'quickadd',
        'checkin',
      ]);
      expect(decodeWidgetTiles(null), hasLength(4));
    },
  );
}
