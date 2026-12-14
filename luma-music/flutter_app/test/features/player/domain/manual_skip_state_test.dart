import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/core/models/track.dart';
import 'package:luma_music_mobile/features/player/domain/manual_skip_state.dart';

Track _track(String id) => Track(
  id: id,
  title: id,
  artist: 'Artist',
  album: 'Album',
  cover: '',
  source: 'online',
  uri: '',
  durationSeconds: 180,
);

void main() {
  test('keeps the active position while a skip is playing', () {
    final state = ManualSkipState();
    final queue = [_track('one'), _track('two'), _track('three')];

    state.schedule(queue[1], 1);
    final request = state.takePending(queue, (track) => track.id);

    expect(request?.track.id, 'two');
    expect(state.hasPending, isFalse);
    expect(state.active?.index, 1);
  });

  test('a later rapid skip replaces the pending destination', () {
    final state = ManualSkipState();
    final queue = [_track('one'), _track('two'), _track('three')];

    state.schedule(queue[1], 1);
    state.schedule(queue[2], 2);

    expect(state.takePending(queue, (track) => track.id)?.track.id, 'three');
    expect(state.active?.index, 2);
  });

  test('resolves a delayed skip against the latest queue order', () {
    final state = ManualSkipState();
    final first = _track('one');
    final second = _track('two');
    final third = _track('three');
    state.schedule(second, 1);

    final request = state.takePending([
      third,
      first,
      second,
    ], (track) => track.id);

    expect(request?.track.id, 'two');
    expect(request?.index, 2);
    expect(state.active?.index, 2);
  });

  test('cancels a delayed skip if its track left the queue', () {
    final state = ManualSkipState();
    final first = _track('one');
    final second = _track('two');
    state.schedule(second, 1);

    final request = state.takePending([first], (track) => track.id);

    expect(request, isNull);
    expect(state.hasPending, isFalse);
    expect(state.active, isNull);
  });

  test('a direct song selection clears pending and active skips', () {
    final state = ManualSkipState();
    final queue = [_track('one'), _track('two')];
    state.schedule(queue[1], 1);

    state.clear();

    expect(state.hasPending, isFalse);
    expect(state.active, isNull);
  });

  test(
    'resolves a pending skip when the queue entry switches between online and offline copy',
    () {
      final state = ManualSkipState();
      const online = Track(
        id: 'video-9',
        title: 'Track 9',
        artist: 'Artist',
        album: 'Album',
        cover: '',
        source: 'online',
        uri: '',
        durationSeconds: 180,
      );
      const offline = Track(
        id: 'video-9',
        title: 'Track 9',
        artist: 'Artist',
        album: 'Album',
        cover: '',
        source: 'offline',
        uri: '/downloads/video-9.mp3',
        durationSeconds: 180,
      );

      state.schedule(online, 0);
      final request = state.takePending(
        [offline],
        (track) =>
            '${track.source}\u001f${track.id}\u001f${track.isLocal ? track.uri : ''}',
      );

      expect(request?.track, offline);
      expect(request?.index, 0);
    },
  );
}
