import '../models/emergency_message.dart';
import '../security/message_validator.dart';

/// Decides which messages are passed on, and in which order.
class RoutingPolicy {
  static List<EmergencyMessage> select(List<EmergencyMessage> all) {
    final now = DateTime.now().toUtc();
    final selected = all
        .where((m) =>
            m.status != MessageStatus.delivered &&
            m.expiresAt.isAfter(now) &&
            m.hopCount < MessageValidator.maxHops)
        .toList();
    // Most urgent first, then oldest first.
    selected.sort((a, b) {
      final byPriority = b.priority.compareTo(a.priority);
      return byPriority != 0 ? byPriority : a.createdAt.compareTo(b.createdAt);
    });
    return selected;
  }
}
