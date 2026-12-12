import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../authentication/auth_providers.dart';
import '../authentication/domain/auth_mode.dart';
import '../profile/profile_providers.dart';
import 'data/local_registration_repository.dart';
import 'domain/registration_models.dart';
import 'domain/registration_repository.dart';

class RegistrationDraftNotifier extends Notifier<RegistrationDraft> {
  @override
  RegistrationDraft build() => const RegistrationDraft();

  void setPhone(String phone) => state =
      state.copyWith(personal: state.personal.withPhone(phone));

  void savePersonal(PersonalInfo p) => state = state.copyWith(personal: p);

  void saveFamily(FamilyInfo f) => state = state.copyWith(family: f);

  void saveMedical(MedicalInfo m) => state = state.copyWith(medical: m);
}

/// In-memory working copy while the user fills in the steps. The confirmed
/// registration is persisted by `registrationRepositoryProvider`.
final registrationDraftProvider =
    NotifierProvider<RegistrationDraftNotifier, RegistrationDraft>(
        RegistrationDraftNotifier.new);

/// Saves the registration on this device (SQLite + encrypted medical data).
/// Nothing is sent to a server: replace/extend once the backend contract
/// exists. Tests override this with `MockRegistrationRepository`.
final registrationRepositoryProvider = Provider<RegistrationRepository>(
    (ref) => LocalRegistrationRepository(ref.watch(profileRepositoryProvider),
        sendsToServer: ref.watch(authModeProvider) == AuthMode.backend));
