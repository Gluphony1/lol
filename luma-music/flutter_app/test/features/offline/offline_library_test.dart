import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:luma_music_mobile/core/models/lyric_line.dart';
import 'package:luma_music_mobile/core/models/track.dart';
import 'package:luma_music_mobile/features/offline/data/offline_library.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('persists embedded artwork beside an offline download', () async {
    final root = await Directory.systemTemp.createTemp('luma-offline-art-');
    addTearDown(() => root.delete(recursive: true));
    final downloadDirectory = Directory(
      '${root.path}${Platform.pathSeparator}luma-downloads',
    );
    await downloadDirectory.create();
    final audio = File(
      '${downloadDirectory.path}${Platform.pathSeparator}cover-test.mp3',
    );
    await audio.writeAsBytes([0x49, 0x44, 0x33]);
    final artworkSource = File(
      '${root.path}${Platform.pathSeparator}embedded-cover.jpg',
    );
    await artworkSource.writeAsBytes([0xff, 0xd8, 0xff, 0xd9]);
    final track = Track(
      id: 'cover-test',
      title: 'Cover test',
      artist: 'Test artist',
      album: '',
      cover: '',
      source: 'offline',
      uri: audio.path,
      durationSeconds: 180,
    );
    final library = OfflineLibrary(
      documentsDirectory: () async => root,
      supportDirectory: () async => root,
    );

    final saved = await library.persistEmbeddedArtwork(
      track: track,
      artworkPath: artworkSource.path,
    );

    expect(saved.cover, endsWith('cover-test.cover.embedded.jpg'));
    expect(await File(saved.cover).readAsBytes(), [0xff, 0xd8, 0xff, 0xd9]);
    final restored = await library.load();
    expect(restored.single.cover, saved.cover);
    expect(restored.single.uri, audio.path);
  });

  test('timed lyrics persist and reload with their seek positions', () async {
    final root = await Directory.systemTemp.createTemp('luma-offline-lyrics-');
    addTearDown(() => root.delete(recursive: true));
    final downloadDirectory = Directory(
      '${root.path}${Platform.pathSeparator}luma-downloads',
    );
    await downloadDirectory.create();
    final audio = File(
      '${downloadDirectory.path}${Platform.pathSeparator}timed-lyrics.mp3',
    );
    await audio.writeAsBytes([0x49, 0x44, 0x33]);
    final track = Track(
      id: 'timed-lyrics',
      title: 'Timed lyrics',
      artist: 'Test artist',
      album: 'Test album',
      cover: '',
      source: 'offline',
      uri: audio.path,
      durationSeconds: 180,
    );
    final library = OfflineLibrary(
      documentsDirectory: () async => root,
      supportDirectory: () async => root,
    );
    const lines = [
      LyricLine(text: 'First line', start: Duration(seconds: 4)),
      LyricLine(text: 'Second line', start: Duration(seconds: 9)),
    ];

    await library.saveLyrics(track, lines);
    final restored = await library.readLyrics(track);

    expect(restored.map((line) => line.text), ['First line', 'Second line']);
    expect(restored.map((line) => line.start), [
      const Duration(seconds: 4),
      const Duration(seconds: 9),
    ]);
  });

  test('backfills cached artwork for an existing offline download', () async {
    final root = await Directory.systemTemp.createTemp(
      'luma-offline-art-backfill-',
    );
    addTearDown(() => root.delete(recursive: true));
    final audio = File(
      '${root.path}${Platform.pathSeparator}artwork-backfill.mp3',
    );
    await audio.writeAsBytes([0x49, 0x44, 0x33]);
    final track = Track(
      id: 'artwork-backfill',
      title: 'Artwork backfill',
      artist: 'Test artist',
      album: 'Test album',
      cover: 'https://images.example/cover.jpg',
      source: 'offline',
      uri: audio.path,
      durationSeconds: 180,
    );
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      'luma-flutter-offline',
      jsonEncode([track.toJson()]),
    );
    final library = OfflineLibrary(
      documentsDirectory: () async => root,
      supportDirectory: () async => root,
    );

    final updated = await library.ensureArtwork(
      track: track,
      baseUrl: 'https://luma.example/api',
      client: _ArtworkClient(),
    );

    expect(updated.cover, isNot(track.cover));
    expect(await File(updated.cover).exists(), isTrue);
    final restored = await library.load();
    expect(restored.single.cover, updated.cover);
  });

  test('persists resolved album art separately from video artwork', () async {
    final root = await Directory.systemTemp.createTemp(
      'luma-offline-album-art-',
    );
    addTearDown(() => root.delete(recursive: true));
    final library = OfflineLibrary(
      documentsDirectory: () async => root,
      supportDirectory: () async => root,
    );

    final path = await library.cacheResolvedAlbumArtwork(
      trackId: 'AbCdEfGh123',
      artworkUrl: 'https://lh3.googleusercontent.com/album=w512-h512',
      baseUrl: 'https://luma.example/api',
      client: _ArtworkClient(),
    );

    expect(path, isNotNull);
    expect(path, contains('.album.cover.jpg'));
    expect(await library.cachedAlbumArtworkPath('AbCdEfGh123'), path);
    final track = Track(
      id: 'AbCdEfGh123',
      title: 'Album cover test',
      artist: 'Test artist',
      album: 'Test album',
      cover: path!,
      source: 'offline',
      uri: '/app/luma-downloads/AbCdEfGh123.mp3',
      durationSeconds: 180,
    );
    expect(track.usesVideoThumbnailArtwork, isFalse);
  });

  test('rechecks legacy download thumbnails named as album covers', () {
    final track = Track(
      id: 'AbCdEfGh123',
      title: 'Legacy cached cover',
      artist: 'Test artist',
      album: 'Test album',
      albumId: 'album-id',
      cover: r'C:\app\luma-downloads\AbCdEfGh123.album.cover.jpg',
      source: 'offline',
      uri: r'C:\app\luma-downloads\AbCdEfGh123.mp3',
      durationSeconds: 180,
    );

    expect(track.usesVideoThumbnailArtwork, isTrue);
    expect(track.requiresAlbumArtworkResolution, isTrue);
  });

  test('resolves unverified Google-hosted YouTube Music thumbnails', () {
    final track = Track(
      id: 'AbCdEfGh123',
      title: 'Imported like',
      artist: 'Test artist',
      album: '',
      cover: 'https://lh3.googleusercontent.com/video-still=w120-h120',
      source: 'online',
      uri: '',
      durationSeconds: 180,
    );

    expect(track.usesVideoThumbnailArtwork, isTrue);
    expect(track.requiresAlbumArtworkResolution, isTrue);
  });

  test(
    'does not replace a missing album cover with a video thumbnail',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'luma-offline-missing-art-',
      );
      addTearDown(() => root.delete(recursive: true));
      final audio = File('${root.path}${Platform.pathSeparator}track.mp3');
      await audio.writeAsBytes([0x49, 0x44, 0x33]);
      final track = Track(
        id: 'AbCdEfGh123',
        title: 'Missing cover',
        artist: 'Test artist',
        album: 'Test album',
        cover: '${root.path}${Platform.pathSeparator}deleted.cover.jpg',
        source: 'offline',
        uri: audio.path,
        durationSeconds: 180,
      );
      final client = _ArtworkClient();
      final library = OfflineLibrary(documentsDirectory: () async => root);

      final updated = await library.ensureArtwork(
        track: track,
        baseUrl: 'https://luma.example/api',
        client: client,
      );

      expect(updated.cover, track.cover);
      expect(client.requests, isEmpty);
    },
  );

  test(
    'does not create video art when a downloaded track has no cover URL',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'luma-offline-empty-art-',
      );
      addTearDown(() => root.delete(recursive: true));
      final audio = File('${root.path}${Platform.pathSeparator}track.mp3');
      await audio.writeAsBytes([0x49, 0x44, 0x33]);
      final track = Track(
        id: 'ZyXwVuTs987',
        title: 'Empty cover',
        artist: 'Test artist',
        album: 'Test album',
        cover: '',
        source: 'offline',
        uri: audio.path,
        durationSeconds: 180,
      );
      final client = _ArtworkClient();
      final library = OfflineLibrary(documentsDirectory: () async => root);

      final updated = await library.ensureArtwork(
        track: track,
        baseUrl: 'https://luma.example/api',
        client: client,
      );

      expect(updated.cover, isEmpty);
      expect(client.requests, isEmpty);
    },
  );

  test('times out stalled audio body and removes partial download', () async {
    final root = await Directory.systemTemp.createTemp('luma-offline-test-');
    addTearDown(() => root.delete(recursive: true));
    final client = _StallingAudioClient();
    final library = OfflineLibrary(
      documentsDirectory: () async => root,
      responseTimeout: const Duration(seconds: 1),
      bodyIdleTimeout: const Duration(milliseconds: 40),
    );
    final track = Track(
      id: 'stalled-track',
      title: 'Stalled track',
      artist: 'Test artist',
      album: '',
      cover: '',
      source: 'online',
      uri: '',
      durationSeconds: 180,
    );

    await expectLater(
      library.download(
        track: track,
        baseUrl: 'https://luma.example/api',
        client: client,
      ),
      throwsA(isA<OfflineDownloadConnectionException>()),
    );

    expect(client.aborted, isTrue);
    final files = await Directory(
      '${root.path}${Platform.pathSeparator}luma-downloads',
    ).list().toList();
    expect(files, isEmpty);
  });

  test(
    'reports an upstream YouTube challenge separately from lost Internet',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'luma-offline-source-',
      );
      addTearDown(() => root.delete(recursive: true));
      final library = OfflineLibrary(documentsDirectory: () async => root);
      final track = Track(
        id: 'blocked-track',
        title: 'Blocked track',
        artist: 'Test artist',
        album: '',
        cover: '',
        source: 'online',
        uri: '',
        durationSeconds: 180,
      );

      await expectLater(
        library.download(
          track: track,
          baseUrl: 'http://127.0.0.1:8765',
          client: _SourceChallengeClient(),
        ),
        throwsA(
          isA<OfflineDownloadServiceException>().having(
            (error) => error.code,
            'code',
            'source_authentication_required',
          ),
        ),
      );

      final files = await Directory(
        '${root.path}${Platform.pathSeparator}luma-downloads',
      ).list().toList();
      expect(files, isEmpty);
    },
  );
}

class _StallingAudioClient extends http.BaseClient {
  bool aborted = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final abortTrigger = (request as http.AbortableRequest).abortTrigger;
    abortTrigger?.then((_) => aborted = true);
    final body = StreamController<List<int>>();
    scheduleMicrotask(() => body.add([0x49, 0x44, 0x33]));
    return http.StreamedResponse(
      body.stream,
      200,
      headers: const {'content-type': 'audio/mpeg', 'content-length': '1024'},
    );
  }
}

class _SourceChallengeClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      http.StreamedResponse(
        Stream.value(
          '{"error":"YouTube is asking the audio service to verify itself.","code":"source_authentication_required"}'
              .codeUnits,
        ),
        503,
        headers: const {'content-type': 'application/json'},
      );
}

class _ArtworkClient extends http.BaseClient {
  final requests = <Uri>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request.url);
    return http.StreamedResponse(
      Stream<List<int>>.value([0xff, 0xd8, 0xff, 0xd9]),
      200,
      request: request,
      headers: const {'content-type': 'image/jpeg'},
    );
  }
}
