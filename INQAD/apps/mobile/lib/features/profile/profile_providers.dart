import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/storage_providers.dart';
import '../medical/data/encrypted_medical_store.dart';
import '../medical/medical_providers.dart';
import 'data/deferred_profile_repository.dart';
import 'data/local_profile_repository.dart';
import 'domain/profile_repository.dart';

final localProfileRepositoryProvider =
    FutureProvider<LocalProfileRepository>((ref) async {
  final database = await ref.watch(appDatabaseProvider.future);
  return LocalProfileRepository(
    db: database.db,
    medicalStore: EncryptedMedicalStore(
      db: database.db,
      keyStore: ref.watch(encryptionKeyStoreProvider),
    ),
    ids: ref.watch(idGeneratorProvider),
  );
});

/// Opens the database lazily, on the first call.
final profileRepositoryProvider = Provider<ProfileRepository>((ref) =>
    DeferredProfileRepository(
        () => ref.read(localProfileRepositoryProvider.future)));
