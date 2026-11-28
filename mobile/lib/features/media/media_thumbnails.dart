import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Encoded bytes only, in RAM. Flutter's decoded image cache has its own bound.
class ThumbnailCache with WidgetsBindingObserver {
  ThumbnailCache({this.maxBytes = 64 * 1024 * 1024}) {
    WidgetsBinding.instance.addObserver(this);
  }
  final int maxBytes;
  final _entries = <String, Uint8List>{};
  int bytes = 0, hits = 0, misses = 0;
  Uint8List? get(String key) {
    final value = _entries.remove(key);
    if (value == null) {
      misses++;
      return null;
    }
    hits++;
    _entries[key] = value;
    return value;
  }

  void put(String key, Uint8List value) {
    bytes -= _entries.remove(key)?.lengthInBytes ?? 0;
    if (value.lengthInBytes > maxBytes) return;
    _entries[key] = value;
    bytes += value.lengthInBytes;
    while (bytes > maxBytes) {
      bytes -= _entries.remove(_entries.keys.first)!.lengthInBytes;
    }
  }

  void clear() {
    _entries.clear();
    bytes = 0;
  }

  @override
  void didHaveMemoryPressure() {
    clear();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    clear();
  }
}

class ThumbnailRequest {
  ThumbnailRequest(this.id, this.uri, this.size);
  final int id, size;
  final String uri;
  final _result = Completer<Uint8List?>();
  Future<Uint8List?> get future => _result.future;
  bool cancelled = false, started = false;
}

/// New visible tiles take priority over older queued work. Disposed tiles cancel
/// both pending Dart work and native CancellationSignals. No disk persistence.
class ThumbnailScheduler {
  ThumbnailScheduler(
    this.cache,
    this.load,
    this.cancelNative, {
    this.concurrency = 4,
  });
  final ThumbnailCache cache;
  final Future<Uint8List?> Function(String, int, int) load;
  final Future<void> Function(int) cancelNative;
  final int concurrency;
  final _pending = <ThumbnailRequest>[];
  final _active = <ThumbnailRequest>{};
  static int _next = 0;
  int _running = 0, _completed = 0;
  final _clock = Stopwatch()..start();
  bool _disposed = false;
  ThumbnailRequest request(String uri, {int size = 320}) {
    final r = ThumbnailRequest(++_next, uri, size);
    final bytes = cache.get('$uri@$size');
    if (bytes != null || uri.isEmpty || _disposed) {
      r._result.complete(bytes);
      return r;
    }
    _pending.add(r);
    scheduleMicrotask(_pump);
    return r;
  }

  void cancel(ThumbnailRequest r) {
    r.cancelled = true;
    _pending.remove(r);
    if (!r._result.isCompleted) r._result.complete(null);
    if (r.started) unawaited(cancelNative(r.id).catchError((Object _) {}));
  }

  void _pump() {
    while (!_disposed && _running < concurrency && _pending.isNotEmpty) {
      final r = _pending.removeLast();
      if (r.cancelled) continue;
      _running++;
      r.started = true;
      _active.add(r);
      unawaited(_run(r));
    }
  }

  Future<void> _run(ThumbnailRequest r) async {
    try {
      final bytes = await load(r.uri, r.size, r.id);
      if (!r.cancelled) {
        if (bytes != null) cache.put('${r.uri}@${r.size}', bytes);
        r._result.complete(bytes);
        _completed++;
        if (kDebugMode && _completed % 50 == 0) {
          final rate =
              _completed * 1000 / _clock.elapsedMilliseconds.clamp(1, 1 << 32);
          final hit =
              cache.hits / (cache.hits + cache.misses).clamp(1, 1 << 32);
          debugPrint(
            'Media thumbnails: ${rate.toStringAsFixed(1)}/s; cache ${(hit * 100).toStringAsFixed(1)}%',
          );
        }
      }
    } catch (_) {
      if (!r._result.isCompleted) r._result.complete(null);
    } finally {
      _running--;
      _active.remove(r);
      _pump();
    }
  }

  void dispose() {
    _disposed = true;
    for (final r in [..._pending, ..._active]) {
      cancel(r);
    }
  }
}
