import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_service_platform_interface/audio_service_platform_interface.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;

import '../../../core/models/track.dart';
import 'audio_playback_service.dart';

/// Bridges Android's lock-screen/notification controls to Luma's own player
/// and queue. Queue decisions remain in the home feature so shuffle, DJ Mix,
/// autoplay, and dynamic recommendations keep the same behavior as in-app
/// controls.
class LumaAudioHandler extends BaseAudioHandler with SeekHandler {
  AudioPlaybackService? _playback;
  Track? _currentTrack;
  String? _currentArtworkPath;
  VoidCallback? _skipPrevious;
  VoidCallback? _skipNext;
  StreamSubscription<void>? _stateSubscription;
  StreamSubscription<Duration>? _positionSubscription;
  Timer? _positionPublishTimer;
  final Stopwatch _positionClock = Stopwatch()..start();
  Duration? _lastPositionPublish;
  static const _positionPublishInterval = Duration(seconds: 1);
  static const _stopPlaybackTimeout = Duration(seconds: 3);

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
    _currentTrack = track;
    _currentArtworkPath = artworkPath?.trim().isNotEmpty == true
        ? artworkPath!.trim()
        : null;
    _publishMediaItem();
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
    _positionPublishTimer?.cancel();
    _positionPublishTimer = null;
    _lastPositionPublish = null;
    _currentTrack = null;
    _currentArtworkPath = null;
    mediaItem.add(null);
    playbackState.add(
      PlaybackState(
        controls: const [],
        systemActions: const {},
        processingState: AudioProcessingState.idle,
        playing: false,
        updatePosition: Duration.zero,
        bufferedPosition: Duration.zero,
        speed: 1,
      ),
    );
    try {
      await _playback?.stop().timeout(_stopPlaybackTimeout);
    } catch (_) {}
    await super.stop();
  }

  @override
  Future<void> onTaskRemoved() async {
    // Removing Luma from Recents should not leave an audio service running.
    await stop();
    try {
      // Request the native stop directly as well as publishing idle. This is
      // idempotent and avoids relying only on the package's idle-state watcher.
      await AudioServicePlatform.instance
          .stopService(const StopServiceRequest())
          .timeout(_stopPlaybackTimeout);
    } catch (_) {}
    await super.onTaskRemoved();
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
    if (_playback?.isPlaying != true) {
      _positionPublishTimer?.cancel();
      _positionPublishTimer = null;
      return;
    }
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
    _publishMediaItem();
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

  void _publishMediaItem() {
    final track = _currentTrack;
    if (track == null) return;

    final rawArtwork = _currentArtworkPath ?? track.cover.trim();
    final parsedArtwork = Uri.tryParse(rawArtwork);
    final artwork = parsedArtwork?.hasScheme == true
        ? parsedArtwork
        : rawArtwork.startsWith('/')
        ? Uri.file(rawArtwork)
        : null;
    final playback = _playback;
    final duration = track.durationSeconds > 0
        ? Duration(seconds: track.durationSeconds)
        : playback?.activeTrackId == track.id
        ? playback?.activeDuration
        : null;
    final previous = mediaItem.valueOrNull;
    if (previous != null &&
        previous.id == track.id &&
        previous.title == track.title &&
        previous.artist == track.artist &&
        previous.album == (track.album.isEmpty ? null : track.album) &&
        previous.duration == duration &&
        previous.artUri == artwork) {
      return;
    }
    mediaItem.add(
      MediaItem(
        id: track.id,
        title: track.title,
        artist: track.artist,
        album: track.album.isEmpty ? null : track.album,
        duration: duration,
        artUri: artwork,
      ),
    );
  }
}

typedef VoidCallback = void Function();
