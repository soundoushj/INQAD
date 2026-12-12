/// Last-line safety net: queue payloads are stored as plain JSON, so they must
/// never carry medical data (that lives only in the encrypted medical store).
///
/// It checks KEY NAMES only (case, `_` and `-` ignored), recursively. It cannot
/// inspect free text a user typed into a message; callers must still keep
/// medical fields out of payloads.
class QueuePayloadGuard {
  QueuePayloadGuard._();

  static const Set<String> _forbidden = {
    'bloodtype',
    'medicalinfo',
    'medicalprofile',
    'medicalconditions',
    'conditions',
    'allergies',
    'medications',
    'currentmedications',
    'specialneeds',
    'declinedtoprovide',
  };

  static String _normalize(String key) =>
      key.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  /// Returns the first offending key found, or null when the payload is fine.
  static String? findForbiddenKey(Object? node) {
    if (node is Map) {
      for (final entry in node.entries) {
        final key = entry.key.toString();
        if (_forbidden.contains(_normalize(key))) return key;
        final nested = findForbiddenKey(entry.value);
        if (nested != null) return nested;
      }
    } else if (node is Iterable) {
      for (final item in node) {
        final nested = findForbiddenKey(item);
        if (nested != null) return nested;
      }
    }
    return null;
  }
}
