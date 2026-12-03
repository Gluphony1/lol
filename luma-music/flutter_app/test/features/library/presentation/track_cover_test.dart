import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/core/models/track.dart';
import 'package:luma_music_mobile/core/theme/luma_theme.dart';
import 'package:luma_music_mobile/features/library/presentation/track_cover.dart';

void main() {
  testWidgets('shows an offline cover placeholder without loading a URL', (
    tester,
  ) async {
    final track = Track(
      id: 'youtube-track',
      title: 'Offline track',
      artist: 'Test artist',
      album: 'Test album',
      cover: 'https://images.example/cover.jpg',
      source: 'online',
      uri: '',
      durationSeconds: 180,
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: LumaTheme.dark(),
          home: Scaffold(
            body: TrackCover(track: track, size: 64, offlineUnavailable: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('does not use a YouTube video frame as offline album art', (
    tester,
  ) async {
    final track = Track(
      id: 'AbCdEfGh123',
      title: 'Offline track',
      artist: 'Test artist',
      album: 'Test album',
      cover: 'https://i.ytimg.com/vi/AbCdEfGh123/hqdefault.jpg',
      source: 'offline',
      uri: '',
      durationSeconds: 180,
    );
    expect(track.requiresAlbumArtworkResolution, isTrue);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: LumaTheme.dark(),
          home: Scaffold(
            body: TrackCover(track: track, size: 64, offlineUnavailable: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
  });

  testWidgets('does not display a YouTube thumbnail as online album art', (
    tester,
  ) async {
    final track = Track(
      id: 'AbCdEfGh123',
      title: 'Streaming track',
      artist: 'Test artist',
      album: 'Test album',
      cover: 'https://i.ytimg.com/vi/AbCdEfGh123/hqdefault.jpg',
      source: 'online',
      uri: '',
      durationSeconds: 180,
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: LumaTheme.dark(),
          home: Scaffold(body: TrackCover(track: track, size: 64)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsNothing);
  });

  testWidgets('does not fall back to video frames when album art is missing', (
    tester,
  ) async {
    final track = Track(
      id: 'AbCdEfGh123',
      title: 'Streaming track',
      artist: 'Test artist',
      album: 'Test album',
      albumId: 'album-id',
      cover: '',
      source: 'online',
      uri: '',
      durationSeconds: 180,
    );
    expect(track.requiresAlbumArtworkResolution, isTrue);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: LumaTheme.dark(),
          home: Scaffold(body: TrackCover(track: track, size: 64)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsNothing);
  });
}
