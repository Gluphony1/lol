import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/core/models/track.dart';
import 'package:luma_music_mobile/features/player/domain/lyric_catalog_matcher.dart';

Track _track({
  required String title,
  required String artist,
  String id = 'abcdefghijk',
  String source = 'online',
}) => Track(
  id: id,
  title: title,
  artist: artist,
  album: '',
  cover: '',
  source: source,
  uri: '',
  durationSeconds: 180,
);

void main() {
  test('matches title and the credited primary artist', () {
    final requested = _track(title: 'Into You', artist: 'Altare.alt, Eclipse');
    final candidate = _track(title: ' Into   You ', artist: 'Altare.alt');

    expect(LyricCatalogMatcher.matches(requested, candidate), isTrue);
  });

  test('rejects a same-title match based only on a secondary artist', () {
    final requested = _track(title: 'Into You', artist: 'Altare.alt, Eclipse');
    final candidate = _track(title: 'Into You', artist: 'Eclipse');

    expect(LyricCatalogMatcher.matches(requested, candidate), isFalse);
  });

  test('rejects a different title even when the primary artist matches', () {
    final requested = _track(title: 'Into You', artist: 'Altare.alt');
    final candidate = _track(title: 'Into You (Live)', artist: 'Altare.alt');

    expect(LyricCatalogMatcher.matches(requested, candidate), isFalse);
  });

  test('does not treat device tracks as catalog candidates', () {
    final requested = _track(
      title: 'Into You',
      artist: 'Altare.alt',
      id: 'local:one',
      source: 'device',
    );
    final candidate = _track(
      title: 'Into You',
      artist: 'Altare.alt',
      source: 'device',
    );

    expect(LyricCatalogMatcher.matches(requested, candidate), isFalse);
  });
}
