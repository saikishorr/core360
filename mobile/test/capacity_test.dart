import 'package:core360/core/domain/capacity.dart';
import 'package:core360/core/domain/snapshot.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/widgets/widgets.dart';
import 'package:core360/features/planning/capacity_screens.dart';
import 'package:core360/features/reports/reports_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Shared vectors with backend/tests/Core360.UnitTests/CapacityTests.cs.
void main() {
  setUpAll(() => AppTime.init());
  final monday = DateTime(2026, 3, 9);
  DateTime u(String s) => DateTime.parse(s);

  CapacityResult week(int allocated) {
    final shifts = <(DateTime, DateTime, DateTime)>[(u('2026-03-08T15:30:00Z'), u('2026-03-08T23:30:00Z'), DateTime(2026, 3, 8))];
    for (var d = 0; d < 5; d++) {
      shifts.add((u('2026-03-09T15:30:00Z').add(Duration(days: d)), u('2026-03-09T23:30:00Z').add(Duration(days: d)), DateTime(2026, 3, 9 + d)));
    }
    shifts.add((u('2026-03-15T15:30:00Z'), u('2026-03-15T23:30:00Z'), DateTime(2026, 3, 15)));
    final meals = [
      (u('2026-03-10T06:00:00Z'), u('2026-03-10T06:30:00Z')),
      (u('2026-03-11T06:00:00Z'), u('2026-03-11T06:30:00Z')),
      (u('2026-03-15T18:15:00Z'), u('2026-03-15T18:45:00Z')),
    ];
    return Capacity.compute(monday, u('2026-03-08T18:30:00Z'), u('2026-03-15T18:30:00Z'), shifts, meals, 420, 60, allocated);
  }

  test('capacity counts only the part of overnight shifts inside the week', () {
    final r = week(0);
    expect((r.totalMinutes, r.shiftMinutes, r.shiftDays, r.sleepMinutes, r.mealMinutes, r.commuteMinutes, r.freeMinutes), (10080, 2880, 6, 2940, 75, 360, 3825));
    expect(r.status, CapacityStatus.ok);
  });

  test('overcommit threshold', () {
    expect(week(3442).status, CapacityStatus.ok);
    expect(week(3443).status, CapacityStatus.tight);
    expect(week(3825).status, CapacityStatus.tight);
    expect(week(3826).status, CapacityStatus.overcommitted);
  });

  test('status edge cases and week start', () {
    expect(Capacity.statusOf(0, 0), CapacityStatus.ok);
    expect(Capacity.statusOf(1, 0), CapacityStatus.overcommitted);
    expect(Capacity.weekStart(DateTime(2026, 3, 15)), monday);
    expect(Capacity.weekStart(monday), monday);
    expect(Capacity.compute(monday, u('2026-03-08T18:30:00Z'), u('2026-03-15T18:30:00Z'), const [], const [], 960, null, 0).freeMinutes, 3360);
  });

  test('actuals attribute sessions, close-out and tasks without double counting', () {
    final commitments = [
      {'id': 'a', 'name': 'Exam prep', 'roadmapId': 'r1', 'weeklyMinutes': 600, 'sortOrder': 0},
      {'id': 'b', 'name': 'DSA', 'skillId': 's1', 'weeklyMinutes': 300, 'sortOrder': 1},
      {'id': 'c', 'name': 'Paused', 'isActive': false, 'weeklyMinutes': 100, 'sortOrder': 0},
      {'id': 'd', 'name': 'Side project', 'projectId': 'p1', 'weeklyMinutes': 240, 'sortOrder': 2},
    ];
    final sessions = [
      {'roadmapId': 'r1', 'startUtc': '2026-03-09T04:30:00Z', 'durationMinutes': 60},
      {'commitmentId': 'b', 'roadmapId': 'r1', 'startUtc': '2026-03-09T06:00:00Z', 'durationMinutes': 60},
      {'skillId': 's1', 'startUtc': '2026-03-10T04:30:00Z', 'durationMinutes': 45},
      {'roadmapId': 'r1', 'startUtc': '2026-03-08T18:00:00Z', 'durationMinutes': 90},
      {'commitmentId': 'c', 'roadmapId': 'r1', 'startUtc': '2026-03-10T08:00:00Z', 'durationMinutes': 30},
    ];
    final items = [
      {'id': 'i1', 'commitmentId': 'a', 'kind': 'study'},
      {'id': 'i2', 'kind': 'study'},
    ];
    final logs = [
      {'routineItemId': 'i1', 'date': '2026-03-09', 'status': 'done', 'plannedMinutes': 90},
      {'routineItemId': 'i1', 'date': '2026-03-10', 'status': 'partial', 'plannedMinutes': 90, 'actualMinutes': 30},
      {'routineItemId': 'i1', 'date': '2026-03-11', 'status': 'skipped', 'plannedMinutes': 90},
      {'routineItemId': 'i2', 'date': '2026-03-09', 'status': 'done', 'plannedMinutes': 60},
    ];
    final tasks = [
      {'projectId': 'p1', 'status': 'done', 'completedAtUtc': '2026-03-11T10:00:00Z', 'estimatedMinutes': 120},
      {'commitmentId': 'a', 'status': 'done', 'completedAtUtc': '2026-03-12T10:00:00Z', 'estimatedMinutes': 30},
      {'commitmentId': 'a', 'status': 'todo', 'estimatedMinutes': 300},
      {'commitmentId': 'a', 'status': 'done', 'completedAtUtc': '2026-03-15T19:00:00Z', 'estimatedMinutes': 300},
    ];
    final r = Capacity.actuals(commitments, sessions, logs, items, tasks, monday);
    expect(r.map((x) => x.name), ['Exam prep', 'DSA', 'Side project']);
    expect((r[0].actualMinutes, r[0].studyMinutes, r[0].routineMinutes, r[0].taskMinutes), (150, 60, 120, 30));
    expect((r[1].actualMinutes, r[1].studyMinutes, r[1].routineMinutes, r[1].taskMinutes), (105, 105, 0, 0));
    expect((r[2].actualMinutes, r[2].studyMinutes, r[2].routineMinutes, r[2].taskMinutes), (120, 0, 0, 120));
    expect(r[0].allocatedMinutes, 600);
  });

  DataSnapshot sample() => DataSnapshot({
      EntityType.planningProfile: [
        {'id': 'pp', 'sleepTargetMinutes': 480, 'commuteMinutes': 60},
      ],
      EntityType.workShift: [
        {'id': 'x', 'shiftDate': '2026-03-10', 'status': 'scheduled', 'startUtc': '2026-03-10T15:30:00Z', 'endUtc': '2026-03-10T23:30:00Z'},
        {'id': 'y', 'shiftDate': '2026-03-11', 'status': 'cancelled', 'startUtc': '2026-03-11T15:30:00Z', 'endUtc': '2026-03-11T23:30:00Z'},
      ],
      EntityType.commitment: [
        {'id': 'a', 'name': 'Exam prep', 'roadmapId': 'r1', 'weeklyMinutes': 6000},
        {'id': 'g', 'name': 'Gym', 'weeklyMinutes': 300},
      ],
      EntityType.studySession: [
        {'roadmapId': 'r1', 'startUtc': '2026-03-11T05:00:00Z', 'durationMinutes': 90},
      ],
    });

  test('forWeek reads local records like the server endpoint', () {
    final (cap, weekly) = Capacity.forWeek(sample(), DateTime(2026, 3, 12));
    expect((cap.weekStart, cap.shiftMinutes, cap.commuteMinutes, cap.freeMinutes, cap.allocatedMinutes), (monday, 480, 60, 10080 - 480 - 3360 - 60, 6300));
    expect(cap.status, CapacityStatus.overcommitted);
    expect(weekly.first.actualMinutes, 90);
  });

  testWidgets('dashboard card warns when overcommitted and stays hidden without commitments', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: Scaffold(body: CapacityCard(snapshot: sample(), today: DateTime(2026, 3, 12)))));
    expect(find.text('Overcommitted'), findsOneWidget);
    expect(find.textContaining('too much'), findsOneWidget);
    expect(find.text('Exam prep'), findsOneWidget);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: Scaffold(body: CapacityCard(snapshot: DataSnapshot({}), today: DateTime(2026, 3, 12)))));
    expect(find.byType(AppCard), findsNothing);
  });

  test('weekly review lists actual vs allocated per commitment; other periods do not', () {
    final week = PersonalReview(sample(), monday, DateTime(2026, 3, 16));
    expect(week.commitments.map((c) => (c.name, c.actualMinutes, c.allocatedMinutes)), [('Exam prep', 90, 6000), ('Gym', 0, 300)]);
    expect(PersonalReview(sample(), DateTime(2026, 3), DateTime(2026, 4)).commitments, isEmpty);
  });
}
