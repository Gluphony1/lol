/// Detects a player that reports playing but does not advance its position.
///
/// The caller supplies a fixed sampling interval so this policy can be tested
/// without timers or a platform audio player.
final class PlaybackProgressWatchdog {
  PlaybackProgressWatchdog({this.timeout = const Duration(seconds: 12)});

  final Duration timeout;
  Duration? _lastPosition;
  Duration _stalledFor = Duration.zero;

  bool sample({
    required Duration position,
    required bool isPlaybackRequested,
    required Duration sampleInterval,
  }) {
    if (!isPlaybackRequested || sampleInterval <= Duration.zero) {
      reset(position: position);
      return false;
    }

    final previousPosition = _lastPosition;
    _lastPosition = position;
    if (previousPosition == null || previousPosition != position) {
      _stalledFor = Duration.zero;
      return false;
    }

    _stalledFor += sampleInterval;
    return _stalledFor >= timeout;
  }

  void reset({Duration? position}) {
    _lastPosition = position;
    _stalledFor = Duration.zero;
  }
}
