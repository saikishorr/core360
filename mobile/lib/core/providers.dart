import 'dart:async';
import '../features/media/music_handler.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'assistant/ai_provider.dart';
import 'auth/token_storage.dart';
import 'config/app_config.dart';
import 'db/app_database.dart';
import 'db/local_store.dart';
import 'documents/document_files.dart';
import 'entities/entity_types.dart';
import 'integrations/github.dart';
import 'network/api_client.dart';
import 'sync/sync_engine.dart';
import 'utils/formatters.dart';
import 'utils/json.dart';

/// Overridden in main() once the encrypted database is open.
final databaseProvider = Provider<AppDatabase>((ref) => throw UnimplementedError('databaseProvider must be overridden'));

final secureStoreProvider = Provider<SecureStore>((ref) => SecureStore());

final gitHubProvider = Provider<GitHubService>((ref) => GitHubService(ref.watch(databaseProvider), ref.watch(secureStoreProvider)));

final tokenStorageProvider = Provider<TokenStorage>((ref) => TokenStorage(ref.watch(secureStoreProvider)));

final pinStoreProvider = Provider<PinStore>((ref) => PinStore(ref.watch(secureStoreProvider)));

final localStoreProvider = Provider<LocalStore>((ref) {
  final store = LocalStore(ref.watch(databaseProvider));
  return store;
});

/// Server URL: build-time default, overridable in Settings (persisted locally).
class ServerUrlNotifier extends Notifier<String> {
  static const key = 'settings.serverUrl';

  @override
  String build() {
    unawaited(_load());
    return AppConfig.apiBaseUrl;
  }

  Future<void> _load() async {
    final saved = await ref.read(databaseProvider).getValue(key);
    if (saved != null && saved != state) state = saved;
  }

  Future<void> set(String url) async {
    final normalized = url.trim().replaceAll(RegExp(r'/+$'), '');
    await ref.read(databaseProvider).setValue(key, normalized);
    state = normalized;
  }
}

final serverUrlProvider = NotifierProvider<ServerUrlNotifier, String>(ServerUrlNotifier.new);

// ------------------------------------------------------------------ session

enum SessionMode { unknown, signedOut, localOnly, signedIn }

final class Session {
  const Session({this.mode = SessionMode.unknown, this.user = const {}, this.expired = false});

  final SessionMode mode;
  final Json user;

  /// Signed out by the server (password changed elsewhere, account deleted, token expired); local data is still here.
  final bool expired;

  bool get isReady => mode == SessionMode.localOnly || mode == SessionMode.signedIn;

  String get displayName => (user['displayName'] as String?)?.trim().isNotEmpty == true ? user['displayName'] as String : 'there';

  String get timeZone => user['timeZone'] as String? ?? AppConfig.defaultTimeZone;
}

class SessionNotifier extends Notifier<Session> {
  static const _modeKey = 'session.mode';
  static const _userKey = 'session.user';

  /// Account the records on this device came from. Outlives an expired session, so they never reach another account.
  static const _ownerKey = LocalStore.ownerKey;

  @override
  Session build() {
    unawaited(_restore());
    return const Session();
  }

  Future<void> _restore() async {
    final db = ref.read(databaseProvider);
    final mode = SessionMode.values.asNameMap()[await db.getValue(_modeKey)] ?? SessionMode.signedOut;
    final userJson = await db.getValue(_userKey);
    final user = userJson == null ? <String, dynamic>{} : Map<String, dynamic>.from(jsonDecodeSafe(userJson));
    if (user['id'] is String && await db.getValue(_ownerKey) == null) await db.setValue(_ownerKey, user['id'] as String);
    if (mode == SessionMode.signedIn && await ref.read(tokenStorageProvider).refreshToken() == null) {
      await db.setValue(_modeKey, 'signedOut');
      state = const Session(mode: SessionMode.signedOut, expired: true);
      return;
    }
    AppTime.setZone(user['timeZone'] as String? ?? AppConfig.defaultTimeZone);
    state = Session(mode: mode, user: user);
  }

  /// Account that owns the data on this device; null for data created without an account.
  Future<String?> dataOwner() => ref.read(databaseProvider).getValue(_ownerKey);

  Future<void> signIn(Json auth) async {
    final user = (auth['user'] as Map).cast<String, dynamic>();
    final owner = await dataOwner();
    if (owner != null && owner != user['id']) throw StateError('The data on this device belongs to another account.');
    await ref.read(tokenStorageProvider).save(auth['accessToken'] as String, auth['refreshToken'] as String);
    await ref.read(databaseProvider).setValue(_ownerKey, user['id'] as String);
    await _persist(SessionMode.signedIn, user);
  }

  /// The server refused this session. Local data stays for the same account to sign in again.
  Future<void> expire() async {
    await ref.read(tokenStorageProvider).clear();
    if (state.mode != SessionMode.signedIn) return;
    await ref.read(databaseProvider).setValue(_modeKey, SessionMode.signedOut.name);
    state = const Session(mode: SessionMode.signedOut, expired: true);
  }

  /// Changing the password ends every session, this one included, so the reply carries new tokens for this device.
  Future<void> changePassword(String current, String next) async {
    final auth = await ref.read(apiClientProvider)!.post('/api/v1/auth/change-password', {'currentPassword': current, 'newPassword': next});
    if (auth is Map) await ref.read(tokenStorageProvider).save(auth['accessToken'] as String, auth['refreshToken'] as String);
  }

  Future<void> continueLocally(String displayName) async {
    await ref.read(localStoreProvider).seedDefaults();
    await _persist(SessionMode.localOnly, {'displayName': displayName, 'timeZone': AppConfig.defaultTimeZone, 'currency': 'INR'});
  }

  Future<void> updateUser(Json user) => _persist(state.mode, {...state.user, ...user});

  /// Signs out and wipes all local data and credentials from the device.
  Future<void> signOut({bool revoke = true}) async {
    final tokens = ref.read(tokenStorageProvider);
    final api = ref.read(apiClientProvider);
    final refresh = await tokens.refreshToken();
    if (revoke && api != null && refresh != null) {
      try {
        await api.post('/api/v1/auth/logout', {'refreshToken': refresh});
      } on ApiException {
        // Best effort – local sign-out proceeds regardless.
      }
    }
    await eraseDevice();
  }

  /// Removes all local data, files, the PIN and credentials.
  Future<void> eraseDevice() async {
    await ref.read(musicHandlerProvider)?.stop();
    await ref.read(tokenStorageProvider).clear();
    await ref.read(pinStoreProvider).clear();
    await AiKeys.clear(ref.read(secureStoreProvider));
    await ref.read(gitHubProvider).clear();
    await ref.read(databaseProvider).wipe();
    await deleteLocalDocumentFiles();
    state = const Session(mode: SessionMode.signedOut);
  }

  Future<void> _persist(SessionMode mode, Json user) async {
    final db = ref.read(databaseProvider);
    await db.setValue(_modeKey, mode.name);
    await db.setValue(_userKey, jsonEncodeSafe(user));
    AppTime.setZone(user['timeZone'] as String? ?? AppConfig.defaultTimeZone);
    state = Session(mode: mode, user: user);
  }
}

final sessionProvider = NotifierProvider<SessionNotifier, Session>(SessionNotifier.new);

final apiClientProvider = Provider<ApiClient?>((ref) {
  final url = ref.watch(serverUrlProvider);
  if (url.isEmpty) return null;
  return ApiClient(
    baseUrl: url,
    tokens: ref.watch(tokenStorageProvider),
    onSessionExpired: () => ref.read(sessionProvider.notifier).expire(),
  );
});

// ------------------------------------------------------------------ sync

class SyncStatusNotifier extends Notifier<SyncStatus> {
  @override
  SyncStatus build() => const SyncStatus();

  void set(SyncStatus s) => state = s;
}

final syncStatusProvider = NotifierProvider<SyncStatusNotifier, SyncStatus>(SyncStatusNotifier.new);

final documentFilesProvider = Provider<DocumentFiles>((ref) {
  final session = ref.watch(sessionProvider);
  return DocumentFiles(ref.watch(databaseProvider), ref.watch(localStoreProvider), session.mode == SessionMode.signedIn ? ref.watch(apiClientProvider) : null);
});

final syncEngineProvider = Provider<SyncEngine>((ref) {
  final session = ref.watch(sessionProvider);
  final engine = SyncEngine(
    db: ref.watch(databaseProvider),
    store: ref.watch(localStoreProvider),
    api: session.mode == SessionMode.signedIn ? ref.watch(apiClientProvider) : null,
    onStatus: (s) => Future.microtask(() => ref.read(syncStatusProvider.notifier).set(s)),
    afterPush: ref.watch(documentFilesProvider).uploadPending,
  );
  ref.read(localStoreProvider).onLocalChange = engine.schedule;
  final timer = Timer.periodic(AppConfig.syncInterval, (_) => engine.sync());
  ref.onDispose(() {
    timer.cancel();
    engine.dispose();
  });
  return engine;
});

// ------------------------------------------------------------------ generic data access

/// Live list of an entity type (non-deleted). Used by every feature screen.
final entityListProvider = StreamProvider.family<List<Json>, EntityType>((ref, type) => ref.watch(localStoreProvider).watch(type));

final entityProvider = StreamProvider.family<Json?, (EntityType, String)>((ref, key) => ref.watch(localStoreProvider).watchOne(key.$1, key.$2));

final childListProvider = StreamProvider.family<List<Json>, (EntityType, String)>((ref, key) => ref.watch(localStoreProvider).watch(key.$1, parentId: key.$2));
