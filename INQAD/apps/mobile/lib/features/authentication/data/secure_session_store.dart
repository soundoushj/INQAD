import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../domain/auth_session.dart';
import '../domain/session_store.dart';

/// Keeps the session in `flutter_secure_storage` (Android Keystore backed).
class SecureSessionStore implements SessionStore {
  SecureSessionStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  // Key prefix kept as `connected_relief` so it matches the medical key and
  // survives the visible rename to INQAD.
  static const String storageKey = 'connected_relief.session.v1';

  final FlutterSecureStorage _storage;

  @override
  Future<AuthSession?> load() async {
    final raw = await _storage.read(key: storageKey);
    if (raw == null) return null;
    final session = AuthSession.tryParse(raw);
    if (session == null) await _storage.delete(key: storageKey); // corrupt
    return session;
  }

  @override
  Future<void> save(AuthSession session) =>
      _storage.write(key: storageKey, value: session.toJson());

  @override
  Future<void> clear() => _storage.delete(key: storageKey);
}
