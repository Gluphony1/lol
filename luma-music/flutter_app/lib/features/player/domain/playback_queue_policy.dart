import 'package:luma_music_mobile/core/models/track.dart';

/// Builds the queue for a deliberate track selection.
///
/// Playing from Liked keeps that collection's order. A local selection stays
/// within the supplied local source. Other selections start a deduplicated
/// online discovery queue and never inherit a local/download queue.
abstract final class PlaybackQueuePolicy {
  /// A refill response may update playback only if no later queue clear
  /// invalidated it. A deliberate "Queue suggestions" request made after the
  /// clear is allowed to start a fresh queue again.
  static bool mayCommitRefill({
    required int requestRevision,
    required int currentRevision,
    required bool queueManuallyCleared,
    required bool explicitQueueRequest,
  }) {
    if (requestRevision != currentRevision) return false;
    return !queueManuallyCleared || explicitQueueRequest;
  }

  /// Keeps the selected song inside a bounded queue while retaining context
  /// around it. A caller may hand us a very long playlist and choose a song
  /// beyond the queue cap; blindly taking the first [maximumLength] songs
  /// would then leave the player cursor pointing at a different track.
  static List<Track> keepSelectionInWindow({
    required List<Track> tracks,
    required int selectedIndex,
    required int maximumLength,
  }) {
    if (tracks.isEmpty || maximumLength <= 0) return const <Track>[];
    if (tracks.length <= maximumLength) {
      return List<Track>.unmodifiable(tracks);
    }

    final length = maximumLength.clamp(1, tracks.length).toInt();
    final safeSelection = selectedIndex.clamp(0, tracks.length - 1).toInt();
    final maxStart = tracks.length - length;
    final preferredStart = safeSelection - (length ~/ 3);
    final start = preferredStart.clamp(0, maxStart).toInt();
    return List<Track>.unmodifiable(tracks.skip(start).take(length));
  }

  static List<Track> forSelection({
    required Track selectedTrack,
    required Iterable<Track> providedQueue,
    required Iterable<Track> discoveryCandidates,
    required bool fromLikedCollection,
    required String Function(Track) trackKey,
    required int likedQueueLimit,
    required int discoveryQueueLimit,
  }) {
    if (fromLikedCollection || selectedTrack.isLocal) {
      final queue = providedQueue.toList(growable: true);
      var selectedIndex = queue.indexWhere(
        (track) => trackKey(track) == trackKey(selectedTrack),
      );
      if (selectedIndex < 0) {
        queue.insert(0, selectedTrack);
        selectedIndex = 0;
      }
      return keepSelectionInWindow(
        tracks: queue,
        selectedIndex: selectedIndex,
        maximumLength: likedQueueLimit,
      );
    }

    final seen = <String>{trackKey(selectedTrack)};
    return List<Track>.unmodifiable(
      [
        selectedTrack,
        for (final candidate in discoveryCandidates)
          if (!candidate.isLocal && seen.add(trackKey(candidate))) candidate,
      ].take(discoveryQueueLimit),
    );
  }
}
