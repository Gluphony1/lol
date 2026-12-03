import 'dart:async';

/// Bounds audio source preparation and always releases a failed player load.
abstract final class PlaybackSourceLoadGuard {
  static const _cancelTimeout = Duration(seconds: 3);

  static Future<void> load({
    required Future<void> Function() loadSource,
    required Future<void> Function() cancelSource,
    required Duration timeout,
  }) async {
    try {
      await loadSource().timeout(timeout);
    } on TimeoutException {
      await _cancel(cancelSource);
      throw TimeoutException(
        'Audio source did not become ready in time.',
        timeout,
      );
    } catch (_) {
      await _cancel(cancelSource);
      rethrow;
    }
  }

  static Future<void> _cancel(Future<void> Function() cancelSource) async {
    try {
      await cancelSource().timeout(_cancelTimeout);
    } catch (_) {
      // A failed or stale source must not keep playback requests blocked.
    }
  }
}
