import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:audio_service/audio_service.dart';
import 'package:share_plus/share_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/widgets/widgets.dart';
import 'media_library.dart';
import 'music_handler.dart';
import 'live_radio.dart';

Future<void> radioAction(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
  } catch (_) {
    if (context.mounted) {
      showSnack(
        context,
        "You're offline or this item is unavailable. Try again.",
        error: true,
      );
    }
  }
}

Future<void> playStation(
  BuildContext context,
  WidgetRef ref,
  RadioStation station,
) => radioAction(context, () async {
  final service = ref.read(radioServiceProvider);
  final handler = ref.read(musicHandlerProvider);
  final db = ref.read(databaseProvider);
  if (handler == null) throw StateError('Player unavailable');
  await service.checkEnabled();
  await handler.loadItems([station.item], 0);
  if (handler.mediaItem.value?.id != station.item.id) return;
  await db.setValue('media.lastRadio', station.id);
  await RadioFavourites(db).saveStation(station, recent: true);
  // A click-report outage must not prevent listening.
  service.click(station.id).ignore();
});

Future<void> openMusicHomepage(String url) async {
  if (isHttps(url)) {
    await MediaLibrary.channel.invokeMethod<void>('openOnline', {'url': url});
  }
}

class RadioSettings extends ConsumerWidget {
  const RadioSettings({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(radioEnabledProvider).value ?? false;
    return Column(
      children: [
        SwitchListTile(
          title: const Text('Live radio'),
          value: enabled,
          subtitle: const Text(
            'Stream stations from Radio Browser. Search words, country/language/tag filters and station ids go to the directory; your IP address reaches the directory and station servers; your local library never does. Listening history stays on this device. No downloads.',
          ),
          onChanged: (value) => radioAction(context, () async {
            await ref
                .read(databaseProvider)
                .setValue('media.radioEnabled', '$value');
            if (!value) {
              PaintingBinding.instance.imageCache.clear();
              PaintingBinding.instance.imageCache.clearLiveImages();
              final handler = ref.read(musicHandlerProvider);
              if (handler?.queue.value.any(
                    (i) => i.extras?['source'] == 'radio',
                  ) ==
                  true) {
                await handler?.stop();
              }
              ref.invalidate(radioServiceProvider);
            }
          }),
        ),
      ],
    );
  }
}

class RadioScreen extends ConsumerStatefulWidget {
  const RadioScreen({super.key});
  @override
  ConsumerState<RadioScreen> createState() => _RadioScreenState();
}

class _RadioScreenState extends ConsumerState<RadioScreen> {
  static const languages = [
    '',
    'Hindi',
    'Tamil',
    'Telugu',
    'Kannada',
    'Malayalam',
    'Bengali',
    'Marathi',
    'Punjabi',
    'Gujarati',
    'English',
  ];
  static const tags = [
    '',
    'bollywood',
    'filmi',
    'devotional',
    'bhajan',
    'classical',
    'carnatic',
    'hindustani',
    'retro',
    'ghazal',
    'sufi',
    'news',
  ];
  static const countries = {
    'IN': 'India',
    '': 'All countries',
    'US': 'USA',
    'GB': 'UK',
    'LK': 'Sri Lanka',
    'NP': 'Nepal',
  };
  String _section = 'Live radio',
      _country = 'IN',
      _language = '',
      _tag = '',
      _collection = '';
  String? _lastId;
  bool _saver = false, _mobile = false, _loading = true, _more = false;
  String? _error;
  int _epoch = 0, _offset = 0;
  int _selectionEpoch = 0;
  final _search = TextEditingController();
  List<RadioStation> _stations = [];
  List<Map<String, dynamic>> _favourites = [];
  Set<String> _pinned = {};
  Map<String, List<String>> _collections = {};
  final _scroll = ScrollController();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    unawaited(_restore());
  }

  Future<void> _restore() async {
    try {
      final db = ref.read(databaseProvider);
      final prefs =
          jsonDecode(await db.getValue('media.radioBrowse') ?? '{}') as Map;
      final collections = jsonDecode(
        await db.getValue('media.radioCollections') ?? '{}',
      ) as Map;
      final favs = await RadioFavourites(db).stations();
      final saver = await db.getValue('media.dataSaver') == 'true';
      final last = await db.getValue('media.lastRadio');
      bool mobile = false;
      try {
        mobile =
            await MediaLibrary.channel.invokeMethod<bool>('mobileData') ??
            false;
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _country = countries.containsKey(prefs['country'])
            ? prefs['country'] as String
            : 'IN';
        _language = languages.contains(prefs['language'])
            ? prefs['language'] as String
            : '';
        _tag = tags.contains(prefs['tag']) ? prefs['tag'] as String : '';
        _section =
            [
              'Live radio',
              'Favourites',
              'Recently played',
            ].contains(prefs['section'])
            ? prefs['section'] as String
            : 'Live radio';
        _search.text = prefs['search'] as String? ?? '';
        _pinned = (prefs['pinned'] as List? ?? [])
            .whereType<String>()
            .where(languages.contains)
            .toSet();
        _collections = collections.map(
          (key, value) => MapEntry(
            key as String,
            (value as List).whereType<String>().toList(),
          ),
        );
        _collection = _collections.containsKey(prefs['collection'])
            ? prefs['collection'] as String
            : '';
        _favourites = favs;
        _saver = saver;
        _mobile = mobile;
        _lastId = last;
      });
      final cache = jsonDecode(
        await db.getValue('media.radioBrowseCache') ?? '{}',
      ) as Map;
      if (mounted && _section == 'Live radio' && cache['query'] == _query) {
        setState(
          () =>
              _stations = musicRows(cache['stations'])
                  .map(RadioStation.fromJson)
                  .where((s) => s.playable)
                  .toList(),
        );
      }
    } catch (_) {
      /* Preferences and directory cache can be recreated. */
    }
    if (mounted) await _load();
  }

  String get _query => jsonEncode([
    _country,
    _language,
    _tag,
    _search.text.trim(),
    _saver && _mobile,
  ]);
  Future<void> _saveChoices() => ref
      .read(databaseProvider)
      .setValue(
        'media.radioBrowse',
        jsonEncode({
          'country': _country,
          'language': _language,
          'tag': _tag,
          'section': _section,
          'search': _search.text.trim(),
          'pinned': _pinned.toList(),
          'collection': _collection,
        }),
      );

  void _refresh() {
    _debounce?.cancel();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_load(clear: true));
  }

  Future<void> _load({bool append = false, bool clear = false}) async {
    if (append && _loading) return;
    final epoch = ++_epoch;
    final api = ref.read(radioServiceProvider);
    final db = ref.read(databaseProvider);
    final section = _section,
        query = _query,
        country = _country,
        language = _language,
        tag = _tag,
        name = _search.text.trim(),
        collection = _collection;
    final low = _saver && _mobile;
    final offset = append ? _offset : 0;
    setState(() {
      _loading = true;
      _error = null;
      if (clear) _stations = [];
      if (!append) _more = false;
    });
    try {
      await _saveChoices();
      await api.checkEnabled();
      List<RadioStation> stations;
      var more = false;
      if (section == 'Live radio') {
        final page = await api.stationPage(
          country: country,
          language: language,
          tag: tag,
          name: name,
          lowBitrate: low,
          offset: offset,
        );
        stations = page.stations;
        more = page.hasMore;
      } else {
        var rows = await RadioFavourites(db)
            .stations(recent: section == 'Recently played');
        if (section == 'Favourites' && collection.isNotEmpty) {
          rows = rows
              .where((r) => (_collections[collection] ?? []).contains(r['id']))
              .toList();
        }
        stations = await api.savedStations(rows);
      }
      if (!mounted || epoch != _epoch) return;
      setState(() {
        final merged = append ? [..._stations, ...stations] : stations;
        final ids = <String>{};
        _stations = merged.where((s) => ids.add(s.id)).toList();
        _offset = offset + 50;
        _more = more;
        _loading = false;
      });
      if (section == 'Live radio' && !append) {
        await db.setValue(
          'media.radioBrowseCache',
          jsonEncode({
            'query': query,
            'stations': stations.map((s) => s.toJson()).toList(),
          }),
        );
      }
    } catch (_) {
      if (mounted && epoch == _epoch) {
        setState(() {
          _loading = false;
          _error = "You're offline or radio is unavailable.";
        });
      }
    }
  }

  Future<void> _play(RadioStation station) async {
    _selectionEpoch++;
    setState(() => _lastId = station.id);
    await playStation(context, ref, station);
  }

  Future<void> _next(int direction) async {
    if (_favourites.isEmpty) return;
    final current =
        _lastId ??
        ref.read(musicHandlerProvider)?.mediaItem.value?.extras?['stationId'];
    final index = _favourites.indexWhere((r) => r['id'] == current);
    final next = index < 0
        ? (direction > 0 ? 0 : _favourites.length - 1)
        : (index + direction) % _favourites.length;
    final epoch = ++_selectionEpoch;
    setState(() => _lastId = _favourites[next]['id'] as String);
    await radioAction(context, () async {
      final station = await ref
          .read(radioServiceProvider)
          .station(_favourites[next]['id'] as String);
      if (mounted && epoch == _selectionEpoch && station != null) {
        await _play(station);
      }
    });
  }

  Future<void> _assignCollection(RadioStation station) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add to collection'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 6,
              children: [
                for (final name in _collections.keys)
                  ActionChip(
                    label: Text(name),
                    onPressed: () => Navigator.pop(ctx, name),
                  ),
              ],
            ),
            TextField(
              controller: controller,
              maxLength: 40,
              decoration: const InputDecoration(
                labelText: 'New collection',
                hintText: 'Morning, Work, Relax',
              ),
              onSubmitted: (v) {
                if (v.trim().isNotEmpty) Navigator.pop(ctx, v.trim());
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              if (controller.text.trim().isNotEmpty) {
                Navigator.pop(ctx, controller.text.trim());
              }
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
    // The dialog may still be animating when its Future completes.
    Future<void>.delayed(const Duration(seconds: 1), controller.dispose);
    if (name == null || !mounted) return;
    final db = ref.read(databaseProvider);
    if (!_favourites.any((r) => r['id'] == station.id)) {
      await RadioFavourites(db).saveStation(station);
    }
    final ids = _collections.putIfAbsent(name, () => []);
    if (!ids.contains(station.id)) ids.add(station.id);
    await db.setValue('media.radioCollections', jsonEncode(_collections));
    final favs = await RadioFavourites(db).stations();
    if (mounted) setState(() => _favourites = favs);
  }

  Widget _station(RadioStation station) {
    final favourite = _favourites.any((r) => r['id'] == station.id);
    return ListTile(
      key: ValueKey(station.id),
      leading: RadioArtwork(station.logo, radio: true),
      title: Text(station.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      selected: _lastId == station.id,
      subtitle: Text(
        station.bitrate > 0 ? 'LIVE · ${station.bitrate} kbps' : 'LIVE',
      ),
      onTap: () => _play(station),
      trailing: PopupMenuButton<String>(
        onSelected: (action) => radioAction(context, () async {
          final db = ref.read(databaseProvider);
          if (action == 'favourite') {
            await RadioFavourites(db).saveStation(station);
            if (favourite) {
              for (final ids in _collections.values) {
                ids.remove(station.id);
              }
              await db.setValue(
                'media.radioCollections',
                jsonEncode(_collections),
              );
            }
            final favs = await RadioFavourites(db).stations();
            if (mounted) {
              setState(() => _favourites = favs);
              if (_section == 'Favourites') _refresh();
            }
          } else if (action == 'collection') {
            await _assignCollection(station);
          } else if (action == 'removeCollection') {
            _collections[_collection]?.remove(station.id);
            await db.setValue(
              'media.radioCollections',
              jsonEncode(_collections),
            );
            if (mounted) _refresh();
          } else if (action == 'share') {
            final box = context.findRenderObject() as RenderBox?;
            await SharePlus.instance.share(
              ShareParams(
                title: station.name,
                text:
                    '${station.name}\n${station.homepage.isNotEmpty ? station.homepage : station.stream}',
                sharePositionOrigin: box == null
                    ? null
                    : box.localToGlobal(Offset.zero) & box.size,
              ),
            );
          } else {
            await openMusicHomepage(station.homepage);
          }
        }),
        itemBuilder: (_) => [
          PopupMenuItem(
            value: 'favourite',
            child: Text(favourite ? 'Remove favourite' : 'Add favourite'),
          ),
          const PopupMenuItem(
            value: 'collection',
            child: Text('Add to collection'),
          ),
          if (_section == 'Favourites' && _collection.isNotEmpty)
            const PopupMenuItem(
              value: 'removeCollection',
              child: Text('Remove from collection'),
            ),
          const PopupMenuItem(value: 'share', child: Text('Share station')),
          if (station.homepage.isNotEmpty)
            const PopupMenuItem(
              value: 'homepage',
              child: Text('Station homepage'),
            ),
        ],
      ),
    );
  }

  Widget _chips(List<Widget> children) => SizedBox(
    height: 48,
    child: ListView(
      scrollDirection: Axis.horizontal,
      children: [
        for (final child in children)
          Padding(padding: const EdgeInsets.only(right: 6), child: child),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (!(ref.watch(radioEnabledProvider).value ?? false)) {
      return const SizedBox.shrink();
    }
    final orderedLanguages = [...languages]
      ..sort(
        (a, b) => a.isEmpty
            ? -1
            : b.isEmpty
            ? 1
            : (_pinned.contains(b) ? 1 : 0).compareTo(
                _pinned.contains(a) ? 1 : 0,
              ),
      );
    return CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            children: [
              RadioPlaybackStatus(
                onPrevious: _favourites.isEmpty ? null : () => _next(-1),
                onNext: _favourites.isEmpty ? null : () => _next(1),
              ),
              _chips([
                for (final section in [
                  'Live radio',
                  'Favourites',
                  'Recently played',
                ])
                  ChoiceChip(
                    label: Text(section),
                    selected: _section == section,
                    onSelected: (_) {
                      setState(() => _section = section);
                      _refresh();
                    },
                  ),
              ]),
              if (_section == 'Favourites')
                _chips([
                  ChoiceChip(
                    label: const Text('All favourites'),
                    selected: _collection.isEmpty,
                    onSelected: (_) {
                      setState(() => _collection = '');
                      _refresh();
                    },
                  ),
                  for (final name in _collections.keys)
                    ChoiceChip(
                      label: Text(name),
                      selected: _collection == name,
                      onSelected: (_) {
                        setState(() => _collection = name);
                        _refresh();
                      },
                    ),
                ]),
              if (_section == 'Live radio') ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    controller: _search,
                    decoration: InputDecoration(
                      labelText: 'Search stations by name',
                      suffixIcon: IconButton(
                        tooltip: 'Search',
                        icon: const Icon(Icons.search),
                        onPressed: _refresh,
                      ),
                    ),
                    onSubmitted: (_) => _refresh(),
                    onChanged: (_) {
                      _debounce?.cancel();
                      _debounce = Timer(
                        const Duration(milliseconds: 400),
                        _refresh,
                      );
                    },
                  ),
                ),
                Wrap(
                  spacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('Country'),
                    DropdownButton<String>(
                      value: _country,
                      items: [
                        for (final c in countries.entries)
                          DropdownMenuItem(value: c.key, child: Text(c.value)),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setState(() => _country = value);
                          _refresh();
                        }
                      },
                    ),
                    const Text('Data saver'),
                    Switch(
                      value: _saver,
                      onChanged: (value) => radioAction(context, () async {
                        await ref
                            .read(databaseProvider)
                            .setValue('media.dataSaver', '$value');
                        if (mounted) {
                          setState(() => _saver = value);
                          _refresh();
                        }
                      }),
                    ),
                  ],
                ),
                if (_saver && _mobile)
                  const Text(
                    'Mobile data: lower-bitrate stations first in each page.',
                  ),
                _chips([
                  for (final language in orderedLanguages)
                    InputChip(
                      label: Text(
                        language.isEmpty ? 'All languages' : language,
                      ),
                      selected: _language == language,
                      onPressed: () {
                        setState(() => _language = language);
                        _refresh();
                      },
                      deleteIcon: Icon(
                        _pinned.contains(language)
                            ? Icons.push_pin
                            : Icons.push_pin_outlined,
                        size: 18,
                      ),
                      deleteButtonTooltipMessage: _pinned.contains(language)
                          ? 'Unpin language'
                          : 'Pin language',
                      onDeleted: language.isEmpty
                          ? null
                          : () => radioAction(context, () async {
                              setState(() {
                                if (!_pinned.remove(language)) {
                                  _pinned.add(language);
                                }
                              });
                              await _saveChoices();
                            }),
                    ),
                ]),
                _chips([
                  for (final tag in tags)
                    FilterChip(
                      label: Text(
                        tag.isEmpty
                            ? 'All categories'
                            : tag == 'filmi'
                            ? 'Film music'
                            : tag,
                      ),
                      selected: _tag == tag,
                      onSelected: (_) {
                        setState(() => _tag = tag);
                        _refresh();
                      },
                    ),
                ]),
              ],
              const SectionHeader('Live now'),
              if (_loading && _stations.isNotEmpty)
                const LinearProgressIndicator(),
              if (_error != null)
                ErrorState(
                  error: _error!,
                  onRetry: () =>
                      unawaited(_load(append: _stations.isNotEmpty && _more)),
                ),
            ],
          ),
        ),
        if (_loading && _stations.isEmpty)
          const SliverToBoxAdapter(
            child: SizedBox(height: 220, child: SkeletonList()),
          ),
        if (!_loading && _error == null && _stations.isEmpty)
          const SliverToBoxAdapter(
            child: EmptyState(
              icon: Icons.radio,
              title: 'No stations found',
              message: 'Try another language, category or country, or add favourites.',
            ),
          ),
        SliverList(
          delegate: SliverChildBuilderDelegate(
            (_, index) => _station(_stations[index]),
            childCount: _stations.length,
          ),
        ),
        if (_more)
          SliverToBoxAdapter(
            child: TextButton(
              onPressed: _loading ? null : () => unawaited(_load(append: true)),
              child: Text(
                _loading ? 'Loading stations…' : 'Load more stations',
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 80)),
      ],
    );
  }

  @override
  void dispose() {
    _epoch++;
    _selectionEpoch++;
    _debounce?.cancel();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }
}

class RadioPlaybackStatus extends ConsumerWidget {
  const RadioPlaybackStatus({super.key, this.onPrevious, this.onNext});
  final VoidCallback? onPrevious, onNext;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handler = ref.watch(musicHandlerProvider);
    if (handler == null) return const SizedBox.shrink();
    return StreamBuilder<MediaItem?>(
      stream: handler.mediaItem,
      initialData: handler.mediaItem.value,
      builder: (_, item) {
        if (item.data?.isLive != true) return const SizedBox.shrink();
        return StreamBuilder<PlaybackState>(
          stream: handler.playbackState,
          initialData: handler.playbackState.value,
          builder: (_, state) {
            final status = state.data!;
            final label = handler.reconnecting
                ? 'Reconnecting'
                : switch (status.processingState) {
                    AudioProcessingState.loading => 'Connecting',
                    AudioProcessingState.buffering => 'Buffering',
                    AudioProcessingState.error =>
                      'Station unavailable — try again',
                    _ => status.playing ? 'Playing' : 'Paused',
                  };
            return ListTile(
              title: Text(
                item.data!.artist ?? item.data!.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(label),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Previous favourite',
                    onPressed: onPrevious,
                    icon: const Icon(Icons.skip_previous),
                  ),
                  IconButton(
                    tooltip: status.playing || handler.reconnecting
                        ? 'Pause radio'
                        : 'Play radio',
                    onPressed: () => radioAction(context, () async {
                      if (status.playing || handler.reconnecting) {
                        await handler.pause();
                      } else if (status.processingState ==
                          AudioProcessingState.error) {
                        await handler.reconnectRadio();
                      } else {
                        unawaited(handler.play());
                      }
                    }),
                    icon: Icon(
                      status.playing || handler.reconnecting
                          ? Icons.pause
                          : Icons.play_arrow,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next favourite',
                    onPressed: onNext,
                    icon: const Icon(Icons.skip_next),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class RadioArtwork extends ConsumerWidget {
  const RadioArtwork(this.url, {super.key, this.radio = false});
  final String url;
  final bool radio;
  @override
  Widget build(BuildContext context, WidgetRef ref) => SizedBox(
    width: 48,
    height: 48,
    child: (ref.watch(radioEnabledProvider).value ?? false) && isHttps(url)
        ? Image.network(
            url,
            headers: const {'User-Agent': musicUserAgent},
            cacheWidth: 96,
            cacheHeight: 96,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => Icon(radio ? Icons.radio : Icons.album),
          )
        : Icon(radio ? Icons.radio : Icons.album),
  );
}
