import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show StringExpressionOperators;

import '../auth/token_storage.dart';
import '../db/app_database.dart';
import '../db/local_store.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';

typedef GitHubRepo = ({String owner, String name});

/// Reads "https://github.com/owner/name", "git@github.com:owner/name.git" or "owner/name". Null for everything else, so that no
/// other host and no path outside the repository can be asked for.
GitHubRepo? gitHubRepoOf(String? text) {
  final m = RegExp(
    r'^(?:https?://(?:www\.)?github\.com/|git@github\.com:|ssh://git@github\.com/)?([A-Za-z0-9](?:[A-Za-z0-9-]{0,38}))/([A-Za-z0-9._-]{1,100}?)(?:\.git)?(?:/.*)?$',
  ).firstMatch((text ?? '').trim());
  if (m == null || RegExp(r'^\.+$').hasMatch(m.group(2)!)) return null;
  return (owner: m.group(1)!, name: m.group(2)!);
}

typedef GitHubCommit = ({String sha, String message, DateTime? atUtc});
typedef GitHubIssue = ({int number, String title});

/// What GitHub said about a repository at [fetchedAtUtc].
final class GitHubSnapshot {
  const GitHubSnapshot({
    required this.fetchedAtUtc,
    required this.branch,
    required this.isPrivate,
    required this.isArchived,
    required this.openIssues,
    required this.openPullRequests,
    required this.commits,
    required this.issues,
    this.pushedAtUtc,
    this.release,
    this.releasedAtUtc,
  });

  final DateTime fetchedAtUtc;
  final String branch;
  final bool isPrivate;
  final bool isArchived;
  final int openIssues;
  final int openPullRequests;
  final List<GitHubCommit> commits;

  /// The most recently changed open issues.
  final List<GitHubIssue> issues;
  final DateTime? pushedAtUtc;
  final String? release;
  final DateTime? releasedAtUtc;

  static String? _iso(DateTime? d) => d == null ? null : AppTime.isoUtc(d);

  Json toJson() => {
        'fetchedAtUtc': _iso(fetchedAtUtc),
        'branch': branch,
        'isPrivate': isPrivate,
        'isArchived': isArchived,
        'openIssues': openIssues,
        'openPullRequests': openPullRequests,
        'commits': [for (final c in commits) {'sha': c.sha, 'message': c.message, 'atUtc': _iso(c.atUtc)}],
        'issues': [for (final i in issues) {'number': i.number, 'title': i.title}],
        'pushedAtUtc': _iso(pushedAtUtc),
        'release': release,
        'releasedAtUtc': _iso(releasedAtUtc),
      };

  static GitHubSnapshot? decode(String? raw) {
    final j = raw == null ? const <String, dynamic>{} : jsonDecodeSafe(raw);
    final at = j.utc('fetchedAtUtc');
    if (at == null) return null;
    List<Json> list(String key) => [for (final v in (j[key] as List?) ?? const []) if (v is Map) v.cast<String, dynamic>()];
    return GitHubSnapshot(
      fetchedAtUtc: at,
      branch: j.str('branch'),
      isPrivate: j.flag('isPrivate'),
      isArchived: j.flag('isArchived'),
      openIssues: j.integer('openIssues'),
      openPullRequests: j.integer('openPullRequests'),
      commits: [for (final c in list('commits')) (sha: c.str('sha'), message: c.str('message'), atUtc: c.utc('atUtc'))],
      issues: [for (final i in list('issues')) (number: i.integer('number'), title: i.str('title'))],
      pushedAtUtc: j.utc('pushedAtUtc'),
      release: j.strOrNull('release'),
      releasedAtUtc: j.utc('releasedAtUtc'),
    );
  }
}

/// State of the connection, kept on this device only.
final class GitHubStatus {
  const GitHubStatus({this.enabled = false, this.hasToken = false, this.lastOkUtc, this.lastError, this.tokenExpiresUtc, this.blockedUntilUtc});

  final bool enabled;
  final bool hasToken;
  final DateTime? lastOkUtc;
  final String? lastError;
  final DateTime? tokenExpiresUtc;

  /// GitHub's request limit is used up until then.
  final DateTime? blockedUntilUtc;
}

/// A failure the user can act on. Never contains the token.
final class GitHubException implements Exception {
  const GitHubException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Read-only access to repositories that the user linked to a project. Off until switched on. Only the repository name and the
/// optional token are sent, only to api.github.com. Results are saved with their time, so that old ones are never shown as current.
class GitHubService {
  GitHubService(this.db, this.secure, [Dio? dio]) : _dio = dio ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 15), receiveTimeout: const Duration(seconds: 30)));

  final AppDatabase db;
  final SecureStore secure;
  final Dio _dio;

  static const _host = 'api.github.com';
  static const _statusKey = 'github.status';
  static const _repoPrefix = 'github.repo.';
  static const _tokenKey = 'github_token';

  static String _repoKey(GitHubRepo r) => '$_repoPrefix${r.owner}/${r.name}'.toLowerCase();

  Future<GitHubStatus> status() async {
    final j = jsonDecodeSafe(await db.getValue(_statusKey) ?? '{}');
    return GitHubStatus(
      enabled: j.flag('enabled'),
      hasToken: (await secure.read(_tokenKey))?.isNotEmpty ?? false,
      lastOkUtc: j.utc('lastOkUtc'),
      lastError: j.strOrNull('lastError'),
      tokenExpiresUtc: j.utc('tokenExpiresUtc'),
      blockedUntilUtc: j.utc('blockedUntilUtc'),
    );
  }

  Future<void> _update(Json changes) async => db.setValue(_statusKey, jsonEncode({...jsonDecodeSafe(await db.getValue(_statusKey) ?? '{}'), ...changes}));

  Future<void> setEnabled(bool on) => _update({'enabled': on, 'lastError': null});

  /// The token goes to the platform keystore. An empty one removes it.
  Future<void> setToken(String token) async {
    final value = token.trim();
    value.isEmpty ? await secure.delete(_tokenKey) : await secure.write(_tokenKey, value);
    await _update({'lastError': null, 'tokenExpiresUtc': null, 'blockedUntilUtc': null});
  }

  /// Removes token, settings and saved results (sign-out or "disconnect").
  Future<void> clear() async {
    await secure.delete(_tokenKey);
    await (db.delete(db.keyValues)..where((k) => k.key.like('github.%'))).go();
  }

  Future<GitHubSnapshot?> saved(GitHubRepo repo) async => GitHubSnapshot.decode(await db.getValue(_repoKey(repo)));

  /// Asks GitHub and saves the answer. The saved result of an earlier call stays when this fails.
  Future<GitHubSnapshot> refresh(GitHubRepo repo) async {
    final before = await status();
    if (!before.enabled) throw const GitHubException('GitHub is switched off in the integrations settings.');
    final now = AppTime.nowUtc();
    if (before.blockedUntilUtc?.isAfter(now) ?? false) throw GitHubException(_limitText(before.blockedUntilUtc!));
    try {
      final token = await secure.read(_tokenKey);
      final path = '/repos/${repo.owner}/${repo.name}';
      final info = await _get(path, token) as Map;
      final j = info.cast<String, dynamic>();
      final branch = j.str('default_branch');
      final [commits, issues, pulls, release] = await Future.wait([
        _get('$path/commits', token, query: {'per_page': '5'}, missing: const <Object>[], empty: 409),
        _get('$path/issues', token, query: {'state': 'open', 'sort': 'updated', 'per_page': '20'}, missing: const <Object>[], empty: 410),
        _count('$path/pulls', token),
        _get('$path/releases/latest', token, missing: const <String, dynamic>{}),
      ]);
      List<Json> list(Object? v) => [for (final x in v is List ? v : const []) if (x is Map) x.cast<String, dynamic>()];
      Json map(Object? v) => v is Map ? v.cast<String, dynamic>() : const {};
      final openPulls = pulls as int;
      final result = GitHubSnapshot(
        fetchedAtUtc: now,
        branch: branch,
        isPrivate: j['private'] == true,
        isArchived: j['archived'] == true,
        // GitHub counts pull requests as issues.
        openIssues: (j.integer('open_issues_count') - openPulls).clamp(0, 1 << 31),
        openPullRequests: openPulls,
        commits: [
          for (final c in list(commits))
            (sha: c.str('sha'), message: map(c['commit']).str('message').split('\n').first, atUtc: map(map(c['commit'])['committer']).utc('date')),
        ],
        issues: [for (final i in list(issues)) if (i['pull_request'] == null) (number: i.integer('number'), title: i.str('title'))].take(5).toList(),
        pushedAtUtc: j.utc('pushed_at'),
        release: map(release).strOrNull('tag_name'),
        releasedAtUtc: map(release).utc('published_at'),
      );
      await db.setValue(_repoKey(repo), jsonEncode(result.toJson()));
      await _update({'lastOkUtc': AppTime.isoUtc(now), 'lastError': null, 'blockedUntilUtc': null});
      return result;
    } on GitHubException catch (e) {
      await _update({'lastError': e.message});
      rethrow;
    }
  }

  /// Number of open entries: with one entry per page it is the number of the last page.
  Future<int> _count(String path, String? token) async {
    late Headers headers;
    final first = await _get(path, token, query: {'state': 'open', 'per_page': '1'}, missing: const <Object>[], onHeaders: (h) => headers = h);
    final last = RegExp(r'[?&]page=(\d+)[^>]*>;\s*rel="last"').firstMatch(first is List && first.isNotEmpty ? headers.value('link') ?? '' : '');
    return last == null ? (first as List).length : int.parse(last.group(1)!);
  }

  /// [missing] is the result for "not found" (and for the status [empty]) where that is a normal answer, e.g. no release yet.
  Future<Object?> _get(String path, String? token, {Map<String, String>? query, Object? missing, int? empty, void Function(Headers)? onHeaders}) async {
    var uri = Uri.https(_host, path, query);
    final Response<Object?> res;
    try {
      Response<Object?> r;
      var hops = 0;
      while (true) {
        r = await _dio.getUri<Object?>(uri, options: Options(
          headers: {
            'Accept': 'application/vnd.github+json',
            'X-GitHub-Api-Version': '2022-11-28',
            'User-Agent': 'mobile-client',
            if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          },
          responseType: ResponseType.json,
          followRedirects: false,
          validateStatus: (_) => true,
        ));
        // A renamed repository answers with a new address. The token must not follow to another host.
        final next = Uri.tryParse(r.headers.value('location') ?? '');
        if (const {301, 302, 307, 308}.contains(r.statusCode) && next != null && next.scheme == 'https' && next.host == _host && hops++ < 3) {
          uri = next;
          continue;
        }
        break;
      }
      res = r;
    } on DioException {
      throw const GitHubException('GitHub cannot be reached. Check your connection.');
    }
    onHeaders?.call(res.headers);
    final expires = RegExp(r'^(\d{4}-\d\d-\d\d) (\d\d:\d\d:\d\d)').firstMatch(res.headers.value('github-authentication-token-expiration') ?? '');
    if (expires != null) await _update({'tokenExpiresUtc': '${expires.group(1)}T${expires.group(2)}Z'});

    final status = res.statusCode ?? 0;
    if (status == 200) return res.data is String ? jsonDecode(res.data! as String) : res.data;
    if (missing != null && (status == 404 || status == empty)) return missing;
    if (status == 429 || (status == 403 && (res.headers.value('x-ratelimit-remaining') == '0' || res.headers.value('retry-after') != null))) {
      final wait = int.tryParse(res.headers.value('retry-after') ?? '');
      final reset = int.tryParse(res.headers.value('x-ratelimit-reset') ?? '');
      final until = wait != null
          ? AppTime.nowUtc().add(Duration(seconds: wait))
          : reset != null
              ? DateTime.fromMillisecondsSinceEpoch(reset * 1000, isUtc: true)
              : AppTime.nowUtc().add(const Duration(minutes: 15));
      await _update({'blockedUntilUtc': AppTime.isoUtc(until)});
      throw GitHubException(_limitText(until));
    }
    throw GitHubException(switch (status) {
      401 => 'GitHub did not accept the token. It is wrong or has expired: enter a new one in the integrations settings.',
      403 => 'The token has no access to this repository.',
      404 => token == null || token.isEmpty ? 'Repository not found. A private one needs a token.' : 'Repository not found, or the token has no access to it.',
      >= 500 => 'GitHub is not available right now. Try again later.',
      _ => 'GitHub refused the request ($status).',
    });
  }

  static String _limitText(DateTime until) => 'GitHub\'s request limit is reached. Possible again at ${DateFmt.time(AppTime.local(until))}.';
}
