import 'dart:async';

/// One transport owner, FIFO including connect, scan, disconnect and print.
/// Every explicit tap creates a job, including repeated taps on one comment.
class SerialExecutor {
  Future<void> _tail = Future<void>.value();
  int pending = 0;
  Future<T> run<T>(Future<T> Function() task) {
    final result = Completer<T>();
    pending++;
    _tail = _tail.then((_) async {
      try {
        result.complete(await task());
      } catch (e, st) {
        result.completeError(e, st);
      } finally {
        pending--;
      }
    });
    return result.future;
  }
}
