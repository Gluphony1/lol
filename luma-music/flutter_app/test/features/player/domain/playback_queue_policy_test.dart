import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/core/models/track.dart';
import 'package:luma_music_mobile/features/player/domain/playback_queue_policy.dart';

void main() {
  const likedA = Track(
    id: 'liked-a',
    title: 'Liked A',
    artist: 'Artist',
    album: '',
    cover: '',
    source: 'online',
    uri: '',
    durationSeconds: 180,
  );
  const likedB = Track(
    id: 'liked-b',
    title: 'Liked B',
    artist: 'Artist',
    album: '',
    cover: '',
    source: 'online',
    uri: '',
    durationSeconds: 180,
  );
  const suggestion = Track(
    id: 'suggestion',
    title: 'Suggestion',
    artist: 'Artist',
    album: '',
    cover: '',
    source: 'online',
    uri: '',
    durationSeconds: 180,
  );
  const local = Track(
    id: 'local:device-a',
    title: 'Local',
    artist: 'Artist',
    album: '',
    cover: '',
    source: 'device',
    uri: '/music/local.mp3',
    durationSeconds: 180,
  );

  String key(Track track) => '${track.source}:${track.id}:${track.uri}';

  test('a queue clear invalidates a refill already in flight', () {
    expect(
      PlaybackQueuePolicy.mayCommitRefill(
        requestRevision: 4,
        currentRevision: 5,
        queueManuallyCleared: true,
        explicitQueueRequest: false,
      ),
      isFalse,
    );
  });

  test('an explicit request after a clear can start a fresh queue', () {
    expect(
      PlaybackQueuePolicy.mayCommitRefill(
        requestRevision: 5,
        currentRevision: 5,
        queueManuallyCleared: true,
        explicitQueueRequest: true,
      ),
      isTrue,
    );
  });

  test('a later clear also cancels an explicit refill already in flight', () {
    expect(
      PlaybackQueuePolicy.mayCommitRefill(
        requestRevision: 5,
        currentRevision: 6,
        queueManuallyCleared: true,
        explicitQueueRequest: true,
      ),
      isFalse,
    );
  });

  test('a new track selection invalidates an older refill request', () {
    expect(
      PlaybackQueuePolicy.mayCommitRefill(
        requestRevision: 5,
        currentRevision: 6,
        queueManuallyCleared: false,
        explicitQueueRequest: true,
      ),
      isFalse,
    );
  });

  test('ordinary refills cannot undo a queue clear', () {
    expect(
      PlaybackQueuePolicy.mayCommitRefill(
        requestRevision: 5,
        currentRevision: 5,
        queueManuallyCleared: true,
        explicitQueueRequest: false,
      ),
      isFalse,
    );
  });

  test('selection from Liked preserves the collection order', () {
    final queue = PlaybackQueuePolicy.forSelection(
      selectedTrack: likedB,
      providedQueue: const [likedA, likedB],
      discoveryCandidates: const [suggestion],
      fromLikedCollection: true,
      trackKey: key,
      likedQueueLimit: 100,
      discoveryQueueLimit: 20,
    );

    expect(queue, [likedA, likedB]);
  });

  test('deep Liked selection keeps following songs inside the queue cap', () {
    final tracks = List.generate(
      1200,
      (index) => Track(
        id: 'liked-$index',
        title: 'Liked $index',
        artist: 'Artist',
        album: '',
        cover: '',
        source: 'online',
        uri: '',
        durationSeconds: 180,
      ),
    );
    final selectedTrack = tracks[1100];

    final queue = PlaybackQueuePolicy.forSelection(
      selectedTrack: selectedTrack,
      providedQueue: tracks,
      discoveryCandidates: const [],
      fromLikedCollection: true,
      trackKey: key,
      likedQueueLimit: 1000,
      discoveryQueueLimit: 150,
    );

    expect(queue, hasLength(1000));
    final selectedIndex = queue.indexWhere(
      (track) => key(track) == key(selectedTrack),
    );
    expect(selectedIndex, greaterThanOrEqualTo(0));
    expect(queue[selectedIndex + 1], tracks[1101]);
    expect(queue.last, tracks.last);
  });

  test('local selection does not borrow the online discovery queue', () {
    final queue = PlaybackQueuePolicy.forSelection(
      selectedTrack: local,
      providedQueue: const [local],
      discoveryCandidates: const [suggestion],
      fromLikedCollection: false,
      trackKey: key,
      likedQueueLimit: 100,
      discoveryQueueLimit: 20,
    );

    expect(queue, [local]);
  });

  test('deep local selection keeps its next songs inside the queue cap', () {
    final tracks = List.generate(
      1200,
      (index) => Track(
        id: 'local:device-$index',
        title: 'Local $index',
        artist: 'Artist',
        album: '',
        cover: '',
        source: 'device',
        uri: '/music/$index.mp3',
        durationSeconds: 180,
      ),
    );
    final selectedTrack = tracks[1100];

    final queue = PlaybackQueuePolicy.forSelection(
      selectedTrack: selectedTrack,
      providedQueue: tracks,
      discoveryCandidates: const [suggestion],
      fromLikedCollection: false,
      trackKey: key,
      likedQueueLimit: 1000,
      discoveryQueueLimit: 150,
    );

    expect(queue, hasLength(1000));
    final selectedIndex = queue.indexWhere(
      (track) => key(track) == key(selectedTrack),
    );
    expect(selectedIndex, greaterThanOrEqualTo(0));
    expect(queue[selectedIndex + 1], tracks[1101]);
    expect(queue.last, tracks.last);
    expect(queue.every((track) => track.source == 'device'), isTrue);
  });

  test('online selection drops local candidates and duplicate tracks', () {
    final queue = PlaybackQueuePolicy.forSelection(
      selectedTrack: likedA,
      providedQueue: const [local, likedB],
      discoveryCandidates: const [local, suggestion, suggestion, likedA],
      fromLikedCollection: false,
      trackKey: key,
      likedQueueLimit: 100,
      discoveryQueueLimit: 20,
    );

    expect(queue, [likedA, suggestion]);
    expect(queue.every((track) => !track.isLocal), isTrue);
  });

  test('queue size respects the source-specific limit', () {
    final candidates = List.generate(
      5,
      (index) => Track(
        id: 'online-$index',
        title: 'Online $index',
        artist: 'Artist',
        album: '',
        cover: '',
        source: 'online',
        uri: '',
        durationSeconds: 180,
      ),
    );
    final queue = PlaybackQueuePolicy.forSelection(
      selectedTrack: candidates.first,
      providedQueue: const [],
      discoveryCandidates: candidates,
      fromLikedCollection: false,
      trackKey: key,
      likedQueueLimit: 100,
      discoveryQueueLimit: 3,
    );

    expect(queue, hasLength(3));
    expect(queue.first, candidates.first);
  });

  test('bounded queue keeps a deep selection and its following songs', () {
    final tracks = List.generate(
      1200,
      (index) => Track(
        id: 'track-$index',
        title: 'Track $index',
        artist: 'Artist',
        album: '',
        cover: '',
        source: 'online',
        uri: '',
        durationSeconds: 180,
      ),
    );

    final queue = PlaybackQueuePolicy.keepSelectionInWindow(
      tracks: tracks,
      selectedIndex: 1100,
      maximumLength: 150,
    );

    expect(queue, hasLength(150));
    expect(queue[queue.indexOf(tracks[1100])], tracks[1100]);
    expect(queue[queue.indexOf(tracks[1100]) + 1], tracks[1101]);
    expect(queue.last, tracks.last);
  });

  test('bounded queue starts at the beginning for a first-page selection', () {
    final tracks = List.generate(
      12,
      (index) => Track(
        id: 'track-$index',
        title: 'Track $index',
        artist: 'Artist',
        album: '',
        cover: '',
        source: 'online',
        uri: '',
        durationSeconds: 180,
      ),
    );

    expect(
      PlaybackQueuePolicy.keepSelectionInWindow(
        tracks: tracks,
        selectedIndex: 0,
        maximumLength: 5,
      ),
      tracks.take(5),
    );
  });
}
