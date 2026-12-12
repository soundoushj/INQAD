import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'db_schema.dart';

/// Opens and owns the local SQLite database.
///
/// Production: `AppDatabase.open()` (uses the sqflite default factory and the
/// app databases directory). Tests pass `factory: databaseFactoryFfi` and
/// `path: inMemoryDatabasePath`.
class AppDatabase {
  AppDatabase._(this.db);

  static const String fileName = 'connected_relief.db';

  final Database db;

  static Future<AppDatabase> open({
    String? path,
    DatabaseFactory? factory,
  }) async {
    final dbFactory = factory ?? databaseFactory;
    final resolvedPath =
        path ?? p.join(await dbFactory.getDatabasesPath(), fileName);
    final db = await dbFactory.openDatabase(
      resolvedPath,
      options: OpenDatabaseOptions(
        version: DbSchema.version,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, version) => createSchema(db),
        onUpgrade: (db, from, to) => migrate(db, from, to),
      ),
    );
    return AppDatabase._(db);
  }

  /// Creates the full current schema. Public so tests can reuse it.
  static Future<void> createSchema(DatabaseExecutor db) async {
    for (final statement in DbSchema.createStatements) {
      await db.execute(statement);
    }
  }

  /// Runs the migrations for versions `from + 1 .. to`, in order.
  /// [migrations] defaults to [DbSchema.migrations]; tests can inject their own.
  static Future<void> migrate(
    DatabaseExecutor db,
    int from,
    int to, {
    Map<int, List<String>>? migrations,
  }) async {
    final steps = migrations ?? DbSchema.migrations;
    for (var v = from + 1; v <= to; v++) {
      for (final statement in steps[v] ?? const <String>[]) {
        await db.execute(statement);
      }
    }
  }

  Future<void> close() => db.close();
}
