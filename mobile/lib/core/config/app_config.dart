/// Build-time configuration. Supply with --dart-define, e.g.
/// `flutter run --flavor full --dart-define=API_BASE_URL=https://api.example.com`.
abstract final class AppConfig {
  /// Base URL of the Core360 API. Empty = the app runs in local-only mode until a server is configured in Settings.
  static const apiBaseUrl = String.fromEnvironment('API_BASE_URL');

  static const appName = 'Core360';

  static const tagline = 'Life, Wealth and Career in Sync.';

  static const defaultTimeZone = 'Asia/Kolkata';

  static const defaultCurrency = 'INR';

  /// Minutes in background after which the app lock is required again.
  static const defaultAutoLockMinutes = 2;

  static const syncInterval = Duration(minutes: 5);
}

/// Null when [url] may be used as the server address. Plain http is for development hosts and 192.168.x.x addresses only.
String? serverUrlError(String? url) {
  final uri = Uri.tryParse((url ?? '').trim());
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) return 'Enter the full server URL';
  final lan = RegExp(r'^192\.168\.\d{1,3}\.\d{1,3}$').hasMatch(uri.host);
  final allowed = uri.scheme == 'https' || (uri.scheme == 'http' && (lan || const {'localhost', '10.0.2.2', '127.0.0.1'}.contains(uri.host)));
  return allowed ? null : 'Use https:// to protect your data';
}
