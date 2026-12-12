import '../domain/auth_service.dart';
import '../domain/auth_session.dart';

/// Production placeholder: no SMS provider is connected, so every call says
/// so honestly instead of pretending a code was sent.
class UnconfiguredAuthService implements AuthService {
  const UnconfiguredAuthService();

  @override
  bool get isMock => false;

  @override
  Future<void> requestOtp(String phoneE164) =>
      Future.error(const AuthNotConfiguredException());

  @override
  Future<OtpVerifyResult> verifyOtp(String phoneE164, String code) =>
      Future.error(const AuthNotConfiguredException());

  @override
  Future<AuthSession> createSession(String phoneE164) =>
      Future.error(const AuthNotConfiguredException());
}
