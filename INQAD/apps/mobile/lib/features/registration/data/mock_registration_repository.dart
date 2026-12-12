import '../domain/registration_models.dart';
import '../domain/registration_repository.dart';

/// MOCK ONLY: keeps the last submission in memory (lost when the app closes).
class MockRegistrationRepository implements RegistrationRepository {
  MockRegistrationRepository({this.delay = const Duration(milliseconds: 600)});

  final Duration delay;
  RegistrationDraft? lastSubmitted;

  @override
  bool get isMock => true;

  @override
  String get reviewNotice =>
      'MOCK MODE: registration is not sent to a server and is '
      'not saved after the app closes.';

  @override
  Future<void> submit(RegistrationDraft draft) async {
    await Future<void>.delayed(delay);
    lastSubmitted = draft;
  }
}
