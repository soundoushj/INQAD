import '../../../core/utils/age_utils.dart';

/// Pure validators: return an error message, or null when valid.
class RegistrationValidators {
  RegistrationValidators._();

  static String? fullName(String? v) {
    final t = v?.trim() ?? '';
    if (t.isEmpty) return 'Enter your full name.';
    if (t.length < 2) return 'Name is too short.';
    return null;
  }

  static String? requiredText(String? v, String message) =>
      (v == null || v.trim().isEmpty) ? message : null;

  /// Optional field: empty is valid.
  static String? email(String? v) {
    final t = v?.trim() ?? '';
    if (t.isEmpty) return null;
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)
        ? null
        : 'Enter a valid email address.';
  }

  static String? dateOfBirth(DateTime? dob, DateTime now) {
    if (dob == null) return 'Select your date of birth.';
    final age = ageFromDob(dob, now);
    if (age == null) return 'Date of birth cannot be in the future.';
    if (age > 120) return 'Check the date of birth.';
    return null;
  }

  static String? count(String? v, {int min = 0, int max = 30}) {
    final n = int.tryParse(v?.trim() ?? '');
    if (n == null) return 'Enter a number.';
    if (n < min || n > max) return 'Must be between $min and $max.';
    return null;
  }

  static String? familyComposition({
    required int members,
    required int children,
    required int elderly,
    required int disabled,
  }) {
    if (children + elderly > members) {
      return 'Children and elderly people cannot exceed the number of '
          'family members.';
    }
    if (disabled > members) {
      return 'People with disabilities cannot exceed the number of '
          'family members.';
    }
    return null;
  }

  static String? memberAge(String? v) => count(v, min: 0, max: 120);
}
