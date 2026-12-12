import 'dart:convert';
import 'dart:typed_data';

import 'package:connected_relief/core/security/encryption_key_store.dart';
import 'package:connected_relief/core/security/medical_cipher.dart';
import 'package:connected_relief/core/storage/app_database.dart';
import 'package:connected_relief/core/storage/db_schema.dart';
import 'package:connected_relief/features/medical/data/encrypted_medical_store.dart';
import 'package:connected_relief/features/profile/data/deferred_profile_repository.dart';
import 'package:connected_relief/features/profile/data/local_profile_repository.dart';
import 'package:connected_relief/features/registration/data/local_registration_repository.dart';
import 'package:connected_relief/features/registration/domain/registration_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/in_memory_key_store.dart';
import 'support/throwing_key_store.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase appDb;
  late Database db;
  late LocalProfileRepository repo;
  var now = DateTime.utc(2026, 12, 11, 10);

  LocalProfileRepository repoWith(EncryptionKeyStore keyStore) => LocalProfileRepository(
        db: db,
        medicalStore: EncryptedMedicalStore(db: db, keyStore: keyStore),
        clock: () => now,
      );

  RegistrationDraft draft({
    String name = 'Amina Benali',
    String allergies = 'Penicillin',
    int motherAge = 71,
    List<FamilyMember>? members,
  }) =>
      RegistrationDraft(
        personal: PersonalInfo(
          fullName: name,
          dateOfBirth: DateTime(1984, 3, 14),
          gender: Gender.female,
          nationality: 'Algerian',
          phone: '+213555014892',
          email: 'amina.benali@reliefmail.org',
          idNumber: '1084-0314-92',
        ),
        family: FamilyInfo(
          membersCount: 4,
          childrenCount: 2,
          elderlyCount: 1,
          disabilitiesCount: 0,
          members: members ??
              [
                const FamilyMember(
                    id: 'm-1',
                    name: 'Yasmine Benali',
                    relationship: Relationship.daughter,
                    age: 8),
                FamilyMember(
                    id: 'm-2',
                    name: 'Zohra Benali',
                    relationship: Relationship.mother,
                    age: motherAge,
                    note: 'Uses reading glasses'),
              ],
        ),
        medical: MedicalInfo(
          bloodType: BloodType.oPos,
          conditions: 'Mild asthma',
          allergies: allergies,
          medications: 'Albuterol inhaler as needed',
        ),
      );

  Future<int> count(String table) async =>
      (await db.query(table)).length;

  setUp(() async {
    now = DateTime.utc(2026, 12, 11, 10);
    appDb = await AppDatabase.open(
        path: inMemoryDatabasePath, factory: databaseFactoryFfi);
    db = appDb.db;
    repo = repoWith(InMemoryKeyStore());
  });

  tearDown(() async => appDb.close());

  group('save and load', () {
    test('nothing saved yet', () async {
      expect(await repo.exists(), isFalse);
      expect(await repo.load(), isNull);
    });

    test('round trip keeps every field', () async {
      await repo.saveRegistration(draft());
      expect(await repo.exists(), isTrue);

      final loaded = (await repo.load())!;
      expect(loaded.personal.fullName, 'Amina Benali');
      expect(loaded.personal.dateOfBirth, DateTime(1984, 3, 14));
      expect(loaded.personal.gender, Gender.female);
      expect(loaded.personal.nationality, 'Algerian');
      expect(loaded.personal.phone, '+213555014892');
      expect(loaded.personal.email, 'amina.benali@reliefmail.org');
      expect(loaded.personal.idNumber, '1084-0314-92');
      expect(loaded.family.membersCount, 4);
      expect(loaded.family.childrenCount, 2);
      expect(loaded.family.elderlyCount, 1);
      expect(loaded.family.disabilitiesCount, 0);
      expect(loaded.family.members.map((m) => m.id), ['m-1', 'm-2']);
      expect(loaded.family.members[1].relationship, Relationship.mother);
      expect(loaded.family.members[1].note, 'Uses reading glasses');
      expect(loaded.medical.bloodType, BloodType.oPos);
      expect(loaded.medical.conditions, 'Mild asthma');
      expect(loaded.medical.allergies, 'Penicillin');
      expect(loaded.medical.medications, 'Albuterol inhaler as needed');
    });

    test('optional fields and an empty medical record round trip', () async {
      final d = RegistrationDraft(
        personal: PersonalInfo(
          fullName: 'Karim',
          dateOfBirth: DateTime(2000, 1, 2),
          gender: Gender.male,
          nationality: 'Algerian',
          phone: '+213555014893',
        ),
      );
      await repo.saveRegistration(d);
      final loaded = (await repo.load())!;
      expect(loaded.personal.email, '');
      expect(loaded.personal.idNumber, '');
      expect(loaded.family.members, isEmpty);
      expect(loaded.medical.hasContent, isFalse);
    });

    test('medical data is stored as ciphertext only', () async {
      await repo.saveRegistration(draft());
      final plain = StringBuffer();
      for (final table in [
        DbSchema.profileTable,
        DbSchema.familyMembersTable,
        DbSchema.requestQueueTable,
      ]) {
        for (final row in await db.query(table)) {
          plain.write(row.values.join('|'));
        }
      }
      final cipher = (await db.query(DbSchema.medicalProfileTable))
          .single['ciphertext']! as Uint8List;
      final everything = plain.toString() + latin1.decode(cipher);
      for (final secret in ['Penicillin', 'asthma', 'Albuterol']) {
        expect(everything.contains(secret), isFalse, reason: secret);
      }
    });

    test('an incomplete draft is rejected and nothing is written', () async {
      await expectLater(
          repo.saveRegistration(const RegistrationDraft()),
          throwsArgumentError);
      expect(await count(DbSchema.profileTable), 0);
      expect(await count(DbSchema.medicalProfileTable), 0);
    });
  });

  group('replacement', () {
    test('a second save replaces data and keeps the same profile', () async {
      await repo.saveRegistration(draft());
      final first = (await db.query(DbSchema.profileTable)).single;

      now = DateTime.utc(2026, 12, 12, 9);
      await repo.saveRegistration(draft(
        name: 'Amina B. Benali',
        allergies: 'None',
        members: [
          const FamilyMember(
              id: 'm-9',
              name: 'Sami Benali',
              relationship: Relationship.son,
              age: 5),
        ],
      ));

      final profiles = await db.query(DbSchema.profileTable);
      expect(profiles, hasLength(1));
      expect(profiles.single['id'], first['id']);
      expect(profiles.single['created_at'], first['created_at']);
      expect(profiles.single['updated_at'], now.millisecondsSinceEpoch);
      expect(await count(DbSchema.familyMembersTable), 1);
      expect(await count(DbSchema.medicalProfileTable), 1);

      final loaded = (await repo.load())!;
      expect(loaded.personal.fullName, 'Amina B. Benali');
      expect(loaded.family.members.single.name, 'Sami Benali');
      expect(loaded.medical.allergies, 'None');
    });
  });

  group('atomicity (rollback)', () {
    Future<void> expectOriginalIntact() async {
      final loaded = (await repo.load())!;
      expect(loaded.personal.fullName, 'Amina Benali');
      expect(loaded.family.members.map((m) => m.id), ['m-1', 'm-2']);
      expect(loaded.family.members[1].age, 71);
      expect(loaded.medical.allergies, 'Penicillin');
      expect(await count(DbSchema.profileTable), 1);
      expect(await count(DbSchema.medicalProfileTable), 1);
      expect(
          (await db.query(DbSchema.profileTable)).single['updated_at'],
          DateTime.utc(2026, 12, 11, 10).millisecondsSinceEpoch);
    }

    test('encryption failure rolls back and keeps the old registration',
        () async {
      await repo.saveRegistration(draft());
      now = DateTime.utc(2026, 12, 12);

      final broken = repoWith(ThrowingKeyStore());
      await expectLater(
          broken.saveRegistration(
              draft(name: 'Changed Name', allergies: 'Changed', motherAge: 72)),
          throwsA(isA<StateError>()));

      await expectOriginalIntact();
    });

    test('a database failure midway rolls back and keeps the old registration',
        () async {
      await repo.saveRegistration(draft());
      now = DateTime.utc(2026, 12, 12);

      // Age 130 violates the CHECK constraint after the profile was updated.
      await expectLater(
          repo.saveRegistration(draft(name: 'Changed Name', motherAge: 130)),
          throwsA(isA<DatabaseException>()));

      await expectOriginalIntact();
    });

    test('a failed first save leaves the database empty', () async {
      final broken = repoWith(ThrowingKeyStore());
      await expectLater(
          broken.saveRegistration(draft()), throwsA(isA<StateError>()));
      expect(await count(DbSchema.profileTable), 0);
      expect(await count(DbSchema.familyMembersTable), 0);
      expect(await count(DbSchema.medicalProfileTable), 0);
    });
  });

  group('deletion', () {
    test('delete removes profile, family and medical data', () async {
      await repo.saveRegistration(draft());
      await repo.delete();
      expect(await repo.exists(), isFalse);
      expect(await repo.load(), isNull);
      expect(await count(DbSchema.profileTable), 0);
      expect(await count(DbSchema.familyMembersTable), 0);
      expect(await count(DbSchema.medicalProfileTable), 0);
    });

    test('delete with nothing saved does not fail', () async {
      await repo.delete();
      expect(await repo.exists(), isFalse);
    });

    test('a lost key makes load fail loudly instead of returning blanks',
        () async {
      await repo.saveRegistration(draft());
      final otherKey = repoWith(InMemoryKeyStore(42));
      await expectLater(
          otherKey.load(), throwsA(isA<MedicalDecryptionException>()));
    });
  });

  group('wrappers', () {
    test('LocalRegistrationRepository.submit saves through the profile repo',
        () async {
      final registration = LocalRegistrationRepository(repo);
      expect(registration.isMock, isFalse);
      expect(registration.reviewNotice,
          'Saved on this device only. Sending to relief teams is not connected yet.');
      await registration.submit(draft());
      expect((await repo.load())!.personal.fullName, 'Amina Benali');
    });

    test('DeferredProfileRepository delegates after resolving', () async {
      var resolved = 0;
      final deferred = DeferredProfileRepository(() async {
        resolved++;
        return repo;
      });
      expect(resolved, 0);
      await deferred.saveRegistration(draft());
      expect(await deferred.exists(), isTrue);
      expect((await deferred.load())!.family.membersCount, 4);
      await deferred.delete();
      expect(await deferred.exists(), isFalse);
      expect(resolved, 5);
    });
  });
}
