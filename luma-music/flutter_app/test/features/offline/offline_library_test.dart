import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:luma_music_mobile/core/models/track.dart';
import 'package:luma_music_mobile/features/offline/data/offline_library.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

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
