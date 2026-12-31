import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/automation.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(AppTime.init);

  // Sunday 15 March 2026, 11:30 in India.
  final now = DateTime.utc(2026, 3, 15, 6);
  final allOn = AutomationRule.values.fold(const AutomationSettings(), (s, r) => s.set(r, on: true));

  final data = DataSnapshot({
    EntityType.workShift: [
      {'id': 's1', 'status': 'scheduled', 'shiftDate': '2026-03-16', 'startUtc': '2026-03-16T15:30:00Z', 'endUtc': '2026-03-16T23:30:00Z'},
      {'id': 's2', 'status': 'leave', 'shiftDate': '2026-03-17', 'startUtc': '2026-03-17T15:30:00Z', 'endUtc': '2026-03-17T23:30:00Z'},
    ],
    EntityType.calendarEvent: [
      {'id': 'e1', 'title': 'Dentist', 'startUtc': '2026-03-16T16:00:00Z', 'endUtc': '2026-03-16T17:00:00Z'},
      {'id': 'e2', 'title': 'Sleep block', 'routineItemId': 'r', 'startUtc': '2026-03-16T16:00:00Z', 'endUtc': '2026-03-16T17:00:00Z'},
      {'id': 'e3', 'title': 'Before', 'startUtc': '2026-03-16T14:30:00Z', 'endUtc': '2026-03-16T15:30:00Z'},
      {'id': 'e4', 'title': 'On leave', 'startUtc': '2026-03-17T16:00:00Z', 'endUtc': '2026-03-17T17:00:00Z'},
    ],
    EntityType.financialCategory: [{'id': 'sal', 'name': 'Salary', 'kind': 'income'}],
    EntityType.transaction: [{'id': 't', 'transactionType': 'income', 'categoryId': 'sal', 'amountMinor': 100, 'status': 'cleared', 'occurredAtUtc': '2026-03-02T06:00:00Z'}],
    EntityType.project: [
      {'id': 'p1', 'name': 'Shop', 'status': 'active', 'targetDate': '2026-03-20'},
      {'id': 'p2', 'name': 'Later', 'status': 'active', 'targetDate': '2026-05-20'},
      {'id': 'p3', 'name': 'Done', 'status': 'completed', 'targetDate': '2026-03-20'},
    ],
    EntityType.skill: [{'id': 'k', 'name': 'AWS'}],
    EntityType.studySession: [
      {'id': 'x', 'skillId': 'k', 'startUtc': '2026-03-14T06:00:00Z', 'durationMinutes': 30},
      {'id': 'x2', 'skillId': 'k', 'startUtc': '2026-03-14T12:00:00Z', 'durationMinutes': 30},
      {'id': 'old', 'skillId': 'k', 'startUtc': '2026-03-01T12:00:00Z', 'durationMinutes': 30},
      {'id': 'none', 'startUtc': '2026-03-14T06:00:00Z', 'durationMinutes': 30},
    ],
    EntityType.infraAsset: [
      {'id': 'd1', 'name': 'example.com', 'status': 'active', 'renewalDate': '2026-03-25', 'autoRenew': false},
      {'id': 'd2', 'name': 'auto.com', 'status': 'active', 'renewalDate': '2026-03-25', 'autoRenew': true},
    ],
    EntityType.decisionEntry: [
      {'id': 'c1', 'title': 'Move team', 'reviewOn': '2026-03-15'},
      {'id': 'c2', 'title': 'Reviewed', 'reviewOn': '2026-03-10', 'actualOutcome': 'fine'},
    ],
    EntityType.client: [{'id': 'cl', 'name': 'Acme'}],
    EntityType.clientInteraction: [
      {'id': 'i1', 'clientId': 'cl', 'summary': 'Send the quote', 'followUpOn': '2026-03-14', 'followUpDone': false},
      {'id': 'i2', 'clientId': 'cl', 'summary': 'Done', 'followUpOn': '2026-03-14', 'followUpDone': true},
    ],
  });

  test('every rule is off by default and settings survive storage', () {
    expect(Automation.plan(data, const AutomationSettings(), now), isEmpty);
    final s = AutomationSettings.decode(allOn.set(AutomationRule.renewal, days: 99).encode());
    expect(s[AutomationRule.renewal], (on: true, days: 60));
    expect(AutomationSettings.decode('not json').anyOn, isFalse);
  });

  test('each rule reacts to its event only', () {
    final titles = {for (final r in AutomationRule.values) r: [for (final x in Automation.plan(data, const AutomationSettings().set(r, on: true), now)) x.title]};
    expect(titles, {
      AutomationRule.shiftConflict: ['Resolve overlap: Dentist and shift'],
      AutomationRule.salaryPlan: ['Plan the salary for March 2026'],
      AutomationRule.projectDeadline: ['Check what is left for Shop'],
      AutomationRule.studyRevision: ['Revise: AWS', 'Revise: AWS'], // two sessions on one day share one key
      AutomationRule.renewal: ['Renew example.com'],
      AutomationRule.weeklyReview: ['Review the week'],
      AutomationRule.decisionReview: ['Review decision: Move team'],
      AutomationRule.clientFollowUp: ['Follow up with Acme'],
    });
    expect(Automation.plan(data, allOn, now).map((s) => s.type).toSet(), {EntityType.taskItem, EntityType.reminder});
    expect(Automation.plan(data, allOn, now).map((s) => s.key).toSet().length, 8);
  });

  group('runner', () {
    late AppDatabase db;
    late LocalStore store;
    late AutomationRunner runner;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = LocalStore(db);
      runner = AutomationRunner(store);
    });
    tearDown(() => db.close());

    test('runs once, logs why, and an undone step stays undone', () async {
      await store.db.setValue('shiftsync.mode', 'manual');
      expect((await runner.pending(data, allOn, now)).length, 8);
      expect(await runner.run(data, allOn, now), 8);
      expect((await store.all(EntityType.automationRun)).length, 8);
      expect((await store.all(EntityType.taskItem)).length, 7);
      expect((await store.all(EntityType.reminder)).length, 1);
      expect(await runner.run(data, allOn, now), 0);

      final log = (await store.all(EntityType.automationRun)).firstWhere((r) => r['rule'] == 'renewal');
      expect(log['reason'], 'example.com expires on 25 Mar 2026.');
      expect(await runner.undo(log), UndoResult.undone);
      expect(await store.get(EntityType.taskItem, log.str('recordId')), isNull);
      expect(await runner.run(data, allOn, now), 0);
    });

    test('a task the user changed is kept unless they insist', () async {
      final only = const AutomationSettings().set(AutomationRule.renewal, on: true);
      await runner.run(data, only, now);
      final log = (await store.all(EntityType.automationRun)).single;
      final task = (await store.get(EntityType.taskItem, log.str('recordId')))!;
      await store.save(EntityType.taskItem, {...task, 'title': 'Renew at the new registrar'});
      expect(await runner.undo(log), UndoResult.changed);
      expect(await store.get(EntityType.taskItem, log.str('recordId')), isNotNull);
      expect(await runner.undo(log, force: true), UndoResult.undone);
      expect(await store.get(EntityType.taskItem, log.str('recordId')), isNull);
    });

    test('two devices of one account add the same record, two accounts never share an id', () async {
      Future<String> idFor(String? owner) async {
        final db = AppDatabase(NativeDatabase.memory());
        if (owner != null) await db.setValue(LocalStore.ownerKey, owner);
        final store = LocalStore(db);
        await AutomationRunner(store).run(data, const AutomationSettings().set(AutomationRule.weeklyReview, on: true), now);
        final id = (await store.all(EntityType.taskItem)).single.id;
        expect(await store.scopedId('x'), await store.scopedId('x'));
        await db.close();
        return id;
      }

      expect(await idFor('user-1'), await idFor('user-1'));
      expect(await idFor('user-1'), isNot(await idFor('user-2')));
      expect(await idFor(null), isNot(await idFor(null)));
    });

    test('the log never leaves the device', () async {
      await runner.run(data, const AutomationSettings().set(AutomationRule.renewal, on: true), now);
      expect((await db.select(db.outbox).get()).map((o) => o.entityType).toSet(), {'TaskItem'});
      await store.setDeviceOnly(EntityType.signalDay, false); // the only optional sync choice does not include it
      expect(store.deviceOnly, containsAll(LocalStore.neverSynced));
    });
  });

  test('timestamps rewritten by the server do not count as a change', () {
    expect(AutomationRunner.isChanged({'dueAtUtc': '2026-03-15T12:30:00.000Z', 'title': 'a'}, {'dueAtUtc': '2026-03-15T12:30:00Z', 'title': 'a', 'status': 'x'}), isFalse);
    expect(AutomationRunner.isChanged({'title': 'a'}, {'title': 'b'}), isTrue);
  });
}
