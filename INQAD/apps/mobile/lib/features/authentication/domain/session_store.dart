import 'auth_session.dart';

/// Persistent place for the current [AuthSession].
abstract class SessionStore {
  /// Null when nothing (valid) is stored. Throws on a storage error.
  Future<AuthSession?> load();
  Future<void> save(AuthSession session);
  Future<void> clear();
}
