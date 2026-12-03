import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/models/track.dart';

typedef YoutubeLikesProgress = void Function(int readCount, int? totalCount);

class YoutubeLikesImportPreview {
  const YoutubeLikesImportPreview({
    required this.readCount,
    required this.totalCount,
    required this.recognizedCount,
    required this.duplicateCount,
    required this.skippedCount,
    required this.unavailableCount,
    required this.newTracks,
  });

  final int readCount;
  final int? totalCount;
  final int recognizedCount;
  final int duplicateCount;
  final int skippedCount;
  final int unavailableCount;
  final List<Track> newTracks;

  int get unprocessedCount =>
      totalCount == null ? 0 : (totalCount! - readCount).clamp(0, 1 << 31);
}

class YoutubeLikesImportException implements Exception {
  const YoutubeLikesImportException(this.message);
  final String message;

  @override
  String toString() => message;
}

class YoutubeLikesImportCancelled implements Exception {
  const YoutubeLikesImportCancelled();
}

/// Reads the authenticated account's liked videos and maps music videos to
/// Luma tracks. The OAuth token is provided per call and is never persisted.
class YoutubeLikesImportRepository {
  const YoutubeLikesImportRepository(this._client);

  final http.Client _client;

  static const _channelsEndpoint =
      'https://www.googleapis.com/youtube/v3/channels';
  static const _playlistItemsEndpoint =
      'https://www.googleapis.com/youtube/v3/playlistItems';
  static const _videosEndpoint = 'https://www.googleapis.com/youtube/v3/videos';
  static const _pageSize = 50;

  Future<YoutubeLikesImportPreview> preview({
    required String accessToken,
    required Set<String> alreadyLikedIds,
    required Iterable<Track> knownTracks,
    required Future<void> abortTrigger,
    required bool Function() isCancelled,
    YoutubeLikesProgress? onProgress,
  }) async {
    if (accessToken.trim().isEmpty) {
      throw const YoutubeLikesImportException(
        'Google authorization did not return a YouTube access token. Try again.',
      );
    }

    final knownById = <String, Track>{
      for (final track in knownTracks)
        if (track.id.isNotEmpty) track.id: track,
    };
    final sourceIds = <String>{};
    final newTracks = <Track>[];
    var recognizedCount = 0;
    var duplicateCount = 0;
    var skippedCount = 0;
    var unavailableCount = 0;
    var readCount = 0;
    int? totalCount;
    String? pageToken;
    final seenPageTokens = <String>{};
    final likesPlaylistId = await _likedVideosPlaylistId(
      accessToken: accessToken,
      abortTrigger: abortTrigger,
      isCancelled: isCancelled,
    );

    do {
      final payload = await _getPayload(
        endpoint: _playlistItemsEndpoint,
        query: {
          'part': 'snippet,contentDetails,status',
          'playlistId': likesPlaylistId,
          'maxResults': '$_pageSize',
          'pageToken': ?pageToken,
        },
        accessToken: accessToken,
        abortTrigger: abortTrigger,
        isCancelled: isCancelled,
      );
      final pageInfo = payload['pageInfo'];
      if (pageInfo is Map && pageInfo['totalResults'] is num) {
        totalCount ??= (pageInfo['totalResults'] as num).toInt();
      }
      final items = payload['items'] is List
          ? (payload['items'] as List).whereType<Map>().toList()
          : const <Map>[];
      readCount += items.length;
      onProgress?.call(readCount, totalCount);

      final pageVideoIds = <String>{};
      for (final item in items) {
        final content = item['contentDetails'] is Map
            ? item['contentDetails'] as Map
            : const <String, dynamic>{};
        final snippet = item['snippet'] is Map
            ? item['snippet'] as Map
            : const <String, dynamic>{};
        final resource = snippet['resourceId'] is Map
            ? snippet['resourceId'] as Map
            : const <String, dynamic>{};
        final videoId = '${content['videoId'] ?? resource['videoId'] ?? ''}'
            .trim();
        if (videoId.isEmpty) {
          unavailableCount++;
        } else {
          pageVideoIds.add(videoId);
        }
      }

      final videosById = await _videoDetailsById(
        pageVideoIds,
        accessToken: accessToken,
        abortTrigger: abortTrigger,
        isCancelled: isCancelled,
      );
      for (final item in items) {
        if (isCancelled()) throw const YoutubeLikesImportCancelled();
        final itemContent = item['contentDetails'] is Map
            ? item['contentDetails'] as Map
            : const <String, dynamic>{};
        final itemSnippet = item['snippet'] is Map
            ? item['snippet'] as Map
            : const <String, dynamic>{};
        final resource = itemSnippet['resourceId'] is Map
            ? itemSnippet['resourceId'] as Map
            : const <String, dynamic>{};
        final videoId = '${itemContent['videoId'] ?? resource['videoId'] ?? ''}'
            .trim();
        if (videoId.isEmpty) continue;
        if (!sourceIds.add(videoId)) {
          duplicateCount++;
          continue;
        }

        final video = videosById[videoId];
        if (video == null) {
          unavailableCount++;
          continue;
        }
        final snippet = video['snippet'] is Map
            ? Map<String, dynamic>.from(video['snippet'] as Map)
            : const <String, dynamic>{};
        final content = video['contentDetails'] is Map
            ? Map<String, dynamic>.from(video['contentDetails'] as Map)
            : const <String, dynamic>{};
        final status = video['status'] is Map
            ? Map<String, dynamic>.from(video['status'] as Map)
            : const <String, dynamic>{};
        final title = '${snippet['title'] ?? ''}'.trim();
        if (status['privacyStatus'] == 'private' || title.isEmpty) {
          unavailableCount++;
          continue;
        }

        // A video can be filed in YouTube's Music category without being a
        // song (for example, a short explainer about an artist). Require both
        // the category and a title that does not look like commentary.
        final isMusic = '${snippet['categoryId'] ?? ''}' == '10';
        if (!isMusic || _looksLikeNonMusicVideo(title)) {
          skippedCount++;
          continue;
        }

        final known = knownById[videoId];
        recognizedCount++;
        if (alreadyLikedIds.contains(videoId)) {
          duplicateCount++;
          continue;
        }
        newTracks.add(
          known != null && !known.isLocal
              ? known
              : Track(
                  id: videoId,
                  title: title,
                  artist: '${snippet['channelTitle'] ?? 'Unknown artist'}',
                  album: '',
                  cover: _coverUrl(videoId, snippet['thumbnails']),
                  source: 'online',
                  uri: '',
                  durationSeconds: _durationSeconds(
                    '${content['duration'] ?? ''}',
                  ),
                  year: _releaseYear('${snippet['publishedAt'] ?? ''}'),
                  genre: '',
                ),
        );
      }

      final next = '${payload['nextPageToken'] ?? ''}'.trim();
      if (next.isNotEmpty && !seenPageTokens.add(next)) {
        throw const YoutubeLikesImportException(
          'YouTube repeated a page while reading likes. No import was saved; retry later.',
        );
      }
      pageToken = next.isEmpty ? null : next;
    } while (pageToken != null);

    if (isCancelled()) throw const YoutubeLikesImportCancelled();
    return YoutubeLikesImportPreview(
      readCount: readCount,
      totalCount: totalCount,
      recognizedCount: recognizedCount,
      duplicateCount: duplicateCount,
      skippedCount: skippedCount,
      unavailableCount: unavailableCount,
      newTracks: List<Track>.unmodifiable(newTracks),
    );
  }

  Future<String> _likedVideosPlaylistId({
    required String accessToken,
    required Future<void> abortTrigger,
    required bool Function() isCancelled,
  }) async {
    final payload = await _getPayload(
      endpoint: _channelsEndpoint,
      query: const {'part': 'contentDetails', 'mine': 'true'},
      accessToken: accessToken,
      abortTrigger: abortTrigger,
      isCancelled: isCancelled,
    );
    final channels = payload['items'];
    for (final channel
        in channels is List ? channels.whereType<Map>() : const <Map>[]) {
      final contentDetails = channel['contentDetails'] is Map
          ? channel['contentDetails'] as Map
          : const <String, dynamic>{};
      final related = contentDetails['relatedPlaylists'] is Map
          ? contentDetails['relatedPlaylists'] as Map
          : const <String, dynamic>{};
      final playlistId = '${related['likes'] ?? ''}'.trim();
      if (playlistId.isNotEmpty) return playlistId;
    }
    throw const YoutubeLikesImportException(
      'YouTube did not return a liked-videos playlist for this Google account. Check that the selected account has a YouTube channel, then retry.',
    );
  }

  Future<Map<String, Map<String, dynamic>>> _videoDetailsById(
    Set<String> videoIds, {
    required String accessToken,
    required Future<void> abortTrigger,
    required bool Function() isCancelled,
  }) async {
    if (videoIds.isEmpty) return const {};
    final payload = await _getPayload(
      endpoint: _videosEndpoint,
      query: {
        'part': 'snippet,contentDetails,status',
        'id': videoIds.join(','),
      },
      accessToken: accessToken,
      abortTrigger: abortTrigger,
      isCancelled: isCancelled,
    );
    final items = payload['items'];
    return {
      if (items is List)
        for (final item in items.whereType<Map>())
          if ('${item['id'] ?? ''}'.trim().isNotEmpty)
            '${item['id']}'.trim(): Map<String, dynamic>.from(item),
    };
  }

  Future<Map<String, dynamic>> _getPayload({
    required String endpoint,
    required Map<String, String> query,
    required String accessToken,
    required Future<void> abortTrigger,
    required bool Function() isCancelled,
  }) async {
    if (isCancelled()) throw const YoutubeLikesImportCancelled();
    final uri = Uri.parse(endpoint).replace(queryParameters: query);
    final request = http.AbortableRequest(
      'GET',
      uri,
      abortTrigger: abortTrigger,
    )..headers['Authorization'] = 'Bearer $accessToken';
    late final http.Response response;
    try {
      response = await http.Response.fromStream(await _client.send(request));
    } on http.RequestAbortedException {
      if (isCancelled()) throw const YoutubeLikesImportCancelled();
      rethrow;
    } on http.ClientException catch (error) {
      if (isCancelled()) throw const YoutubeLikesImportCancelled();
      throw YoutubeLikesImportException(
        'Could not reach YouTube. Check your connection and retry. ($error)',
      );
    }
    final payload = _decodeResponse(response);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw YoutubeLikesImportException(
        _errorMessage(response.statusCode, payload),
      );
    }
    return payload;
  }

  bool _looksLikeNonMusicVideo(String title) {
    final normalized = title
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u');
    if (RegExp(
      r'\b(biografia|biography|documental|documentary|review|reaction|reaccion|explained|explainer|tutorial|analisis|analysis|noticias|news)\b',
    ).hasMatch(normalized)) {
      return true;
    }
    final artistQuestion = RegExp(
      r'^\s*[¿?]?\s*(who is|quien es|what is|que es)\b',
    ).hasMatch(normalized);
    final socialVideoTag = RegExp(r'#(fyp|shorts|viral|tiktok)\b')
        .hasMatch(normalized);
    // YouTube sometimes labels short-form creator clips as Music (category
    // 10). Social-video tags are a stronger signal than that category and
    // should be filtered even when the title is not phrased as a question.
    return socialVideoTag || (artistQuestion && normalized.contains('?'));
  }

  Map<String, dynamic> _decodeResponse(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } on FormatException {
      // A proxy or network error can return plain text rather than JSON.
    }
    return const <String, dynamic>{};
  }

  String _errorMessage(int statusCode, Map<String, dynamic> payload) {
    final error = payload['error'] is Map
        ? Map<String, dynamic>.from(payload['error'] as Map)
        : const <String, dynamic>{};
    final errors = error['errors'] is List ? error['errors'] as List : const [];
    final reason = errors.whereType<Map>().isNotEmpty
        ? '${errors.whereType<Map>().first['reason'] ?? ''}'.toLowerCase()
        : '';
    if (statusCode == 401) {
      return 'Google authorization expired. Retry and approve YouTube read access.';
    }
    if (reason.contains('quota')) {
      return 'YouTube Data API quota is exhausted. Try again after the quota resets.';
    }
    if (reason.contains('accessnotconfigured') ||
        reason.contains('servicedisabled')) {
      return 'YouTube Data API v3 is not enabled for this Google Cloud project.';
    }
    if (statusCode == 403) {
      return 'YouTube denied read access. Retry authorization and check the YouTube Data API settings.';
    }
    if (statusCode == 429) {
      return 'YouTube is receiving too many requests. Wait a moment and retry.';
    }
    final message = '${error['message'] ?? ''}'.trim();
    return message.isEmpty
        ? 'YouTube could not return liked videos (HTTP $statusCode).'
        : 'YouTube could not return liked videos: $message';
  }

  String _coverUrl(String videoId, Object? thumbnailsValue) {
    if (thumbnailsValue is Map) {
      for (final size in ['high', 'standard', 'maxres', 'medium', 'default']) {
        final image = thumbnailsValue[size];
        if (image is Map && '${image['url'] ?? ''}'.trim().isNotEmpty) {
          return '${image['url']}';
        }
      }
    }
    return 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';
  }

  int _durationSeconds(String value) {
    final match = RegExp(r'^PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?$')
        .firstMatch(value);
    if (match == null) return 0;
    final hours = int.tryParse(match.group(1) ?? '') ?? 0;
    final minutes = int.tryParse(match.group(2) ?? '') ?? 0;
    final seconds = int.tryParse(match.group(3) ?? '') ?? 0;
    return hours * 3600 + minutes * 60 + seconds;
  }

  String _releaseYear(String publishedAt) =>
      publishedAt.length >= 4 ? publishedAt.substring(0, 4) : '';
}
