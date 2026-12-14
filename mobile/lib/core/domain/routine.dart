import 'package:uuid/uuid.dart';

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';

/// Shift-anchored routines. Mirrors backend Domain/Common/RoutineServices.cs and Application/Validation/RoutineRules.cs
/// (RoutineShiftHook). Shared test vectors: test/routine_test.dart ⇔ tests/Core360.UnitTests/RoutineTests.cs.

/// RFC 4122 v5 ids (URL namespace) – identical to the server's DeterministicId.
abstract final class DeterministicId {
  static String create(String name) => const Uuid().v5(Namespace.url.value, name);

  static String routineBlock(String shiftId, String itemId) => create('core360:routine:$shiftId:$itemId');

  static String offDayBlock(DateTime date, String itemId) => create('core360:routine:${AppTime.isoDate(date)}:$itemId');
}

final class PlannedBlock {
  const PlannedBlock(this.id, this.routineItemId, this.kind, this.title, this.startUtc, this.endUtc, this.reminderMinutesBefore);

  final String id;
  final String routineItemId;
  final String kind;
  final String title;
  final DateTime startUtc;
  final DateTime endUtc;
  final int? reminderMinutesBefore;
}

final class RecoveryGap {
  const RecoveryGap(this.previous, this.next, this.gapMinutes, this.sleepOpportunityMinutes, this.minSleepMinutes);

  final Json previous;
  final Json next;
  final int gapMinutes;

  /// Gap minus the template's recovery buffer (commute, meals, winding down).
  final int sleepOpportunityMinutes;
  final int minSleepMinutes;

  bool get isShort => sleepOpportunityMinutes < minSleepMinutes;
}

abstract final class RoutinePlanner {
  static bool isActiveShift(Json s) => s['isDeleted'] != true && (s['status'] == 'scheduled' || s['status'] == 'worked');

  /// Template for [shift] (null = off day): one bound to the shift's template, else the default shift-day routine.
  /// Ties are broken by id (ordinal) – same as the server.
  static Json? resolve(Iterable<Json> templates, Json? shift) {
    final active = templates.where((t) => t['isActive'] != false && t['isDeleted'] != true).toList()..sort((a, b) => a.id.compareTo(b.id));
    if (shift == null) return active.where((t) => t['appliesTo'] == 'offDay').firstOrNull;
    final shiftDay = active.where((t) => t['appliesTo'] == 'shiftDay').toList();
    final bound = shift['shiftTemplateId'];
    return shiftDay.where((t) => bound != null && t['shiftTemplateId'] == bound).firstOrNull ?? shiftDay.where((t) => t['shiftTemplateId'] == null).firstOrNull;
  }

  /// Blocks for [shift] (anchored to its UTC start/end) or, when [shift] is null, for the off day [date].
  static List<PlannedBlock> generate(Json template, Iterable<Json> items, Json? shift, DateTime date) {
    final dayStart = AppTime.startOfDayUtc(date);
    final ordered = items.where((i) => i['isActive'] != false && i['isDeleted'] != true && i['routineTemplateId'] == template.id).toList()
      ..sort((a, b) {
        final c = a.dbl('sortOrder').compareTo(b.dbl('sortOrder'));
        return c != 0 ? c : a.id.compareTo(b.id);
      });
    final out = <PlannedBlock>[];
    for (final item in ordered) {
      final anchor = switch (item['anchor']) {
        'shiftStart' when shift != null => shift.utc('startUtc'),
        'shiftEnd' when shift != null => shift.utc('endUtc')?.add(Duration(minutes: shift.integer('overtimeMinutes'))),
        'dayStart' => dayStart,
        _ => null,
      };
      if (anchor == null) continue;
      final start = anchor.add(Duration(minutes: item.integer('offsetMinutes')));
      out.add(PlannedBlock(
        shift == null ? DeterministicId.offDayBlock(date, item.id) : DeterministicId.routineBlock(shift.id, item.id),
        item.id,
        item.str('kind', 'custom'),
        item.str('title'),
        start,
        start.add(Duration(minutes: item.integer('durationMinutes', 30))),
        item.intOrNull('reminderMinutesBefore'),
      ));
    }
    return out;
  }

  /// Recovery windows (< 24 h) between consecutive active shifts; no routine template → no warnings.
  static List<RecoveryGap> recoveryGaps(Iterable<Json> shifts, List<Json> templates) {
    final ordered = shifts.where(isActiveShift).where((s) => s.utc('startUtc') != null && s.utc('endUtc') != null).toList()
      ..sort((a, b) => a.utc('startUtc')!.compareTo(b.utc('startUtc')!));
    final out = <RecoveryGap>[];
    for (var i = 1; i < ordered.length; i++) {
      final prev = ordered[i - 1];
      final next = ordered[i];
      final gap = next.utc('startUtc')!.difference(prev.utc('endUtc')!).inMinutes;
      final template = resolve(templates, next);
      if (gap >= 24 * 60 || template == null) continue;
      final opportunity = gap - template.integer('recoveryBufferMinutes', 120);
      out.add(RecoveryGap(prev, next, gap, opportunity < 0 ? 0 : opportunity, template.integer('minSleepMinutes', 420)));
    }
    return out;
  }
}

/// Regenerates the routine blocks of [shift] and the off-day blocks of the dates it touches.
/// Device equivalent of the server's RoutineShiftHook; edited blocks are never changed.
Future<void> reconcileRoutineForShift(LocalStore store, Json shift, Json? previous) async {
  final templates = await store.all(EntityType.routineTemplate);
  final events = await store.all(EntityType.calendarEvent);
  final own = events.where((e) => e['routineShiftId'] == shift.id).toList();
  if (templates.isEmpty && own.isEmpty) return;
  final items = await store.all(EntityType.routineItem);

  final template = RoutinePlanner.isActiveShift(shift) ? RoutinePlanner.resolve(templates, shift) : null;
  final date = shift.date('shiftDate');
  if (date == null) return;
  await _apply(store, own, template == null ? const [] : RoutinePlanner.generate(template, items, shift, date), shift.id, date, template);

  final dates = {AppTime.isoDate(date), if (previous?.date('shiftDate') != null) AppTime.isoDate(previous!.date('shiftDate')!)};
  final shifts = await store.all(EntityType.workShift);
  for (final iso in dates) {
    await _reconcileOffDay(store, DateTime.parse(iso), templates, items, events, [...shifts.where((s) => s.id != shift.id), shift]);
  }
}

/// Makes sure off days in the next [days] days have their off-day routine (device convenience, run on start-up and after
/// routine edits), and that every upcoming shift reflects the current templates.
Future<void> refreshUpcomingRoutine(LocalStore store, {int days = 7, DateTime? today}) async {
  final start = today ?? AppTime.today();
  final templates = await store.all(EntityType.routineTemplate);
  final events = await store.all(EntityType.calendarEvent);
  if (templates.isEmpty && !events.any((e) => e['routineItemId'] != null)) return;
  final items = await store.all(EntityType.routineItem);
  final shifts = await store.all(EntityType.workShift);
  for (final s in shifts) {
    final d = s.date('shiftDate');
    if (d == null || d.isBefore(start) || !d.isBefore(start.add(Duration(days: days)))) continue;
    final template = RoutinePlanner.isActiveShift(s) ? RoutinePlanner.resolve(templates, s) : null;
    await _apply(store, events.where((e) => e['routineShiftId'] == s.id).toList(), template == null ? const [] : RoutinePlanner.generate(template, items, s, d), s.id, d, template);
  }
  for (var i = 0; i < days; i++) {
    await _reconcileOffDay(store, start.add(Duration(days: i)), templates, items, events, shifts);
  }
}

Future<void> _reconcileOffDay(LocalStore store, DateTime date, List<Json> templates, List<Json> items, List<Json> events, List<Json> shifts) async {
  final iso = AppTime.isoDate(date);
  final hasShift = shifts.any((s) => s['shiftDate'] == iso && RoutinePlanner.isActiveShift(s));
  final offTemplate = RoutinePlanner.resolve(templates, null);
  final existing = events.where((e) => e['routineShiftId'] == null && e['routineItemId'] != null && e['linkedEntityType'] == null && e['routineDate'] == iso).toList();
  final desired = hasShift || offTemplate == null ? const <PlannedBlock>[] : RoutinePlanner.generate(offTemplate, items, null, date);
  await _apply(store, existing, desired, null, date, offTemplate);
}

Future<void> _apply(LocalStore store, List<Json> existing, List<PlannedBlock> desired, String? shiftId, DateTime date, Json? template) async {
  final protected = (await store.all(EntityType.routineLog)).where((l) => l['status'] != 'skipped').map((l) => l['calendarEventId']).toSet();
  final wanted = desired.map((d) => d.id).toSet();
  for (final e in existing) {
    if (e.flag('isUserEdited') || protected.contains(e.id) || wanted.contains(e.id)) continue;
    await store.remove(EntityType.calendarEvent, e.id, runHooks: false);
  }
  final iso = AppTime.isoDate(date);
  for (final b in desired) {
    final found = await store.getWithDeleted(EntityType.calendarEvent, b.id);
    final current = found?.$1;
    if (protected.contains(b.id) || (current != null && current.flag('isUserEdited'))) continue;
    final record = {
      ...?current,
      'id': b.id,
      'title': b.title,
      'eventType': 'timeBlock',
      'startUtc': AppTime.isoUtc(b.startUtc),
      'endUtc': AppTime.isoUtc(b.endUtc),
      'allDay': false,
      'reminderMinutesBefore': b.reminderMinutesBefore,
      'routineItemId': b.routineItemId,
      'routineShiftId': shiftId,
      'routineDate': iso,
      'routineKind': b.kind,
      'isUserEdited': false,
      'description': template == null ? null : 'From routine "${template.str('name')}"',
    };
    final unchanged = current != null &&
        found!.$2 == false &&
        current['title'] == b.title &&
        current.utc('startUtc') == b.startUtc &&
        current.utc('endUtc') == b.endUtc &&
        current['reminderMinutesBefore'] == b.reminderMinutesBefore &&
        current['routineDate'] == iso &&
        current['routineKind'] == b.kind;
    if (unchanged) continue;
    await store.save(EntityType.calendarEvent, record, runHooks: false);
  }
}
