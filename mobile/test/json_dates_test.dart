import 'dart:math';

import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/utils/json.dart';
import 'package:flutter_test/flutter_test.dart';

/// The app's own date parser has to agree with `DateTime.parse` on everything it accepts, and to refuse what that refuses.
void main() {
  test('instants', () {
    final random = Random(7);
    String two(int n) => '$n'.padLeft(2, '0');
    final samples = [
      for (var i = 0; i < 5000; i++)
        '${1900 + random.nextInt(300)}-${two(1 + random.nextInt(12))}-${two(1 + random.nextInt(31))}T${two(random.nextInt(24))}:${two(random.nextInt(60))}:${two(random.nextInt(60))}'
            '${i.isEven ? '' : '.${'${random.nextInt(9999999)}'.padLeft(7, '0').substring(0, 1 + random.nextInt(7))}'}Z',
      for (var i = 0; i < 200; i++) DateTime.fromMicrosecondsSinceEpoch(random.nextInt(1 << 31) * 1000000 + random.nextInt(1000000), isUtc: true).toIso8601String(),
      // Other notations, also accepted by the general parser.
      '2026-03-10', '2026-03-10T08:15Z', '2026-03-10 08:15:00Z', '2026-03-10T08:15:00+05:30', '2026-03-10T08:15:00.123-0200', '20260310T081500Z', '2026-13-40T25:61:61Z', '-0044-03-15T00:00:00Z', '2026-03-10T08:15:00,5Z',
    ];
    for (final s in samples) {
      final expected = DateTime.parse(s).toUtc();
      expect(parseInstant(s), expected, reason: s);
      expect(parseInstant(s).isUtc, isTrue, reason: s);
      expect(<String, dynamic>{'at': s}.utc('at'), expected, reason: s);
    }
    for (final s in ['x', '2026-03-1xT08:15:00Z', '2026-03-10T08:15:0xZ', '2026-03-10T08:15:00.Z', '2026-03-10T08:15:00.12x4Z', '2026-03-10T08:15:00.1234567xZ', '2026/03/10T08:15:00Z', 'aaaaaaaaaaaaaaaaaaaaaaaaZ']) {
      expect(() => DateTime.parse(s), throwsFormatException, reason: s);
      expect(() => parseInstant(s), throwsFormatException, reason: s);
    }
  });

  test('dates', () {
    for (var d = DateTime(1995, 1, 1); d.isBefore(DateTime(2060)); d = DateTime(d.year, d.month, d.day + 1)) {
      final s = AppTime.isoDate(d);
      expect(parseDay(s), DateTime.parse(s), reason: s);
    }
    expect(parseDay('2026-03-10T23:59:59Z'), DateTime(2026, 3, 10));
    expect(parseDay('2026-02-31'), DateTime.parse('2026-02-31'));
    expect(<String, dynamic>{'d': '2026-03'}.date('d'), isNull);
    for (final s in ['2026-03-1x', 'abcd-ef-gh', '2026.03.10']) {
      expect(() => parseDay(s), throwsFormatException, reason: s);
    }
  });

  test('a date is written as yyyy-MM-dd and a day starts at local midnight', () {
    AppTime.init('America/New_York');
    addTearDown(() => AppTime.setZone('Asia/Kolkata'));
    expect(AppTime.isoDate(DateTime(987, 6, 5)), '0987-06-05');
    expect(AppTime.isoDate(DateTime.utc(2026, 12, 31, 23)), '2026-12-31');
    // Clocks change on 8 March and 1 November 2026.
    expect([for (final d in [DateTime(2026, 3, 8), DateTime(2026, 3, 9), DateTime(2026, 11, 1), DateTime(2026, 11, 2)]) AppTime.startOfDayUtc(d)],
        [DateTime.utc(2026, 3, 8, 5), DateTime.utc(2026, 3, 9, 4), DateTime.utc(2026, 11, 1, 4), DateTime.utc(2026, 11, 2, 5)]);
  });
}
