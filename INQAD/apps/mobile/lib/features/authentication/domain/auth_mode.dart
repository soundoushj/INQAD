/// Which authentication backend this build uses.
enum AuthMode {
  /// Development only: no SMS is sent, a fixed test code is accepted.
  mock,

  /// No server is configured in this build, so nobody can sign in.
  unconfigured,

  /// The INQAD server (`--dart-define=API_BASE_URL=https://host/api/v1`):
  /// real SMS codes, server tokens, data synchronisation.
  backend,
}

/// Resolves the mode from `--dart-define=AUTH_MODE=...` and
/// `--dart-define=API_BASE_URL=...`.
///
/// * `mock` -> `mock` (explicit opt-in, e.g. for a demo APK)
/// * empty or `backend`, with an API URL -> `backend`
/// * empty, no API URL -> `mock` in debug/profile builds, `unconfigured` in
///   release builds
/// * anything else (or `backend` without a URL) -> `unconfigured` (fail closed)
AuthMode resolveAuthMode(String define,
    {required bool isRelease, String apiBaseUrl = ''}) {
  final hasApi = apiBaseUrl.trim().isNotEmpty;
  switch (define.trim().toLowerCase()) {
    case 'mock':
      return AuthMode.mock;
    case '':
      if (hasApi) return AuthMode.backend;
      return isRelease ? AuthMode.unconfigured : AuthMode.mock;
    case 'backend':
      return hasApi ? AuthMode.backend : AuthMode.unconfigured;
    default:
      return AuthMode.unconfigured;
  }
}
