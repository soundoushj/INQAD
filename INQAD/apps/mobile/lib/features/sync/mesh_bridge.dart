import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:offline_communication/database/message_dao.dart';
import 'package:offline_communication/models/emergency_message.dart' as mesh;
import 'package:offline_communication/routing/relay_engine.dart';
import 'package:offline_communication/security/encryption_service.dart';
import 'package:offline_communication/security/message_validator.dart';
import 'package:offline_communication/sync/backend_gateway.dart';

import '../../core/network/api_client.dart';
import '../../core/permissions/permission_service.dart';
import '../../core/permissions/platform_permission_service.dart';

/// What this phone does on the Bluetooth mesh, chosen by the user.
enum MeshMode {
  /// Victim only when needed: relays this phone's own SOS until it has
  /// reached the next hop or the server, then stops.
  auto,

  /// Receives, stores and forwards everyone's alerts.
  relay,

  /// Rescue team phone: collects alerts (requires the pinned rescue keys).
  rescue,
}

/// Why a mode could not be started.
class MeshModeError implements Exception {
  const MeshModeError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The INQAD app's link to the offline Bluetooth mesh (`offline_communication`
/// module, used unchanged). An SOS that cannot reach the server is sealed for
/// the rescue team, signed, and relayed phone-to-phone; any phone of the mesh
/// that gets internet uploads it. The mesh message reuses the outbox id, so the
/// server stores the alert once whichever path arrives first.
class MeshBridge {
  MeshBridge._();
  static final instance = MeshBridge._();

  static const _modeKey = 'inqad.mesh.role';

  final _dao = MessageDao();
  final _storage = const FlutterSecureStorage();

  RelayEngine? _engine;
  Future<void>? _engineDone;
  Future<void> _lock = Future.value();

  /// Asks for the Bluetooth runtime permissions; replaceable in tests.
  Future<bool> Function() requestBluetooth = () async =>
      await PlatformPermissionService().request(AppPermission.bluetooth) ==
      PermissionOutcome.granted;

  /// Last lines of mesh activity, newest first (no personal data).
  final activity = ValueNotifier<List<String>>(const []);
  final running = ValueNotifier<bool>(false);
  final mode = ValueNotifier<MeshMode>(MeshMode.auto);

  /// Role of the engine that is running now (null when stopped).
  final activeRole = ValueNotifier<AppRole?>(null);

  void _log(String line) {
    final now = DateTime.now();
    final t = '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}';
    activity.value = ['$t  $line', ...activity.value].take(30).toList();
  }

  /// Runs [body] after any start/stop in progress (no two engines at once).
  Future<T> _serial<T>(Future<T> Function() body) {
    final result = _lock.then((_) => body());
    _lock = result.then((_) {}, onError: (_) {});
    return result;
  }

  static mesh.Severity _severity(String s) => mesh.Severity.values
      .firstWhere((x) => x.name == s, orElse: () => mesh.Severity.critical);

  /// Seals, signs and stores the SOS for relaying. Returns false when the mesh
  /// cannot carry it (rescue key missing, invalid data, Bluetooth refused).
  /// With [relay] false the message is only stored (true = stored).
  Future<bool> broadcastSos({
    required String id,
    required String severity,
    required List<String> needs,
    double? latitude,
    double? longitude,
    bool relay = true,
  }) async {
    if (!EncryptionService.isConfigured) return false;
    if (!await _dao.messageExists(id)) {
      final now = DateTime.now().toUtc();
      final message = mesh.EmergencyMessage(
        id: id,
        senderId: await EncryptionService.deviceId(),
        type: mesh.MessageType.sos,
        latitude: latitude,
        longitude: longitude,
        severity: _severity(severity),
        needs: {
          for (final n in needs)
            ...mesh.Need.values.where((x) => x.name == n),
        },
        createdAt: now,
        expiresAt: now.add(const Duration(hours: 24)),
        hopCount: 0,
        status: mesh.MessageStatus.pending,
      );
      if (MessageValidator.validate(message) != null) return false;
      await _dao.insertMessage(await EncryptionService.protect(message));
      _log('SOS sealed and queued for nearby phones');
    }
    if (!relay) return true;
    return _serial(() async {
      final role = activeRole.value;
      if (role == AppRole.victim || role == AppRole.relay) {
        _engine?.wake();
        return true;
      }
      // The rescue phone keeps its own alert; the server upload carries it.
      if (role == AppRole.rescue) return false;
      return _startEngine(AppRole.victim);
    });
  }

  /// Alerts on this phone that still need the mesh: no verified rescue
  /// receipt (`delivered`), not saved by the INQAD server, not expired. A
  /// relay having stored a copy is not proof of delivery, so those count.
  Future<int> needsRelay() async {
    final now = DateTime.now().toUtc();
    return (await _dao.getAllMessages())
        .where((m) =>
            m.status != mesh.MessageStatus.delivered &&
            m.status != mesh.MessageStatus.expired &&
            !BackendGateway.serverConfirmed.contains(m.id) &&
            m.expiresAt.isAfter(now))
        .length;
  }

  /// Same as [needsRelay]: alerts not yet with the rescue team or server.
  Future<int> undelivered() => needsRelay();

  /// At app start: restores the chosen mode, and resumes relaying this
  /// phone's own alerts if some are still waiting.
  Future<void> resume() async {
    MeshMode saved = MeshMode.auto;
    try {
      final v = await _storage.read(key: _modeKey);
      saved = MeshMode.values.firstWhere((m) => m.name == v,
          orElse: () => MeshMode.auto);
    } catch (_) {}
    try {
      await setMode(saved, persist: false);
    } on MeshModeError catch (e) {
      _log(e.message);
    }
  }

  /// Switches the mesh role. Throws [MeshModeError] when it cannot start
  /// (no rescue keys on this phone, Bluetooth refused); the mode is then
  /// left unchanged.
  Future<void> setMode(MeshMode next, {bool persist = true}) =>
      _serial(() async {
        if (next == MeshMode.rescue && !await EncryptionService.isRescuePhone()) {
          throw const MeshModeError(
              'This phone does not hold the rescue team keys.');
        }
        final role = switch (next) {
          MeshMode.relay => AppRole.relay,
          MeshMode.rescue => AppRole.rescue,
          MeshMode.auto => await needsRelay() > 0 ? AppRole.victim : null,
        };
        if (role != activeRole.value || !(_engine?.isRunning ?? false)) {
          await _stopEngine();
          if (role != null && !await _startEngine(role)) {
            throw const MeshModeError('Bluetooth permission is needed.');
          }
        }
        mode.value = next;
        if (persist) await _storage.write(key: _modeKey, value: next.name);
      });

  /// Starts [role] once the old engine has fully stopped. False when the
  /// Bluetooth permission is refused.
  Future<bool> _startEngine(AppRole role) async {
    if (role == activeRole.value && (_engine?.isRunning ?? false)) return true;
    await _stopEngine();
    if (!await requestBluetooth()) {
      _log('Bluetooth permission refused: mesh not started');
      return false;
    }
    late final RelayEngine engine;
    engine = RelayEngine(
      role: role,
      log: _log,
      onChanged: () {
        if (!identical(_engine, engine)) return;
        running.value = engine.isRunning;
        if (!engine.isRunning) activeRole.value = null;
      },
      upload: _upload,
    );
    _engine = engine;
    activeRole.value = role;
    _engineDone = engine.start();
    return true;
  }

  Future<void> _stopEngine() async {
    final done = _engineDone;
    _engine?.stop();
    if (done != null) {
      try {
        await done;
      } catch (_) {}
    }
    _engine = null;
    _engineDone = null;
    activeRole.value = null;
    running.value = false;
  }

  void wake() => _engine?.wake();

  /// Stops the mesh now (the chosen mode is kept for the next start).
  Future<void> stop() => _serial(_stopEngine);

  ApiClient? _api;

  /// Gives the mesh internet access through the app's signed-in session.
  void attach(ApiClient api) => _api = api;

  BackendGateway? _gateway() {
    final api = _api;
    if (api == null || !api.isConfigured) return null;
    return BackendGateway(baseUrl: api.baseUrl, accessToken: api.accessToken);
  }

  /// Called from inside the engine loop (every 30 s, with or without
  /// internet): uploads, then ends automatic victim mode once done.
  Future<String?> _upload() async {
    try {
      final r = await uploadToServer(stopWhenDone: false);
      return r == null || r.delivered + r.rejected == 0 ? null : r.toString();
    } finally {
      if (mode.value == MeshMode.auto &&
          activeRole.value == AppRole.victim &&
          await needsRelay() == 0) {
        _log('All alerts reached the rescue team or server');
        _engine?.stop(); // not stop(): that would wait for this very loop.
      }
    }
  }

  /// Uploads what the mesh holds. The server's acceptance marks a message
  /// `stored` (never `delivered`: only a verified rescue receipt does that).
  /// In automatic mode the victim role stops once nothing needs relaying.
  Future<GatewayReport?> uploadToServer({bool stopWhenDone = true}) async {
    final g = _gateway();
    if (g == null) return null;
    GatewayReport report;
    try {
      if (await _dao.count() == 0) return null;
      report = await g.uploadPending();
    } finally {
      g.close();
    }
    if (report.delivered > 0) {
      _log('Server saved ${report.delivered} alert(s)');
    }
    if (stopWhenDone &&
        mode.value == MeshMode.auto &&
        activeRole.value == AppRole.victim &&
        await needsRelay() == 0) {
      await stop();
    }
    return report;
  }

  /// Links this phone's mesh key to the account (once per account).
  Future<void> linkDevice(String userId) async {
    final g = _gateway();
    if (g == null) return;
    try {
      await g.linkDevice(userId,
          platform: defaultTargetPlatform == TargetPlatform.iOS
              ? 'ios'
              : 'android');
    } finally {
      g.close();
    }
  }
}
