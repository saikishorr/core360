import 'package:intl/intl.dart';
import 'package:timezone/data/latest_10y.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'json.dart';

/// Money is always integer minor units (paise). Never use double for amounts.
abstract final class MoneyFmt {
  static final _inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
  static final _inrCompact = NumberFormat.compactCurrency(locale: 'en_IN', symbol: '₹', decimalDigits: 1);

  static String format(int minor, {bool compact = false, bool signed = false}) {
    final major = minor / 100;
    final text = compact && minor.abs() >= 1000000 ? _inrCompact.format(major) : _inr.format(major);
    return signed && minor > 0 ? '+$text' : text;
  }

  /// Parses user input like "1,250.50" into minor units exactly (string arithmetic, no floating point).
  static int? parse(String input) {
    final cleaned = input.replaceAll(RegExp(r'[₹,\s]'), '');
    final match = RegExp(r'^(-)?(\d{0,13})(?:\.(\d{0,2}))?$').firstMatch(cleaned);
    if (cleaned.isEmpty || match == null || (match.group(2)!.isEmpty && (match.group(3) ?? '').isEmpty)) {
      return null;
    }
    final whole = int.parse(match.group(2)!.isEmpty ? '0' : match.group(2)!);
    final frac = int.parse((match.group(3) ?? '').padRight(2, '0'));
    final value = whole * 100 + frac;
    return match.group(1) == null ? value : -value;
  }

  /// Editable representation of minor units, e.g. 125050 -> "1250.50".
  static String toInput(int? minor) {
    if (minor == null) return '';
    final negative = minor < 0;
    final abs = minor.abs();
    final s = '${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
    return negative ? '-$s' : s;
  }
}

/// Time-zone aware date handling. Values are stored in UTC and presented in the user's configured zone.
abstract final class AppTime {
  static tz.Location _location = tz.UTC;
  static bool _initialised = false;

  static void init([String zone = 'Asia/Kolkata']) {
    if (!_initialised) {
      tzdata.initializeTimeZones();
      _initialised = true;
    }
    setZone(zone);
  }

  static void setZone(String zone) {
    try {
      _location = tz.getLocation(zone);
    } on Object {
      _location = tz.getLocation('Asia/Kolkata');
    }
  }

  static tz.Location get location => _location;

  static String get zoneName => _location.name;

  static DateTime nowUtc() => DateTime.now().toUtc();

  /// Wall-clock time in the user's zone (returned as a TZDateTime, which is a DateTime).
  static DateTime local(DateTime utc) => tz.TZDateTime.from(utc.toUtc(), _location);

  static DateTime now() => local(nowUtc());

  static DateTime today() {
    final n = now();
    return DateTime(n.year, n.month, n.day);
  }

  /// Converts a wall-clock date/time in the user's zone to UTC.
  static DateTime toUtc(DateTime wallClock) =>
      tz.TZDateTime(_location, wallClock.year, wallClock.month, wallClock.day, wallClock.hour, wallClock.minute, wallClock.second).toUtc();

  static DateTime startOfDayUtc(DateTime date) => tz.TZDateTime(_location, date.year, date.month, date.day).toUtc();

  static DateTime? parseUtc(Object? iso) => iso is String && iso.isNotEmpty ? parseInstant(iso) : null;

  static String isoUtc(DateTime dt) => dt.toUtc().toIso8601String();

  /// DateOnly <-> "yyyy-MM-dd"
  static DateTime? parseDate(Object? s) => s is String && s.length >= 10 ? parseDay(s) : null;

  static String isoDate(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String isoTime(int hour, int minute) => '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}:00';

  static bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
}

abstract final class DateFmt {
  static String day(DateTime d) => DateFormat('EEE, d MMM').format(d);

  static String date(DateTime d) => DateFormat('d MMM yyyy').format(d);

  static String shortDate(DateTime d) => DateFormat('d MMM').format(d);

  static String time(DateTime d) => DateFormat('HH:mm').format(d);

  static String dateTime(DateTime d) => DateFormat('d MMM, HH:mm').format(d);

  static String month(DateTime d) => DateFormat('MMMM yyyy').format(d);

  static String weekday(DateTime d) => DateFormat('EEEE').format(d);

  /// Relative label for a UTC instant in the user's zone: Today 14:00, Tomorrow, 12 Mar …
  static String relative(DateTime utc) {
    final l = AppTime.local(utc);
    final today = AppTime.today();
    final d = AppTime.dateOnly(l);
    final diff = d.difference(today).inDays;
    final t = time(l);
    return switch (diff) {
      0 => 'Today $t',
      1 => 'Tomorrow $t',
      -1 => 'Yesterday $t',
      _ when diff > 1 && diff < 7 => '${DateFormat('EEE').format(l)} $t',
      _ => dateTime(l),
    };
  }

  static String duration(int minutes) {
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (h == 0) return '${m}m';
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }
}

String greeting(int hour) => switch (hour) {
      < 5 => 'Good night',
      < 12 => 'Good morning',
      < 17 => 'Good afternoon',
      < 21 => 'Good evening',
      _ => 'Good night',
    };

extension StringX on String {
  String get capitalized => isEmpty ? this : this[0].toUpperCase() + substring(1);

  /// "interviewScheduled" -> "Interview scheduled"
  String get humanized {
    final spaced = replaceAllMapped(RegExp(r'(?<=[a-z0-9])([A-Z])'), (m) => ' ${m[1]!.toLowerCase()}');
    return spaced.capitalized;
  }
}
