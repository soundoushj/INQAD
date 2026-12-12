import '../models/emergency_message.dart';
import 'encryption_service.dart';

class MessageValidator {
  static const maxHops = 10;
  static const maxBytes = 2048;

  /// Returns null if the message is valid, otherwise a short reason.
  static String? validate(EmergencyMessage message) {
    final now = DateTime.now().toUtc();
    if (!message.expiresAt.isAfter(now)) return 'expired';
    if (!message.expiresAt.isAfter(message.createdAt)) return 'bad dates';
    if (message.id.length != 36) return 'bad id';
    if (message.senderId.isEmpty || message.senderId.length > 64) {
      return 'bad sender';
    }
    if (message.hopCount < 0 || message.hopCount > maxHops) {
      return 'bad hop count';
    }
    final lat = message.latitude;
    final lng = message.longitude;
    if ((lat == null) != (lng == null)) return 'incomplete location';
    if (lat != null && lng != null && (lat.abs() > 90 || lng.abs() > 180)) {
      return 'bad location';
    }
    if (message.sealed == null &&
        message.type == MessageType.aidRequest &&
        message.needs.isEmpty) {
      return 'select a need';
    }
    return null;
  }

  /// Stricter checks for anything that arrives from another phone.
  static Future<String?> validateReceived(EmergencyMessage message) async {
    final error = validate(message);
    if (error != null) return error;
    if (message.latitude != null || message.needs.isNotEmpty) {
      return 'not encrypted';
    }
    if (message.expiresAt.difference(message.createdAt) >
        const Duration(hours: 48)) {
      return 'lifetime too long';
    }
    if (!await EncryptionService.verify(message)) return 'bad signature';
    return null;
  }
}
