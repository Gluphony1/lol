import 'dart:async';

import 'search_result.dart';

/// Resolves a bounded fallback for full search after the catalog request fails.
///
/// Typeahead suggestions can still arrive later and update the active search;
/// this wait only prevents the local fallback from being held behind a slow
/// suggestions request.
Future<SearchBundle?> resolveSearchFallback({
  required SearchBundle? cached,
  required Future<SearchBundle>? pending,
  Duration wait = const Duration(milliseconds: 900),
}) async {
  if (cached != null) return cached;
  if (pending == null) return null;
  try {
    return await pending.timeout(wait);
  } on TimeoutException {
    return null;
  } catch (_) {
    return null;
  }
}
