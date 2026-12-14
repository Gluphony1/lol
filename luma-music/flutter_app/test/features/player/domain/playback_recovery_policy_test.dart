import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/features/player/domain/playback_recovery_policy.dart';

void main() {
  group('PlaybackRecoveryPolicy', () {
    test('mobile connectivity alone does not replace a downloaded track', () {
      expect(
        PlaybackRecoveryPolicy.shouldUseOnlineFallbackForOfflineTrack(
          trackIsOffline: true,
          networkAvailable: true,
          explicitlyAllowed: false,
        ),
        isFalse,
      );
      expect(
        PlaybackRecoveryPolicy.shouldUseOnlineFallbackForOfflineTrack(
          trackIsOffline: true,
          networkAvailable: true,
          explicitlyAllowed: true,
        ),
        isTrue,
      );
      expect(
        PlaybackRecoveryPolicy.shouldUseOnlineFallbackForOfflineTrack(
          trackIsOffline: false,
          networkAvailable: true,
          explicitlyAllowed: true,
        ),
        isFalse,
      );
      expect(
        PlaybackRecoveryPolicy.shouldUseOnlineFallbackForOfflineTrack(
          trackIsOffline: true,
          networkAvailable: false,
          explicitlyAllowed: true,
        ),
        isFalse,
      );
    });

    bool shouldResume({
      bool wasNetworkAvailable = false,
      bool isNetworkAvailable = true,
      bool connectionChanged = false,
      bool playbackRequested = true,
      bool hasActiveTrack = true,
      bool playerPlaying = false,
      bool playerBuffering = false,
      bool trackCompleted = false,
      bool recoveryInProgress = false,
      bool isLocalTrack = false,
    }) => PlaybackRecoveryPolicy.shouldResumeAfterNetworkRestore(
      wasNetworkAvailable: wasNetworkAvailable,
      isNetworkAvailable: isNetworkAvailable,
      connectionChanged: connectionChanged,
      playbackRequested: playbackRequested,
      hasActiveTrack: hasActiveTrack,
      playerPlaying: playerPlaying,
      playerBuffering: playerBuffering,
      trackCompleted: trackCompleted,
      recoveryInProgress: recoveryInProgress,
      isLocalTrack: isLocalTrack,
    );

    test('resumes an intended track when connectivity returns', () {
      expect(shouldResume(), isTrue);
    });

    test('does not resume after a user pause', () {
      expect(shouldResume(playbackRequested: false), isFalse);
    });

    test('does not resume if the network did not just return', () {
      expect(shouldResume(wasNetworkAvailable: true), isFalse);
      expect(shouldResume(isNetworkAvailable: false), isFalse);
    });

    test('recovers when Wi-Fi changes to mobile data while still online', () {
      expect(
        shouldResume(
          wasNetworkAvailable: true,
          connectionChanged: true,
          playerPlaying: true,
          playerBuffering: true,
        ),
        isTrue,
      );
      expect(
        shouldResume(
          wasNetworkAvailable: true,
          connectionChanged: true,
          playerPlaying: true,
          playerBuffering: false,
        ),
        isFalse,
      );
    });

    test('does not resume without an active track or after completion', () {
      expect(shouldResume(hasActiveTrack: false), isFalse);
      expect(shouldResume(trackCompleted: true), isFalse);
    });

    test(
      'resumes an active downloaded file if a network change interrupted it',
      () {
        // Connectivity changes can briefly pause Android playback. Resume the
        // active file; the service only streams online if that file then fails.
        expect(shouldResume(), isTrue);
      },
    );

    test('does not overlap playback already playing or recovery', () {
      expect(shouldResume(playerPlaying: true), isFalse);
      expect(shouldResume(recoveryInProgress: true), isFalse);
    });
  });
}
