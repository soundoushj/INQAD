import '../../../core/network/api_client.dart';
import '../../../core/constants/app_constants.dart';
import '../domain/auth_service.dart';
import '../domain/auth_session.dart';

/// Phone + SMS code sign-in against the INQAD server
/// (`/auth/otp/request` and `/auth/otp/verify` with `purpose: mobile`).
/// The first successful verification creates the beneficiary account.
class BackendAuthService implements AuthService {
  BackendAuthService(this._api, {DateTime Function()? now})
      : _now = now ?? DateTime.now;

  final ApiClient _api;
  final DateTime Function() _now;
  final Map<String, Map<String, dynamic>> _verified = {};

  @override
  bool get isMock => false;

  static const _offline = AuthFailure(
      'No internet connection. Connect to the internet to sign in; '
      'emergency alerts still work offline once you are signed in.');

  @override
  Future<void> requestOtp(String phoneE164) async {
    try {
      await _api.send('POST', '/auth/otp/request',
          body: {'phone': phoneE164, 'purpose': 'mobile'}, auth: false);
    } on ApiOffline {
      throw _offline;
    } on ApiException catch (e) {
      throw AuthFailure(e.message);
    }
  }

  @override
  Future<OtpVerifyResult> verifyOtp(String phoneE164, String code) async {
    try {
      final r = await _api.send('POST', '/auth/otp/verify',
          body: {'phone': phoneE164, 'purpose': 'mobile', 'code': code},
          auth: false);
      _verified[phoneE164] = r.json;
      return OtpVerifyResult.success;
    } on ApiOffline {
      throw _offline;
    } on ApiException catch (e) {
      if (e.code == 'invalid_code') return OtpVerifyResult.invalidCode;
      if (e.status == 429) throw AuthFailure(e.message);
      return OtpVerifyResult.failure;
    }
  }

  @override
  Future<AuthSession> createSession(String phoneE164) async {
    final j = _verified.remove(phoneE164);
    if (j == null) throw const AuthFailure('Verify the code first.');
    final now = _now().toUtc();
    final user = j['user'] as Map<String, dynamic>? ?? const {};
    return AuthSession(
      phone: phoneE164,
      issuedAt: now,
      // The refresh token lives as long as the server's mobile session.
      expiresAt: now.add(const Duration(days: AppConstants.sessionLifetimeDays)),
      isDevelopment: false,
      token: j['access_token'] as String,
      refreshToken: j['refresh_token'] as String,
      userId: user['id'] as String?,
      accessExpiresAt:
          now.add(Duration(seconds: (j['expires_in'] as num).toInt())),
    );
  }
}
