import 'dart:async';

/// Turns "run this query" + "something changed" into a stream that emits the
/// current result on listen and again after every change.
///
/// Subscribes to [changes] *before* the first read so no write can slip
/// between the initial read and the subscription, and coalesces bursts of
/// changes into at most one extra read.
Stream<T> watchQuery<T>({
  required Stream<void> changes,
  required Future<T> Function() read,
}) {
  late final StreamController<T> controller;
  StreamSubscription<void>? subscription;
  var reading = false;
  var dirty = false;

  Future<void> refresh() async {
    if (reading) {
      dirty = true;
      return;
    }
    reading = true;
    try {
      do {
        dirty = false;
        final value = await read();
        if (!controller.isClosed) controller.add(value);
      } while (dirty);
    } catch (error, stackTrace) {
      if (!controller.isClosed) controller.addError(error, stackTrace);
    } finally {
      reading = false;
    }
  }

  controller = StreamController<T>(
    onListen: () {
      subscription = changes.listen((_) => unawaited(refresh()));
      unawaited(refresh());
    },
    onCancel: () => subscription?.cancel(),
  );
  return controller.stream;
}
