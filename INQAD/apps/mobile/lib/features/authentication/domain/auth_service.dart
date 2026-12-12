import 'auth_session.dart';

enum OtpVerifyResult { success, invalidCode, expired, failure }

/// Thrown by [AuthService] implementations when no SMS provider/backend is
/// connected in this build.
class AuthNotConfiguredException implements Exception {
  const AuthNotConfiguredException();
  String get message =>
      'No SMS verification service is connected to this build.';
  @override
  String toString() => 'AuthNotConfiguredException: $message';
}

/// A sign-in step failed for a reason the user should read (no internet,
/// wait before asking for another code...).
class AuthFailure implements Exception {
  const AuthFailure(this.message);
  final String message;
  @override
  String toString() => 'AuthFailure: $message';
}

/// Replaceable authentication contract. The UI depends only on this.
/// When the backend supports phone + SMS OTP, add a new implementation
/// and switch it in `authServiceProvider`. Do NOT invent endpoints here.
abstract class AuthService {
  /// True when no real SMS is sent / verified. UI shows a mock banner.
  bool get isMock;

  /// Ask for a code for [phoneE164] (e.g. +213555014892). Throws on failure.
  Future<void> requestOtp(String phoneE164);

  Future<OtpVerifyResult> verifyOtp(String phoneE164, String code);

  /// Called only after [verifyOtp] returned success. A real backend returns
  /// its token inside the session.
  Future<AuthSession> createSession(String phoneE164);
}
