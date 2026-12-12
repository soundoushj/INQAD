import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/storage/db_schema.dart';
import '../authentication/auth_providers.dart';
import '../authentication/domain/auth_mode.dart';
import '../contacts/contacts_providers.dart';
import '../offline/offline_providers.dart';
import '../profile/profile_providers.dart';
import '../sos/sos_service.dart';
import 'mesh_bridge.dart';
import 'outbox_sender.dart';
import 'profile_sync.dart';

/// What the Home screen shows about connectivity and delivery.
class SyncStatus {
  const SyncStatus({
    this.serverConfigured = false,
    this.online,
    this.pending = 0,
    this.lastSync,
    this.profileSynced = false,
  });

  final bool serverConfigured;

  /// null = not checked yet.
  final bool? online;

  /// Alerts / requests on this phone not yet stored by the server.
  final int pending;
  final DateTime? lastSync;
  final bool profileSynced;

  SyncStatus copyWith(
          {bool? online, int? pending, DateTime? lastSync, bool? profileSynced}) =>
      SyncStatus(
        serverConfigured: serverConfigured,
        online: online ?? this.online,
        pending: pending ?? this.pending,
        lastSync: lastSync ?? this.lastSync,
        profileSynced: profileSynced ?? this.profileSynced,
      );
}

final syncStateStoreProvider =
    Provider<SyncStateStore>((ref) => SecureSyncStateStore());

/// Offline-first loop: nothing here blocks the UI or loses data. Every 30 s
/// (and right after sign-in, an SOS or a profile change) it delivers the
/// outbox, uploads the registration and forwards mesh messages.
class SyncCoordinator extends Notifier<SyncStatus> {
  Timer? _timer;
  bool _busy = false;
  String? _linkedUser;

  @override
  SyncStatus build() {
    final configured = ref.watch(authModeProvider) == AuthMode.backend;
    if (configured) {
      MeshBridge.instance.attach(ref.read(apiClientProvider));
      _timer = Timer.periodic(const Duration(seconds: 30), (_) => syncNow());
      Future.microtask(syncNow);
    }
    ref.onDispose(() => _timer?.cancel());
    return SyncStatus(serverConfigured: configured);
  }

  Future<int> _pending() async {
    final queue = await ref.read(requestQueueRepositoryProvider.future);
    return await queue.countByStatus(QueueStatus.pending) +
        await queue.countByStatus(QueueStatus.sending) +
        await queue.countByStatus(QueueStatus.failed);
  }

  /// One sync round. Safe to call any time; concurrent calls are merged.
  Future<void> syncNow() async {
    if (_busy || !state.serverConfigured) return;
    _busy = true;
    try {
      final api = ref.read(apiClientProvider);
      final session = await ref.read(sessionManagerProvider).currentSession();
      if (session == null || !session.isServerSession) {
        state = state.copyWith(pending: await _pending());
        return;
      }
      if (!await api.isReachable()) {
        state = state.copyWith(online: false, pending: await _pending());
        return;
      }
      final queue = await ref.read(requestQueueRepositoryProvider.future);
      // A failed request (retries exhausted while offline) gets new chances
      // once the server is reachable again: an SOS must never be dropped.
      for (final r in await queue.list(status: QueueStatus.failed)) {
        await queue.requeueFailed(r.id);
      }
      await OutboxSender(queue, api).flush();

      var profileSynced = state.profileSynced;
      try {
        profileSynced = await ProfileSync(
          profiles: ref.read(profileRepositoryProvider),
          contacts: ref.read(contactsRepositoryProvider),
          api: api,
          state: ref.read(syncStateStoreProvider),
        ).push();
      } on ApiException {
        // Invalid profile data is fixed by the user; alerts still go out.
      }

      final userId = session.userId;
      if (userId != null && _linkedUser != userId) {
        try {
          await MeshBridge.instance.linkDevice(userId);
          _linkedUser = userId;
        } catch (_) {}
      }
      try {
        await MeshBridge.instance.uploadToServer();
      } catch (_) {}

      state = state.copyWith(
        online: true,
        pending: await _pending(),
        lastSync: DateTime.now(),
        profileSynced: profileSynced,
      );
    } on ApiOffline {
      state = state.copyWith(online: false);
    } catch (_) {
      // Storage/plugin errors: try again on the next round.
    } finally {
      _busy = false;
    }
  }
}

final syncCoordinatorProvider =
    NotifierProvider<SyncCoordinator, SyncStatus>(SyncCoordinator.new);

final sosServiceProvider = FutureProvider<SosService>((ref) async => SosService(
      queue: await ref.watch(requestQueueRepositoryProvider.future),
      api: ref.watch(apiClientProvider),
    ));
