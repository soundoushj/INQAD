import 'dart:convert';

import '../models/emergency_message.dart';
import 'database_helper.dart';

/// Status meaning, from this phone's point of view:
/// pending = not yet passed on, stored = the next phone saved it,
/// delivered = the rescue team has it.
class MessageDao {
  static const _table = 'messages';

  /// Returns false if this ID is already saved (duplicate).
  Future<bool> insertMessage(EmergencyMessage message) async {
    final db = await DatabaseHelper.database;
    return db.transaction((txn) async {
      final rows = await txn.query(_table,
          columns: ['id'], where: 'id = ?', whereArgs: [message.id]);
      if (rows.isNotEmpty) return false;
      await txn.insert(_table, {
        'id': message.id,
        'payload': jsonEncode(message.toJson()),
        'priority': message.priority,
        'hopCount': message.hopCount,
        'createdAt': message.createdAt.millisecondsSinceEpoch,
        'expiresAt': message.expiresAt.millisecondsSinceEpoch,
        'status': message.status.name,
      });
      return true;
    });
  }

  Future<bool> messageExists(String id) async {
    final db = await DatabaseHelper.database;
    final rows = await db
        .query(_table, columns: ['id'], where: 'id = ?', whereArgs: [id]);
    return rows.isNotEmpty;
  }

  /// Null if the message is not saved on this phone.
  Future<MessageStatus?> statusOf(String id) async {
    final db = await DatabaseHelper.database;
    final rows = await db
        .query(_table, columns: ['status'], where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return MessageStatus.values.byName(rows.first['status']! as String);
  }

  Future<void> markDelivered(String id, String receipt) async {
    final db = await DatabaseHelper.database;
    await db.update(
        _table, {'status': MessageStatus.delivered.name, 'receipt': receipt},
        where: 'id = ?', whereArgs: [id]);
  }

  /// The rescue phone's signature, or null if not delivered.
  Future<String?> receiptOf(String id) async {
    final db = await DatabaseHelper.database;
    final rows = await db
        .query(_table, columns: ['receipt'], where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : rows.first['receipt'] as String?;
  }

  Future<int> count() async {
    final db = await DatabaseHelper.database;
    return (await db.query(_table, columns: ['id'])).length;
  }

  /// For testing only.
  Future<void> clearAll() async {
    final db = await DatabaseHelper.database;
    await db.delete(_table);
  }

  /// Not yet passed on and not expired, most urgent first.
  Future<List<EmergencyMessage>> getPendingMessages() async {
    final db = await DatabaseHelper.database;
    final rows = await db.query(
      _table,
      where: 'status = ? AND expiresAt > ?',
      whereArgs: [
        MessageStatus.pending.name,
        DateTime.now().millisecondsSinceEpoch,
      ],
      orderBy: 'priority DESC, createdAt ASC',
    );
    return rows.map(_fromRow).toList();
  }

  Future<List<EmergencyMessage>> getAllMessages() async {
    final db = await DatabaseHelper.database;
    final rows =
        await db.query(_table, orderBy: 'priority DESC, createdAt DESC');
    return rows.map(_fromRow).toList();
  }

  Future<void> updateMessageStatus(String id, MessageStatus status) async {
    final db = await DatabaseHelper.database;
    await db.update(_table, {'status': status.name},
        where: 'id = ?', whereArgs: [id]);
  }

  Future<int> deleteExpiredMessages() async {
    final db = await DatabaseHelper.database;
    return db.delete(_table,
        where: 'expiresAt <= ?',
        whereArgs: [DateTime.now().millisecondsSinceEpoch]);
  }

  EmergencyMessage _fromRow(Map<String, Object?> row) {
    final json =
        jsonDecode(row['payload']! as String) as Map<String, dynamic>;
    json['status'] = row['status'];
    return EmergencyMessage.fromJson(json);
  }
}
