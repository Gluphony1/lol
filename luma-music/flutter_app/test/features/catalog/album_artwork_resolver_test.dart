import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:luma_music_mobile/core/models/track.dart';
import 'package:luma_music_mobile/features/catalog/data/album_artwork_resolver.dart';

void main() {
  group('AlbumArtworkResolver', () {
    test('coalesces visible video covers into one bounded request', () async {
      var requestCount = 0;
      List<dynamic> requestedTracks = const [];
      final client = MockClient((request) async {
        requestCount++;
        expect(request.url.path, '/artwork/resolve');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        requestedTracks = body['tracks'] as List<dynamic>;
        return http.Response(
          jsonEncode({
            'artworks': [
              {
                'videoId': 'vid00000001',
                'cover': 'https://lh3.googleusercontent.com/album=w320-h320',
              },
              {
                'videoId': 'vid00000002',
                'cover': 'https://lh3.googleusercontent.com/album2=w320-h320',
              },
            ],
          }),
          200,
        );
      });
      final resolver = AlbumArtworkResolver(client);
      final tracks = [
        Track.fromJson({
          'videoId': 'vid00000001',
          'title': 'First song',
          'artist': 'Artist',
          'cover': 'https://i.ytimg.com/vi/vid00000001/hqdefault.jpg',
          'source': 'online',
          'durationSeconds': 180,
        }),
        Track.fromJson({
          'videoId': 'vid00000002',
          'title': 'Second song',
          'artist': 'Artist',
          'cover': 'https://i.ytimg.com/vi/vid00000002/hqdefault.jpg',
          'source': 'online',
          'durationSeconds': 190,
        }),
      ];

      final covers = await Future.wait(
        tracks.map(
          (track) => resolver.resolve(track, baseUrl: 'http://127.0.0.1:8787'),
        ),
      );

      expect(requestCount, 1);
      expect(requestedTracks, hasLength(2));
      expect(covers, [
        'https://lh3.googleusercontent.com/album=w320-h320',
        'https://lh3.googleusercontent.com/album2=w320-h320',
      ]);
      resolver.dispose();
      client.close();
    });

    test('does not request album art for embedded device audio', () async {
      final client = MockClient((_) async {
        fail('Device artwork must not make a network request.');
      });
      final resolver = AlbumArtworkResolver(client);
      final track = Track.fromJson({
        'id': 'local:device-track',
        'title': 'Device song',
        'artist': 'Artist',
        'cover': '',
        'source': 'device',
        'uri': '/music/song.mp3',
      });

      expect(
        await resolver.resolve(track, baseUrl: 'http://127.0.0.1:8787'),
        isNull,
      );
      resolver.dispose();
      client.close();
    });

    test(
      'does not reuse another album edition cover for matching metadata',
      () async {
        var requestCount = 0;
        final client = MockClient((request) async {
          requestCount++;
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final track = (body['tracks'] as List).single as Map<String, dynamic>;
          final albumId = track['albumId'] as String;
          return http.Response(
            jsonEncode({
              'artworks': [
                {
                  'videoId': track['videoId'],
                  'cover':
                      'https://lh3.googleusercontent.com/$albumId=w320-h320',
                },
              ],
            }),
            200,
          );
        });
        final resolver = AlbumArtworkResolver(client);
        Track makeTrack(String id, String albumId) => Track.fromJson({
          'videoId': id,
          'title': 'Same recording',
          'artist': 'Same artist',
          'album': albumId,
          'albumId': albumId,
          'cover': 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
          'source': 'online',
          'durationSeconds': 180,
        });

        final first = await resolver.resolve(
          makeTrack('edition0001', 'album-edition-a'),
          baseUrl: 'http://127.0.0.1:8787',
        );
        final second = await resolver.resolve(
          makeTrack('edition0002', 'album-edition-b'),
          baseUrl: 'http://127.0.0.1:8787',
        );

        expect(requestCount, 2);
        expect(
          first,
          'https://lh3.googleusercontent.com/album-edition-a=w320-h320',
        );
        expect(
          second,
          'https://lh3.googleusercontent.com/album-edition-b=w320-h320',
        );
        resolver.dispose();
        client.close();
      },
    );

    test(
      'resolves cached offline video frames even when album ID exists',
      () async {
        final client = MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect((body['tracks'] as List).single['videoId'], 'vid00000003');
          return http.Response(
            jsonEncode({
              'artworks': [
                {
                  'videoId': 'vid00000003',
                  'cover':
                      'https://lh3.googleusercontent.com/release=w320-h320',
                },
              ],
            }),
            200,
          );
        });
        final resolver = AlbumArtworkResolver(client);
        final track = Track.fromJson({
          'videoId': 'vid00000003',
          'title': 'Cached video track',
          'artist': 'Artist',
          'albumId': 'album000003',
          'cover': '/app/cache/vid00000003.cover.jpg',
          'source': 'offline',
          'durationSeconds': 180,
        });

        expect(track.usesVideoThumbnailArtwork, isTrue);
        expect(
          await resolver.resolve(track, baseUrl: 'http://127.0.0.1:8787'),
          'https://lh3.googleusercontent.com/release=w320-h320',
        );
        resolver.dispose();
        client.close();
      },
    );
  });
}
