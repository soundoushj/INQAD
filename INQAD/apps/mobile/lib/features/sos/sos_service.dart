import 'dart:async';

import 'package:offline_communication/services/location_service.dart';

import '../../core/network/api_client.dart';
import '../../core/storage/db_schema.dart';
import '../offline/domain/request_queue_repository.dart';
import '../sync/mesh_bridge.dart';
import '../sync/outbox_sender.dart';

/// How the alert left the phone.
enum SosChannel {
  /// Stored by the INQAD server: the APC sees it now.
  server,

  /// No internet: sealed and relayed phone-to-phone over Bluetooth; also kept
  /// in the outbox and sent to the server as soon as internet returns.
  mesh,

  /// Saved on the phone only; sent automatically when internet returns.
  queued,
}

class SosResult {
  const SosResult(this.id, this.channel, this.location);
  final String id;
  final SosChannel channel;
  final LocationResult location;
}

/// Finds the position without ever blocking an SOS for long.
typedef Locator = Future<LocationResult> Function();

Future<LocationResult> defaultLocator() => LocationService.current().timeout(
    const Duration(seconds: 12),
    onTimeout: () => const LocationResult.unavailable('No GPS fix yet'));

/// One SOS = one outbox row (its id is the server id and the mesh id).
class SosService {
  SosService({
    required RequestQueueRepository queue,
    required ApiClient api,
    MeshBridge? mesh,
    Locator? locate,
    this.useMesh = true,
  })  : _queue = queue,
        _api = api,
        _mesh = mesh ?? MeshBridge.instance,
        _locate = locate ?? defaultLocator;

  final RequestQueueRepository _queue;
  final ApiClient _api;
  final MeshBridge _mesh;
  final Locator _locate;
  final bool useMesh;

  Future<SosResult> send({
    String severity = 'critical',
    List<String> needs = const [],
    String? message,
  }) async {
    final location = await _locate();
    final queued = await _queue.enqueue(
      type: QueueRequestType.sos,
      payload: {
        'type': 'sos',
        'severity': severity,
        'needs': needs,
        if (message != null && message.trim().isNotEmpty)
          'message': message.trim(),
        'created_at': DateTime.now().toUtc().toIso8601String(),
      },
      latitude: location.latitude,
      longitude: location.longitude,
    );
    final request = queued.request;

    if (_api.isConfigured && await _api.accessToken() != null) {
      final outcome = await OutboxSender(_queue, _api).deliver(request);
      if (outcome == DeliveryOutcome.sent) {
        return SosResult(request.id, SosChannel.server, location);
      }
    }
    if (useMesh) {
      try {
        final relayed = await _mesh.broadcastSos(
          id: request.id,
          severity: severity,
          needs: needs,
          latitude: location.latitude,
          longitude: location.longitude,
        );
        if (relayed) return SosResult(request.id, SosChannel.mesh, location);
      } catch (_) {
        // Bluetooth unavailable: the outbox still holds the alert.
      }
    }
    return SosResult(request.id, SosChannel.queued, location);
  }
}
