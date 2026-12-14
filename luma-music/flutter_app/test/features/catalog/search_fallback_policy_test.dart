import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/features/catalog/domain/search_fallback_policy.dart';
import 'package:luma_music_mobile/features/catalog/domain/search_result.dart';

void main() {
  const empty = SearchBundle(tracks: [], artists: [], albums: []);

  group('resolveSearchFallback', () {
    test(
      'uses cached results without waiting for an in-flight request',
      () async {
        final pending = Completer<SearchBundle>();

        expect(
          await resolveSearchFallback(
            cached: empty,
            pending: pending.future,
            wait: const Duration(seconds: 1),
          ),
          same(empty),
        );

        pending.complete(empty);
      },
    );

    test('returns suggestions that arrive within the short wait', () async {
      expect(
        await resolveSearchFallback(
          cached: null,
          pending: Future<SearchBundle>.value(empty),
        ),
        same(empty),
      );
    });

    test('releases search when suggestions are slower than the wait', () async {
      final pending = Completer<SearchBundle>();

      expect(
        await resolveSearchFallback(
          cached: null,
          pending: pending.future,
          wait: const Duration(milliseconds: 10),
        ),
        isNull,
      );

      pending.complete(empty);
    });

    test('treats suggestion errors as an unavailable fallback', () async {
      expect(
        await resolveSearchFallback(
          cached: null,
          pending: Future<SearchBundle>.error(StateError('offline')),
        ),
        isNull,
      );
    });

    test(
      'returns null when neither cached nor pending results exist',
      () async {
        expect(
          await resolveSearchFallback(cached: null, pending: null),
          isNull,
        );
      },
    );
  });
}
