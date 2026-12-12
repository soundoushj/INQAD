import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

class DatabaseHelper {
  static Future<Database>? _database;

  static Future<Database> get database => _database ??= _open();

  static Future<Database> _open() async {
    // New file name: the table changed in Milestone 6.
    final path = join(await getDatabasesPath(), 'connected_relief_v2.db');
    return openDatabase(path, version: 1, onCreate: (db, version) async {
      await db.execute('CREATE TABLE messages('
          'id TEXT PRIMARY KEY, payload TEXT NOT NULL, '
          'priority INTEGER NOT NULL, hopCount INTEGER NOT NULL, '
          'createdAt INTEGER NOT NULL, expiresAt INTEGER NOT NULL, '
          'status TEXT NOT NULL, receipt TEXT)');
    });
  }
}
