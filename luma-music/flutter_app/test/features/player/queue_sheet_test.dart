import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/core/models/track.dart';
import 'package:luma_music_mobile/core/theme/luma_theme.dart';
import 'package:luma_music_mobile/features/player/domain/queue_track_identity.dart';
import 'package:luma_music_mobile/features/player/presentation/queue_sheet.dart';

void main() {
  testWidgets('queue keeps local copies with a shared media ID distinct', (
    tester,
  ) async {
    const current = Track(
      id: 'current-track',
      title: 'Playing now',
      artist: 'Artist',
      album: '',
      cover: '',
      source: 'online',
      uri: '',
      durationSeconds: 180,
    );
    const firstCopy = Track(
      id: 'media-42',
      title: 'First copy',
      artist: 'Artist',
      album: '',
      cover: '',
      source: 'device',
      uri: '/music/first.mp3',
      durationSeconds: 180,
    );
    const secondCopy = Track(
      id: 'media-42',
      title: 'Second copy',
      artist: 'Artist',
      album: '',
      cover: '',
      source: 'device',
      uri: '/music/second.mp3',
      durationSeconds: 180,
    );
    final snapshot = ValueNotifier(
      const QueueSnapshot(
        current: current,
        queue: [current, firstCopy],
        currentIndex: 0,
        recent: [],
      ),
    );
    addTearDown(snapshot.dispose);
    Track? selected;

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: LumaTheme.dark(),
          home: Scaffold(
            body: QueueSheet(
              snapshot: snapshot,
              onPlay: (track) => selected = track,
              onReorder: (_, _) {},
              onRemove: (_) {},
              onClear: () {},
              onShuffle: () {},
              onLoadMore: () async => [secondCopy],
              onSaveAsPlaylist: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add more'));
    await tester.pumpAndSettle();

    expect(find.text('First copy'), findsOneWidget);
    expect(find.text('Second copy'), findsOneWidget);
    expect(
      find.byKey(ValueKey('row-${queueTrackIdentity(firstCopy)}')),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey('row-${queueTrackIdentity(secondCopy)}')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(ValueKey('row-${queueTrackIdentity(secondCopy)}')),
    );
    await tester.pumpAndSettle();
    expect(selected, same(secondCopy));
  });
}
