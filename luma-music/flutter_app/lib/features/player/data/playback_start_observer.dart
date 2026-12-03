import 'dart:async';

/// Holds at most one listener for the first positive position of a track.
final class PlaybackStartObserver {
  StreamSubscription<Duration>? _subscription;
  Timer? _timeoutTimer;
  int _generation = 0;

  void watch({
    required Stream<Duration> positions,
    required Duration timeout,
    required void Function(Duration position) onStarted,
    required void Function() onTimeout,
    required void Function(Object error, StackTrace stackTrace) onError,
  }) {
    _timeoutTimer?.cancel();
    _timeoutTimer = null;
    final previous = _subscription;
    _subscription = null;
    final generation = ++_generation;
    if (previous != null) unawaited(previous.cancel());

    late final StreamSubscription<Duration> subscription;
    subscription = positions.listen(
      (position) {
        if (generation != _generation || position <= Duration.zero) return;
        _finish(generation);
        onStarted(position);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (generation != _generation) return;
        _finish(generation);
        onError(error, stackTrace);
      },
    );
    _subscription = subscription;
    _timeoutTimer = Timer(timeout, () {
      if (generation != _generation) return;
      _finish(generation);
      onTimeout();
    });
  }

  void _finish(int generation) {
    if (generation != _generation) return;
    _generation++;
    _timeoutTimer?.cancel();
    _timeoutTimer = null;
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) unawaited(subscription.cancel());
  }

  Future<void> cancel() async {
    _generation++;
    _timeoutTimer?.cancel();
    _timeoutTimer = null;
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
  }
}
