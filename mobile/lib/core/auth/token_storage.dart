import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// All secrets live in the platform keystore (Android Keystore / iOS Keychain), never in the database or logs.
class SecureStore {
  SecureStore([FlutterSecureStorage? storage]) : _s = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _s;

  Future<String?> read(String key) => _s.read(key: key);

  Future<void> write(String key, String value) => _s.write(key: key, value: value);

  Future<void> delete(String key) => _s.delete(key: key);

  /// Random 256-bit key for the local database, created on first launch.
  Future<String> databaseKey() async {
    const name = 'db_key_v1';
    final existing = await read(name);
    if (existing != null) return existing;
    final rnd = Random.secure();
    final key = List.generate(32, (_) => rnd.nextInt(256)).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    await write(name, key);
    return key;
  }
}

class TokenStorage {
  TokenStorage(this._store);

  final SecureStore _store;
  String? _access;

  Future<String?> accessToken() async => _access ??= await _store.read('access_token');

  Future<String?> refreshToken() => _store.read('refresh_token');

  Future<void> save(String access, String refresh) async {
    _access = access;
    await _store.write('access_token', access);
    await _store.write('refresh_token', refresh);
  }

  Future<void> clear() async {
    _access = null;
    await _store.delete('access_token');
    await _store.delete('refresh_token');
  }
}

/// PIN lock: the PIN is stored as a salted, iterated SHA-256 hash in secure storage.
class PinStore {
  PinStore(this._store);

  final SecureStore _store;

  static const _iterations = 20000;

  Future<bool> hasPin() async => await _store.read('pin_hash') != null;

  Future<void> setPin(String pin) async {
    final rnd = Random.secure();
    final salt = base64Encode(List.generate(16, (_) => rnd.nextInt(256)));
    await _store.write('pin_salt', salt);
    await _store.write('pin_hash', hashPin(pin, salt));
    await saveFailures(0, null);
  }

  /// Failed attempts and the end of the cool-down. Persisted, so restarting the app does not grant new guesses.
  Future<(int, DateTime?)> failures() async {
    final until = int.tryParse(await _store.read('pin_cooldown_until') ?? '');
    return (int.tryParse(await _store.read('pin_failures') ?? '') ?? 0, until == null ? null : DateTime.fromMillisecondsSinceEpoch(until));
  }

  Future<void> saveFailures(int count, DateTime? cooldownUntil) async {
    if (count == 0) {
      await _store.delete('pin_failures');
      await _store.delete('pin_cooldown_until');
      return;
    }
    await _store.write('pin_failures', '$count');
    if (cooldownUntil != null) await _store.write('pin_cooldown_until', '${cooldownUntil.millisecondsSinceEpoch}');
  }

  Future<bool> verify(String pin) async {
    final salt = await _store.read('pin_salt');
    final hash = await _store.read('pin_hash');
    if (salt == null || hash == null) return false;
    return _constantTimeEquals(hashPin(pin, salt), hash);
  }

  Future<void> clear() async {
    await _store.delete('pin_salt');
    await _store.delete('pin_hash');
    await saveFailures(0, null);
  }

  static String hashPin(String pin, String salt) {
    List<int> digest = utf8.encode("$salt:$pin");
    for (var i = 0; i < _iterations; i++) {
      digest = sha256.convert(digest).bytes;
    }
    return base64Encode(digest);
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
