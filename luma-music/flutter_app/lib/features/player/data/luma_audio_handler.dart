import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;

import '../../../core/models/track.dart';
import 'audio_playback_service.dart';

/// Bridges Android's lock-screen/notification controls to Luma's own player
/// and queue. Queue decisions remain in the home feature so shuffle, DJ Mix,
/// autoplay, and dynamic recommendations keep the same behavior as in-app
/// controls.
class LumaAudioHandler extends BaseAudioHandler with SeekHandler {
  AudioPlaybackService? _playback;
  VoidCallback? _skipPrevious;
  VoidCallback? _skipNext;
  StreamSubscription<void>? _stateSubscription;
  StreamSubscription<Duration>? _positionSubscription;
  Timer? _positionPublishTimer;
  final Stopwatch _positionClock = Stopwatch()..start();
  Duration? _lastPositionPublish;
  static const _positionPublishInterval = Duration(seconds: 1);

  void bind({
    required AudioPlaybackService playback,
    required VoidCallback onPrevious,
    required VoidCallback onNext,
  }) {
    _stateSubscription?.cancel();
    _positionSubscription?.cancel();
    _positionPublishTimer?.cancel();
    _positionPublishTimer = null;
    _playback = playback;
    _skipPrevious = onPrevious;
    _skipNext = onNext;
    _stateSubscription = playback.stateChanges.listen((_) => _publishState());
    _positionSubscription = playback.positionStream.listen(
      (_) => _schedulePositionPublish(),
    );
    _publishState();
  }

  void updateTrack(Track track, {String? artworkPath}) {
    final rawArtwork = artworkPath?.trim().isNotEmpty == true
        ? artworkPath!.trim()
        : track.cover.trim();
    final parsedArtwork = Uri.tryParse(rawArtwork);
    final artwork = parsedArtwork?.hasScheme == true
        ? parsedArtwork
        : rawArtwork.startsWith('/')
        ? Uri.file(rawArtwork)
        : null;
    mediaItem.add(
      MediaItem(
        id: track.id,
        title: track.title,
        artist: track.artist,
        album: track.album.isEmpty ? null : track.album,
        duration: track.durationSeconds > 0
            ? Duration(seconds: track.durationSeconds)
            : null,
        artUri: artwork,
      ),
    );
    _publishState();
  }

  @override
  Future<void> play() async {
    await _playback?.play();
    _publishState();
  }

  @override
  Future<void> pause() async {
    await _playback?.pause();
    _publishState();
  }

  @override
  Future<void> stop() async {
    // The system's stop intent should stop audio, not terminate Luma.
    await pause();
  }

  @override
  Future<void> seek(Duration position) async {
    await _playback?.seek(position);
    _publishState();
  }

  @override
  Future<void> skipToPrevious() async {
    _skipPrevious?.call();
  }

  @override
  Future<void> skipToNext() async {
    _skipNext?.call();
  }

  void _schedulePositionPublish() {
    final last = _lastPositionPublish;
    if (last == null) {
      _publishState();
      return;
    }
    final elapsed = _positionClock.elapsed - last;
    if (elapsed >= _positionPublishInterval) {
      _publishState();
      return;
    }
    if (_positionPublishTimer != null) return;
    _positionPublishTimer = Timer(_positionPublishInterval - elapsed, () {
      _positionPublishTimer = null;
      _publishState();
    });
  }

  void _publishState() {
    final playback = _playback;
    if (playback == null) return;
    _positionPublishTimer?.cancel();
    _positionPublishTimer = null;
    _lastPositionPublish = _positionClock.elapsed;

    final processingState = switch (playback.activeProcessingState) {
      ProcessingState.idle => AudioProcessingState.idle,
      ProcessingState.loading => AudioProcessingState.loading,
      ProcessingState.buffering => AudioProcessingState.buffering,
      ProcessingState.ready => AudioProcessingState.ready,
      ProcessingState.completed => AudioProcessingState.completed,
    };
    final controls = <MediaControl>[
      MediaControl.skipToPrevious,
      playback.isPlaying ? MediaControl.pause : MediaControl.play,
      MediaControl.skipToNext,
    ];

    playbackState.add(
      PlaybackState(
        controls: controls,
        androidCompactActionIndices: const [0, 1, 2],
        systemActions: const {MediaAction.seek},
        processingState: processingState,
        playing: playback.isPlaying,
        updatePosition: playback.activePosition,
        bufferedPosition: playback.activeBufferedPosition,
        speed: playback.activeSpeed,
      ),
    );
  }
}

typedef VoidCallback = void Function();
