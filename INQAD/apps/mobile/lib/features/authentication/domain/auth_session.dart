import 'dart:convert';

/// Proof that the phone number was verified on this device.
class AuthSession {
  const AuthSession({
    required this.phone,
    required this.issuedAt,
    required this.expiresAt,
    required this.isDevelopment,
    this.token,
    this.refreshToken,
    this.userId,
    this.accessExpiresAt,
  });

  final String phone; // E.164
  final DateTime issuedAt;
  final DateTime expiresAt;

  /// True for sessions issued by the mock service. Never accepted by a
  /// build that is not in mock mode.
  final bool isDevelopment;

  /// Server token, once a backend exists. Null for development sessions.
  final String? token;

  /// Server refresh token (rotated on every refresh) and account id.
  final String? refreshToken;
  final String? userId;

  /// When [token] stops being accepted; refresh shortly before.
  final DateTime? accessExpiresAt;

  bool get isServerSession => token != null && refreshToken != null;

  bool accessValidAt(DateTime now) =>
      token != null &&
      accessExpiresAt != null &&
      now.isBefore(accessExpiresAt!.subtract(const Duration(seconds: 60)));

  AuthSession withTokens({
    required String token,
    required String refreshToken,
    required DateTime accessExpiresAt,
  }) =>
      AuthSession(
        phone: phone,
        issuedAt: issuedAt,
        expiresAt: expiresAt,
        isDevelopment: isDevelopment,
        token: token,
        refreshToken: refreshToken,
        userId: userId,
        accessExpiresAt: accessExpiresAt,
      );

  bool isValidAt(DateTime now) => now.isBefore(expiresAt);

  String toJson() => jsonEncode({
        'phone': phone,
        'issuedAt': issuedAt.millisecondsSinceEpoch,
        'expiresAt': expiresAt.millisecondsSinceEpoch,
        'isDevelopment': isDevelopment,
        'token': token,
        if (refreshToken != null) 'refreshToken': refreshToken,
        if (userId != null) 'userId': userId,
        if (accessExpiresAt != null)
          'accessExpiresAt': accessExpiresAt!.millisecondsSinceEpoch,
      });

  /// Null when [raw] is not a well-formed session.
  static AuthSession? tryParse(String raw) {
    try {
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return null;
      final phone = map['phone'];
      final issued = map['issuedAt'];
      final expires = map['expiresAt'];
      final dev = map['isDevelopment'];
      final token = map['token'];
      final refresh = map['refreshToken'];
      final userId = map['userId'];
      final accessExp = map['accessExpiresAt'];
      if (phone is! String ||
          phone.isEmpty ||
          issued is! int ||
          expires is! int ||
          dev is! bool ||
          (token != null && token is! String) ||
          (refresh != null && refresh is! String) ||
          (userId != null && userId is! String) ||
          (accessExp != null && accessExp is! int)) {
        return null;
      }
      return AuthSession(
        phone: phone,
        issuedAt: DateTime.fromMillisecondsSinceEpoch(issued, isUtc: true),
        expiresAt: DateTime.fromMillisecondsSinceEpoch(expires, isUtc: true),
        isDevelopment: dev,
        token: token as String?,
        refreshToken: refresh as String?,
        userId: userId as String?,
        accessExpiresAt: accessExp == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(accessExp as int,
                isUtc: true),
      );
    } catch (_) {
      return null;
    }
  }

  /// Never prints the token.
  @override
  String toString() => 'AuthSession(dev: $isDevelopment, expires: $expiresAt)';
}
