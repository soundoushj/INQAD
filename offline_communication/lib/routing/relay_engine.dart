import '../ble/ble_central_service.dart';
import '../ble/ble_peripheral_service.dart';
import '../database/message_dao.dart';
import '../security/encryption_service.dart';
import '../security/rescue_public_key.dart';
import 'message_sync.dart';

enum AppRole { victim, relay, rescue }

/// Runs the automatic cycle. A phone uses only one BLE role at a time.
/// victim: central only. rescue: peripheral only. relay: alternates.
class RelayEngine {
  RelayEngine({
    required this.role,
    required this.log,
    required this.onChanged,
    this.upload,
  });

  final AppRole role;
  final void Function(String) log;
  final void Function() onChanged;

  /// Optional internet gateway (see `BackendGateway`): called between BLE
  /// cycles; returns a short report, or null when there was nothing to do or
  /// no internet. Errors never stop the mesh.
  final Future<String?> Function()? upload;
  DateTime _lastUpload = DateTime.fromMillisecondsSinceEpoch(0);

  late final _peripheral =
      BlePeripheralService(log, isRescue: role == AppRole.rescue);
  late final _central = BleCentralService(log);
  final _sync = MessageSync();
  final _dao = MessageDao();

  bool _running = false;
  bool _stop = false;
  bool _wake = false;

  bool get isRunning => _running;
  bool get isStopping => _running && _stop;

  /// Skips the current pause, for example after a new SOS.
  void wake() => _wake = true;

  void stop() => _stop = true;

  Future<void> start() async {
    if (_running) return;
    _stop = false;
    if (role == AppRole.rescue) {
      final mine = await EncryptionService.rescueKeyOfThisPhone();
      if (mine != rescueKey) {
        log('Put this in rescue_public_key.dart, then reinstall. '
            'RESCUE KEY: $mine');
        return;
      }
      // stop() during the key check must win.
      if (_running || _stop) return;
    }
    _running = true;
    onChanged();
    try {
      while (!_stop) {
        // Internet first: a failed BLE scan must not block the upload.
        await _uploadToServer();
        try {
          // Every role purges expired messages (a rescue phone never runs
          // _forward and would otherwise fill up its 200-message store).
          await _dao.deleteExpiredMessages();
          if (role == AppRole.victim) {
            await _forward();
            await _pause(20);
          } else {
            await _listen();
            if (!_stop && role == AppRole.relay) await _forward();
          }
        } catch (e) {
          log('Will retry: $e');
          await _pause(5);
        }
      }
    } finally {
      if (role != AppRole.victim) await _peripheral.stop();
      _running = false;
      log('Stopped');
      onChanged();
    }
  }

  /// Hands what this phone holds to the server when internet is available.
  Future<void> _uploadToServer() async {
    final up = upload;
    if (up == null || _stop) return;
    if (DateTime.now().difference(_lastUpload) < const Duration(seconds: 30)) {
      return;
    }
    _lastUpload = DateTime.now();
    try {
      final report = await up();
      if (report != null) log('Server: $report');
    } catch (e) {
      log('Server upload failed: $e');
    }
  }

  /// Advertises for 30 s, longer if a phone is still talking to us.
  Future<void> _listen() async {
    await _peripheral.start();
    await _pause(30);
    while (!_stop && _peripheral.idleFor < const Duration(seconds: 10)) {
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    await _peripheral.stop();
  }

  /// Connect, synchronise, disconnect.
  Future<void> _forward() async {
    await _dao.deleteExpiredMessages();
    final messages = await _sync.candidates();
    if (messages.isEmpty) return;
    log('${messages.length} message(s) not yet delivered');
    try {
      await _central.connectToReceiver();
      await _sync.run(_central, messages, log);
    } finally {
      await _central.disconnect();
    }
  }

  Future<void> _pause(int seconds) async {
    for (var i = 0; i < seconds && !_stop && !_wake; i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    _wake = false;
  }
}
