import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/core/models/track.dart';
import 'package:luma_music_mobile/features/catalog/domain/search_result.dart';

Track track(String id) => Track(
  id: id,
  title: id,
  artist: 'Artist',
  album: '',
  cover: '',
  source: 'youtube',
  uri: '',
  durationSeconds: 180,
);

void main() {
  test(
    'typeahead ranking leads full search and duplicate songs are removed',
    () {
      final result = mergePreferredSearchTracks(
        preferred: [track('best-match'), track('shared')],
        catalog: [track('shared'), track('next-match')],
      );

      expect(result.map((item) => item.id), [
        'best-match',
        'shared',
        'next-match',
      ]);
    },
  );

  test('empty IDs are discarded while merging search results', () {
    final result = mergePreferredSearchTracks(
      preferred: [track('')],
      catalog: [track('valid')],
    );

    expect(result.map((item) => item.id), ['valid']);
  });
}
