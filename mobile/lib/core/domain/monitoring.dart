import '../db/local_store.dart';
import '../utils/json.dart';

/// Monitoring maths. Mirrors backend `Core360.Domain/Common/MonitorServices.cs` (MonitorMath) – same vectors.
/// The device never simulates checks: status comes only from results the server recorded.

const monitorMinIntervalMinutes = 5;

abstract final class MonitorMath {
  static bool isUp(int? statusCode, int? expectedStatus) => statusCode != null && (expectedStatus != null ? statusCode == expectedStatus : statusCode >= 200 && statusCode < 400);

  static bool isDue(DateTime? lastCheckedAtUtc, int intervalMinutes, DateTime nowUtc) =>
      lastCheckedAtUtc == null || !nowUtc.isBefore(lastCheckedAtUtc.add(Duration(minutes: intervalMinutes < monitorMinIntervalMinutes ? monitorMinIntervalMinutes : intervalMinutes)));

  static (int, bool, bool) evaluate(int consecutiveFailures, bool isUp, int threshold, bool hasOpenIncident) {
    if (isUp) return (0, false, hasOpenIncident);
    final failures = consecutiveFailures + 1;
    return (failures, !hasOpenIncident && failures >= (threshold < 1 ? 1 : threshold), false);
  }

  static int? uptimePermille(int up, int total) => total <= 0 ? null : up * 1000 ~/ total;
}

/// [stale]: the last result is too old to say how the site is now (phone offline or server stopped).
enum MonitorState { noData, up, failing, down, paused, stale }

final class MonitorStatus {
  const MonitorStatus(this.state, this.latest, this.uptime24hPermille, this.uptime7dPermille, this.averageMs, this.sslDaysLeft, this.openIncident, this.recent, [this.oldestCheckUtc, this.lastKnown]);

  final MonitorState state;

  /// What the last check said; differs from [state] only when that check is too old.
  final MonitorState? lastKnown;
  final Json? latest;
  final int? uptime24hPermille;
  final int? uptime7dPermille;

  /// Mean response time of successful checks in the last 24 h (null = none).
  final int? averageMs;

  /// Days until the certificate seen in the latest check expires (null = not https or not checked).
  final int? sslDaysLeft;
  final Json? openIncident;

  /// Latest results first (up to 30).
  final List<Json> recent;

  /// Oldest kept check – the server keeps 7 days and at most 300 checks per monitor, so the "7 days" figure may cover less.
  final DateTime? oldestCheckUtc;

  /// Label for the long uptime window that says what it really covers.
  String longWindowLabel(DateTime nowUtc) => oldestCheckUtc == null || !oldestCheckUtc!.isAfter(nowUtc.subtract(const Duration(days: 7))) ? '7 days' : 'since ${oldestCheckUtc!.toLocal().day}/${oldestCheckUtc!.toLocal().month}';
}

String uptimeLabel(int? permille) => permille == null ? 'No data' : '${permille ~/ 10}.${permille % 10}%';

MonitorStatus monitorStatus(Json endpoint, Iterable<Json> allResults, Iterable<Json> allIncidents, DateTime nowUtc) {
  final results = allResults.where((r) => r['endpointId'] == endpoint['id'] && r.utc('checkedAtUtc') != null).toList()..sort((a, b) => b.str('checkedAtUtc').compareTo(a.str('checkedAtUtc')));
  final open = allIncidents.where((i) => i['endpointId'] == endpoint['id'] && i['resolvedAtUtc'] == null).firstOrNull;
  int? uptime(Duration window) {
    final inWindow = results.where((r) => r.utc('checkedAtUtc')!.isAfter(nowUtc.subtract(window))).toList();
    return MonitorMath.uptimePermille(inWindow.where((r) => r['isUp'] == true).length, inWindow.length);
  }

  final day = results.where((r) => r['isUp'] == true && r.utc('checkedAtUtc')!.isAfter(nowUtc.subtract(const Duration(hours: 24)))).toList();
  final latest = results.firstOrNull;
  final ssl = results.where((r) => r.utc('sslExpiresAtUtc') != null).firstOrNull?.utc('sslExpiresAtUtc');
  final known = endpoint['isEnabled'] == false
      ? MonitorState.paused
      : open != null
          ? MonitorState.down
          : latest == null
              ? MonitorState.noData
              : latest['isUp'] == true
                  ? MonitorState.up
                  : MonitorState.failing;
  final interval = endpoint.integer('intervalMinutes', 15);
  final limit = Duration(minutes: interval * 3 < 60 ? 60 : interval * 3);
  final state = known != MonitorState.paused && latest != null && nowUtc.difference(latest.utc('checkedAtUtc')!) > limit ? MonitorState.stale : known;
  return MonitorStatus(
    state,
    latest,
    uptime(const Duration(hours: 24)),
    uptime(const Duration(days: 7)),
    day.isEmpty ? null : day.fold<int>(0, (a, r) => a + r.integer('durationMs')) ~/ day.length,
    ssl?.difference(nowUtc).inDays,
    open,
    results.take(30).toList(),
    results.lastOrNull?.utc('checkedAtUtc'),
    known,
  );
}

/// Client-side URL check (the server enforces the full private-address rules at save time and at connect time).
String? monitorUrlError(String? url) {
  final u = Uri.tryParse((url ?? '').trim());
  if (u == null || !(u.scheme == 'http' || u.scheme == 'https') || u.host.isEmpty) return 'Use a full http(s) URL';
  if (u.userInfo.isNotEmpty) return 'Remove the user name / password from the URL';
  final h = u.host.toLowerCase();
  if (h == 'localhost' || h.endsWith('.localhost') || h.endsWith('.internal') || h.startsWith('127.') || h.startsWith('10.') || h.startsWith('192.168.') || h.startsWith('169.254.') || h == '::1') {
    return 'Private and local addresses cannot be monitored';
  }
  return null;
}
