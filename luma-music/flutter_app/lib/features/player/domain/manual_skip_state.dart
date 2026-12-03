import '../../../core/models/track.dart';

typedef ManualSkipRequest = ({Track track, int index});

/// Tracks the newest debounced queue skip while an audio source changes.
/// The active request remains available during playback so rapid follow-up
/// skips use the intended queue position instead of a stale player cursor.
final class ManualSkipState {
  ManualSkipRequest? _pending;
  ManualSkipRequest? _active;

  bool get hasPending => _pending != null;
  ManualSkipRequest? get active => _active;

  void schedule(Track track, int index) {
    final request = (track: track, index: index);
    _pending = request;
    _active = request;
  }

  ManualSkipRequest? takePending(
    List<Track> queue,
    String Function(Track track) trackKey,
  ) {
    final request = _pending;
    _pending = null;
    if (request == null) return null;

    // A delayed skip must apply to the current queue, not restore a stale
    // copy captured when the button was tapped.
    final index = queue.indexWhere(
      (track) => trackKey(track) == trackKey(request.track),
    );
    if (index < 0) {
      finish();
      return null;
    }

    final resolved = (track: queue[index], index: index);
    _active = resolved;
    return resolved;
  }

  void finish() => _active = null;

  void clear() {
    _pending = null;
    _active = null;
  }
}
