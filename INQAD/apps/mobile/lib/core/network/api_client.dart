import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../features/authentication/domain/auth_session.dart';
import '../../features/authentication/domain/session_manager.dart';

/// `--dart-define=API_BASE_URL=https://api.example.dz/api/v1`
/// (Android emulator talking to a server on the dev machine:
/// `http://10.0.2.2:8000/api/v1`).
const String kApiBaseUrl = String.fromEnvironment('API_BASE_URL');

/// The server could not be reached (no internet, timeout, DNS...). Callers
/// keep the work queued and retry later; nothing was stored on the server.
class ApiOffline implements Exception {
  const ApiOffline(this.reason);
  final String reason;
  @override
  String toString() => 'ApiOffline($reason)';
}

/// The server answered with an error (`{"code","message"}` body).
class ApiException implements Exception {
  ApiException(this.status, this.code, this.message, [this.body]);
  final int status;
  final String code;
  final String message;
  final Object? body;

  bool get isAuth => status == 401;

  /// Worth retrying later with the same request (server busy / rate limit).
  bool get isTransient => status == 429 || status >= 500;

  @override
  String toString() => 'ApiException($status $code)';
}

class ApiResponse {
  ApiResponse(this.status, this.data);
  final int status;
  final Object? data;

  Map<String, dynamic> get json =>
      data is Map<String, dynamic> ? data as Map<String, dynamic> : const {};
  List<dynamic> get list => data is List ? data as List : const [];
}

/// JSON client for the INQAD API. Authenticated calls use the session's
/// Bearer token, refreshed once on expiry (the rotated refresh token is saved
/// through [SessionManager]). A refused refresh signs the user out.
class ApiClient {
  ApiClient({
    required String baseUrl,
    required SessionManager sessions,
    HttpClient? client,
    this.timeout = const Duration(seconds: 20),
    DateTime Function()? now,
  })  : baseUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
        _sessions = sessions,
        _client = client ?? (HttpClient()..connectionTimeout = timeout),
        _now = now ?? DateTime.now;

  final String baseUrl;
  final Duration timeout;
  final SessionManager _sessions;
  final HttpClient _client;
  final DateTime Function() _now;
  Future<String?>? _refreshing;

  bool get isConfigured => baseUrl.isNotEmpty;

  Future<bool> isReachable() async {
    try {
      final r = await send('GET', '/health',
          auth: false, wait: const Duration(seconds: 6));
      return r.status == 200;
    } on ApiOffline {
      return false;
    } on ApiException {
      return false;
    }
  }

  Future<ApiResponse> get(String path) => send('GET', path);
  Future<ApiResponse> post(String path, [Object? body]) =>
      send('POST', path, body: body);
  Future<ApiResponse> patch(String path, Object body) =>
      send('PATCH', path, body: body);
  Future<ApiResponse> put(String path, Object body) =>
      send('PUT', path, body: body);
  Future<ApiResponse> delete(String path) => send('DELETE', path);

  /// Throws [ApiOffline] or [ApiException]; returns 2xx responses only.
  Future<ApiResponse> send(String method, String path,
      {Object? body, bool auth = true, Duration? wait}) async {
    if (!isConfigured) throw const ApiOffline('no server configured');
    String? token;
    if (auth) {
      token = await accessToken();
      if (token == null) {
        throw ApiException(401, 'not_authenticated', 'Please sign in again.');
      }
    }
    var r = await _raw(method, path, body, token, wait);
    if (auth && r.status == 401) {
      token = await accessToken(forceRefresh: true);
      if (token == null) {
        throw ApiException(401, 'session_expired', 'Please sign in again.');
      }
      r = await _raw(method, path, body, token, wait);
    }
    if (r.status >= 200 && r.status < 300) return r;
    final j = r.json;
    throw ApiException(r.status, j['code'] as String? ?? 'http_${r.status}',
        j['message'] as String? ?? 'The request failed.', r.data);
  }

  /// A usable access token, refreshing it when it is about to expire.
  /// Null when signed out or when the server refused the refresh token.
  Future<String?> accessToken({bool forceRefresh = false}) async {
    final s = await _sessions.currentSession();
    if (s == null || !s.isServerSession) return null;
    if (!forceRefresh && s.accessValidAt(_now().toUtc())) return s.token;
    // One refresh at a time: the refresh token is single-use.
    return _refreshing ??= _refresh(s).whenComplete(() => _refreshing = null);
  }

  Future<String?> _refresh(AuthSession s) async {
    final r = await _raw('POST', '/auth/refresh',
        {'refresh_token': s.refreshToken}, null, null);
    if (r.status == 200) {
      final j = r.json;
      await _sessions.start(s.withTokens(
        token: j['access_token'] as String,
        refreshToken: j['refresh_token'] as String,
        accessExpiresAt: _now()
            .toUtc()
            .add(Duration(seconds: (j['expires_in'] as num).toInt())),
      ));
      return j['access_token'] as String;
    }
    if (r.status == 401 || r.status == 403) {
      try {
        await _sessions.signOut();
      } catch (_) {}
      return null;
    }
    throw ApiException(r.status, r.json['code'] as String? ?? 'refresh_failed',
        'Could not refresh the session.');
  }

  Future<ApiResponse> _raw(String method, String path, Object? body,
      String? token, Duration? wait) async {
    final limit = wait ?? timeout;
    try {
      final req =
          await _client.openUrl(method, Uri.parse('$baseUrl$path')).timeout(limit);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (token != null) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(jsonEncode(body)));
      }
      final res = await req.close().timeout(limit);
      final text = await utf8.decodeStream(res).timeout(limit);
      Object? data;
      if (text.isNotEmpty) {
        try {
          data = jsonDecode(text);
        } catch (_) {
          data = text;
        }
      }
      return ApiResponse(res.statusCode, data);
    } on SocketException catch (e) {
      throw ApiOffline(e.osError?.message ?? e.message);
    } on TimeoutException {
      throw const ApiOffline('timeout');
    } on HttpException catch (e) {
      throw ApiOffline(e.message);
    } on HandshakeException catch (e) {
      throw ApiOffline(e.message);
    }
  }

  void close() => _client.close(force: true);
}
