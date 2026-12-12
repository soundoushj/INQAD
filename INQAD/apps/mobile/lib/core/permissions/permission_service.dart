enum AppPermission { location, wifi, bluetooth }

enum PermissionOutcome {
  granted,
  denied,
  permanentlyDenied,

  /// Feature not implemented yet (e.g. Bluetooth before Phase 9).
  unsupported,
}

/// Replaceable so UI and tests do not touch the OS directly.
abstract class PermissionService {
  Future<PermissionOutcome> request(AppPermission permission);
  Future<void> openSettings();
}
