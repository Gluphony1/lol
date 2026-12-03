import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/features/player/domain/latest_serial_executor.dart';

void main() {
  test('skips queued requests superseded before they start', () async {
    final executor = LatestSerialExecutor();
    final firstStarted = Completer<void>();
    final releaseFirst = Completer<void>();
    final started = <int>[];
    var firstStillCurrentWhenReleased = true;

    final first = executor.run((generation) async {
      started.add(generation);
      firstStarted.complete();
      await releaseFirst.future;
      firstStillCurrentWhenReleased = executor.isCurrent(generation);
    });
    await firstStarted.future;

    final superseded = executor.run((generation) async {
      started.add(generation);
    });
    final latest = executor.run((generation) async {
      started.add(generation);
    });

    releaseFirst.complete();
    await Future.wait([first, superseded, latest]);

    expect(started, [1, 3]);
    expect(firstStillCurrentWhenReleased, isFalse);
  });

  test('never overlaps active operations', () async {
    final executor = LatestSerialExecutor();
    final releaseFirst = Completer<void>();
    var active = 0;
    var maximumActive = 0;

    Future<void> operation(int generation) async {
      active++;
      if (active > maximumActive) maximumActive = active;
      if (generation == 1) await releaseFirst.future;
      active--;
    }

    final first = executor.run(operation);
    await Future<void>.delayed(Duration.zero);
    final second = executor.run(operation);
    releaseFirst.complete();
    await Future.wait([first, second]);

    expect(maximumActive, 1);
  });

  test('an operation error does not block the next request', () async {
    final executor = LatestSerialExecutor();
    final firstStarted = Completer<void>();
    final releaseFailure = Completer<void>();
    var latestStarted = false;

    final failed = executor.run((_) async {
      firstStarted.complete();
      await releaseFailure.future;
      throw StateError('source failed');
    });
    await firstStarted.future;
    final failureExpectation = expectLater(failed, throwsStateError);
    final latest = executor.run((_) async {
      latestStarted = true;
    });
    releaseFailure.complete();

    await Future.wait([failureExpectation, latest]);

    expect(latestStarted, isTrue);
  });
}
