import 'dart:async';

import 'package:dio/dio.dart';

import '../auth/token_storage.dart';

/// Error with the server's standard envelope decoded.
class ApiException implements Exception {
  ApiException(this.message, {this.code, this.status, this.details = const {}});

  final String message;
  final String? code;
  final int? status;
  final Map<String, List<String>> details;

  bool get isNetwork => status == null;

  bool get isUnauthorized => status == 401;

  /// First validation message for [field], if any.
  String? fieldError(String field) => details[field]?.firstOrNull;

  @override
  String toString() => message;

  static ApiException from(Object error) {
    if (error is ApiException) return error;
    if (error is DioException) {
      final status = error.response?.statusCode;
      final data = error.response?.data;
      if (data is Map && data['error'] is Map) {
        final e = data['error'] as Map;
        final details = <String, List<String>>{};
        if (e['details'] is Map) {
          (e['details'] as Map).forEach((k, v) => details['$k'] = (v as List).map((x) => '$x').toList());
        }
        return ApiException('${e['message'] ?? 'Request failed'}', code: e['code'] as String?, status: status, details: details);
      }
      if (status == 429) return ApiException('Too many requests. Please wait a moment.', status: status);
      if (status != null) return ApiException('Server error ($status).', status: status);
      return ApiException('Cannot reach the server. You can keep working offline.');
    }
    return ApiException('$error');
  }
}

/// HTTP client for the Core360 API. Adds the bearer token, unwraps the response envelope and transparently
/// refreshes an expired access token once (concurrent requests share a single refresh).
class ApiClient {
  ApiClient({required String baseUrl, required this.tokens, required this.onSessionExpired})
      : dio = Dio(BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 30),
          contentType: 'application/json',
        )) {
    dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) async {
        if (options.extra['auth'] != false) {
          final token = await tokens.accessToken();
          if (token != null) options.headers['Authorization'] = 'Bearer $token';
        }
        handler.next(options);
      },
      onError: (error, handler) async {
        final request = error.requestOptions;
        if (error.response?.statusCode == 401 && request.extra['auth'] != false && request.extra['retried'] != true) {
          if (await _refresh()) {
            request.extra['retried'] = true;
            final token = await tokens.accessToken();
            request.headers['Authorization'] = 'Bearer $token';
            try {
              return handler.resolve(await dio.fetch(request));
            } on DioException catch (e) {
              return handler.next(e);
            }
          }
          await onSessionExpired();
        }
        handler.next(error);
      },
    ));
  }

  final Dio dio;
  final TokenStorage tokens;
  final Future<void> Function() onSessionExpired;
  Completer<bool>? _refreshing;

  Future<dynamic> get(String path, {Map<String, dynamic>? query}) => _send(() => dio.get(path, queryParameters: query));

  Future<dynamic> post(String path, Object? body, {bool auth = true}) =>
      _send(() => dio.post(path, data: body, options: Options(extra: {'auth': auth})));

  Future<dynamic> put(String path, Object? body) => _send(() => dio.put(path, data: body));

  Future<dynamic> _send(Future<Response<dynamic>> Function() call) async {
    try {
      final response = await call();
      final body = response.data;
      return body is Map && body.containsKey('success') ? body['data'] : body;
    } catch (e) {
      throw ApiException.from(e);
    }
  }

  Future<bool> _refresh() async {
    final inFlight = _refreshing;
    if (inFlight != null) return inFlight.future;
    final completer = _refreshing = Completer<bool>();
    try {
      final refresh = await tokens.refreshToken();
      if (refresh == null) {
        completer.complete(false);
      } else {
        final response = await dio.post('/api/v1/auth/refresh', data: {'refreshToken': refresh}, options: Options(extra: {'auth': false}));
        final data = (response.data as Map)['data'] as Map;
        await tokens.save(data['accessToken'] as String, data['refreshToken'] as String);
        completer.complete(true);
      }
    } catch (_) {
      completer.complete(false);
    } finally {
      _refreshing = null;
    }
    return completer.future;
  }
}
