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
import 'media_thumbnails.dart';
import 'media_report.dart';
import 'music_handler.dart';
import 'live_radio.dart';
import 'live_radio_screen.dart';
import 'video_screen.dart';

final mediaRoutes = <RouteBase>[
  GoRoute(
    path: '/life/media/report',
    builder: (_, _) => const MediaReportScreen(),
  ),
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
  String _group = 'Songs', _photoGroup = 'Date', _videoView = 'All';
  final _sorts = {for (final k in MediaKind.values) k: MediaSort.newest};
  final _folders = <MediaKind, String?>{};
  MediaSort get _videoSort => _sorts[MediaKind.videos]!;
  String? get _videoFolder => _folders[MediaKind.videos];
  set _videoFolder(String? value) => _folders[MediaKind.videos] = value;
  int _generation = 0;
  final _selected = <String>{};
  List<DeviceMedia> _selectionScope = [];
  bool get _selecting => _selected.isNotEmpty;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    unawaited(_restoreVideoPrefs());
  }

  String _prefKind(MediaKind kind) => switch (kind) {
    MediaKind.photos => 'photo',
    MediaKind.videos => 'video',
    MediaKind.music => 'music',
  };
  Future<void> _restoreVideoPrefs() async {
    final db = ref.read(databaseProvider);
    for (final kind in MediaKind.values) {
      final sort = MediaSort.values
          .asNameMap()[await db.getValue('media.${_prefKind(kind)}Sort')];
      final view = await db.getValue('media.${_prefKind(kind)}View');
      if (!mounted) return;
      setState(() {
        if (sort != null && MediaSort.optionsFor(kind).contains(sort)) {
          _sorts[kind] = sort;
        }
        if (view == 'Folders') {
          if (kind == MediaKind.photos) _photoGroup = view!;
          if (kind == MediaKind.videos) _videoView = view!;
        }
        if (kind == MediaKind.music &&
            ['Songs', 'Albums', 'Artists', 'Folders', 'Radio'].contains(view)) {
          _group = view!;
        }
      });
    }
  }

  void _setSort(MediaKind kind, MediaSort sort) {
    setState(() => _sorts[kind] = sort);
    unawaited(
      ref
          .read(databaseProvider)
          .setValue('media.${_prefKind(kind)}Sort', sort.name),
    );
  }

  void _setVideoSort(MediaSort sort) => _setSort(MediaKind.videos, sort);

  void _setVideoView(String view) {
    setState(() {
      _videoView = view;
      _videoFolder = null;
    });
    unawaited(ref.read(databaseProvider).setValue('media.videoView', view));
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
      final items = <DeviceMedia>[];
      if (allowed) {
        await for (final page in library.pages(kind)) {
          if (!mounted || generation != _generation) return;
          items.addAll(page);
          setState(() {
            _allowed = true;
            _items = [...items];
            _busy = false;
          });
        }
      }
      if (!mounted || generation != _generation) return;
      setState(() {
        _allowed = allowed;
        _items = items;
        final folder = _folders[kind];
        if (folder != null &&
            !items.any(
              (m) =>
                  (kind == MediaKind.music ? m.folderId : m.albumId) == folder,
            )) {
          _folders[kind] = null;
        }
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
  Widget build(BuildContext context) => PopScope(
    // Back inside a video folder returns to the folder list first.
    canPop: _folders[_kind] == null,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) setState(() => _folders[_kind] = null);
    },
    child: _scaffold(),
  );

  Widget _scaffold() => Scaffold(
    appBar: AppBar(
      title: Text(_selecting ? '${_selected.length} selected' : 'Media'),
      leading: _selecting
          ? IconButton(
              tooltip: 'Cancel selection',
              icon: const Icon(Icons.close),
              onPressed: () => setState(_selected.clear),
            )
          : null,
      actions: [
        IconButton(
          tooltip: 'Media report',
          icon: const Icon(Icons.bar_chart),
          onPressed: () => context.push('/life/media/report'),
        ),
        if (_selecting) ...[
          IconButton(
            tooltip: 'Select all',
            icon: const Icon(Icons.select_all),
            onPressed: () => setState(
              () => _selected.addAll(_selectionScope.map((m) => m.id)),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Selected songs',
            onSelected: (action) => _queueAction(
              action,
              _selectionScope.where((m) => _selected.contains(m.id)).toList(),
            ),
            itemBuilder: (_) => [
              for (final a in ['Play', 'Play next', 'Add to queue'])
                PopupMenuItem(value: a, child: Text(a)),
            ],
          ),
        ],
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
              setState(() {
                _kind = s.first;
                _selected.clear();
              });
              _load();
            },
          ),
        ),
        Expanded(
          child: _kind == MediaKind.music
              ? _content()
              : _busy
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
    if (_items.isEmpty && _kind != MediaKind.music) {
      return const EmptyState(
        icon: Icons.perm_media_outlined,
        title: 'No media found',
        message: 'Add files on this device, or allow more photos and videos in permission settings, then refresh.',
      );
    }
    if (_kind == MediaKind.photos) {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                for (final g in ['Date', 'Folders']) ...[
                  ChoiceChip(
                    label: Text(g),
                    selected: _photoGroup == g,
                    onSelected: (_) {
                      setState(() {
                        _photoGroup = g;
                        _folders[MediaKind.photos] = null;
                      });
                      unawaited(
                        ref
                            .read(databaseProvider)
                            .setValue('media.photoView', g),
                      );
                    },
                  ),
                  const SizedBox(width: 8),
                ],
                const Spacer(),
                Flexible(
                  child: _MediaSortMenu(
                    kind: MediaKind.photos,
                    value: _sorts[MediaKind.photos]!,
                    onSelected: (s) => _setSort(MediaKind.photos, s),
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: _photoGrid()),
        ],
      );
    }
    if (_kind == MediaKind.videos) return _videos();
    final radioEnabled = ref.watch(radioEnabledProvider).value ?? false;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 4,
                  children: [
                    for (final g in [
                      'Songs',
                      'Albums',
                      'Artists',
                      'Folders',
                      if (radioEnabled) 'Radio',
                    ])
                      ChoiceChip(
                        label: Text(g),
                        selected:
                            _group == g ||
                            (_group == 'Radio' &&
                                !radioEnabled &&
                                g == 'Songs'),
                        onSelected: (_) {
                          setState(() {
                            _group = g;
                            _selected.clear();
                            _folders[MediaKind.music] = null;
                          });
                          unawaited(
                            ref
                                .read(databaseProvider)
                                .setValue('media.musicView', g),
                          );
                        },
                      ),
                  ],
                ),
              ),
              Flexible(
                child: _MediaSortMenu(
                  kind: MediaKind.music,
                  value: _sorts[MediaKind.music]!,
                  onSelected: (s) => _setSort(MediaKind.music, s),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _group == 'Radio' && radioEnabled
              ? const RadioScreen()
              : _busy
              ? const SkeletonList()
              : _error != null
              ? ErrorState(error: _error!, onRetry: _load)
              : !_allowed
              ? _permission()
              : _items.isEmpty
              ? const Center(child: Text('No music found'))
              : _musicList(),
        ),
      ],
    );
  }

  Widget _videos() {
    final folders = mediaFolders(_items, unnamed: 'Other videos');
    final folder = _videoView == 'Folders' && _videoFolder != null
        ? folders.where((f) => f.id == _videoFolder).firstOrNull
        : null;
    final showFolders = _videoView == 'Folders' && folder == null;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (final v in ['All', 'Folders']) ...[
                ChoiceChip(
                  label: Text(v == 'All' ? 'All videos' : 'Folders'),
                  selected: _videoView == v,
                  onSelected: (_) => _setVideoView(v),
                ),
                const SizedBox(width: 8),
              ],
              const Spacer(),
              Flexible(
                child: _MediaSortMenu(
                  kind: MediaKind.videos,
                  value: _videoSort,
                  onSelected: _setVideoSort,
                ),
              ),
            ],
          ),
        ),
        if (folder != null)
          ListTile(
            leading: IconButton(
              tooltip: 'All folders',
              icon: const Icon(Icons.arrow_back),
              onPressed: () => setState(() => _videoFolder = null),
            ),
            title: Text(folder.name),
            subtitle: Text(
              '${folder.items.length} videos · ${mediaSize(folder.size)}',
            ),
          ),
        Expanded(
          child: showFolders
              ? ListView.builder(
                  itemCount: folders.length,
                  itemBuilder: (_, i) {
                    final f = folders[i];
                    final cover = sortMedia(f.items, _videoSort).first;
                    return ListTile(
                      leading: SizedBox(
                        width: 72,
                        child: MediaImage(uri: cover.id),
                      ),
                      title: Text(f.name),
                      subtitle: Text(
                        '${f.items.length} ${f.items.length == 1 ? 'video' : 'videos'} · ${mediaSize(f.size)}',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => setState(() => _videoFolder = f.id),
                    );
                  },
                )
              : _videoList(sortMedia(folder?.items ?? _items, _videoSort)),
        ),
      ],
    );
  }

  Widget _videoList(List<DeviceMedia> videos) => ListView.builder(
    scrollCacheExtent: const ScrollCacheExtent.pixels(0),
    itemCount: videos.length,
    itemBuilder: (_, i) {
      final item = videos[i];
      return ListTile(
        leading: SizedBox(width: 72, child: MediaImage(uri: item.id)),
        title: Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          [
            mediaTime(Duration(milliseconds: item.duration)),
            if (item.size > 0) mediaSize(item.size),
            item.date,
            if (_videoView == 'All' && item.album.isNotEmpty) item.album,
          ].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        onTap: () => openMedia(context, ref, item),
      );
    },
  );

  Widget _photoGrid() {
    final sort = _sorts[MediaKind.photos]!;
    final folders = mediaFolders(_items, unnamed: 'Other photos');
    final folder = _photoGroup == 'Folders'
        ? folders.where((f) => f.id == _folders[MediaKind.photos]).firstOrNull
        : null;
    if (_photoGroup == 'Folders' && folder == null) {
      return GridView.builder(
        scrollCacheExtent: const ScrollCacheExtent.pixels(0),
        padding: Spacing.page,
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 180,
          childAspectRatio: .85,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
        ),
        itemCount: folders.length,
        itemBuilder: (_, i) {
          final f = folders[i];
          return Semantics(
            label: '${f.name} folder, ${f.items.length} photos',
            button: true,
            child: Card(
              child: InkWell(
                onTap: () => setState(() => _folders[MediaKind.photos] = f.id),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: MediaImage(uri: sortMedia(f.items, sort).first.id),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            f.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text('${f.items.length} photos', maxLines: 1),
                          Text(mediaSize(f.size), maxLines: 1),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    }
    final displayed = sortMedia(folder?.items ?? _items, sort);
    final groups = <String, List<DeviceMedia>>{};
    final dates =
        folder == null &&
        (sort == MediaSort.newest || sort == MediaSort.oldest);
    for (final p in displayed) {
      (groups[dates ? p.date : ''] ??= []).add(p);
    }
    return CustomScrollView(
      scrollCacheExtent: const ScrollCacheExtent.pixels(0),
      slivers: [
        if (folder != null)
          SliverToBoxAdapter(
            child: ListTile(
              leading: IconButton(
                tooltip: 'All folders',
                icon: const Icon(Icons.arrow_back),
                onPressed: () =>
                    setState(() => _folders[MediaKind.photos] = null),
              ),
              title: Text(folder.name),
              subtitle: Text(
                '${folder.items.length} photos · ${mediaSize(folder.size)}',
              ),
            ),
          ),
        for (final entry in groups.entries) ...[
          if (dates)
            SliverToBoxAdapter(
              child: Padding(
                padding: Spacing.page,
                child: Text(
                  entry.key,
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
                        collection: displayed,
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
    final sorted = sortMedia(_items, _sorts[MediaKind.music]!);
    if (_group == 'Folders') {
      final folders = mediaFolders(sorted, unnamed: 'Other music');
      final folder = folders
          .where((f) => f.id == _folders[MediaKind.music])
          .firstOrNull;
      if (folder == null) {
        return ListView(
          children: [
            for (final f in folders)
              ListTile(
                leading: SizedBox(
                  width: 48,
                  height: 48,
                  child: MediaImage(
                    uri: f.items.first.art,
                    placeholder: Icons.folder,
                  ),
                ),
                title: Text(f.name),
                subtitle: Text(
                  '${f.items.length} songs · ${mediaTime(Duration(milliseconds: f.items.fold<int>(0, (n, s) => n + s.duration)))}',
                ),
                onTap: () => setState(() => _folders[MediaKind.music] = f.id),
              ),
          ],
        );
      }
      return ListView(
        children: [
          ListTile(
            leading: IconButton(
              tooltip: 'All folders',
              icon: const Icon(Icons.arrow_back),
              onPressed: () => setState(() => _folders[MediaKind.music] = null),
            ),
            title: Text(folder.name),
          ),
          Wrap(
            spacing: 8,
            children: [
              FilledButton.icon(
                icon: const Icon(Icons.play_arrow),
                label: const Text('Play folder'),
                onPressed: () => mediaAction(context, () async {
                  final h = ref.read(musicHandlerProvider);
                  await h?.setShuffleMode(AudioServiceShuffleMode.none);
                  await h?.load(folder.items, 0);
                }),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.shuffle),
                label: const Text('Shuffle'),
                onPressed: () => mediaAction(context, () async {
                  final h = ref.read(musicHandlerProvider);
                  await h?.setShuffleMode(AudioServiceShuffleMode.all);
                  await h?.load(folder.items, 0);
                }),
              ),
            ],
          ),
          for (final s in folder.items) _song(s, folder.items),
        ],
      );
    }
    if (_group == 'Songs' || _group == 'Radio') {
      return ListView.builder(
        itemCount: _items.length,
        itemBuilder: (_, i) => _song(sorted[i], sorted),
      );
    }
    final groups = <String, List<DeviceMedia>>{};
    for (final s in sorted) {
      (groups[_group == 'Albums' ? s.albumId : s.artist] ??= []).add(s);
    }
    final entries = groups.entries.toList()
      ..sort(
        (a, b) => (_group == 'Albums' ? a.value.first.album : a.key)
            .toLowerCase()
            .compareTo(
              (_group == 'Albums' ? b.value.first.album : b.key).toLowerCase(),
            ),
      );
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

  Future<void> _queueAction(String action, List<DeviceMedia> songs) async {
    songs = sortMedia(songs, _sorts[MediaKind.music]!);
    final h = ref.read(musicHandlerProvider);
    if (h == null || songs.isEmpty) return;
    await mediaAction(context, () async {
      if (action == 'Play') {
        await h.load(songs, 0);
      } else {
        final count = await h.enqueue(
          songs.map(MusicHandler.itemFor).toList(),
          next: action == 'Play next',
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '$count songs added · ${songs.length - count} already in queue',
              ),
            ),
          );
        }
      }
      if (mounted) setState(_selected.clear);
    });
  }

  Widget _song(DeviceMedia song, List<DeviceMedia> songs) => ListTile(
    selected: _selected.contains(song.id),
    onLongPress: () => setState(() {
      _selectionScope = songs;
      _selected.clear();
      _selected.add(song.id);
    }),
    trailing: _selecting
        ? Icon(
            _selected.contains(song.id)
                ? Icons.check_circle
                : Icons.circle_outlined,
          )
        : PopupMenuButton<String>(
            tooltip: 'Song actions',
            onSelected: (a) => _queueAction(a, [song]),
            itemBuilder: (_) => [
              for (final a in ['Play next', 'Add to queue'])
                PopupMenuItem(value: a, child: Text(a)),
            ],
          ),
    leading: SizedBox(
      width: 48,
      height: 48,
      child: MediaImage(uri: song.art, placeholder: Icons.music_note),
    ),
    title: Text(song.title),
    subtitle: Text(
      '${song.artist} · ${mediaTime(Duration(milliseconds: song.duration))}',
    ),
    onTap: () {
      if (_selecting) {
        if (!_selectionScope.any((s) => s.id == song.id)) return;
        setState(() {
          if (!_selected.remove(song.id)) _selected.add(song.id);
        });
      } else {
        unawaited(
          mediaAction(context, () async {
            if (_group == 'Folders') {
              await ref
                  .read(musicHandlerProvider)
                  ?.setShuffleMode(AudioServiceShuffleMode.none);
            }
            if (mounted) {
              await openMedia(context, ref, song, collection: songs);
            }
          }),
        );
      }
    },
  );
}

class _MediaSortMenu extends StatelessWidget {
  const _MediaSortMenu({
    required this.kind,
    required this.value,
    required this.onSelected,
  });
  final MediaKind kind;
  final MediaSort value;
  final ValueChanged<MediaSort> onSelected;
  @override
  Widget build(BuildContext context) => PopupMenuButton<MediaSort>(
    tooltip: 'Sort ${kind.name}',
    initialValue: value,
    onSelected: onSelected,
    itemBuilder: (_) => [
      for (final s in MediaSort.optionsFor(kind))
        CheckedPopupMenuItem(
          value: s,
          checked: s == value,
          child: Text(s.labelFor(kind)),
        ),
    ],
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.sort, size: 20),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              value.labelFor(kind),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    ),
  );
}

final thumbnailCacheProvider = Provider((ref) {
  final cache = ThumbnailCache();
  ref.onDispose(cache.dispose);
  return cache;
});
final thumbnailSchedulerProvider = Provider((ref) {
  final scheduler = ThumbnailScheduler(
    ref.watch(thumbnailCacheProvider),
    (uri, size, id) => ref.read(mediaLibraryProvider).thumbnail(uri, size, id),
    (id) =>
        MediaLibrary.channel.invokeMethod<void>('cancel', {'requestId': id}),
  );
  ref.onDispose(scheduler.dispose);
  return scheduler;
});

/// Bounded RAM thumbnails; full viewer images bypass the thumbnail cache.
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
  ThumbnailRequest? _request;
  ThumbnailScheduler? _scheduler;
  late Future<Uint8List?> _image = _load();
  Future<Uint8List?> _load() {
    if (_request != null) {
      _scheduler?.cancel(_request!);
    }
    if (widget.full) {
      return ref.read(mediaLibraryProvider).image(widget.uri, full: true);
    }
    _scheduler = ref.read(thumbnailSchedulerProvider);
    _request = _scheduler!.request(widget.uri);
    return _request!.future;
  }

  @override
  void dispose() {
    if (_request != null) _scheduler?.cancel(_request!);
    super.dispose();
  }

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
        cacheWidth: widget.full ? null : 320,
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
              subtitle: Text(
                '${song.isLive == true ? 'LIVE · ' : ''}${song.artist ?? ''}',
              ),
              leading: Icon(
                song.isLive == true ? Icons.radio : Icons.music_note,
              ),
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
            tooltip: 'Media report',
            icon: const Icon(Icons.bar_chart),
            onPressed: () => context.push('/life/media/report'),
          ),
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
                      child: item.isLive == true
                          ? RadioArtwork(
                              item.artUri?.toString() ?? '',
                              radio: true,
                            )
                          : MediaImage(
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
                    if (item.isLive == true) ...[
                      const Text('LIVE'),
                      TextButton.icon(
                        icon: const Icon(Icons.open_in_new),
                        label: Text('Station homepage'),
                        onPressed: () => radioAction(
                          context,
                          () => openMusicHomepage(
                            item.extras?['homepage'] as String? ?? '',
                          ),
                        ),
                      ),
                    ],
                    if (item.isLive != true)
                      StreamBuilder<Duration>(
                        stream: h.player.positionStream,
                        initialData: h.player.position,
                        builder: (_, s) {
                          final total =
                              h.player.duration ??
                              item.duration ??
                              Duration.zero;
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
