import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:chotlive/services/serial_executor.dart';

void main() {
  test('FIFO keeps repeated taps and recovers after a job fails', () async {
    final queue = SerialExecutor();
    final release = Completer<void>();
    final events = <String>[];
    final first = queue.run(() async {
      events.add('first');
      await release.future;
      return 1;
    });
    final failed = queue.run<int>(() async {
      events.add('failed');
      throw StateError('transport lost');
    });
    final failureCheck = expectLater(failed, throwsStateError);
    final repeated = queue.run(() async {
      events.add('first');
      return 2;
    });
    expect(queue.pending, 3);
    await Future<void>.delayed(Duration.zero);
    expect(events, ['first']);
    release.complete();
    expect(await first, 1);
    await failureCheck;
    expect(await repeated, 2);
    expect(events, ['first', 'failed', 'first']);
    expect(queue.pending, 0);
  });
}
