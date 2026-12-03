import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/features/player/domain/playback_source_load_guard.dart';

void main() {
  group('PlaybackSourceLoadGuard', () {
    test('completes a ready source without cancelling it', () async {
      var cancelled = false;

      await PlaybackSourceLoadGuard.load(
        loadSource: () async {},
        cancelSource: () async => cancelled = true,
        timeout: const Duration(seconds: 1),
      );

      expect(cancelled, isFalse);
    });

    test('cancels a source that never becomes ready before timeout', () async {
      final source = Completer<void>();
      var cancelled = false;

      await expectLater(
        PlaybackSourceLoadGuard.load(
          loadSource: () => source.future,
          cancelSource: () async => cancelled = true,
          timeout: const Duration(milliseconds: 10),
        ),
        throwsA(isA<TimeoutException>()),
      );

      expect(cancelled, isTrue);
    });

    test('cancels a source that fails and preserves its error', () async {
      final failure = StateError('source unavailable');
      var cancelled = false;

      await expectLater(
        PlaybackSourceLoadGuard.load(
          loadSource: () async => throw failure,
          cancelSource: () async => cancelled = true,
          timeout: const Duration(seconds: 1),
        ),
        throwsA(same(failure)),
      );

      expect(cancelled, isTrue);
    });
  });
}
