/// Small, pure decisions shared by playback recovery and its tests.
abstract final class PlaybackRecoveryPolicy {
  static bool shouldUseOnlineFallbackForOfflineTrack({
    required bool trackIsOffline,
    required bool networkAvailable,
    required bool explicitlyAllowed,
  }) => trackIsOffline && networkAvailable && explicitlyAllowed;

  static bool shouldResumeAfterNetworkRestore({
    required bool wasNetworkAvailable,
    required bool isNetworkAvailable,
    required bool connectionChanged,
    required bool playbackRequested,
    required bool hasActiveTrack,
    required bool playerPlaying,
    required bool playerBuffering,
    required bool trackCompleted,
    required bool recoveryInProgress,
    bool isLocalTrack = false,
  }) =>
      isNetworkAvailable &&
      (!wasNetworkAvailable || connectionChanged) &&
      playbackRequested &&
      hasActiveTrack &&
      (!playerPlaying || (!isLocalTrack && playerBuffering)) &&
      !trackCompleted &&
      !recoveryInProgress;
}
