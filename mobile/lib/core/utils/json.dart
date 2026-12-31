import 'dart:convert';

Map<String, dynamic> jsonDecodeSafe(String s) {
  try {
    final v = jsonDecode(s);
    return v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};
  } on FormatException {
    return <String, dynamic>{};
  }
}

String jsonEncodeSafe(Object? value) => jsonEncode(value);

/// Digits at [at], or a negative number when there is anything else.
int _digits(String s, int at, int count) {
  var n = 0;
  for (var i = at; i < at + count; i++) {
    final d = s.codeUnitAt(i) - 0x30;
    if (d < 0 || d > 9) return -1;
    n = n * 10 + d;
  }
  return n;
}

/// The date of "2026-03-10…" at midnight. Same result as [DateTime.parse], which is many times slower; screens read thousands of dates.
DateTime parseDay(String s) {
  if (s.codeUnitAt(4) == 0x2D && s.codeUnitAt(7) == 0x2D) {
    final y = _digits(s, 0, 4), m = _digits(s, 5, 2), d = _digits(s, 8, 2);
    if (y >= 0 && m >= 0 && d >= 0) return DateTime(y, m, d);
  }
  return DateTime.parse(s.substring(0, 10));
}

/// An instant such as "2026-03-10T08:15:00.000Z". Other notations go to [DateTime.parse].
DateTime parseInstant(String s) {
  final end = s.length - 1;
  if (end >= 19 && s.codeUnitAt(end) == 0x5A && s.codeUnitAt(4) == 0x2D && s.codeUnitAt(7) == 0x2D && s.codeUnitAt(10) == 0x54 && s.codeUnitAt(13) == 0x3A && s.codeUnitAt(16) == 0x3A) {
    final y = _digits(s, 0, 4), mo = _digits(s, 5, 2), d = _digits(s, 8, 2), h = _digits(s, 11, 2), mi = _digits(s, 14, 2), sec = _digits(s, 17, 2);
    var micros = 0;
    if (end > 19) {
      final digits = end - 20 > 6 ? 6 : end - 20;
      micros = s.codeUnitAt(19) == 0x2E && digits > 0 && _digits(s, 20, end - 20) >= 0 ? _digits(s, 20, digits) : -1;
      for (var i = digits; i < 6; i++) {
        micros *= 10;
      }
    }
    if (y >= 0 && mo >= 0 && d >= 0 && h >= 0 && mi >= 0 && sec >= 0 && micros >= 0) return DateTime.utc(y, mo, d, h, mi, sec, 0, micros);
  }
  return DateTime.parse(s).toUtc();
}

/// Typed accessors for JSON records (server camelCase format).
extension JsonX on Map<String, dynamic> {
  String str(String k, [String fallback = '']) => (this[k] as String?) ?? fallback;

  String? strOrNull(String k) {
    final v = this[k];
    return v is String && v.isNotEmpty ? v : null;
  }

  int integer(String k, [int fallback = 0]) => (this[k] as num?)?.toInt() ?? fallback;

  int? intOrNull(String k) => (this[k] as num?)?.toInt();

  double dbl(String k, [double fallback = 0]) => (this[k] as num?)?.toDouble() ?? fallback;

  bool flag(String k) => this[k] == true;

  DateTime? utc(String k) {
    final v = this[k];
    return v is String && v.isNotEmpty ? parseInstant(v) : null;
  }

  DateTime? date(String k) {
    final v = this[k];
    return v is String && v.length >= 10 ? parseDay(v) : null;
  }

  String get id => this['id'] as String;
}
