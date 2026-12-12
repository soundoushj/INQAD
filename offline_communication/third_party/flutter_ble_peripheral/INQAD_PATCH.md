# flutter_ble_peripheral 3.2.0 — INQAD patch

Copy of `flutter_ble_peripheral` 3.2.0 from pub.dev (BSD licence, see LICENSE),
without `example/` and `test/`. One file changed:
`android/src/main/kotlin/dev/steenbakker/flutter_ble_peripheral/FlutterBlePeripheralManager.kt`.

**Bug:** the manager read `adapter.bluetoothLeAdvertiser` once, when the plugin
attached (app start). Android returns `null` unless the adapter is fully ON at
that moment, so if Bluetooth was off or still turning on, the field stayed
`null` for the whole run and `mBluetoothLeAdvertiser!!.startAdvertising()` threw a
NullPointerException (OPPO CPH2121, Android 12 / ColorOS 12.1). When the start
came from the "enable Bluetooth" activity result, the exception crashed the app.

**Fix:**
- The advertiser is read from the adapter each time it is used.
- If it is still `null`, start reports `ADVERTISE_FAILED_INTERNAL_ERROR` through
  the normal advertise callback (Dart gets a `PlatformException`), instead of
  throwing.
- Stop uses a null-safe call (with the adapter off, Android has already stopped
  advertising).

Nothing else changed: same Dart API, method channel, advertising data and GATT
server. Remove this copy once upstream ships an equivalent fix.
