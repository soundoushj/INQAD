import '../../registration/domain/registration_models.dart';

/// Private storage for [MedicalInfo]. SENSITIVE: never log the values.
abstract class MedicalStore {
  /// Replaces the stored medical info of [profileId].
  Future<void> save(String profileId, MedicalInfo info);

  /// Returns null when nothing is stored. Throws `MedicalDecryptionException`
  /// when something is stored but cannot be decrypted.
  Future<MedicalInfo?> load(String profileId);

  Future<void> delete(String profileId);
}
