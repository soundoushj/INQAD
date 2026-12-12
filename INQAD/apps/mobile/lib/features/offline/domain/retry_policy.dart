import 'dart:math' as math;

/// Exponential backoff for failed deliveries (pure, easy to test).
class RetryPolicy {
  const RetryPolicy({
    this.maxAttempts = 8,
    this.baseDelay = const Duration(seconds: 30),
    this.maxDelay = const Duration(minutes: 15),
  });

  /// After this many failed attempts the request becomes `failed`.
  final int maxAttempts;
  final Duration baseDelay;
  final Duration maxDelay;

  bool isExhausted(int failedAttempts) => failedAttempts >= maxAttempts;

  /// Wait before the next try, given how many attempts have failed so far
  /// (>= 1): base, 2x base, 4x base ... capped at [maxDelay].
  Duration delayAfter(int failedAttempts) {
    final exponent = math.max(0, math.min(20, failedAttempts - 1));
    final delay = baseDelay * (1 << exponent);
    return delay > maxDelay ? maxDelay : delay;
  }
}
