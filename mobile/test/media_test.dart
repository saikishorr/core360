import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:core360/core/backup/backup_service.dart';
import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/features/media/media_library.dart';
import 'package:core360/features/media/media_screens.dart';
import 'package:core360/features/media/music_handler.dart';
import 'package:core360/features/media/video_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

class FakePlayer extends Fake implements AudioPlayer {
  final indices = StreamController<int?>.broadcast(sync: true);
  final sources = <AudioSource>[];
  int? index;
  bool shuffled = false;
  LoopMode loop = LoopMode.off;
  ShuffleOrder? order;
  @override
  Stream<PlaybackEvent> get playbackEventStream => const Stream.empty();
  @override
  Stream<IcyMetadata?> get icyMetadataStream => const Stream.empty();
  @override
  Stream<int?> get currentIndexStream => indices.stream.distinct();
  @override
  Stream<PlayerState> get playerStateStream => const Stream.empty();
  @override
  int? get currentIndex => index;
  @override
  bool get playing => false;
  @override
  ProcessingState get processingState => ProcessingState.ready;
  @override
  Duration get position => Duration.zero;
  @override
  Duration get bufferedPosition => Duration.zero;
  @override
  bool get shuffleModeEnabled => shuffled;
  @override
  LoopMode get loopMode => loop;
  @override
  Future<void> setShuffleModeEnabled(bool enabled) async {
    shuffled = enabled;
  }

  @override
  Future<void> setLoopMode(LoopMode mode) async {
    loop = mode;
  }

  @override
  Future<Duration?> setAudioSources(
    List<AudioSource> audioSources, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
    ShuffleOrder? shuffleOrder,
  }) async {
    sources.clear();
    sources.addAll(audioSources);
    order = shuffleOrder;
    order?.clear();
    order?.insert(0, sources.length);
    index = initialIndex;
    indices.add(index);
    return const Duration(minutes: 2);
  }

  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Future<void> addAudioSources(List<AudioSource> added) async {
    order?.insert(sources.length, added.length);
    sources.addAll(added);
  }

  @override
  Future<void> insertAudioSources(int at, List<AudioSource> added) async {
    order?.insert(at, added.length);
    sources.insertAll(at, added);
    if (index != null && index! >= at) index = index! + added.length;
    indices.add(index);
  }

  @override
  Future<void> moveAudioSource(int currentIndex, int newIndex) async {
    final active = sources[index!];
    sources.insert(newIndex, sources.removeAt(currentIndex));
    index = sources.indexOf(active);
    indices.add(index);
  }

  @override
  Future<void> removeAudioSourceAt(int removed) async {
    sources.removeAt(removed);
    index = index!.clamp(0, sources.length - 1);
    indices.add(index);
  }

  @override
  Future<void> stop() async {}
  @override
  Future<void> clearAudioSources() async {
    sources.clear();
    index = null;
    indices.add(null);
  }
}

class DeniedLibrary extends MediaLibrary {
  int requests = 0;
  @override
  Future<bool> allowed(MediaKind kind) async => false;
  @override
  Future<bool> request(MediaKind kind) async {
    requests++;
    return false;
  }
}

class AllowedLibrary extends MediaLibrary {
  @override
  Future<bool> allowed(MediaKind kind) async => true;
}

class TestLibrary extends MediaLibrary {
  TestLibrary(this.items);
  final List<DeviceMedia> items;
  @override
  Future<Uint8List?> thumbnail(String uri, int size, int requestId) async =>
      null;
  @override
  Stream<List<DeviceMedia>> pages(MediaKind kind, {int pageSize = 120}) async* {
    yield items;
  }

  @override
  Future<bool> allowed(MediaKind kind) async => true;
  @override
  Future<List<DeviceMedia>> query(MediaKind kind) async => items;
  @override
  Future<Uint8List?> image(String uri, {bool full = false}) async => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  test('legacy storage and Android 13 granular permission boundary', () {
    for (final kind in MediaKind.values) {
      expect(mediaPermission(kind, 28), Permission.storage);
      expect(mediaPermission(kind, 32), Permission.storage);
    }
    expect(mediaPermission(MediaKind.photos, 33), Permission.photos);
    expect(mediaPermission(MediaKind.videos, 33), Permission.videos);
    expect(mediaPermission(MediaKind.music, 33), Permission.audio);
  });
  test(
    'media session exposes three notification controls and full metadata',
    () async {
      final player = FakePlayer();
      addTearDown(player.indices.close);
      final handler = MusicHandler(db, audioPlayer: player);
      await handler.load(
        const [
          DeviceMedia(
            id: 'content://media/external/audio/media/1',
            kind: MediaKind.music,
            name: 'Song.mp3',
            title: 'Song',
            artist: 'Artist',
            art: 'content://media/external/audio/albumart/1',
          ),
        ],
        0,
        autoplay: false,
      );
      await handler.setRepeatMode(AudioServiceRepeatMode.none);
      expect(handler.playbackState.value.controls, [
        MediaControl.skipToPrevious,
        MediaControl.play,
        MediaControl.skipToNext,
      ]);
      expect(handler.playbackState.value.androidCompactActionIndices, [
        0,
        1,
        2,
      ]);
      expect(handler.mediaItem.value!.title, 'Song');
      expect(handler.mediaItem.value!.artist, 'Artist');
      expect(
        handler.mediaItem.value!.artUri,
        Uri.parse('content://media/external/audio/albumart/1'),
      );
    },
  );
  test('videos sort stably and group into folders', () {
    DeviceMedia v(
      String name,
      int added,
      int dur,
      int size,
      String bucket,
      String folder,
    ) => DeviceMedia(
      id: 'content://media/external/video/media/$name',
      kind: MediaKind.videos,
      name: name,
      title: name,
      added: added,
      duration: dur,
      size: size,
      albumId: bucket,
      album: folder,
    );
    final items = [
      v('b.mp4', 20, 5000, 300, '1', 'Camera'),
      v('A.mp4', 10, 9000, 100, '2', 'WhatsApp Video'),
      v('c.mp4', 30, 5000, 200, '1', 'Camera'),
      v('d.mp4', 30, 1000, 400, '3', ''),
    ];
    List<String> names(MediaSort s) =>
        sortMedia(items, s).map((m) => m.name).toList();
    expect(names(MediaSort.newest), ['c.mp4', 'd.mp4', 'b.mp4', 'A.mp4']);
    expect(names(MediaSort.oldest), ['A.mp4', 'b.mp4', 'c.mp4', 'd.mp4']);
    expect(names(MediaSort.nameAsc), ['A.mp4', 'b.mp4', 'c.mp4', 'd.mp4']);
    expect(names(MediaSort.nameDesc), ['d.mp4', 'c.mp4', 'b.mp4', 'A.mp4']);
    expect(names(MediaSort.longest), ['A.mp4', 'c.mp4', 'b.mp4', 'd.mp4']);
    expect(names(MediaSort.shortest), ['d.mp4', 'c.mp4', 'b.mp4', 'A.mp4']);
    expect(names(MediaSort.largest), ['d.mp4', 'b.mp4', 'c.mp4', 'A.mp4']);
    expect(names(MediaSort.smallest), ['A.mp4', 'c.mp4', 'b.mp4', 'd.mp4']);
    expect(items.first.name, 'b.mp4', reason: 'input is not mutated');
    final folders = mediaFolders(items, unnamed: 'Other videos');
    expect(folders.map((f) => f.name), [
      'Camera',
      'Other videos',
      'WhatsApp Video',
    ]);
    expect(folders.first.items.length, 2);
    expect(folders.first.size, 500);
    expect(mediaSize(512), '512 B');
    expect(mediaSize(1536), '1.5 KB');
    expect(mediaSize(250 * 1024 * 1024), '250 MB');
  });
  test(
    'media sorting uses music titles, artist and album, and kind options',
    () {
      const songs = [
        DeviceMedia(
          id: '1',
          kind: MediaKind.music,
          name: 'a.mp3',
          title: 'Zulu',
          artist: 'A',
          album: 'B',
        ),
        DeviceMedia(
          id: '2',
          kind: MediaKind.music,
          name: 'z.mp3',
          title: 'Alpha',
          artist: 'B',
          album: 'A',
        ),
        DeviceMedia(
          id: '3',
          kind: MediaKind.music,
          name: 'b.mp3',
          title: 'Beta',
          artist: 'A',
          album: 'B',
        ),
      ];
      expect(sortMedia(songs, MediaSort.nameAsc).map((m) => m.id), [
        '2',
        '3',
        '1',
      ]);
      expect(sortMedia(songs, MediaSort.artist).map((m) => m.id), [
        '3',
        '1',
        '2',
      ]);
      expect(sortMedia(songs, MediaSort.album).map((m) => m.id), [
        '2',
        '3',
        '1',
      ]);
      expect(MediaSort.optionsFor(MediaKind.photos), [
        MediaSort.newest,
        MediaSort.oldest,
        MediaSort.nameAsc,
        MediaSort.nameDesc,
        MediaSort.largest,
        MediaSort.smallest,
      ]);
      expect(MediaSort.optionsFor(MediaKind.videos).length, 8);
      expect(MediaSort.optionsFor(MediaKind.music).length, 10);
      expect(mediaFolders(songs, unnamed: 'Other music').map((f) => f.name), [
        'Other music',
      ]);
      expect(
        mediaFolders([
          const DeviceMedia(
            id: 'x',
            kind: MediaKind.photos,
            name: '',
            title: '',
          ),
        ], unnamed: 'Other photos').single.name,
        'Other photos',
      );
    },
  );
  test('video resumes valid positions and restarts completed, removed or truncated files', () {
    expect(resumeVideoPosition(12345, 90000), 12345);
    expect(resumeVideoPosition(90000, 90000), 0);
    expect(resumeVideoPosition(89000, 90000), 0);
    expect(resumeVideoPosition(-1, 90000), 0);
    expect(resumeVideoPosition(12345, 0), 0);
    expect(mediaTime(const Duration(seconds: 3661)), '1:01:01');
  });
  test(
    'search reads only permitted collections and never asks for permissions',
    () async {
      final calls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(MediaLibrary.channel, (call) async {
        calls.add(call.method);
        if (call.method == 'sdk') return 33;
        if (call.method == 'query') {
          return [
            {
              'id': 'content://media/external/audio/media/1',
              'kind': 'music',
              'name': 'Evening.mp3',
              'title': 'Evening',
            },
            {
              'id': 'content://media/external/audio/media/2',
              'kind': 'music',
              'name': 'Morning.mp3',
              'title': 'Morning',
            },
          ];
        }
        return null;
      });
      const permissions = MethodChannel(
        'flutter.baseflow.com/permissions/methods',
      );
      messenger.setMockMethodCallHandler(permissions, (call) async {
        calls.add(call.method);
        if (call.method == 'checkPermissionStatus') {
          return call.arguments == Permission.audio.value ? 1 : 0;
        }
        fail('Search must never request permission');
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(MediaLibrary.channel, null);
        messenger.setMockMethodCallHandler(permissions, null);
      });
      expect(await MediaLibrary().search('e'), isEmpty);
      final result = await MediaLibrary().search('EVENING');
      expect(result.single.name, 'Evening.mp3');
      expect(calls.where((s) => s == 'query').length, 1);
      expect(await db.select(db.records).get(), isEmpty);
    },
  );
  test('queue reorder preserves current song; remove last item and dismiss stop playback', () async {
    final player = FakePlayer();
    addTearDown(player.indices.close);
    final h = MusicHandler(db, audioPlayer: player);
    final songs = List.generate(
      3,
      (i) => DeviceMedia(
        id: 'content://media/external/audio/media/$i',
        kind: MediaKind.music,
        name: '$i.mp3',
        title: 'Track $i',
      ),
    );
    await h.load(songs, 1, autoplay: false);
    expect(h.mediaItem.value!.title, 'Track 1');
    await h.move(1, 2);
    expect(h.queue.value.map((s) => s.title), [
      'Track 0',
      'Track 2',
      'Track 1',
    ]);
    expect(h.mediaItem.value!.title, 'Track 1');
    await h.removeQueueItem(h.queue.value.first);
    expect(h.queue.value.length, 2);
    await h.onNotificationDeleted();
    expect(h.queue.value, isEmpty);
    expect(h.mediaItem.value, isNull);
    expect(player.sources, isEmpty);
  });
  test(
    'music preferences never enter records, outbox, sync or backup',
    () async {
      final player = FakePlayer();
      addTearDown(player.indices.close);
      final h = MusicHandler(db, audioPlayer: player);
      await h.setShuffleMode(AudioServiceShuffleMode.all);
      await h.setRepeatMode(AudioServiceRepeatMode.one);
      await db.setValue(
        'media.video.content://media/external/video/media/9',
        '14000',
      );
      expect(await db.getValue('media.shuffle'), 'true');
      expect(await db.getValue('media.repeat'), 'one');
      expect(await db.select(db.records).get(), isEmpty);
      expect(await db.select(db.outbox).get(), isEmpty);
      final backup = await BackupService.exportJson(LocalStore(db));
      expect(backup, isNot(contains('content://')));
      expect(backup, isNot(contains('media.repeat')));
    },
  );
  test(
    'removing current song updates metadata when numeric index stays the same',
    () async {
      final player = FakePlayer();
      addTearDown(player.indices.close);
      final h = MusicHandler(db, audioPlayer: player);
      await h.load(
        List.generate(
          2,
          (i) => DeviceMedia(
            id: 'content://media/external/audio/media/$i',
            kind: MediaKind.music,
            name: '$i.mp3',
            title: 'Track $i',
          ),
        ),
        0,
        autoplay: false,
      );
      await h.removeQueueItem(h.queue.value.first);
      expect(h.mediaItem.value!.title, 'Track 1');
      await h.removeQueueItem(h.queue.value.single);
      expect(h.queue.value, isEmpty);
      expect(h.mediaItem.value, isNull);
    },
  );
  test(
    'paged library streams first page and skips unchanged MediaStore queries',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var version = '1';
      var queries = 0;
      messenger.setMockMethodCallHandler(MediaLibrary.channel, (call) async {
        if (call.method == 'signature') return version;
        if (call.method == 'query') {
          queries++;
          final offset = (call.arguments as Map)['offset'] as int;
          return [
            for (var i = offset; i < (offset + 2).clamp(0, 3); i++)
              {'id': '$i', 'kind': 'photos', 'name': '$i', 'title': '$i'},
          ];
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(MediaLibrary.channel, null),
      );
      final library = AllowedLibrary();
      final pages = await library.pages(MediaKind.photos, pageSize: 2).toList();
      expect(pages.map((p) => p.length), [2, 1]);
      expect(queries, 2);
      expect((await library.query(MediaKind.photos)).length, 3);
      expect(queries, 2);
      version = '2';
      await library.pages(MediaKind.photos, pageSize: 2).drain<void>();
      expect(queries, 4);
    },
  );
  test(
    'queue add, insert-next, duplicate filtering and shuffle consistency',
    () async {
      final player = FakePlayer();
      addTearDown(player.indices.close);
      final h = MusicHandler(db, audioPlayer: player);
      const a = MediaItem(id: 'content://media/1', title: 'A');
      const b = MediaItem(id: 'content://media/2', title: 'B');
      const c = MediaItem(id: 'content://media/3', title: 'C');
      await h.addQueueItems([a, b, a]);
      expect(h.queue.value.map((m) => m.id), [a.id, b.id]);
      expect(h.mediaItem.value, a);
      expect(player.playing, false);
      await h.setShuffleMode(AudioServiceShuffleMode.all);
      await h.enqueue([c, b], next: true);
      expect(h.queue.value, [a, c, b]);
      expect(h.mediaItem.value, a);
      expect(h.playbackState.value.queueIndex, 0);
      expect(player.order!.indices[player.order!.indices.indexOf(0) + 1], 1);
      await h.insertQueueItem(
        0,
        const MediaItem(id: 'content://media/4', title: 'D'),
      );
      expect(h.mediaItem.value, a);
      expect(h.playbackState.value.queueIndex, 1);
      expect(player.sources.length, 4);
    },
  );
  testWidgets(
    'music sort controls playback order and multi-select adds two songs',
    (tester) async {
      await db.setValue('media.explained.music', 'true');
      final player = FakePlayer();
      addTearDown(player.indices.close);
      final h = MusicHandler(db, audioPlayer: player);
      final songs = [
        for (final title in ['Zulu', 'Alpha', 'Beta'])
          DeviceMedia(
            id: 'content://media/$title',
            kind: MediaKind.music,
            name: '$title.mp3',
            title: title,
          ),
      ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            mediaLibraryProvider.overrideWithValue(TestLibrary(songs)),
            musicHandlerProvider.overrideWithValue(h),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const MediaScreen(initialKind: MediaKind.music),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Sort music'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<MediaSort>, 'Title A–Z'),
      );
      await tester.pumpAndSettle();
      final tiles = tester
          .widgetList<ListTile>(find.byType(ListTile))
          .where((t) => t.title is Text)
          .toList();
      expect(tiles.map((t) => (t.title as Text).data).take(3), [
        'Alpha',
        'Beta',
        'Zulu',
      ]);
      await tester.tap(find.text('Beta'));
      await tester.pumpAndSettle();
      expect(h.queue.value.map((s) => s.title), ['Alpha', 'Beta', 'Zulu']);
      expect(h.mediaItem.value!.title, 'Beta');
      unawaited(h.stop());
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Alpha'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Beta'));
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);
      await tester.tap(find.byTooltip('Selected songs'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to queue'));
      await tester.pumpAndSettle();
      expect(h.queue.value.map((s) => s.title), ['Alpha', 'Beta']);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
  testWidgets('photo folders show covers only, drill down and system Back', (
    tester,
  ) async {
    await db.setValue('media.explained.photos', 'true');
    final photos = [
      for (var f = 0; f < 3; f++)
        for (var n = 0; n < 2; n++)
          DeviceMedia(
            id: '$f/$n',
            kind: MediaKind.photos,
            name: 'photo-$f-$n',
            title: 'photo-$f-$n',
            album: 'Folder $f',
            albumId: '$f',
          ),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          mediaLibraryProvider.overrideWithValue(TestLibrary(photos)),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: const MediaScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Folders'));
    await tester.pumpAndSettle();
    expect(find.byType(Card), findsNWidgets(3));
    expect(find.byType(MediaImage), findsNWidgets(3));
    expect(find.bySemanticsLabel('photo-0-0'), findsNothing);
    await tester.tap(find.text('Folder 1'));
    await tester.pumpAndSettle();
    expect(find.byType(MediaImage), findsNWidgets(2));
    expect(find.byTooltip('All folders'), findsOneWidget);
    expect(
      tester.widgetList<MediaImage>(find.byType(MediaImage)).map((m) => m.uri),
      ['1/0', '1/1'],
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(Card), findsNWidgets(3));
    await tester.pumpWidget(const SizedBox());
  });
  for (final dark in [false, true]) {
    testWidgets(
      'permission explanation precedes request and denial remains usable (${dark ? 'dark' : 'light'})',
      (tester) async {
        final library = DeniedLibrary();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              mediaLibraryProvider.overrideWithValue(library),
            ],
            child: MaterialApp(
              theme: dark ? AppTheme.dark() : AppTheme.light(),
              home: const MediaScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(library.requests, 0);
        expect(
          find.text(
            'Files stay on this device. Nothing is uploaded or copied.',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Allow access'));
        await tester.pumpAndSettle();
        expect(library.requests, 1);
        expect(find.text('Open permission settings'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
