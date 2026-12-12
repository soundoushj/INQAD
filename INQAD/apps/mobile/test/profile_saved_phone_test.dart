import 'package:connected_relief/core/storage/app_database.dart';
import 'package:connected_relief/features/medical/data/encrypted_medical_store.dart';
import 'package:connected_relief/features/profile/data/local_profile_repository.dart';
import 'package:connected_relief/features/registration/domain/registration_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/in_memory_key_store.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase appDb;
  late LocalProfileRepository repo;

  setUp(() async {
    appDb = await AppDatabase.open(
        path: inMemoryDatabasePath, factory: databaseFactoryFfi);
    repo = LocalProfileRepository(
      db: appDb.db,
      medicalStore:
          EncryptedMedicalStore(db: appDb.db, keyStore: InMemoryKeyStore()),
    );
  });

  tearDown(() async => appDb.close());

  test('savedPhone is null until a profile is saved, then the phone', () async {
    expect(await repo.savedPhone(), isNull);
    await repo.saveRegistration(RegistrationDraft(
      personal: PersonalInfo(
        fullName: 'Amina Benali',
        dateOfBirth: DateTime(1984, 3, 14),
        gender: Gender.female,
        nationality: 'Algerian',
        phone: '+213555014892',
      ),
    ));
    expect(await repo.savedPhone(), '+213555014892');
    await repo.delete();
    expect(await repo.savedPhone(), isNull);
  });
}
