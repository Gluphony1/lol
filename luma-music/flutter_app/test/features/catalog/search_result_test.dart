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
  group('isSameSearchQuery', () {
    test('keeps a delayed suggestion for the submitted query', () {
      expect(isSameSearchQuery(' Little Death ', 'little death'), isTrue);
    });

    test('rejects a suggestion after the listener edits to another query', () {
      expect(isSameSearchQuery('Little Death', 'Little Simz'), isFalse);
    });
  });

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

  test('typeahead artist/album order is kept without catalog duplicates', () {
    SearchEntity entity(String type, String id, String title) => SearchEntity(
      type: type,
      id: id,
      title: title,
      artist: 'Artist',
      cover: '',
    );

    final result = mergePreferredSearchEntities(
      preferred: [entity('artist', 'best', 'The Neighbourhood')],
      catalog: [
        entity('artist', 'best', 'The Neighbourhood'),
        entity('artist', 'next', 'The Neighbourhood'),
        entity('album', 'album', 'I Love You.'),
      ],
    );

    expect(result.map((item) => item.id), ['best', 'next', 'album']);
  });
}
