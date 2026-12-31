import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'snapshot.dart';

typedef TimelineEntry = ({DateTime date, String title, String? detail, EntityType type, String id, bool career});

/// Life and career history read from the records that already exist, plus the user's own life events.
List<TimelineEntry> buildTimeline(DataSnapshot s) {
  final out = <TimelineEntry>[];
  void add(EntityType type, Json r, DateTime? date, String title, {String? detail, bool career = false}) {
    if (date != null) out.add((date: date, title: title, detail: detail, type: type, id: r.id, career: career));
  }

  DateTime? localDay(Json r, String key) => r.utc(key) == null ? null : AppTime.dateOnly(AppTime.local(r.utc(key)!));

  for (final e in s[EntityType.lifeEvent]) {
    add(EntityType.lifeEvent, e, e.date('eventDate'), e.str('title'), detail: e.str('kind').humanized, career: const {'work', 'education'}.contains(e['kind']));
  }
  for (final g in s[EntityType.goal].where((g) => g['status'] == 'completed')) {
    add(EntityType.goal, g, localDay(g, 'completedAtUtc'), 'Goal reached: ${g.str('title')}');
  }
  for (final e in s[EntityType.employment]) {
    add(EntityType.employment, e, e.date('startDate'), 'Joined ${e.str('companyName')}', detail: e.str('role'), career: true);
    add(EntityType.employment, e, e.date('endDate'), 'Left ${e.str('companyName')}', detail: e.str('role'), career: true);
  }
  // Amounts are left out on purpose: the timeline is often shown to others.
  for (final r in s[EntityType.salaryRecord]) {
    add(EntityType.salaryRecord, r, r.date('effectiveDate'), r.strOrNull('title') ?? 'Salary change', detail: 'Salary record', career: true);
  }
  for (final c in s[EntityType.certification]) {
    add(EntityType.certification, c, c.date('issuedOn'), 'Certified: ${c.str('name')}', detail: c.str('issuingOrganization'), career: true);
  }
  for (final j in s[EntityType.workJournalEntry].where((j) => j['entryType'] == 'achievement')) {
    add(EntityType.workJournalEntry, j, j.date('date'), j.str('title'), detail: 'Achievement at work', career: true);
  }
  for (final b in s[EntityType.libraryItem].where((b) => b['status'] == 'finished')) {
    add(EntityType.libraryItem, b, b.date('finishedOn'), 'Finished ${b.str('title')}', detail: b.strOrNull('author'));
  }
  return out..sort((a, b) => b.date.compareTo(a.date));
}

/// Repeating and one-off life events in the next [days] days, soonest first.
List<({DateTime date, Json event, int? years})> upcomingLifeEvents(DataSnapshot s, DateTime today, {int days = 30}) {
  final t = AppTime.dateOnly(today);
  final end = DateTime(t.year, t.month, t.day + days);
  final out = <({DateTime date, Json event, int? years})>[];
  for (final e in s[EntityType.lifeEvent]) {
    final first = e.date('eventDate');
    if (first == null) continue;
    if (!e.flag('repeatsYearly')) {
      if (!first.isBefore(t) && !first.isAfter(end)) out.add((date: first, event: e, years: null));
      continue;
    }
    for (var year = t.year > first.year ? t.year : first.year; year <= end.year; year++) {
      // 29 February is kept on 28 February in other years.
      final last = DateTime(year, first.month + 1, 0).day;
      final d = DateTime(year, first.month, first.day > last ? last : first.day);
      if (!d.isBefore(t) && !d.isAfter(end)) out.add((date: d, event: e, years: year - first.year));
    }
  }
  return out..sort((a, b) => a.date.compareTo(b.date));
}
