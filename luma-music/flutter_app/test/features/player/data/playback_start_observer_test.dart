import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/features/player/data/playback_start_observer.dart';

void main() {
  test('stops observing after the first positive position', () async {
    final positions = StreamController<Duration>.broadcast(sync: true);
    final observer = PlaybackStartObserver();
    var starts = 0;
    var timeouts = 0;
    observer.watch(
      positions: positions.stream,
      timeout: const Duration(seconds: 1),
      onStarted: (_) => starts++,
      onTimeout: () => timeouts++,
      onError: (_, _) => fail('position stream should not fail'),
    );

    positions
      ..add(Duration.zero)
      ..add(const Duration(milliseconds: 1))
      ..add(const Duration(milliseconds: 2));
    await Future<void>.delayed(Duration.zero);

    expect(starts, 1);
    expect(timeouts, 0);
    expect(positions.hasListener, isFalse);
    await observer.cancel();
    await positions.close();
  });

  test('cancels the stream subscription when the observer times out', () async {
    final positions = StreamController<Duration>.broadcast(sync: true);
    final observer = PlaybackStartObserver();
    final timedOut = Completer<void>();
    observer.watch(
      positions: positions.stream,
      timeout: const Duration(milliseconds: 10),
      onStarted: (_) => fail('no playback position should arrive'),
      onTimeout: timedOut.complete,
      onError: (_, _) => fail('position stream should not fail'),
    );

    await timedOut.future;
    await Future<void>.delayed(Duration.zero);

    expect(positions.hasListener, isFalse);
    await observer.cancel();
    await positions.close();
  });

  test('cancels the stream subscription when position stream errors', () async {
    final positions = StreamController<Duration>.broadcast(sync: true);
    final observer = PlaybackStartObserver();
    final errored = Completer<Object>();
    observer.watch(
      positions: positions.stream,
      timeout: const Duration(seconds: 1),
      onStarted: (_) => fail('no playback position should arrive'),
      onTimeout: () => fail('stream should error before timeout'),
      onError: (error, _) => errored.complete(error),
    );

    positions.addError(StateError('position stream failed'));
    expect(await errored.future, isA<StateError>());
    await Future<void>.delayed(Duration.zero);

    expect(positions.hasListener, isFalse);
    await observer.cancel();
    await positions.close();
  });

  test('replacing the watched player cancels its old subscription', () async {
    final firstPositions = StreamController<Duration>.broadcast(sync: true);
    final nextPositions = StreamController<Duration>.broadcast(sync: true);
    final observer = PlaybackStartObserver();
    var starts = 0;
    void watch(Stream<Duration> positions) => observer.watch(
      positions: positions,
      timeout: const Duration(seconds: 1),
      onStarted: (_) => starts++,
      onTimeout: () => fail('playback should start before timeout'),
      onError: (_, _) => fail('position stream should not fail'),
    );

    watch(firstPositions.stream);
    watch(nextPositions.stream);
    await Future<void>.delayed(Duration.zero);

    expect(firstPositions.hasListener, isFalse);
    firstPositions.add(const Duration(milliseconds: 1));
    nextPositions.add(const Duration(milliseconds: 1));
    await Future<void>.delayed(Duration.zero);

    expect(starts, 1);
    expect(nextPositions.hasListener, isFalse);
    await observer.cancel();
    await firstPositions.close();
    await nextPositions.close();
  });
}
