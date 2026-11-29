import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/app_database.dart';
import '../../core/providers.dart';

const musicUserAgent = 'Core360/0.11.0';

Future<List<String>> radioServerNames() async {
  final addresses = await InternetAddress.lookup('all.api.radio-browser.info')
      .timeout(const Duration(seconds: 8));
  final names = await Future.wait(
    addresses.map((address) async {
      try {
        return (await address.reverse().timeout(const Duration(seconds: 5)))
            .host;
      } catch (_) {
        return '';
      }
    }),
  );
  return names
      .where((name) => name.endsWith('.api.radio-browser.info'))
      .toSet()
      .toList();
}

bool isHttps(String? value) {
  final uri = Uri.tryParse(value ?? '');
  return uri?.scheme == 'https' && uri!.host.isNotEmpty && uri.userInfo.isEmpty;
}

class RadioException implements Exception {
  const RadioException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

/// Small, injectable transport. No cookies, account headers or persistent cache.
abstract class RadioTransport {
  Future<Object?> get(Uri uri, {Map<String, String> headers = const {}});
  void close();
}

class HttpsRadioTransport implements RadioTransport {
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  @override
  Future<Object?> get(Uri uri, {Map<String, String> headers = const {}}) async {
    for (var redirect = 0; redirect < 5; redirect++) {
      if (!isHttps(uri.toString())) {
        throw const RadioException('HTTPS required');
      }
      final request = await _client
          .getUrl(uri)
          .timeout(const Duration(seconds: 8));
      request.followRedirects = false;
      request.headers.set(HttpHeaders.userAgentHeader, musicUserAgent);
      headers.forEach(request.headers.set);
      final response = await request.close().timeout(
        const Duration(seconds: 8),
      );
      if (response.isRedirect) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        await response.drain<void>();
        if (location == null) break;
        uri = uri.resolve(location);
        continue;
      }
      if (response.statusCode != 200) {
        await response.drain<void>();
        throw RadioException(
          'Service unavailable. Try again.',
          statusCode: response.statusCode,
        );
      }
      return jsonDecode(
        await utf8.decoder
            .bind(response)
            .join()
            .timeout(const Duration(seconds: 10)),
      );
    }
    throw const RadioException('Service unavailable. Try again.');
  }

  @override
  void close() => _client.close(force: true);
}

final radioEnabledProvider = StreamProvider<bool>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.keyValues)
        ..where((p) => p.key.equals('media.radioEnabled')))
      .watchSingleOrNull()
      .map((p) => p?.value == 'true');
});

final radioServiceProvider = Provider<RadioService>((ref) {
  final service = RadioService(
    ref.watch(databaseProvider),
    HttpsRadioTransport(),
  );
  ref.onDispose(service.close);
  return service;
});

List<Map<String, dynamic>> musicRows(Object? json) =>
    (json is List ? json : const [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();

class RadioStation {
  RadioStation.fromJson(Map<String, dynamic> j)
    : id = j['stationuuid'] as String? ?? '',
      name = j['name'] as String? ?? '',
      stream = (j['url_resolved'] as String?)?.isNotEmpty == true
          ? j['url_resolved'] as String
          : j['url'] as String? ?? '',
      logo = isHttps(j['favicon'] as String?) ? j['favicon'] as String : '',
      homepage = isHttps(j['homepage'] as String?)
          ? j['homepage'] as String
          : '',
      country = j['countrycode'] as String? ?? '',
      ok = j['lastcheckok'] == 1,
      bitrate = (j['bitrate'] as num?)?.toInt() ?? 0;
  final String id, name, stream, logo, homepage, country;
  final bool ok;
  final int bitrate;
  bool get playable => id.isNotEmpty && ok && isHttps(stream);
  MediaItem get item => MediaItem(
    id: 'radio:$id',
    title: name,
    artist: name,
    artUri: logo.isEmpty ? null : Uri.parse(logo),
    artHeaders: const {'User-Agent': musicUserAgent},
    isLive: true,
    extras: {
      'source': 'radio',
      'url': stream,
      'homepage': homepage,
      'stationId': id,
    },
  );
}

class RadioService {
  RadioService(
    this.db,
    this.transport, {
    this.discoverRadioNames = radioServerNames,
    Random? random,
  }) : random = random ?? Random();
  final AppDatabase db;
  final RadioTransport transport;
  final Random random;
  final Future<List<String>> Function() discoverRadioNames;
  final _lastProbe = <String, DateTime>{};
  bool allowProbe(String id, {DateTime? now}) {
    final at = now ?? DateTime.now();
    if (_lastProbe[id] != null &&
        at.difference(_lastProbe[id]!) < const Duration(seconds: 30)) {
      return false;
    }
    _lastProbe[id] = at;
    return true;
  }

  List<String> _radioHosts = [];
  int hiddenHttpIndia = 0;
  bool _closed = false;
  Future<void> checkEnabled() async {
    final enabled = await db.getValue('media.radioEnabled') == 'true';
    if (_closed || !enabled) {
      throw const RadioException('Live radio is off');
    }
  }

  Future<Object?> _get(Uri uri) async {
    await checkEnabled();
    return transport.get(uri, headers: {'User-Agent': musicUserAgent});
  }

  Future<Object?> _fallback(
    List<String> hosts,
    String path,
    Map<String, String> query,
  ) async {
    for (final host in [...hosts]) {
      try {
        final result = await _get(
          Uri.parse(host).replace(path: path, queryParameters: query),
        );
        hosts.remove(host);
        hosts.insert(0, host);
        return result;
      } on RadioException catch (e) {
        if (e.message == 'Live radio is off') rethrow;
      } catch (_) {
        /* Try the next discovered server. */
      }
    }
    throw const RadioException(
      "You're offline or the service is unavailable. Try again.",
    );
  }

  Future<void> discoverRadio() async {
    if (_radioHosts.isNotEmpty) return;
    List<Map<String, dynamic>> rows;
    try {
      rows = musicRows(
        await _get(Uri.https('all.api.radio-browser.info', '/json/servers')),
      );
    } catch (_) {
      await checkEnabled();
      try {
        rows = [
          for (final name in await discoverRadioNames()) {'name': name},
        ];
      } catch (_) {
        throw const RadioException(
          "You're offline or the service is unavailable. Try again.",
        );
      }
    }
    _radioHosts =
        rows
            .map((r) => r['name'])
            .whereType<String>()
            .where((s) => s.endsWith('.api.radio-browser.info'))
            .map((s) => 'https://$s')
            .toSet()
            .toList()
          ..shuffle(random);
  }

  static Map<String, String> radioQuery({
    String country = 'IN',
    String language = '',
    String tag = '',
    String name = '',
  }) => {
    if (country.isNotEmpty) 'countrycode': country,
    if (language.isNotEmpty) 'language': language.toLowerCase(),
    if (tag.isNotEmpty) 'tag': tag,
    if (name.isNotEmpty) 'name': name,
    'hidebroken': 'true',
    'order': 'votes',
    'reverse': 'true',
    'limit': '1000',
  };
  Future<List<RadioStation>> stations({
    String country = 'IN',
    String language = '',
    String tag = '',
    String name = '',
    bool lowBitrate = false,
  }) async {
    await checkEnabled();
    await discoverRadio();
    final json = await _fallback(
      _radioHosts,
      '/json/stations/search',
      radioQuery(country: country, language: language, tag: tag, name: name),
    );
    final all = musicRows(json).map(RadioStation.fromJson).toList();
    hiddenHttpIndia = all
        .where((s) => s.country == 'IN' && s.ok && !isHttps(s.stream))
        .length;
    if (kDebugMode && country == 'IN') {
      debugPrint(
        'Core360 radio: $hiddenHttpIndia Indian HTTP-only stations hidden',
      );
    }
    final result = all.where((s) => s.playable).toList();
    if (lowBitrate) {
      result.sort(
        (a, b) => (a.bitrate == 0 ? 9999 : a.bitrate).compareTo(
          b.bitrate == 0 ? 9999 : b.bitrate,
        ),
      );
    }
    return result;
  }

  Future<RadioStation?> station(String id) async {
    await discoverRadio();
    final rows = musicRows(
      await _fallback(
        _radioHosts,
        '/json/stations/byuuid/${Uri.encodeComponent(id)}',
        {},
      ),
    );
    return rows.map(RadioStation.fromJson).where((s) => s.playable).firstOrNull;
  }

  Future<void> click(String id) async {
    await discoverRadio();
    await _fallback(_radioHosts, '/json/url/${Uri.encodeComponent(id)}', {});
  }

  void close() {
    _closed = true;
    transport.close();
  }
}

/// Device-only preferences; never sent to the service or placed in sync/outbox.
class RadioFavourites {
  RadioFavourites(this.db);
  final AppDatabase db;
  Future<List<Map<String, dynamic>>> stations({bool recent = false}) async =>
      musicRows(
        jsonDecode(
          await db.getValue(
                recent ? 'media.radioRecent' : 'media.radioFavourites',
              ) ??
              '[]',
        ),
      );
  Future<void> saveStation(RadioStation station, {bool recent = false}) async {
    final rows = await stations(recent: recent);
    final exists = rows.any((s) => s['id'] == station.id);
    rows.removeWhere((s) => s['id'] == station.id);
    if (recent || !exists) {
      rows.insert(0, {
        'id': station.id,
        'name': station.name,
        'logo': station.logo,
      });
    }
    await db.setValue(
      recent ? 'media.radioRecent' : 'media.radioFavourites',
      jsonEncode(rows.take(50).toList()),
    );
  }
}
