import 'dart:io';

import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/devdesk/freelance_screens.dart';
import 'package:core360/features/devdesk/infra_screens.dart';
import 'package:core360/features/fitness/fitness_screens.dart';
import 'package:core360/features/life/life_screens.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/personal_seed.dart';
import 'support/screen_checks.dart';

/// Screens that overflowed with Android's largest text sizes before 0.16.0.
void main() {
  setUpAll(() async {
    AppTime.init();
    // The placeholder font of the tests is far wider than the real one.
    final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    final loader = FontLoader('Roboto');
    for (final f in ['regular', 'medium', 'bold']) {
      loader.addFont(Future.value(ByteData.sublistView(File('$fonts/roboto-$f.ttf').readAsBytesSync())));
    }
    await loader.load();
  });

  for (final (width, scale) in const [(320.0, 2.0), (360.0, 2.0), (360.0, 1.3)]) {
    testWidgets('nothing overflows on $width px with text × $scale', (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = LocalStore(db);
      final ids = (await tester.runAsync(() async {
        await store.seedDefaults();
        final ids = await seedPersonal(store);
        // A note from another source can lack the date that the editor fills in.
        await store.save(EntityType.note, {'title': 'Without a date', 'kind': 'note'});
        return ids;
      }))!;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 3000);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final MapEntry(key: name, value: screen) in <String, Widget>{
        'calendar': const CalendarScreen(),
        'notes': const NotesScreen(),
        'client': ClientScreen(id: ids['client']!),
        'server': InfraAssetScreen(id: ids['server']!),
        'fitness setup': const FitnessSetupScreen(),
      }.entries) {
        await showScreen(tester, db, store, screen);
        expect(tester.takeException(), isNull, reason: name);
      }
      await closeScreen(tester);
    });
  }
}
