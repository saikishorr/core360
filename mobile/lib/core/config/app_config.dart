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
