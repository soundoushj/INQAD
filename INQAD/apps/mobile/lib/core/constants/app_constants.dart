class AppConstants {
  AppConstants._();

  /// Visible product name (UI, window title). The Android application ID,
  /// Dart package name, database file and secure-storage keys keep their
  /// original `connected_relief` names on purpose: renaming them would make
  /// existing installs lose their data.
  static const String appName = 'INQAD';
  static const int otpLength = 6;
  static const int otpResendSeconds = 30;
  static const int sessionLifetimeDays = 30;
}
