import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/features/media/media_history.dart';
import 'package:core360/features/media/media_library.dart';
import 'package:core360/features/media/media_report.dart';
import 'package:drift/native.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _RemovedLibrary extends MediaLibrary {
  @override
  Future<List<DeviceMedia>> query(MediaKind kind) async => [];
}

void main() {
  testWidgets(
    'report shows missing files, switches chart range and confirms clearing',
    (tester) async {
      AppTime.init();
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await MediaHistory(
        db,
      ).add('music', {(AppTime.isoDate(AppTime.today()), 'missing'): 120000});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            mediaLibraryProvider.overrideWithValue(_RemovedLibrary()),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const MediaReportScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Removed file'), findsWidgets);
      expect(
        tester.widget<BarChart>(find.byType(BarChart)).data.barGroups.length,
        7,
      );
      await tester.tap(find.text('Last 30 days'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<BarChart>(find.byType(BarChart)).data.barGroups.length,
        30,
      );
      await tester.tap(find.byTooltip('Clear media history'));
      await tester.pumpAndSettle();
      expect(find.text('Clear media history?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(BarChart), findsOneWidget);
      await tester.tap(find.byTooltip('Clear media history'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Play some music to see your report'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
}
