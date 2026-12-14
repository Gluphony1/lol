import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/core/models/track.dart';
import 'package:luma_music_mobile/features/player/domain/queue_track_identity.dart';

void main() {
  test('local files with the same provider ID keep distinct identities', () {
    const first = Track(
      id: 'media-42',
      title: 'First copy',
      artist: 'Artist',
      album: '',
      cover: '',
      source: 'device',
      uri: '/music/first.mp3',
      durationSeconds: 180,
    );
    const second = Track(
      id: 'media-42',
      title: 'Second copy',
      artist: 'Artist',
      album: '',
      cover: '',
      source: 'device',
      uri: '/music/second.mp3',
      durationSeconds: 180,
    );

    expect(queueTrackIdentity(first), isNot(queueTrackIdentity(second)));
  });

  test('the same local file has a stable queue identity', () {
    const first = Track(
      id: 'media-42',
      title: 'First copy',
      artist: 'Artist',
      album: '',
      cover: '',
      source: 'device',
      uri: '/music/first.mp3',
      durationSeconds: 180,
    );

    expect(queueTrackIdentity(first), queueTrackIdentity(first));
  });

  test('local playback history distinguishes files sharing a media ID', () {
    const first = Track(
      id: 'media-42',
      title: 'First copy',
      artist: 'Artist',
      album: '',
      cover: '',
      source: 'device',
      uri: '/music/first.mp3',
      durationSeconds: 180,
    );
    const second = Track(
      id: 'media-42',
      title: 'Second copy',
      artist: 'Artist',
      album: '',
      cover: '',
      source: 'device',
      uri: '/music/second.mp3',
      durationSeconds: 180,
    );

    expect(
      listeningTrackIdentity(first),
      isNot(listeningTrackIdentity(second)),
    );
    expect(playedTrackIdentity(first), isNot(playedTrackIdentity(second)));
    expect(isLocalPlayedTrackIdentity(playedTrackIdentity(first)), isTrue);
    expect(hasPlayedTrackIdentity({playedTrackIdentity(first)}, first), isTrue);
    expect(
      hasPlayedTrackIdentity({playedTrackIdentity(first)}, second),
      isFalse,
    );
  });

  test('online playback history keeps the catalog ID identity', () {
    const online = Track(
      id: 'video-42',
      title: 'Song',
      artist: 'Artist',
      album: '',
      cover: '',
      source: 'online',
      uri: '',
      durationSeconds: 180,
    );

    expect(listeningTrackIdentity(online), 'video-42');
    expect(playedTrackIdentity(online), 'video-42');
    expect(isLocalPlayedTrackIdentity(playedTrackIdentity(online)), isFalse);
  });

  test('downloaded copies share history identity with their online track', () {
    const online = Track(
      id: 'video-42',
      title: 'Song',
      artist: 'Artist',
      album: '',
      cover: '',
      source: 'online',
      uri: '',
      durationSeconds: 180,
    );
    const downloaded = Track(
      id: 'video-42',
      title: 'Song',
      artist: 'Artist',
      album: '',
      cover: '',
      source: 'offline',
      uri: '/downloads/video-42.mp3',
      durationSeconds: 180,
    );

    expect(listeningTrackIdentity(downloaded), listeningTrackIdentity(online));
  });
}
