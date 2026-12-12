import 'package:sqflite/sqflite.dart';

import '../../../core/storage/db_schema.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/contacts_repository.dart';

class LocalContactsRepository implements ContactsRepository {
  LocalContactsRepository(
      {required Database db, IdGenerator? ids, DateTime Function()? clock})
      : _db = db,
        _ids = ids ?? IdGenerator(),
        _clock = clock ?? DateTime.now;

  static const String _table = DbSchema.emergencyContactsTable;
  final Database _db;
  final IdGenerator _ids;
  final DateTime Function() _clock;

  static Map<String, Object?> _row(EmergencyContact c) => {
        'id': c.id,
        'name': c.name,
        'phone': c.phone,
        'relationship': c.relationship,
        'created_at': c.createdAt.toUtc().millisecondsSinceEpoch,
      };

  @override
  Future<List<EmergencyContact>> list() async {
    final rows = await _db.query(_table, orderBy: 'created_at ASC, id ASC');
    return [
      for (final r in rows)
        EmergencyContact(
          id: r['id']! as String,
          name: r['name']! as String,
          phone: r['phone']! as String,
          relationship: r['relationship']! as String,
          createdAt: DateTime.fromMillisecondsSinceEpoch(
              r['created_at']! as int,
              isUtc: true),
        ),
    ];
  }

  @override
  Future<EmergencyContact> add(
      {required String name,
      required String phone,
      String relationship = ''}) async {
    final c = EmergencyContact(
        id: _ids.newId(),
        name: name,
        phone: phone,
        relationship: relationship,
        createdAt: _clock().toUtc());
    await _db.insert(_table, _row(c));
    return c;
  }

  @override
  Future<void> update(EmergencyContact c) async {
    final n = await _db.update(
        _table,
        {'name': c.name, 'phone': c.phone, 'relationship': c.relationship},
        where: 'id = ?',
        whereArgs: [c.id]);
    if (n == 0) throw StateError('Contact not found.');
  }

  @override
  Future<void> delete(String id) async {
    await _db.delete(_table, where: 'id = ?', whereArgs: [id]);
  }
}
