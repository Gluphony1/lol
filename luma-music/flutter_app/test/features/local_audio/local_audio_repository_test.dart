import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/core/models/track.dart';
import 'package:luma_music_mobile/features/local_audio/data/local_audio_repository.dart';

Track localTrack({
  required String id,
  required String uri,
  String title = 'Fixture song',
}) => Track(
  id: id,
  title: title,
  artist: 'Fixture artist',
  album: 'Fixture album',
  cover: '',
  source: 'device',
  uri: uri,
  durationSeconds: 65,
);

void main() {
  test('merges MediaStore and picker references to the same audio file', () {
    final mediaStore = localTrack(
      id: 'local:42',
      uri: 'content://media/external/audio/media/42',
    );
    final picked = localTrack(
      id: 'local:file:abc123',
      uri: 'content://documents/document/primary%3AMusic%2FFixture.mp3',
    );

    final tracks = LocalAudioRepository.merge([mediaStore], [picked]);

    expect(tracks, [mediaStore]);
  });

  test('keeps distinct songs even when they share artist and album', () {
    final first = localTrack(id: 'local:42', uri: 'content://media/42');
    final second = localTrack(
      id: 'local:43',
      uri: 'content://media/43',
      title: 'Another song',
    );

    final tracks = LocalAudioRepository.merge([first], [second]);

    expect(tracks, [first, second]);
  });

  test(
    'deduplicates provider references with unknown artist and duration drift',
    () {
      final mediaStore = localTrack(id: 'local:42', uri: 'content://media/42');
      final picked = Track(
        id: 'local:file:abc123',
        title: ' Fixture   song ',
        artist: 'Artista desconocido',
        album: '',
        cover: '',
        source: 'device',
        uri: 'content://documents/fixture',
        durationSeconds: 67,
      );

      expect(LocalAudioRepository.merge([mediaStore], [picked]), [mediaStore]);
    },
  );

  test('does not merge same-title songs with different known artists', () {
    final first = localTrack(id: 'local:42', uri: 'content://media/42');
    final second = Track(
      id: 'local:43',
      title: first.title,
      artist: 'Another artist',
      album: first.album,
      cover: '',
      source: 'device',
      uri: 'content://media/43',
      durationSeconds: first.durationSeconds,
    );

    expect(LocalAudioRepository.merge([first], [second]), [first, second]);
  });

  test(
    'keeps a large device library while deduplicating by indexed metadata',
    () {
      final library = List.generate(
        1500,
        (index) => localTrack(
          id: 'local:$index',
          uri: 'content://media/$index',
          title: 'Track $index',
        ),
      );
      final secondProviderCopy = localTrack(
        id: 'local:picker-copy',
        uri: 'content://documents/track-750',
        title: ' Track   750 ',
      );

      final merged = LocalAudioRepository.merge(library, [secondProviderCopy]);

      expect(merged, hasLength(1500));
      expect(merged[750], library[750]);
    },
  );
}
