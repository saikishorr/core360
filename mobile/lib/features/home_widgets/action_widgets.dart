import 'dart:convert';

import '../../core/db/app_database.dart';
import '../../core/db/local_store.dart';
import '../../core/domain/fitness_data.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import 'widget_data.dart';

const quickWidgetTiles = <String, String>{
  'water-add?ml=250': 'Water +250',
  'life/fitness': 'Start workout',
  'widget-radio?action=play': 'Play radio',
  'quickadd': 'Quick add',
  'widget-expense': 'Log expense',
  'checkin': 'Energy check-in',
  'widget-focus': 'Start focus',
  'recovery/sos': 'SOS',
  'closeout': 'Close-out',
};

List<String> decodeWidgetTiles(String? value) {
  try {
    final tiles = (jsonDecode(value ?? '[]') as List)
        .whereType<String>()
        .where(quickWidgetTiles.containsKey)
        .toSet()
        .take(8)
        .toList();
    if (tiles.length >= 2) return tiles;
  } catch (_) {}
  return quickWidgetTiles.keys.take(4).toList();
}

Map<String, String> actionWidgetData(DataSnapshot s, DateTime today) {
  final water = s[EntityType.healthRecord]
      .where(
        (r) => r['metric'] == 'water' && r['date'] == AppTime.isoDate(today),
      )
      .fold(0.0, (sum, r) => sum + r.dbl('value'));
  return {'widget_water': '${water.round()} / ${waterTargetMl(s, today)} ml'};
}

/// The debounce and mutation share one SQLite transaction, including across isolates.
Future<bool> runWidgetAction(
  AppDatabase db,
  Uri uri, {
  required Future<void> Function(DataSnapshot) refresh,
  DateTime? now,
}) async {
  if (uri.scheme != 'core360') return false;
  final host = uri.host;
  final ml = int.tryParse(uri.queryParameters['ml'] ?? '');
  final level = int.tryParse(uri.queryParameters['level'] ?? '');
  if (!(host == 'water-add' && (ml == 250 || ml == 500) ||
      host == 'water-undo' ||
      host == 'energy-save' && level != null && level >= 1 && level <= 5 ||
      host == 'habit-check' &&
          uri.queryParameters['id'] != null &&
          uri.queryParameters['date'] != null)) {
    return false;
  }
  final store = LocalStore(db);
  final at = (now ?? AppTime.nowUtc()).toUtc();
  final changed = await db.transaction(() async {
    final mode = await db.getValue('session.mode');
    if (mode != 'localOnly' && mode != 'signedIn') return false;
    final key = 'widget.debounce.${host == 'water-add' ? 'water-add' : host}';
    final previous = int.tryParse(await db.getValue(key) ?? '');
    if (previous != null &&
        at.millisecondsSinceEpoch - previous >= 0 &&
        at.millisecondsSinceEpoch - previous < 1000) {
      return false;
    }
    if (host == 'water-add') {
      final row = await store.save(EntityType.healthRecord, {
        'date': AppTime.isoDate(AppTime.local(at)),
        'metric': 'water',
        'value': ml,
        'unit': 'ml',
        'source': 'manual',
      });
      await db.setValue('widget.lastWater', row.id);
    } else if (host == 'water-undo') {
      final id = await db.getValue('widget.lastWater');
      final row = await store.get(EntityType.healthRecord, id);
      if (row == null || row['metric'] != 'water') return false;
      await store.remove(EntityType.healthRecord, row.id);
      await db.removeValue('widget.lastWater');
    } else if (host == 'energy-save') {
      await store.save(EntityType.energyCheckIn, {
        'atUtc': AppTime.isoUtc(at),
        'level': level,
        'context': 'manual',
      });
    } else {
      await completeWidgetHabit(
        db,
        uri.queryParameters['id']!,
        uri.queryParameters['date']!,
      );
    }
    await db.setValue(key, '${at.millisecondsSinceEpoch}');
    return true;
  });
  if (changed) await refresh(await widgetSnapshot(store));
  return changed;
}

/// Redact payload text while retaining non-sensitive navigation and action labels.
Map<String, String> widgetPrivacy(
  Map<String, String> values, {
  required bool active,
  required bool hidden,
}) {
  if (active && !hidden) return values;
  return {
    for (final entry in values.entries)
      entry.key: entry.key == 'widget_tasks' || entry.key == 'widget_habits'
          ? '[]'
          : active &&
                (entry.key.endsWith('_uri') ||
                    entry.key == 'widget_fitness_action')
          ? entry.value
          : entry.key.endsWith('_uri')
          ? 'core360://life/fitness'
          : active
          ? 'Hidden'
          : 'Sign in to Core360',
  };
}
