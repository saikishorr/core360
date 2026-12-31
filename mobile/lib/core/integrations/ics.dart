import 'dart:convert';

import 'package:intl/intl.dart';

import '../db/local_store.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';

/// Calendar file (RFC 5545) that Google Calendar, Outlook and phone calendars can import. Times are in UTC. [details] adds
/// place and description; without it only titles and times leave the app.
String icsCalendar({Iterable<Json> events = const [], Iterable<Json> shifts = const [], required DateTime nowUtc, bool details = false}) {
  final stamp = _utc(nowUtc);
  final lines = <String>['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//Core360//Calendar//EN', 'CALSCALE:GREGORIAN', 'METHOD:PUBLISH'];
  void add(String id, String title, DateTime from, DateTime to, {bool allDay = false, String? rule, String? place, String? text}) {
    lines.addAll(['BEGIN:VEVENT', 'UID:$id@core360', 'DTSTAMP:$stamp']);
    if (allDay) {
      final start = AppTime.local(from), end = AppTime.local(to);
      // The end date is the day after the last day; midnight already is that day.
      final next = end.hour == 0 && end.minute == 0 && end.day != start.day ? end.day : end.day + 1;
      lines.addAll(['DTSTART;VALUE=DATE:${_day(start)}', 'DTEND;VALUE=DATE:${_day(DateTime(end.year, end.month, next))}']);
    } else {
      lines.addAll(['DTSTART:${_utc(from)}', 'DTEND:${_utc(to)}']);
    }
    // Only characters of a recurrence rule, so that a record cannot add lines of its own.
    if (rule != null && RegExp(r'^[A-Z0-9=;,:+-]+$').hasMatch(rule)) lines.add('RRULE:$rule');
    lines.add('SUMMARY:${_text(title)}');
    if (details && (place ?? '').isNotEmpty) lines.add('LOCATION:${_text(place!)}');
    if (details && (text ?? '').isNotEmpty) lines.add('DESCRIPTION:${_text(text!)}');
    lines.add('END:VEVENT');
  }

  for (final e in events) {
    final from = e.utc('startUtc'), to = e.utc('endUtc');
    if (from == null || to == null || to.isBefore(from)) continue;
    add(e.id, e.str('title'), from, to, allDay: e.flag('allDay'), rule: e.strOrNull('recurrenceRule')?.replaceFirst(RegExp('^RRULE:'), ''), place: e.strOrNull('location'), text: e.strOrNull('description'));
  }
  for (final s in shifts) {
    final from = s.utc('startUtc'), to = s.utc('endUtc');
    if (from == null || to == null || to.isBefore(from) || s['status'] == 'cancelled') continue;
    add(s.id, s['status'] == 'leave' ? 'Leave' : 'Work shift', from, to, text: s.strOrNull('notes'));
  }
  lines.add('END:VCALENDAR');
  return '${lines.map(_fold).join('\r\n')}\r\n';
}

/// Events and shifts from [today] on; recurring events are always included.
({List<Json> events, List<Json> shifts}) icsSelection(Iterable<Json> events, Iterable<Json> shifts, DateTime nowUtc, {int days = 90}) {
  bool inRange(Json r) {
    final from = r.utc('startUtc'), to = r.utc('endUtc');
    return from != null && to != null && to.isAfter(nowUtc) && from.isBefore(nowUtc.add(Duration(days: days)));
  }

  return (events: events.where((e) => e.strOrNull('recurrenceRule') != null || inRange(e)).toList(), shifts: shifts.where(inRange).toList());
}

final _stampFormat = DateFormat("yyyyMMdd'T'HHmmss'Z'");
final _dayFormat = DateFormat('yyyyMMdd');

String _utc(DateTime d) => _stampFormat.format(d.toUtc());

String _day(DateTime d) => _dayFormat.format(d);

String _text(String s) => s.replaceAll(r'\', r'\\').replaceAll(';', r'\;').replaceAll(',', r'\,').replaceAll(RegExp(r'\r\n|\r|\n'), r'\n');

/// Lines hold at most 75 bytes; longer ones continue on the next line after a space.
String _fold(String line) {
  final out = StringBuffer();
  var length = 0;
  for (final rune in line.runes) {
    final char = String.fromCharCode(rune);
    final bytes = utf8.encode(char).length;
    if (length + bytes > 75) {
      out.write('\r\n ');
      length = 1;
    }
    out.write(char);
    length += bytes;
  }
  return out.toString();
}
