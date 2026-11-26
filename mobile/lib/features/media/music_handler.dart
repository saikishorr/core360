import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/db/app_database.dart';
import 'media_library.dart';

/// One application-wide player. Only preference ids and modes enter Drift, never media metadata.
class MusicHandler extends BaseAudioHandler with SeekHandler {
  MusicHandler(this.db, {AudioPlayer? audioPlayer})
    : player = audioPlayer ?? AudioPlayer() {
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
        unawaited(player.pause());
      },
    );
    player.currentIndexStream.listen(_publishCurrent);
    player.playerStateStream.listen((state) {
      _widget();
      if (state.processingState == ProcessingState.completed) {
        unawaited(player.pause());
      }
    });
  }
  final AppDatabase db;
  final AudioPlayer player;
  bool _loading = false;
  Future<void> _widgetUpdate = Future.value();
  int _loadEpoch = 0;
  bool get loading => _loading;

  void _publishCurrent(int? index) {
    final items = queue.value;
    final item = index != null && index >= 0 && index < items.length
        ? items[index]
        : null;
    mediaItem.add(item);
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
      final items = songs
          .map(
            (s) => MediaItem(
              id: s.id,
              title: s.title,
              artist: s.artist,
              album: s.album,
              duration: Duration(milliseconds: s.duration),
              artUri: s.art.isEmpty ? null : Uri.parse(s.art),
            ),
          )
          .toList();
      queue.add(items);
      await player.setAudioSources(
        items.map((s) => AudioSource.uri(Uri.parse(s.id), tag: s)).toList(),
        initialIndex: index.clamp(0, items.length - 1),
      );
      if (epoch == _loadEpoch) {
        _publishCurrent(player.currentIndex);
        if (autoplay) unawaited(play());
      }
    } finally {
      _loading = false;
    }
  }

  void _broadcast() {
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
  Future<void> seek(Duration position) => player.seek(position);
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
    queue.add(items);
    await player.moveAudioSource(oldIndex, newIndex);
    _publishCurrent(player.currentIndex);
    _broadcast();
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
    queue.add(items);
    await player.removeAudioSourceAt(index);
    // Removing the current song may leave the numeric index unchanged.
    _publishCurrent(player.currentIndex);
    _broadcast();
  }

  @override
  Future<void> onNotificationDeleted() => stop();
  @override
  Future<void> onTaskRemoved() => stop();
  @override
  Future<void> stop() async {
    _loadEpoch++;
    await player.stop();
    await player.clearAudioSources();
    queue.add([]);
    mediaItem.add(null);
    await _widget();
    await super.stop();
  }
}

final musicHandlerProvider = Provider<MusicHandler?>((ref) => null);
