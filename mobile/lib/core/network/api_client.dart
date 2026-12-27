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
      if (status == 401) return ApiException('Your session has ended. Please sign in again.', status: status);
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
          final outcome = await _refresh(request.headers['Authorization'] as String?);
          if (outcome.renewed) {
            request.extra['retried'] = true;
            final token = await tokens.accessToken();
            request.headers['Authorization'] = 'Bearer $token';
            try {
              return handler.resolve(await dio.fetch(request));
            } on DioException catch (e) {
              return handler.next(e);
            }
          }
          // Offline, rate limited or a server fault says nothing about the session: keep it and report that error instead.
          if (outcome.failure != null) return handler.next(outcome.failure!);
          await onSessionExpired();
        }
        handler.next(error);
      },
    ));
  }

  final Dio dio;
  final TokenStorage tokens;
  final Future<void> Function() onSessionExpired;
  Completer<_RefreshOutcome>? _refreshing;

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

  /// Replaces the tokens after a request that was sent with [rejected] got a 401.
  Future<_RefreshOutcome> _refresh(String? rejected) async {
    final inFlight = _refreshing;
    if (inFlight != null) return inFlight.future;
    final completer = _refreshing = Completer<_RefreshOutcome>();
    try {
      completer.complete(await _renew(rejected));
    } catch (e) {
      // Unreadable reply or storage fault: not proof that the session ended.
      completer.complete((renewed: false, failure: DioException(requestOptions: RequestOptions(path: _refreshPath), error: e)));
    } finally {
      _refreshing = null;
    }
    return completer.future;
  }

  Future<_RefreshOutcome> _renew(String? rejected) async {
    final access = await tokens.accessToken();
    if (access != null && rejected != 'Bearer $access') return (renewed: true, failure: null); // replaced meanwhile
    final refresh = await tokens.refreshToken();
    if (refresh == null) return (renewed: false, failure: null);
    try {
      final response = await dio.post(_refreshPath, data: {'refreshToken': refresh}, options: Options(extra: {'auth': false}));
      final data = (response.data as Map)['data'] as Map;
      await tokens.save(data['accessToken'] as String, data['refreshToken'] as String);
      return (renewed: true, failure: null);
    } on DioException catch (e) {
      if (e.response?.statusCode != 401) return (renewed: false, failure: e);
      // Refused – unless a password change stored new tokens while this request was under way.
      final current = await tokens.refreshToken();
      return (renewed: current != null && current != refresh, failure: null);
    }
  }

  static const _refreshPath = '/api/v1/auth/refresh';
}

/// [failure] is set when the server could not be asked; neither set means the server refused the session.
typedef _RefreshOutcome = ({bool renewed, DioException? failure});
