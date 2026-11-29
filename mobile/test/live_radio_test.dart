import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/features/media/media_library.dart';
import 'package:core360/features/media/media_screens.dart';
import 'package:core360/features/media/music_handler.dart';
import 'package:core360/features/media/live_radio.dart';
import 'package:core360/features/media/live_radio_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:just_audio/just_audio.dart';

import 'media_test.dart' show FakePlayer, TestLibrary;

class RecordedTransport implements RadioTransport {
  final calls = <Uri>[];
  final headers = <Map<String, String>>[];
  Object? Function(Uri)? respond;
  @override
  Future<Object?> get(Uri uri, {Map<String, String> headers = const {}}) async {
    calls.add(uri);
    this.headers.add(headers);
    return respond!(uri);
  }

  @override
  void close() {}
}

class RadioTestPlayer extends FakePlayer {
  final icy = StreamController<IcyMetadata?>.broadcast(sync: true);
  bool failLoad = false;
  int retries = 0;
  @override
  Stream<IcyMetadata?> get icyMetadataStream => icy.stream;
  @override
  Future<Duration?> setAudioSources(
    List<AudioSource> audioSources, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
    ShuffleOrder? shuffleOrder,
  }) async {
    if (failLoad) {
      retries++;
      throw StateError('fixture network failure');
    }
    return super.setAudioSources(
      audioSources,
      preload: preload,
      initialIndex: initialIndex,
      initialPosition: initialPosition,
      shuffleOrder: shuffleOrder,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late RecordedTransport http;
  late RadioService api;
  final radio = jsonDecode(
    File('test/fixtures/radio_stations.json').readAsStringSync(),
  );
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    http = RecordedTransport();
    api = RadioService(db, http, random: Random(2));
  });
  tearDown(() => db.close());

  test(
    'radio replaces local queue, rejects HTTP and honors playback consent',
    () async {
      final player = FakePlayer();
      addTearDown(player.indices.close);
      final handler = MusicHandler(db, audioPlayer: player);
      final local = MusicHandler.itemFor(
        const DeviceMedia(
          id: 'content://media/one',
          kind: MediaKind.music,
          name: 'One',
          title: 'One',
        ),
      );
      expect(local.extras!['source'], 'local');
      await handler.loadItems([local], 0, autoplay: false);
      final station = RadioStation.fromJson(musicRows(radio).first).item;
      await expectLater(
        handler.loadItems([station], 0, autoplay: false),
        throwsStateError,
      );
      await db.setValue('media.radioEnabled', 'true');
      await expectLater(
        handler.loadItems(
          [
            station.copyWith(
              extras: {
                ...station.extras!,
                'url': 'http://radio.example/stream',
              },
            ),
          ],
          0,
          autoplay: false,
        ),
        throwsStateError,
      );
      await handler.loadItems([station], 0, autoplay: false);
      expect(handler.queue.value, [station]);
      expect(
        handler.playbackState.value.systemActions,
        isNot(contains(MediaAction.seek)),
      );
      expect(handler.playbackState.value.controls, hasLength(1));
      await expectLater(handler.enqueue([local]), throwsStateError);
      await handler.seek(const Duration(seconds: 10));
      await handler.loadItems([local], 0, autoplay: false);
      expect(handler.isLive, isFalse);
      expect(
        handler.playbackState.value.systemActions,
        contains(MediaAction.seek),
      );
      await handler.stop();
    },
  );

  test(
    'favourite and recent stations persist ids, names and logos locally only',
    () async {
      final station = RadioStation.fromJson(musicRows(radio).first);
      final favourites = RadioFavourites(db);
      await favourites.saveStation(station);
      await favourites.saveStation(station, recent: true);
      await favourites.saveStation(station, recent: true);
      expect(await favourites.stations(), [
        {'id': station.id, 'name': station.name, 'logo': station.logo},
      ]);
      expect(await favourites.stations(recent: true), hasLength(1));
      expect(
        await db.getValue('media.radioRecent'),
        isNot(contains(station.stream)),
      );
      expect(await db.select(db.outbox).get(), isEmpty);
      expect(await db.select(db.records).get(), isEmpty);
      await favourites.saveStation(station);
      expect(await favourites.stations(), isEmpty);
    },
  );

  testWidgets(
    'radio chip works with an empty local library and renders offline state',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        MediaLibrary.channel,
        (call) async => call.method == 'mobileData' ? false : null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(MediaLibrary.channel, null),
      );
      await db.setValue('media.radioEnabled', 'true');
      await db.setValue('media.explained.music', 'true');
      http.respond = (uri) => uri.path == '/json/servers'
          ? [
              {'name': 'fixture.api.radio-browser.info'},
            ]
          : [];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            radioServiceProvider.overrideWithValue(api),
            mediaLibraryProvider.overrideWithValue(TestLibrary([])),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const MediaScreen(initialKind: MediaKind.music),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Radio'), findsOneWidget);
      expect(find.text('Audius'), findsNothing);
      await tester.tap(find.text('Radio'));
      await tester.pumpAndSettle();
      expect(find.text('No stations found'), findsOneWidget);
      expect(find.text('Live now'), findsOneWidget);
      expect(find.text('Hindi'), findsOneWidget);
      http.respond = (_) => throw const SocketException('fixture offline');
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      expect(
        find.text("You're offline or radio is unavailable."),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
  test('radio DNS discovery fallback and data saver sort use only injected transport', () async {
    await db.setValue('media.radioEnabled', 'true');
    final service = RadioService(
      db,
      http,
      discoverRadioNames: () async => ['fixture.api.radio-browser.info'],
    );
    http.respond = (uri) {
      if (uri.path == '/json/servers') {
        throw const SocketException('discovery fixture failure');
      }
      return [
        ...musicRows(radio),
        {
          'stationuuid': 'low',
          'name': 'Low bitrate',
          'url_resolved': 'https://radio.example/low',
          'lastcheckok': 1,
          'bitrate': 32,
        },
      ];
    };
    expect((await service.stations(lowBitrate: true)).first.id, 'low');
    expect(http.calls.last.host, 'fixture.api.radio-browser.info');
    expect(
      http.headers.every((h) => h['User-Agent'] == musicUserAgent),
      isTrue,
    );
    final at = DateTime.utc(2026);
    expect(service.allowProbe('one', now: at), isTrue);
    expect(
      service.allowProbe('one', now: at.add(const Duration(seconds: 29))),
      isFalse,
    );
    expect(
      service.allowProbe('one', now: at.add(const Duration(seconds: 30))),
      isTrue,
    );
  });

  testWidgets(
    'live Now Playing has LIVE, homepage and no seek or file actions',
    (tester) async {
      await db.setValue('media.radioEnabled', 'true');
      final player = FakePlayer();
      addTearDown(player.indices.close);
      final handler = MusicHandler(db, audioPlayer: player);
      await handler.loadItems(
        [
          const MediaItem(
            id: 'radio:fixture',
            title: 'Station',
            artist: 'Station',
            isLive: true,
            extras: {
              'source': 'radio',
              'url': 'https://radio.example/stream',
              'homepage': 'https://radio.example',
            },
          ),
        ],
        0,
        autoplay: false,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            musicHandlerProvider.overrideWithValue(handler),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const NowPlayingScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('LIVE'), findsOneWidget);
      expect(find.byType(Slider), findsNothing);
      expect(find.text('Station homepage'), findsOneWidget);
      expect(find.text('Delete'), findsNothing);
      expect(find.text('Share file'), findsNothing);
      await tester.runAsync(db.close);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  test('radio reconnect backoff stops at 30 seconds and publishes recoverable error', () async {
    await db.setValue('media.radioEnabled', 'true');
    final player = RadioTestPlayer();
    addTearDown(player.indices.close);
    addTearDown(player.icy.close);
    var now = DateTime.utc(2026);
    final delays = <Duration>[];
    final handler = MusicHandler(
      db,
      audioPlayer: player,
      retryNow: () => now,
      retryWait: (delay) async {
        delays.add(delay);
        now = now.add(delay);
      },
    );
    await handler.loadItems(
      [RadioStation.fromJson(musicRows(radio).first).item],
      0,
      autoplay: false,
    );
    player.icy.add(
      IcyMetadata(
        info: IcyInfo(title: 'ICY song change', url: null),
        headers: null,
      ),
    );
    expect(handler.mediaItem.value!.title, 'ICY song change');
    player.failLoad = true;
    await handler.reconnectRadio();
    expect(delays.fold<int>(0, (n, d) => n + d.inSeconds), 30);
    expect(player.retries, 4);
    expect(
      handler.playbackState.value.errorMessage,
      'Station unavailable – try another',
    );
    expect(handler.playbackState.value.playing, isFalse);
    player.failLoad = false;
    await handler.loadItems(
      [
        RadioStation.fromJson(musicRows(radio).first).item
            .copyWith(id: 'radio:replacement'),
      ],
      0,
      autoplay: false,
    );
    expect(handler.playbackState.value.errorMessage, isNull);
    await handler.stop();
  });

  test('off by default: discovery, search, stream metadata and clicks make zero requests', () async {
    for (final operation in [
      () => api.stations(),
      () => api.click('id'),
      () => api.station('id'),
    ]) {
      try {
        await operation();
      } catch (_) {}
    }
    expect(http.calls, isEmpty);
  });
  test(
    'radio discovery, randomized host fallback, India filters and click report',
    () async {
      await db.setValue('media.radioEnabled', 'true');
      var failures = 0;
      http.respond = (uri) {
        if (uri.path == '/json/servers') {
          return [
            {'name': 'a.api.radio-browser.info'},
            {'name': 'b.api.radio-browser.info'},
          ];
        }
        if (uri.path.startsWith('/json/url/')) return {'ok': true};
        if (failures++ == 0) throw const SocketException('fixture outage');
        return radio;
      };
      final stations = await api.stations(
        language: 'Hindi',
        tag: 'bollywood',
        name: 'test',
      );
      expect(stations.map((s) => s.id), ['https-ok']);
      expect(api.hiddenHttpIndia, 1);
      final calls = http.calls
          .where((u) => u.path.endsWith('/search'))
          .toList();
      expect(calls.length, 2);
      expect(calls[0].host, isNot(calls[1].host));
      expect(calls.last.queryParameters, containsPair('countrycode', 'IN'));
      expect(calls.last.queryParameters, containsPair('language', 'hindi'));
      expect(calls.last.queryParameters, containsPair('tag', 'bollywood'));
      await api.click('https-ok');
      expect(http.calls.last.path, '/json/url/https-ok');
    },
  );
  testWidgets('online settings default off and no network on render', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          radioServiceProvider.overrideWithValue(api),
        ],
        child: const MaterialApp(home: Scaffold(body: RadioSettings())),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isFalse,
    );
    expect(http.calls, isEmpty);
    await tester.runAsync(db.close);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
