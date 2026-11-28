import 'dart:async';
import 'dart:typed_data';

import 'package:core360/features/media/media_thumbnails.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('LRU evicts by bytes, memory pressure clears retained data', () {
    final c = ThumbnailCache(maxBytes: 6);
    addTearDown(c.dispose);
    c.put('a', Uint8List(3));
    c.put('b', Uint8List(3));
    expect(c.get('a'), isNotNull);
    c.put('c', Uint8List(3));
    expect(c.get('b'), isNull);
    expect(c.bytes, 6);
    c.put('huge', Uint8List(7));
    expect(c.bytes, 6);
    c.didHaveMemoryPressure();
    expect(c.bytes, 0);
    expect(c.get('a'), isNull);
  });
  test(
    'cancelled pending request never reaches channel; newest tile wins',
    () async {
      final c = ThumbnailCache();
      addTearDown(c.dispose);
      final calls = <String>[];
      final gate = Completer<Uint8List?>();
      final s = ThumbnailScheduler(
        c,
        (uri, _, _) async {
          calls.add(uri);
          return calls.length == 1 ? gate.future : Uint8List(1);
        },
        (_) async {},
        concurrency: 1,
      );
      addTearDown(s.dispose);
      final first = s.request('first');
      await Future<void>.delayed(Duration.zero);
      final cancelled = s.request('offscreen');
      s.cancel(cancelled);
      final old = s.request('older');
      final visible = s.request('visible');
      gate.complete(Uint8List(1));
      await Future.wait([
        first.future,
        old.future,
        visible.future,
        cancelled.future,
      ]);
      expect(calls, ['first', 'visible', 'older']);
    },
  );
  test('warm scroll benchmark avoids repeated channel work (synthetic)', () async {
    var calls = 0;
    Future<Uint8List?> decode(String _, int size, int id) async {
      calls++;
      await Future<void>.delayed(const Duration(milliseconds: 2));
      return Uint8List(1024);
    }

    final clock = Stopwatch()..start();
    for (var i = 0; i < 100; i++) {
      await decode('tile', 320, i);
    }
    final before = clock.elapsedMilliseconds;
    calls = 0;
    clock.reset();
    final c = ThumbnailCache();
    addTearDown(c.dispose);
    final s = ThumbnailScheduler(c, decode, (_) async {});
    addTearDown(s.dispose);
    for (var i = 0; i < 100; i++) {
      await s.request('tile').future;
    }
    // ignore: avoid_print
    print(
      'Synthetic 100 tile visits: before ${before}ms / 100 calls; after ${clock.elapsedMilliseconds}ms / $calls calls; ${c.hits}% hits',
    );
    expect(calls, 1);
    expect(c.hits, 99);
  });
}
