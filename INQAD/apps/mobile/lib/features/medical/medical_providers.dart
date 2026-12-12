import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/security/encryption_key_store.dart';
import '../../core/storage/storage_providers.dart';
import 'data/encrypted_medical_store.dart';
import 'domain/medical_store.dart';

final encryptionKeyStoreProvider =
    Provider<EncryptionKeyStore>((ref) => SecureEncryptionKeyStore());

/// Not read by any screen yet: registration persistence arrives in Task 2.3.
final medicalStoreProvider = FutureProvider<MedicalStore>((ref) async {
  final database = await ref.watch(appDatabaseProvider.future);
  return EncryptedMedicalStore(
    db: database.db,
    keyStore: ref.watch(encryptionKeyStoreProvider),
  );
});
