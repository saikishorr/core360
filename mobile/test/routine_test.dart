import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/calculators.dart';
import 'package:core360/core/domain/routine.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shared test vectors with backend/tests/Core360.UnitTests/RoutineTests.cs – keep both in sync.
const shiftId = '11111111-1111-1111-1111-111111111111';
const templateId = 'bbbbbbbb-0000-0000-0000-000000000001';

Json item(int n, String kind, String anchor, int offset, int duration, {int? reminder, String template = templateId}) => {
      'id': 'aaaaaaaa-0000-0000-0000-00000000000$n',
      'routineTemplateId': template,
      'title': kind,
      'kind': kind,
      'anchor': anchor,
      'offsetMinutes': offset,
      'durationMinutes': duration,
      'reminderMinutesBefore': reminder,
      'sortOrder': n,
      'isActive': true,
    };

final nightItems = [
  item(1, 'meal', 'shiftStart', -90, 30),
  item(2, 'meal', 'shiftStart', 240, 30),
  item(3, 'sleep', 'shiftEnd', 60, 420, reminder: 15),
  item(4, 'study', 'shiftEnd', 540, 60),
];

Json nightShift(DateTime date, {String id = shiftId}) {
  final (s, e) = ShiftCalc.interval(date, '21:00:00', '05:00:00');
  return {'id': id, 'shiftDate': AppTime.isoDate(date), 'startUtc': AppTime.isoUtc(s), 'endUtc': AppTime.isoUtc(e), 'status': 'scheduled', 'shiftType': 'night'};
}

void main() {
  setUpAll(() => AppTime.init());

  group('shared vectors', () {
    test('deterministic ids match RFC 4122 v5 and the server', () {
      expect(DeterministicId.create('core360:routine:test'), '32443340-d394-5b91-8c05-ec2a4975d465');
      expect(DeterministicId.routineBlock(shiftId, nightItems[0].id), '93381fe3-67ed-546f-914d-f7fd8b4da863');
      expect(DeterministicId.offDayBlock(DateTime(2026, 3, 12), 'aaaaaaaa-0000-0000-0000-000000000005'), '7b77d54e-4e62-533a-b2bb-4f070f6d5285');
    });

    test('overnight 21:00-05:00 shift produces blocks on both dates', () {
      final blocks = RoutinePlanner.generate({'id': templateId, 'appliesTo': 'shiftDay'}, nightItems, nightShift(DateTime(2026, 3, 10)), DateTime(2026, 3, 10));
      expect(blocks, hasLength(4));
      expect(blocks[0].startUtc, DateTime.utc(2026, 3, 10, 14));
      expect(blocks[1].startUtc, DateTime.utc(2026, 3, 10, 19, 30));
      expect(AppTime.local(blocks[1].startUtc).day, 11);
      expect(blocks[2].startUtc, DateTime.utc(2026, 3, 11, 0, 30));
      expect(blocks[2].endUtc, DateTime.utc(2026, 3, 11, 7, 30));
      expect(blocks[2].reminderMinutesBefore, 15);
      expect(blocks[3].startUtc, DateTime.utc(2026, 3, 11, 8, 30));
      expect(blocks[3].id, '03929566-733d-550c-bb11-0079baecdfa3');
    });

    test('off-day template anchors to local midnight and skips shift anchors', () {
      final items = [item(5, 'workout', 'dayStart', 7 * 60, 45), item(6, 'meal', 'shiftStart', 0, 30)];
      final blocks = RoutinePlanner.generate({'id': templateId, 'appliesTo': 'offDay'}, items, null, DateTime(2026, 3, 12));
      expect(blocks, hasLength(1));
      expect(blocks.single.startUtc, DateTime.utc(2026, 3, 12, 1, 30));
      expect(blocks.single.id, '7b77d54e-4e62-533a-b2bb-4f070f6d5285');
    });

    test('resolve prefers a routine bound to the shift template', () {
      final general = {'id': '00000000-0000-0000-0000-000000000002', 'appliesTo': 'shiftDay'};
      final night = {'id': '00000000-0000-0000-0000-000000000003', 'appliesTo': 'shiftDay', 'shiftTemplateId': 'st'};
      final off = {'id': '00000000-0000-0000-0000-000000000001', 'appliesTo': 'offDay'};
      final all = [general, night, off];
      expect(RoutinePlanner.resolve(all, {'shiftTemplateId': 'st'}), same(night));
      expect(RoutinePlanner.resolve(all, {}), same(general));
      expect(RoutinePlanner.resolve(all, null), same(off));
      expect(RoutinePlanner.resolve([off], {}), isNull);
    });

    test('short recovery gap is flagged', () {
      final first = nightShift(DateTime(2026, 3, 10));
      final (s, e) = ShiftCalc.interval(DateTime(2026, 3, 11), '13:00:00', '21:00:00');
      final second = {'id': 's2', 'shiftDate': '2026-03-11', 'startUtc': AppTime.isoUtc(s), 'endUtc': AppTime.isoUtc(e), 'status': 'scheduled'};
      final (s3, e3) = ShiftCalc.interval(DateTime(2026, 3, 13), '09:00:00', '17:00:00');
      final third = {'id': 's3', 'shiftDate': '2026-03-13', 'startUtc': AppTime.isoUtc(s3), 'endUtc': AppTime.isoUtc(e3), 'status': 'scheduled'};
      final template = {'id': 't', 'appliesTo': 'shiftDay', 'minSleepMinutes': 420, 'recoveryBufferMinutes': 120};
      final gaps = RoutinePlanner.recoveryGaps([third, second, first], [template]);
      expect(gaps, hasLength(1));
      expect(gaps.single.gapMinutes, 480);
      expect(gaps.single.sleepOpportunityMinutes, 360);
      expect(gaps.single.isShort, isTrue);
      expect(RoutinePlanner.recoveryGaps([first, second], const []), isEmpty);
    });
  });

  group('local reconciliation (device hook)', () {
    late AppDatabase db;
    late LocalStore store;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      store = LocalStore(db);
      await store.save(EntityType.routineTemplate, {'id': templateId, 'name': 'Night', 'appliesTo': 'shiftDay', 'isActive': true, 'minSleepMinutes': 420, 'recoveryBufferMinutes': 120});
      for (final i in nightItems.take(3)) {
        await store.save(EntityType.routineItem, i);
      }
      await store.save(EntityType.routineTemplate, {'id': 'off-template', 'name': 'Off', 'appliesTo': 'offDay', 'isActive': true});
      await store.save(EntityType.routineItem, item(5, 'workout', 'dayStart', 7 * 60, 45, template: 'off-template'));
    });

    tearDown(() => db.close());

    Future<List<Json>> blocks() async => (await store.all(EntityType.calendarEvent)).where((e) => e['routineItemId'] != null).toList()
      ..sort((a, b) => a.str('startUtc').compareTo(b.str('startUtc')));

    test('creating a shift generates blocks; moving it moves only unedited blocks', () async {
      final shift = await store.save(EntityType.workShift, nightShift(DateTime(2026, 3, 10)));
      var list = await blocks();
      expect(list, hasLength(3));
      expect(list.every((b) => b['routineShiftId'] == shiftId && b['routineDate'] == '2026-03-10'), isTrue);

      // The user edits the sleep block.
      final sleep = list.firstWhere((b) => b['routineKind'] == 'sleep');
      await store.save(EntityType.calendarEvent, {...sleep, 'title': 'Sleep (earplugs)', 'isUserEdited': true});

      await store.save(EntityType.workShift, {...shift, ...nightShift(DateTime(2026, 3, 12))});
      list = await blocks();
      final dinner = list.firstWhere((b) => b['routineItemId'] == nightItems[0].id);
      expect(dinner.utc('startUtc'), DateTime.utc(2026, 3, 12, 14));
      final kept = list.firstWhere((b) => b.id == sleep.id);
      expect(kept.utc('startUtc'), DateTime.utc(2026, 3, 11, 0, 30));
      expect(kept['title'], 'Sleep (earplugs)');
      // 10 Mar became an off day and got the off-day routine.
      expect(list.where((b) => b['routineShiftId'] == null && b['routineDate'] == '2026-03-10'), hasLength(1));
      // Only one copy of each block exists (deterministic ids).
      expect(list.map((b) => b.id).toSet(), hasLength(list.length));
    });

    test('deleting a shift removes its generated blocks; a user-deleted block is not re-created', () async {
      final shift = await store.save(EntityType.workShift, nightShift(DateTime(2026, 4, 1)));
      final first = await blocks();
      final dinner = first.firstWhere((b) => b['routineItemId'] == nightItems[0].id);
      await store.save(EntityType.calendarEvent, {...dinner, 'isUserEdited': true}, runHooks: false);
      await store.remove(EntityType.calendarEvent, dinner.id);

      // Re-saving the shift does not bring the deleted block back.
      await store.save(EntityType.workShift, {...shift, 'notes': 'swap'});
      expect((await blocks()).where((b) => b.id == dinner.id), isEmpty);

      await store.remove(EntityType.workShift, shiftId);
      final after = await blocks();
      expect(after.where((b) => b['routineShiftId'] == shiftId), isEmpty);
      expect(after.where((b) => b['routineDate'] == '2026-04-01' && b['routineKind'] == 'workout'), hasLength(1));
    });

    test('completed blocks survive shift move and cancellation; overtime shifts pending blocks', () async {
      final shift = await store.save(EntityType.workShift, nightShift(DateTime(2026, 5, 1)));
      final before = await blocks();
      final meal = before.firstWhere((b) => b['routineKind'] == 'meal');
      final sleep = before.firstWhere((b) => b['routineKind'] == 'sleep');
      await store.save(EntityType.routineLog, {'calendarEventId': meal.id, 'status': 'done', 'date': '2026-05-01'});
      await store.save(EntityType.workShift, {...shift, 'overtimeMinutes': 90});
      expect((await store.get(EntityType.calendarEvent, sleep.id))!.utc('startUtc'), sleep.utc('startUtc')!.add(const Duration(minutes: 90)));
      await store.save(EntityType.workShift, {...shift, 'status': 'cancelled'});
      expect((await store.get(EntityType.calendarEvent, meal.id))!.utc('startUtc'), meal.utc('startUtc'));
      expect(await store.get(EntityType.calendarEvent, sleep.id), isNull);
    });

    test('bulk-scheduled shifts each get their own blocks', () async {
      for (var d = 1; d <= 3; d++) {
        await store.save(EntityType.workShift, nightShift(DateTime(2026, 5, d), id: 'shift-$d'));
      }
      final list = await blocks();
      expect(list.where((b) => b['routineShiftId'] != null), hasLength(9));
    });
  });
}
