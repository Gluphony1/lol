/// Returns the query whose suggestions should be restored before leaving
/// Search. The submitted query is preferred, but the text field is a safe
/// fallback if SearchAnchor clears the submitted-state marker during a route
/// transition.
String? searchQueryToReopenBeforeLeaving({
  required bool isSearchDestination,
  required String? submittedQuery,
  required String? currentQuery,
  String? alreadyReopenedQuery,
}) {
  if (!isSearchDestination) return null;
  final alreadyReopened = alreadyReopenedQuery?.trim().toLowerCase();
  for (final value in [submittedQuery, currentQuery]) {
    final query = value?.trim();
    if (query != null &&
        query.isNotEmpty &&
        (alreadyReopened == null || query.toLowerCase() != alreadyReopened)) {
      return query;
    }
  }
  return null;
}
