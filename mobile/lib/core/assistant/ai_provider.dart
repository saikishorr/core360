import 'dart:convert';

import 'package:dio/dio.dart';

import '../auth/token_storage.dart';
import '../db/local_store.dart';
import '../domain/secrets.dart';
import '../utils/json.dart';

enum AiProviderKind {
  off('On this phone only'),
  claude('Claude (Anthropic)'),
  compatible('Other or local model');

  const AiProviderKind(this.label);

  final String label;
}

/// What may be sent to an external model. Every area is off until the user switches it on.
enum AiArea {
  tasks('Tasks, events and shifts', 'Titles, dates and status of open tasks and the coming week.'),
  goals('Goals and habits', 'Goal titles, dates, milestones and habit consistency.'),
  finance('Money totals', 'Income, spending per category and safe-to-spend. No accounts, merchants or single transactions.'),
  career('Career and learning', 'Skills, learning topics, study time and application stages. No salaries.'),
  projects('Projects and incidents', 'Project names, open tasks, bugs and incidents. No server addresses.'),
  health('Sleep and workouts', 'Average sleep and number of workouts.'),
  notes('Notes and journal', 'Text of your latest notes, journal and "What I learned" entries.');

  const AiArea(this.label, this.description);

  final String label;
  final String description;
}

final class AiSettings {
  const AiSettings({this.provider = AiProviderKind.off, this.claudeModel = defaultClaudeModel, this.model = '', this.baseUrl = '', this.effort = 'medium', this.areas = const {}, this.askBeforeSending = true});

  static const key = 'assistant.settings';
  static const defaultClaudeModel = 'claude-opus-5-6';
  static const claudeModels = {'claude-opus-5-6': 'Claude Opus 5.6', 'claude-sonnet-5-6': 'Claude Sonnet 5.6', 'claude-haiku-5-5': 'Claude Haiku 5.5', 'claude-fable-5-2': 'Claude Fable 5.2'};
  static const efforts = ['low', 'medium', 'high'];

  final AiProviderKind provider;
  final String claudeModel;

  /// Model name and address of the OpenAI-compatible server.
  final String model;
  final String baseUrl;
  final String effort;
  final Set<AiArea> areas;

  /// Show exactly what will be sent and wait for confirmation, every time.
  final bool askBeforeSending;

  String get activeModel => provider == AiProviderKind.claude ? claudeModel : model;

  /// Host the data goes to, for the confirmation.
  String get destination => provider == AiProviderKind.claude ? 'api.anthropic.com' : Uri.tryParse(baseUrl)?.host ?? '';

  AiSettings copyWith({AiProviderKind? provider, String? claudeModel, String? model, String? baseUrl, String? effort, Set<AiArea>? areas, bool? askBeforeSending}) => AiSettings(
        provider: provider ?? this.provider,
        claudeModel: claudeModel ?? this.claudeModel,
        model: model ?? this.model,
        baseUrl: baseUrl ?? this.baseUrl,
        effort: effort ?? this.effort,
        areas: areas ?? this.areas,
        askBeforeSending: askBeforeSending ?? this.askBeforeSending,
      );

  factory AiSettings.decode(String? raw) {
    final j = raw == null ? const <String, dynamic>{} : jsonDecodeSafe(raw);
    final areas = AiArea.values.asNameMap();
    return AiSettings(
      provider: AiProviderKind.values.asNameMap()[j['provider']] ?? AiProviderKind.off,
      claudeModel: j['claudeModel'] as String? ?? defaultClaudeModel,
      model: j['model'] as String? ?? '',
      baseUrl: j['baseUrl'] as String? ?? '',
      effort: efforts.contains(j['effort']) ? j['effort'] as String : 'medium',
      areas: {for (final a in (j['areas'] as List?) ?? const []) ?areas[a]},
      askBeforeSending: j['ask'] != false,
    );
  }

  /// Never contains the API key.
  String encode() => jsonEncode({'provider': provider.name, 'claudeModel': claudeModel, 'model': model, 'baseUrl': baseUrl, 'effort': effort, 'areas': [for (final a in areas) a.name], 'ask': askBeforeSending});
}

/// API keys live in the platform keystore, one per provider.
abstract final class AiKeys {
  static String _name(AiProviderKind p) => 'ai_key_${p.name}';

  static Future<String?> read(SecureStore s, AiProviderKind p) => s.read(_name(p));

  static Future<void> write(SecureStore s, AiProviderKind p, String key) => key.trim().isEmpty ? s.delete(_name(p)) : s.write(_name(p), key.trim());

  static Future<void> clear(SecureStore s) async {
    for (final p in AiProviderKind.values) {
      await s.delete(_name(p));
    }
  }
}

/// Null when [url] may be used as a model server: https anywhere, plain http only on this device or a private network.
String? modelUrlError(String? url) {
  final uri = Uri.tryParse((url ?? '').trim());
  if (uri == null || uri.host.isEmpty || !uri.hasScheme) return 'Enter the full address, e.g. http://192.168.1.10:11434/v1';
  if (uri.userInfo.isNotEmpty) return 'Leave user names and passwords out of the address';
  if (uri.scheme == 'https') return null;
  final private = uri.host == 'localhost' || RegExp(r'^(127\.|10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)[\d.]+$').hasMatch(uri.host);
  return uri.scheme == 'http' && private ? null : 'Use https:// unless the model runs on your own network';
}

typedef AiTurn = ({bool user, String text});
typedef AiReply = ({String text, String model, int inputTokens, int outputTokens, bool cutOff});

/// A failure the user can act on. The message never contains the key or the request.
final class AiException implements Exception {
  const AiException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Sends one question to the configured model. Only called after the user pressed send; nothing is sent in the background.
class AiClient {
  AiClient([Dio? dio])
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              sendTimeout: const Duration(seconds: 60),
              receiveTimeout: const Duration(minutes: 5),
            ));

  final Dio _dio;

  static const maxTokens = 16000;

  Future<AiReply> ask(AiSettings settings, String? key, {required String system, required List<AiTurn> turns}) => switch (settings.provider) {
        AiProviderKind.off => throw const AiException('No model is set up.'),
        AiProviderKind.claude => _claude(settings, key, system, turns),
        AiProviderKind.compatible => _compatible(settings, key, system, turns),
      };

  static Map<String, String> _claudeHeaders(String? key) {
    if (key == null || key.isEmpty) throw const AiException('Add your Claude API key in the assistant settings.');
    return {'x-api-key': key, 'anthropic-version': '2026-10-21'};
  }

  Future<AiReply> _claude(AiSettings settings, String? key, String system, List<AiTurn> turns) async {
    // If a safety check declines a request, the API can answer it with a suitable other model instead. Haiku has no such option.
    final fallback = !settings.claudeModel.contains('haiku');
    final j = await _send('POST', 'https://api.anthropic.com/v1/messages', {
      ..._claudeHeaders(key),
      if (fallback) 'anthropic-beta': 'server-side-fallback-2026-07-01',
    }, {
      'model': settings.claudeModel,
      'max_tokens': maxTokens,
      'system': system,
      'output_config': {'effort': settings.effort},
      if (fallback) 'fallbacks': 'default',
      'messages': [for (final t in turns) {'role': t.user ? 'user' : 'assistant', 'content': t.text}],
    });
    final stop = j['stop_reason'];
    if (stop == 'refusal') throw const AiException('The model declined to answer this question.');
    final content = j['content'];
    final text = content is List ? [for (final b in content) if (b is Map && b['type'] == 'text') b['text'] as String? ?? ''].join('\n').trim() : '';
    if (text.isEmpty) throw AiException(stop == 'max_tokens' ? 'The answer was too long. Ask for something shorter.' : 'The model sent no answer. Try again.');
    final usage = j['usage'] is Map ? (j['usage'] as Map).cast<String, dynamic>() : const <String, dynamic>{};
    return (text: text, model: j['model'] as String? ?? settings.claudeModel, inputTokens: usage.integer('input_tokens'), outputTokens: usage.integer('output_tokens'), cutOff: stop == 'max_tokens' || stop == 'model_context_window_exceeded');
  }

  Future<AiReply> _compatible(AiSettings settings, String? key, String system, List<AiTurn> turns) async {
    if (settings.model.trim().isEmpty) throw const AiException('Enter the model name in the assistant settings.');
    final j = await _send('POST', '${_base(settings)}/chat/completions', _bearer(key), {
      'model': settings.model.trim(),
      'messages': [
        {'role': 'system', 'content': system},
        for (final t in turns) {'role': t.user ? 'user' : 'assistant', 'content': t.text},
      ],
    });
    final choices = j['choices'];
    final choice = choices is List && choices.isNotEmpty && choices.first is Map ? (choices.first as Map).cast<String, dynamic>() : const <String, dynamic>{};
    final content = choice['message'] is Map ? (choice['message'] as Map)['content'] : null;
    if (content is! String || content.trim().isEmpty) throw const AiException('The model sent no answer. Try again.');
    final usage = j['usage'] is Map ? (j['usage'] as Map).cast<String, dynamic>() : const <String, dynamic>{};
    return (text: content.trim(), model: j['model'] as String? ?? settings.model, inputTokens: usage.integer('prompt_tokens'), outputTokens: usage.integer('completion_tokens'), cutOff: choice['finish_reason'] == 'length');
  }

  /// Checks the address and key without sending any personal data. Returns the available model names.
  Future<List<String>> models(AiSettings settings, String? key) async {
    final j = settings.provider == AiProviderKind.claude
        ? await _send('GET', 'https://api.anthropic.com/v1/models', _claudeHeaders(key), null)
        : await _send('GET', '${_base(settings)}/models', _bearer(key), null);
    return [for (final m in (j['data'] as List?) ?? const []) if (m is Map && m['id'] is String) m['id'] as String];
  }

  static String _base(AiSettings settings) {
    final error = modelUrlError(settings.baseUrl);
    if (error != null) throw AiException(error);
    return settings.baseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
  }

  static Map<String, String> _bearer(String? key) => {if (key != null && key.isNotEmpty) 'Authorization': 'Bearer $key'};

  Future<Json> _send(String method, String url, Map<String, String> headers, Object? body) async {
    try {
      // Redirects are refused so that the key and the question never go to another host.
      final res = await _dio.request<Object?>(url, data: body, options: Options(method: method, headers: headers, contentType: body == null ? null : 'application/json', responseType: ResponseType.json, followRedirects: false, validateStatus: (_) => true));
      final data = res.data;
      final json = data is Map ? data.cast<String, dynamic>() : data is String ? jsonDecodeSafe(data) : const <String, dynamic>{};
      final status = res.statusCode ?? 0;
      if (status == 200) return json;
      final error = json['error'];
      final detail = error is Map && error['message'] is String ? SecretScanner.mask(error['message'] as String) : '';
      throw AiException(switch (status) {
        401 => 'The API key was not accepted. Check it in the assistant settings.',
        403 => 'This API key may not use that model.',
        404 => 'The model or address was not found. Check the assistant settings.',
        413 => 'The question and records are too large. Switch off an area and try again.',
        429 => 'The usage limit of the model service is reached.${_retry(res.headers.value('retry-after'))}',
        >= 300 && < 400 => 'The address redirects to another one. Enter the final address.',
        >= 500 => 'The model service is not available right now. Try again later.',
        _ => 'The model service refused the request.${detail.isEmpty ? '' : ' ${detail.length > 300 ? detail.substring(0, 300) : detail}'}',
      });
    } on DioException catch (e) {
      throw AiException(switch (e.type) {
        DioExceptionType.receiveTimeout || DioExceptionType.sendTimeout => 'The model took too long to answer. Try again.',
        _ => 'Cannot reach the model service. Check your connection. Answers on this phone still work.',
      });
    }
  }

  static String _retry(String? seconds) => int.tryParse(seconds ?? '') == null ? ' Try again later.' : ' Try again in $seconds seconds.';
}
