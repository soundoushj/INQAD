import 'dart:convert';
import 'dart:typed_data';

import 'package:connected_relief/core/security/medical_cipher.dart';
import 'package:connected_relief/core/storage/app_database.dart';
import 'package:connected_relief/core/storage/db_schema.dart';
import 'package:connected_relief/features/medical/data/encrypted_medical_store.dart';
import 'package:connected_relief/features/medical/data/medical_info_codec.dart';
import 'package:connected_relief/features/registration/domain/registration_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/in_memory_key_store.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase appDb;
  late Database db;
  late InMemoryKeyStore keys;
  late EncryptedMedicalStore store;

  const info = MedicalInfo(
    bloodType: BloodType.oPos,
    conditions: 'Mild asthma',
    allergies: 'Penicillin',
    medications: 'Albuterol inhaler as needed',
    specialNeeds: 'Reading glasses',
    declinedToProvide: true,
  );

  Future<void> addProfile(String id) => db.insert(DbSchema.profileTable, {
        'id': id,
        'phone': '+213555014892',
        'full_name': 'Test Person',
        'date_of_birth': '1984-03-14',
        'gender': 'female',
        'nationality': 'Algerian',
        'created_at': 1,
        'updated_at': 1,
      });

  setUp(() async {
    appDb = await AppDatabase.open(
        path: inMemoryDatabasePath, factory: databaseFactoryFfi);
    db = appDb.db;
    keys = InMemoryKeyStore();
    store = EncryptedMedicalStore(
        db: db, keyStore: keys, clock: () => DateTime.utc(2026, 12, 11));
    await addProfile('p1');
  });

  tearDown(() async => appDb.close());

  test('save then load returns the same data', () async {
    await store.save('p1', info);
    final loaded = (await store.load('p1'))!;
    expect(loaded.bloodType, BloodType.oPos);
    expect(loaded.conditions, 'Mild asthma');
    expect(loaded.allergies, 'Penicillin');
    expect(loaded.medications, 'Albuterol inhaler as needed');
    expect(loaded.specialNeeds, 'Reading glasses');
    expect(loaded.declinedToProvide, isTrue);
  });

  test('empty info and a missing blood type round trip', () async {
    await store.save('p1', const MedicalInfo());
    final loaded = (await store.load('p1'))!;
    expect(loaded.bloodType, isNull);
    expect(loaded.hasContent, isFalse);
    expect(loaded.declinedToProvide, isFalse);
  });

  test('load returns null when nothing is stored', () async {
    expect(await store.load('p1'), isNull);
  });

  test('saving again replaces the previous value (one row)', () async {
    await store.save('p1', info);
    await store.save('p1', const MedicalInfo(conditions: 'None'));
    expect(await db.query(DbSchema.medicalProfileTable), hasLength(1));
    expect((await store.load('p1'))!.conditions, 'None');
    expect((await store.load('p1'))!.allergies, '');
  });

  test('the database contains no plaintext', () async {
    await store.save('p1', info);
    final row = (await db.query(DbSchema.medicalProfileTable)).single;
    expect(row.keys.toSet(), {'profile_id', 'ciphertext', 'updated_at'});
    expect(row['updated_at'], DateTime.utc(2026, 12, 11).millisecondsSinceEpoch);
    final raw = latin1.decode(row['ciphertext']! as Uint8List);
    for (final secret in ['Penicillin', 'asthma', 'Albuterol', 'glasses']) {
      expect(raw.contains(secret), isFalse, reason: secret);
    }
  });

  test('delete removes the data', () async {
    await store.save('p1', info);
    await store.delete('p1');
    expect(await store.load('p1'), isNull);
  });

  test('deleting the profile deletes the medical data', () async {
    await store.save('p1', info);
    await db.delete(DbSchema.profileTable, where: 'id = ?', whereArgs: ['p1']);
    expect(await db.query(DbSchema.medicalProfileTable), isEmpty);
  });

  test('saving for an unknown profile fails', () async {
    await expectLater(
        store.save('missing', info), throwsA(isA<DatabaseException>()));
  });

  test('a different key cannot read the data', () async {
    await store.save('p1', info);
    final other = EncryptedMedicalStore(db: db, keyStore: InMemoryKeyStore(42));
    await expectLater(
        other.load('p1'), throwsA(isA<MedicalDecryptionException>()));
  });

  test('deleting the key makes stored data unreadable', () async {
    await store.save('p1', info);
    await keys.deleteKey();
    await expectLater(
        store.load('p1'), throwsA(isA<MedicalDecryptionException>()));
  });

  test('a blob copied to another profile cannot be decrypted', () async {
    await addProfile('p2');
    await store.save('p1', info);
    final blob = (await db.query(DbSchema.medicalProfileTable)).single;
    await db.insert(DbSchema.medicalProfileTable, {
      'profile_id': 'p2',
      'ciphertext': blob['ciphertext'],
      'updated_at': 1,
    });
    await expectLater(
        store.load('p2'), throwsA(isA<MedicalDecryptionException>()));
    expect((await store.load('p1'))!.allergies, 'Penicillin');
  });

  group('MedicalInfoCodec', () {
    test('unknown blood type becomes null and missing fields become empty',
        () {
      final bytes = Uint8List.fromList(
          utf8.encode('{"v":1,"bloodType":"zzz","conditions":"x"}'));
      final decoded = MedicalInfoCodec.decode(bytes);
      expect(decoded.bloodType, isNull);
      expect(decoded.conditions, 'x');
      expect(decoded.allergies, '');
    });

    test('rejects a newer payload version and non-objects', () {
      expect(
          () => MedicalInfoCodec.decode(
              Uint8List.fromList(utf8.encode('{"v":99}'))),
          throwsFormatException);
      expect(() => MedicalInfoCodec.decode(Uint8List.fromList(utf8.encode('[]'))),
          throwsFormatException);
    });
  });
}
