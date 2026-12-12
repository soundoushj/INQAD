import '../../../core/constants/app_constants.dart';
import '../domain/auth_service.dart';
import '../domain/auth_session.dart';

/// DEVELOPMENT ONLY: no SMS is sent. Accepts the fixed code [validCode].
class MockAuthService implements AuthService {
  MockAuthService({
    this.delay = const Duration(milliseconds: 600),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const String validCode = '123456';
  final Duration delay;
  final DateTime Function() _now;

  @override
  bool get isMock => true;

  @override
  Future<void> requestOtp(String phoneE164) async {
    await Future<void>.delayed(delay);
  }

  @override
  Future<OtpVerifyResult> verifyOtp(String phoneE164, String code) async {
    await Future<void>.delayed(delay);
    return code == validCode
        ? OtpVerifyResult.success
        : OtpVerifyResult.invalidCode;
  }

  @override
  Future<AuthSession> createSession(String phoneE164) async {
    final now = _now().toUtc();
    return AuthSession(
      phone: phoneE164,
      issuedAt: now,
      expiresAt: now.add(const Duration(days: AppConstants.sessionLifetimeDays)),
      isDevelopment: true,
    );
  }
}
