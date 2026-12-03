import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account_repository.dart';
import '../../../core/models/track.dart';
import '../../../core/models/playlist.dart';

class ProfileSyncRepository {
  ProfileSyncRepository(this._account);

  static const _pendingPrefix = 'luma-pending-profile-';
  static const _pendingReportsKey = 'luma-pending-reports';
  static const _pendingPlaylistActionsKey = 'luma-pending-playlist-actions';
  final AccountRepository _account;
  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  bool _flushing = false;
  bool _flushingReports = false;
  bool _flushingPlaylistActions = false;
  final Map<String, Future<void>> _profileWrites = {};
  Future<void> _reportQueueWrites = Future<void>.value();
  Future<void> _playlistQueueWrites = Future<void>.value();

  void watchForConnection() {
    _connectivitySubscription ??= _connectivity.onConnectivityChanged.listen((
      states,
    ) {
      if (states.any((state) => state != ConnectivityResult.none)) {
        unawaited(flushPending());
        unawaited(flushPendingReports());
        unawaited(flushPendingPlaylistActions());
      }
    });
  }

  Future<Map<String, dynamic>> mergeOnSignIn(
    String profileId,
    Map<String, dynamic> localSnapshot,
  ) async {
    final remote = await _account.loadProfileData(profileId);
    final merged = mergeProfileSnapshots(localSnapshot, remote);
    await _savePending(profileId, merged);
    await _account.saveListenerProfile(
      id: profileId,
      name: '${merged['profileName'] ?? 'Luma listener'}',
      avatarUrl: '${merged['profileAvatar'] ?? ''}',
    );
    await _account.saveProfileData(profileId, merged);
    await _removePending(profileId);
    return merged;
  }

  Future<Map<String, dynamic>> refreshSnapshot(
    String profileId,
    Map<String, dynamic> localSnapshot,
  ) async {
    final remote = await _account.loadProfileData(profileId);
    return mergeProfileSnapshots(localSnapshot, remote);
  }

  Future<void> saveSnapshot(
    String profileId,
    Map<String, dynamic> localSnapshot,
  ) async {
    final previous = _profileWrites[profileId] ?? Future<void>.value();
    final operation = previous.then(
      (_) => _saveSnapshotSerial(profileId, localSnapshot),
      onError: (_) => _saveSnapshotSerial(profileId, localSnapshot),
    );
    _profileWrites[profileId] = operation;
    try {
      await operation;
    } finally {
      if (identical(_profileWrites[profileId], operation)) {
        _profileWrites.remove(profileId);
      }
    }
  }

  Future<void> _saveSnapshotSerial(
    String profileId,
    Map<String, dynamic> localSnapshot,
  ) async {
    await _savePending(profileId, localSnapshot);
    try {
      final remote = await _account.loadProfileData(profileId);
      final merged = mergeProfileSnapshots(localSnapshot, remote);
      await _savePending(profileId, merged);
      await _account.saveListenerProfile(
        id: profileId,
        name: '${merged['profileName'] ?? 'Luma listener'}',
        avatarUrl: '${merged['profileAvatar'] ?? ''}',
      );
      await _account.saveProfileData(profileId, merged);
      await _removePending(profileId);
    } catch (_) {
      // The latest full local snapshot stays durable until a request succeeds.
    }
  }

  Future<void> enqueueReport(Map<String, dynamic> report) async {
    await _withReportQueueLock(() async {
      final preferences = await SharedPreferences.getInstance();
      final reports = _readPendingReports(preferences);
      reports.add({
        ...report,
        '_queueId': _newQueueId(),
        '_queuedAt': DateTime.now().millisecondsSinceEpoch,
      });
      await preferences.setString(_pendingReportsKey, jsonEncode(reports));
    });
  }

  Future<void> enqueuePlaylistPublication({
    required String profileId,
    required String profileName,
    required String avatarUrl,
    required bool joinGoogleGroup,
    required Map<String, dynamic> playlist,
    required bool publish,
  }) async {
    await _withPlaylistQueueLock(() async {
      final preferences = await SharedPreferences.getInstance();
      final actions = _readPendingPlaylistActions(preferences);
      final playlistId = '${playlist['id'] ?? ''}';
      actions.removeWhere(
        (action) =>
            action['profileId'] == profileId &&
            '${(action['playlist'] as Map?)?['id'] ?? ''}' == playlistId,
      );
      actions.add({
        'profileId': profileId,
        'profileName': profileName,
        'avatarUrl': avatarUrl,
        'joinGoogleGroup': joinGoogleGroup,
        'playlist': playlist,
        'publish': publish,
        '_queueId': _newQueueId(),
        '_queuedAt': DateTime.now().millisecondsSinceEpoch,
      });
      await preferences.setString(
        _pendingPlaylistActionsKey,
        jsonEncode(actions),
      );
    });
  }

  Future<void> removePendingPlaylistPublication(
    String profileId,
    String playlistId,
  ) async {
    await _withPlaylistQueueLock(() async {
      final preferences = await SharedPreferences.getInstance();
      final actions = _readPendingPlaylistActions(preferences)
        ..removeWhere(
          (action) =>
              action['profileId'] == profileId &&
              '${(action['playlist'] as Map?)?['id'] ?? ''}' == playlistId,
        );
      await preferences.setString(
        _pendingPlaylistActionsKey,
        jsonEncode(actions),
      );
    });
  }

  Future<int> flushPendingPlaylistActions() async {
    if (_flushingPlaylistActions) return 0;
    _flushingPlaylistActions = true;
    try {
      final preferences = await SharedPreferences.getInstance();
      final actions = await _withPlaylistQueueLock(() async {
        final queued = _withQueueIds(_readPendingPlaylistActions(preferences));
        await preferences.setString(
          _pendingPlaylistActionsKey,
          jsonEncode(queued),
        );
        return queued;
      });
      if (actions.isEmpty) return 0;
      final inFlightIds = actions.map(_queueId).toSet();
      var sent = 0;
      final failed = <Map<String, dynamic>>[];
      for (final action in actions) {
        try {
          final profileId = '${action['profileId'] ?? ''}';
          final knownProfiles = await _account.listenerProfiles();
          if (!knownProfiles.any((profile) => profile.id == profileId)) {
            await _account.saveListenerProfile(
              id: profileId,
              name: '${action['profileName'] ?? 'Luma listener'}',
              avatarUrl: '${action['avatarUrl'] ?? ''}',
              joinGoogleGroup: action['joinGoogleGroup'] == true,
            );
          }
          final playlist = Map<String, dynamic>.from(
            action['playlist'] as Map? ?? const {},
          );
          await _account.publishPlaylist(
            profileId: profileId,
            playlist: playlist,
            publish: action['publish'] == true,
          );
          sent += 1;
        } catch (_) {
          failed.add(action);
        }
      }
      // Enqueues made while HTTP requests were in flight must survive this flush.
      await _withPlaylistQueueLock(() async {
        final latest = _withQueueIds(_readPendingPlaylistActions(preferences));
        final enqueuedDuringFlush = latest
            .where((action) => !inFlightIds.contains(_queueId(action)))
            .toList(growable: false);
        await preferences.setString(
          _pendingPlaylistActionsKey,
          jsonEncode([...failed, ...enqueuedDuringFlush]),
        );
      });
      return sent;
    } finally {
      _flushingPlaylistActions = false;
    }
  }

  Future<int> flushPendingReports() async {
    if (_flushingReports) return 0;
    _flushingReports = true;
    try {
      final preferences = await SharedPreferences.getInstance();
      final reports = await _withReportQueueLock(() async {
        final queued = _withQueueIds(_readPendingReports(preferences));
        await preferences.setString(_pendingReportsKey, jsonEncode(queued));
        return queued;
      });
      if (reports.isEmpty) return 0;
      final inFlightIds = reports.map(_queueId).toSet();
      var sent = 0;
      final failed = <Map<String, dynamic>>[];
      for (final report in reports) {
        final payload = Map<String, dynamic>.from(report)
          ..remove('_queuedAt')
          ..remove('_queueId');
        try {
          final profileId = '${payload['profileId'] ?? ''}';
          final knownProfiles = await _account.listenerProfiles();
          if (!knownProfiles.any((profile) => profile.id == profileId)) {
            await _account.saveListenerProfile(
              id: profileId,
              name: '${payload['profileName'] ?? 'Luma listener'}',
              avatarUrl: '',
              joinGoogleGroup: payload['joinGoogleGroup'] == true,
            );
          }
          await _account.submitReport(
            profileId: profileId,
            category: '${payload['category'] ?? 'bug'}',
            title: '${payload['title'] ?? ''}',
            description: '${payload['description'] ?? ''}',
            pagePath: '${payload['pagePath'] ?? '/'}',
            screenshot: '${payload['screenshot'] ?? ''}',
          );
          sent += 1;
        } catch (_) {
          failed.add(report);
        }
      }
      // Keep failed items and anything added while the requests were in flight.
      await _withReportQueueLock(() async {
        final latest = _withQueueIds(_readPendingReports(preferences));
        final enqueuedDuringFlush = latest
            .where((report) => !inFlightIds.contains(_queueId(report)))
            .toList(growable: false);
        await preferences.setString(
          _pendingReportsKey,
          jsonEncode([...failed, ...enqueuedDuringFlush]),
        );
      });
      return sent;
    } finally {
      _flushingReports = false;
    }
  }

  Future<void> restorePendingOnLaunch() => flushPending();

  Future<void> flushPending() async {
    if (_flushing) return;
    _flushing = true;
    try {
      final preferences = await SharedPreferences.getInstance();
      final keys = preferences
          .getKeys()
          .where((key) => key.startsWith(_pendingPrefix))
          .toList(growable: false);
      for (final key in keys) {
        final profileId = key.substring(_pendingPrefix.length);
        final encoded = preferences.getString(key);
        if (encoded == null) {
          await preferences.remove(key);
          continue;
        }
        try {
          final local = Map<String, dynamic>.from(jsonDecode(encoded) as Map);
          final remote = await _account.loadProfileData(profileId);
          final merged = mergeProfileSnapshots(local, remote);
          await _account.saveListenerProfile(
            id: profileId,
            name: '${merged['profileName'] ?? 'Luma listener'}',
            avatarUrl: '${merged['profileAvatar'] ?? ''}',
          );
          await _account.saveProfileData(profileId, merged);
          await preferences.remove(key);
        } catch (_) {
          // Keep it for the next online event or app launch.
        }
      }
    } finally {
      _flushing = false;
    }
  }

  Future<void> dispose() async => _connectivitySubscription?.cancel();

  Future<void> _savePending(
    String profileId,
    Map<String, dynamic> payload,
  ) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      '$_pendingPrefix$profileId',
      jsonEncode(payload),
    );
  }

  Future<void> _removePending(String profileId) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove('$_pendingPrefix$profileId');
  }

  static Map<String, dynamic> libraryPayload({
    required List<Track> liked,
    Iterable<String> removedLikedIds = const [],
    Map<String, Map<String, dynamic>> likedChanges = const {},
    required List<Track> recent,
    required List<Playlist> playlists,
    Iterable<String> removedPlaylistIds = const [],
    required List<Map<String, dynamic>> listeningHistory,
    required List<Track> queue,
    required int queueIndex,
    bool queueIsLikedCollection = false,
    bool queueIsFixedSelection = false,
    bool queueManuallyCleared = false,
    required double volume,
    required String profileName,
    String? profileAccent,
    String? profileEmail,
    String? profileAvatar,
    bool? publicProfileEnabled,
    Track? current,
    Map<String, dynamic>? visualTheme,
  }) {
    final cloudHistory = <Map<String, dynamic>>[];
    for (final item in listeningHistory) {
      final track = Map<String, dynamic>.from(
        item['track'] as Map? ?? const {},
      );
      final cleanTrack = _sanitizeProfileTrack(track);
      if (cleanTrack != null) {
        cloudHistory.add({...item, 'track': cleanTrack});
      }
    }
    final cloudLikedTracks = liked
        .map((track) => _sanitizeProfileTrack(track.toJson()))
        .whereType<Map<String, dynamic>>()
        .toList(growable: false);
    final cloudRecent = recent
        .map((track) => _sanitizeProfileTrack(track.toJson()))
        .whereType<Map<String, dynamic>>()
        .toList(growable: false);
    final cloudPlaylists = playlists
        .map((playlist) {
          final json = playlist.toJson();
          final tracks = (json['tracks'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map(
                (track) =>
                    _sanitizeProfileTrack(Map<String, dynamic>.from(track)),
              )
              .whereType<Map<String, dynamic>>()
              .toList(growable: false);
          return {...json, 'tracks': tracks};
        })
        .toList(growable: false);
    final cloudQueue = queue
        .where((track) => !track.isLocal)
        .map((track) => track.toJson())
        .toList(growable: false);
    final activeCloudIndex = current == null || current.isLocal
        ? queueIndex.clamp(0, max(0, cloudQueue.length - 1)).toInt()
        : cloudQueue.indexWhere(
            (track) => '${track['videoId'] ?? track['id'] ?? ''}' == current.id,
          );
    return {
      'liked': cloudLikedTracks
          .map((track) => '${track['videoId'] ?? track['id'] ?? ''}')
          .where((id) => id.isNotEmpty)
          .toList(growable: false),
      'removedLikedIds': removedLikedIds.toSet().toList(growable: false),
      'likedChanges': likedChanges,
      'likedTracks': cloudLikedTracks,
      'removedPlaylistIds': removedPlaylistIds
          .toSet()
          .take(1000)
          .toList(growable: false),
      if (current != null && !current.isLocal) 'current': current.toJson(),
      'volume': volume,
      'profileName': profileName,
      if (profileAccent != null && profileAccent.isNotEmpty)
        'profileAccent': profileAccent,
      if (profileEmail != null && profileEmail.isNotEmpty)
        'googleEmail': profileEmail,
      if (profileAvatar != null && profileAvatar.isNotEmpty)
        'profileAvatar': profileAvatar,
      ...?(publicProfileEnabled == null
          ? null
          : {'publicProfileEnabled': publicProfileEnabled}),
      'listeningHistory': cloudHistory,
      'playbackHistory': cloudRecent,
      // A device-local listening session has its own queue. Sending an empty
      // cloud queue here would make a later sync erase that session remotely.
      if (current?.isLocal != true)
        'upNext': cloudQueue
            .take(
              queueIsLikedCollection || queueIsFixedSelection ? 1000 : 150,
            )
            .toList(growable: false),
      if (current?.isLocal != true)
        'queueIsLikedCollection': queueIsLikedCollection,
      if (current?.isLocal != true)
        'queueIsFixedSelection': queueIsFixedSelection,
      if (current?.isLocal != true)
        'queueManuallyCleared': queueManuallyCleared,
      if (current?.isLocal != true)
        'historyCursor': cloudQueue.isEmpty ? -1 : max(0, activeCloudIndex),
      'playlists': cloudPlaylists,
      'visualTheme': ?visualTheme,
    };
  }

  List<Map<String, dynamic>> _readPendingReports(
    SharedPreferences preferences,
  ) {
    try {
      final decoded = jsonDecode(
        preferences.getString(_pendingReportsKey) ?? '[]',
      ) as List<dynamic>;
      return decoded
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    } catch (_) {
      return [];
    }
  }

  List<Map<String, dynamic>> _readPendingPlaylistActions(
    SharedPreferences preferences,
  ) {
    try {
      final decoded = jsonDecode(
        preferences.getString(_pendingPlaylistActionsKey) ?? '[]',
      ) as List<dynamic>;
      return decoded
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    } catch (_) {
      return [];
    }
  }

  List<Map<String, dynamic>> _withQueueIds(List<Map<String, dynamic>> items) =>
      [
        for (var index = 0; index < items.length; index++)
          if (_queueId(items[index]).isNotEmpty)
            items[index]
          else
            {
              ...items[index],
              '_queueId': 'legacy-${items[index]['_queuedAt'] ?? 0}-$index',
            },
      ];

  String _queueId(Map<String, dynamic> item) =>
      '${item['_queueId'] ?? ''}'.trim();

  String _newQueueId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}';

  Future<T> _withReportQueueLock<T>(Future<T> Function() action) {
    final previous = _reportQueueWrites;
    final gate = Completer<void>();
    _reportQueueWrites = gate.future;
    return _runAfter(previous, gate, action);
  }

  Future<T> _withPlaylistQueueLock<T>(Future<T> Function() action) {
    final previous = _playlistQueueWrites;
    final gate = Completer<void>();
    _playlistQueueWrites = gate.future;
    return _runAfter(previous, gate, action);
  }

  Future<T> _runAfter<T>(
    Future<void> previous,
    Completer<void> gate,
    Future<T> Function() action,
  ) async {
    try {
      await previous;
      return await action();
    } finally {
      gate.complete();
    }
  }
}

Map<String, dynamic> mergeProfileSnapshots(
  Map<String, dynamic> local,
  Map<String, dynamic> remote,
) {
  final localLiked = _trackList(local['likedTracks']);
  final remoteLiked = _trackList(remote['likedTracks']);
  final removedLikedIds = <String>{
    ..._stringList(local['removedLikedIds']),
    ..._stringList(remote['removedLikedIds']),
  };
  final likedChanges = _mergeLikedChanges(
    local['likedChanges'],
    remote['likedChanges'],
  );
  final effectiveRemovedLikedIds = removedLikedIds
      .where((id) => likedChanges[id]?['liked'] != true)
      .toSet();
  final likedTracks = _mergeTracks(localLiked, remoteLiked)
      .where(
        (track) =>
            !effectiveRemovedLikedIds.contains(_trackId(track)) &&
            likedChanges[_trackId(track)]?['liked'] != false,
      )
      .toList(growable: false);
  final likedIds =
      <String>{
        ..._stringList(local['liked']),
        ..._stringList(remote['liked']),
        ...likedTracks.map(_trackId),
      }..removeWhere(
        (id) =>
            _isInvalidProfileTrackId(id) ||
            effectiveRemovedLikedIds.contains(id) ||
            likedChanges[id]?['liked'] == false,
      );
  for (final entry in likedChanges.entries) {
    if (entry.value['liked'] == true) likedIds.add(entry.key);
  }

  final result = <String, dynamic>{...remote, ...local};
  final localVisualTheme = local['visualTheme'];
  final remoteVisualTheme = remote['visualTheme'];
  if (localVisualTheme is Map && remoteVisualTheme is Map) {
    final localUpdatedAt = (localVisualTheme['updatedAt'] as num?)?.toInt() ?? 0;
    final remoteUpdatedAt = (remoteVisualTheme['updatedAt'] as num?)?.toInt() ?? 0;
    result['visualTheme'] = localUpdatedAt >= remoteUpdatedAt
        ? Map<String, dynamic>.from(localVisualTheme)
        : Map<String, dynamic>.from(remoteVisualTheme);
  } else if (localVisualTheme is Map) {
    result['visualTheme'] = Map<String, dynamic>.from(localVisualTheme);
  } else if (remoteVisualTheme is Map) {
    result['visualTheme'] = Map<String, dynamic>.from(remoteVisualTheme);
  }
  result['liked'] = likedIds.toList(growable: false);
  result['removedLikedIds'] = effectiveRemovedLikedIds.toList(growable: false);
  result['likedChanges'] = likedChanges;
  result['likedTracks'] = likedTracks;
  final removedPlaylistIds = <String>{
    ..._stringList(local['removedPlaylistIds']),
    ..._stringList(remote['removedPlaylistIds']),
  }.take(1000).toSet();
  result['removedPlaylistIds'] = removedPlaylistIds.toList(growable: false);
  result['playlists'] = _mergePlaylists(local['playlists'], remote['playlists'])
      .where(
        (playlist) => !removedPlaylistIds.contains('${playlist['id'] ?? ''}'),
      )
      .toList(growable: false);
  result['playbackHistory'] = _mergeTracks(
    _trackList(local['playbackHistory']),
    _trackList(remote['playbackHistory']),
  ).take(50).toList(growable: false);
  final localQueue = _trackList(local['upNext']);
  final remoteQueue = _trackList(remote['upNext']);
  final localCurrent = local['current'];
  final hasLocalCurrent =
      localCurrent is Map &&
      _trackId(Map<String, dynamic>.from(localCurrent)).isNotEmpty;
  final useLocalQueue =
      localQueue.isNotEmpty ||
      local['queueManuallyCleared'] == true ||
      hasLocalCurrent;
  final likedQueue = useLocalQueue
      ? local['queueIsLikedCollection'] == true
      : remote['queueIsLikedCollection'] == true;
  final fixedQueue = useLocalQueue
      ? local['queueIsFixedSelection'] == true
      : remote['queueIsFixedSelection'] == true;
  final manuallyClearedQueue = useLocalQueue
      ? local['queueManuallyCleared'] == true
      : remote['queueManuallyCleared'] == true;
  result['upNext'] = (useLocalQueue ? localQueue : remoteQueue)
      .take(likedQueue || fixedQueue ? 1000 : 150)
      .toList(growable: false);
  result['queueIsLikedCollection'] = likedQueue;
  result['queueIsFixedSelection'] = fixedQueue;
  result['queueManuallyCleared'] = manuallyClearedQueue;
  result['historyCursor'] = useLocalQueue
      ? local['historyCursor'] ?? -1
      : remote['historyCursor'] ?? -1;
  result['listeningHistory'] = _mergeListeningHistory(
    local['listeningHistory'],
    remote['listeningHistory'],
  );
  result['current'] = local['current'] ?? remote['current'];
  result['volume'] = local['volume'] ?? remote['volume'] ?? .58;
  final localProfileName = _nonEmpty(local['profileName']);
  result['profileName'] =
      (localProfileName == 'Luma listener' ? null : localProfileName) ??
      _nonEmpty(remote['profileName']) ??
      localProfileName ??
      'Luma listener';
  result['profileEmail'] =
      _nonEmpty(local['profileEmail']) ?? remote['profileEmail'];
  result['profileAvatar'] =
      _nonEmpty(local['profileAvatar']) ?? remote['profileAvatar'];
  result['googleEmail'] =
      _nonEmpty(local['googleEmail']) ?? remote['googleEmail'];
  result['googleName'] = _nonEmpty(local['googleName']) ?? remote['googleName'];
  result['profileAccent'] =
      _nonEmpty(local['profileAccent']) ?? remote['profileAccent'];
  result['darkMode'] = local['darkMode'] ?? remote['darkMode'] ?? true;
  result['notificationsRead'] =
      local['notificationsRead'] ?? remote['notificationsRead'] ?? false;
  return result;
}

List<Map<String, dynamic>> _trackList(Object? value) =>
    (value as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .where((track) => !_isDeviceOnly(track) && _trackId(track).isNotEmpty)
        .toList(growable: false);

List<Map<String, dynamic>> _mergeTracks(
  List<Map<String, dynamic>> primary,
  List<Map<String, dynamic>> incoming,
) {
  final byId = <String, Map<String, dynamic>>{};
  for (final track in [...primary, ...incoming]) {
    final id = _trackId(track);
    if (id.isNotEmpty) byId.putIfAbsent(id, () => track);
  }
  return byId.values.toList(growable: false);
}

List<Map<String, dynamic>> _mergePlaylists(Object? primary, Object? incoming) {
  final playlists = <String, Map<String, dynamic>>{};
  final combined = [
    ...(primary as List<dynamic>? ?? const []),
    ...(incoming as List<dynamic>? ?? const []),
  ];
  for (final raw in combined) {
    if (raw is! Map) continue;
    final playlist = Map<String, dynamic>.from(raw);
    final id = '${playlist['id'] ?? ''}';
    if (id.isEmpty) continue;
    final existing = playlists[id];
    if (existing == null) {
      playlists[id] = playlist;
      continue;
    }
    playlists[id] = {
      ...existing,
      ...playlist,
      'tracks': _mergeTracks(
        _trackList(existing['tracks']),
        _trackList(playlist['tracks']),
      ),
    };
  }
  return playlists.values.toList(growable: false);
}

List<Map<String, dynamic>> _mergeListeningHistory(
  Object? primary,
  Object? incoming,
) {
  final records = <String, Map<String, dynamic>>{};
  for (final raw in [
    ...(primary as List<dynamic>? ?? const []),
    ...(incoming as List<dynamic>? ?? const []),
  ]) {
    if (raw is! Map) continue;
    final record = Map<String, dynamic>.from(raw);
    final track = Map<String, dynamic>.from(
      record['track'] as Map? ?? const {},
    );
    if (_isDeviceOnly(track)) continue;
    final id = _trackId(track);
    if (id.isEmpty) continue;
    final playsByDevice = _playCountsForRecord(record);
    final previous = records[id];
    records[id] = previous == null
        ? {
            'track': track,
            'plays': _totalDevicePlays(playsByDevice),
            'playsByDevice': playsByDevice,
            'lastPlayed': record['lastPlayed'] ?? 0,
          }
        : {
            'track':
                _maxNumber(previous['lastPlayed'], record['lastPlayed']) ==
                    (record['lastPlayed'] is num ? record['lastPlayed'] : 0)
                ? track
                : previous['track'],
            'plays': _totalDevicePlays(
              _mergeDevicePlayCounts(
                _playCountsForRecord(previous),
                playsByDevice,
              ),
            ),
            'playsByDevice': _mergeDevicePlayCounts(
              _playCountsForRecord(previous),
              playsByDevice,
            ),
            'lastPlayed': _maxNumber(
              previous['lastPlayed'],
              record['lastPlayed'],
            ),
          };
  }
  final result = records.values.toList()
    ..sort(
      (left, right) => _maxNumber(
        right['lastPlayed'],
        0,
      ).compareTo(_maxNumber(left['lastPlayed'], 0)),
    );
  return result.take(60).toList(growable: false);
}

Map<String, int> _playCountsForRecord(Map<String, dynamic> record) {
  final counts = <String, int>{};
  final raw = record['playsByDevice'];
  if (raw is Map) {
    for (final entry in raw.entries) {
      final device = '${entry.key}'.trim();
      final count = entry.value is num
          ? (entry.value as num).toInt()
          : int.tryParse('${entry.value}') ?? 0;
      if (device.isNotEmpty && count > 0) {
        counts[device] = max(0, min(10000, count));
      }
    }
  }
  if (counts.isEmpty) {
    final plays = record['plays'] is num
        ? (record['plays'] as num).toInt()
        : int.tryParse('${record['plays']}') ?? 0;
    if (plays > 0) counts['legacy'] = max(0, min(10000, plays));
  }
  return counts;
}

Map<String, int> _mergeDevicePlayCounts(
  Map<String, int> primary,
  Map<String, int> incoming,
) {
  final merged = Map<String, int>.of(primary);
  for (final entry in incoming.entries) {
    merged.update(
      entry.key,
      (previous) => max(previous, entry.value),
      ifAbsent: () => entry.value,
    );
  }
  return merged;
}

int _totalDevicePlays(Map<String, int> counts) =>
    counts.values.fold<int>(0, (total, count) => min(10000, total + count));

List<String> _stringList(Object? value) => (value as List<dynamic>? ?? const [])
    .whereType<String>()
    .map((item) => item.trim())
    .where((item) => !_isInvalidProfileTrackId(item))
    .toList(growable: false);

bool _isInvalidProfileTrackId(String value) {
  final normalized = value.trim().toLowerCase();
  return normalized.isEmpty ||
      normalized == 'null' ||
      normalized == 'undefined' ||
      normalized == 'none' ||
      normalized == 'nan';
}

Map<String, Map<String, dynamic>> _mergeLikedChanges(
  Object? primary,
  Object? incoming,
) {
  final changes = <String, Map<String, dynamic>>{};
  for (final raw in [primary, incoming]) {
    if (raw is! Map) continue;
    for (final entry in raw.entries) {
      if (entry.value is! Map) continue;
      final id = '${entry.key}'.trim();
      if (_isInvalidProfileTrackId(id)) continue;
      final change = Map<String, dynamic>.from(entry.value as Map);
      final liked = change['liked'];
      final updatedAt = change['updatedAt'];
      if (id.isEmpty || liked is! bool || updatedAt is! num) continue;
      // The website stores Date.now() (milliseconds). Older Android builds
      // used microsecondsSinceEpoch, which made every old Android edit look
      // newer forever and could hide a like changed on the website.
      final timestamp = updatedAt >= 100000000000000
          ? updatedAt / 1000
          : updatedAt;
      final previous = changes[id];
      final previousAt = previous?['updatedAt'];
      if (previous == null || previousAt is! num || timestamp >= previousAt) {
        changes[id] = {'liked': liked, 'updatedAt': timestamp};
      }
    }
  }
  return changes;
}

String _trackId(Map<String, dynamic> track) {
  final value = '${track['videoId'] ?? track['id'] ?? ''}'.trim();
  return _isInvalidProfileTrackId(value) ? '' : value;
}

bool _isDeviceOnly(Map<String, dynamic> track) =>
    track['localUrl'] != null ||
    track['source'] == 'device' ||
    _trackId(track).startsWith('local:');

Map<String, dynamic>? _sanitizeProfileTrack(Map<String, dynamic> track) {
  if (_isDeviceOnly(track)) return null;
  final clean = Map<String, dynamic>.of(track);
  final id = _trackId(clean);
  if (id.isEmpty) return null;
  if (clean['source'] == 'offline') {
    clean['source'] = 'online';
    clean['uri'] = '';
  }
  // A synced profile must never carry a file path from the device that liked
  // or downloaded the track. It is meaningless on other phones and caused
  // blank artwork in liked songs after cloud sync.
  final rawCover = '${clean['cover'] ?? ''}'.trim();
  final coverUri = Uri.tryParse(rawCover);
  final isShareableCover =
      coverUri != null &&
      (coverUri.scheme == 'https' || coverUri.scheme == 'http') &&
      coverUri.host.isNotEmpty;
  if (!isShareableCover) {
    clean['cover'] = id.length == 11
        ? 'https://i.ytimg.com/vi/$id/hqdefault.jpg'
        : '';
  }
  clean.remove('localUrl');
  return clean;
}

String? _nonEmpty(Object? value) {
  final text = '$value'.trim();
  return text.isEmpty || text == 'null' ? null : text;
}

num _maxNumber(Object? left, Object? right) {
  final a = left is num ? left : num.tryParse('$left') ?? 0;
  final b = right is num ? right : num.tryParse('$right') ?? 0;
  return a > b ? a : b;
}
