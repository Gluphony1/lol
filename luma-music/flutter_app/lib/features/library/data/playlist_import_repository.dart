import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../../../core/models/track.dart';

class ImportedPlaylist {
  const ImportedPlaylist({
    required this.provider,
    required this.sourceType,
    required this.name,
    required this.sourceUrl,
    required this.sourceTrackCount,
    required this.checkedTrackCount,
    required this.unmatchedCount,
    required this.unmatched,
    required this.duplicateCount,
    required this.duplicates,
    required this.unavailableCount,
    required this.unavailable,
    required this.unsupportedCount,
    required this.unsupported,
    required this.unprocessedTrackCount,
    required this.accountedTrackCount,
    required this.accountingGapCount,
    required this.truncated,
    required this.tracks,
  });

  final String provider;
  final String sourceType;
  final String name;
  final String sourceUrl;
  final int sourceTrackCount;
  final int checkedTrackCount;
  final int unmatchedCount;
  final List<UnmatchedPlaylistTrack> unmatched;
  final int duplicateCount;
  final List<UnmatchedPlaylistTrack> duplicates;
  final int unavailableCount;
  final List<UnmatchedPlaylistTrack> unavailable;
  final int unsupportedCount;
  final List<UnmatchedPlaylistTrack> unsupported;
  final int unprocessedTrackCount;
  final int accountedTrackCount;
  final int accountingGapCount;
  final bool truncated;
  final List<Track> tracks;

  int get matchedCount => tracks.length;

  ImportedPlaylist copyWith({
    int? unmatchedCount,
    List<UnmatchedPlaylistTrack>? unmatched,
    int? duplicateCount,
    List<UnmatchedPlaylistTrack>? duplicates,
    List<Track>? tracks,
  }) => ImportedPlaylist(
    provider: provider,
    sourceType: sourceType,
    name: name,
    sourceUrl: sourceUrl,
    sourceTrackCount: sourceTrackCount,
    checkedTrackCount: checkedTrackCount,
    unmatchedCount: unmatchedCount ?? this.unmatchedCount,
    unmatched: unmatched ?? this.unmatched,
    duplicateCount: duplicateCount ?? this.duplicateCount,
    duplicates: duplicates ?? this.duplicates,
    unavailableCount: unavailableCount,
    unavailable: unavailable,
    unsupportedCount: unsupportedCount,
    unsupported: unsupported,
    unprocessedTrackCount: unprocessedTrackCount,
    accountedTrackCount: accountedTrackCount,
    accountingGapCount: accountingGapCount,
    truncated: truncated,
    tracks: tracks ?? this.tracks,
  );

  factory ImportedPlaylist.fromJson(Map<String, dynamic> json) {
    final tracks = (json['tracks'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Track.fromJson(Map<String, dynamic>.from(item)))
        .where((track) => track.id.isNotEmpty && track.source == 'online')
        .toList(growable: false);
    final unmatched = _playlistImportDiagnostics(json, 'unmatched');
    final duplicates = _playlistImportDiagnostics(json, 'duplicates');
    final unavailable = _playlistImportDiagnostics(json, 'unavailable');
    final unsupported = _playlistImportDiagnostics(json, 'unsupported');
    int diagnosticCount(String countKey, List<UnmatchedPlaylistTrack> items) =>
        (json[countKey] as num?)?.toInt() ?? items.length;

    final unmatchedCount = diagnosticCount('unmatchedCount', unmatched);
    final duplicateCount = diagnosticCount('duplicateCount', duplicates);
    final unavailableCount = diagnosticCount('unavailableCount', unavailable);
    final unsupportedCount = diagnosticCount('unsupportedCount', unsupported);
    final countedTracks =
        tracks.length +
        unmatchedCount +
        duplicateCount +
        unavailableCount +
        unsupportedCount;
    final checkedTrackCount =
        (json['checkedTrackCount'] as num?)?.toInt() ?? countedTracks;
    final sourceTrackCount =
        (json['sourceTrackCount'] as num?)?.toInt() ?? checkedTrackCount;
    final unprocessedTrackCount =
        (json['unprocessedTrackCount'] as num?)?.toInt() ??
        (sourceTrackCount - checkedTrackCount).clamp(0, 1 << 31).toInt();
    final accountedTrackCount =
        (json['accountedTrackCount'] as num?)?.toInt() ?? countedTracks;

    return ImportedPlaylist(
      provider: '${json['provider'] ?? ''}',
      sourceType: json['sourceType'] == 'track' ? 'track' : 'playlist',
      name: '${json['name'] ?? 'Imported playlist'}',
      sourceUrl: '${json['sourceUrl'] ?? ''}',
      sourceTrackCount: sourceTrackCount,
      checkedTrackCount: checkedTrackCount,
      unmatchedCount: unmatchedCount,
      unmatched: unmatched,
      duplicateCount: duplicateCount,
      duplicates: duplicates,
      unavailableCount: unavailableCount,
      unavailable: unavailable,
      unsupportedCount: unsupportedCount,
      unsupported: unsupported,
      unprocessedTrackCount: unprocessedTrackCount,
      accountedTrackCount: accountedTrackCount,
      accountingGapCount:
          (json['accountingGapCount'] as num?)?.toInt() ??
          (checkedTrackCount - accountedTrackCount).clamp(0, 1 << 31).toInt(),
      truncated: json['truncated'] == true || unprocessedTrackCount > 0,
      tracks: tracks,
    );
  }
}

List<UnmatchedPlaylistTrack> _playlistImportDiagnostics(
  Map<String, dynamic> json,
  String key,
) => (json[key] as List<dynamic>? ?? const [])
    .whereType<Map>()
    .map(
      (item) =>
          UnmatchedPlaylistTrack.fromJson(Map<String, dynamic>.from(item)),
    )
    .toList(growable: false);

class PlaylistImportException implements Exception {
  const PlaylistImportException(this.message);
  final String message;

  @override
  String toString() => message;
}

class PlaylistImportRepository {
  const PlaylistImportRepository(this._client, this._baseUrl);

  final http.Client _client;
  final String _baseUrl;

  /// Recognizes artist links for browsing without changing playlist import.
  static String? spotifyArtistId(String value) {
    final normalized = value.trim();
    final uri = Uri.tryParse(normalized);
    if (normalized.startsWith('spotify:artist:')) {
      final id = normalized
          .substring('spotify:artist:'.length)
          .split('?')
          .first;
      return RegExp(r'^[A-Za-z0-9]{22}$').hasMatch(id) ? id : null;
    }
    if (uri == null ||
        !{
          'open.spotify.com',
          'www.open.spotify.com',
        }.contains(uri.host.toLowerCase())) {
      return null;
    }
    final segments = [...uri.pathSegments];
    if (segments.isNotEmpty && segments.first.startsWith('intl-')) {
      segments.removeAt(0);
    }
    if (segments.length < 2 || segments.first != 'artist') return null;
    final id = segments[1];
    return RegExp(r'^[A-Za-z0-9]{22}$').hasMatch(id) ? id : null;
  }

  static bool isSpotifyImportUrl(String value) {
    final normalized = value.trim();
    final uri = Uri.tryParse(normalized);
    if (normalized.startsWith('spotify:playlist:') ||
        normalized.startsWith('spotify:track:')) {
      return true;
    }
    if (uri == null ||
        !{
          'open.spotify.com',
          'www.open.spotify.com',
        }.contains(uri.host.toLowerCase())) {
      return false;
    }
    final segments = [...uri.pathSegments];
    if (segments.isNotEmpty && segments.first.startsWith('intl-')) {
      segments.removeAt(0);
    }
    return segments.length >= 2 &&
        {'playlist', 'track'}.contains(segments.first);
  }

  static bool isYouTubeMusicTrackUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !{
          'music.youtube.com',
          'youtube.com',
          'www.youtube.com',
          'm.youtube.com',
        }.contains(uri.host.toLowerCase())) {
      return false;
    }
    return uri.path == '/watch' &&
        RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(uri.queryParameters['v'] ?? '');
  }

  static bool isYouTubeMusicImportUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !{
          'music.youtube.com',
          'youtube.com',
          'www.youtube.com',
          'm.youtube.com',
        }.contains(uri.host.toLowerCase())) {
      return false;
    }
    return (uri.queryParameters['list']?.isNotEmpty ?? false) ||
        isYouTubeMusicTrackUrl(value);
  }

  Future<ImportedPlaylist> importFromUrl(String sourceUrl) async {
    final normalizedUrl = sourceUrl.trim();
    final spotify = isSpotifyImportUrl(normalizedUrl);
    final response = await _client
        .post(
          Uri.parse('$_baseUrl/playlists/import'),
          headers: const {'content-type': 'application/json'},
          body: jsonEncode({'url': normalizedUrl}),
        )
        .timeout(const Duration(minutes: 10));
    final payload = _decode(response.bodyBytes);
    if (response.statusCode != 200) {
      final fallback = spotify
          ? 'Could not read this Spotify track or playlist.'
          : isYouTubeMusicImportUrl(normalizedUrl)
          ? 'Could not read this YouTube Music track or playlist.'
          : 'Could not import this music link.';
      throw PlaylistImportException('${payload['error'] ?? fallback}');
    }
    final imported = ImportedPlaylist.fromJson(payload);
    return imported;
  }

  /// Retries a small batch of misses against Luma's playable song catalog.
  /// Candidates must match both title and artist so a title-only guess cannot
  /// silently add the wrong recording to the imported playlist.
  Future<PlaylistImportRetryResult> retryUnmatched(
    ImportedPlaylist playlist, {
    Set<String> alreadySearched = const {},
    void Function(int completed, int total)? onProgress,
  }) async {
    final pending = playlist.unmatched
        .where((track) => track.title.trim().isNotEmpty)
        .where((track) => !alreadySearched.contains(_retryKey(track)))
        .take(50)
        .toList(growable: false);
    if (pending.isEmpty) {
      return PlaylistImportRetryResult(
        playlist: playlist,
        recoveredCount: 0,
        failedSearchCount: 0,
        attemptedKeys: const [],
      );
    }

    final results = List<Track?>.filled(pending.length, null);
    final searched = List<bool>.filled(pending.length, false);
    var nextIndex = 0;
    var completed = 0;
    var successfulSearches = 0;

    Future<void> worker() async {
      while (true) {
        final index = nextIndex++;
        if (index >= pending.length) return;
        final source = pending[index];
        try {
          var candidates = await _searchCatalog(
            '${source.title} ${source.artist}'.trim(),
          );
          successfulSearches++;
          searched[index] = true;
          var match = _bestConfidentMatch(source, candidates);
          if (match == null) {
            candidates = await _searchCatalog(source.title);
            successfulSearches++;
            match = _bestConfidentMatch(source, candidates);
          }
          results[index] = match;
        } catch (_) {
          // Other workers may still reach the catalog. Keep failed rows
          // eligible for another retry if the user chooses to try again.
        } finally {
          completed++;
          onProgress?.call(completed, pending.length);
        }
      }
    }

    await Future.wait(
      List.generate(math.min(3, pending.length).toInt(), (_) => worker()),
    );
    if (successfulSearches == 0) {
      throw const PlaylistImportException(
        "Luma's song catalog could not be reached. Check the connection and try again.",
      );
    }

    final existingIds = playlist.tracks.map((track) => track.id).toSet();
    final existingRecordings = playlist.tracks.map(_recordingKey).toSet();
    final recovered = <Track>[];
    final recoveredKeys = <String>{};
    final recoveredDuplicates = <UnmatchedPlaylistTrack>[];
    for (var index = 0; index < results.length; index++) {
      final match = results[index];
      if (match == null) continue;
      final source = pending[index];
      recoveredKeys.add(_playlistMatchKey(source));
      if (!existingIds.add(match.id) ||
          !existingRecordings.add(_recordingKey(match))) {
        recoveredDuplicates.add(
          source.copyWithReason('This recording is already in the imported playlist.'),
        );
        continue;
      }
      recovered.add(match);
    }

    final remaining = playlist.unmatched
        .where((track) => !recoveredKeys.contains(_playlistMatchKey(track)))
        .toList(growable: false);
    final failedSearchCount = searched.where((wasSearched) => !wasSearched).length;
    return PlaylistImportRetryResult(
      playlist: playlist.copyWith(
        unmatched: remaining,
        unmatchedCount: math
            .max(0, playlist.unmatchedCount - recoveredKeys.length)
            .toInt(),
        duplicates: [...playlist.duplicates, ...recoveredDuplicates].take(100).toList(),
        duplicateCount: playlist.duplicateCount + recoveredDuplicates.length,
        tracks: [...playlist.tracks, ...recovered],
      ),
      recoveredCount: recovered.length,
      failedSearchCount: failedSearchCount,
      attemptedKeys: [
        for (var index = 0; index < pending.length; index++)
          if (searched[index]) _retryKey(pending[index]),
      ],
    );
  }

  Future<List<Track>> _searchCatalog(String query) async {
    final response = await _client
        .get(
          Uri.parse('$_baseUrl/search').replace(
            queryParameters: {
              'q': query.trim().substring(
                0,
                math.min(150, query.trim().length).toInt(),
              ),
              'limit': '12',
              'entityLimit': '1',
            },
          ),
        )
        .timeout(const Duration(seconds: 20));
    final payload = _decode(response.bodyBytes);
    if (response.statusCode != 200) {
      throw PlaylistImportException(
        '${payload['error'] ?? 'Luma could not search its song catalog.'}',
      );
    }
    return (payload['tracks'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Track.fromJson(Map<String, dynamic>.from(item)))
        .where((track) => track.id.isNotEmpty && !track.isLocal)
        .toList(growable: false);
  }

  Track? _bestConfidentMatch(
    UnmatchedPlaylistTrack source,
    List<Track> candidates,
  ) {
    Track? best;
    var bestScore = 0.0;
    for (final candidate in candidates) {
      final titleScore = _textScore(source.title, candidate.title);
      final artistScore = _artistScore(source.artist, candidate.artist);
      if (titleScore < .78 || artistScore < .72) continue;
      final score = titleScore * .75 + artistScore * .25;
      if (score > bestScore) {
        best = candidate;
        bestScore = score;
      }
    }
    return best;
  }

  String _normalizedText(String value) => value
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('à', 'a')
      .replaceAll('ä', 'a')
      .replaceAll('é', 'e')
      .replaceAll('è', 'e')
      .replaceAll('ë', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ï', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ö', 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ü', 'u')
      .replaceAll('ñ', 'n')
      .replaceAll(
        RegExp(r'\s*[\(\[]?\s*(?:feat\.?|featuring|ft\.?)\s+.*$', caseSensitive: false),
        ' ',
      )
      .replaceAll(RegExp(r'\s+-\s+topic\s*$'), ' ')
      .replaceAll(
        RegExp(
          r'\s*(?:\(|\[|-|–|—)?\s*(?:official\s+)?(?:music\s+)?(?:video|audio|lyrics?(?:\s+video)?|visuali[sz]er|mv|4k|hd)\s*(?:\)|\])?\s*$',
        ),
        ' ',
      )
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');

  List<String> _words(String value) =>
      _normalizedText(value).split(' ').where((word) => word.isNotEmpty).toList();

  double _overlap(String left, String right) {
    final leftWords = _words(left);
    final rightWords = _words(right);
    if (leftWords.isEmpty || rightWords.isEmpty) return 0;
    final rightSet = rightWords.toSet();
    final shared = leftWords.where(rightSet.contains).length;
    return (2 * shared) / (leftWords.length + rightWords.length);
  }

  double _textScore(String left, String right) {
    final normalizedLeft = _normalizedText(left);
    final normalizedRight = _normalizedText(right);
    if (normalizedLeft.isEmpty || normalizedRight.isEmpty) return 0;
    if (normalizedLeft == normalizedRight) return 1;
    return _overlap(left, right);
  }

  double _artistScore(String source, String candidate) {
    final sourceArtists = source
        .split(RegExp(r'[,;&]|\bfeat(?:uring)?\.?\b|\bwith\b', caseSensitive: false))
        .where((part) => _words(part).isNotEmpty);
    final candidateArtists = candidate
        .split(RegExp(r'[,;&]|\bfeat(?:uring)?\.?\b|\bwith\b', caseSensitive: false))
        .where((part) => _words(part).isNotEmpty);
    var best = 0.0;
    for (final left in sourceArtists) {
      for (final right in candidateArtists) {
        final leftText = _normalizedText(left);
        final rightText = _normalizedText(right);
        if (leftText.isEmpty || rightText.isEmpty) continue;
        if (leftText == rightText) {
          best = 1;
          continue;
        }

        final leftWords = leftText.split(' ').toSet();
        final rightWords = rightText.split(' ').toSet();
        final sharedWords = leftWords.intersection(rightWords);
        if (sharedWords.length == 1 && sharedWords.first.length >= 5) {
          best = math.max(best, .75).toDouble();
          continue;
        }
        if (leftWords.length < 2 || rightWords.length < 2) continue;
        final shared = sharedWords.length;
        final smallerSize = math.min(leftWords.length, rightWords.length);
        final largerSize = math.max(leftWords.length, rightWords.length);
        if (shared >= 2 &&
            shared == smallerSize &&
            shared / largerSize >= .6) {
          best = math.max(best, .8).toDouble();
        }
      }
    }
    return best;
  }

  String _recordingKey(Track track) =>
      '${_normalizedText(track.title)}|${_normalizedText(track.artist)}';

  String _playlistMatchKey(UnmatchedPlaylistTrack track) =>
      '${_normalizedText(track.title)}|${_normalizedText(track.artist)}';

  String _retryKey(UnmatchedPlaylistTrack track) =>
      '${track.title.trim().toLowerCase()}|${track.artist.trim().toLowerCase()}';

  Map<String, dynamic> _decode(List<int> bytes) {
    try {
      final value = jsonDecode(utf8.decode(bytes));
      return value is Map ? Map<String, dynamic>.from(value) : const {};
    } on FormatException {
      return const {};
    }
  }
}

class PlaylistImportRetryResult {
  const PlaylistImportRetryResult({
    required this.playlist,
    required this.recoveredCount,
    required this.failedSearchCount,
    required this.attemptedKeys,
  });

  final ImportedPlaylist playlist;
  final int recoveredCount;
  final int failedSearchCount;
  final List<String> attemptedKeys;
}

class UnmatchedPlaylistTrack {
  const UnmatchedPlaylistTrack({
    required this.title,
    required this.artist,
    required this.reason,
  });

  final String title;
  final String artist;
  final String reason;

  factory UnmatchedPlaylistTrack.fromJson(Map<String, dynamic> json) =>
      UnmatchedPlaylistTrack(
        title: '${json['title'] ?? ''}'.trim(),
        artist: '${json['artist'] ?? ''}'.trim(),
        reason: '${json['reason'] ?? ''}'.trim(),
      );

  UnmatchedPlaylistTrack copyWithReason(String reason) =>
      UnmatchedPlaylistTrack(title: title, artist: artist, reason: reason);
}
