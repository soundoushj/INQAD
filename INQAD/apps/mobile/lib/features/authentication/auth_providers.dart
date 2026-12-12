import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import 'data/backend_auth_service.dart';
import 'data/mock_auth_service.dart';
import 'data/secure_session_store.dart';
import 'data/unconfigured_auth_service.dart';
import 'domain/auth_mode.dart';
import 'domain/auth_service.dart';
import 'domain/session_manager.dart';
import 'domain/session_store.dart';

/// `--dart-define=AUTH_MODE=mock` forces the development login.
/// Default: mock in debug/profile builds, unconfigured in release builds.
final authModeProvider = Provider<AuthMode>((ref) => resolveAuthMode(
      const String.fromEnvironment('AUTH_MODE'),
      isRelease: kReleaseMode,
      apiBaseUrl: kApiBaseUrl,
    ));

/// INQAD server client (unconfigured -> every call is `ApiOffline`).
final apiClientProvider = Provider<ApiClient>((ref) {
  final api = ApiClient(
      baseUrl: kApiBaseUrl, sessions: ref.watch(sessionManagerProvider));
  ref.onDispose(api.close);
  return api;
});

final authServiceProvider = Provider<AuthService>((ref) {
  switch (ref.watch(authModeProvider)) {
    case AuthMode.mock:
      return MockAuthService();
    case AuthMode.unconfigured:
      return const UnconfiguredAuthService();
    case AuthMode.backend:
      return BackendAuthService(ref.watch(apiClientProvider));
  }
});

final sessionStoreProvider =
    Provider<SessionStore>((ref) => SecureSessionStore());

final sessionManagerProvider = Provider<SessionManager>((ref) => SessionManager(
      store: ref.watch(sessionStoreProvider),
      mode: ref.watch(authModeProvider),
    ));
