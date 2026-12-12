import 'dart:math';
import 'dart:typed_data';

import '../security/message_validator.dart';

// Packet = version(1) transferId(4) index(2) total(2) crc32(4) data(...)
const _version = 1;
const _headerSize = 13;

/// Kept small on purpose, so that chunking is really used and tested.
const _maxPacket = 100;

/// Detects accidental corruption only. It is NOT a security feature.
int crc32(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
    }
  }
  return crc ^ 0xFFFFFFFF;
}

/// Splits a message into packets that fit in one BLE write.
List<Uint8List> splitIntoPackets(Uint8List message, int mtu) {
  final size = min(mtu - 3, _maxPacket) - _headerSize;
  if (size <= 0) throw Exception('MTU too small: $mtu');
  if (message.length > MessageValidator.maxBytes) {
    throw Exception('Message too large');
  }
  final total = (message.length / size).ceil();
  final transferId = Random.secure().nextInt(0xFFFFFFFF);
  final checksum = crc32(message);

  return List.generate(total, (index) {
    final data = message.sublist(
        index * size, min((index + 1) * size, message.length));
    final packet = Uint8List(_headerSize + data.length);
    ByteData.sublistView(packet)
      ..setUint8(0, _version)
      ..setUint32(1, transferId)
      ..setUint16(5, index)
      ..setUint16(7, total)
      ..setUint32(9, checksum);
    packet.setAll(_headerSize, data);
    return packet;
  });
}

class _Transfer {
  _Transfer(this.total, this.checksum);

  final int total;
  final int checksum;
  final started = DateTime.now();
  final chunks = <int, Uint8List>{};
}

/// Rebuilds messages on the receiver side.
class PacketReassembler {
  final _transfers = <int, _Transfer>{};

  /// Returns the full message after the last chunk, otherwise null.
  /// Throws [FormatException] on invalid input.
  Uint8List? add(Uint8List packet) {
    if (packet.length <= _headerSize || packet[0] != _version) {
      throw const FormatException('Bad packet');
    }
    final header = ByteData.sublistView(packet);
    final id = header.getUint32(1);
    final index = header.getUint16(5);
    final total = header.getUint16(7);
    final checksum = header.getUint32(9);
    if (index >= total || total > 400) {
      throw const FormatException('Bad chunk numbers');
    }

    _transfers.removeWhere((_, t) =>
        DateTime.now().difference(t.started) > const Duration(seconds: 30));
    if (!_transfers.containsKey(id) && _transfers.length >= 4) {
      throw const FormatException('Too many transfers');
    }
    final transfer =
        _transfers.putIfAbsent(id, () => _Transfer(total, checksum));
    if (transfer.total != total || transfer.checksum != checksum) {
      _transfers.remove(id);
      throw const FormatException('Chunk mismatch');
    }
    transfer.chunks[index] = packet.sublist(_headerSize);

    final size = transfer.chunks.values.fold<int>(0, (s, c) => s + c.length);
    if (size > MessageValidator.maxBytes) {
      _transfers.remove(id);
      throw const FormatException('Message too large');
    }
    if (transfer.chunks.length < total) return null;

    _transfers.remove(id);
    final builder = BytesBuilder();
    for (var i = 0; i < total; i++) {
      builder.add(transfer.chunks[i]!);
    }
    final message = builder.takeBytes();
    if (crc32(message) != checksum) {
      throw const FormatException('Checksum mismatch');
    }
    return message;
  }
}
