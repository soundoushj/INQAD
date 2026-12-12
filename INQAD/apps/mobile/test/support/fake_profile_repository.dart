import 'package:connected_relief/features/profile/domain/profile_repository.dart';
import 'package:connected_relief/features/registration/domain/registration_models.dart';

/// Test double: only the saved phone matters for the sign-in gate.
class FakeProfileRepository implements ProfileRepository {
  FakeProfileRepository({this.phone});

  String? phone;
  bool failSavedPhone = false;

  @override
  Future<String?> savedPhone() async {
    if (failSavedPhone) throw StateError('db unavailable');
    return phone;
  }

  @override
  Future<bool> exists() async => phone != null;

  @override
  Future<RegistrationDraft?> load() async => null;

  @override
  Future<void> saveRegistration(RegistrationDraft draft) async {}

  @override
  Future<void> delete() async => phone = null;
}
