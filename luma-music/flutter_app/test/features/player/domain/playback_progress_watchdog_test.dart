import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/features/player/domain/playback_progress_watchdog.dart';

void main() {
  group('PlaybackProgressWatchdog', () {
    const interval = Duration(seconds: 3);

    test('only reports a stall after the position remains unchanged', () {
      final watchdog = PlaybackProgressWatchdog(
        timeout: const Duration(seconds: 9),
      );

      expect(
        watchdog.sample(
          position: Duration.zero,
          isPlaybackRequested: true,
          sampleInterval: interval,
        ),
        isFalse,
      );
      expect(
        watchdog.sample(
          position: Duration.zero,
          isPlaybackRequested: true,
          sampleInterval: interval,
        ),
        isFalse,
      );
      expect(
        watchdog.sample(
          position: Duration.zero,
          isPlaybackRequested: true,
          sampleInterval: interval,
        ),
        isFalse,
      );
      expect(
        watchdog.sample(
          position: Duration.zero,
          isPlaybackRequested: true,
          sampleInterval: interval,
        ),
        isTrue,
      );
    });

    test('resets the stall counter when playback advances', () {
      final watchdog = PlaybackProgressWatchdog(
        timeout: const Duration(seconds: 6),
      );
      watchdog.sample(
        position: Duration.zero,
        isPlaybackRequested: true,
        sampleInterval: interval,
      );
      watchdog.sample(
        position: Duration.zero,
        isPlaybackRequested: true,
        sampleInterval: interval,
      );

      expect(
        watchdog.sample(
          position: const Duration(seconds: 1),
          isPlaybackRequested: true,
          sampleInterval: interval,
        ),
        isFalse,
      );
      expect(
        watchdog.sample(
          position: const Duration(seconds: 1),
          isPlaybackRequested: true,
          sampleInterval: interval,
        ),
        isFalse,
      );
      expect(
        watchdog.sample(
          position: const Duration(seconds: 1),
          isPlaybackRequested: true,
          sampleInterval: interval,
        ),
        isTrue,
      );
    });

    test('does not count time while paused', () {
      final watchdog = PlaybackProgressWatchdog(
        timeout: const Duration(seconds: 6),
      );
      watchdog.sample(
        position: Duration.zero,
        isPlaybackRequested: true,
        sampleInterval: interval,
      );
      expect(
        watchdog.sample(
          position: Duration.zero,
          isPlaybackRequested: false,
          sampleInterval: const Duration(minutes: 1),
        ),
        isFalse,
      );
      expect(
        watchdog.sample(
          position: Duration.zero,
          isPlaybackRequested: true,
          sampleInterval: interval,
        ),
        isFalse,
      );
    });

    test('accepts backward movement after a manual seek', () {
      final watchdog = PlaybackProgressWatchdog(
        timeout: const Duration(seconds: 6),
      );
      watchdog.sample(
        position: const Duration(seconds: 10),
        isPlaybackRequested: true,
        sampleInterval: interval,
      );
      watchdog.sample(
        position: const Duration(seconds: 10),
        isPlaybackRequested: true,
        sampleInterval: interval,
      );

      expect(
        watchdog.sample(
          position: const Duration(seconds: 2),
          isPlaybackRequested: true,
          sampleInterval: interval,
        ),
        isFalse,
      );
    });
  });
}
