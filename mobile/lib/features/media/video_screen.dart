import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../core/providers.dart';
import '../../core/widgets/widgets.dart';
import 'media_library.dart';
import 'media_history.dart';
import 'music_handler.dart';

int resumeVideoPosition(int savedMs, int durationMs) =>
    durationMs <= 0 || savedMs < 0 || savedMs >= durationMs - 2000
    ? 0
    : savedMs;

class VideoScreen extends ConsumerStatefulWidget {
  const VideoScreen({super.key, required this.item});
  final DeviceMedia item;
  @override
  ConsumerState<VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends ConsumerState<VideoScreen>
    with WidgetsBindingObserver {
  late final _player = VideoPlayerController.contentUri(
    Uri.parse(widget.item.id),
  );
  late final MediaHistoryTracker _history;
  bool _ready = false, _locked = false, _closing = false;
  String? _error, _gesture;
  Timer? _saveTimer, _gestureTimer;
  double _brightness = .5, _volume = .5;
  bool? _screenOn;
  bool _foreground = true;
  String get _key => 'media.video.${widget.item.id}';

  @override
  void initState() {
    super.initState();
    _history = MediaHistoryTracker(
      MediaHistory(ref.read(databaseProvider)),
      'video',
    );
    WidgetsBinding.instance.addObserver(this);
    _player.addListener(_changed);
    _init();
  }

  Future<void> _init() async {
    try {
      await ref.read(musicHandlerProvider)?.pause();
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      if (!mounted || _closing) {
        await _restoreScreen();
        return;
      }
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      final levels = await MediaLibrary.channel.invokeMapMethod<String, num>(
        'levels',
      );
      _brightness = levels?['brightness']?.toDouble() ?? .5;
      _volume = levels?['volume']?.toDouble() ?? .5;
      await _player.initialize();
      if (!mounted || _closing) return;
      final raw = await ref.read(databaseProvider).getValue(_key);
      final position = resumeVideoPosition(
        int.tryParse(raw ?? '') ?? 0,
        _player.value.duration.inMilliseconds,
      );
      await _player.seekTo(Duration(milliseconds: position));
      if (!mounted || _closing) return;
      setState(() => _ready = true);
      if (_foreground) await _player.play();
      _saveTimer = Timer.periodic(
        const Duration(seconds: 5),
        (_) => unawaited(_save()),
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Unable to play this video. It may be unavailable or use an unsupported format.',
        );
      }
    }
  }

  void _changed() {
    _history.sample(
      widget.item.id,
      _player.value.position,
      _foreground &&
          _player.value.isPlaying &&
          !_player.value.isBuffering &&
          !_player.value.hasError &&
          _ready,
    );
    if (!mounted || _closing) return;
    if (!_foreground && _player.value.isPlaying) {
      unawaited(_player.pause());
    }
    if (_player.value.hasError && _error == null) {
      setState(
        () => _error =
            'Video playback failed. Return to the library and refresh.',
      );
    }
    if (_screenOn == _player.value.isPlaying) return;
    _screenOn = _player.value.isPlaying;
    unawaited(
      MediaLibrary.channel
          .invokeMethod<void>('screen', {'on': _player.value.isPlaying})
          .catchError((Object _) {}),
    );
  }

  Future<void> _save() async {
    if (!_ready) return;
    await ref
        .read(databaseProvider)
        .setValue(_key, '${_player.value.position.inMilliseconds}');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(_player.pause());
      unawaited(_save());
    }
  }

  Future<void> _restoreScreen() async {
    await MediaLibrary.channel.invokeMethod<void>('reset');
    await SystemChrome.setPreferredOrientations([]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  Future<void> _exit() async {
    if (_closing) return;
    _closing = true;
    try {
      await _player.pause();
      await _save();
    } finally {
      await _restoreScreen();
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    unawaited(_history.dispose());
    _saveTimer?.cancel();
    _gestureTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _player.removeListener(_changed);
    unawaited(_player.dispose());
    unawaited(_restoreScreen());
    super.dispose();
  }

  Future<void> _skip(int seconds) async {
    _history.delta.reset();
    final target = (_player.value.position.inMilliseconds + seconds * 1000)
        .clamp(0, _player.value.duration.inMilliseconds);
    await _player.seekTo(Duration(milliseconds: target));
  }

  void _swipe(DragUpdateDetails d, double width, double height) {
    if (_locked) return;
    final change = -d.delta.dy / height;
    if (d.localPosition.dx < width / 2) {
      _brightness = (_brightness + change).clamp(.01, 1);
      unawaited(
        MediaLibrary.channel.invokeMethod<void>('adjust', {
          'brightness': _brightness,
        }),
      );
      setState(() => _gesture = 'Brightness ${(_brightness * 100).round()}%');
    } else {
      _volume = (_volume + change).clamp(0, 1);
      unawaited(
        MediaLibrary.channel.invokeMethod<void>('adjust', {'volume': _volume}),
      );
      setState(() => _gesture = 'Volume ${(_volume * 100).round()}%');
    }
    _gestureTimer?.cancel();
    _gestureTimer = Timer(const Duration(seconds: 1), () {
      if (mounted) setState(() => _gesture = null);
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _exit();
    },
    child: Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: _error != null
            ? Column(
                children: [
                  TextButton(
                    onPressed: _exit,
                    child: const Text('Back to videos'),
                  ),
                  Expanded(child: ErrorState(error: _error!)),
                ],
              )
            : !_ready
            ? const Center(child: CircularProgressIndicator())
            : LayoutBuilder(
                builder: (_, constraints) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragUpdate: (d) =>
                      _swipe(d, constraints.maxWidth, constraints.maxHeight),
                  child: Stack(
                    children: [
                      Center(
                        child: AspectRatio(
                          aspectRatio: _player.value.aspectRatio,
                          child: VideoPlayer(_player),
                        ),
                      ),
                      if (!_locked)
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 48,
                          child: ColoredBox(
                            color: Colors.black54,
                            child: Row(
                              children: [
                                IconButton(
                                  tooltip: 'Exit video',
                                  color: Colors.white,
                                  onPressed: _exit,
                                  icon: const Icon(Icons.arrow_back),
                                ),
                                Expanded(
                                  child: Text(
                                    widget.item.name,
                                    style: const TextStyle(color: Colors.white),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      Positioned(
                        top: 0,
                        right: 0,
                        child: IconButton(
                          tooltip: _locked
                              ? 'Unlock controls'
                              : 'Lock controls',
                          color: Colors.white,
                          onPressed: () => setState(() => _locked = !_locked),
                          icon: Icon(_locked ? Icons.lock : Icons.lock_open),
                        ),
                      ),
                      if (_gesture != null && !_locked)
                        Center(
                          child: ColoredBox(
                            color: Colors.black87,
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                _gesture!,
                                style: const TextStyle(color: Colors.white),
                              ),
                            ),
                          ),
                        ),
                      if (!_locked)
                        Positioned(
                          bottom: 0,
                          left: 0,
                          right: 0,
                          child: ColoredBox(
                            color: Colors.black87,
                            child: ValueListenableBuilder<VideoPlayerValue>(
                              valueListenable: _player,
                              builder: (_, v, _) => Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Slider(
                                    value: v.position.inMilliseconds
                                        .toDouble()
                                        .clamp(
                                          0,
                                          v.duration.inMilliseconds.toDouble(),
                                        ),
                                    max: v.duration.inMilliseconds > 0
                                        ? v.duration.inMilliseconds.toDouble()
                                        : 1,
                                    onChanged: (n) {
                                      _history.delta.reset();
                                      unawaited(
                                        _player.seekTo(
                                          Duration(milliseconds: n.round()),
                                        ),
                                      );
                                    },
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        '${mediaTime(v.position)} / ${mediaTime(v.duration)}',
                                        style: const TextStyle(
                                          color: Colors.white,
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Back 10 seconds',
                                        color: Colors.white,
                                        onPressed: () => _skip(-10),
                                        icon: const Icon(Icons.replay_10),
                                      ),
                                      IconButton(
                                        tooltip: v.isPlaying ? 'Pause' : 'Play',
                                        color: Colors.white,
                                        onPressed: () async {
                                          if (v.isPlaying) {
                                            await _player.pause();
                                          } else {
                                            if (v.position >= v.duration) {
                                              await _player.seekTo(
                                                Duration.zero,
                                              );
                                            }
                                            await _player.play();
                                          }
                                        },
                                        icon: Icon(
                                          v.isPlaying
                                              ? Icons.pause
                                              : Icons.play_arrow,
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Forward 10 seconds',
                                        color: Colors.white,
                                        onPressed: () => _skip(10),
                                        icon: const Icon(Icons.forward_10),
                                      ),
                                      const Text(
                                        'Swipe: left brightness · right volume',
                                        style: TextStyle(color: Colors.white70),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
      ),
    ),
  );
}
