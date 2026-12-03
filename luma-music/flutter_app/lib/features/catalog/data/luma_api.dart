import 'dart:convert';
import 'dart:developer' as developer;

import 'package:http/http.dart' as http;

import '../../../core/models/track.dart';
import '../domain/catalog_details.dart';
import '../domain/mood_category.dart';
import '../domain/search_result.dart';
import '../domain/spotify_catalog.dart';

class LumaApi {
  final http.Client _client;
  final String baseUrl;

  const LumaApi(this._client, this.baseUrl);

  Future<SearchBundle> suggest(String query) async {
    final response = await _client
        .get(
          Uri.parse('$baseUrl/suggest')
              .replace(queryParameters: {'q': query.trim()}),
        )
        .timeout(const Duration(seconds: 20));
    // Some deployed backend revisions expose /search before the optimized
    // /suggest route. Keep typeahead usable across that rollout boundary.
    if (response.statusCode == 404) {
      return searchBundle(
        query,
        trackLimit: 6,
        entityLimit: 2,
        timeout: const Duration(seconds: 12),
      );
    }
    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw LumaApiException('${data['error'] ?? 'Search is unavailable.'}');
    }
    return SearchBundle.fromJson(data);
  }

  Future<SearchBundle> searchBundle(
    String query, {
    int trackLimit = 24,
    int entityLimit = 12,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final response = await _client
        .get(
          Uri.parse('$baseUrl/search').replace(
            queryParameters: {
              'q': query.trim(),
              'limit': '$trackLimit',
              'entityLimit': '$entityLimit',
            },
          ),
        )
        .timeout(timeout);
    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw LumaApiException('${data['error'] ?? 'Search is unavailable.'}');
    }
    return SearchBundle.fromJson(data);
  }

  Future<List<Track>> search(String query) async =>
      (await searchBundle(query, trackLimit: 24, entityLimit: 2)).tracks;

  /// Resolves video thumbnails to square release artwork while preserving the
  /// original video IDs used for playback. The backend only returns strict
  /// YouTube Music song matches and caps this request to one screenful.
  Future<Map<String, String>> resolveAlbumArtwork(
    Iterable<Track> tracks,
  ) async {
    final requestTracks = tracks
        .take(12)
        .map(
          (track) => {
            'videoId': track.id,
            'title': track.title,
            'artist': track.artist,
            if (track.albumId.isNotEmpty) 'albumId': track.albumId,
            'durationSeconds': track.durationSeconds,
          },
        )
        .toList(growable: false);
    if (requestTracks.isEmpty) return const {};
    final response = await _client
        .post(
          Uri.parse('$baseUrl/artwork/resolve'),
          headers: const {'content-type': 'application/json'},
          body: jsonEncode({'tracks': requestTracks}),
        )
        .timeout(const Duration(seconds: 25));
    Map<String, dynamic> payload;
    try {
      payload = Map<String, dynamic>.from(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map,
      );
    } catch (_) {
      payload = const {};
    }
    if (response.statusCode != 200) {
      throw LumaApiException(
        '${payload['error'] ?? 'Album artwork is unavailable.'}',
      );
    }
    final results = <String, String>{};
    for (final raw in payload['artworks'] as List<dynamic>? ?? const []) {
      if (raw is! Map) continue;
      final id = '${raw['videoId'] ?? ''}'.trim();
      final cover = '${raw['cover'] ?? ''}'.trim();
      final uri = Uri.tryParse(cover);
      if (id.isNotEmpty && uri?.scheme == 'https' && cover.isNotEmpty) {
        results[id] = cover;
      }
    }
    return results;
  }

  Future<AlbumDetails> album(String id) async {
    final payload = await _get('/album', {
      'id': id,
    }, timeout: const Duration(seconds: 30));
    return AlbumDetails.fromJson(payload);
  }

  Future<ArtistDetails> artist({String id = '', String name = ''}) async {
    final payload = await _get('/artist', {
      if (id.isNotEmpty) 'id': id,
      if (name.isNotEmpty) 'name': name,
    }, timeout: const Duration(seconds: 35));
    return ArtistDetails.fromJson(payload);
  }

  Future<SpotifyArtistDetails> spotifyArtist(String id) async {
    final payload = await _get('/spotify-artist', {
      'id': id,
    }, timeout: const Duration(seconds: 35));
    return SpotifyArtistDetails.fromJson(payload);
  }

  Future<SpotifyAlbumDetails> spotifyAlbum(String id) async {
    final payload = await _get('/spotify-album', {
      'id': id,
    }, timeout: const Duration(seconds: 35));
    return SpotifyAlbumDetails.fromJson(payload);
  }

  Future<SpotifyCatalogTrack> spotifyTrack(String id) async {
    final payload = await _get('/spotify-track', {
      'id': id,
    }, timeout: const Duration(seconds: 45));
    return SpotifyCatalogTrack.fromJson(payload);
  }

  Future<List<MoodCategory>> moodCategories() async {
    final payload = await _get(
      '/moods',
      const {},
      timeout: const Duration(seconds: 20),
    );
    return (payload['categories'] as List<dynamic>? ?? const [])
        .map(
          (item) =>
              MoodCategory.fromJson(Map<String, dynamic>.from(item as Map)),
        )
        .where(
          (category) => category.id.isNotEmpty && category.title.isNotEmpty,
        )
        .toList(growable: false);
  }

  Future<({List<Track> tracks, bool hasMore})> moodPlaylistTracks(
    String params, {
    int page = 0,
  }) async {
    final payload = await _get('/mood-playlists', {
      'params': params,
      'page': '$page',
    }, timeout: const Duration(seconds: 45));
    final tracks = (payload['tracks'] as List<dynamic>? ?? const [])
        .map((item) => Track.fromJson(Map<String, dynamic>.from(item as Map)))
        .where((track) => track.id.isNotEmpty)
        .toList(growable: false);
    return (tracks: tracks, hasMore: payload['hasMore'] == true);
  }

  Future<Map<String, dynamic>> _get(
    String path,
    Map<String, String> query, {
    required Duration timeout,
  }) async {
    final response = await _client
        .get(Uri.parse('$baseUrl$path').replace(queryParameters: query))
        .timeout(timeout);
    Map<String, dynamic> payload;
    try {
      payload = Map<String, dynamic>.from(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map,
      );
    } catch (_) {
      payload = const {};
    }
    if (response.statusCode != 200) {
      throw LumaApiException(
        '${payload['error'] ?? 'Catalog details are unavailable.'}',
      );
    }
    return payload;
  }

  Future<void> prepare(Track track) async {
    if (track.isLocal || track.id.length != 11) return;
    final timer = Stopwatch()..start();
    try {
      final response = await _client
          .get(
            Uri.parse('$baseUrl/prepare').replace(
              queryParameters: {
                'id': track.id,
                'title': track.title,
                'artist': track.artist,
                if (track.albumId.isNotEmpty) 'albumId': track.albumId,
                if (track.durationSeconds > 0)
                  'duration': '${track.durationSeconds}',
              },
            ),
          )
          .timeout(const Duration(seconds: 45));
      developer.log(
        'stage=backend_prepare_response source=online track=${track.id} '
        'status=${response.statusCode} ms=${timer.elapsedMilliseconds}',
        name: 'luma.audio.performance',
      );
      if (response.statusCode != 200) {
        try {
          final data = jsonDecode(utf8.decode(response.bodyBytes));
          throw LumaApiException('${data['error'] ?? 'Audio is not ready.'}');
        } on FormatException {
          throw const LumaApiException('Audio is not ready.');
        }
      }
    } catch (error) {
      developer.log(
        'stage=backend_prepare_response source=online track=${track.id} '
        'outcome=error ms=${timer.elapsedMilliseconds}',
        name: 'luma.audio.performance',
        error: error,
      );
      rethrow;
    }
  }

  Future<List<Track>> recommend({
    required List<Track> seeds,
    required Iterable<Track> excluded,
    Iterable<String> excludedIds = const [],
    String? anchorTrackId,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final allExcludedIds = <String>{
      ...excluded.map((track) => track.id),
      ...excludedIds,
      ...seeds.map((track) => track.id),
    }.toList(growable: false);
    final response = await _client
        .post(
          Uri.parse('$baseUrl/recommend'),
          headers: const {'content-type': 'application/json'},
          body: jsonEncode({
            'seedArtists': seeds
                .take(5)
                .map((track) => track.artist)
                .toList(growable: false),
            'seedIds': seeds
                .take(5)
                .map((track) => track.id)
                .toList(growable: false),
            if (anchorTrackId != null && anchorTrackId.isNotEmpty)
              'anchorTrackId': anchorTrackId,
            'exclude': allExcludedIds,
          }),
        )
        .timeout(timeout);
    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw LumaApiException(
        '${data['error'] ?? 'No se pudieron cargar recomendaciones'}',
      );
    }
    return (data['tracks'] as List<dynamic>? ?? [])
        .map((item) => Track.fromJson(Map<String, dynamic>.from(item as Map)))
        .toList();
  }

  Future<List<Map<String, dynamic>>> lyrics(Track track) async {
    final response = await _client
        .get(
          Uri.parse('$baseUrl/lyrics').replace(
            queryParameters: {
              'id': track.id,
              'title': track.title,
              'artist': track.artist,
              'album': track.album,
              'duration': '${track.durationSeconds}',
            },
          ),
        )
        .timeout(const Duration(seconds: 12));
    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw LumaApiException(
        '${data['error'] ?? 'No se pudo cargar la letra'}',
      );
    }
    return (data['lines'] as List<dynamic>? ?? [])
        .map((line) => Map<String, dynamic>.from(line as Map))
        .toList();
  }
}

class LumaApiException implements Exception {
  final String message;
  const LumaApiException(this.message);

  @override
  String toString() => message;
}
