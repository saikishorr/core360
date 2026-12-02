import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/db/app_database.dart';
import 'media_library.dart';
import 'media_history.dart';
import 'live_radio.dart';

/// One application-wide player. Only preference ids and modes enter Drift, never media metadata.
class MusicHandler extends BaseAudioHandler with SeekHandler {
  MusicHandler(
    this.db, {
    AudioPlayer? audioPlayer,
    Future<void> Function(Duration)? retryWait,
    DateTime Function()? retryNow,
  }) : _retryWait = retryWait ?? Future<void>.delayed,
       _retryNow = retryNow ?? DateTime.now,
       player =
           audioPlayer ??
           AudioPlayer(
             userAgent: musicUserAgent,
             useProxyForRequestHeaders: false,
             audioLoadConfiguration: const AudioLoadConfiguration(
               androidLoadControl: AndroidLoadControl(
                 bufferForPlaybackDuration: Duration(milliseconds: 1500),
                 bufferForPlaybackAfterRebufferDuration: Duration(seconds: 5),
                 prioritizeTimeOverSizeThresholds: true,
               ),
             ),
           ) {
    history = MediaHistoryTracker(MediaHistory(db), 'music');
    radioHistory = MediaHistoryTracker(MediaHistory(db), 'radio');
    player.icyMetadataStream.listen(
      (metadata) => updateIcyTitle(metadata?.info?.title),
    );
    player.playbackEventStream.listen(
      (_) => _broadcast(),
      onError: (Object _, StackTrace _) {
        if (isLive) {
          if (!_loading) unawaited(reconnectRadio());
          return;
        }
        playbackState.add(
          playbackState.value.copyWith(
            processingState: AudioProcessingState.error,
            playing: false,
            errorCode: 1,
            errorMessage: 'This audio file is unavailable or unsupported.',
          ),
        );
        history.sample(mediaItem.value?.id, player.position, false);
        _historyTimer?.cancel();
        unawaited(player.pause());
      },
    );
    player.currentIndexStream.listen(_publishCurrent);
    player.playerStateStream.listen((state) {
      _stallTimer?.cancel();
      if (isLive &&
          state.playing &&
          state.processingState == ProcessingState.buffering) {
        _stallTimer = Timer(
          // Let the player's five-second rebuffer fill before discarding it.
          const Duration(seconds: 15),
          () => unawaited(reconnectRadio()),
        );
      }
      _historySample();
      _historyTimer?.cancel();
      if (state.playing && state.processingState == ProcessingState.ready) {
        _historyTimer = Timer.periodic(
          const Duration(seconds: 1),
          (_) => _historySample(),
        );
      }
      _widget();
      if (state.processingState == ProcessingState.completed) {
        unawaited(player.pause());
      }
    });
  }
  late final MediaHistoryTracker history;
  late final MediaHistoryTracker radioHistory;
  Timer? _stallTimer;
  bool _retrying = false;
  bool get reconnecting => _retrying;
  final Future<void> Function(Duration) _retryWait;
  final DateTime Function() _retryNow;
  int _retryEpoch = 0;
  bool get isLive => mediaItem.value?.extras?['source'] == 'radio';
  static const reconnectDelays = [1, 2, 4, 8, 15];
  void updateIcyTitle(String? title) {
    final item = mediaItem.value;
    if (!isLive ||
        item == null ||
        title == null ||
        title.trim().isEmpty ||
        item.title == title.trim()) {
      return;
    }
    mediaItem.add(item.copyWith(title: title.trim()));
    unawaited(_widget());
  }

  Future<void> reconnectRadio() async {
    if (_retrying || _loading || !isLive) return;
    _retrying = true;
    final epoch = _retryEpoch;
    final item = mediaItem.value!;
    final deadline = _retryNow().add(const Duration(seconds: 30));
    try {
      await player.pause();
      if (epoch != _retryEpoch) return;
      playbackState.add(
        playbackState.value.copyWith(
          processingState: AudioProcessingState.buffering,
          playing: false,
        ),
      );
      for (final seconds in reconnectDelays) {
        var remaining = deadline.difference(_retryNow());
        if (remaining <= Duration.zero) break;
        await _retryWait(
          Duration(seconds: seconds) < remaining
              ? Duration(seconds: seconds)
              : remaining,
        );
        if (epoch != _retryEpoch ||
            !isLive ||
            await db.getValue('media.radioEnabled') != 'true') {
          return;
        }
        remaining = deadline.difference(_retryNow());
        if (remaining <= Duration.zero) break;
        try {
          await player
              .setAudioSources([_source(item)], initialIndex: 0)
              .timeout(
                remaining < const Duration(seconds: 8)
                    ? remaining
                    : const Duration(seconds: 8),
              );
          if (epoch != _retryEpoch) return;
          unawaited(play());
          return;
        } catch (_) {
          /* Retry within the same deadline. */
        }
      }
      if (epoch == _retryEpoch) {
        await player.stop();
        playbackState.add(
          playbackState.value.copyWith(
            processingState: AudioProcessingState.error,
            playing: false,
            errorCode: 1,
            errorMessage: 'Station unavailable – try another',
          ),
        );
      }
    } catch (_) {
      if (epoch == _retryEpoch) {
        playbackState.add(
          playbackState.value.copyWith(
            processingState: AudioProcessingState.error,
            playing: false,
            errorCode: 1,
            errorMessage: 'Station unavailable – try another',
          ),
        );
      }
    } finally {
      if (epoch == _retryEpoch) {
        _retrying = false;
        playbackState.add(playbackState.value.copyWith());
      }
    }
  }

  Timer? _historyTimer;
  void _historySample() {
    final source = mediaItem.value?.extras?['source'];
    final tracker = source == 'radio' ? radioHistory : history;
    for (final other in [history, radioHistory]) {
      if (other != tracker) other.sample(null, Duration.zero, false);
    }
    tracker.sample(
      mediaItem.value?.id,
      player.position,
      !_loading &&
          player.playing &&
          player.processingState == ProcessingState.ready,
    );
  }

  final AppDatabase db;
  final AudioPlayer player;
  bool _loading = false;
  bool _autoplayRequested = false;
  final _order = _QueueShuffleOrder();
  Future<void> _widgetUpdate = Future.value();
  int _loadEpoch = 0;
  int _loadRequest = 0;
  bool get loading => _loading;

  void _publishCurrent(int? index) {
    if (_loading) return;
    final items = queue.value;
    final item = index != null && index >= 0 && index < items.length
        ? items[index]
        : null;
    mediaItem.add(item);
    _historySample();
    if (item != null) {
      unawaited(db.setValue('media.lastSong', item.id));
    }
    unawaited(_widget());
  }

  Future<void> restore() async {
    await _clearSessionArtwork();
    await (await AudioSession.instance).configure(
      const AudioSessionConfiguration.music(),
    );
    await setShuffleMode(
      await db.getValue('media.shuffle') == 'true'
          ? AudioServiceShuffleMode.all
          : AudioServiceShuffleMode.none,
    );
    final repeat =
        AudioServiceRepeatMode.values.asNameMap()[await db.getValue(
          'media.repeat',
        )] ??
        AudioServiceRepeatMode.none;
    await setRepeatMode(repeat);
  }

  Future<void> load(
    List<DeviceMedia> songs,
    int index, {
    bool autoplay = true,
  }) async {
    await loadItems(songs.map(itemFor).toList(), index, autoplay: autoplay);
  }

  AudioSource _source(MediaItem item) => AudioSource.uri(
    Uri.parse(item.extras?['url'] as String? ?? item.id),
    tag: item,
    headers: item.extras?['source'] == 'local'
        ? null
        : {'User-Agent': musicUserAgent},
  );

  Future<void> _checkOnline(List<MediaItem> items) async {
    for (final item in items) {
      if (item.extras?['source'] == 'radio') {
        if (await db.getValue('media.radioEnabled') != 'true') {
          throw StateError('Live radio is off');
        }
        if (!isHttps(item.extras?['url'] as String?)) {
          throw StateError('HTTPS required');
        }
      }
    }
  }

  Future<void> loadItems(
    List<MediaItem> items,
    int index, {
    bool autoplay = true,
  }) async {
    if (items.isEmpty || (_loading && items.first.isLive != true)) return;
    final request = ++_loadRequest;
    final intent = _retryEpoch;
    await _checkOnline(items);
    if (request != _loadRequest) return;
    if (items.any((s) => s.isLive == true) && items.length != 1) {
      throw StateError('Radio replaces the queue');
    }
    final epoch = ++_loadEpoch;
    _autoplayRequested = autoplay && intent == _retryEpoch;
    _retryEpoch++;
    _retrying = false;
    _stallTimer?.cancel();
    _loading = true;
    try {
      queue.add(items);
      if (items.first.isLive == true) {
        mediaItem.add(items.first);
        playbackState.add(
          playbackState.value.copyWith(
            processingState: AudioProcessingState.loading,
            playing: false,
            errorCode: null,
            errorMessage: null,
            controls: const [MediaControl.pause],
            androidCompactActionIndices: const [0],
            systemActions: const {},
          ),
        );
      }
      final loading = player.setAudioSources(
        items.map(_source).toList(),
        initialIndex: index.clamp(0, items.length - 1),
        shuffleOrder: _order,
      );
      await (items.first.isLive == true
          ? loading.timeout(const Duration(seconds: 12))
          : loading);
      if (epoch == _loadEpoch) {
        _loading = false;
        _publishCurrent(player.currentIndex);
        _broadcast();
        if (_autoplayRequested) unawaited(play());
      }
    } catch (_) {
      if (epoch != _loadEpoch) return;
      if (items.length == 1 &&
          items.first.isLive == true &&
          epoch == _loadEpoch) {
        mediaItem.add(items.first);
        _loading = false;
        if (_autoplayRequested) unawaited(reconnectRadio());
      } else {
        rethrow;
      }
    } finally {
      if (epoch == _loadEpoch) _loading = false;
    }
  }

  static MediaItem itemFor(DeviceMedia s) => MediaItem(
    id: s.id,
    title: s.title,
    artist: s.artist,
    album: s.album,
    duration: Duration(milliseconds: s.duration),
    artUri: s.art.isEmpty ? null : Uri.parse(s.art),
    extras: const {'source': 'local'},
  );

  @override
  Future<void> addQueueItems(List<MediaItem> mediaItems) async {
    await enqueue(mediaItems);
  }

  @override
  Future<void> addQueueItem(MediaItem mediaItem) => addQueueItems([mediaItem]);
  @override
  Future<void> insertQueueItem(int index, MediaItem mediaItem) async {
    await enqueue([mediaItem], index: index);
  }

  /// Returns the number added. The UI reports duplicates using the requested count.
  Future<int> enqueue(
    List<MediaItem> requested, {
    int? index,
    bool next = false,
  }) async {
    if (_loading) throw StateError('Queue is loading');
    await _checkOnline(requested);
    if (isLive || requested.any((s) => s.isLive == true)) {
      throw StateError('Radio replaces the queue');
    }
    final ids = queue.value.map((m) => m.id).toSet();
    final added = requested.where((m) => ids.add(m.id)).toList();
    if (added.isEmpty) return 0;
    _loading = true;
    final epoch = _loadEpoch;
    try {
      final before = queue.value;
      final at =
          (next ? (player.currentIndex ?? -1) + 1 : index ?? before.length)
              .clamp(0, before.length);
      final sources = added.map(_source).toList();
      if (before.isEmpty) {
        await player.setAudioSources(
          sources,
          initialIndex: 0,
          shuffleOrder: _order,
        );
      } else if (next || index != null) {
        // Keep physical queue indices stable while placing these tracks next in shuffle order.
        _order.nextAfter = next ? player.currentIndex : null;
        await player.insertAudioSources(at, sources);
      } else {
        await player.addAudioSources(sources);
      }
      if (epoch != _loadEpoch) return 0;
      final updated = [...before]..insertAll(at, added);
      queue.add(updated);
      return added.length;
    } finally {
      _order.nextAfter = null;
      _loading = false;
      _publishCurrent(player.currentIndex);
      _broadcast();
    }
  }

  void _broadcast() {
    if (_loading) return;
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          if (!isLive) MediaControl.skipToPrevious,
          player.playing ? MediaControl.pause : MediaControl.play,
          if (!isLive) MediaControl.skipToNext,
        ],
        androidCompactActionIndices: isLive ? const [0] : const [0, 1, 2],
        // A successful replacement/reconnection clears the previous station error.
        errorCode: player.processingState == ProcessingState.ready
            ? null
            : playbackState.value.errorCode,
        errorMessage: player.processingState == ProcessingState.ready
            ? null
            : playbackState.value.errorMessage,
        systemActions: isLive ? const {} : const {MediaAction.seek},
        processingState: switch (player.processingState) {
          ProcessingState.idle => AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        },
        playing: player.playing,
        updatePosition: player.position,
        bufferedPosition: player.bufferedPosition,
        queueIndex: player.currentIndex,
        shuffleMode: player.shuffleModeEnabled
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
        repeatMode: switch (player.loopMode) {
          LoopMode.off => AudioServiceRepeatMode.none,
          LoopMode.one => AudioServiceRepeatMode.one,
          LoopMode.all => AudioServiceRepeatMode.all,
        },
      ),
    );
  }

  Future<void> _widget() =>
      _widgetUpdate = _widgetUpdate.then((_) => _writeWidget());

  Future<void> _writeWidget() async {
    try {
      final item = mediaItem.value;
      await HomeWidget.saveWidgetData<String>(
        'media_line',
        player.playing && item != null ? 'Media: ${item.title}' : '',
      );
      await HomeWidget.saveWidgetData<String>('media_title', item?.title ?? '');
      await HomeWidget.saveWidgetData<String>(
        'media_artist',
        item?.artist ?? '',
      );
      await HomeWidget.saveWidgetData<String>(
        'media_art',
        item?.artUri?.toString() ?? '',
      );
      await HomeWidget.saveWidgetData<bool>('media_playing', player.playing);
      await HomeWidget.saveWidgetData<bool>('media_radio', isLive);
      for (final provider in ['Today', 'NowPlaying', 'Radio']) {
        await HomeWidget.updateWidget(
          qualifiedAndroidName: 'com.core360.core360.${provider}WidgetProvider',
        );
      }
    } catch (_) {
      /* Widgets are optional on other platforms. */
    }
  }

  @override
  Future<void> play() async {
    final epoch = _loadEpoch, retryEpoch = _retryEpoch;
    _autoplayRequested = true;
    try {
      await _checkOnline(queue.value);
      if (epoch != _loadEpoch || retryEpoch != _retryEpoch) return;
      if (player.processingState == ProcessingState.completed) {
        await player.seek(Duration.zero, index: 0);
      }
      await player.play();
    } catch (_) {
      if (epoch != _loadEpoch || retryEpoch != _retryEpoch) return;
      if (isLive) {
        unawaited(reconnectRadio());
        return;
      }
      playbackState.add(
        playbackState.value.copyWith(
          processingState: AudioProcessingState.error,
          playing: false,
          errorCode: 1,
          errorMessage: 'Unable to play this file. Refresh the library.',
        ),
      );
    }
  }

  @override
  Future<void> pause() {
    _retryEpoch++;
    _retrying = false;
    _autoplayRequested = false;
    _stallTimer?.cancel();
    return player.pause().then((_) => _broadcast());
  }

  @override
  Future<void> seek(Duration position) {
    if (isLive) return Future.value();
    history.delta.reset();
    return player.seek(position);
  }

  @override
  Future<void> skipToQueueItem(int index) =>
      isLive ? Future.value() : player.seek(Duration.zero, index: index);
  @override
  Future<void> skipToNext() async {
    if (player.hasNext) await player.seekToNext();
  }

  @override
  Future<void> skipToPrevious() async {
    if (isLive) return;
    if (player.position > const Duration(seconds: 3)) {
      await player.seek(Duration.zero);
    } else if (player.hasPrevious) {
      await player.seekToPrevious();
    }
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    await player.setShuffleModeEnabled(
      shuffleMode != AudioServiceShuffleMode.none,
    );
    await db.setValue('media.shuffle', '${player.shuffleModeEnabled}');
    _broadcast();
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    await player.setLoopMode(switch (repeatMode) {
      AudioServiceRepeatMode.one => LoopMode.one,
      AudioServiceRepeatMode.all ||
      AudioServiceRepeatMode.group => LoopMode.all,
      _ => LoopMode.off,
    });
    await db.setValue('media.repeat', repeatMode.name);
    _broadcast();
  }

  Future<void> move(int oldIndex, int newIndex) async {
    if (_loading) return;
    final items = [...queue.value];
    items.insert(newIndex, items.removeAt(oldIndex));
    _loading = true;
    try {
      await player.moveAudioSource(oldIndex, newIndex);
      queue.add(items);
    } finally {
      _loading = false;
      _publishCurrent(player.currentIndex);
      _broadcast();
    }
  }

  @override
  Future<void> removeQueueItem(MediaItem mediaItem) async {
    if (_loading) return;
    final items = [...queue.value];
    final index = items.indexWhere((s) => s.id == mediaItem.id);
    if (index < 0) return;
    if (items.length == 1) {
      await stop();
      return;
    }
    items.removeAt(index);
    _loading = true;
    try {
      await player.removeAudioSourceAt(index);
      queue.add(items);
    } finally {
      _loading = false;
      _publishCurrent(player.currentIndex);
      _broadcast();
    }
  }

  @override
  Future<void> onNotificationDeleted() => stop();
  @override
  Future<void> onTaskRemoved() => stop();
  Future<void> _clearSessionArtwork() async {
    try {
      await AudioService.cacheManager.emptyCache();
    } catch (_) {
      /* AudioService is absent in unit tests and on other platforms. */
    }
  }

  @override
  Future<void> stop() async {
    _retryEpoch++;
    _retrying = false;
    _autoplayRequested = false;
    _loading = false;
    _stallTimer?.cancel();
    _loadEpoch++;
    _loadRequest++;
    _historyTimer?.cancel();
    history.sample(mediaItem.value?.id, player.position, false);
    await history.flush();
    radioHistory.sample(null, Duration.zero, false);
    await radioHistory.flush();
    await player.stop();
    await player.clearAudioSources();
    await _clearSessionArtwork();
    queue.add([]);
    mediaItem.add(null);
    await _widget();
    await super.stop();
  }
}

/// just_audio owns this order and publishes it with each playlist mutation.
class _QueueShuffleOrder extends DefaultShuffleOrder {
  int? nextAfter;
  @override
  void insert(int index, int count) {
    final after = nextAfter;
    if (after == null) {
      super.insert(index, count);
      return;
    }
    final previous = [...indices];
    indices.clear();
    indices.addAll(previous.map((i) => i >= index ? i + count : i));
    final active = after >= index ? after + count : after;
    final at = indices.indexOf(active) + 1;
    indices.insertAll(at, List.generate(count, (i) => index + i));
    nextAfter = null;
  }
}

final musicHandlerProvider = Provider<MusicHandler?>((ref) => null);
