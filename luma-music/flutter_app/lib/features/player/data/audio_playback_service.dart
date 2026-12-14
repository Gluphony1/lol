import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io' show Platform;
import 'dart:math';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:just_audio/just_audio.dart';
import 'package:luma_music_mobile/features/player/data/playback_start_observer.dart';

import '../../../core/models/track.dart';
import '../../../core/theme/luma_visual_theme.dart';
import '../domain/latest_serial_executor.dart';
import '../domain/playback_recovery_policy.dart';
import '../domain/playback_progress_watchdog.dart';
import '../domain/playback_source_load_guard.dart';

/// Owns the Android audio focus, player session, and optional DJ handoff.
/// Queue policy and listener state remain in the home feature.
class AudioPlaybackService {
  AudioPlaybackService() : this._(AndroidEqualizer(), AndroidEqualizer());

  AudioPlaybackService._(
    AndroidEqualizer primaryEqualizer,
    AndroidEqualizer standbyEqualizer,
  ) : _primaryEqualizer = primaryEqualizer,
      _standbyEqualizer = standbyEqualizer,
      _primaryPlayer = AudioPlayer(
        userAgent: 'LumaMusic/0.5 Android',
        useProxyForRequestHeaders: false,
        audioLoadConfiguration: _fastLoadConfig,
        audioPipeline: AudioPipeline(androidAudioEffects: [primaryEqualizer]),
      ),
      _standbyPlayer = AudioPlayer(
        userAgent: 'LumaMusic/0.5 DJ',
        useProxyForRequestHeaders: false,
        audioLoadConfiguration: _fastLoadConfig,
        audioPipeline: AudioPipeline(androidAudioEffects: [standbyEqualizer]),
      );

  static const _fastLoadConfig = AudioLoadConfiguration(
    androidLoadControl: AndroidLoadControl(
      minBufferDuration: Duration(seconds: 15),
      maxBufferDuration: Duration(seconds: 50),
      bufferForPlaybackDuration: Duration(milliseconds: 350),
      bufferForPlaybackAfterRebufferDuration: Duration(milliseconds: 1000),
      backBufferDuration: Duration(seconds: 15),
    ),
  );

  static const djCrossfadeDuration = Duration(seconds: 6);
  static const quickCrossfadeDuration = Duration(milliseconds: 900);
  static const djPrepareLeadTime = Duration(seconds: 45);
  static const _fadeStep = Duration(milliseconds: 100);
  static const _progressSampleInterval = Duration(seconds: 3);

  AudioPlayer _primaryPlayer;
  AudioPlayer _standbyPlayer;
  AndroidEqualizer _primaryEqualizer;
  AndroidEqualizer _standbyEqualizer;
  LumaEqPreset _equalizerPreset = LumaEqPreset.balanced;
  int _equalizerGeneration = 0;
  AudioPlayer get player => _primaryPlayer;
  AudioPlayer get _incomingPlayer => _standbyPlayer;
  final StreamController<void> _stateChanges = StreamController.broadcast();
  final StreamController<Duration> _positionChanges =
      StreamController.broadcast();
  late final StreamController<Duration> _lyricsPositionChanges =
      StreamController<Duration>.broadcast(
        onListen: _startLyricsPositionStream,
        onCancel: _stopLyricsPositionStream,
      );
  final StreamController<PlayerException> _errorChanges =
      StreamController.broadcast();
  final StreamController<String> _recoveryMessages =
      StreamController.broadcast();
  final LatestSerialExecutor _playRequests = LatestSerialExecutor();
  final PlaybackStartObserver _playbackStartObserver = PlaybackStartObserver();
  final PlaybackProgressWatchdog _progressWatchdog = PlaybackProgressWatchdog();
  AudioSession? _session;
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<Duration>? _lyricsPositionSubscription;
  AudioPlayer? _positionPlayer;
  StreamSubscription<PlayerState>? _primaryStateSubscription;
  StreamSubscription<PlayerState>? _incomingStateSubscription;
  StreamSubscription<Duration?>? _primaryDurationSubscription;
  StreamSubscription<Duration?>? _incomingDurationSubscription;
  StreamSubscription<PlayerException>? _primaryErrorSubscription;
  StreamSubscription<PlayerException>? _incomingErrorSubscription;
  Timer? _progressWatchdogTimer;
  Track? _preparedTrack;
  Track? _activeTrack;
  Track? _activeOfflineFallback;
  String? _preparedBaseUrl;
  String _activeBaseUrl = '';
  bool _activeSourceIsFallback = false;
  bool _networkAvailable = false;
  bool _playbackRequested = false;
  bool _recoveringStalledPlayback = false;
  bool _loadingPrimarySource = false;
  bool Function()? _activeRequestIsCurrent;
  int _playbackIntentGeneration = 0;
  int _standbyGeneration = 0;
  bool _transitioning = false;
  bool _pausedDuringTransition = false;
  double _mixProgress = 0;
  double _volume = .58;
  String? _activeTrackId;

  void _promoteStandby() {
    final outgoing = _primaryPlayer;
    _primaryPlayer = _standbyPlayer;
    _standbyPlayer = outgoing;
    final outgoingEqualizer = _primaryEqualizer;
    _primaryEqualizer = _standbyEqualizer;
    _standbyEqualizer = outgoingEqualizer;
  }

  Stream<void> get stateChanges => _stateChanges.stream;
  Stream<Duration> get positionStream => _positionChanges.stream;
  Stream<Duration> get lyricsPositionStream => _lyricsPositionChanges.stream;
  Stream<PlayerException> get errorChanges => _errorChanges.stream;
  Stream<String> get recoveryMessages => _recoveryMessages.stream;
  bool get isTransitioning => _transitioning;
  bool get hasPreparedTrack => _preparedTrack != null;
  String? get preparedTrackId => _preparedTrack?.id;
  String? get activeTrackId => _activeTrackId;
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

  void updateNetworkAvailability(
    bool available, {
    bool connectionChanged = false,
  }) {
    final wasAvailable = _networkAvailable;
    _networkAvailable = available;
    if (!PlaybackRecoveryPolicy.shouldResumeAfterNetworkRestore(
      wasNetworkAvailable: wasAvailable,
      isNetworkAvailable: available,
      connectionChanged: connectionChanged,
      playbackRequested: _playbackRequested,
      hasActiveTrack: _activeTrackId != null,
      playerPlaying: player.playing,
      playerBuffering: player.processingState == ProcessingState.buffering,
      trackCompleted: player.processingState == ProcessingState.completed,
      recoveryInProgress: _recoveringStalledPlayback,
      isLocalTrack: _activeTrack?.isLocal ?? false,
    )) {
      return;
    }
    unawaited(_resumeAfterNetworkRestore());
  }

  Future<void> _resumeAfterNetworkRestore() async {
    final source = player;
    final trackId = _activeTrackId;
    final track = _activeTrack;
    final generation = _playbackIntentGeneration;
    if (trackId == null || track == null) return;
    if (track.isLocal) {
      await _reloadLocalTrackAfterNetworkRestore(
        source: source,
        track: track,
        trackId: trackId,
        generation: generation,
        isCurrent: _activeRequestIsCurrent,
      );
      return;
    }
    // AudioPlayer.play() completes when the track is paused, stopped, or
    // reaches its end. Waiting on that future with a short timeout makes an
    // ordinary song look like a failed resume. Start it without awaiting its
    // playback lifetime; the progress watchdog verifies that audio advances.
    unawaited(
      source.play().catchError((Object error, StackTrace stackTrace) {
        developer.log(
          'stage=network_restore_resume track=$trackId outcome=error',
          name: 'luma.audio.playback',
          error: error,
          stackTrace: stackTrace,
        );
      }),
    );
    if (generation != _playbackIntentGeneration ||
        !_playbackRequested ||
        !identical(source, player) ||
        _activeTrackId != trackId) {
      return;
    }
    _progressWatchdog.reset(position: source.position);
    _startProgressWatchdogIfNeeded();
    _notify();
    developer.log(
      'stage=network_restore_resume track=$trackId outcome=attempted',
      name: 'luma.audio.playback',
    );
  }

  Future<void> _reloadLocalTrackAfterNetworkRestore({
    required AudioPlayer source,
    required Track track,
    required String trackId,
    required int generation,
    required bool Function()? isCurrent,
  }) async {
    if (_recoveringStalledPlayback || _transitioning || isCurrent == null) {
      return;
    }
    bool stillCurrent() =>
        generation == _playbackIntentGeneration &&
        isCurrent() &&
        identical(source, player) &&
        _activeTrackId == trackId;

    final resumePosition = source.position;
    _recoveringStalledPlayback = true;
    try {
      // Drop any decoder/network state left behind by Android's connectivity
      // transition before opening the exact downloaded file again.
      await source.stop().timeout(const Duration(seconds: 3));
      if (!stillCurrent() || !_playbackRequested) return;
      await PlaybackSourceLoadGuard.load(
        loadSource: () => source.setAudioSource(
          _sourceFor(track, _activeBaseUrl),
          initialPosition: resumePosition,
        ),
        cancelSource: () async {
          if (stillCurrent()) await source.stop();
        },
        timeout: const Duration(seconds: 10),
      );
      if (!stillCurrent() || !_playbackRequested) return;
      await source.setVolume(_volume);
      if (!stillCurrent() || !_playbackRequested) return;
      unawaited(
        source.play().catchError((Object error, StackTrace stackTrace) {
          developer.log(
            'stage=network_restore_local_resume track=$trackId outcome=error',
            name: 'luma.audio.playback',
            error: error,
            stackTrace: stackTrace,
          );
        }),
      );
      _progressWatchdog.reset(position: source.position);
      _startProgressWatchdogIfNeeded();
      _recoveryMessages.add(
        'Playback resumed from the downloaded copy of “${track.title}”.',
      );
      _notify();
      developer.log(
        'stage=network_restore_local_resume track=$trackId outcome=attempted '
        'position_ms=${resumePosition.inMilliseconds}',
        name: 'luma.audio.playback',
      );
    } catch (error, stackTrace) {
      developer.log(
        'stage=network_restore_local_resume track=$trackId outcome=failed',
        name: 'luma.audio.playback',
        error: error,
        stackTrace: stackTrace,
      );
      if (stillCurrent() && _playbackRequested) {
        _progressWatchdog.reset(position: source.position);
        _startProgressWatchdogIfNeeded();
      }
    } finally {
      _recoveringStalledPlayback = false;
    }
  }

  Future<void> configure({required double volume}) async {
    final session = await AudioSession.instance;
    _session = session;
    await session.configure(const AudioSessionConfiguration.music());
    _volume = volume.clamp(0.0, 1.0).toDouble();
    await player.setVolume(_volume);
    await _incomingPlayer.setVolume(0);
    _bindPositionStream(player);
    _primaryStateSubscription = player.playerStateStream.listen(
      (_) => _notify(),
    );
    _incomingStateSubscription = _incomingPlayer.playerStateStream.listen(
      (_) => _notify(),
    );
    _primaryDurationSubscription = player.durationStream.listen(
      (_) => _notify(),
    );
    _incomingDurationSubscription = _incomingPlayer.durationStream.listen(
      (_) => _notify(),
    );
    final primary = player;
    final standby = _incomingPlayer;
    _primaryErrorSubscription = primary.errorStream.listen(
      (error) => _handlePlayerError(primary, error),
    );
    _incomingErrorSubscription = standby.errorStream.listen(
      (error) => _handlePlayerError(standby, error),
    );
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

  Future<void> setSpeed(double speed) async {
    final clamped = speed.clamp(0.5, 2.0).toDouble();
    await Future.wait([
      _primaryPlayer.setSpeed(clamped),
      _standbyPlayer.setSpeed(clamped),
    ]);
    _notify();
  }

  /// Applies a Studio equalizer preset to both players so DJ/crossfade
  /// handoffs keep the same sound profile. The effect is Android-only; other
  /// platforms safely keep the selected preference without native EQ calls.
  Future<void> setEqualizerPreset(LumaEqPreset preset) async {
    _equalizerPreset = preset;
    if (kIsWeb || !Platform.isAndroid) return;

    final generation = ++_equalizerGeneration;
    final enabled = preset != LumaEqPreset.balanced;
    await Future.wait([
      _primaryEqualizer.setEnabled(enabled),
      _standbyEqualizer.setEnabled(enabled),
    ]);
    if (!enabled) return;

    unawaited(_applyEqualizerPreset(_primaryEqualizer, preset, generation));
    unawaited(_applyEqualizerPreset(_standbyEqualizer, preset, generation));
  }

  Future<void> _applyEqualizerPreset(
    AndroidEqualizer equalizer,
    LumaEqPreset preset,
    int generation,
  ) async {
    try {
      final parameters = await equalizer.parameters;
      if (generation != _equalizerGeneration || preset != _equalizerPreset) {
        return;
      }
      await Future.wait(
        parameters.bands.map((band) {
          final frequency = band.centerFrequency;
          final gain = switch (preset) {
            LumaEqPreset.balanced => 0.0,
            LumaEqPreset.bass =>
              frequency < 150
                  ? 4.0
                  : frequency < 500
                  ? 2.0
                  : frequency > 8000
                  ? 1.0
                  : 0.0,
            LumaEqPreset.vocal =>
              frequency < 180
                  ? -1.5
                  : frequency <= 4000
                  ? 2.5
                  : frequency <= 8000
                  ? 1.0
                  : 0.0,
            LumaEqPreset.club =>
              frequency < 250
                  ? 3.0
                  : frequency < 1000
                  ? 1.0
                  : frequency < 5000
                  ? -1.0
                  : 2.5,
          };
          return band.setGain(
            gain.clamp(parameters.minDecibels, parameters.maxDecibels),
          );
        }),
      );
    } catch (error, stackTrace) {
      developer.log(
        'stage=studio_equalizer preset=${preset.name} outcome=unavailable',
        name: 'luma.audio.effects',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> pause() async {
    _playbackRequested = false;
    if (_transitioning) {
      _pausedDuringTransition = true;
      await Future.wait([player.pause(), _incomingPlayer.pause()]);
    } else {
      await player.pause();
    }
    _notify();
  }

  /// Stops both decoders and releases audio focus without disposing the player
  /// objects. The selected track and queue remain in the UI so playback can be
  /// started again when Luma is opened.
  Future<void> stop() async {
    _playbackRequested = false;
    await _playbackStartObserver.cancel();
    _stopProgressWatchdog();
    _playbackIntentGeneration++;
    _standbyGeneration++;
    _transitioning = false;
    _pausedDuringTransition = false;
    _mixProgress = 0;
    _activeTrackId = null;
    _activeTrack = null;
    _activeOfflineFallback = null;
    _activeRequestIsCurrent = null;
    _activeSourceIsFallback = false;
    _preparedTrack = null;
    _preparedBaseUrl = null;
    try {
      await Future.wait([_primaryPlayer.stop(), _standbyPlayer.stop()]);
    } catch (_) {}
    try {
      await Future.wait([
        _primaryPlayer.setVolume(_volume),
        _standbyPlayer.setVolume(0),
      ]);
    } catch (_) {}
    try {
      await _session?.setActive(false);
    } catch (_) {}
    _notify();
  }

  Future<void> play() async {
    _playbackRequested = true;
    if (!await activate()) {
      _playbackRequested = false;
      return;
    }
    if (_transitioning) {
      _pausedDuringTransition = false;
      await Future.wait([player.play(), _incomingPlayer.play()]);
    } else {
      await player.play();
    }
    _startProgressWatchdogIfNeeded();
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

    final outgoingTrackId = _activeTrackId;
    _transitioning = true;
    _pausedDuringTransition = false;
    _mixProgress = 0;
    _stopProgressWatchdog();
    _bindPositionStream(_incomingPlayer);
    try {
      await _incomingPlayer.setVolume(0);
      unawaited(_incomingPlayer.play().catchError((_) {}));
      await onTransitionStarted();
      _activeTrackId = track.id;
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
      _activeTrack = track;
      _activeTrackId = track.id;
      _activeBaseUrl = baseUrl;
      _activeOfflineFallback = null;
      _activeSourceIsFallback = false;
      _activeRequestIsCurrent = () => true;
      _playbackIntentGeneration++;
      _progressWatchdog.reset(position: player.position);
      _bindPositionStream(player);
      _startProgressWatchdogIfNeeded();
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
      _activeTrackId = outgoingTrackId;
      _startProgressWatchdogIfNeeded();
      _notify();
      return false;
    }
  }

  Future<void> playTrack({
    required Track track,
    required String baseUrl,
    required double volume,
    bool allowOnlineFallback = false,
    Track? offlineFallback,
  }) {
    if (_loadingPrimarySource) {
      _activeRequestIsCurrent = () => false;
      unawaited(player.stop().catchError((_) {}));
    }
    return _playRequests.run(
      (generation) => _playTrackRequest(
        track: track,
        baseUrl: baseUrl,
        volume: volume,
        allowOnlineFallback: allowOnlineFallback,
        offlineFallback: offlineFallback,
        isCurrent: () => _playRequests.isCurrent(generation),
      ),
    );
  }

  Future<void> _playTrackRequest({
    required Track track,
    required String baseUrl,
    required double volume,
    required bool allowOnlineFallback,
    required Track? offlineFallback,
    required bool Function() isCurrent,
  }) async {
    final timer = Stopwatch()..start();
    if (!isCurrent()) return;
    final playbackGeneration = ++_playbackIntentGeneration;
    _stopProgressWatchdog();
    _activeTrack = null;
    _activeOfflineFallback = null;
    _activeRequestIsCurrent = isCurrent;
    await _playbackStartObserver.cancel();
    if (!isCurrent()) return;
    _volume = volume.clamp(0.0, 1.0).toDouble();
    final usedPreparedTrack = await _playPreparedTrack(
      track,
      baseUrl,
      isCurrent: isCurrent,
    );
    if (!isCurrent()) return;
    if (usedPreparedTrack) {
      _setActivePlayback(
        track: track,
        baseUrl: baseUrl,
        offlineFallback: offlineFallback,
        sourceIsFallback: false,
        playbackGeneration: playbackGeneration,
        isCurrent: isCurrent,
      );
      _observePlaybackStart(player, track, timer);
      return;
    }
    await _cancelIncomingPlayer();
    if (!isCurrent()) return;
    if (!await activate()) {
      if (!isCurrent()) return;
      throw StateError('Android did not grant audio focus.');
    }
    if (!isCurrent()) return;

    final bufferTimer = Stopwatch()..start();
    _activeTrackId = null;
    Future<void> cancelFailedSource() async {
      _activeTrackId = null;
      await player.stop();
      await player.setVolume(_volume);
      _notify();
    }

    var sourceIsFallback = false;
    _loadingPrimarySource = true;
    try {
      await PlaybackSourceLoadGuard.load(
        loadSource: () => player.setAudioSource(_sourceFor(track, baseUrl)),
        cancelSource: cancelFailedSource,
        timeout: track.isLocal
            ? const Duration(seconds: 10)
            : const Duration(seconds: 24),
      );
    } catch (error, stackTrace) {
      if (!isCurrent()) return;
      developer.log(
        'stage=primary_source_load_failed source=${track.source} '
        'track=${track.id}',
        name: 'luma.audio.playback',
        error: error,
        stackTrace: stackTrace,
      );
      final fallback = _fallbackSourceFor(
        track: track,
        baseUrl: baseUrl,
        offlineFallback: offlineFallback,
        allowOnlineFallback: allowOnlineFallback,
      );
      if (fallback == null ||
          (fallback.isOnline && !(allowOnlineFallback || _networkAvailable))) {
        Error.throwWithStackTrace(error, stackTrace);
      }
      developer.log(
        'stage=source_retry_fallback track=${track.id} '
        'fallback=${fallback.isOnline ? 'online' : 'offline'}',
        name: 'luma.audio.playback',
      );
      await PlaybackSourceLoadGuard.load(
        loadSource: () => player.setAudioSource(fallback.source),
        cancelSource: () async {
          if (isCurrent()) await cancelFailedSource();
        },
        timeout: fallback.isOnline
            ? const Duration(seconds: 24)
            : const Duration(seconds: 10),
      );
      sourceIsFallback = true;
    } finally {
      _loadingPrimarySource = false;
    }
    if (!isCurrent()) return;
    _activeTrackId = track.id;
    await setVolume(volume);
    if (!isCurrent()) return;
    developer.log(
      'stage=primary_buffer_ready source=${track.source} track=${track.id} '
      'ms=${bufferTimer.elapsedMilliseconds} '
      'request_ms=${timer.elapsedMilliseconds}',
      name: 'luma.audio.performance',
    );
    unawaited(player.play());
    _setActivePlayback(
      track: track,
      baseUrl: baseUrl,
      offlineFallback: offlineFallback,
      sourceIsFallback: sourceIsFallback,
      playbackGeneration: playbackGeneration,
      isCurrent: isCurrent,
    );
    _observePlaybackStart(player, track, timer);
  }

  Future<bool> _playPreparedTrack(
    Track track,
    String baseUrl, {
    required bool Function() isCurrent,
  }) async {
    if (!isPreparedFor(track, baseUrl: baseUrl)) {
      return false;
    }
    if (!await activate()) {
      throw StateError('Android did not grant audio focus.');
    }

    final timer = Stopwatch()..start();
    final outgoing = player;
    final incoming = _incomingPlayer;
    final outgoingTrackId = _activeTrackId;
    try {
      await incoming.setVolume(0);
      if (!isCurrent()) throw StateError('Playback request superseded.');
      unawaited(incoming.play().catchError((_) {}));
      await incoming.playerStateStream
          .firstWhere((state) => state.playing)
          .timeout(const Duration(seconds: 2));
      if (!isCurrent()) throw StateError('Playback request superseded.');
      await outgoing.setVolume(0);
      if (!isCurrent()) throw StateError('Playback request superseded.');
      _promoteStandby();
      _activeTrackId = track.id;
      await player.setVolume(_volume);
      await outgoing.stop();
      _preparedTrack = null;
      _preparedBaseUrl = null;
      _standbyGeneration++;
      _bindPositionStream(player);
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
      _activeTrackId = outgoingTrackId;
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
    _playbackStartObserver.watch(
      positions: source.positionStream,
      timeout: const Duration(seconds: 30),
      onStarted: (_) => developer.log(
        'stage=playback_position_advanced source=${track.source} '
        'track=${track.id} total_ms=${requestTimer.elapsedMilliseconds}',
        name: 'luma.audio.performance',
      ),
      onTimeout: () => developer.log(
        'stage=playback_position_advanced source=${track.source} '
        'track=${track.id} outcome=timeout '
        'total_ms=${requestTimer.elapsedMilliseconds}',
        name: 'luma.audio.performance',
      ),
      onError: (error, stackTrace) => developer.log(
        'stage=playback_position_advanced source=${track.source} '
        'track=${track.id} outcome=error '
        'total_ms=${requestTimer.elapsedMilliseconds}',
        name: 'luma.audio.performance',
        error: error,
        stackTrace: stackTrace,
      ),
    );
  }

  void _setActivePlayback({
    required Track track,
    required String baseUrl,
    required Track? offlineFallback,
    required bool sourceIsFallback,
    required int playbackGeneration,
    required bool Function() isCurrent,
  }) {
    _playbackRequested = true;
    _activeTrack = track;
    _activeTrackId = track.id;
    _activeBaseUrl = baseUrl;
    _activeOfflineFallback = offlineFallback;
    _activeSourceIsFallback = sourceIsFallback;
    _activeRequestIsCurrent = isCurrent;
    _playbackIntentGeneration = playbackGeneration;
    _progressWatchdog.reset(position: player.position);
    _startProgressWatchdogIfNeeded();
  }

  ({AudioSource source, bool isOnline})? _fallbackSourceFor({
    required Track track,
    required String baseUrl,
    required Track? offlineFallback,
    bool allowOnlineFallback = false,
  }) {
    if (baseUrl.isNotEmpty &&
        PlaybackRecoveryPolicy.shouldUseOnlineFallbackForOfflineTrack(
          trackIsOffline: track.isOffline,
          networkAvailable: _networkAvailable,
          // Network availability is not consent to replace a selected
          // download. Only callers that explicitly allow a source switch may
          // stream a local track after recovery fails.
          explicitlyAllowed: allowOnlineFallback,
        )) {
      return (source: _onlineSourceFor(track, baseUrl), isOnline: true);
    }
    if (!track.isLocal && offlineFallback?.isOffline == true) {
      return (source: _sourceFor(offlineFallback!, baseUrl), isOnline: false);
    }
    return null;
  }

  void _startProgressWatchdogIfNeeded() {
    if (_progressWatchdogTimer != null) return;
    final track = _activeTrack;
    final trackId = _activeTrackId;
    final source = player;
    final isCurrent = _activeRequestIsCurrent;
    if (track == null || trackId == null || isCurrent == null) return;
    final generation = _playbackIntentGeneration;
    _progressWatchdog.reset(position: source.position);
    _progressWatchdogTimer = Timer.periodic(_progressSampleInterval, (timer) {
      final stillCurrent =
          generation == _playbackIntentGeneration &&
          isCurrent() &&
          identical(source, player) &&
          _activeTrackId == trackId;
      if (!stillCurrent) {
        timer.cancel();
        if (identical(_progressWatchdogTimer, timer)) {
          _progressWatchdogTimer = null;
        }
        return;
      }
      if (_transitioning ||
          !_playbackRequested ||
          source.processingState == ProcessingState.completed) {
        _progressWatchdog.reset(position: source.position);
        return;
      }
      final stalled = _progressWatchdog.sample(
        position: source.position,
        isPlaybackRequested: _playbackRequested,
        sampleInterval: _progressSampleInterval,
      );
      if (!stalled) return;

      timer.cancel();
      _progressWatchdogTimer = null;
      unawaited(
        _recoverStalledPlayback(
          source: source,
          track: track,
          playbackGeneration: generation,
          isCurrent: isCurrent,
        ),
      );
    });
  }

  void _stopProgressWatchdog() {
    _progressWatchdogTimer?.cancel();
    _progressWatchdogTimer = null;
    _progressWatchdog.reset();
  }

  Future<void> _recoverStalledPlayback({
    required AudioPlayer source,
    required Track track,
    required int playbackGeneration,
    required bool Function() isCurrent,
  }) async {
    if (_recoveringStalledPlayback) return;
    _recoveringStalledPlayback = true;
    bool stillCurrent() =>
        playbackGeneration == _playbackIntentGeneration &&
        isCurrent() &&
        identical(source, player) &&
        _activeTrackId == track.id;

    try {
      final fallback = _activeSourceIsFallback
          ? null
          : _fallbackSourceFor(
              track: track,
              baseUrl: _activeBaseUrl,
              offlineFallback: _activeOfflineFallback,
            );
      if (fallback != null) {
        await source.stop().timeout(const Duration(seconds: 3));
        if (!stillCurrent()) return;
        await PlaybackSourceLoadGuard.load(
          loadSource: () => source.setAudioSource(fallback.source),
          cancelSource: () async {
            if (stillCurrent()) {
              await source.stop();
            }
          },
          timeout: fallback.isOnline
              ? const Duration(seconds: 24)
              : const Duration(seconds: 10),
        );
        if (!stillCurrent()) return;
        await source.setVolume(_volume);
        if (!stillCurrent()) return;
        _activeSourceIsFallback = true;
        _progressWatchdog.reset(position: source.position);
        unawaited(source.play());
        _startProgressWatchdogIfNeeded();
        _recoveryMessages.add(
          fallback.isOnline
              ? 'The downloaded copy stopped responding. Luma switched to online playback.'
              : 'The connection stalled. Luma switched to the downloaded copy.',
        );
        _notify();
        return;
      }

      try {
        await source.stop().timeout(const Duration(seconds: 3));
      } catch (_) {
        // Clear the stuck UI state even if the platform player cannot stop.
      }
      if (!stillCurrent()) return;
      _activeTrackId = null;
      _activeTrack = null;
      _activeOfflineFallback = null;
      _activeRequestIsCurrent = null;
      _playbackRequested = false;
      _recoveryMessages.add(
        '“${track.title}” stopped responding. Try playing it again or choose another copy.',
      );
      _notify();
    } catch (error, stackTrace) {
      developer.log(
        'stage=stalled_playback_recovery source=${track.source} '
        'track=${track.id} outcome=failed',
        name: 'luma.audio.playback',
        error: error,
        stackTrace: stackTrace,
      );
      if (!stillCurrent()) return;
      try {
        await source.stop().timeout(const Duration(seconds: 3));
      } catch (_) {}
      if (!stillCurrent()) return;
      _activeTrackId = null;
      _activeTrack = null;
      _activeOfflineFallback = null;
      _activeRequestIsCurrent = null;
      _playbackRequested = false;
      _recoveryMessages.add(
        '“${track.title}” could not continue. Try the other available copy.',
      );
      _notify();
    } finally {
      _recoveringStalledPlayback = false;
    }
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
    _bindPositionStream(player);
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
    _bindPositionStream(player);
    _notify();
  }

  void _bindPositionStream(AudioPlayer player) {
    unawaited(_positionSubscription?.cancel());
    _positionPlayer = player;
    _positionSubscription = player.positionStream.listen(_emitPosition);
    if (_lyricsPositionChanges.hasListener) {
      _bindLyricsPositionStream(player);
    }
  }

  void _startLyricsPositionStream() {
    final player = _positionPlayer;
    if (player != null) _bindLyricsPositionStream(player);
  }

  void _bindLyricsPositionStream(AudioPlayer player) {
    unawaited(_lyricsPositionSubscription?.cancel());
    _lyricsPositionSubscription = player
        .createPositionStream(
          steps: 10000,
          minPeriod: const Duration(milliseconds: 50),
          maxPeriod: const Duration(milliseconds: 50),
        )
        .listen(_emitLyricsPosition);
  }

  void _stopLyricsPositionStream() {
    unawaited(_lyricsPositionSubscription?.cancel());
    _lyricsPositionSubscription = null;
  }

  void _emitPosition(Duration position) {
    if (!_positionChanges.isClosed) _positionChanges.add(position);
  }

  void _emitLyricsPosition(Duration position) {
    if (!_lyricsPositionChanges.isClosed) {
      _lyricsPositionChanges.add(position);
    }
  }

  void _emitError(PlayerException error) {
    if (!_errorChanges.isClosed) _errorChanges.add(error);
  }

  void _handlePlayerError(AudioPlayer source, PlayerException error) {
    if (!identical(source, player) ||
        _transitioning ||
        !_playbackRequested ||
        _activeTrack == null ||
        _activeTrackId == null ||
        _activeRequestIsCurrent == null) {
      return;
    }
    _emitError(error);
    _stopProgressWatchdog();
    unawaited(
      _recoverStalledPlayback(
        source: source,
        track: _activeTrack!,
        playbackGeneration: _playbackIntentGeneration,
        isCurrent: _activeRequestIsCurrent!,
      ),
    );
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
    return _onlineSourceFor(track, baseUrl);
  }

  AudioSource _onlineSourceFor(Track track, String baseUrl) {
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
    await _playbackStartObserver.cancel();
    _stopProgressWatchdog();
    await _positionSubscription?.cancel();
    await _lyricsPositionSubscription?.cancel();
    await _primaryStateSubscription?.cancel();
    await _incomingStateSubscription?.cancel();
    await _primaryDurationSubscription?.cancel();
    await _incomingDurationSubscription?.cancel();
    await _primaryErrorSubscription?.cancel();
    await _incomingErrorSubscription?.cancel();
    await Future.wait([_primaryPlayer.dispose(), _standbyPlayer.dispose()]);
    await _stateChanges.close();
    await _positionChanges.close();
    await _lyricsPositionChanges.close();
    await _errorChanges.close();
    await _recoveryMessages.close();
  }
}
