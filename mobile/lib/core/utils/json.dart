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
    return v is String && v.isNotEmpty ? DateTime.parse(v).toUtc() : null;
  }

  DateTime? date(String k) {
    final v = this[k];
    return v is String && v.length >= 10 ? DateTime.parse(v.substring(0, 10)) : null;
  }

  String get id => this['id'] as String;
}
