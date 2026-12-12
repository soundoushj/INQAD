import 'auth_mode.dart';
import 'auth_session.dart';
import 'session_store.dart';

/// Single source of truth for "is the user signed in?".
///
/// Fails closed: if the session cannot be read, is expired, or is a
/// development session in a build that is not in mock mode, the user is
/// treated as signed out.
class SessionManager {
  SessionManager({
    required SessionStore store,
    required AuthMode mode,
    DateTime Function()? now,
  })  : _store = store,
        _mode = mode,
        _now = now ?? DateTime.now;

  final SessionStore _store;
  final AuthMode _mode;
  final DateTime Function() _now;

  AuthSession? _cached;
  bool _loaded = false;

  Future<AuthSession?> currentSession() async {
    if (!_loaded) {
      try {
        _cached = await _store.load();
        _loaded = true;
      } catch (_) {
        return null; // unreadable storage: signed out, retry next call
      }
    }
    final session = _cached;
    if (session == null) return null;
    final expired = !session.isValidAt(_now().toUtc());
    final devInProduction = session.isDevelopment && _mode != AuthMode.mock;
    if (expired || devInProduction) {
      _cached = null;
      try {
        await _store.clear();
      } catch (_) {
        // Stays invalid in memory; cleared on the next successful sign-out.
      }
      return null;
    }
    return session;
  }

  Future<bool> hasValidSession() async => (await currentSession()) != null;

  /// Starts a session. If it cannot be saved it still counts for this run
  /// (the user will simply sign in again next time).
  Future<void> start(AuthSession session) async {
    if (session.isDevelopment && _mode != AuthMode.mock) {
      throw StateError('A development session is not allowed in this build.');
    }
    _cached = session;
    _loaded = true;
    try {
      await _store.save(session);
    } catch (_) {
      // Kept in memory only.
    }
  }

  /// Ends the session. The in-memory session is always dropped; a storage
  /// error is rethrown so the caller can tell the user.
  Future<void> signOut() async {
    _cached = null;
    _loaded = true;
    await _store.clear();
  }
}
