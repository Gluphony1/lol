import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/models/track.dart';
import '../../../core/models/playlist.dart';

class LibraryStore {
  static const _likedKey = 'luma-flutter-liked';
  static const _removedLikedKey = 'luma-flutter-removed-liked';
  static const _likedChangesKey = 'luma-flutter-liked-changes';
  static const _recentKey = 'luma-flutter-recent';
  static const _recentSearchesKey = 'luma-flutter-recent-searches';
  static const _volumeKey = 'luma-flutter-volume';
  static const _playlistsKey = 'luma-flutter-playlists';
  static const _removedPlaylistsKey = 'luma-flutter-removed-playlists';
  static const _historyKey = 'luma-flutter-listening-history';
  static const _queueKey = 'luma-flutter-queue';
  static const _queueIndexKey = 'luma-flutter-queue-index';
  static const _queueLikedCollectionKey = 'luma-flutter-queue-liked-collection';
  static const _queueFixedSelectionKey = 'luma-flutter-queue-fixed-selection';
  static const _queueManuallyClearedKey = 'luma-flutter-queue-manually-cleared';
  static const _currentKey = 'luma-flutter-current';
  static const _playedKey = 'luma-flutter-played-ids';
  static const _dismissedRecommendationsKey =
      'luma-flutter-dismissed-recommendations';
  static const _profileNameKey = 'luma-flutter-profile-name';
  static const _profileAvatarKey = 'luma-flutter-profile-avatar';
  static const _profileAccentKey = 'luma-flutter-profile-accent';
  static const _publicProfileEnabledKey = 'luma-flutter-public-profile-enabled';

  Future<List<Track>> readTracks(String key) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final decoded = jsonDecode(prefs.getString(key) ?? '[]') as List<dynamic>;
      return decoded
          .map((item) => Track.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<LibrarySnapshot> load({String? profileId}) async {
    final prefs = await SharedPreferences.getInstance();
    String scoped(String key) => _scopedKey(key, profileId);
    return LibrarySnapshot(
      liked: await readTracks(scoped(_likedKey)),
      removedLikedIds:
          (prefs.getStringList(scoped(_removedLikedKey)) ?? const <String>[])
              .toSet(),
      likedChanges: await _readLikedChanges(scoped(_likedChangesKey)),
      recent: await readTracks(scoped(_recentKey)),
      recentSearches:
          prefs.getStringList(scoped(_recentSearchesKey)) ?? const <String>[],
      playlists: await _readPlaylists(scoped(_playlistsKey)),
      removedPlaylistIds:
          (prefs.getStringList(scoped(_removedPlaylistsKey)) ??
                  const <String>[])
              .toSet(),
      listeningHistory: await _readJsonList(scoped(_historyKey)),
      queue: await readTracks(scoped(_queueKey)),
      queueIndex: prefs.getInt(scoped(_queueIndexKey)) ?? -1,
      queueIsLikedCollection:
          prefs.getBool(scoped(_queueLikedCollectionKey)) ?? false,
      queueIsFixedSelection:
          prefs.getBool(scoped(_queueFixedSelectionKey)) ?? false,
      queueManuallyCleared:
          prefs.getBool(scoped(_queueManuallyClearedKey)) ?? false,
      current: await _readTrack(scoped(_currentKey)),
      playedIds: (prefs.getStringList(scoped(_playedKey)) ?? const <String>[])
          .toSet(),
      dismissedRecommendationAt: await _readTimestamps(
        scoped(_dismissedRecommendationsKey),
      ),
      profileName: prefs.getString(scoped(_profileNameKey)) ?? 'Luma listener',
      profileAvatar: prefs.getString(scoped(_profileAvatarKey)) ?? '',
      profileAccent: prefs.getString(scoped(_profileAccentKey)) ?? '#6f66df',
      publicProfileEnabled: prefs.containsKey(scoped(_publicProfileEnabledKey))
          ? prefs.getBool(scoped(_publicProfileEnabledKey))
          : null,
      volume: (prefs.getDouble(scoped(_volumeKey)) ?? .58)
          .clamp(0.0, 1.0)
          .toDouble(),
    );
  }

  Future<void> save({
    required List<Track> liked,
    Set<String> removedLikedIds = const {},
    Map<String, Map<String, dynamic>> likedChanges = const {},
    required List<Track> recent,
    List<String> recentSearches = const [],
    required List<Playlist> playlists,
    Set<String> removedPlaylistIds = const {},
    List<Map<String, dynamic>> listeningHistory = const [],
    List<Track> queue = const [],
    int queueIndex = -1,
    bool queueIsLikedCollection = false,
    bool queueIsFixedSelection = false,
    bool queueManuallyCleared = false,
    Track? current,
    Set<String> playedIds = const {},
    Map<String, int> dismissedRecommendationAt = const {},
    String? profileId,
    String profileName = 'Luma listener',
    String profileAvatar = '',
    String profileAccent = '#6f66df',
    bool? publicProfileEnabled,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _scopedKey(_likedKey, profileId),
      jsonEncode(liked.map((item) => item.toJson()).toList()),
    );
    await prefs.setStringList(
      _scopedKey(_removedLikedKey, profileId),
      removedLikedIds.toList(growable: false),
    );
    await prefs.setString(
      _scopedKey(_likedChangesKey, profileId),
      jsonEncode(likedChanges),
    );
    await prefs.setString(
      _scopedKey(_recentKey, profileId),
      jsonEncode(recent.map((item) => item.toJson()).toList()),
    );
    await prefs.setStringList(
      _scopedKey(_recentSearchesKey, profileId),
      recentSearches
          .map((query) => query.trim())
          .where((query) => query.length >= 2)
          .take(12)
          .toList(growable: false),
    );
    await prefs.setString(
      _scopedKey(_playlistsKey, profileId),
      jsonEncode(
        playlists
            .where((item) => !removedPlaylistIds.contains(item.id))
            .map((item) => item.toJson())
            .toList(),
      ),
    );
    await prefs.setStringList(
      _scopedKey(_removedPlaylistsKey, profileId),
      removedPlaylistIds.take(1000).toList(growable: false),
    );
    await prefs.setString(
      _scopedKey(_historyKey, profileId),
      jsonEncode(listeningHistory.take(100).toList()),
    );
    await prefs.setString(
      _scopedKey(_queueKey, profileId),
      jsonEncode(
        queue
            .take(queueIsLikedCollection || queueIsFixedSelection ? 1000 : 150)
            .map((item) => item.toJson())
            .toList(),
      ),
    );
    await prefs.setInt(_scopedKey(_queueIndexKey, profileId), queueIndex);
    await prefs.setBool(
      _scopedKey(_queueLikedCollectionKey, profileId),
      queueIsLikedCollection,
    );
    await prefs.setBool(
      _scopedKey(_queueFixedSelectionKey, profileId),
      queueIsFixedSelection,
    );
    await prefs.setBool(
      _scopedKey(_queueManuallyClearedKey, profileId),
      queueManuallyCleared,
    );
    if (current == null) {
      await prefs.remove(_scopedKey(_currentKey, profileId));
    } else {
      await prefs.setString(
        _scopedKey(_currentKey, profileId),
        jsonEncode(current.toJson()),
      );
    }
    await prefs.setStringList(
      _scopedKey(_playedKey, profileId),
      playedIds.take(150).toList(),
    );
    final recentDismissals = dismissedRecommendationAt.entries.toList()
      ..sort((first, second) => second.value.compareTo(first.value));
    await prefs.setString(
      _scopedKey(_dismissedRecommendationsKey, profileId),
      jsonEncode(Map.fromEntries(recentDismissals.take(300))),
    );
    await prefs.setString(_scopedKey(_profileNameKey, profileId), profileName);
    await prefs.setString(
      _scopedKey(_profileAvatarKey, profileId),
      profileAvatar,
    );
    await prefs.setString(
      _scopedKey(_profileAccentKey, profileId),
      profileAccent,
    );
    final publicProfileKey = _scopedKey(_publicProfileEnabledKey, profileId);
    if (publicProfileEnabled == null) {
      await prefs.remove(publicProfileKey);
    } else {
      await prefs.setBool(publicProfileKey, publicProfileEnabled);
    }
  }

  Future<void> saveVolume(double value, {String? profileId}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_scopedKey(_volumeKey, profileId), value);
  }

  Future<List<Playlist>> _readPlaylists(String key) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final decoded = jsonDecode(prefs.getString(key) ?? '[]') as List<dynamic>;
      return decoded
          .map(
            (item) => Playlist.fromJson(Map<String, dynamic>.from(item as Map)),
          )
          .where((playlist) => playlist.id.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  String _scopedKey(String key, String? profileId) =>
      profileId == null || profileId.isEmpty ? key : '$key-$profileId';

  Future<List<Map<String, dynamic>>> _readJsonList(String key) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final decoded = jsonDecode(prefs.getString(key) ?? '[]') as List<dynamic>;
      return decoded
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
    } catch (_) {
      return [];
    }
  }

  Future<Map<String, Map<String, dynamic>>> _readLikedChanges(
    String key,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final decoded = jsonDecode(prefs.getString(key) ?? '{}') as Map;
      return decoded.map(
        (id, raw) => MapEntry(
          '$id',
          raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{},
        ),
      );
    } catch (_) {
      return {};
    }
  }

  Future<Map<String, int>> _readTimestamps(String key) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final decoded = jsonDecode(prefs.getString(key) ?? '{}') as Map;
      return decoded.map((id, raw) => MapEntry('$id', (raw as num).toInt()));
    } catch (_) {
      return {};
    }
  }

  Future<Track?> _readTrack(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(key);
    if (value == null) return null;
    try {
      return Track.fromJson(
        Map<String, dynamic>.from(jsonDecode(value) as Map),
      );
    } catch (_) {
      return null;
    }
  }
}

class LibrarySnapshot {
  final List<Track> liked;
  final Set<String> removedLikedIds;
  final Map<String, Map<String, dynamic>> likedChanges;
  final List<Track> recent;
  final List<String> recentSearches;
  final List<Playlist> playlists;
  final Set<String> removedPlaylistIds;
  final List<Map<String, dynamic>> listeningHistory;
  final List<Track> queue;
  final int queueIndex;
  final bool queueIsLikedCollection;
  final bool queueIsFixedSelection;
  final bool queueManuallyCleared;
  final Track? current;
  final Set<String> playedIds;
  final Map<String, int> dismissedRecommendationAt;
  final String profileName;
  final String profileAvatar;
  final String profileAccent;
  final bool? publicProfileEnabled;
  final double volume;

  const LibrarySnapshot({
    required this.liked,
    required this.removedLikedIds,
    required this.likedChanges,
    required this.recent,
    required this.recentSearches,
    required this.playlists,
    required this.removedPlaylistIds,
    required this.listeningHistory,
    required this.queue,
    required this.queueIndex,
    required this.queueIsLikedCollection,
    required this.queueIsFixedSelection,
    required this.queueManuallyCleared,
    required this.current,
    required this.playedIds,
    required this.dismissedRecommendationAt,
    required this.profileName,
    required this.profileAvatar,
    required this.profileAccent,
    this.publicProfileEnabled,
    required this.volume,
  });
}
