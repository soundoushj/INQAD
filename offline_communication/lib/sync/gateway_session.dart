import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'backend_gateway.dart';

/// Server address and sign-in of the standalone mesh app (relay / rescue
/// phones). Tokens stay in secure storage. The INQAD beneficiary app does not
/// use this: it hands its own session to [BackendGateway].
class GatewaySession {
  GatewaySession._();

  static final instance = GatewaySession._();
  static const _key = 'inqad.gateway.v1';
  static const defaultUrl =
      String.fromEnvironment('API_BASE_URL', defaultValue: '');

  final _storage = const FlutterSecureStorage();
  Map<String, dynamic>? _state;

  Future<Map<String, dynamic>> _load() async {
    if (_state != null) return _state!;
    try {
      final raw = await _storage.read(key: _key);
      _state = raw == null ? {} : jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      _state = {};
    }
    return _state!;
  }

  Future<void> _save() => _storage.write(key: _key, value: jsonEncode(_state));

  Future<String> baseUrl() async =>
      (await _load())['baseUrl'] as String? ?? defaultUrl;
  Future<String?> who() async => (await _load())['who'] as String?;
  Future<String?> role() async => (await _load())['role'] as String?;
  Future<bool> get isSignedIn async => (await _load())['refresh'] != null;

  /// Signs in with an INQAD account: APC admin (email) for a rescue phone,
  /// or a beneficiary (phone) for a relay.
  Future<void> signIn(String url, String login, String password) async {
    final base = url.trim().replaceAll(RegExp(r'/+$'), '');
    final isEmail = login.contains('@');
    final data = await _post(base, '/auth/login', {
      if (isEmail) 'email': login.trim() else 'phone': login.trim(),
      'password': password,
      'client': 'mobile',
    });
    final user = data['user'] as Map<String, dynamic>;
    _state = {
      'baseUrl': base,
      'access': data['access_token'],
      'refresh': data['refresh_token'],
      'expires': DateTime.now()
          .add(Duration(seconds: (data['expires_in'] as int) - 60))
          .millisecondsSinceEpoch,
      'who': user['email'] ?? user['phone'],
      'role': user['role'],
      'userId': user['id'],
    };
    await _save();
    await gateway().linkDevice(user['id'] as String).catchError((_) {});
  }

  Future<void> signOut() async {
    _state = {'baseUrl': await baseUrl()};
    await _save();
  }

  /// A valid access token, refreshed when needed; null when signed out.
  Future<String?> accessToken() async {
    final s = await _load();
    if (s['refresh'] == null) return null;
    if ((s['expires'] as int? ?? 0) > DateTime.now().millisecondsSinceEpoch) {
      return s['access'] as String?;
    }
    try {
      final data = await _post(
          s['baseUrl'] as String, '/auth/refresh', {'refresh_token': s['refresh']});
      s['access'] = data['access_token'];
      s['refresh'] = data['refresh_token'];
      s['expires'] = DateTime.now()
          .add(Duration(seconds: (data['expires_in'] as int) - 60))
          .millisecondsSinceEpoch;
      await _save();
      return s['access'] as String?;
    } on GatewayHttpException catch (e) {
      if (e.status == 401) await signOut();
      return null;
    }
  }

  BackendGateway gateway() => BackendGateway(
      baseUrl: _state?['baseUrl'] as String? ?? defaultUrl,
      accessToken: accessToken);

  /// One upload round; null when not signed in or the server is unreachable.
  Future<GatewayReport?> syncNow() async {
    if (!await isSignedIn) return null;
    final g = gateway();
    try {
      if (!await g.isReachable()) return null;
      return await g.sync(rescue: await role() == 'admin');
    } finally {
      g.close();
    }
  }

  static Future<Map<String, dynamic>> _post(
      String base, String path, Map<String, dynamic> body) async {
    final client = HttpClient();
    try {
      final req = await client
          .postUrl(Uri.parse('$base$path'))
          .timeout(const Duration(seconds: 15));
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(body)));
      final res = await req.close().timeout(const Duration(seconds: 15));
      final text = await utf8.decodeStream(res);
      final data = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
      if (res.statusCode != 200) {
        final m = data is Map ? data : const {};
        throw GatewayHttpException(res.statusCode,
            m['code'] as String? ?? 'error', m['message'] as String? ?? text);
      }
      return data as Map<String, dynamic>;
    } finally {
      client.close(force: true);
    }
  }
}
