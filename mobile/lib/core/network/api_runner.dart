import 'package:dio/dio.dart';

import '../db/local_store.dart';
import '../domain/api_workspace.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';

final class ApiRunResult {
  const ApiRunResult({this.statusCode, required this.durationMs, this.headers = const [], this.body = '', this.error, this.sizeBytes = 0});

  final int? statusCode;
  final int durationMs;
  final List<(String, String)> headers;
  final String body;
  final String? error;
  final int sizeBytes;
}

/// Sends API-workspace requests from the device. Only called from an explicit user action – nothing here schedules or
/// repeats requests. Responses are returned as text; nothing received is executed.
class ApiRunner {
  ApiRunner([Dio? dio])
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 30),
              sendTimeout: const Duration(seconds: 30),
              responseType: ResponseType.plain,
              validateStatus: (_) => true,
              followRedirects: true,
              maxRedirects: 5,
            ));

  final Dio _dio;

  static const maxBodyChars = 200000;
  static const historyBodyChars = 20000;
  static const historyPerRequest = 30;

  Future<ApiRunResult> send(ResolvedRequest r) async {
    final uri = Uri.tryParse(r.url);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https') || uri.host.isEmpty) {
      return const ApiRunResult(durationMs: 0, error: 'The URL is not a valid http(s) address – check its variables.');
    }
    final watch = Stopwatch()..start();
    try {
      final res = await _dio.requestUri<String>(
        uri,
        data: r.body,
        options: Options(method: r.method, headers: {for (final (k, v) in r.headers) k: v}, responseType: ResponseType.plain),
      );
      watch.stop();
      final body = res.data ?? '';
      return ApiRunResult(
        statusCode: res.statusCode,
        durationMs: watch.elapsedMilliseconds,
        headers: [for (final e in res.headers.map.entries) (e.key, e.value.join(', '))],
        body: body.length > maxBodyChars ? '${body.substring(0, maxBodyChars)}\n… (truncated)' : body,
        sizeBytes: body.length,
      );
    } on DioException catch (e) {
      watch.stop();
      return ApiRunResult(durationMs: watch.elapsedMilliseconds, error: '${e.type.name}: ${e.message ?? 'request failed'}');
    }
  }

  /// Stores a run in the device-only history with secrets masked, keeping the latest [historyPerRequest] per request.
  static Future<void> record(LocalStore store, Json request, String? environmentId, ResolvedRequest sent, ApiRunResult result, List<String> secrets) async {
    final body = maskSecrets(result.body, secrets);
    await store.save(EntityType.apiRequestRun, {
      'requestId': request['id'],
      'collectionId': request['collectionId'],
      'environmentId': environmentId,
      'method': sent.method,
      'url': maskSecrets(sent.url, secrets),
      'requestHeaders': [for (final (k, v) in maskHeaders(sent.headers, secrets)) '$k: $v'].join('\n'),
      'statusCode': result.statusCode,
      'durationMs': result.durationMs,
      'sizeBytes': result.sizeBytes,
      'responseHeaders': [for (final (k, v) in maskHeaders(result.headers, secrets)) '$k: $v'].join('\n'),
      'responseBody': body.length > historyBodyChars ? '${body.substring(0, historyBodyChars)}\n… (truncated in history)' : body,
      'error': result.error == null ? null : maskSecrets(result.error!, secrets),
      'ranAtUtc': AppTime.isoUtc(AppTime.nowUtc()),
    });
    final runs = (await store.all(EntityType.apiRequestRun)).where((x) => x['requestId'] == request['id']).toList()
      ..sort((a, b) => (b['ranAtUtc'] as String? ?? '').compareTo(a['ranAtUtc'] as String? ?? ''));
    for (final old in runs.skip(historyPerRequest)) {
      await store.remove(EntityType.apiRequestRun, old['id'] as String);
    }
  }
}
