import 'package:luma_music_mobile/core/models/track.dart';

/// Searches only cached/local tracks when the online catalog is unavailable.
final class OfflineTrackSearch {
  static List<Track> search({
    required String query,
    required Iterable<Track> candidates,
    int limit = 120,
  }) {
    final tokens = query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .toList(growable: false);
    if (tokens.isEmpty || limit <= 0) return const <Track>[];

    final seen = <String>{};
    final matches = <Track>[];
    for (final track in candidates) {
      if (!track.isLocal || !seen.add(_identity(track))) continue;
      final searchable = '${track.title} ${track.artist} ${track.album}'
          .toLowerCase();
      if (!tokens.every(searchable.contains)) continue;
      matches.add(track);
      if (matches.length >= limit) break;
    }
    return List<Track>.unmodifiable(matches);
  }

  static String _identity(Track track) =>
      '${track.source}\u001f${track.id}\u001f${track.uri}';
}
