import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/db/app_database.dart';
import 'media_library.dart';
import 'media_history.dart';

/// One application-wide player. Only preference ids and modes enter Drift, never media metadata.
class MusicHandler extends BaseAudioHandler with SeekHandler {
  MusicHandler(this.db, {AudioPlayer? audioPlayer})
    : player = audioPlayer ?? AudioPlayer() {
    history = MediaHistoryTracker(MediaHistory(db), 'music');
    player.playbackEventStream.listen(
      (_) => _broadcast(),
      onError: (Object _, StackTrace _) {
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
  Timer? _historyTimer;
  void _historySample() => history.sample(
    mediaItem.value?.id,
    player.position,
    !_loading &&
        player.playing &&
        player.processingState == ProcessingState.ready,
  );
  final AppDatabase db;
  final AudioPlayer player;
  bool _loading = false;
  final _order = _QueueShuffleOrder();
  Future<void> _widgetUpdate = Future.value();
  int _loadEpoch = 0;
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
    if (_loading || songs.isEmpty) return;
    _loading = true;
    final epoch = ++_loadEpoch;
    try {
      final items = songs.map(itemFor).toList();
      queue.add(items);
      await player.setAudioSources(
        items.map((s) => AudioSource.uri(Uri.parse(s.id), tag: s)).toList(),
        initialIndex: index.clamp(0, items.length - 1),
        shuffleOrder: _order,
      );
      _loading = false;
      if (epoch == _loadEpoch) {
        _publishCurrent(player.currentIndex);
        _broadcast();
        if (autoplay) unawaited(play());
      }
    } finally {
      _loading = false;
    }
  }

  static MediaItem itemFor(DeviceMedia s) => MediaItem(
    id: s.id,
    title: s.title,
    artist: s.artist,
    album: s.album,
    duration: Duration(milliseconds: s.duration),
    artUri: s.art.isEmpty ? null : Uri.parse(s.art),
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
      final sources = added
          .map((m) => AudioSource.uri(Uri.parse(m.id), tag: m))
          .toList();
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
          MediaControl.skipToPrevious,
          player.playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        androidCompactActionIndices: const [0, 1, 2],
        systemActions: const {MediaAction.seek},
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
      for (final provider in ['Today', 'NowPlaying']) {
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
    try {
      if (player.processingState == ProcessingState.completed) {
        await player.seek(Duration.zero, index: 0);
      }
      await player.play();
    } catch (_) {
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
  Future<void> pause() => player.pause();
  @override
  Future<void> seek(Duration position) {
    history.delta.reset();
    return player.seek(position);
  }

  @override
  Future<void> skipToQueueItem(int index) =>
      player.seek(Duration.zero, index: index);
  @override
  Future<void> skipToNext() async {
    if (player.hasNext) await player.seekToNext();
  }

  @override
  Future<void> skipToPrevious() async {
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
  @override
  Future<void> stop() async {
    _loadEpoch++;
    _historyTimer?.cancel();
    history.sample(mediaItem.value?.id, player.position, false);
    await history.flush();
    await player.stop();
    await player.clearAudioSources();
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
