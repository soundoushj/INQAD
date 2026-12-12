import 'package:connected_relief/core/storage/app_database.dart';
import 'package:connected_relief/features/contacts/data/local_contacts_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase appDb;
  late LocalContactsRepository repo;
  var tick = 0;

  setUp(() async {
    appDb = await AppDatabase.open(
        path: inMemoryDatabasePath, factory: databaseFactoryFfi);
    repo = LocalContactsRepository(
        db: appDb.db,
        clock: () => DateTime.utc(2026, 1, 1).add(Duration(seconds: tick++)));
  });
  tearDown(() async => appDb.close());

  test('add, list (oldest first), update, delete', () async {
    expect(await repo.list(), isEmpty);
    final a = await repo.add(
        name: 'Karim', phone: '+213555019341', relationship: 'Brother');
    await repo.add(name: 'Fatima', phone: '+213555812784');
    expect((await repo.list()).map((c) => c.name), ['Karim', 'Fatima']);

    await repo.update(a.copyWith(name: 'Karim B.'));
    expect((await repo.list()).first.name, 'Karim B.');
    expect((await repo.list()).first.relationship, 'Brother');

    await repo.delete(a.id);
    expect((await repo.list()).map((c) => c.name), ['Fatima']);
  });

  test('updating a missing contact fails', () async {
    final c = await repo.add(name: 'X', phone: '+213555000000');
    await repo.delete(c.id);
    expect(() => repo.update(c), throwsStateError);
  });
}
