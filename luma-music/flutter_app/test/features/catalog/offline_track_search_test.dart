import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/core/models/track.dart';
import 'package:luma_music_mobile/features/catalog/domain/offline_track_search.dart';

Track _track({
  required String id,
  required String title,
  required String artist,
  String album = '',
  String source = 'offline',
  String uri = '',
}) => Track(
  id: id,
  title: title,
  artist: artist,
  album: album,
  cover: '',
  source: source,
  uri: uri,
  durationSeconds: 180,
);

void main() {
  test('matches every query token across title, artist, and album', () {
    final track = _track(
      id: 'one',
      title: 'A Little Death',
      artist: 'The Neighbourhood',
      album: 'I Love You.',
    );

    final matches = OfflineTrackSearch.search(
      query: 'DEATH neighbourhood',
      candidates: [track],
    );

    expect(matches, [track]);
  });

  test('excludes remote tracks from offline results', () {
    final remote = _track(
      id: 'abcdefghijk',
      title: 'A Little Death',
      artist: 'The Neighbourhood',
      source: 'online',
    );

    expect(
      OfflineTrackSearch.search(query: 'little death', candidates: [remote]),
      isEmpty,
    );
  });

  test('deduplicates the same local file but keeps another source', () {
    final download = _track(
      id: 'same-id',
      title: 'Song',
      artist: 'Artist',
      source: 'offline',
      uri: '/music/song.mp3',
    );
    final duplicateDownload = _track(
      id: 'same-id',
      title: 'Song copy',
      artist: 'Artist',
      source: 'offline',
      uri: '/music/song.mp3',
    );
    final deviceFile = _track(
      id: 'same-id',
      title: 'Song',
      artist: 'Artist',
      source: 'device',
      uri: '/device/song.mp3',
    );

    final matches = OfflineTrackSearch.search(
      query: 'song artist',
      candidates: [download, duplicateDownload, deviceFile],
    );

    expect(matches, [download, deviceFile]);
  });

  test('honors the requested result limit and empty queries', () {
    final tracks = List.generate(
      4,
      (index) => _track(id: '$index', title: 'Song $index', artist: 'Artist'),
    );

    expect(
      OfflineTrackSearch.search(query: 'song', candidates: tracks, limit: 2),
      tracks.take(2),
    );
    expect(OfflineTrackSearch.search(query: '  ', candidates: tracks), isEmpty);
  });
}
