import 'package:permission_handler/permission_handler.dart';

import 'permission_service.dart';

class PlatformPermissionService implements PermissionService {
  @override
  Future<PermissionOutcome> request(AppPermission permission) async {
    switch (permission) {
      case AppPermission.location:
        final status = await Permission.locationWhenInUse.request();
        if (status.isGranted || status.isLimited) {
          return PermissionOutcome.granted;
        }
        if (status.isPermanentlyDenied) {
          return PermissionOutcome.permanentlyDenied;
        }
        return PermissionOutcome.denied;
      case AppPermission.wifi:
        // Android needs no runtime prompt for connectivity status
        // (ACCESS_NETWORK_STATE is an install-time permission).
        return PermissionOutcome.granted;
      case AppPermission.bluetooth:
        // Offline mesh (phone-to-phone SOS relay): scan, connect, advertise.
        final statuses = await [
          Permission.bluetoothScan,
          Permission.bluetoothConnect,
          Permission.bluetoothAdvertise,
        ].request();
        final all = statuses.values;
        if (all.every((s) => s.isGranted || s.isLimited)) {
          return PermissionOutcome.granted;
        }
        if (all.any((s) => s.isPermanentlyDenied)) {
          return PermissionOutcome.permanentlyDenied;
        }
        return PermissionOutcome.denied;
    }
  }

  @override
  Future<void> openSettings() async {
    await openAppSettings();
  }
}
