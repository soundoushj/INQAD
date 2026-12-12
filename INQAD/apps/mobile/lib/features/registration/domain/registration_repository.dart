import 'registration_models.dart';

/// Replaceable. Real implementation waits for the backend contract
/// (do NOT invent endpoints). Handles sensitive data: never log [draft].
abstract class RegistrationRepository {
  /// True when nothing is sent to a server or stored permanently.
  bool get isMock;

  /// Text shown at the top of the Review step (empty = no notice). Must tell
  /// the user honestly where their registration ends up.
  String get reviewNotice;

  /// Throws on failure.
  Future<void> submit(RegistrationDraft draft);
}
