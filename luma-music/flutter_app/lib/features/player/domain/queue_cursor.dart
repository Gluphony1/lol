import 'package:luma_music_mobile/core/models/track.dart';

/// Resolves the active position without reusing a stale position for another
/// track after the queue has changed.
abstract final class QueueCursor {
  static int resolveIndex({
    required List<Track> queue,
    required int rememberedIndex,
    required String Function(Track) trackKey,
    Track? currentTrack,
  }) {
    if (queue.isEmpty) return -1;

    if (currentTrack != null) {
      final currentKey = trackKey(currentTrack);
      return queue.indexWhere((track) => trackKey(track) == currentKey);
    }

    if (rememberedIndex < 0) return -1;
    return rememberedIndex.clamp(0, queue.length - 1).toInt();
  }
}
