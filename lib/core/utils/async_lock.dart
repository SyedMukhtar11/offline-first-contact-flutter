import 'dart:async';

/// A minimal FIFO mutex. Actions passed to [synchronized] never overlap, which
/// lets read-plan-write sequences on the local database stay atomic even
/// though every individual call is asynchronous.
///
/// Not re-entrant: never call [synchronized] from inside an action that is
/// already running under the same lock.
class AsyncLock {
  Future<void> _tail = Future<void>.value();

  Future<T> synchronized<T>(Future<T> Function() action) {
    final result = Completer<T>();
    final previous = _tail;
    _tail = result.future.then<void>((_) {}, onError: (_) {});
    previous.then<void>((_) async {
      try {
        result.complete(await action());
      } catch (error, stackTrace) {
        result.completeError(error, stackTrace);
      }
    });
    return result.future;
  }
}
