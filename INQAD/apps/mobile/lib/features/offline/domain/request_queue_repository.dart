import '../../../core/storage/db_schema.dart';
import 'queued_request.dart';

/// Offline outbox for SOS alerts and aid requests. Local only: nothing here
/// talks to a server. A future sender claims an item with [markSending], tries
/// to deliver it with `request.id` as idempotency key, then calls [markSent]
/// or [markFailed].
abstract class RequestQueueRepository {
  /// Adds a `pending` request. [payload] must be JSON-encodable and must not
  /// contain medical data (throws [ArgumentError] if a medical key is found).
  /// If [id] already exists nothing is changed and `created` is false (the
  /// existing request is returned).
  Future<({QueuedRequest request, bool created})> enqueue({
    required QueueRequestType type,
    required Map<String, Object?> payload,
    String? id,
    double? latitude,
    double? longitude,
  });

  Future<QueuedRequest?> get(String id);

  Future<List<QueuedRequest>> list({QueueStatus? status});

  Future<int> countByStatus(QueueStatus status);

  /// Next request that is due: SOS before aid requests, then oldest first.
  Future<QueuedRequest?> nextPending();

  /// Claims a `pending` request. False if it is not pending (already claimed).
  Future<bool> markSending(String id);

  /// `sending` -> `sent`. False if it was not `sending`.
  Future<bool> markSent(String id);

  /// `sending` -> `pending` with a retry time, or `failed` once the retry
  /// policy is exhausted. Null if the request was not `sending`.
  /// [error] must not contain personal or medical data (cut to 200 chars).
  Future<QueuedRequest?> markFailed(String id, {String? error});

  /// Treats `sending` requests untouched for [olderThan] (app killed mid-send)
  /// as a failed attempt. Returns how many were recovered.
  Future<int> recoverStaleSending({required Duration olderThan});

  /// `failed` -> `pending` with attempts reset (manual "try again").
  Future<bool> requeueFailed(String id);
}
