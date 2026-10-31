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
