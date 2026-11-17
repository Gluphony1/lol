import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math';

import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';

import '../../../core/models/track.dart';

/// Owns the Android audio focus, player session, and optional DJ handoff.
/// Queue policy and listener state remain in the home feature.
class AudioPlaybackService {
  AudioPlaybackService()
    : _primaryPlayer = AudioPlayer(
        userAgent: 'LumaMusic/0.5 Android',
        useProxyForRequestHeaders: false,
      ),
      _standbyPlayer = AudioPlayer(
        userAgent: 'LumaMusic/0.5 DJ',
        useProxyForRequestHeaders: false,
      );

  static const djCrossfadeDuration = Duration(seconds: 6);
  static const quickCrossfadeDuration = Duration(milliseconds: 900);
  static const djPrepareLeadTime = Duration(seconds: 45);
  static const _fadeStep = Duration(milliseconds: 100);

  AudioPlayer _primaryPlayer;
  AudioPlayer _standbyPlayer;
  AudioPlayer get player => _primaryPlayer;
  AudioPlayer get _incomingPlayer => _standbyPlayer;
  final StreamController<void> _stateChanges = StreamController.broadcast();
  final StreamController<Duration> _positionChanges =
      StreamController.broadcast();
  final StreamController<PlayerException> _errorChanges =
      StreamController.broadcast();
  AudioSession? _session;
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<PlayerState>? _primaryStateSubscription;
  StreamSubscription<PlayerState>? _incomingStateSubscription;
  StreamSubscription<PlayerException>? _primaryErrorSubscription;
  StreamSubscription<PlayerException>? _incomingErrorSubscription;
  Track? _preparedTrack;
  String? _preparedBaseUrl;
  int _standbyGeneration = 0;
  bool _transitioning = false;
  bool _pausedDuringTransition = false;
  double _mixProgress = 0;
  double _volume = .58;

  void _promoteStandby() {
    final outgoing = _primaryPlayer;
    _primaryPlayer = _standbyPlayer;
    _standbyPlayer = outgoing;
  }

  Stream<void> get stateChanges => _stateChanges.stream;
  Stream<Duration> get positionStream => _positionChanges.stream;
  Stream<PlayerException> get errorChanges => _errorChanges.stream;
  bool get isTransitioning => _transitioning;
  bool get hasPreparedTrack => _preparedTrack != null;
  String? get preparedTrackId => _preparedTrack?.id;
  bool isPreparedFor(Track track, {required String baseUrl}) =>
      _samePreparedSource(track, baseUrl) &&
      _incomingPlayer.processingState == ProcessingState.ready;
  bool get isPlaying =>
      _transitioning ? _incomingPlayer.playing : player.playing;
  Duration? get activeDuration =>
      _transitioning ? _incomingPlayer.duration : player.duration;
  Duration get activePosition =>
      _transitioning ? _incomingPlayer.position : player.position;
  Duration get activeBufferedPosition => _transitioning
      ? _incomingPlayer.bufferedPosition
      : player.bufferedPosition;
  ProcessingState get activeProcessingState =>
      _transitioning ? _incomingPlayer.processingState : player.processingState;
  double get activeSpeed =>
      _transitioning ? _incomingPlayer.speed : player.speed;

  Future<void> configure({required double volume}) async {
    final session = await AudioSession.instance;
    _session = session;
    await session.configure(const AudioSessionConfiguration.music());
    _volume = volume.clamp(0.0, 1.0).toDouble();
    await player.setVolume(_volume);
    await _incomingPlayer.setVolume(0);
    _positionSubscription = player.positionStream.listen(_emitPosition);
    _primaryStateSubscription = player.playerStateStream.listen(
      (_) => _notify(),
    );
    _incomingStateSubscription = _incomingPlayer.playerStateStream.listen(
      (_) => _notify(),
    );
    _primaryErrorSubscription = player.errorStream.listen(_emitError);
    _incomingErrorSubscription = _incomingPlayer.errorStream.listen(_emitError);
  }

  Future<bool> activate() async {
    final session = _session ??= await AudioSession.instance;
    return session.setActive(true);
  }

  Future<void> setVolume(double value) async {
    _volume = value.clamp(0.0, 1.0).toDouble();
    if (_transitioning) {
      final outgoing = _volume * cos(_mixProgress * pi / 2);
      final incoming = _volume * sin(_mixProgress * pi / 2);
      await Future.wait([
        player.setVolume(outgoing),
        _incomingPlayer.setVolume(incoming),
      ]);
    } else {
      await player.setVolume(_volume);
    }
    _notify();
  }

  Future<void> seek(Duration position) async {
    await (_transitioning ? _incomingPlayer : player).seek(position);
  }

  Future<void> pause() async {
    if (_transitioning) {
      _pausedDuringTransition = true;
      await Future.wait([player.pause(), _incomingPlayer.pause()]);
    } else {
      await player.pause();
    }
    _notify();
  }

  Future<void> play() async {
    if (!await activate()) return;
    if (_transitioning) {
      _pausedDuringTransition = false;
      await Future.wait([player.play(), _incomingPlayer.play()]);
    } else {
      await player.play();
    }
    _notify();
  }

  Future<void> prepareTransition({
    required Track track,
    required String baseUrl,
  }) async {
    if (_transitioning) return;
    if (_samePreparedSource(track, baseUrl) &&
        _incomingPlayer.processingState == ProcessingState.ready) {
      return;
    }
    final generation = ++_standbyGeneration;
    final timer = Stopwatch()..start();
    try {
      await _incomingPlayer.stop();
      if (generation != _standbyGeneration) return;
      await _incomingPlayer.setVolume(0);
      await _incomingPlayer.setAudioSource(
        _sourceFor(track, baseUrl),
        preload: true,
      );
      if (generation != _standbyGeneration) {
        await _incomingPlayer.stop();
        return;
      }
      _preparedTrack = track;
      _preparedBaseUrl = baseUrl;
      developer.log(
        'stage=standby_buffer_ready source=${track.source} track=${track.id} '
        'ms=${timer.elapsedMilliseconds}',
        name: 'luma.audio.performance',
      );
      _notify();
    } catch (error) {
      developer.log(
        'stage=standby_buffer_ready source=${track.source} track=${track.id} '
        'outcome=error ms=${timer.elapsedMilliseconds}',
        name: 'luma.audio.performance',
        error: error,
      );
      rethrow;
    }
  }

  Future<void> discardPreparedTransition() async {
    if (_transitioning) return;
    _standbyGeneration++;
    _preparedTrack = null;
    _preparedBaseUrl = null;
    await _incomingPlayer.setVolume(0);
    await _incomingPlayer.stop();
    _notify();
  }

  Future<bool> crossfadeTo({
    required Track track,
    required String baseUrl,
    required Duration crossfadeDuration,
    required Future<void> Function() onTransitionStarted,
  }) async {
    if (_transitioning || !isPreparedFor(track, baseUrl: baseUrl)) {
      return false;
    }
    final timer = Stopwatch()..start();
    if (!await activate()) return false;

    _transitioning = true;
    _pausedDuringTransition = false;
    _mixProgress = 0;
    _bindPositionStream(_incomingPlayer.positionStream);
    try {
      await _incomingPlayer.setVolume(0);
      unawaited(_incomingPlayer.play().catchError((_) {}));
      await onTransitionStarted();
      _notify();

      var mixedFor = Duration.zero;
      while (mixedFor < crossfadeDuration) {
        if (!_transitioning) return false;
        if (_pausedDuringTransition) {
          await Future<void>.delayed(_fadeStep);
          continue;
        }
        final stepClock = Stopwatch()..start();
        _mixProgress =
            (mixedFor.inMicroseconds / crossfadeDuration.inMicroseconds).clamp(
              0.0,
              1.0,
            );
        final outgoing = _volume * cos(_mixProgress * pi / 2);
        final incoming = _volume * sin(_mixProgress * pi / 2);
        await Future.wait([
          player.setVolume(outgoing),
          _incomingPlayer.setVolume(incoming),
        ]);
        await Future<void>.delayed(_fadeStep);
        mixedFor += stepClock.elapsed;
      }

      _mixProgress = 1;
      final outgoing = player;
      final incoming = _incomingPlayer;
      await outgoing.setVolume(0);
      await incoming.setVolume(_volume);
      await outgoing.stop();
      _promoteStandby();
      _standbyGeneration++;
      _preparedTrack = null;
      _preparedBaseUrl = null;
      _transitioning = false;
      _pausedDuringTransition = false;
      _mixProgress = 0;
      _bindPositionStream(player.positionStream);
      developer.log(
        'stage=dj_mix_handoff source=${track.source} track=${track.id} '
        'position_ms=${player.position.inMilliseconds} '
        'ms=${timer.elapsedMilliseconds}',
        name: 'luma.audio.performance',
      );
      _notify();
      return true;
    } catch (_) {
      await _recoverPrimaryAfterFailedTransition();
      return false;
    }
  }

  Future<void> playTrack({
    required Track track,
    required String baseUrl,
    required double volume,
  }) async {
    final timer = Stopwatch()..start();
    _volume = volume.clamp(0.0, 1.0).toDouble();
    if (await _playPreparedTrack(track, baseUrl)) {
      _observePlaybackStart(player, track, timer);
      return;
    }
    await _cancelIncomingPlayer();
    if (!await activate()) {
      throw StateError('Android did not grant audio focus.');
    }

    final bufferTimer = Stopwatch()..start();
    await player.setAudioSource(_sourceFor(track, baseUrl));
    await setVolume(volume);
    developer.log(
      'stage=primary_buffer_ready source=${track.source} track=${track.id} '
      'ms=${bufferTimer.elapsedMilliseconds} '
      'request_ms=${timer.elapsedMilliseconds}',
      name: 'luma.audio.performance',
    );
    unawaited(player.play());
    _observePlaybackStart(player, track, timer);
  }

  Future<bool> _playPreparedTrack(Track track, String baseUrl) async {
    if (!isPreparedFor(track, baseUrl: baseUrl)) {
      return false;
    }
    if (!await activate()) {
      throw StateError('Android did not grant audio focus.');
    }

    final timer = Stopwatch()..start();
    final outgoing = player;
    final incoming = _incomingPlayer;
    try {
      await incoming.setVolume(0);
      unawaited(incoming.play().catchError((_) {}));
      await incoming.playerStateStream
          .firstWhere((state) => state.playing)
          .timeout(const Duration(seconds: 2));
      await outgoing.setVolume(0);
      _promoteStandby();
      await player.setVolume(_volume);
      await outgoing.stop();
      _preparedTrack = null;
      _preparedBaseUrl = null;
      _standbyGeneration++;
      _bindPositionStream(player.positionStream);
      developer.log(
        'stage=prepared_handoff source=${track.source} track=${track.id} '
        'ms=${timer.elapsedMilliseconds}',
        name: 'luma.audio.performance',
      );
      _notify();
      return true;
    } catch (error) {
      await incoming.setVolume(0);
      await incoming.stop();
      await outgoing.setVolume(_volume);
      _preparedTrack = null;
      _preparedBaseUrl = null;
      developer.log(
        'stage=prepared_handoff source=${track.source} track=${track.id} '
        'outcome=fallback ms=${timer.elapsedMilliseconds}',
        name: 'luma.audio.performance',
        error: error,
      );
      return false;
    }
  }

  void _observePlaybackStart(
    AudioPlayer source,
    Track track,
    Stopwatch requestTimer,
  ) {
    unawaited(
      source.positionStream
          .firstWhere((position) => position > Duration.zero)
          .timeout(const Duration(seconds: 30))
          .then((_) {
            developer.log(
              'stage=playback_position_advanced source=${track.source} '
              'track=${track.id} total_ms=${requestTimer.elapsedMilliseconds}',
              name: 'luma.audio.performance',
            );
          })
          .catchError((Object error) {
            developer.log(
              'stage=playback_position_advanced source=${track.source} '
              'track=${track.id} outcome=timeout '
              'total_ms=${requestTimer.elapsedMilliseconds}',
              name: 'luma.audio.performance',
              error: error,
            );
          }),
    );
  }

  Future<void> _recoverPrimaryAfterFailedTransition() async {
    _transitioning = false;
    _pausedDuringTransition = false;
    _mixProgress = 0;
    try {
      await _incomingPlayer.setVolume(0);
      await _incomingPlayer.stop();
      await player.setVolume(_volume);
    } catch (_) {}
    _preparedTrack = null;
    _preparedBaseUrl = null;
    _bindPositionStream(player.positionStream);
    _notify();
  }

  Future<void> _cancelIncomingPlayer() async {
    _standbyGeneration++;
    _transitioning = false;
    _pausedDuringTransition = false;
    _mixProgress = 0;
    try {
      await _incomingPlayer.setVolume(0);
      await _incomingPlayer.stop();
      await player.setVolume(_volume);
    } catch (_) {}
    _preparedTrack = null;
    _preparedBaseUrl = null;
    _bindPositionStream(player.positionStream);
    _notify();
  }

  void _bindPositionStream(Stream<Duration> stream) {
    unawaited(_positionSubscription?.cancel());
    _positionSubscription = stream.listen(_emitPosition);
  }

  void _emitPosition(Duration position) {
    if (!_positionChanges.isClosed) _positionChanges.add(position);
  }

  void _emitError(PlayerException error) {
    if (!_errorChanges.isClosed) _errorChanges.add(error);
  }

  void _notify() {
    if (!_stateChanges.isClosed) _stateChanges.add(null);
  }

  AudioSource _sourceFor(Track track, String baseUrl) {
    if (track.isLocal) {
      final uri = Uri.tryParse(track.uri);
      if (uri != null && uri.scheme == 'content') {
        return AudioSource.uri(uri);
      }
      if (uri != null && uri.scheme == 'file') {
        return AudioSource.file(uri.toFilePath());
      }
      if (track.uri.isNotEmpty) return AudioSource.file(track.uri);
      throw const FormatException('Local audio has no readable URI.');
    }

    // The audio service needs the catalog metadata to recover an unavailable
    // video ID with the exact album recording. Without it /stream can only
    // retry that same stale ID and playback fails even when the album audio is
    // available.
    final streamUri = Uri.parse('$baseUrl/stream').replace(
      queryParameters: {
        'id': track.id,
        'title': track.title,
        'artist': track.artist,
        if (track.albumId.isNotEmpty) 'albumId': track.albumId,
        if (track.durationSeconds > 0) 'duration': '${track.durationSeconds}',
      },
    );
    return AudioSource.uri(streamUri);
  }

  bool _samePreparedSource(Track track, String baseUrl) =>
      _preparedTrack?.id == track.id &&
      _preparedTrack?.source == track.source &&
      _preparedTrack?.uri == track.uri &&
      _preparedBaseUrl == baseUrl;

  Future<void> dispose() async {
    await _positionSubscription?.cancel();
    await _primaryStateSubscription?.cancel();
    await _incomingStateSubscription?.cancel();
    await _primaryErrorSubscription?.cancel();
    await _incomingErrorSubscription?.cancel();
    await Future.wait([_primaryPlayer.dispose(), _standbyPlayer.dispose()]);
    await _stateChanges.close();
    await _positionChanges.close();
    await _errorChanges.close();
  }
}
