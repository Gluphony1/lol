import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/core/models/track.dart';

void main() {
  Track makeTrack(String artist) => Track(
    id: 'id-1',
    title: 'Song',
    artist: artist,
    album: 'Album',
    cover: '',
    source: 'online',
    uri: '',
    durationSeconds: 180,
  );

  group('Track.displayArtist', () {
    test('strips trailing " - Topic" case-insensitively', () {
      expect(makeTrack('Rvssian - Topic').displayArtist, 'Rvssian');
      expect(makeTrack('Bad Bunny - topic').displayArtist, 'Bad Bunny');
    });

    test('preserves normal artist names', () {
      expect(makeTrack('The Weeknd').displayArtist, 'The Weeknd');
    });

    test('falls back to original artist when cleaned value is empty', () {
      expect(makeTrack(' - Topic').displayArtist, ' - Topic');
    });
  });
}
