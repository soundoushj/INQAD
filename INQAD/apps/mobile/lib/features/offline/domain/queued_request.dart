import '../../../core/storage/db_schema.dart';

/// One row of the offline outbox. [id] is also the idempotency key: send it
/// unchanged on every retry so a server can ignore duplicates.
class QueuedRequest {
  const QueuedRequest({
    required this.id,
    required this.type,
    required this.payload,
    required this.status,
    required this.attempts,
    required this.createdAt,
    required this.updatedAt,
    this.lastError,
    this.latitude,
    this.longitude,
    this.nextAttemptAt,
    this.sentAt,
  });

  final String id;
  final QueueRequestType type;
  final Map<String, Object?> payload;
  final QueueStatus status;
  final int attempts;
  final String? lastError;
  final double? latitude, longitude;
  final DateTime createdAt, updatedAt;
  final DateTime? nextAttemptAt, sentAt;
}
