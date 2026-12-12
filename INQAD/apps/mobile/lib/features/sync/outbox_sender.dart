import '../../core/network/api_client.dart';
import '../../core/storage/db_schema.dart';
import '../offline/domain/queued_request.dart';
import '../offline/domain/request_queue_repository.dart';

/// Outcome of one delivery attempt for a queued request.
enum DeliveryOutcome { sent, retryLater, offline }

/// Delivers the offline outbox (`request_queue`) to the INQAD server.
/// The queued id is the server id, so a retry after a lost answer is stored
/// once (`POST` with a known id answers 200 with the stored object).
class OutboxSender {
  OutboxSender(this._queue, this._api);

  final RequestQueueRepository _queue;
  final ApiClient _api;

  static String pathFor(QueueRequestType t) => switch (t) {
        QueueRequestType.sos => '/sos',
        QueueRequestType.aidRequest => '/aid-requests',
      };

  static Map<String, Object?> bodyFor(QueuedRequest r) => {
        ...r.payload,
        'id': r.id,
        if (r.latitude != null && r.longitude != null) ...{
          'latitude': r.latitude,
          'longitude': r.longitude,
        },
      };

  /// Sends one claimed request. Never throws.
  Future<DeliveryOutcome> deliver(QueuedRequest r) async {
    if (!await _queue.markSending(r.id)) return DeliveryOutcome.retryLater;
    try {
      await _api.post(pathFor(r.type), bodyFor(r));
      await _queue.markSent(r.id);
      return DeliveryOutcome.sent;
    } on ApiOffline catch (e) {
      await _queue.markFailed(r.id, error: 'offline: ${e.reason}');
      return DeliveryOutcome.offline;
    } on ApiException catch (e) {
      // Same id already stored by another path (e.g. the mesh gateway
      // delivered this SOS first): the server has it.
      if (e.status == 409 && e.code == 'id_taken') {
        await _queue.markSent(r.id);
        return DeliveryOutcome.sent;
      }
      await _queue.markFailed(r.id, error: '${e.status} ${e.code}');
      return DeliveryOutcome.retryLater;
    } catch (e) {
      await _queue.markFailed(r.id, error: e.runtimeType.toString());
      return DeliveryOutcome.retryLater;
    }
  }

  /// Sends everything that is due (SOS first). Stops at the first network
  /// failure. Returns how many requests reached the server.
  Future<int> flush({int max = 50}) async {
    await _queue.recoverStaleSending(olderThan: const Duration(minutes: 2));
    var sent = 0;
    for (var i = 0; i < max; i++) {
      final next = await _queue.nextPending();
      if (next == null) break;
      final outcome = await deliver(next);
      if (outcome == DeliveryOutcome.sent) sent++;
      if (outcome == DeliveryOutcome.offline) break;
    }
    return sent;
  }
}
