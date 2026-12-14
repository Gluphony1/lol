import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/features/home/domain/search_back_policy.dart';

void main() {
  group('searchQueryToReopenBeforeLeaving', () {
    test('reopens submitted results even if the anchor cleared its field', () {
      expect(
        searchQueryToReopenBeforeLeaving(
          isSearchDestination: true,
          submittedQuery: '  Little Death ',
          currentQuery: '',
        ),
        'Little Death',
      );
    });

    test('falls back to the text field when submitted state was cleared', () {
      expect(
        searchQueryToReopenBeforeLeaving(
          isSearchDestination: true,
          submittedQuery: null,
          currentQuery: '  Into You  ',
        ),
        'Into You',
      );
    });

    test('does not reopen for another destination', () {
      expect(
        searchQueryToReopenBeforeLeaving(
          isSearchDestination: false,
          submittedQuery: 'Little Death',
          currentQuery: 'Little Death',
        ),
        isNull,
      );
    });

    test('does not reopen when both query sources are empty', () {
      expect(
        searchQueryToReopenBeforeLeaving(
          isSearchDestination: true,
          submittedQuery: '  ',
          currentQuery: null,
        ),
        isNull,
      );
    });

    test('reopens the same query only once before leaving Search', () {
      expect(
        searchQueryToReopenBeforeLeaving(
          isSearchDestination: true,
          submittedQuery: null,
          currentQuery: 'Into You',
          alreadyReopenedQuery: 'into you',
        ),
        isNull,
      );
    });
  });
}
