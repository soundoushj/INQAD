import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../../core/storage/db_schema.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/queue_payload_guard.dart';
import '../domain/queued_request.dart';
import '../domain/request_queue_repository.dart';
import '../domain/retry_policy.dart';

class LocalRequestQueueRepository implements RequestQueueRepository {
  LocalRequestQueueRepository({
    required Database db,
    IdGenerator? ids,
    RetryPolicy policy = const RetryPolicy(),
    DateTime Function()? clock,
  })  : _db = db,
        _ids = ids ?? IdGenerator(),
        _policy = policy,
        _clock = clock ?? DateTime.now;

  static const int _maxErrorLength = 200;
  static const String _table = DbSchema.requestQueueTable;

  final Database _db;
  final IdGenerator _ids;
  final RetryPolicy _policy;
  final DateTime Function() _clock;

  int _now() => _clock().toUtc().millisecondsSinceEpoch;

  static DateTime _dt(int ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  static DateTime? _dtOrNull(Object? ms) => ms == null ? null : _dt(ms as int);

  static QueuedRequest _fromRow(Map<String, Object?> r) => QueuedRequest(
        id: r['id']! as String,
        type: QueueRequestType.values
            .firstWhere((t) => t.dbValue == r['type']),
        payload: (jsonDecode(r['payload']! as String) as Map)
            .cast<String, Object?>(),
        status:
            QueueStatus.values.firstWhere((s) => s.dbValue == r['status']),
        attempts: r['attempts']! as int,
        lastError: r['last_error'] as String?,
        latitude: (r['latitude'] as num?)?.toDouble(),
        longitude: (r['longitude'] as num?)?.toDouble(),
        createdAt: _dt(r['created_at']! as int),
        updatedAt: _dt(r['updated_at']! as int),
        nextAttemptAt: _dtOrNull(r['next_attempt_at']),
        sentAt: _dtOrNull(r['sent_at']),
      );

  static Future<QueuedRequest?> _get(DatabaseExecutor e, String id) async {
    final rows = await e.query(_table, where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : _fromRow(rows.first);
  }

  @override
  Future<({QueuedRequest request, bool created})> enqueue({
    required QueueRequestType type,
    required Map<String, Object?> payload,
    String? id,
    double? latitude,
    double? longitude,
  }) async {
    final forbidden = QueuePayloadGuard.findForbiddenKey(payload);
    if (forbidden != null) {
      // Only the key name is reported, never any value.
      throw ArgumentError(
          'Request payload must not contain medical data (key "$forbidden").');
    }
    final encoded = jsonEncode(payload);
    final requestId = id ?? _ids.newId();
    final now = _now();

    return _db.transaction((txn) async {
      final existing = await _get(txn, requestId);
      if (existing != null) return (request: existing, created: false);
      await txn.insert(_table, {
        'id': requestId,
        'type': type.dbValue,
        'payload': encoded,
        'status': QueueStatus.pending.dbValue,
        'attempts': 0,
        'latitude': latitude,
        'longitude': longitude,
        'created_at': now,
        'updated_at': now,
      });
      return (request: (await _get(txn, requestId))!, created: true);
    });
  }

  @override
  Future<QueuedRequest?> get(String id) => _get(_db, id);

  @override
  Future<List<QueuedRequest>> list({QueueStatus? status}) async {
    final rows = await _db.query(
      _table,
      where: status == null ? null : 'status = ?',
      whereArgs: status == null ? null : [status.dbValue],
      orderBy: 'created_at ASC, rowid ASC',
    );
    return rows.map(_fromRow).toList();
  }

  @override
  Future<int> countByStatus(QueueStatus status) async {
    final rows = await _db.query(_table,
        columns: ['id'], where: 'status = ?', whereArgs: [status.dbValue]);
    return rows.length;
  }

  @override
  Future<QueuedRequest?> nextPending() async {
    final rows = await _db.query(
      _table,
      where: 'status = ? AND (next_attempt_at IS NULL OR next_attempt_at <= ?)',
      whereArgs: [QueueStatus.pending.dbValue, _now()],
      orderBy: "CASE type WHEN '${QueueRequestType.sos.dbValue}' THEN 0 "
          'ELSE 1 END, created_at ASC, rowid ASC',
      limit: 1,
    );
    return rows.isEmpty ? null : _fromRow(rows.first);
  }

  @override
  Future<bool> markSending(String id) async {
    final changed = await _db.update(
      _table,
      {'status': QueueStatus.sending.dbValue, 'updated_at': _now()},
      where: 'id = ? AND status = ?',
      whereArgs: [id, QueueStatus.pending.dbValue],
    );
    return changed == 1;
  }

  @override
  Future<bool> markSent(String id) async {
    final now = _now();
    final changed = await _db.update(
      _table,
      {
        'status': QueueStatus.sent.dbValue,
        'sent_at': now,
        'updated_at': now,
        'last_error': null,
        'next_attempt_at': null,
      },
      where: 'id = ? AND status = ?',
      whereArgs: [id, QueueStatus.sending.dbValue],
    );
    return changed == 1;
  }

  @override
  Future<QueuedRequest?> markFailed(String id, {String? error}) {
    return _db.transaction((txn) async {
      final rows = await txn.query(_table,
          where: 'id = ? AND status = ?',
          whereArgs: [id, QueueStatus.sending.dbValue]);
      if (rows.isEmpty) return null;
      return _recordFailure(txn, rows.first, error);
    });
  }

  @override
  Future<int> recoverStaleSending({required Duration olderThan}) {
    return _db.transaction((txn) async {
      final cutoff = _now() - olderThan.inMilliseconds;
      final rows = await txn.query(_table,
          where: 'status = ? AND updated_at <= ?',
          whereArgs: [QueueStatus.sending.dbValue, cutoff]);
      for (final row in rows) {
        await _recordFailure(txn, row, 'Interrupted before completion.');
      }
      return rows.length;
    });
  }

  @override
  Future<bool> requeueFailed(String id) async {
    final changed = await _db.update(
      _table,
      {
        'status': QueueStatus.pending.dbValue,
        'attempts': 0,
        'last_error': null,
        'next_attempt_at': null,
        'updated_at': _now(),
      },
      where: 'id = ? AND status = ?',
      whereArgs: [id, QueueStatus.failed.dbValue],
    );
    return changed == 1;
  }

  /// One failed attempt: back to `pending` with a backoff time, or `failed`
  /// when the policy is exhausted. Runs inside the caller's transaction.
  Future<QueuedRequest?> _recordFailure(
    DatabaseExecutor txn,
    Map<String, Object?> row,
    String? error,
  ) async {
    final id = row['id']! as String;
    final attempts = (row['attempts']! as int) + 1;
    final now = _now();
    final exhausted = _policy.isExhausted(attempts);
    await txn.update(
      _table,
      {
        'status': (exhausted ? QueueStatus.failed : QueueStatus.pending).dbValue,
        'attempts': attempts,
        'last_error': error == null || error.length <= _maxErrorLength
            ? error
            : error.substring(0, _maxErrorLength),
        'next_attempt_at': exhausted
            ? null
            : now + _policy.delayAfter(attempts).inMilliseconds,
        'updated_at': now,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    return _get(txn, id);
  }
}
