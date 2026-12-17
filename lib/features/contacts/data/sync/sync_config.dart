import 'dart:math' as math;

/// Retry policy for the sync queue.
class SyncConfig {
  const SyncConfig({
    this.maxAttempts = 5,
    this.baseDelay = const Duration(seconds: 2),
    this.maxDelay = const Duration(minutes: 5),
  });

  /// After this many failed attempts an operation is parked as `failed` and
  /// surfaced to the user.
  final int maxAttempts;
  final Duration baseDelay;
  final Duration maxDelay;

  /// Exponential backoff: 2s, 4s, 8s, 16s ... capped at [maxDelay].
  /// [attempt] is the 1-based number of the attempt that just failed.
  Duration delayFor(int attempt) {
    final exponent = math.min(math.max(attempt - 1, 0), 20);
    final millis = math.min(
      baseDelay.inMilliseconds * (1 << exponent),
      maxDelay.inMilliseconds,
    );
    return Duration(milliseconds: millis);
  }
}
