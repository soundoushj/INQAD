import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_ble_peripheral/flutter_ble_peripheral.dart';

import '../database/message_dao.dart';
import '../models/emergency_message.dart';
import '../security/encryption_service.dart';
import '../security/message_validator.dart';
import '../security/rate_limiter.dart';
import 'ble_constants.dart';
import 'ble_packet_handler.dart';

/// Peripheral role: advertises, receives, saves and replies.
class BlePeripheralService {
  BlePeripheralService(this.log, {required this.isRescue});

  final void Function(String message) log;

  /// A rescue phone is the destination: what it saves is DELIVERED.
  final bool isRescue;

  final _peripheral = FlutterBlePeripheral();
  final _reassembler = PacketReassembler();
  final _dao = MessageDao();
  final _subscriptions = <StreamSubscription<dynamic>>[];
  DateTime _lastActivity = DateTime.fromMillisecondsSinceEpoch(0);

  Duration get idleFor => DateTime.now().difference(_lastActivity);

  Future<void> start() async {
    await stop();
    if (!await _peripheral.isSupported) {
      throw Exception('This phone cannot advertise over BLE');
    }

    var permission = await _peripheral.hasPermission();
    if (permission != PeripheralBluetoothState.granted &&
        permission != PeripheralBluetoothState.ready) {
      permission = await _peripheral.requestPermission();
    }
    if (permission == PeripheralBluetoothState.denied ||
        permission == PeripheralBluetoothState.permanentlyDenied) {
      throw Exception('Bluetooth permission denied (allow it in Settings)');
    }

    if (!await _peripheral.isBluetoothOn) {
      await _peripheral.enableBluetooth();
      if (!await _peripheral.isBluetoothOn) {
        throw Exception('Bluetooth is off');
      }
    }

    _subscriptions.add(_peripheral.onDataReceived.listen(_onData));
    _subscriptions.add(_peripheral.onSubscriptionChanged.listen((subscribed) {
      _lastActivity = DateTime.now();
      log(subscribed ? 'A phone connected' : 'The phone left');
    }));

    await _peripheral.start(
      advertiseData: AdvertiseDataCore(serviceUuid: BleConstants.serviceUuid),
      gattServer: GattServerSettings(serviceUuid: BleConstants.serviceUuid),
      // connectable is false by default, so it must be set here.
      androidSettings: AndroidAdvertiseSettings(
        advertiseSettings: AdvertiseSettings(connectable: true, timeout: 0),
      ),
    );
    log('Advertising...');
  }

  Future<void> _onData(Uint8List packet) async {
    _lastActivity = DateTime.now();
    try {
      final text = utf8.decode(packet, allowMalformed: true);
      if (text.startsWith('HAVE ')) {
        final id = text.substring(5);
        if (await _dao.statusOf(id) == null) {
          await _reply('NEED $id');
        } else {
          await _confirm(id);
        }
        return;
      }

      final bytes = _reassembler.add(packet);
      if (bytes == null) return; // more chunks to come
      await _accept(EmergencyMessage.decode(bytes));
    } catch (e) {
      log('Rejected: $e');
      await _reply('ERR invalid data');
    }
  }

  Future<void> _accept(EmergencyMessage message) async {
    if (await _dao.statusOf(message.id) != null) {
      log('Duplicate ignored: ${message.id.substring(0, 8)}');
      await _confirm(message.id);
      return;
    }
    var error = await MessageValidator.validateReceived(message);
    final readable =
        isRescue ? await EncryptionService.reveal(message) : message;
    error ??= readable == null ? 'cannot decrypt' : null;
    error ??= await _dao.count() >= 200 ? 'storage full' : null;
    error ??= RateLimiter.allow(message.senderId) ? null : 'rate limit';
    if (error != null) {
      log('Rejected: $error');
      await _reply('ERR $error');
      return;
    }
    await _dao.insertMessage(message.copyWith(
      hopCount: message.hopCount + 1,
      status: MessageStatus.pending,
    ));
    log('Saved: ${readable!.summary}');
    await _confirm(message.id);
  }

  /// The rescue phone signs a receipt. Others pass on the one they hold.
  Future<void> _confirm(String id) async {
    if (isRescue) {
      await _dao.markDelivered(id, await EncryptionService.signReceipt(id));
    }
    final receipt = await _dao.receiptOf(id);
    await _reply(
        receipt == null ? 'STORED $id' : 'DELIVERED $id $receipt');
  }

  Future<void> _reply(String text) async {
    try {
      await _peripheral.sendData(utf8.encode(text));
    } catch (e) {
      log('Reply failed: $e');
    }
  }

  Future<void> stop() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    try {
      await _peripheral.stop();
    } catch (e) {
      log('Stop advertising failed: $e');
    }
  }
}
