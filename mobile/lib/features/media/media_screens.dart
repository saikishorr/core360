import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import 'media_library.dart';
import 'music_handler.dart';
import 'video_screen.dart';

final mediaRoutes = <RouteBase>[
  GoRoute(
    path: '/life/media',
    builder: (_, s) => MediaScreen(
      initialKind:
          MediaKind.values.asNameMap()[s.uri.queryParameters['kind']] ??
          MediaKind.photos,
    ),
  ),
  GoRoute(
    path: '/life/media/playing',
    builder: (_, _) => const NowPlayingScreen(),
  ),
  GoRoute(
    path: '/life/media/queue',
    builder: (_, _) => const MusicQueueScreen(),
  ),
];

Future<void> mediaAction(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Media unavailable. Refresh the library or check access in Settings.',
          ),
        ),
      );
    }
  }
}

Future<void> openMedia(
  BuildContext context,
  WidgetRef ref,
  DeviceMedia item, {
  List<DeviceMedia>? collection,
}) async {
  if (item.kind == MediaKind.music) {
    final handler = ref.read(musicHandlerProvider);
    if (handler == null) return;
    final songs = collection ?? [item];
    await mediaAction(
      context,
      () => handler.load(songs, songs.indexWhere((s) => s.id == item.id)),
    );
  } else if (item.kind == MediaKind.videos) {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => VideoScreen(item: item)));
  } else {
    final photos = collection ?? [item];
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhotoViewer(
          photos: photos,
          index: photos.indexWhere((p) => p.id == item.id),
        ),
      ),
    );
  }
}

class MediaScreen extends ConsumerStatefulWidget {
  const MediaScreen({super.key, this.initialKind = MediaKind.photos});
  final MediaKind initialKind;
  @override
  ConsumerState<MediaScreen> createState() => _MediaScreenState();
}

class _MediaScreenState extends ConsumerState<MediaScreen>
    with WidgetsBindingObserver {
  late MediaKind _kind = widget.initialKind;
  List<DeviceMedia> _items = [];
  bool _busy = true, _allowed = false;
  Object? _error;
  String _group = 'Songs', _photoGroup = 'Date';
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load({bool request = false}) async {
    final generation = ++_generation;
    final kind = _kind;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final library = ref.read(mediaLibraryProvider);
      final db = ref.read(databaseProvider);
      if (request) {
        await db.setValue('media.explained.${kind.name}', 'true');
      }
      final explained =
          await db.getValue('media.explained.${kind.name}') == 'true';
      final allowed = request
          ? await library.request(kind)
          : explained && await library.allowed(kind);
      if (request &&
          allowed &&
          kind == MediaKind.music &&
          await library.sdk() >= 33) {
        await Permission.notification.request();
      }
      final items = allowed ? await library.query(kind) : <DeviceMedia>[];
      if (!mounted || generation != _generation) return;
      setState(() {
        _allowed = allowed;
        _items = items;
        _busy = false;
      });
      // Restore the last song paused, and only after the user has opened Music with access.
      final handler = ref.read(musicHandlerProvider);
      if (kind == MediaKind.music &&
          handler != null &&
          handler.queue.value.isEmpty &&
          items.isNotEmpty) {
        final last = await ref
            .read(databaseProvider)
            .getValue('media.lastSong');
        final index = items.indexWhere((m) => m.id == last);
        if (index >= 0) await handler.load(items, index, autoplay: false);
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() {
          _busy = false;
          _error = 'Unable to read device media. Check access and try again.';
        });
      }
    }
  }

  Widget _permission() => Center(
    child: Padding(
      padding: Spacing.page,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.perm_media_outlined, size: 48),
          const SizedBox(height: 16),
          Text(
            'Access your ${_kind.name}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          Text(switch (_kind) {
            MediaKind.photos => 'Allow photos to browse albums, view and share device photos. Deleting a photo requires confirmation.',
            MediaKind.videos =>
              'Allow videos to list and play files stored on this device.',
            MediaKind.music => 'Allow audio to browse songs, albums and artists and play music in the background. Playback uses a media notification with controls; dismissing it stops playback.',
          }, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          const Text(
            'Files stay on this device. Nothing is uploaded or copied.',
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => _load(request: true),
            child: const Text('Allow access'),
          ),
          TextButton(
            onPressed: openAppSettings,
            child: const Text('Open permission settings'),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Media'),
      actions: [
        IconButton(
          tooltip: 'Refresh library',
          onPressed: _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    bottomNavigationBar: const NowPlayingBar(),
    body: Column(
      children: [
        Padding(
          padding: Spacing.page,
          child: SegmentedButton<MediaKind>(
            segments: const [
              ButtonSegment(
                value: MediaKind.photos,
                label: Text('Photos'),
                icon: Icon(Icons.photo_outlined),
              ),
              ButtonSegment(
                value: MediaKind.videos,
                label: Text('Videos'),
                icon: Icon(Icons.videocam_outlined),
              ),
              ButtonSegment(
                value: MediaKind.music,
                label: Text('Music'),
                icon: Icon(Icons.music_note_outlined),
              ),
            ],
            selected: {_kind},
            onSelectionChanged: (s) {
              setState(() => _kind = s.first);
              _load();
            },
          ),
        ),
        Expanded(
          child: _busy
              ? const SkeletonList()
              : _error != null
              ? ErrorState(error: _error!, onRetry: _load)
              : !_allowed
              ? _permission()
              : _content(),
        ),
      ],
    ),
  );

  Widget _content() {
    if (_items.isEmpty) {
      return const EmptyState(
        icon: Icons.perm_media_outlined,
        title: 'No media found',
        message: 'Add files on this device, or allow more photos and videos in permission settings, then refresh.',
      );
    }
    if (_kind == MediaKind.photos) {
      return Column(
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final g in ['Date', 'Album'])
                ChoiceChip(
                  label: Text(g),
                  selected: _photoGroup == g,
                  onSelected: (_) => setState(() => _photoGroup = g),
                ),
            ],
          ),
          Expanded(child: _photoGrid()),
        ],
      );
    }
    if (_kind == MediaKind.videos) {
      return ListView.builder(
        itemCount: _items.length,
        itemBuilder: (_, i) {
          final item = _items[i];
          return ListTile(
            leading: SizedBox(width: 72, child: MediaImage(uri: item.id)),
            title: Text(item.name),
            subtitle: Text(mediaTime(Duration(milliseconds: item.duration))),
            onTap: () => openMedia(context, ref, item),
          );
        },
      );
    }
    return Column(
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final g in ['Songs', 'Albums', 'Artists'])
              ChoiceChip(
                label: Text(g),
                selected: _group == g,
                onSelected: (_) => setState(() => _group = g),
              ),
          ],
        ),
        Expanded(child: _musicList()),
      ],
    );
  }

  Widget _photoGrid() {
    final groups = <String, List<DeviceMedia>>{};
    for (final p in _items) {
      (groups[_photoGroup == 'Date' ? p.date : p.albumId] ??= []).add(p);
    }
    final entries = groups.entries.toList();
    // Slivers keep large libraries lazy, including thumbnails in an individual album.
    return CustomScrollView(
      slivers: [
        for (final entry in entries) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: Spacing.page,
              child: Text(
                _photoGroup == 'Date'
                    ? entry.key
                    : (entry.value.first.album.isEmpty
                          ? 'Other photos'
                          : entry.value.first.album),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 150,
                crossAxisSpacing: 4,
                mainAxisSpacing: 4,
              ),
              delegate: SliverChildBuilderDelegate(
                (_, i) => Semantics(
                  label: entry.value[i].name,
                  button: true,
                  child: InkWell(
                    onTap: () async {
                      await openMedia(
                        context,
                        ref,
                        entry.value[i],
                        collection: _items,
                      );
                      await _load();
                    },
                    child: MediaImage(uri: entry.value[i].id),
                  ),
                ),
                childCount: entry.value.length,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _musicList() {
    if (_group == 'Songs') {
      return ListView.builder(
        itemCount: _items.length,
        itemBuilder: (_, i) => _song(_items[i], _items),
      );
    }
    final groups = <String, List<DeviceMedia>>{};
    for (final s in _items) {
      (groups[_group == 'Albums' ? s.albumId : s.artist] ??= []).add(s);
    }
    final entries = groups.entries.toList();
    return ListView.builder(
      itemCount: entries.length,
      itemBuilder: (_, i) => ExpansionTile(
        leading: const Icon(Icons.library_music_outlined),
        title: Text(
          _group == 'Albums' ? entries[i].value.first.album : entries[i].key,
        ),
        subtitle: Text('${entries[i].value.length} songs'),
        children: [
          for (final s in entries[i].value) _song(s, entries[i].value),
        ],
      ),
    );
  }

  Widget _song(DeviceMedia song, List<DeviceMedia> songs) => ListTile(
    leading: SizedBox(
      width: 48,
      height: 48,
      child: MediaImage(uri: song.art, placeholder: Icons.music_note),
    ),
    title: Text(song.title),
    subtitle: Text(
      '${song.artist} · ${mediaTime(Duration(milliseconds: song.duration))}',
    ),
    onTap: () => openMedia(context, ref, song, collection: songs),
  );
}

/// Thumbnail bytes live only for the lifetime of the visible widget. No file cache.
class MediaImage extends ConsumerStatefulWidget {
  const MediaImage({
    super.key,
    required this.uri,
    this.full = false,
    this.placeholder = Icons.broken_image_outlined,
  });
  final String uri;
  final bool full;
  final IconData placeholder;
  @override
  ConsumerState<MediaImage> createState() => _MediaImageState();
}

class _MediaImageState extends ConsumerState<MediaImage> {
  late Future<Uint8List?> _image = _load();
  Future<Uint8List?> _load() =>
      ref.read(mediaLibraryProvider).image(widget.uri, full: widget.full);
  @override
  void didUpdateWidget(MediaImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uri != widget.uri || oldWidget.full != widget.full) {
      _image = _load();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _image,
    builder: (_, s) {
      if (s.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (s.data == null) {
        return Center(child: Icon(widget.placeholder, size: 36));
      }
      return Image.memory(
        s.data!,
        fit: widget.full ? BoxFit.contain : BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, _, _) => Icon(widget.placeholder),
      );
    },
  );
}

class PhotoViewer extends ConsumerStatefulWidget {
  const PhotoViewer({super.key, required this.photos, required this.index});
  final List<DeviceMedia> photos;
  final int index;
  @override
  ConsumerState<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends ConsumerState<PhotoViewer> {
  late final _photos = [...widget.photos];
  late int _index = widget.index;
  late final _pages = PageController(initialPage: _index);
  bool _zoomed = false, _deleting = false;
  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final item = _photos[_index];
    if (!await confirmDestructive(
      context,
      title: 'Delete photo?',
      message:
          'Permanently delete ${item.name} from this device? This cannot be undone.',
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _deleting = true);
    await mediaAction(context, () async {
      final deleted = await ref.read(mediaLibraryProvider).delete(item);
      if (!mounted || !deleted) return;
      setState(() {
        _photos.removeAt(_index);
        _index = _index.clamp(0, _photos.isEmpty ? 0 : _photos.length - 1);
        _zoomed = false;
      });
      if (_photos.isEmpty) {
        Navigator.pop(context);
      } else {
        _pages.jumpToPage(_index);
      }
    });
    if (mounted) setState(() => _deleting = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_photos.isEmpty ? 'Photos' : _photos[_index].name),
      actions: [
        IconButton(
          tooltip: 'Share photo',
          onPressed: _deleting
              ? null
              : () => mediaAction(
                  context,
                  () => ref.read(mediaLibraryProvider).share(_photos[_index]),
                ),
          icon: const Icon(Icons.share_outlined),
        ),
        IconButton(
          tooltip: 'Delete photo',
          onPressed: _deleting ? null : _delete,
          icon: const Icon(Icons.delete_outline),
        ),
      ],
    ),
    body: _photos.isEmpty
        ? const SizedBox()
        : PageView.builder(
            controller: _pages,
            itemCount: _photos.length,
            physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
            onPageChanged: (i) => setState(() {
              _index = i;
              _zoomed = false;
            }),
            itemBuilder: (_, i) => _ZoomPhoto(
              key: ValueKey(_photos[i].id),
              item: _photos[i],
              onZoom: (z) {
                if (i == _index && mounted) setState(() => _zoomed = z);
              },
            ),
          ),
  );
}

class _ZoomPhoto extends StatefulWidget {
  const _ZoomPhoto({super.key, required this.item, required this.onZoom});
  final DeviceMedia item;
  final ValueChanged<bool> onZoom;
  @override
  State<_ZoomPhoto> createState() => _ZoomPhotoState();
}

class _ZoomPhotoState extends State<_ZoomPhoto> {
  final _transform = TransformationController();
  Offset _tap = Offset.zero;
  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onDoubleTapDown: (d) => _tap = d.localPosition,
    onDoubleTap: () {
      final zoom = _transform.value.getMaxScaleOnAxis() > 1.01;
      _transform.value = zoom
          ? Matrix4.identity()
          : (Matrix4.identity()
              ..setEntry(0, 0, 3)
              ..setEntry(1, 1, 3)
              ..setEntry(0, 3, -_tap.dx * 2)
              ..setEntry(1, 3, -_tap.dy * 2));
      widget.onZoom(!zoom);
    },
    child: InteractiveViewer(
      transformationController: _transform,
      minScale: 1,
      maxScale: 5,
      onInteractionEnd: (_) =>
          widget.onZoom(_transform.value.getMaxScaleOnAxis() > 1.01),
      child: Center(child: MediaImage(uri: widget.item.id, full: true)),
    ),
  );
}

class NowPlayingBar extends ConsumerWidget {
  const NowPlayingBar({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handler = ref.watch(musicHandlerProvider);
    if (handler == null) return const SizedBox.shrink();
    return StreamBuilder<MediaItem?>(
      stream: handler.mediaItem,
      initialData: handler.mediaItem.value,
      builder: (_, s) {
        final song = s.data;
        if (song == null) return const SizedBox.shrink();
        return SafeArea(
          top: false,
          child: Material(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: ListTile(
              title: Text(
                song.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(song.artist ?? ''),
              leading: const Icon(Icons.music_note),
              onTap: () => context.push('/life/media/playing'),
              trailing: _PlayButton(handler: handler),
            ),
          ),
        );
      },
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.handler});
  final MusicHandler handler;
  @override
  Widget build(BuildContext context) => StreamBuilder<PlaybackState>(
    stream: handler.playbackState,
    initialData: handler.playbackState.value,
    builder: (_, s) => IconButton(
      tooltip: s.data?.playing == true ? 'Pause' : 'Play',
      icon: Icon(s.data?.playing == true ? Icons.pause : Icons.play_arrow),
      onPressed: () => mediaAction(
        context,
        s.data?.playing == true
            ? handler.pause
            : () async {
                unawaited(handler.play());
              },
      ),
    ),
  );
}

class NowPlayingScreen extends ConsumerWidget {
  const NowPlayingScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final h = ref.watch(musicHandlerProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Now playing'),
        actions: [
          IconButton(
            tooltip: 'Queue',
            onPressed: () => context.push('/life/media/queue'),
            icon: const Icon(Icons.queue_music),
          ),
        ],
      ),
      body: h == null
          ? const EmptyState(
              icon: Icons.music_off,
              title: 'Player unavailable',
              message: 'Music playback is available on Android.',
            )
          : StreamBuilder<MediaItem?>(
              stream: h.mediaItem,
              initialData: h.mediaItem.value,
              builder: (_, song) {
                final item = song.data;
                if (item == null) {
                  return const EmptyState(
                    icon: Icons.music_note,
                    title: 'Choose a song',
                    message: 'Open Media, then Music to play local audio.',
                  );
                }
                return ListView(
                  padding: Spacing.page,
                  children: [
                    SizedBox(
                      height: 260,
                      child: MediaImage(
                        uri: item.artUri?.toString() ?? '',
                        placeholder: Icons.album_outlined,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      item.title,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    Text(item.artist ?? ''),
                    Text(item.album ?? ''),
                    StreamBuilder<Duration>(
                      stream: h.player.positionStream,
                      initialData: h.player.position,
                      builder: (_, s) {
                        final total =
                            h.player.duration ?? item.duration ?? Duration.zero;
                        final pos = s.data ?? Duration.zero;
                        return Column(
                          children: [
                            Slider(
                              value: pos.inMilliseconds.toDouble().clamp(
                                0,
                                total.inMilliseconds.toDouble(),
                              ),
                              max: total.inMilliseconds > 0
                                  ? total.inMilliseconds.toDouble()
                                  : 1,
                              onChanged: total.inMilliseconds <= 0
                                  ? null
                                  : (v) => h.seek(
                                      Duration(milliseconds: v.round()),
                                    ),
                            ),
                            Text('${mediaTime(pos)} / ${mediaTime(total)}'),
                          ],
                        );
                      },
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          tooltip: 'Previous',
                          onPressed: () =>
                              mediaAction(context, h.skipToPrevious),
                          icon: const Icon(Icons.skip_previous),
                        ),
                        _PlayButton(handler: h),
                        IconButton(
                          tooltip: 'Next',
                          onPressed: () => mediaAction(context, h.skipToNext),
                          icon: const Icon(Icons.skip_next),
                        ),
                      ],
                    ),
                    StreamBuilder<PlaybackState>(
                      stream: h.playbackState,
                      initialData: h.playbackState.value,
                      builder: (_, s) {
                        final state = s.data!;
                        return Column(
                          children: [
                            if (state.processingState ==
                                    AudioProcessingState.loading ||
                                state.processingState ==
                                    AudioProcessingState.buffering)
                              const LinearProgressIndicator(),
                            if (state.errorMessage != null)
                              Text(state.errorMessage!),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                IconButton(
                                  tooltip:
                                      'Shuffle ${h.player.shuffleModeEnabled ? 'on' : 'off'}',
                                  isSelected: h.player.shuffleModeEnabled,
                                  onPressed: () => h.setShuffleMode(
                                    h.player.shuffleModeEnabled
                                        ? AudioServiceShuffleMode.none
                                        : AudioServiceShuffleMode.all,
                                  ),
                                  icon: const Icon(Icons.shuffle),
                                ),
                                TextButton.icon(
                                  label: Text(
                                    'Repeat ${h.player.loopMode.name}',
                                  ),
                                  icon: Icon(
                                    h.player.loopMode == LoopMode.one
                                        ? Icons.repeat_one
                                        : Icons.repeat,
                                  ),
                                  onPressed: () => h.setRepeatMode(switch (h
                                      .player
                                      .loopMode) {
                                    LoopMode.off => AudioServiceRepeatMode.one,
                                    LoopMode.one => AudioServiceRepeatMode.all,
                                    LoopMode.all => AudioServiceRepeatMode.none,
                                  }),
                                ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                );
              },
            ),
    );
  }
}

class MusicQueueScreen extends ConsumerWidget {
  const MusicQueueScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final h = ref.watch(musicHandlerProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Play queue')),
      bottomNavigationBar: const NowPlayingBar(),
      body: h == null
          ? const SizedBox()
          : StreamBuilder<List<MediaItem>>(
              stream: h.queue,
              initialData: h.queue.value,
              builder: (_, s) {
                final items = s.data ?? [];
                if (items.isEmpty) {
                  return const EmptyState(
                    icon: Icons.queue_music,
                    title: 'Queue is empty',
                    message: 'Tap a song in your music library.',
                  );
                }
                return ReorderableListView.builder(
                  itemCount: items.length,
                  onReorderItem: (a, b) =>
                      mediaAction(context, () => h.move(a, b)),
                  itemBuilder: (_, i) => ListTile(
                    key: ValueKey(items[i].id),
                    leading: const Icon(Icons.drag_handle),
                    title: Text(items[i].title),
                    subtitle: Text(items[i].artist ?? ''),
                    onTap: () => mediaAction(context, () async {
                      await h.skipToQueueItem(i);
                      unawaited(h.play());
                    }),
                    trailing: IconButton(
                      tooltip: 'Remove from queue',
                      icon: const Icon(Icons.close),
                      onPressed: () => mediaAction(
                        context,
                        () => h.removeQueueItem(items[i]),
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
