/// Algerian mobile numbers: 9 digits starting with 5, 6 or 7
/// (written locally as 05xx / 06xx / 07xx, so one leading 0 is accepted).
class PhoneValidator {
  PhoneValidator._();

  static final RegExp _national = RegExp(r'^[567]\d{8}$');

  /// Returns the number as +213XXXXXXXXX, or null when invalid.
  static String? normalizeDz(String input) {
    var digits = input.replaceAll(RegExp(r'[\s\-]'), '');
    if (digits.startsWith('0')) digits = digits.substring(1);
    if (!_national.hasMatch(digits)) return null;
    return '+213$digits';
  }

  /// Form validator: error message or null when valid.
  static String? validateDz(String? input) {
    if (input == null || input.trim().isEmpty) {
      return 'Enter your phone number.';
    }
    if (normalizeDz(input) == null) {
      return 'Enter a valid Algerian mobile number (e.g. 555 014 892).';
    }
    return null;
  }

  /// +213555014892 -> +213 555 014 892 (other input returned unchanged).
  static String formatDz(String e164) {
    final m = RegExp(r'^\+213(\d{3})(\d{3})(\d{3})$').firstMatch(e164);
    return m == null ? e164 : '+213 ${m[1]} ${m[2]} ${m[3]}';
  }
}
