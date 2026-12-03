import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:luma_music_mobile/features/library/data/youtube_likes_import_repository.dart';

void main() {
  test('paginates liked videos and counts non-music videos', () async {
    final client = MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer short-lived-token');
      if (request.url.path.endsWith('/channels')) {
        expect(request.url.queryParameters['mine'], 'true');
        return http.Response(
          '{"items":[{"contentDetails":{"relatedPlaylists":{"likes":"LL-liked-videos"}}}]}',
          200,
        );
      }
      if (request.url.path.endsWith('/playlistItems')) {
        expect(request.url.queryParameters['playlistId'], 'LL-liked-videos');
        expect(request.url.queryParameters['maxResults'], '50');
        if (request.url.queryParameters['pageToken'] == 'next') {
          return http.Response(
            '{"pageInfo":{"totalResults":2},"items":[{"snippet":{"resourceId":{"videoId":"not-music-video"}}}]}',
            200,
          );
        }
        return http.Response(
          '{"pageInfo":{"totalResults":2},"nextPageToken":"next","items":[{"snippet":{"resourceId":{"videoId":"abcdefghijk"}}}]}',
          200,
        );
      }
      if (request.url.path.endsWith('/videos')) {
        final ids = request.url.queryParameters['id']?.split(',') ?? const [];
        final video = ids.single;
        final isSong = video == 'abcdefghijk';
        return http.Response(
          '{"items":[{"id":"$video","snippet":{"title":"${isSong ? 'A song' : 'A vlog'}","channelTitle":"${isSong ? 'Artist' : 'Creator'}","categoryId":"${isSong ? '10' : '22'}","publishedAt":"2024-01-01T00:00:00Z","thumbnails":{"high":{"url":"https://example.test/cover.jpg"}}},"contentDetails":{"duration":"${isSong ? 'PT3M20S' : 'PT3M'}"},"status":{"privacyStatus":"public"}}]}',
          200,
        );
      }
      fail('Unexpected YouTube API endpoint: ${request.url}');
    });
    addTearDown(client.close);

    final preview = await YoutubeLikesImportRepository(client).preview(
      accessToken: 'short-lived-token',
      alreadyLikedIds: const <String>{},
      knownTracks: const [],
      abortTrigger: Completer<void>().future,
      isCancelled: () => false,
    );

    expect(preview.readCount, 2);
    expect(preview.totalCount, 2);
    expect(preview.recognizedCount, 1);
    expect(preview.skippedCount, 1);
    expect(preview.newTracks, hasLength(1));
    expect(preview.newTracks.single.title, 'A song');
    expect(preview.newTracks.single.durationSeconds, 200);
    expect(preview.newTracks.single.cover, 'https://example.test/cover.jpg');
  });

  test('stops if YouTube repeats a pagination token', () async {
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/channels')) {
        return http.Response(
          '{"items":[{"contentDetails":{"relatedPlaylists":{"likes":"LL-liked-videos"}}}]}',
          200,
        );
      }
      return http.Response('{"items":[],"nextPageToken":"same-token"}', 200);
    });
    addTearDown(client.close);

    await expectLater(
      YoutubeLikesImportRepository(client).preview(
        accessToken: 'short-lived-token',
        alreadyLikedIds: const <String>{},
        knownTracks: const [],
        abortTrigger: Completer<void>().future,
        isCancelled: () => false,
      ),
      throwsA(isA<YoutubeLikesImportException>()),
    );
  });

  test('skips a creator short incorrectly categorized as music', () async {
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/channels')) {
        return http.Response(
          '{"items":[{"contentDetails":{"relatedPlaylists":{"likes":"LL-liked-videos"}}}]}',
          200,
        );
      }
      if (request.url.path.endsWith('/playlistItems')) {
        return http.Response(
          jsonEncode({
            'items': [
              {
                'snippet': {
                  'resourceId': {'videoId': 'clip0001234'},
                },
              },
            ],
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/videos')) {
        return http.Response(
          jsonEncode({
            'items': [
              {
                'id': 'clip0001234',
                'snippet': {
                  'title': '¿Quién es Deadmau5? 🐭 #fyp #shorts',
                  'channelTitle': 'Creator',
                  'categoryId': '10',
                },
                'contentDetails': {'duration': 'PT24S'},
                'status': {'privacyStatus': 'public'},
              },
            ],
          }),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      }
      fail('Unexpected YouTube API endpoint: ${request.url}');
    });
    addTearDown(client.close);

    final preview = await YoutubeLikesImportRepository(client).preview(
      accessToken: 'short-lived-token',
      alreadyLikedIds: const <String>{},
      knownTracks: const [],
      abortTrigger: Completer<void>().future,
      isCancelled: () => false,
    );

    expect(preview.recognizedCount, 0);
    expect(preview.skippedCount, 1);
    expect(preview.newTracks, isEmpty);
  });
}
