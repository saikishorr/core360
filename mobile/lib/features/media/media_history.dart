import 'dart:async';
import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../../core/db/app_database.dart';
import '../../core/utils/formatters.dart';

/// Pure position accounting. Wall time rejects seeks and prevents process-death
/// backfill; only a previous playing+ready sample can contribute.
class PlaybackDelta {
  DateTime? _at;
  Duration _position = Duration.zero;
  bool _active = false;
  Map<String, int> sample(DateTime at, Duration position, bool active) {
    final before = _at;
    final delta = position.inMilliseconds - _position.inMilliseconds;
    final elapsed = before == null ? 0 : at.difference(before).inMilliseconds;
    final valid =
        _active && elapsed > 0 && delta > 0 && (delta - elapsed).abs() <= 1200;
    _at = at;
    _position = position;
    _active = active;
    if (!valid) return {};
    final counted = math.min(delta, 3000);
    return splitMediaDays(at.subtract(Duration(milliseconds: counted)), at);
  }

  void reset() {
    _at = null;
    _active = false;
  }
}

/// Calendar boundaries use the configured user zone, including DST transitions.
Map<String, int> splitMediaDays(DateTime start, DateTime end) {
  final result = <String, int>{};
  var cursor = start.toUtc();
  while (cursor.isBefore(end)) {
    final local = AppTime.local(cursor);
    final next = AppTime.startOfDayUtc(
      DateTime(local.year, local.month, local.day + 1),
    );
    final until = next.isBefore(end) ? next : end;
    result[AppTime.isoDate(local)] = until.difference(cursor).inMilliseconds;
    cursor = until;
  }
  return result;
}

int mediaTotal(Iterable<MediaDay> rows, {String? since, String? until}) => rows
    .where(
      (r) =>
          (since == null || r.day.compareTo(since) >= 0) &&
          (until == null || r.day.compareTo(until) <= 0),
    )
    .fold(0, (sum, r) => sum + r.milliseconds);

Map<String, int> mediaDaily(Iterable<MediaDay> rows) {
  final values = <String, int>{};
  for (final r in rows) {
    values.update(
      r.day,
      (v) => v + r.milliseconds,
      ifAbsent: () => r.milliseconds,
    );
  }
  return values;
}

List<MapEntry<String, int>> mediaTop(
  Iterable<MediaDay> rows,
  String Function(String) group, {
  int limit = 10,
}) {
  final values = <String, int>{};
  for (final r in rows) {
    values.update(
      group(r.mediaId),
      (v) => v + r.milliseconds,
      ifAbsent: () => r.milliseconds,
    );
  }
  return (values.entries.toList()..sort((a, b) {
        final cmp = b.value.compareTo(a.value);
        return cmp != 0 ? cmp : a.key.compareTo(b.key);
      }))
      .take(limit)
      .toList();
}

int mediaStreak(Iterable<String> days, DateTime today) {
  final set = days.toSet();
  var date = DateTime.utc(today.year, today.month, today.day);
  if (!set.contains(AppTime.isoDate(date))) {
    date = date.subtract(const Duration(days: 1));
  }
  var count = 0;
  while (set.contains(AppTime.isoDate(date))) {
    count++;
    date = date.subtract(const Duration(days: 1));
  }
  return count;
}

class MediaHistory {
  MediaHistory._(this.db);
  static final _instances = Expando<MediaHistory>();
  factory MediaHistory(AppDatabase db) => _instances[db] ??= MediaHistory._(db);
  final AppDatabase db;
  int epoch = 0;
  final _trackers = <MediaHistoryTracker>{};
  Future<void> _writes = Future.value();
  Future<void> add(String kind, Map<(String, String), int> values, {int? epoch}) {
    final revision = epoch ?? this.epoch;
    final operation = _writes.then(
      (_) => db.transaction(() async {
        if (revision != this.epoch) return;
        for (final e in values.entries) {
          await db.customStatement(
            'INSERT INTO media_days (day, kind, media_id, milliseconds) VALUES (?, ?, ?, ?) '
            'ON CONFLICT(day, kind, media_id) DO UPDATE SET milliseconds = milliseconds + excluded.milliseconds',
            [e.key.$1, kind, e.key.$2, e.value],
          );
        }
        db.notifyUpdates({TableUpdate.onTable(db.mediaDays)});
      }),
    );
    _writes = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> flush() async {
    for (final t in [..._trackers]) {
      await t.flush();
    }
    await _writes;
  }

  Future<void> clear() async {
    epoch++;
    for (final t in _trackers) {
      t._pending.clear();
      t.delta.reset();
    }
    await _writes;
    await db.delete(db.mediaDays).go();
  }
}

class MediaHistoryTracker {
  MediaHistoryTracker(this.history, this.kind) {
    history._trackers.add(this);
  }
  final MediaHistory history;
  final String kind;
  final delta = PlaybackDelta();
  final _pending = <(String, String), int>{};
  String? _id;
  DateTime? _flushed;
  void sample(String? id, Duration position, bool active, {DateTime? at}) {
    final now = at ?? AppTime.nowUtc();
    if (id != _id) {
      delta.reset();
      _id = id;
    }
    final increments = delta.sample(now, position, active);
    if (id != null) {
      for (final e in increments.entries) {
        _pending.update(
          (e.key, id),
          (v) => v + e.value,
          ifAbsent: () => e.value,
        );
      }
    }
    _flushed ??= now;
    if (!active || now.difference(_flushed!).inSeconds >= 30) {
      _flushed = now;
      unawaited(flush());
    }
  }

  Future<void> flush() async {
    if (_pending.isEmpty) return;
    final batch = Map<(String, String), int>.from(_pending);
    _pending.clear();
    final epoch = history.epoch;
    try {
      await history.add(kind, batch, epoch: epoch);
    } catch (_) {
      if (epoch != history.epoch) return;
      for (final e in batch.entries) {
        _pending.update(e.key, (v) => v + e.value, ifAbsent: () => e.value);
      }
    }
  }

  Future<void> dispose() async {
    delta.reset();
    await flush();
    history._trackers.remove(this);
  }
}
