import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/rendering.dart';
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
  await service.checkEnabled();
  await ref.read(musicHandlerProvider)?.loadItems([station.item], 0);
  await RadioFavourites(ref.read(databaseProvider))
      .saveStation(station, recent: true);
  // A click-report outage must not prevent listening.
  try {
    await service.click(station.id);
  } catch (_) {}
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
  String _section = 'Live radio', _country = 'IN', _language = '', _tag = '';
  bool _saver = false, _mobile = false;
  final _search = TextEditingController();
  late Future<List<RadioStation>> _results = _request(initial: true);
  late Future<List<Map<String, dynamic>>> _favourites = _favs();
  Future<List<Map<String, dynamic>>> _favs() =>
      RadioFavourites(ref.read(databaseProvider)).stations();
  Future<List<RadioStation>> _request({bool initial = false}) {
    final result = _load(initial: initial);
    result.ignore(); // Observe failures before the next frame attaches FutureBuilder.
    return result;
  }

  void _refresh() => setState(() {
    _results = _request();
  });
  Future<List<RadioStation>> _load({bool initial = false}) async {
    if (initial) {
      _saver =
          await ref.read(databaseProvider).getValue('media.dataSaver') ==
          'true';
    }
    final api = ref.read(radioServiceProvider);
    await api.checkEnabled();
    if (_section != 'Live radio') {
      final rows = await RadioFavourites(ref.read(databaseProvider))
          .stations(recent: _section == 'Recently played');
      final stations = <RadioStation>[];
      for (final row in rows) {
        final s = await api.station(row['id'] as String);
        if (s != null) stations.add(s);
      }
      return stations;
    }
    try {
      final mobile =
          await MediaLibrary.channel.invokeMethod<bool>('mobileData') ?? false;
      if (mounted && mobile != _mobile) setState(() => _mobile = mobile);
    } catch (_) {}
    return api.stations(
      country: _country,
      language: _language,
      tag: _tag,
      name: _search.text.trim(),
      lowBitrate: _saver && _mobile,
    );
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Widget _station(RadioStation s) => Semantics(
    label: '${s.name}, live radio, ${s.bitrate} kilobits per second',
    button: true,
    child: ListTile(
      leading: RadioArtwork(s.logo, radio: true),
      title: Text(s.name),
      subtitle: Text('LIVE · ${s.bitrate} kbps'),
      onTap: () => playStation(context, ref, s),
      trailing: PopupMenuButton<String>(
        onSelected: (action) => radioAction(context, () async {
          if (action == 'Favourite') {
            await RadioFavourites(ref.read(databaseProvider)).saveStation(s);
            if (mounted) {
              setState(() {
                _favourites = _favs();
              });
              if (_section == 'Favourites') _refresh();
            }
          } else {
            await openMusicHomepage(s.homepage);
          }
        }),
        itemBuilder: (_) => [
          const PopupMenuItem(
            value: 'Favourite',
            child: Text('Toggle favourite'),
          ),
          if (s.homepage.isNotEmpty)
            const PopupMenuItem(
              value: 'Homepage',
              child: Text('Station homepage'),
            ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (!(ref.watch(radioEnabledProvider).value ?? false)) {
      return const SizedBox.shrink();
    }
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final section in [
                      'Live radio',
                      'Favourites',
                      'Recently played',
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(section),
                          selected: _section == section,
                          onSelected: (_) {
                            setState(() => _section = section);
                            _refresh();
                          },
                        ),
                      ),
                  ],
                ),
              ),
              if (_section == 'Live radio')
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
                  ),
                ),
              if (_section == 'Live radio') ...[
                Row(
                  children: [
                    const SizedBox(width: 16),
                    const Text('Country'),
                    const SizedBox(width: 12),
                    DropdownButton<String>(
                      value: _country,
                      items: [
                        for (final c in [
                          ('IN', 'India'),
                          ('', 'All countries'),
                          ('US', 'USA'),
                          ('GB', 'UK'),
                          ('LK', 'Sri Lanka'),
                          ('NP', 'Nepal'),
                        ])
                          DropdownMenuItem(value: c.$1, child: Text(c.$2)),
                      ],
                      onChanged: (c) {
                        setState(() => _country = c!);
                        _refresh();
                      },
                    ),
                    const Spacer(),
                    const Text('Data saver'),
                    Switch(
                      value: _saver,
                      onChanged: (v) async {
                        await ref
                            .read(databaseProvider)
                            .setValue('media.dataSaver', '$v');
                        if (mounted) {
                          setState(() => _saver = v);
                          _refresh();
                        }
                      },
                    ),
                  ],
                ),
                if (_saver && _mobile)
                  const Text(
                    'Mobile data: lower-bitrate stations shown first.',
                  ),
                SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final language in [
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
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: FilterChip(
                            label: Text(
                              language.isEmpty ? 'All languages' : language,
                            ),
                            selected: _language == language,
                            onSelected: (_) {
                              setState(() => _language = language);
                              _refresh();
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final tag in [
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
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: FilterChip(
                            label: Text(tag.isEmpty ? 'All tags' : tag),
                            selected: _tag == tag,
                            onSelected: (_) {
                              setState(() => _tag = tag);
                              _refresh();
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        FutureBuilder<List<RadioStation>>(
          future: _results,
          builder: (_, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const SliverToBoxAdapter(
                child: SizedBox(height: 220, child: SkeletonList()),
              );
            }
            if (snapshot.hasError) {
              return SliverToBoxAdapter(
                child: ErrorState(
                  error: "You're offline or radio is unavailable.",
                  onRetry: _refresh,
                ),
              );
            }
            final stations = snapshot.data ?? [];
            return SliverList(
              delegate: SliverChildBuilderDelegate((_, index) {
                if (index == 0) return const SectionHeader('Live now');
                if (index == 1) {
                  return FutureBuilder<List<Map<String, dynamic>>>(
                    future: _favourites,
                    builder: (_, favs) {
                      if (favs.hasError) {
                        return const ListTile(
                          title: Text('Unable to read favourite stations'),
                        );
                      }
                      if (!favs.hasData) return const LinearProgressIndicator();
                      final rows = favs.data!;
                      if (rows.isEmpty) {
                        return const ListTile(
                          title: Text('Favourite stations appear here'),
                        );
                      }
                      return SizedBox(
                        height: 108,
                        child: ListView.builder(
                          scrollDirection: Axis.horizontal,
                          itemCount: rows.length,
                          itemBuilder: (_, i) => SizedBox(
                            width: 260,
                            child: LiveStationCard(station: rows[i]),
                          ),
                        ),
                      );
                    },
                  );
                }
                if (stations.isEmpty) {
                  return const EmptyState(
                    icon: Icons.radio,
                    title: 'No stations found',
                    message: 'Try another language, tag or country, or add favourites.',
                  );
                }
                return _station(stations[index - 2]);
              }, childCount: stations.isEmpty ? 3 : stations.length + 2),
            );
          },
        ),
      ],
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
            cacheWidth: 160,
            errorBuilder: (_, _, _) => Icon(radio ? Icons.radio : Icons.album),
          )
        : Icon(radio ? Icons.radio : Icons.album),
  );
}

class LiveStationCard extends ConsumerStatefulWidget {
  const LiveStationCard({super.key, required this.station});
  final Map<String, dynamic> station;
  @override
  ConsumerState<LiveStationCard> createState() => _LiveStationCardState();
}

class _LiveStationCardState extends ConsumerState<LiveStationCard>
    with WidgetsBindingObserver {
  Timer? _timer;
  HttpClient? _client;
  String _title = 'LIVE';
  bool _active = true, _probing = false;
  RadioStation? _station;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_probe());
    });
    _timer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(_probe()),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (!_active) _client?.close(force: true);
  }

  Future<void> _probe() async {
    if (!_active ||
        _probing ||
        !mounted ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    if (!rect.overlaps(Offset.zero & MediaQuery.sizeOf(context))) return;
    final viewport = RenderAbstractViewport.maybeOf(box) as RenderBox?;
    if (viewport != null &&
        !rect.overlaps(viewport.localToGlobal(Offset.zero) & viewport.size)) {
      return;
    }
    _probing = true;
    try {
      final api = ref.read(radioServiceProvider);
      await api.checkEnabled();
      if (!api.allowProbe(widget.station['id'] as String)) return;
      final station =
          _station ?? await api.station(widget.station['id'] as String);
      if (!mounted || !_active || station == null) return;
      _station = station;
      await api.checkEnabled();
      final client = _client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 5);
      final title = await readIcyTitle(
        client,
        Uri.parse(station.stream),
      ).timeout(const Duration(seconds: 8));
      if (mounted && title != null) setState(() => _title = title);
    } catch (_) {
      /* Missing ICY metadata is normal. */
    } finally {
      _client?.close(force: true);
      _client = null;
      _probing = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _client?.close(force: true);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: '${widget.station['name']}, live radio, $_title',
    button: true,
    child: Card(
      child: ListTile(
        title: Text(widget.station['name'] as String, maxLines: 1),
        subtitle: Text(_title, maxLines: 2),
        onTap: () => radioAction(context, () async {
          final s =
              _station ??
              await ref
                  .read(radioServiceProvider)
                  .station(widget.station['id'] as String);
          if (s != null && context.mounted) await playStation(context, ref, s);
        }),
      ),
    ),
  );
}

Future<String?> readIcyTitle(HttpClient client, Uri uri) async {
  if (!isHttps(uri.toString())) return null;
  final request = await client.getUrl(uri);
  request.followRedirects = false;
  request.headers.set('User-Agent', musicUserAgent);
  request.headers.set('Icy-MetaData', '1');
  final response = await request.close();
  final interval = int.tryParse(response.headers.value('icy-metaint') ?? '');
  if (response.statusCode != 200 ||
      interval == null ||
      interval <= 0 ||
      interval > 256000) {
    return null;
  }
  final bytes = <int>[];
  await for (final chunk in response) {
    bytes.addAll(chunk);
    if (bytes.length > interval) {
      final length = bytes[interval] * 16;
      if (length == 0) return null;
      if (bytes.length >= interval + 1 + length) {
        final metadata = utf8.decode(
          bytes.sublist(interval + 1, interval + 1 + length),
          allowMalformed: true,
        );
        return RegExp("StreamTitle='(.*?)';").firstMatch(metadata)?.group(1);
      }
    }
    if (bytes.length > 270000) return null;
  }
  return null;
}
