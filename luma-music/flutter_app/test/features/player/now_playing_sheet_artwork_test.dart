import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/core/models/lyric_line.dart';
import 'package:luma_music_mobile/core/models/track.dart';
import 'package:luma_music_mobile/core/theme/luma_theme.dart';
import 'package:luma_music_mobile/features/library/presentation/track_cover.dart';
import 'package:luma_music_mobile/features/player/presentation/now_playing_sheet.dart';

void main() {
  testWidgets('video thumbnail artwork does not create a colored backdrop', (
    tester,
  ) async {
    final videoTrack = Track(
      id: 'aBcDeFgHiJk',
      title: 'First of the Year',
      artist: 'Skrillex',
      album: '',
      cover: 'https://i.ytimg.com/vi/aBcDeFgHiJk/hqdefault.jpg',
      source: 'online',
      uri: '',
      durationSeconds: 180,
    );

    await tester.pumpWidget(_playerApp(videoTrack));
    await tester.pump();

    expect(find.byType(ImageFiltered), findsNothing);
    expect(find.byType(TrackCover), findsOneWidget);
  });

  testWidgets('catalog artwork keeps its configured player backdrop', (
    tester,
  ) async {
    final catalogTrack = Track(
      id: 'aBcDeFgHiJk',
      title: 'Catalog track',
      artist: 'Test artist',
      album: 'Test album',
      albumId: 'MPREb_example',
      cover: 'https://lh3.googleusercontent.com/cover=w400-h400-l90-rj',
      source: 'online',
      uri: '',
      durationSeconds: 180,
    );

    await tester.pumpWidget(_playerApp(catalogTrack));
    await tester.pump();

    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).gradient is LinearGradient,
      ),
      findsOneWidget,
    );
    expect(find.byType(TrackCover), findsOneWidget);
  });

  testWidgets('offline lyrics explain the limitation without retry action', (
    tester,
  ) async {
    final track = Track(
      id: 'offline-track',
      title: 'Downloaded track',
      artist: 'Test artist',
      album: 'Test album',
      cover: '',
      source: 'offline',
      uri: '',
      durationSeconds: 180,
    );

    await tester.pumpWidget(
      _playerApp(
        track,
        initialLyrics: true,
        lyricsError: 'Lyrics are not available for this track.',
        offline: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('not available offline'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('timed lyric highlight follows the dedicated position stream', (
    tester,
  ) async {
    final positions = StreamController<Duration>.broadcast(sync: true);
    addTearDown(positions.close);
    final track = Track(
      id: 'lyric-track',
      title: 'Timed track',
      artist: 'Test artist',
      album: 'Test album',
      cover: '',
      source: 'online',
      uri: '',
      durationSeconds: 180,
    );

    await tester.pumpWidget(
      _playerApp(
        track,
        initialLyrics: true,
        lyrics: const [
          LyricLine(start: Duration.zero, text: 'First line'),
          LyricLine(start: Duration(seconds: 1), text: 'Second line'),
        ],
        lyricsPositions: positions.stream,
      ),
    );
    await tester.pumpAndSettle();

    expect(_lyricStyle(tester, 'First line').fontWeight, FontWeight.w700);
    expect(_lyricStyle(tester, 'Second line').fontWeight, FontWeight.w500);

    positions.add(const Duration(seconds: 1));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(_lyricStyle(tester, 'First line').fontWeight, FontWeight.w500);
    expect(_lyricStyle(tester, 'Second line').fontWeight, FontWeight.w700);
  });
}

Widget _playerApp(
  Track track, {
  bool initialLyrics = false,
  String? lyricsError,
  bool offline = false,
  List<LyricLine> lyrics = const [],
  Stream<Duration> lyricsPositions = const Stream<Duration>.empty(),
}) {
  final uiStateChanges = ValueNotifier(0);
  return ProviderScope(
    child: MaterialApp(
      theme: LumaTheme.dark(),
      home: NowPlayingSheet(
        playbackChanges: const Stream<void>.empty(),
        positionStream: const Stream<Duration>.empty(),
        lyricsPositionStream: lyricsPositions,
        duration: () => const Duration(minutes: 3),
        playing: () => false,
        onTogglePlayback: () async {},
        onSeek: (_) {},
        track: () => track,
        liked: () => false,
        onLike: (_) {},
        onOpenArtist: (_) {},
        onPrevious: () {},
        onNext: () {},
        shuffle: () => false,
        repeat: () => false,
        onShuffle: () {},
        onRepeat: () {},
        djMix: () => false,
        onToggleDjMix: () {},
        onOpenQueue: () async {},
        onOpenListenTogether: () async {},
        queueCount: () => 0,
        lyrics: () => lyrics,
        lyricsLoading: () => false,
        lyricsError: () => lyricsError,
        loadLyrics: () async {},
        retryLyrics: () async {},
        offline: () => offline,
        onMore: () {},
        seekBarStyle: () => SeekBarStyle.line,
        uiStateChanges: uiStateChanges,
        initialLyrics: initialLyrics,
      ),
    ),
  );
}

TextStyle _lyricStyle(WidgetTester tester, String line) {
  final styleFinder = find
      .ancestor(
        of: find.text(line),
        matching: find.byType(AnimatedDefaultTextStyle),
      )
      .first;
  return tester.widget<AnimatedDefaultTextStyle>(styleFinder).style;
}
