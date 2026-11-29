import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/features/media/media_library.dart';
import 'package:core360/features/media/media_screens.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'media_test.dart' show TestLibrary;

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());
  testWidgets(
    'music folders open and system Back returns to folders, preference restored',
    (tester) async {
      await db.setValue('media.explained.music', 'true');
      await db.setValue('media.musicView', 'Folders');
      final songs = [
        for (var i = 0; i < 2; i++)
          DeviceMedia(
            id: 'content://media/$i',
            kind: MediaKind.music,
            name: 's$i',
            title: 'Song $i',
            album: 'Album',
            albumId: 'album',
            folderId: 'folder',
            folderName: 'Music folder',
            duration: 60000,
          ),
      ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            mediaLibraryProvider.overrideWithValue(TestLibrary(songs)),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const MediaScreen(initialKind: MediaKind.music),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('2 songs · 2:00'), findsOneWidget);
      await tester.tap(find.text('Music folder'));
      await tester.pumpAndSettle();
      expect(find.text('Play folder'), findsOneWidget);
      expect(find.text('Song 0'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Play folder'), findsNothing);
      expect(find.text('Music folder'), findsOneWidget);
      expect(find.text('Online'), findsNothing);
      await tester.runAsync(db.close);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
}
