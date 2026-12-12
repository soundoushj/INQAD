import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../models/emergency_message.dart';
import 'ble_constants.dart';
import 'ble_packet_handler.dart';

/// The other phone answered, but did not accept the message.
class RejectedMessage implements Exception {
  RejectedMessage(this.reply);

  final String reply;
}

/// Central role: scans, connects, writes and waits for replies.
class BleCentralService {
  BleCentralService(this.log);

  final void Function(String message) log;

  BluetoothDevice? _device;
  BluetoothCharacteristic? _rx;
  BluetoothCharacteristic? _tx;

  Future<void> connectToReceiver() async {
    await disconnect();
    await _ensureBluetoothOn();
    final device = await _findReceiver();
    await _connect(device);
  }

  Future<void> _ensureBluetoothOn() async {
    if (!await FlutterBluePlus.isSupported) {
      throw Exception('BLE is not supported on this phone');
    }
    final state = await FlutterBluePlus.adapterState
        .where((s) => s != BluetoothAdapterState.unknown)
        .first;
    if (state != BluetoothAdapterState.on) {
      await FlutterBluePlus.turnOn();
    }
  }

  /// Returns the first phone advertising our service UUID.
  Future<BluetoothDevice> _findReceiver() async {
    final found = Completer<BluetoothDevice>();
    final subscription = FlutterBluePlus.onScanResults.listen((results) {
      if (results.isNotEmpty && !found.isCompleted) {
        final result = results.first;
        log('Found ${result.device.remoteId} (${result.rssi} dBm)');
        found.complete(result.device);
      }
    });
    try {
      log('Scanning...');
      await FlutterBluePlus.startScan(
        withServices: [Guid(BleConstants.serviceUuid)],
        timeout: const Duration(seconds: 15),
      );
      return await found.future.timeout(const Duration(seconds: 16));
    } on TimeoutException {
      throw Exception('No phone in range');
    } finally {
      await FlutterBluePlus.stopScan();
      await subscription.cancel();
    }
  }

  Future<void> _connect(BluetoothDevice device) async {
    _device = device;
    // License.nonprofit: personal, educational and nonprofit use only.
    await device.connect(
      license: License.nonprofit,
      timeout: const Duration(seconds: 15),
    );
    final services = await device.discoverServices();
    final service = services.firstWhere(
      (s) => s.uuid == Guid(BleConstants.serviceUuid),
      orElse: () => throw Exception('Service not found'),
    );
    BluetoothCharacteristic find(String uuid) =>
        service.characteristics.firstWhere(
          (c) => c.uuid == Guid(uuid),
          orElse: () => throw Exception('Characteristic $uuid not found'),
        );
    _rx = find(BleConstants.rxUuid);
    _tx = find(BleConstants.txUuid);
    await _tx!.setNotifyValue(true);
    log('Connected');
  }

  /// "Do you have this message?" Reply: NEED, STORED or DELIVERED.
  Future<List<String>> query(String id) => _exchange([utf8.encode('HAVE $id')], id);

  /// Sends a whole message. Reply: STORED or DELIVERED.
  Future<List<String>> send(EmergencyMessage message) async {
    final device = _device;
    if (device == null) throw Exception('Not connected');
    return _exchange(
        splitIntoPackets(message.encode(), device.mtuNow), message.id);
  }

  /// A successful write is not proof of reception: we wait for the reply.
  Future<List<String>> _exchange(List<Uint8List> packets, String id) async {
    final rx = _rx;
    final tx = _tx;
    if (rx == null || tx == null) throw Exception('Not connected');

    final reply = tx.onValueReceived.first.timeout(const Duration(seconds: 15));
    reply.ignore(); // avoids an unhandled error if write() fails first
    for (final packet in packets) {
      await rx.write(packet);
    }

    final answer = utf8.decode(await reply, allowMalformed: true);
    final parts = answer.split(' ');
    if (parts.length >= 2 && parts[1] == id) return parts;
    throw RejectedMessage(answer);
  }

  Future<void> disconnect() async {
    _rx = null;
    _tx = null;
    await _device?.disconnect();
    _device = null;
  }
}
