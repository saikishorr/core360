import 'dart:async';
import 'dart:convert';

import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/providers.dart';
import 'package:core360/features/media/live_radio.dart';
import 'package:core360/features/media/live_radio_screen.dart';
import 'package:core360/features/media/media_library.dart';
import 'package:core360/features/media/music_handler.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import 'live_radio_test.dart' show RecordedTransport;
import 'media_test.dart' show FakePlayer;

Map<String, dynamic> row(String id) => {
  'stationuuid': id,
  'name': 'Station $id',
  'lastcheckok': 1,
  'url_resolved': 'https://radio.example/$id',
  'countrycode': 'IN',
};

class DelayedPlayer extends FakePlayer {
  final entered = Completer<void>();
  final release = Completer<void>();
  int loads = 0, plays = 0;
  @override
  Future<Duration?> setAudioSources(
    List<AudioSource> audioSources, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
    ShuffleOrder? shuffleOrder,
  }) async {
    final result = await super.setAudioSources(
      audioSources,
      initialIndex: initialIndex,
      shuffleOrder: shuffleOrder,
    );
    if (++loads == 1) {
      entered.complete();
      await release.future;
    }
    return result;
  }

  @override
  Future<void> play() async {
    plays++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late RecordedTransport transport;
  late RadioService api;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.setValue('media.radioEnabled', 'true');
    transport = RecordedTransport();
    api = RadioService(db, transport);
  });
  tearDown(() async {
    api.close();
    await db.close();
  });

  testWidgets(
    'collections persist favourite membership and station sharing sends a link',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      const share = MethodChannel('dev.fluttercommunity.plus/share');
      MethodCall? shared;
      messenger.setMockMethodCallHandler(
        MediaLibrary.channel,
        (_) async => false,
      );
      messenger.setMockMethodCallHandler(share, (call) async {
        shared = call;
        return 'success';
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(MediaLibrary.channel, null);
        messenger.setMockMethodCallHandler(share, null);
      });
      transport.respond = (uri) => uri.path == '/json/servers'
          ? [
              {'name': 'fixture.api.radio-browser.info'},
            ]
          : [row('one')];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            radioServiceProvider.overrideWithValue(api),
          ],
          child: const MaterialApp(home: Scaffold(body: RadioScreen())),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Station one'));
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to collection'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'New collection'),
        'Work',
      );
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      expect(jsonDecode((await db.getValue('media.radioCollections'))!), {
        'Work': ['one'],
      });
      expect((await RadioFavourites(db).stations()).single['id'], 'one');
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share station'));
      await tester.pumpAndSettle();
      expect(shared?.method, 'share');
      expect(
        (shared?.arguments as Map)['text'],
        'Station one\nhttps://radio.example/one',
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  test(
    'pagination uses raw page size even when insecure rows are hidden',
    () async {
      transport.respond = (uri) => uri.path == '/json/servers'
          ? [
              {'name': 'fixture.api.radio-browser.info'},
            ]
          : uri.queryParameters['offset'] == '0'
          ? List.generate(
              50,
              (i) => {...row('$i'), 'url_resolved': 'http://radio.example/$i'},
            )
          : [row('next')];
      final first = await api.stationPage();
      expect(first.stations, isEmpty);
      expect(first.hasMore, isTrue);
      final second = await api.stationPage(offset: 50);
      expect(second.stations.single.id, 'next');
      expect(second.hasMore, isFalse);
      expect(transport.calls.last.queryParameters['limit'], '50');
      expect(transport.calls.last.queryParameters['offset'], '50');
    },
  );

  test('cached favourites survive service recreation without network and honor consent', () async {
    await api.rememberStations([RadioStation.fromJson(row('saved'))]);
    final reopened = RadioService(db, transport);
    final stations = await reopened.savedStations([
      {'id': 'saved'},
    ]);
    expect(stations.single.id, 'saved');
    expect(transport.calls, isEmpty);
    await db.setValue('media.radioEnabled', 'false');
    await expectLater(
      reopened.station('saved'),
      throwsA(isA<RadioException>()),
    );
    expect(transport.calls, isEmpty);
    expect(await db.select(db.outbox).get(), isEmpty);
    reopened.close();
  });

  test('directory cache is bounded and expired URLs are refreshed', () async {
    await api.rememberStations(
      List.generate(220, (i) => RadioStation.fromJson(row('$i'))),
    );
    expect(
      musicRows(jsonDecode((await db.getValue('media.radioStationCache'))!)),
      hasLength(200),
    );
    await db.setValue('media.radioCacheTime', '2020-01-01T00:00:00Z');
    transport.respond = (uri) => uri.path == '/json/servers'
        ? [
            {'name': 'fixture.api.radio-browser.info'},
          ]
        : [
            {...row('219'), 'name': 'Updated'},
          ];
    final reopened = RadioService(db, transport);
    expect((await reopened.station('219'))!.name, 'Updated');
    expect(transport.calls.last.path, endsWith('/219'));
    reopened.close();
  });

  test(
    'a newer station wins while the previous load is still pending',
    () async {
      final player = DelayedPlayer();
      final handler = MusicHandler(db, audioPlayer: player);
      final old = handler.loadItems([
        RadioStation.fromJson(row('old')).item,
      ], 0);
      await player.entered.future;
      expect(handler.loading, isTrue);
      await handler.loadItems(
        [RadioStation.fromJson(row('new')).item],
        0,
        autoplay: false,
      );
      player.release.complete();
      await old;
      expect(handler.mediaItem.value!.id, 'radio:new');
      expect(handler.queue.value.single.id, 'radio:new');
      expect(handler.loading, isFalse);
      expect(player.plays, 0);
      await handler.stop();
      await player.indices.close();
    },
  );

  test('an invalid replacement does not strand a valid pending load', () async {
    final player = DelayedPlayer();
    final handler = MusicHandler(db, audioPlayer: player);
    final original = RadioStation.fromJson(row('original')).item;
    final pending = handler.loadItems([original], 0, autoplay: false);
    await player.entered.future;
    await expectLater(
      handler.loadItems([
        original.copyWith(
          extras: {...original.extras!, 'url': 'http://radio.example/invalid'},
        ),
      ], 0),
      throwsStateError,
    );
    player.release.complete();
    await pending;
    expect(handler.loading, isFalse);
    expect(handler.mediaItem.value!.id, original.id);
    await handler.stop();
    await player.indices.close();
  });

  test('pause during startup prevents delayed autoplay', () async {
    final player = DelayedPlayer();
    final handler = MusicHandler(db, audioPlayer: player);
    final pending = handler.loadItems([
      RadioStation.fromJson(row('one')).item,
    ], 0);
    await player.entered.future;
    await handler.pause();
    player.release.complete();
    await pending;
    expect(player.plays, 0);
    expect(handler.mediaItem.value!.id, 'radio:one');
    await handler.stop();
    await player.indices.close();
  });

  test('pause cancels a reconnect before another stream load', () async {
    final wait = Completer<void>(), entered = Completer<void>();
    final player = FakePlayer();
    final handler = MusicHandler(
      db,
      audioPlayer: player,
      retryWait: (_) {
        entered.complete();
        return wait.future;
      },
    );
    await handler.loadItems(
      [RadioStation.fromJson(row('one')).item],
      0,
      autoplay: false,
    );
    final pending = handler.reconnectRadio();
    await entered.future;
    await handler.pause();
    wait.complete();
    await pending;
    expect(handler.reconnecting, isFalse);
    expect(handler.playbackState.value.playing, isFalse);
    await handler.stop();
    await player.indices.close();
  });

  testWidgets(
    'saved filters and selection restore; cached rows remain visible offline',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        MediaLibrary.channel,
        (_) async => false,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(MediaLibrary.channel, null),
      );
      await db.setValue(
        'media.radioBrowse',
        jsonEncode({
          'country': 'IN',
          'language': 'Telugu',
          'tag': 'news',
          'section': 'Live radio',
          'pinned': ['Telugu'],
        }),
      );
      await db.setValue('media.lastRadio', 'cached');
      await db.setValue(
        'media.radioBrowseCache',
        jsonEncode({
          'query': jsonEncode(['IN', 'Telugu', 'news', '', false]),
          'stations': [row('cached')],
        }),
      );
      final offlineApi = RadioService(
        db,
        transport,
        discoverRadioNames: () async => [],
      );
      transport.respond = (_) => throw const RadioException('offline');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            radioServiceProvider.overrideWithValue(offlineApi),
          ],
          child: const MaterialApp(home: Scaffold(body: RadioScreen())),
        ),
      );
      await tester.pumpAndSettle();
      final selectedLanguage = tester.widget<InputChip>(
        find.widgetWithText(InputChip, 'Telugu'),
      );
      expect(selectedLanguage.selected, isTrue);
      expect(
        find.text("You're offline or radio is unavailable."),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('Station cached'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        tester
            .widget<ListTile>(
              find.ancestor(
                of: find.text('Station cached'),
                matching: find.byType(ListTile),
              ),
            )
            .selected,
        isTrue,
      );
      expect(
        transport.calls.every((uri) => !uri.host.contains('radio.example')),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      offlineApi.close();
    },
  );
}
