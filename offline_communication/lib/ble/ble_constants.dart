import 'package:flutter_ble_peripheral/flutter_ble_peripheral.dart'
    show defaultRxCharacteristicUuid, defaultTxCharacteristicUuid;

/// UUIDs shared by the sender (central) and the receiver (peripheral).
class BleConstants {
  static const serviceUuid = '7a1e0001-5c3b-4f7a-9d2e-8b6c4a1f0d01';

  /// The sender WRITES here.
  static const rxUuid = defaultRxCharacteristicUuid;

  /// The receiver NOTIFIES here (acknowledgements).
  static const txUuid = defaultTxCharacteristicUuid;
}
