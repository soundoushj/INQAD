import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/storage_providers.dart';
import 'data/local_request_queue_repository.dart';
import 'domain/request_queue_repository.dart';

/// Not used by any screen yet (SOS / aid requests arrive in Phase 3-4).
final requestQueueRepositoryProvider =
    FutureProvider<RequestQueueRepository>((ref) async {
  final database = await ref.watch(appDatabaseProvider.future);
  return LocalRequestQueueRepository(
    db: database.db,
    ids: ref.watch(idGeneratorProvider),
  );
});
