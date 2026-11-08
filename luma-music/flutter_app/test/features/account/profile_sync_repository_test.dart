import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:luma_music_mobile/core/models/track.dart';
import 'package:luma_music_mobile/features/account/data/account_repository.dart';
import 'package:luma_music_mobile/features/account/data/profile_sync_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('merges another device library and restores an offline snapshot', () async {
    final server = _FakeAccountServer();
    final deviceA = ProfileSyncRepository(_FakeAccountRepository(server));
    server.profiles['google-profile'] = _snapshot('track-a');

    // A second device signs in with a local-only track while the first device's
    // library already exists remotely.
    await deviceA.saveSnapshot('google-profile', _snapshot('track-b'));
    expect(
      _likedIds(server.profiles['google-profile']!),
      containsAll(['track-a', 'track-b']),
    );

    server.online = false;
    await deviceA.saveSnapshot('google-profile', _snapshot('track-c'));
    final preferences = await SharedPreferences.getInstance();
    expect(
      preferences.getString('luma-pending-profile-google-profile'),
      isNotNull,
    );

    // Simulate a later launch after connectivity returns.
    server.online = true;
    final relaunchedDevice = ProfileSyncRepository(
      _FakeAccountRepository(server),
    );
    await relaunchedDevice.restorePendingOnLaunch();

    expect(
      _likedIds(server.profiles['google-profile']!),
      containsAll(['track-a', 'track-b', 'track-c']),
    );
    expect(
      preferences.getString('luma-pending-profile-google-profile'),
      isNull,
    );
  });

  test(
    'offline listening does not publish an empty queue over cloud queue',
    () {
      final online = _track('online-track', source: 'online');
      final offline = _track('downloaded-track', source: 'offline');
      final local = ProfileSyncRepository.libraryPayload(
        liked: const [],
        recent: const [],
        playlists: const [],
        listeningHistory: const [],
        queue: [offline],
        queueIndex: 0,
        volume: .5,
        profileName: 'Listener',
        current: offline,
      );

      expect(local.containsKey('upNext'), isFalse);
      final merged = mergeProfileSnapshots(local, {
        'upNext': [online.toJson()],
        'historyCursor': 0,
        'current': online.toJson(),
      });
      expect(
        (merged['upNext'] as List).map(
          (item) => Track.fromJson(Map<String, dynamic>.from(item as Map)).id,
        ),
        ['online-track'],
      );
    },
  );

  test(
    'report retries once and preserves a report enqueued during a flush',
    () async {
      final server = _FakeAccountServer()..online = false;
      final sync = ProfileSyncRepository(_FakeAccountRepository(server));
      await sync.enqueueReport(_report('First report'));

      expect(await sync.flushPendingReports(), 0);
      var preferences = await SharedPreferences.getInstance();
      expect(_queuedCount(preferences, 'luma-pending-reports'), 1);

      server.online = true;
      server.reportGate = Completer<void>();
      final flushing = sync.flushPendingReports();
      await _until(() => server.reportRequestsStarted == 1);

      await sync.enqueueReport(_report('Second report'));
      // A second lifecycle/connectivity trigger cannot submit the same item twice.
      expect(await sync.flushPendingReports(), 0);
      server.reportGate!.complete();

      expect(await flushing, 1);
      expect(server.submittedReports.map((report) => report['title']), [
        'First report',
      ]);
      expect(
        server.submittedReports.single['screenshot'],
        startsWith('data:image/jpeg;base64,'),
      );
      preferences = await SharedPreferences.getInstance();
      expect(_queuedCount(preferences, 'luma-pending-reports'), 1);

      expect(await sync.flushPendingReports(), 1);
      expect(server.submittedReports.map((report) => report['title']), [
        'First report',
        'Second report',
      ]);
      expect(_queuedCount(preferences, 'luma-pending-reports'), 0);
    },
  );

  test(
    'community playlist publication survives offline and flushes later',
    () async {
      final server = _FakeAccountServer()..online = false;
      final sync = ProfileSyncRepository(_FakeAccountRepository(server));
      await sync.enqueuePlaylistPublication(
        profileId: 'google-profile',
        profileName: 'Listener',
        avatarUrl: '',
        joinGoogleGroup: true,
        playlist: {'id': 'playlist-1', 'name': 'Night drive', 'tracks': []},
        publish: true,
      );

      expect(await sync.flushPendingPlaylistActions(), 0);
      final preferences = await SharedPreferences.getInstance();
      expect(_queuedCount(preferences, 'luma-pending-playlist-actions'), 1);

      server.online = true;
      expect(await sync.flushPendingPlaylistActions(), 1);
      expect(server.publishedPlaylists.keys, contains('playlist-1'));
      expect(_queuedCount(preferences, 'luma-pending-playlist-actions'), 0);
    },
  );
}

Track _track(String id, {required String source}) => Track(
  id: id,
  title: id,
  artist: 'Test artist',
  album: '',
  cover: '',
  source: source,
  uri: source == 'offline' ? '/app/luma-downloads/$id.mp3' : '',
  durationSeconds: 180,
);

Map<String, dynamic> _snapshot(String id) => {
  'liked': [id],
  'likedTracks': [
    {'videoId': id, 'title': id, 'artist': 'Test artist'},
  ],
  'playlists': <Map<String, dynamic>>[],
};

List<String> _likedIds(Map<String, dynamic> snapshot) =>
    (snapshot['liked'] as List<dynamic>? ?? const []).cast<String>();

Map<String, dynamic> _report(String title) => {
  'profileId': 'google-profile',
  'profileName': 'Listener',
  'joinGoogleGroup': true,
  'category': 'bug',
  'title': title,
  'description': 'A detailed description that is long enough.',
  'pagePath': '/android',
  'screenshot': 'data:image/jpeg;base64,c2NyZWVuc2hvdA==',
};

int _queuedCount(SharedPreferences preferences, String key) =>
    (jsonDecode(preferences.getString(key) ?? '[]') as List<dynamic>).length;

Future<void> _until(bool Function() condition) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    if (condition()) return;
    await Future<void>.delayed(Duration.zero);
  }
  fail('Timed out waiting for the fake request to start.');
}

class _FakeAccountServer {
  bool online = true;
  final Map<String, Map<String, dynamic>> profiles = {};
  final Map<String, Map<String, dynamic>> publishedPlaylists = {};
  final List<Map<String, dynamic>> submittedReports = [];
  Completer<void>? reportGate;
  int reportRequestsStarted = 0;

  void checkConnection() {
    if (!online) throw const SocketException('offline');
  }
}

class _FakeAccountRepository extends AccountRepository {
  _FakeAccountRepository(this.server) : super(http.Client());

  final _FakeAccountServer server;

  @override
  Future<List<ListenerProfile>> listenerProfiles() async {
    server.checkConnection();
    return server.profiles.keys
        .map(
          (id) => ListenerProfile(
            id: id,
            name: 'Listener',
            avatarUrl: '',
            createdAt: 0,
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<void> saveListenerProfile({
    required String id,
    required String name,
    required String avatarUrl,
    String? profileAccent,
    String? googleAccessToken,
    bool joinGoogleGroup = false,
  }) async {
    server.checkConnection();
    server.profiles.putIfAbsent(id, () => {'profileName': name});
  }

  @override
  Future<Map<String, dynamic>> loadProfileData(String profileId) async {
    server.checkConnection();
    return Map<String, dynamic>.from(server.profiles[profileId] ?? const {});
  }

  @override
  Future<void> saveProfileData(
    String profileId,
    Map<String, dynamic> profile,
  ) async {
    server.checkConnection();
    server.profiles[profileId] = Map<String, dynamic>.from(profile);
  }

  @override
  Future<void> publishPlaylist({
    required String profileId,
    required Map<String, dynamic> playlist,
    bool publish = true,
  }) async {
    server.checkConnection();
    final id = '${playlist['id']}';
    if (publish) {
      server.publishedPlaylists[id] = Map<String, dynamic>.from(playlist);
    } else {
      server.publishedPlaylists.remove(id);
    }
  }

  @override
  Future<void> submitReport({
    required String profileId,
    required String category,
    required String title,
    required String description,
    String pagePath = '/',
    String screenshot = '',
  }) async {
    server.checkConnection();
    server.reportRequestsStarted++;
    await server.reportGate?.future;
    server.submittedReports.add({
      'profileId': profileId,
      'category': category,
      'title': title,
      'description': description,
      'pagePath': pagePath,
      'screenshot': screenshot,
    });
  }
}
