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
  );
  final String id, name, title, artist, album, albumId, art;
  final MediaKind kind;
  final int added, duration;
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

  Future<List<DeviceMedia>> query(MediaKind kind) async {
    if (!await allowed(kind)) return [];
    final rows =
        await channel.invokeListMethod<Map<Object?, Object?>>('query', {
          'kind': kind.name,
        }) ??
        [];
    return rows.map(DeviceMedia.fromMap).toList();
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

  Future<Uint8List?> image(String uri, {bool full = false}) =>
      channel.invokeMethod<Uint8List>('image', {'uri': uri, 'full': full});
  Future<bool> delete(DeviceMedia item) async {
    if (await sdk() <= 28 && !await Permission.storage.request().isGranted) {
      return false;
    }
    return await channel.invokeMethod<bool>('delete', {'uri': item.id}) ??
        false;
  }

  Future<void> share(DeviceMedia item) =>
      channel.invokeMethod('share', {'uri': item.id});
}

final mediaLibraryProvider = Provider((ref) => MediaLibrary());
