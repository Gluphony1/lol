import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/models/track.dart';

class ImportedPlaylist {
  const ImportedPlaylist({
    required this.provider,
    required this.name,
    required this.sourceUrl,
    required this.sourceTrackCount,
    required this.unmatchedCount,
    required this.truncated,
    required this.tracks,
  });

  final String provider;
  final String name;
  final String sourceUrl;
  final int sourceTrackCount;
  final int unmatchedCount;
  final bool truncated;
  final List<Track> tracks;

  int get matchedCount => tracks.length;

  factory ImportedPlaylist.fromJson(Map<String, dynamic> json) =>
      ImportedPlaylist(
        provider: '${json['provider'] ?? ''}',
        name: '${json['name'] ?? 'Imported playlist'}',
        sourceUrl: '${json['sourceUrl'] ?? ''}',
        sourceTrackCount: (json['sourceTrackCount'] as num?)?.toInt() ?? 0,
        unmatchedCount: (json['unmatchedCount'] as num?)?.toInt() ?? 0,
        truncated: json['truncated'] == true,
        tracks: (json['tracks'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((item) => Track.fromJson(Map<String, dynamic>.from(item)))
            .where((track) => track.id.isNotEmpty && track.source == 'online')
            .toList(growable: false),
      );
}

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

  static bool isSpotifyPlaylistUrl(String value) {
    final normalized = value.trim();
    final uri = Uri.tryParse(normalized);
    return normalized.startsWith('spotify:playlist:') ||
        (uri?.host.toLowerCase() == 'open.spotify.com' &&
            uri != null &&
            uri.pathSegments.isNotEmpty &&
            uri.pathSegments.first == 'playlist');
  }

  Future<ImportedPlaylist> importFromUrl(String sourceUrl) async {
    final normalizedUrl = sourceUrl.trim();
    final spotify = isSpotifyPlaylistUrl(normalizedUrl);
    final response = await _client
        .post(
          Uri.parse('$_baseUrl/playlists/import'),
          headers: const {'content-type': 'application/json'},
          body: jsonEncode({'url': normalizedUrl}),
        )
        .timeout(const Duration(minutes: 3));
    final payload = _decode(response.bodyBytes);
    if (response.statusCode != 200) {
      final fallback = spotify
          ? 'Could not read this public Spotify playlist.'
          : 'Could not import this playlist.';
      throw PlaylistImportException('${payload['error'] ?? fallback}');
    }
    final imported = ImportedPlaylist.fromJson(payload);
    if (imported.tracks.isEmpty) {
      throw PlaylistImportException(
        spotify
            ? 'No songs from this Spotify playlist matched playable music in Luma.'
            : 'No tracks from this playlist matched playable music in Luma.',
      );
    }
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
