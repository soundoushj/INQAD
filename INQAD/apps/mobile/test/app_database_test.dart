import 'dart:io';

import 'package:connected_relief/core/storage/app_database.dart';
import 'package:connected_relief/core/storage/db_schema.dart';
import 'package:connected_relief/core/utils/id_generator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase appDb;
  late Database db;

  setUp(() async {
    appDb = await AppDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    db = appDb.db;
  });

  tearDown(() async => appDb.close());

  Map<String, Object?> profile({String id = 'p1'}) => {
        'id': id,
        'phone': '+213555014892',
        'full_name': 'Test Person',
        'date_of_birth': '1984-03-14',
        'gender': 'female',
        'nationality': 'Algerian',
        'created_at': 1,
        'updated_at': 1,
      };

  Map<String, Object?> member({
    String id = 'm1',
    String profileId = 'p1',
    int age = 8,
  }) =>
      {
        'id': id,
        'profile_id': profileId,
        'name': 'Child One',
        'relationship': 'daughter',
        'age': age,
        'created_at': 1,
      };

  Map<String, Object?> queued({
    String id = 'r1',
    String type = 'sos',
    String? status,
    String payload = '{"message":"help"}',
  }) =>
      {
        'id': id,
        'type': type,
        'payload': payload,
        'status': ?status,
        'created_at': 1,
        'updated_at': 1,
      };

  Future<List<String>> tableNames() async {
    final rows = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'android_%'");
    return rows.map((r) => r['name']! as String).toList();
  }

  group('schema', () {
    test('creates all tables; the medical table holds no plaintext columns',
        () async {
      final names = await tableNames();
      expect(
        names,
        containsAll([
          DbSchema.profileTable,
          DbSchema.familyMembersTable,
          DbSchema.requestQueueTable,
          DbSchema.medicalProfileTable,
          DbSchema.emergencyContactsTable,
        ]),
      );
      final columns = (await db
              .rawQuery('PRAGMA table_info(${DbSchema.medicalProfileTable})'))
          .map((r) => r['name'])
          .toSet();
      expect(columns, {'profile_id', 'ciphertext', 'updated_at'});
    });

    test('stores the current schema version', () async {
      final rows = await db.rawQuery('PRAGMA user_version');
      expect(rows.first.values.first, DbSchema.version);
      expect(DbSchema.version, 4);
    });

    test('foreign keys are enforced', () async {
      final rows = await db.rawQuery('PRAGMA foreign_keys');
      expect(rows.first.values.first, 1);
    });
  });

  group('profile and family', () {
    test('profile defaults are applied', () async {
      await db.insert(DbSchema.profileTable, profile());
      final row = (await db.query(DbSchema.profileTable)).single;
      expect(row['email'], '');
      expect(row['id_number'], '');
      expect(row['members_count'], 1);
      expect(row['children_count'], 0);
    });

    test('profile rejects a negative count', () async {
      await expectLater(
        db.insert(DbSchema.profileTable, {...profile(), 'children_count': -1}),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('family member needs an existing profile', () async {
      await expectLater(
        db.insert(DbSchema.familyMembersTable, member()),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('family member age must be 0-120', () async {
      await db.insert(DbSchema.profileTable, profile());
      await expectLater(
        db.insert(DbSchema.familyMembersTable, member(age: 121)),
        throwsA(isA<DatabaseException>()),
      );
      await db.insert(DbSchema.familyMembersTable, member(age: 0));
    });

    test('deleting a profile deletes its members', () async {
      await db.insert(DbSchema.profileTable, profile());
      await db.insert(DbSchema.familyMembersTable, member());
      await db.insert(DbSchema.familyMembersTable, member(id: 'm2'));
      await db.delete(DbSchema.profileTable, where: 'id = ?', whereArgs: ['p1']);
      expect(await db.query(DbSchema.familyMembersTable), isEmpty);
    });
  });

  group('request_queue', () {
    test('new rows start pending with 0 attempts', () async {
      await db.insert(DbSchema.requestQueueTable, queued());
      final row = (await db.query(DbSchema.requestQueueTable)).single;
      expect(row['status'], QueueStatus.pending.dbValue);
      expect(row['attempts'], 0);
      expect(row['last_error'], isNull);
      expect(row['sent_at'], isNull);
    });

    test('accepts every defined type and status', () async {
      var i = 0;
      for (final type in QueueRequestType.values) {
        for (final status in QueueStatus.values) {
          await db.insert(
            DbSchema.requestQueueTable,
            queued(id: 'r${i++}', type: type.dbValue, status: status.dbValue),
          );
        }
      }
      expect(
        (await db.query(DbSchema.requestQueueTable)).length,
        QueueRequestType.values.length * QueueStatus.values.length,
      );
    });

    test('rejects an unknown type or status', () async {
      await expectLater(
        db.insert(DbSchema.requestQueueTable, queued(type: 'other')),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.insert(DbSchema.requestQueueTable, queued(status: 'done')),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('the same ID cannot be queued twice (duplicate-safe retries)',
        () async {
      await db.insert(DbSchema.requestQueueTable, queued());
      await expectLater(
        db.insert(DbSchema.requestQueueTable, queued(payload: '{"x":1}')),
        throwsA(isA<DatabaseException>()),
      );
      // Re-inserting with "ignore" keeps the original row untouched.
      await db.insert(
        DbSchema.requestQueueTable,
        queued(payload: '{"x":1}'),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      final rows = await db.query(DbSchema.requestQueueTable);
      expect(rows.length, 1);
      expect(rows.single['payload'], '{"message":"help"}');
    });

    test('pending rows can be read oldest first', () async {
      await db.insert(DbSchema.requestQueueTable,
          {...queued(id: 'b'), 'created_at': 20});
      await db.insert(DbSchema.requestQueueTable,
          {...queued(id: 'a'), 'created_at': 10});
      await db.insert(DbSchema.requestQueueTable,
          {...queued(id: 'c', status: 'sent'), 'created_at': 5});
      final rows = await db.query(
        DbSchema.requestQueueTable,
        where: 'status = ?',
        whereArgs: [QueueStatus.pending.dbValue],
        orderBy: 'created_at ASC',
      );
      expect(rows.map((r) => r['id']), ['a', 'b']);
    });
  });

  group('migrations', () {
    test('migrate runs only the steps after the old version', () async {
      await AppDatabase.migrate(
        db,
        1,
        3,
        migrations: {
          1: ['ALTER TABLE ${DbSchema.profileTable} ADD COLUMN skipped TEXT'],
          2: ['ALTER TABLE ${DbSchema.profileTable} ADD COLUMN extra_two TEXT'],
          3: ['ALTER TABLE ${DbSchema.profileTable} ADD COLUMN extra_three TEXT'],
        },
      );
      final columns = (await db.rawQuery(
              'PRAGMA table_info(${DbSchema.profileTable})'))
          .map((r) => r['name'])
          .toList();
      expect(columns, containsAll(['extra_two', 'extra_three']));
      expect(columns, isNot(contains('skipped')));
    });

    test('migrate with no registered steps changes nothing', () async {
      final before = await tableNames();
      await AppDatabase.migrate(db, 1, 1);
      expect(await tableNames(), before);
    });
  });

  group('persistence', () {
    test('data survives closing and reopening the database file', () async {
      final dir = Directory.systemTemp.createTempSync('cr_db_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = p.join(dir.path, AppDatabase.fileName);

      final first =
          await AppDatabase.open(path: path, factory: databaseFactoryFfi);
      await first.db.insert(DbSchema.requestQueueTable, queued());
      await first.close();

      final second =
          await AppDatabase.open(path: path, factory: databaseFactoryFfi);
      final rows = await second.db.query(DbSchema.requestQueueTable);
      await second.close();
      expect(rows.single['id'], 'r1');
    });
  });

  group('upgrade from v1', () {
    test('adds the medical table and keeps existing data', () async {
      final dir = Directory.systemTemp.createTempSync('cr_db_upgrade_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = p.join(dir.path, AppDatabase.fileName);

      // Build a genuine v1 database (frozen v1 statements, version 1).
      final v1 = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onConfigure: (d) => d.execute('PRAGMA foreign_keys = ON'),
          onCreate: (d, _) async {
            for (final s in DbSchema.baseStatements) {
              await d.execute(s);
            }
          },
        ),
      );
      await v1.insert(DbSchema.profileTable, profile());
      await v1.insert(DbSchema.requestQueueTable, queued());
      await v1.close();

      final upgraded =
          await AppDatabase.open(path: path, factory: databaseFactoryFfi);
      addTearDown(upgraded.close);

      final tables = (await upgraded.db.rawQuery(
              "SELECT name FROM sqlite_master WHERE type = 'table'"))
          .map((r) => r['name'])
          .toList();
      expect(tables, contains(DbSchema.medicalProfileTable));
      expect(tables, contains(DbSchema.emergencyContactsTable));
      expect(await upgraded.db.query(DbSchema.profileTable), hasLength(1));
      expect(await upgraded.db.query(DbSchema.requestQueueTable), hasLength(1));
      final version = await upgraded.db.rawQuery('PRAGMA user_version');
      expect(version.first.values.first, DbSchema.version);
    });
  });

  group('IdGenerator', () {
    test('produces unique UUID v4 strings', () {
      final gen = IdGenerator();
      final v4 = RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
      final ids = {for (var i = 0; i < 500; i++) gen.newId()};
      expect(ids.length, 500);
      expect(ids.every(v4.hasMatch), isTrue);
    });
  });
}
