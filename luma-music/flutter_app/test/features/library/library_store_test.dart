import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:luma_music_mobile/core/models/track.dart';
import 'package:luma_music_mobile/features/library/data/library_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('offline queue and active index survive a local reload', () async {
    final store = LibraryStore();
    final previous = _offlineTrack('previous');
    final current = _offlineTrack('current');
    final next = _offlineTrack('next');

    await store.save(
      liked: const [],
      recent: [current],
      playlists: const [],
      queue: [previous, current, next],
      queueIndex: 1,
      current: current,
      profileId: 'listener-profile',
    );

    final restored = await store.load(profileId: 'listener-profile');
    expect(restored.queue.map((track) => track.id), [
      'previous',
      'current',
      'next',
    ]);
    expect(restored.current?.id, 'current');
    expect(restored.queueIndex, 1);
    expect(restored.queue.last.uri, '/app/luma-downloads/next.mp3');
  });

  test(
    'an explicitly cleared queue stays empty per listener profile',
    () async {
      final store = LibraryStore();
      final current = _offlineTrack('current');

      await store.save(
        liked: const [],
        recent: [current],
        playlists: const [],
        queue: const [],
        queueIndex: -1,
        queueManuallyCleared: true,
        current: current,
        profileId: 'listener-one',
      );

      final restored = await store.load(profileId: 'listener-one');
      final otherProfile = await store.load(profileId: 'listener-two');
      expect(restored.queue, isEmpty);
      expect(restored.queueManuallyCleared, isTrue);
      expect(otherProfile.queueManuallyCleared, isFalse);
    },
  );

  test(
    'cleared upcoming tracks keep the current track without refilling',
    () async {
      final store = LibraryStore();
      final current = _offlineTrack('current');

      await store.save(
        liked: const [],
        recent: [current],
        playlists: const [],
        queue: [current],
        queueIndex: 0,
        queueManuallyCleared: true,
        current: current,
        profileId: 'listener-profile',
      );

      final restored = await store.load(profileId: 'listener-profile');
      expect(restored.queue.map((track) => track.id), ['current']);
      expect(restored.current?.id, 'current');
      expect(restored.queueManuallyCleared, isTrue);

      await store.save(
        liked: const [],
        recent: [current],
        playlists: const [],
        queue: [current, _offlineTrack('new-choice')],
        queueIndex: 0,
        queueManuallyCleared: false,
        current: current,
        profileId: 'listener-profile',
      );

      final restarted = await store.load(profileId: 'listener-profile');
      expect(restarted.queue.map((track) => track.id), [
        'current',
        'new-choice',
      ]);
      expect(restarted.queueManuallyCleared, isFalse);
    },
  );

  test(
    'dismissed queue recommendations persist per listener profile',
    () async {
      final store = LibraryStore();
      final dismissedAt = DateTime.now().millisecondsSinceEpoch;

      await store.save(
        liked: const [],
        recent: const [],
        playlists: const [],
        dismissedRecommendationAt: {'popped-track': dismissedAt},
        profileId: 'listener-one',
      );

      final restored = await store.load(profileId: 'listener-one');
      final otherProfile = await store.load(profileId: 'listener-two');
      expect(restored.dismissedRecommendationAt, {'popped-track': dismissedAt});
      expect(otherProfile.dismissedRecommendationAt, isEmpty);
    },
  );
}

Track _offlineTrack(String id) => Track(
  id: id,
  title: id,
  artist: 'Test artist',
  album: '',
  cover: '',
  source: 'offline',
  uri: '/app/luma-downloads/$id.mp3',
  durationSeconds: 180,
);
