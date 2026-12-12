import '../../registration/domain/registration_models.dart';

/// The one beneficiary profile stored on this device. SENSITIVE (contains
/// medical data): never log the values.
abstract class ProfileRepository {
  /// Atomically saves (or replaces) the registration. On any failure the
  /// previously saved registration, if any, is left exactly as it was.
  /// Throws [ArgumentError] when the draft is incomplete.
  Future<void> saveRegistration(RegistrationDraft draft);

  /// Null when nothing is saved. Throws `MedicalDecryptionException` when the
  /// medical data is saved but cannot be decrypted (e.g. the key was lost).
  Future<RegistrationDraft?> load();

  Future<bool> exists();

  /// The phone number (E.164) of the saved profile, or null when none is
  /// saved. Does not touch (or decrypt) any medical data.
  Future<String?> savedPhone();

  /// Removes the profile, its family members and its medical data.
  Future<void> delete();
}
