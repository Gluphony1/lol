import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/models/track.dart';

class LumaApi {
  final http.Client _client;
  final String baseUrl;

  const LumaApi(this._client, this.baseUrl);

  Future<List<Track>> search(String query) async {
    final response = await _client
        .get(
          Uri.parse('$baseUrl/search')
              .replace(queryParameters: {'q': query.trim()}),
        )
        .timeout(const Duration(seconds: 30));
    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw LumaApiException('${data['error'] ?? 'Error de búsqueda'}');
    }
    return (data['tracks'] as List<dynamic>? ?? [])
        .map((item) => Track.fromJson(Map<String, dynamic>.from(item as Map)))
        .toList();
  }

  Future<List<Track>> recommend({
    required Track seed,
    required Iterable<Track> excluded,
    Iterable<String> excludedIds = const [],
  }) async {
    final allExcludedIds = <String>{
      ...excluded.map((track) => track.id),
      ...excludedIds,
      seed.id,
    }.join(',');
    final response = await _client
        .get(
          Uri.parse('$baseUrl/recommend').replace(
            queryParameters: {
              'seed': seed.artist,
              'seedId': seed.id,
              'exclude': allExcludedIds,
            },
          ),
        )
        .timeout(const Duration(seconds: 30));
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
              'duration': '${track.durationSeconds}',
            },
          ),
        )
        .timeout(const Duration(seconds: 20));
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
