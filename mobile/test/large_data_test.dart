import 'dart:convert';

import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/shiftsync.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Years of data. Before 0.16.0 every event searched all tasks, so one save took seconds with the numbers used here.
/// The time limits are many times what is needed today, so that a slow computer does not fail them.
void main() {
  setUpAll(AppTime.init);

  late AppDatabase db;
  late LocalStore store;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  String id(int kind, int i) => '00000000-0000-4000-8000-$kind${i.toString().padLeft(11, '0')}';

  Json record(String id, Json fields) => {...fields, 'id': id, 'version': 1, 'isDeleted': false, 'updatedAtUtc': '2026-01-01T00:00:00.000Z'};

  Future<void> write(EntityType type, List<Json> records) => db.batch((b) => b.insertAll(db.records, [
        for (final r in records)
          RecordsCompanion.insert(entityType: type.typeName, id: r.id, data: jsonEncode(r), updatedAtMs: 0),
      ]));

  Future<Duration> timed(Future<void> Function() work) async {
    final watch = Stopwatch()..start();
    await work();
    return watch.elapsed;
  }

  test('few and many records are read in the same way', () async {
    for (final n in [10, 4000]) {
      await db.delete(db.records).go();
      await write(EntityType.taskItem, [for (var i = 0; i < n; i++) record(id(1, i), {'title': 'Task $i', 'status': 'todo'})]);
      await write(EntityType.note, [for (var i = 0; i < n; i++) record(id(2, i), {'title': 'Note $i'})]);
      await store.remove(EntityType.note, id(2, 3), runHooks: false);
      final s = await loadSnapshot(db);
      expect(s[EntityType.taskItem].length, n);
      expect(s[EntityType.note].length, n - 1, reason: 'a deleted record is not read');
      expect({for (final t in s[EntityType.taskItem]) t.id: t.str('title')}, {for (final t in await store.all(EntityType.taskItem)) t.id: t.str('title')});
    }
  });

  test('saving a task and planning a shift day stay quick with years of events and tasks', () async {
    final today = AppTime.today();
    String at(int day, int hour) => AppTime.isoUtc(AppTime.toUtc(DateTime(today.year, today.month, today.day - day, hour)));
    final tasks = [for (var i = 0; i < 6000; i++) record(id(1, i), {'title': 'Task $i', 'status': i % 9 == 0 ? 'todo' : 'done', 'priority': 'medium', 'dueAtUtc': at(i ~/ 6, 18)})];
    final events = [
      for (var i = 0; i < 5000; i++)
        record(id(2, i), {'title': 'Event $i', 'description': 'ShiftSync plan', 'taskId': id(1, i), 'startUtc': at(i ~/ 3, 9 + i % 8), 'endUtc': at(i ~/ 3, 10 + i % 8)}),
      record(id(3, 1), {'title': 'Sleep', 'routineKind': 'sleep', 'startUtc': at(0, 0), 'endUtc': at(0, 7)}),
    ];
    await write(EntityType.taskItem, tasks);
    await write(EntityType.calendarEvent, events);

    final now = AppTime.toUtc(DateTime(today.year, today.month, today.day, 8));
    late ShiftDayProposal plan;
    final planning = await timed(() async => plan = proposeShiftDay(const [], events, tasks, now));
    expect(plan.hasSleep, isTrue);
    expect(planning, lessThan(const Duration(seconds: 2)));

    final saving = await timed(() => store.save(EntityType.taskItem, {'title': 'One more', 'status': 'todo', 'priority': 'medium'}));
    expect(saving, lessThan(const Duration(seconds: 3)));
    expect((await store.all(EntityType.taskItem)).where((t) => t['title'] == 'One more').length, 1);
  }, timeout: const Timeout(Duration(seconds: 60)));
}
