import 'dart:io';

import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/invest.dart';
import 'package:core360/core/forms/form_engine.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/notifications/notification_planner.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/forms/entity_forms.dart';
import 'package:core360/features/invest/invest_watch_screens.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Shared vectors with backend/tests/Core360.UnitTests/AlertMathTests.cs.
final _created = DateTime.utc(2026, 11, 20, 6);

Json _a(String kind, {int? t, int? lo, int? hi, int? move, bool active = true}) => {
      'id': '00000000-0000-0000-0000-0000000000aa', 'instrumentId': 'x', 'kind': kind, 'thresholdE4': ?t, 'rangeLowE4': ?lo, 'rangeHighE4': ?hi, 'moveBps': ?move,
      'isActive': active, 'createdAtUtc': AppTime.isoUtc(_created),
    };

Json _p(int e4, {int day = 25, int hoursAfterCreation = 24}) =>
    {'id': 'p$day$e4', 'instrumentId': 'x', 'priceE4': e4, 'priceDate': '2026-11-${day.toString().padLeft(2, '0')}', 'source': 'amfi', 'basis': 'nav', 'retrievedAtUtc': AppTime.isoUtc(_created.add(Duration(hours: hoursAfterCreation)))};

void main() {
  setUpAll(() => AppTime.init());

  test('threshold, range and move crossings match the server vectors', () {
    (bool, bool) ev(Json a, Json? latest, Json? prev) {
      final e = AlertMath.evaluate(a, latest, prev);
      return (e.conditionMet, e.fired);
    }

    for (final (kind, latest, prev, met, fired) in const [
      ('atOrAbove', 1010000, 990000, true, true),
      ('atOrAbove', 1000000, 990000, true, true),
      ('atOrAbove', 1010000, 1005000, true, false),
      ('atOrAbove', 990000, 1010000, false, false),
      ('atOrBelow', 990000, 1010000, true, true),
      ('atOrBelow', 980000, 990000, true, false),
    ]) {
      expect(ev(_a(kind, t: 1000000), _p(latest), _p(prev, day: 24)), (met, fired), reason: '$kind $latest after $prev');
    }
    final range = _a('entersRange', lo: 900000, hi: 950000);
    expect([ev(range, _p(920000), _p(1000000, day: 24)).$2, ev(range, _p(920000), _p(930000, day: 24)).$2, ev(range, _p(950000), null).$2, ev(range, _p(950001), null).$1], [true, false, true, false]);
    final move = _a('movesBy', move: 500);
    expect([ev(move, _p(1050000), _p(1000000, day: 24)).$2, ev(move, _p(1049999), _p(1000000, day: 24)).$2, ev(move, _p(950000), _p(1000000, day: 24)).$2, ev(move, _p(950000), null).$1],
        [true, false, true, false]);
    final above = _a('atOrAbove', t: 1000000);
    expect(ev(above, _p(1010000, hoursAfterCreation: -1), _p(990000, day: 24, hoursAfterCreation: -30)), (true, false));
    expect(ev(_a('atOrAbove', t: 1000000, active: false), _p(1010000), _p(990000, day: 24)).$2, isFalse);
    expect(ev(above, null, null), (false, false));
    expect(AlertMath.eventKey('00000000-0000-0000-0000-0000000000aa', _p(1)), 'invest-alert-00000000-0000-0000-0000-0000000000aa-2026-11-25-amfi');
  });

  group('planner', () {
    final now = DateTime.utc(2026, 11, 26, 4, 30); // 10:00 IST
    Map<EntityType, List<Json>> data() => {
          EntityType.instrument: [{'id': 'x', 'name': 'Index Fund'}],
          EntityType.priceAlert: [{..._a('atOrAbove', t: 1000000), 'createdAtUtc': AppTime.isoUtc(now.subtract(const Duration(days: 2)))}],
          EntityType.pricePoint: [
            {..._p(990000, day: 24), 'retrievedAtUtc': AppTime.isoUtc(now.subtract(const Duration(days: 1)))},
            {..._p(1010000, day: 25), 'retrievedAtUtc': AppTime.isoUtc(now.subtract(const Duration(minutes: 5)))},
          ],
          EntityType.sipPlan: [{'id': 's', 'instrumentId': 'x', 'amountMinor': 500000, 'frequency': 'monthly', 'dayOfMonth': 28, 'startDate': '2026-01-28', 'status': 'active'}],
        };

    test('an alert notifies once per triggering price; SIP reminder the day before', () {
      final times = <String, DateTime>{};
      final first = planNotifications(data(), const NotificationPrefs(), now, alertTimes: times);
      final alert = first.singleWhere((n) => n.category == NotifyCategory.investments && n.key.startsWith('invest-alert-'));
      expect(alert.title, 'Index Fund at or above ₹100.00');
      expect(alert.body, contains('not advice'));
      expect(alert.whenUtc, now.add(const Duration(seconds: 30)));
      expect(times.keys, [alert.key]);
      // Re-planned before it is shown: same time, still scheduled (no duplicate, no loss).
      expect(planNotifications(data(), const NotificationPrefs(), now.add(const Duration(seconds: 10)), alertTimes: times).where((n) => n.key == alert.key).single.whenUtc, alert.whenUtc);
      // After it was shown it never comes back for the same price.
      expect(planNotifications(data(), const NotificationPrefs(), now.add(const Duration(minutes: 2)), alertTimes: times).where((n) => n.key == alert.key), isEmpty);

      final sip = first.singleWhere((n) => n.key.startsWith('sip-'));
      expect((sip.title, AppTime.local(sip.whenUtc).day, AppTime.local(sip.whenUtc).hour), ('SIP tomorrow: Index Fund', 27, 9));
      expect(planNotifications(data(), const NotificationPrefs(), now).where((n) => n.key.startsWith('invest-alert-')), isEmpty); // no memory passed → alerts not planned
    });

    test('quiet hours defer the alert and the deferred time is remembered; a disabled category plans nothing', () {
      final night = DateTime.utc(2026, 11, 25, 17, 30); // 23:00 IST
      final d = data();
      d[EntityType.pricePoint]!.last['retrievedAtUtc'] = AppTime.isoUtc(night.subtract(const Duration(minutes: 1)));
      final times = <String, DateTime>{};
      final planned = planNotifications(d, const NotificationPrefs(quietStartMinutes: 22 * 60, quietEndMinutes: 7 * 60), night, alertTimes: times);
      final alert = planned.singleWhere((n) => n.key.startsWith('invest-alert-'));
      expect((AppTime.local(alert.whenUtc).hour, times[alert.key]), (7, alert.whenUtc));
      expect(planNotifications(d, const NotificationPrefs(disabled: {NotifyCategory.investments}), night, alertTimes: {}).where((n) => n.category == NotifyCategory.investments), isEmpty);
    });

    test('monthly portfolio review on the 1st at 10:00 once there are investment transactions', () {
      final d = {...data(), EntityType.investmentTransaction: [{'id': 't'}]};
      final review = planNotifications(d, const NotificationPrefs(), now, horizon: const Duration(days: 10)).where((n) => n.key.startsWith('invest-review-')).single;
      expect((AppTime.local(review.whenUtc).day, AppTime.local(review.whenUtc).month, AppTime.local(review.whenUtc).hour), (1, 12, 10));
      expect(planNotifications(data(), const NotificationPrefs(), now, horizon: const Duration(days: 10)).where((n) => n.key.startsWith('invest-review-')), isEmpty);
    });

    test('the notification service loads every entity type the planner reads', () {
      final source = File('lib/core/notifications/notification_planner.dart').readAsStringSync();
      final read = RegExp(r'data\[EntityType\.(\w+)\]').allMatches(source).map((m) => m.group(1)!).toSet();
      expect(read.difference(plannerInputTypes.map((t) => t.name).toSet()), isEmpty);
    });
  });

  test('price alert form converts prices and percentages and mirrors the server rules', () {
    final def = entityForms[EntityType.priceAlert]!;
    final saved = def.beforeSave!({...def.defaults!(), 'instrumentId': 'x', 'kind': 'entersRange', '_low': '200', '_high': '250.5', '_price': '1'});
    expect((saved['rangeLowE4'], saved['rangeHighE4'], saved['thresholdE4'], saved.containsKey('_low')), (2000000, 2505000, null, false));
    expect(def.prepare!(saved)['_high'], '250.5');
    expect(def.validate!({'kind': 'entersRange', '_low': '300', '_high': '200'}).keys, ['_high']);
    expect(def.validate!({'kind': 'atOrAbove'}).keys, ['_price']);
    expect(def.validate!({'kind': 'movesBy', '_move': '0.05'}).keys, ['_move']);
    expect(def.beforeSave!({'kind': 'movesBy', '_move': '5'})['moveBps'], 500);
  });

  group('screens', () {
    late AppDatabase db;
    late LocalStore store;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = LocalStore(db);
    });
    tearDown(() => db.close());

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    Widget app(Widget home) => ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db), localStoreProvider.overrideWithValue(store)],
          child: MaterialApp(theme: AppTheme.dark(), home: home),
        );

    Future<(Json, Json, Json)> holding() async {
      final acc = await store.save(EntityType.investmentAccount, {'name': 'Demat', 'kind': 'demat'});
      final x = await store.save(EntityType.instrument, {'name': 'X', 'assetClass': 'equity', 'exchange': 'nse', 'symbol': 'X'});
      final buy = await store.save(EntityType.investmentTransaction, {'investmentAccountId': acc['id'], 'instrumentId': x['id'], 'txType': 'buy', 'tradeDate': '2026-01-05', 'quantityE4': 100000, 'amountMinor': 100000});
      await store.save(EntityType.investmentTransaction, {'investmentAccountId': acc['id'], 'instrumentId': x['id'], 'txType': 'sell', 'tradeDate': '2026-03-05', 'quantityE4': 100000, 'amountMinor': 120000});
      return (acc, x, buy);
    }

    test('editor replay check: shrinking, moving or over-selling is refused; deleting warns', () async {
      final (acc, x, buy) = await holding();
      expect(await investmentTxStoredErrors({...buy, 'quantityE4': 50000}, store), contains('_qty')); // the later sale needs 10 units
      expect(await investmentTxStoredErrors({...buy, 'notes': 'fine'}, store), isEmpty);
      expect(await investmentTxStoredErrors({'investmentAccountId': acc['id'], 'instrumentId': x['id'], 'txType': 'sell', 'tradeDate': '2026-04-01', 'quantityE4': 10000, 'amountMinor': 1}, store), contains('_qty'));
      final y = await store.save(EntityType.instrument, {'name': 'Y', 'assetClass': 'equity', 'exchange': 'nse', 'symbol': 'Y'});
      expect((await investmentTxStoredErrors({...buy, 'instrumentId': y['id']}, store)).keys, ['instrumentId']);
      expect(await investmentTxDeleteWarning(buy, store), contains('Needs review'));
      final sell = (await store.all(EntityType.investmentTransaction)).singleWhere((t) => t['txType'] == 'sell');
      expect(await investmentTxDeleteWarning(sell, store), isNull);
    });

    testWidgets('the transaction editor shows the replay error instead of saving', (tester) async {
      final (_, _, buy) = (await tester.runAsync(holding))!;
      await tester.pumpWidget(app(EntityFormScreen(type: EntityType.investmentTransaction, definition: entityForms[EntityType.investmentTransaction]!, id: buy['id'] as String)));
      await settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Quantity (units)'), '5');
      await tester.tap(find.text('Save'));
      await settle(tester);
      expect(find.textContaining('would sell more units than are held'), findsOneWidget);
      expect((await tester.runAsync(() => store.get(EntityType.investmentTransaction, buy['id'] as String)))!['quantityE4'], 100000);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
    });

    testWidgets('watchlist shows the latest price, its date and the move since added', (tester) async {
      await tester.runAsync(() async {
        final inst = await store.save(EntityType.instrument, {'name': 'Example Co', 'assetClass': 'equity', 'exchange': 'nse', 'symbol': 'EXCO'});
        final w = await store.save(EntityType.watchlist, {'name': 'Research'});
        await store.save(EntityType.pricePoint, {'instrumentId': inst['id'], 'priceDate': '2026-10-01', 'priceE4': 1000000, 'basis': 'manual', 'source': 'manual'});
        await store.save(EntityType.pricePoint, {'instrumentId': inst['id'], 'priceDate': AppTime.isoDate(AppTime.today()), 'priceE4': 1100000, 'basis': 'manual', 'source': 'manual'});
        await store.save(EntityType.watchlistItem, {'watchlistId': w['id'], 'instrumentId': inst['id'], 'addedOn': '2026-10-02', 'note': 'Order book'});
      });
      await tester.pumpWidget(app(const WatchlistsScreen()));
      await settle(tester);
      expect(find.text('Research'), findsOneWidget);
      expect(find.textContaining('+10.00 % since added'), findsOneWidget);
      expect(find.textContaining('₹110.00 · ${AppTime.isoDate(AppTime.today())} · current'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
    });

    testWidgets('alerts screen explains waiting and already-true states without firing for old prices', (tester) async {
      await tester.runAsync(() async {
        final inst = await store.save(EntityType.instrument, {'name': 'Example Co', 'assetClass': 'equity', 'exchange': 'nse', 'symbol': 'EXCO'});
        await store.save(EntityType.pricePoint, {'instrumentId': inst['id'], 'priceDate': '2026-10-01', 'priceE4': 1000000, 'basis': 'manual', 'source': 'manual', 'retrievedAtUtc': '2026-10-01T10:00:00Z'});
        await store.save(EntityType.priceAlert, {'instrumentId': inst['id'], 'kind': 'atOrBelow', 'thresholdE4': 1200000, 'isActive': true});
        await store.save(EntityType.priceAlert, {'instrumentId': inst['id'], 'kind': 'atOrAbove', 'thresholdE4': 1200000, 'isActive': true});
      });
      await tester.pumpWidget(app(const PriceAlertsScreen()));
      await settle(tester);
      expect(find.textContaining('Condition already true at ₹100.00'), findsOneWidget);
      expect(find.textContaining('Waiting · latest ₹100.00'), findsOneWidget);
      expect(find.text('Triggered'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
    });
  });
}
