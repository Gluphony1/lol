import 'package:luma_music_mobile/core/models/track.dart';

/// Applies a strict local-track to catalog-track match before fetching lyrics.
/// A false negative leaves lyrics unavailable; a loose artist match can show
/// another recording's words for a same-title song.
final class LyricCatalogMatcher {
  static final RegExp _artistCredits = RegExp(
    r',|\s+&\s+|\s+feat(?:uring)?\.?\s+|\s+with\s+',
    caseSensitive: false,
  );
  static final RegExp _whitespace = RegExp(r'\s+');

  static bool matches(Track requested, Track candidate) {
    if (requested.isLocal && candidate.isLocal) return false;
    if (_normalize(requested.title) != _normalize(candidate.title)) {
      return false;
    }
    final requestedArtist = _primaryArtist(requested.artist);
    return requestedArtist.isNotEmpty &&
        requestedArtist == _primaryArtist(candidate.artist);
  }

  static String _primaryArtist(String value) =>
      _normalize(value).split(_artistCredits).first.trim();

  static String _normalize(String value) =>
      value.toLowerCase().replaceAll(_whitespace, ' ').trim();
}
