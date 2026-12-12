import 'package:connected_relief/features/authentication/domain/auth_session.dart';
import 'package:connected_relief/features/authentication/domain/session_store.dart';

/// Test double for [SessionStore]: no platform, with failure switches.
class InMemorySessionStore implements SessionStore {
  InMemorySessionStore([this.stored]);

  AuthSession? stored;
  int loadCount = 0;
  bool failLoad = false;
  bool failSave = false;
  bool failClear = false;

  @override
  Future<AuthSession?> load() async {
    loadCount++;
    if (failLoad) throw StateError('load failed');
    return stored;
  }

  @override
  Future<void> save(AuthSession session) async {
    if (failSave) throw StateError('save failed');
    stored = session;
  }

  @override
  Future<void> clear() async {
    if (failClear) throw StateError('clear failed');
    stored = null;
  }
}
