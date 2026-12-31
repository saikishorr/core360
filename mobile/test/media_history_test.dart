import 'dart:io';

import 'package:core360/core/backup/backup_service.dart';
import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/media/media_history.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => AppTime.init('Asia/Kolkata'));
  test(
    'v3 migration preserves preferences and creates empty local history',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'core360_media_migration',
      );
      final file = File('${directory.path}/db.sqlite');
      final old = AppDatabase(NativeDatabase(file));
      await old.setValue('media.videoSort', 'oldest');
      await old.customStatement('DROP TABLE media_days');
      await old.customStatement('PRAGMA user_version = 3');
      await old.close();
      final upgraded = AppDatabase(NativeDatabase(file));
      try {
        expect(await upgraded.getValue('media.videoSort'), 'oldest');
        expect(await upgraded.select(upgraded.mediaDays).get(), isEmpty);
        expect(
          (await upgraded.customSelect('PRAGMA user_version').getSingle())
              .data
              .values
              .single,
          5,
        );
      } finally {
        await upgraded.close();
        await directory.delete(recursive: true);
      }
    },
  );
  test(
    'position deltas ignore paused time, seeks and process gaps; cap stalls',
    () {
      final d = PlaybackDelta();
      final start = DateTime.utc(2026, 11, 27, 10);
      expect(d.sample(start, Duration.zero, true), isEmpty);
      expect(
        d
            .sample(
              start.add(const Duration(seconds: 1)),
              const Duration(seconds: 1),
              true,
            )
            .values
            .single,
        1000,
      );
      expect(
        d.sample(
          start.add(const Duration(seconds: 2)),
          const Duration(seconds: 60),
          true,
        ),
        isEmpty,
      );
      expect(
        d
            .sample(
              start.add(const Duration(seconds: 3)),
              const Duration(seconds: 61),
              false,
            )
            .values
            .single,
        1000,
      );
      expect(
        d.sample(
          start.add(const Duration(seconds: 20)),
          const Duration(seconds: 61),
          false,
        ),
        isEmpty,
      );
      expect(
        d.sample(
          start.add(const Duration(seconds: 21)),
          const Duration(seconds: 61),
          true,
        ),
        isEmpty,
      );
      expect(
        d
            .sample(
              start.add(const Duration(seconds: 31)),
              const Duration(seconds: 71),
              true,
            )
            .values
            .single,
        3000,
      );
      d.reset();
      expect(
        d.sample(
          start.add(const Duration(days: 1)),
          const Duration(hours: 1),
          true,
        ),
        isEmpty,
      );
    },
  );
  test('midnight splits in user zone and DST days use actual boundaries', () {
    final start = DateTime.utc(2026, 11, 27, 18, 29, 59);
    expect(splitMediaDays(start, start.add(const Duration(seconds: 2))), {
      '2026-11-27': 1000,
      '2026-11-28': 1000,
    });
    AppTime.setZone('America/New_York');
    expect(
      splitMediaDays(DateTime.utc(2026, 3, 8, 5), DateTime.utc(2026, 3, 9, 4)),
      {'2026-03-08': 23 * 3600000},
    );
  });
  test('totals, daily chart, top groups and streaks across gaps', () {
    final rows = [
      const MediaDay(
        day: '2026-11-25',
        kind: 'music',
        mediaId: '1',
        milliseconds: 60000,
      ),
      const MediaDay(
        day: '2026-11-26',
        kind: 'music',
        mediaId: '2',
        milliseconds: 120000,
      ),
      const MediaDay(
        day: '2026-11-27',
        kind: 'music',
        mediaId: '1',
        milliseconds: 180000,
      ),
    ];
    expect(mediaTotal(rows), 360000);
    expect(mediaTotal(rows, since: '2026-11-27'), 180000);
    expect(mediaDaily(rows)['2026-11-26'], 120000);
    expect(mediaTop(rows, (id) => id).first.key, '1');
    expect(mediaTop(rows, (id) => id).first.value, 240000);
    expect(mediaStreak(mediaDaily(rows).keys, DateTime(2026, 11, 27)), 3);
    expect(mediaStreak(mediaDaily(rows).keys, DateTime(2026, 11, 28)), 3);
    expect(mediaStreak(mediaDaily(rows).keys, DateTime(2026, 11, 29)), 0);
    expect(
      mediaStreak(['2026-11-25', '2026-11-27'], DateTime(2026, 11, 27)),
      1,
    );
  });
  test('local aggregate upsert, flush, clear and wipe never enter backup or outbox', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final history = MediaHistory(db);
    final t = MediaHistoryTracker(history, 'music');
    addTearDown(t.dispose);
    final at = DateTime.utc(2026, 11, 27, 18, 29, 59);
    t.sample('content://media/1', Duration.zero, true, at: at);
    t.sample(
      'content://media/1',
      const Duration(seconds: 2),
      true,
      at: at.add(const Duration(seconds: 2)),
    );
    await history.flush();
    await history.flush();
    expect(mediaTotal(await db.select(db.mediaDays).get()), 2000);
    expect(await db.select(db.outbox).get(), isEmpty);
    expect(await db.select(db.records).get(), isEmpty);
    final backup = await BackupService.exportJson(LocalStore(db));
    expect(backup, isNot(contains('content://media/1')));
    t.sample(
      'content://media/1',
      const Duration(seconds: 3),
      true,
      at: at.add(const Duration(seconds: 3)),
    );
    await history.clear();
    await history.flush();
    expect(await db.select(db.mediaDays).get(), isEmpty);
    await history.add('video', {('2026-11-27', 'id'): 1000});
    await db.wipe();
    expect(await db.select(db.mediaDays).get(), isEmpty);
  });
}
