import 'dart:convert';

import '../auth/token_storage.dart';
import '../db/local_store.dart';
import '../utils/json.dart';
import 'secrets.dart';

/// API workspace: variables, request resolution, secret masking and Postman v2.1 import/export. Requests are only
/// ever sent from the device, by an explicit user action; secret values live in secure storage and never in records,
/// exports or history.

const apiMethods = ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'HEAD', 'OPTIONS'];
const apiBodyTypes = ['none', 'json', 'text', 'form'];
const apiAuthTypes = ['none', 'bearer', 'basic', 'apiKey'];
const apiAuthLabels = {'none': 'No auth', 'bearer': 'Bearer token', 'basic': 'Basic (user:password)', 'apiKey': 'API key header'};

bool isSafeMethod(String method) => const {'GET', 'HEAD', 'OPTIONS'}.contains(method.toUpperCase());

final _var = RegExp(r'\{\{\s*([A-Za-z0-9_.-]+)\s*\}\}');

Map<String, String> parseVariables(String? text) => {
      for (final line in (text ?? '').split('\n'))
        if (line.contains('=') && line.indexOf('=') > 0) line.substring(0, line.indexOf('=')).trim(): line.substring(line.indexOf('=') + 1).trim(),
    };

List<String> parseNames(String? text) => [for (final n in (text ?? '').split(RegExp(r'[,\n]'))) if (n.trim().isNotEmpty) n.trim()];

List<(String, String)> parsePairs(String? text, String separator) => [
      for (final line in (text ?? '').split('\n'))
        if (line.trim().isNotEmpty && !line.trim().startsWith('#') && line.contains(separator) && line.indexOf(separator) > 0)
          (line.substring(0, line.indexOf(separator)).trim(), line.substring(line.indexOf(separator) + 1).trim()),
    ];

/// Replaces `{{name}}` with values; unknown names are left as written and reported.
(String, Set<String>) substitute(String template, Map<String, String> vars) {
  final missing = <String>{};
  final out = template.replaceAllMapped(_var, (m) {
    final v = vars[m[1]!];
    if (v == null) {
      missing.add(m[1]!);
      return m[0]!;
    }
    return v;
  });
  return (out, missing);
}

final class ResolvedRequest {
  const ResolvedRequest(this.method, this.url, this.headers, this.body, this.missing);

  final String method;
  final String url;
  final List<(String, String)> headers;
  final String? body;

  /// Variables that had no value (the request should not be sent).
  final Set<String> missing;
}

/// Builds the request to send from a saved request, its collection and the environment's variables (secrets included).
ResolvedRequest resolveRequest(Json request, Json? collection, Map<String, String> vars) {
  final missing = <String>{};
  String sub(String s) {
    final (v, m) = substitute(s, vars);
    missing.addAll(m);
    return v;
  }

  var url = sub(request.str('endpoint').trim());
  final query = [for (final (k, v) in parsePairs(request['queryParams'] as String?, '=')) '${Uri.encodeQueryComponent(sub(k))}=${Uri.encodeQueryComponent(sub(v))}'];
  if (query.isNotEmpty) url = '$url${url.contains('?') ? '&' : '?'}${query.join('&')}';
  final headers = [for (final (k, v) in parsePairs(request['headers'] as String?, ':')) (sub(k), sub(v))];

  final authType = request['authType'] as String? ?? collection?['authType'] as String? ?? 'none';
  final authValue = sub((request['authType'] != null ? request['authValue'] : collection?['authValue']) as String? ?? '');
  final authKey = ((request['authType'] != null ? request['authKeyName'] : collection?['authKeyName']) as String?) ?? 'X-API-Key';
  bool has(String name) => headers.any((h) => h.$1.toLowerCase() == name.toLowerCase());
  if (authValue.isNotEmpty) {
    switch (authType) {
      case 'bearer' when !has('Authorization'):
        headers.add(('Authorization', 'Bearer $authValue'));
      case 'basic' when !has('Authorization'):
        headers.add(('Authorization', 'Basic ${base64.encode(utf8.encode(authValue))}'));
      case 'apiKey' when !has(authKey):
        headers.add((authKey, authValue));
    }
  }

  final bodyType = request['bodyType'] as String? ?? 'none';
  String? body;
  if (bodyType != 'none' && request.strOrNull('body') != null) {
    body = sub(request.str('body'));
    if (bodyType == 'form') {
      body = parsePairs(body, '=').map((p) => '${Uri.encodeQueryComponent(p.$1)}=${Uri.encodeQueryComponent(p.$2)}').join('&');
    }
    final type = switch (bodyType) { 'json' => 'application/json', 'form' => 'application/x-www-form-urlencoded', _ => 'text/plain; charset=utf-8' };
    if (!has('Content-Type')) headers.add(('Content-Type', type));
  }
  return ResolvedRequest(request.str('method', 'GET').toUpperCase(), url, headers, body, missing);
}

/// Masks secret values (and anything that looks like a credential) so text can be shown, stored in history or logged.
String maskSecrets(String text, Iterable<String> secretValues) {
  var out = text;
  final values = secretValues.where((v) => v.length >= 3).toList()..sort((a, b) => b.length.compareTo(a.length));
  for (final v in values) {
    out = out.replaceAll(v, '••••');
    final b64 = base64.encode(utf8.encode(v));
    if (b64.length >= 4) out = out.replaceAll(b64, '••••');
    final enc = Uri.encodeQueryComponent(v);
    if (enc != v) out = out.replaceAll(enc, '••••');
  }
  return SecretScanner.mask(out);
}

const _sensitiveHeaders = {'authorization', 'proxy-authorization', 'cookie', 'set-cookie', 'x-api-key', 'x-auth-token'};

/// Header list for display/history: sensitive headers are fully masked, others go through [maskSecrets].
List<(String, String)> maskHeaders(List<(String, String)> headers, Iterable<String> secretValues) => [
      for (final (k, v) in headers) (k, _sensitiveHeaders.contains(k.toLowerCase()) ? '••••' : maskSecrets(v, secretValues)),
    ];

String prettyBody(String body) {
  final t = body.trimLeft();
  if (!(t.startsWith('{') || t.startsWith('['))) return body;
  try {
    return const JsonEncoder.withIndent('  ').convert(jsonDecode(body));
  } on FormatException {
    return body;
  }
}

/// Secret variable values in the platform keystore, keyed by environment and name. Never synced or exported.
class ApiSecrets {
  ApiSecrets(this._store);

  final SecureStore? _store;
  final Map<String, String> _memory = {};

  /// In-memory variant for tests.
  ApiSecrets.memory() : _store = null;

  String _key(String envId, String name) => 'api_secret.$envId.$name';

  Future<String?> read(String envId, String name) async => _store == null ? _memory[_key(envId, name)] : _store.read(_key(envId, name));

  Future<void> write(String envId, String name, String value) async {
    if (_store == null) {
      _memory[_key(envId, name)] = value;
    } else {
      await _store.write(_key(envId, name), value);
    }
  }

  Future<void> delete(String envId, String name) async => _store == null ? _memory.remove(_key(envId, name)) : _store.delete(_key(envId, name));

  /// All variables of an environment: plain ones from the record, secrets from secure storage.
  Future<(Map<String, String>, List<String>)> variables(Json? env) async {
    if (env == null) return (<String, String>{}, <String>[]);
    final vars = parseVariables(env['variables'] as String?);
    final secrets = <String>[];
    for (final name in parseNames(env['secretNames'] as String?)) {
      final v = await read(env.id, name);
      vars[name] = v ?? '';
      if (v != null && v.isNotEmpty) secrets.add(v);
      if (v == null) vars.remove(name);
    }
    return (vars, secrets);
  }
}

final class PostmanImport {
  const PostmanImport(this.collection, this.requests, this.variables, this.skipped);

  final Json collection;
  final List<Json> requests;

  /// Collection variables (non-empty values of names that look secret are dropped; the names are kept).
  final Map<String, String> variables;
  final int skipped;
}

bool _looksSecret(String name) => RegExp(r'(token|secret|password|passwd|pwd|api[_-]?key|auth|credential|private)', caseSensitive: false).hasMatch(name);

/// Parses a Postman v2.0/v2.1 collection. Folders are flattened into the request's folder name.
PostmanImport parsePostman(String text) {
  final root = jsonDecode(text);
  if (root is! Map || root['info'] is! Map || root['item'] is! List) throw const FormatException('Not a Postman collection (info and item are required).');
  final info = (root['info'] as Map).cast<String, dynamic>();
  final requests = <Json>[];
  var skipped = 0;
  void walk(List items, String? folder) {
    for (final raw in items.whereType<Map>()) {
      final item = raw.cast<String, dynamic>();
      if (item['item'] is List) {
        walk(item['item'] as List, [?folder, item['name'] as String? ?? 'Folder'].join(' / '));
        continue;
      }
      final r = item['request'];
      if (r is! Map) {
        skipped++;
        continue;
      }
      final req = r.cast<String, dynamic>();
      final url = req['url'] is Map ? ((req['url'] as Map)['raw'] as String? ?? '') : (req['url'] as String? ?? '');
      var endpoint = url;
      var query = '';
      if (url.contains('?')) {
        endpoint = url.substring(0, url.indexOf('?'));
        query = url.substring(url.indexOf('?') + 1).split('&').where((p) => p.isNotEmpty).map((p) => p.contains('=') ? p : '$p=').join('\n');
      }
      final headers = [for (final h in (req['header'] as List? ?? const []).whereType<Map>()) if (h['disabled'] != true) '${h['key']}: ${h['value'] ?? ''}'].join('\n');
      final body = req['body'] is Map ? (req['body'] as Map).cast<String, dynamic>() : null;
      String? bodyText;
      var bodyType = 'none';
      if (body?['mode'] == 'raw') {
        bodyText = body!['raw'] as String?;
        final lang = ((body['options'] as Map?)?['raw'] as Map?)?['language'];
        bodyType = lang == 'json' || (bodyText ?? '').trimLeft().startsWith('{') || (bodyText ?? '').trimLeft().startsWith('[') ? 'json' : 'text';
      } else if (body?['mode'] == 'urlencoded') {
        bodyType = 'form';
        bodyText = [for (final p in (body!['urlencoded'] as List? ?? const []).whereType<Map>()) if (p['disabled'] != true) '${p['key']}=${p['value'] ?? ''}'].join('\n');
      }
      final auth = req['auth'] is Map ? (req['auth'] as Map).cast<String, dynamic>() : null;
      String? authType;
      String? authValue;
      if (auth?['type'] == 'bearer') {
        authType = 'bearer';
        authValue = '{{token}}';
      } else if (auth?['type'] == 'noauth') {
        authType = 'none';
      }
      requests.add({
        'name': item['name'] as String? ?? 'Request',
        'method': (req['method'] as String? ?? 'GET').toUpperCase(),
        'endpoint': endpoint.trim(),
        if (query.isNotEmpty) 'queryParams': query,
        if (headers.isNotEmpty) 'headers': headers,
        'bodyType': bodyType,
        'body': ?bodyText,
        'authType': ?authType,
        'authValue': ?authValue,
        'folder': ?folder,
        'sortOrder': requests.length,
      });
    }
  }

  walk(root['item'] as List, null);
  final vars = <String, String>{};
  for (final v in (root['variable'] as List? ?? const []).whereType<Map>()) {
    final key = v['key'] as String?;
    if (key == null) continue;
    vars[key] = _looksSecret(key) ? '' : '${v['value'] ?? ''}';
  }
  final collAuth = root['auth'] is Map ? (root['auth'] as Map)['type'] : null;
  return PostmanImport(
    {
      'name': info['name'] as String? ?? 'Imported collection',
      if (info['description'] is String) 'description': info['description'],
      'authType': collAuth == 'bearer' ? 'bearer' : 'none',
      if (collAuth == 'bearer') 'authValue': '{{token}}',
      'sortOrder': 0,
    },
    requests,
    vars,
    skipped,
  );
}

/// Postman v2.1 export. Only plain variables are included; secret variables are exported by name with an empty value,
/// and auth values stay `{{variable}}` references.
Map<String, Object?> exportPostman(Json collection, List<Json> requests, {Json? environment}) {
  Map<String, Object?> auth(String? type, String? value, String? key) => switch (type) {
        'bearer' => {'type': 'bearer', 'bearer': [{'key': 'token', 'value': value ?? '{{token}}', 'type': 'string'}]},
        'basic' => {'type': 'noauth'},
        'apiKey' => {'type': 'apikey', 'apikey': [{'key': 'key', 'value': key ?? 'X-API-Key'}, {'key': 'value', 'value': value ?? ''}, {'key': 'in', 'value': 'header'}]},
        _ => {'type': 'noauth'},
      };
  Map<String, Object?> item(Json r) {
    final query = parsePairs(r['queryParams'] as String?, '=');
    final raw = query.isEmpty ? r.str('endpoint') : '${r.str('endpoint')}?${query.map((q) => '${q.$1}=${q.$2}').join('&')}';
    return {
      'name': r.str('name'),
      'request': {
        'method': r.str('method', 'GET'),
        'header': [for (final (k, v) in parsePairs(r['headers'] as String?, ':')) {'key': k, 'value': v}],
        'url': {'raw': raw},
        if (r['authType'] != null) 'auth': auth(r['authType'] as String?, r['authValue'] as String?, r['authKeyName'] as String?),
        if ((r['bodyType'] ?? 'none') == 'form')
          'body': {'mode': 'urlencoded', 'urlencoded': [for (final (k, v) in parsePairs(r['body'] as String?, '=')) {'key': k, 'value': v}]}
        else if ((r['bodyType'] ?? 'none') != 'none' && r.strOrNull('body') != null)
          'body': {'mode': 'raw', 'raw': r.str('body'), if (r['bodyType'] == 'json') 'options': {'raw': {'language': 'json'}}},
      },
    };
  }

  final folders = <String, List<Json>>{};
  final top = <Json>[];
  for (final r in requests) {
    final f = r.strOrNull('folder');
    f == null ? top.add(r) : (folders[f] ??= []).add(r);
  }
  final secretNames = parseNames(environment?['secretNames'] as String?).toSet();
  return {
    'info': {'name': collection.str('name'), 'description': collection['description'], 'schema': 'https://schema.getpostman.com/json/collection/v2.1.0/collection.json'},
    'auth': auth(collection['authType'] as String?, collection['authValue'] as String?, collection['authKeyName'] as String?),
    'item': [
      for (final r in top) item(r),
      for (final e in folders.entries) {'name': e.key, 'item': [for (final r in e.value) item(r)]},
    ],
    'variable': [
      for (final e in parseVariables(environment?['variables'] as String?).entries) {'key': e.key, 'value': secretNames.contains(e.key) ? '' : e.value},
      for (final n in secretNames.where((n) => !parseVariables(environment?['variables'] as String?).containsKey(n))) {'key': n, 'value': ''},
    ],
  };
}
