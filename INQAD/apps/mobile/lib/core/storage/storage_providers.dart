import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../utils/id_generator.dart';
import 'app_database.dart';

/// Opens the database once and closes it when the container is disposed.
/// Not read anywhere yet: screens start using it in Task 2.3+.
final appDatabaseProvider = FutureProvider<AppDatabase>((ref) async {
  final database = await AppDatabase.open();
  ref.onDispose(database.close);
  return database;
});

final idGeneratorProvider = Provider<IdGenerator>((ref) => IdGenerator());
