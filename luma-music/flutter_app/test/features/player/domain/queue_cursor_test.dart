import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/core/models/track.dart';
import 'package:luma_music_mobile/features/player/domain/queue_cursor.dart';

Track _track(String id, {String source = 'online', String uri = ''}) => Track(
  id: id,
  title: id,
  artist: 'Artist',
  album: 'Album',
  cover: '',
  source: source,
  uri: uri,
  durationSeconds: 180,
);

String _trackKey(Track track) =>
    '${track.source}\u001f${track.id}\u001f${track.isLocal ? track.uri : ''}';

void main() {
  final first = _track('first');
  final second = _track('second');

  test('finds the playing track even when the remembered cursor is stale', () {
    expect(
      QueueCursor.resolveIndex(
        queue: [first, second],
        rememberedIndex: 0,
        currentTrack: second,
        trackKey: _trackKey,
      ),
      1,
    );
  });

  test('does not use a stale cursor when the playing track left the queue', () {
    expect(
      QueueCursor.resolveIndex(
        queue: [first, second],
        rememberedIndex: 1,
        currentTrack: _track('removed'),
        trackKey: _trackKey,
      ),
      -1,
    );
  });

  test('re-resolves the active track after a local queue is compacted', () {
    final previous = _track('previous', source: 'offline');
    final current = _track('current', source: 'offline');
    final next = _track('next', source: 'offline');

    expect(
      QueueCursor.resolveIndex(
        queue: [previous, current, next],
        rememberedIndex: 149,
        currentTrack: current,
        trackKey: _trackKey,
      ),
      1,
    );
  });

  test('returns no position for an empty queue', () {
    expect(
      QueueCursor.resolveIndex(
        queue: const [],
        rememberedIndex: 0,
        currentTrack: second,
        trackKey: _trackKey,
      ),
      -1,
    );
  });

  test('keeps a clamped saved position when there is no active track', () {
    expect(
      QueueCursor.resolveIndex(
        queue: [first, second],
        rememberedIndex: 20,
        trackKey: _trackKey,
      ),
      1,
    );
  });

  test(
    'distinguishes local files that share an id but have different paths',
    () {
      final firstCopy = _track(
        'local:1',
        source: 'device',
        uri: '/music/a.mp3',
      );
      final secondCopy = _track(
        'local:1',
        source: 'device',
        uri: '/music/b.mp3',
      );

      expect(
        QueueCursor.resolveIndex(
          queue: [firstCopy, secondCopy],
          rememberedIndex: 0,
          currentTrack: secondCopy,
          trackKey: _trackKey,
        ),
        1,
      );
    },
  );

  test(
    'resolves an offline-downloaded copy against its online catalog queue entry',
    () {
      final onlineFirst = _track('video-1', source: 'online');
      final onlineSecond = _track('video-2', source: 'online');
      final offlineSecond = _track(
        'video-2',
        source: 'offline',
        uri: '/downloads/video-2.mp3',
      );

      expect(
        QueueCursor.resolveIndex(
          queue: [onlineFirst, onlineSecond],
          rememberedIndex: 0,
          currentTrack: offlineSecond,
          trackKey: _trackKey,
        ),
        1,
      );
      expect(
        QueueCursor.resolveIndex(
          queue: [onlineFirst, offlineSecond],
          rememberedIndex: 0,
          currentTrack: onlineSecond,
          trackKey: _trackKey,
        ),
        1,
      );
    },
  );
}
