import '../../profile/domain/profile_repository.dart';
import '../domain/registration_models.dart';
import '../domain/registration_repository.dart';

/// Saves the confirmed registration on this device. When a server is
/// configured, `ProfileSync` uploads it (see `features/sync`).
class LocalRegistrationRepository implements RegistrationRepository {
  LocalRegistrationRepository(this._profiles, {this.sendsToServer = false});

  static const String notice =
      'Saved on this device only. Sending to relief teams is not connected yet.';
  static const String serverNotice =
      'Saved on this device and sent securely to your municipality (APC) '
      'as soon as you are online. Medical details are visible only to you.';

  final ProfileRepository _profiles;

  /// True when the INQAD server is configured: the sync uploads it.
  final bool sendsToServer;

  @override
  bool get isMock => false;

  @override
  String get reviewNotice => sendsToServer ? serverNotice : notice;

  @override
  Future<void> submit(RegistrationDraft draft) =>
      _profiles.saveRegistration(draft);
}
