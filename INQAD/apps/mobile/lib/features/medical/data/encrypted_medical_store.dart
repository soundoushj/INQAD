import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../../core/security/encryption_key_store.dart';
import '../../../core/security/medical_cipher.dart';
import '../../../core/storage/db_schema.dart';
import '../../registration/domain/registration_models.dart';
import '../domain/medical_store.dart';
import 'medical_info_codec.dart';

/// Stores [MedicalInfo] in SQLite as an AES-GCM ciphertext blob only.
/// The profile ID is bound to the blob as associated data, so a blob copied
/// to another profile's row fails to decrypt.
class EncryptedMedicalStore implements MedicalStore {
  EncryptedMedicalStore({
    required Database db,
    required EncryptionKeyStore keyStore,
    MedicalCipher? cipher,
    DateTime Function()? clock,
  })  : _db = db,
        _keyStore = keyStore,
        _cipher = cipher ?? MedicalCipher(),
        _clock = clock ?? DateTime.now;

  final Database _db;
  final EncryptionKeyStore _keyStore;
  final MedicalCipher _cipher;
  final DateTime Function() _clock;

  List<int> _aad(String profileId) => utf8.encode('medical_profile:$profileId');

  @override
  Future<void> save(String profileId, MedicalInfo info) =>
      saveWith(_db, profileId, info);

  /// Same as [save] but writes through [executor]. Pass a sqflite
  /// `Transaction` to make the encrypted write part of a larger atomic change
  /// (see `LocalProfileRepository`). The data is encrypted before any write.
  Future<void> saveWith(
    DatabaseExecutor executor,
    String profileId,
    MedicalInfo info,
  ) async {
    final key = await _keyStore.getOrCreateKey();
    final blob = await _cipher.encrypt(
      MedicalInfoCodec.encode(info),
      key: key,
      aad: _aad(profileId),
    );
    await executor.insert(
      DbSchema.medicalProfileTable,
      {
        'profile_id': profileId,
        'ciphertext': blob,
        'updated_at': _clock().toUtc().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<MedicalInfo?> load(String profileId) async {
    final rows = await _db.query(
      DbSchema.medicalProfileTable,
      columns: ['ciphertext'],
      where: 'profile_id = ?',
      whereArgs: [profileId],
    );
    if (rows.isEmpty) return null;

    final blob = rows.single['ciphertext']! as Uint8List;
    final key = await _keyStore.getOrCreateKey();
    final clear = await _cipher.decrypt(blob, key: key, aad: _aad(profileId));
    try {
      return MedicalInfoCodec.decode(clear);
    } on FormatException {
      throw const MedicalDecryptionException('Stored data is not readable.');
    }
  }

  @override
  Future<void> delete(String profileId) async {
    await _db.delete(
      DbSchema.medicalProfileTable,
      where: 'profile_id = ?',
      whereArgs: [profileId],
    );
  }
}
