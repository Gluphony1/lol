import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/models/track.dart';

class ImportedPlaylist {
  const ImportedPlaylist({
    required this.provider,
    required this.sourceType,
    required this.name,
    required this.sourceUrl,
    required this.sourceTrackCount,
    required this.checkedTrackCount,
    required this.unmatchedCount,
    required this.unmatched,
    required this.duplicateCount,
    required this.duplicates,
    required this.unavailableCount,
    required this.unavailable,
    required this.unsupportedCount,
    required this.unsupported,
    required this.unprocessedTrackCount,
    required this.accountedTrackCount,
    required this.accountingGapCount,
    required this.truncated,
    required this.tracks,
  });

  final String provider;
  final String sourceType;
  final String name;
  final String sourceUrl;
  final int sourceTrackCount;
  final int checkedTrackCount;
  final int unmatchedCount;
  final List<UnmatchedPlaylistTrack> unmatched;
  final int duplicateCount;
  final List<UnmatchedPlaylistTrack> duplicates;
  final int unavailableCount;
  final List<UnmatchedPlaylistTrack> unavailable;
  final int unsupportedCount;
  final List<UnmatchedPlaylistTrack> unsupported;
  final int unprocessedTrackCount;
  final int accountedTrackCount;
  final int accountingGapCount;
  final bool truncated;
  final List<Track> tracks;

  int get matchedCount => tracks.length;

  factory ImportedPlaylist.fromJson(Map<String, dynamic> json) {
    final tracks = (json['tracks'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Track.fromJson(Map<String, dynamic>.from(item)))
        .where((track) => track.id.isNotEmpty && track.source == 'online')
        .toList(growable: false);
    final unmatched = _playlistImportDiagnostics(json, 'unmatched');
    final duplicates = _playlistImportDiagnostics(json, 'duplicates');
    final unavailable = _playlistImportDiagnostics(json, 'unavailable');
    final unsupported = _playlistImportDiagnostics(json, 'unsupported');
    int diagnosticCount(String countKey, List<UnmatchedPlaylistTrack> items) =>
        (json[countKey] as num?)?.toInt() ?? items.length;

    final unmatchedCount = diagnosticCount('unmatchedCount', unmatched);
    final duplicateCount = diagnosticCount('duplicateCount', duplicates);
    final unavailableCount = diagnosticCount('unavailableCount', unavailable);
    final unsupportedCount = diagnosticCount('unsupportedCount', unsupported);
    final countedTracks =
        tracks.length +
        unmatchedCount +
        duplicateCount +
        unavailableCount +
        unsupportedCount;
    final checkedTrackCount =
        (json['checkedTrackCount'] as num?)?.toInt() ?? countedTracks;
    final sourceTrackCount =
        (json['sourceTrackCount'] as num?)?.toInt() ?? checkedTrackCount;
    final unprocessedTrackCount =
        (json['unprocessedTrackCount'] as num?)?.toInt() ??
        (sourceTrackCount - checkedTrackCount).clamp(0, 1 << 31).toInt();
    final accountedTrackCount =
        (json['accountedTrackCount'] as num?)?.toInt() ?? countedTracks;

    return ImportedPlaylist(
      provider: '${json['provider'] ?? ''}',
      sourceType: json['sourceType'] == 'track' ? 'track' : 'playlist',
      name: '${json['name'] ?? 'Imported playlist'}',
      sourceUrl: '${json['sourceUrl'] ?? ''}',
      sourceTrackCount: sourceTrackCount,
      checkedTrackCount: checkedTrackCount,
      unmatchedCount: unmatchedCount,
      unmatched: unmatched,
      duplicateCount: duplicateCount,
      duplicates: duplicates,
      unavailableCount: unavailableCount,
      unavailable: unavailable,
      unsupportedCount: unsupportedCount,
      unsupported: unsupported,
      unprocessedTrackCount: unprocessedTrackCount,
      accountedTrackCount: accountedTrackCount,
      accountingGapCount:
          (json['accountingGapCount'] as num?)?.toInt() ??
          (checkedTrackCount - accountedTrackCount).clamp(0, 1 << 31).toInt(),
      truncated: json['truncated'] == true || unprocessedTrackCount > 0,
      tracks: tracks,
    );
  }
}

List<UnmatchedPlaylistTrack> _playlistImportDiagnostics(
  Map<String, dynamic> json,
  String key,
) => (json[key] as List<dynamic>? ?? const [])
    .whereType<Map>()
    .map(
      (item) =>
          UnmatchedPlaylistTrack.fromJson(Map<String, dynamic>.from(item)),
    )
    .toList(growable: false);

class PlaylistImportException implements Exception {
  const PlaylistImportException(this.message);
  final String message;

  @override
  String toString() => message;
}

class PlaylistImportRepository {
  const PlaylistImportRepository(this._client, this._baseUrl);

  final http.Client _client;
  final String _baseUrl;

  /// Recognizes artist links for browsing without changing playlist import.
  static String? spotifyArtistId(String value) {
    final normalized = value.trim();
    final uri = Uri.tryParse(normalized);
    if (normalized.startsWith('spotify:artist:')) {
      final id = normalized
          .substring('spotify:artist:'.length)
          .split('?')
          .first;
      return RegExp(r'^[A-Za-z0-9]{22}$').hasMatch(id) ? id : null;
    }
    if (uri == null ||
        !{
          'open.spotify.com',
          'www.open.spotify.com',
        }.contains(uri.host.toLowerCase())) {
      return null;
    }
    final segments = [...uri.pathSegments];
    if (segments.isNotEmpty && segments.first.startsWith('intl-')) {
      segments.removeAt(0);
    }
    if (segments.length < 2 || segments.first != 'artist') return null;
    final id = segments[1];
    return RegExp(r'^[A-Za-z0-9]{22}$').hasMatch(id) ? id : null;
  }

  static bool isSpotifyImportUrl(String value) {
    final normalized = value.trim();
    final uri = Uri.tryParse(normalized);
    if (normalized.startsWith('spotify:playlist:') ||
        normalized.startsWith('spotify:track:')) {
      return true;
    }
    if (uri == null ||
        !{
          'open.spotify.com',
          'www.open.spotify.com',
        }.contains(uri.host.toLowerCase())) {
      return false;
    }
    final segments = [...uri.pathSegments];
    if (segments.isNotEmpty && segments.first.startsWith('intl-')) {
      segments.removeAt(0);
    }
    return segments.length >= 2 &&
        {'playlist', 'track'}.contains(segments.first);
  }

  static bool isYouTubeMusicTrackUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !{
          'music.youtube.com',
          'youtube.com',
          'www.youtube.com',
          'm.youtube.com',
        }.contains(uri.host.toLowerCase())) {
      return false;
    }
    return uri.path == '/watch' &&
        RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(uri.queryParameters['v'] ?? '');
  }

  static bool isYouTubeMusicImportUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !{
          'music.youtube.com',
          'youtube.com',
          'www.youtube.com',
          'm.youtube.com',
        }.contains(uri.host.toLowerCase())) {
      return false;
    }
    return (uri.queryParameters['list']?.isNotEmpty ?? false) ||
        isYouTubeMusicTrackUrl(value);
  }

  Future<ImportedPlaylist> importFromUrl(String sourceUrl) async {
    final normalizedUrl = sourceUrl.trim();
    final spotify = isSpotifyImportUrl(normalizedUrl);
    final response = await _client
        .post(
          Uri.parse('$_baseUrl/playlists/import'),
          headers: const {'content-type': 'application/json'},
          body: jsonEncode({'url': normalizedUrl}),
        )
        .timeout(const Duration(minutes: 10));
    final payload = _decode(response.bodyBytes);
    if (response.statusCode != 200) {
      final fallback = spotify
          ? 'Could not read this Spotify track or playlist.'
          : isYouTubeMusicImportUrl(normalizedUrl)
          ? 'Could not read this YouTube Music track or playlist.'
          : 'Could not import this music link.';
      throw PlaylistImportException('${payload['error'] ?? fallback}');
    }
    final imported = ImportedPlaylist.fromJson(payload);
    return imported;
  }

  Map<String, dynamic> _decode(List<int> bytes) {
    try {
      final value = jsonDecode(utf8.decode(bytes));
      return value is Map ? Map<String, dynamic>.from(value) : const {};
    } on FormatException {
      return const {};
    }
  }
}

class UnmatchedPlaylistTrack {
  const UnmatchedPlaylistTrack({
    required this.title,
    required this.artist,
    required this.reason,
  });

  final String title;
  final String artist;
  final String reason;

  factory UnmatchedPlaylistTrack.fromJson(Map<String, dynamic> json) =>
      UnmatchedPlaylistTrack(
        title: '${json['title'] ?? ''}'.trim(),
        artist: '${json['artist'] ?? ''}'.trim(),
        reason: '${json['reason'] ?? ''}'.trim(),
      );
}
