import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

enum MediaKind { photos, videos, music }

class DeviceMedia {
  const DeviceMedia({
    required this.id,
    required this.kind,
    required this.name,
    required this.title,
    this.artist = '',
    this.album = '',
    this.albumId = '',
    this.art = '',
    this.added = 0,
    this.duration = 0,
    this.size = 0,
    this.folderId = '',
    this.folderName = '',
  });
  factory DeviceMedia.fromMap(Map<Object?, Object?> m) => DeviceMedia(
    id: m['id'] as String,
    kind: MediaKind.values.byName(m['kind'] as String),
    name: m['name'] as String,
    title: m['title'] as String,
    artist: m['artist'] as String? ?? '',
    album: m['album'] as String? ?? '',
    albumId: m['albumId'] as String? ?? '',
    art: m['art'] as String? ?? '',
    added: m['added'] as int? ?? 0,
    duration: m['duration'] as int? ?? 0,
    size: m['size'] as int? ?? 0,
    folderId: m['folderId'] as String? ?? '',
    folderName: m['folderName'] as String? ?? '',
  );
  final String id, name, title, artist, album, albumId, art;
  final String folderId, folderName;
  final MediaKind kind;
  final int added, duration, size;
  String get date =>
      DateTime.fromMillisecondsSinceEpoch(added * 1000)
          .toLocal()
          .toIso8601String()
          .substring(0, 10);
}

String mediaTime(Duration duration) {
  final seconds = duration.inSeconds.clamp(0, 1 << 32);
  return '${seconds ~/ 3600 > 0 ? '${seconds ~/ 3600}:' : ''}${seconds ~/ 3600 > 0 ? (seconds ~/ 60 % 60).toString().padLeft(2, '0') : seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

String mediaSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(value < 10 ? 1 : 0)} ${units[unit]}';
}

enum MediaSort {
  newest('Newest first'),
  oldest('Oldest first'),
  nameAsc('Name A–Z'),
  nameDesc('Name Z–A'),
  longest('Longest'),
  shortest('Shortest'),
  largest('Largest'),
  smallest('Smallest'),
  artist('Artist A–Z'),
  album('Album A–Z');

  const MediaSort(this.label);
  final String label;
  String labelFor(MediaKind kind) =>
      kind == MediaKind.music ? label.replaceFirst('Name', 'Title') : label;
  static List<MediaSort> optionsFor(MediaKind kind) => [
    newest,
    oldest,
    nameAsc,
    nameDesc,
    if (kind == MediaKind.music) ...[artist, album],
    if (kind != MediaKind.photos) ...[longest, shortest],
    largest,
    smallest,
  ];
}

/// Stable sort; ties fall back to newest first, then title, so the order never jitters on refresh.
List<DeviceMedia> sortMedia(List<DeviceMedia> items, MediaSort sort) {
  int byName(DeviceMedia a, DeviceMedia b) =>
      a.title.toLowerCase().compareTo(b.title.toLowerCase());
  int fallback(DeviceMedia a, DeviceMedia b) {
    final date = b.added.compareTo(a.added);
    return date != 0 ? date : byName(a, b);
  }

  int Function(DeviceMedia, DeviceMedia) primary = switch (sort) {
    MediaSort.artist => (a, b) {
      final n = a.artist.toLowerCase().compareTo(b.artist.toLowerCase());
      return n != 0 ? n : byName(a, b);
    },
    MediaSort.album => (a, b) {
      final n = a.album.toLowerCase().compareTo(b.album.toLowerCase());
      return n != 0 ? n : byName(a, b);
    },
    MediaSort.newest => (a, b) => b.added.compareTo(a.added),
    MediaSort.oldest => (a, b) => a.added.compareTo(b.added),
    MediaSort.nameAsc => byName,
    MediaSort.nameDesc => (a, b) => byName(b, a),
    MediaSort.longest => (a, b) => b.duration.compareTo(a.duration),
    MediaSort.shortest => (a, b) => a.duration.compareTo(b.duration),
    MediaSort.largest => (a, b) => b.size.compareTo(a.size),
    MediaSort.smallest => (a, b) => a.size.compareTo(b.size),
  };
  return [...items]..sort((a, b) {
    final result = primary(a, b);
    return result != 0 ? result : fallback(a, b);
  });
}

class MediaFolder {
  const MediaFolder(this.id, this.name, this.items);
  final String id, name;
  final List<DeviceMedia> items;
  int get size => items.fold(0, (sum, m) => sum + m.size);
}

/// Groups by MediaStore bucket (the containing folder), folders sorted by name.
List<MediaFolder> mediaFolders(
  List<DeviceMedia> items, {
  required String unnamed,
}) {
  final groups = <String, List<DeviceMedia>>{};
  for (final m in items) {
    (groups[m.kind == MediaKind.music ? m.folderId : m.albumId] ??= []).add(m);
  }
  return groups.entries.map((entry) {
    final first = entry.value.first;
    final name = first.kind == MediaKind.music ? first.folderName : first.album;
    return MediaFolder(entry.key, name.isEmpty ? unnamed : name, entry.value);
  }).toList()..sort(
    (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
  );
}

Permission mediaPermission(MediaKind kind, int sdk) => sdk < 33
    ? Permission.storage
    : switch (kind) {
        MediaKind.photos => Permission.photos,
        MediaKind.videos => Permission.videos,
        MediaKind.music => Permission.audio,
      };

class MediaLibrary {
  static const channel = MethodChannel('core360/media');
  Future<int> sdk() async => await channel.invokeMethod<int>('sdk') ?? 24;
  Future<bool> allowed(MediaKind kind) async {
    final status = await mediaPermission(kind, await sdk()).status;
    return status.isGranted || status.isLimited;
  }

  Future<bool> request(MediaKind kind) async {
    final status = await mediaPermission(kind, await sdk()).request();
    return status.isGranted || status.isLimited;
  }

  Future<List<DeviceMedia>> _page(MediaKind kind, int offset, int limit) async {
    if (!await allowed(kind)) return [];
    final rows =
        await channel.invokeListMethod<Map<Object?, Object?>>('query', {
          'kind': kind.name,
          'offset': offset,
          'limit': limit,
        }) ??
        [];
    return rows.map(DeviceMedia.fromMap).toList();
  }

  final _snapshots = <MediaKind, List<DeviceMedia>>{};
  final _versions = <MediaKind, String>{};
  Future<String?> signature(MediaKind kind) =>
      channel.invokeMethod<String>('signature', {'kind': kind.name});
  void invalidate(MediaKind kind) {
    _snapshots.remove(kind);
    _versions.remove(kind);
  }

  Future<List<DeviceMedia>> query(MediaKind kind) async {
    final all = <DeviceMedia>[];
    await for (final page in pages(kind)) {
      all.addAll(page);
    }
    return all;
  }

  Stream<List<DeviceMedia>> pages(MediaKind kind, {int pageSize = 120}) async* {
    final clock = Stopwatch()..start();
    if (!await allowed(kind)) {
      invalidate(kind);
      return;
    }
    final version = await signature(kind);
    if (version != null &&
        version == _versions[kind] &&
        _snapshots.containsKey(kind)) {
      yield _snapshots[kind]!;
      return;
    }
    final all = <DeviceMedia>[];
    for (var offset = 0; ; offset += pageSize) {
      final page = await _page(kind, offset, pageSize);
      if (offset == 0 && kDebugMode) {
        debugPrint(
          'Media first page: ${clock.elapsedMilliseconds} ms (${page.length} rows)',
        );
      }
      all.addAll(page);
      yield page;
      if (page.length < pageSize) break;
    }
    // Do not cache an inconsistent snapshot if MediaStore changed while paging.
    if (version != null && await signature(kind) == version) {
      _versions[kind] = version;
      _snapshots[kind] = all;
    }
  }

  // Global search never prompts for access; only already granted collections are queried.
  Future<List<DeviceMedia>> search(String term) async {
    if (term.trim().length < 2) return [];
    final matches = <DeviceMedia>[];
    for (final kind in MediaKind.values) {
      try {
        matches.addAll(
          (await query(kind))
              .where(
                (m) => m.name.toLowerCase().contains(term.trim().toLowerCase()),
              )
              .take(30),
        );
      } on PlatformException {
        /* A revoked collection must not break global search. */
      }
    }
    return matches;
  }

  Future<Uint8List?> thumbnail(String uri, int size, int requestId) =>
      channel.invokeMethod<Uint8List>('image', {
        'uri': uri,
        'size': size,
        'requestId': requestId,
        'full': false,
      });
  Future<Uint8List?> image(String uri, {bool full = false}) =>
      channel.invokeMethod<Uint8List>('image', {'uri': uri, 'full': full});
  Future<bool> delete(DeviceMedia item) async {
    if (await sdk() <= 28 && !await Permission.storage.request().isGranted) {
      return false;
    }
    final deleted =
        await channel.invokeMethod<bool>('delete', {'uri': item.id}) ?? false;
    if (deleted) invalidate(item.kind);
    return deleted;
  }

  Future<void> share(DeviceMedia item) =>
      channel.invokeMethod('share', {'uri': item.id});
}

final mediaLibraryProvider = Provider((ref) => MediaLibrary());
