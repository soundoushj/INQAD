/// Limits how many NEW messages are accepted per minute.
class RateLimiter {
  static const perSender = 5;
  static const total = 20;

  static final _events = <({DateTime at, String sender})>[];

  static bool allow(String senderId) {
    final now = DateTime.now();
    _events.removeWhere(
        (e) => now.difference(e.at) > const Duration(minutes: 1));
    if (_events.length >= total ||
        _events.where((e) => e.sender == senderId).length >= perSender) {
      return false;
    }
    _events.add((at: now, sender: senderId));
    return true;
  }
}
