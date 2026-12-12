import '../../registration/domain/registration_models.dart';
import '../domain/profile_repository.dart';

/// Lets synchronous providers hand out a [ProfileRepository] while the real
/// one (which needs the database to be opened first) is resolved on first use.
class DeferredProfileRepository implements ProfileRepository {
  DeferredProfileRepository(this._resolve);

  final Future<ProfileRepository> Function() _resolve;

  @override
  Future<void> saveRegistration(RegistrationDraft draft) async =>
      (await _resolve()).saveRegistration(draft);

  @override
  Future<RegistrationDraft?> load() async => (await _resolve()).load();

  @override
  Future<bool> exists() async => (await _resolve()).exists();

  @override
  Future<String?> savedPhone() async => (await _resolve()).savedPhone();

  @override
  Future<void> delete() async => (await _resolve()).delete();
}
