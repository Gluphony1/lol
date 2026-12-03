import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:luma_music_mobile/features/catalog/data/luma_api.dart';

void main() {
  test('typeahead falls back to bounded search when /suggest is missing', () async {
    final paths = <String>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      if (request.url.path.endsWith('/suggest')) {
        return http.Response('not found', 404);
      }
      return http.Response(
        jsonEncode({
          'tracks': [
            {
              'videoId': 'abcdefghijk',
              'title': 'A Little Death',
              'artist': 'The Neighbourhood',
            },
          ],
          'artists': [],
          'albums': [],
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final result = await LumaApi(client, 'https://luma.example').suggest(
      'A Little Death',
    );

    expect(paths, ['/suggest', '/search']);
    expect(result.tracks.single.title, 'A Little Death');
    client.close();
  });
}
