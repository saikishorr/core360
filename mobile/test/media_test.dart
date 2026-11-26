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
  @override
  Stream<PlaybackEvent> get playbackEventStream => const Stream.empty();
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
    sources.addAll(audioSources);
    index = initialIndex;
    indices.add(index);
    return const Duration(minutes: 2);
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
