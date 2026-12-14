import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/core/models/track.dart';
import 'package:luma_music_mobile/features/home/presentation/alphabet_scrubber.dart';

Track _track(String id, String title) => Track(
  id: id,
  title: title,
  artist: 'Artist',
  album: 'Album',
  year: '2025',
  genre: 'Pop',
  durationSeconds: 180,
  cover: '',
  source: 'local',
  uri: '',
);

void main() {
  test('normalizes leading parentheses/quotes and keeps # last', () {
    final tracks = [
      _track('1', 'Afterglow'),
      _track('2', '(SLOWED) Starlight'),
      _track('3', '"Midnight"'),
      _track('4', '#1 Hit'),
      _track('5', '2025 Intro'),
    ];
    final index = LibraryLetterIndex.fromTracks(tracks);
    expect(index.letters, ['A', 'M', 'S', '#']);
    expect(index.firstIndexByLetter['A'], 0);
    expect(index.firstIndexByLetter['S'], 1);
    expect(index.firstIndexByLetter['M'], 2);
    expect(index.firstIndexByLetter['#'], 3);
  });

  test('fast scrubber maps the rail ends to the first and last track', () {
    expect(
      LibraryFastScrubber.indexForPosition(
        localY: 0,
        railHeight: 300,
        itemCount: 400,
      ),
      0,
    );
    expect(
      LibraryFastScrubber.indexForPosition(
        localY: 300,
        railHeight: 300,
        itemCount: 400,
      ),
      399,
    );
    expect(
      LibraryFastScrubber.indexForPosition(
        localY: 150,
        railHeight: 300,
        itemCount: 400,
      ),
      inInclusiveRange(195, 204),
    );
  });
}
