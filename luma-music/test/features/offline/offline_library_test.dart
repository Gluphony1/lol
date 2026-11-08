import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../flutter_app/lib/core/models/track.dart';
import '../../../flutter_app/lib/features/offline/data/offline_library.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('aborts an idle stream and removes its partial download', () async {
    SharedPreferences.setMockInitialValues({});
    final temporaryRoot = await Directory.systemTemp.createTemp('luma-offline-test-');
    final body = StreamController<List<int>>();
    var requestAborted = false;
    final client = _StalledAudioClient(body, () => requestAborted = true);
    final library = OfflineLibrary(
      documentsDirectory: () async => temporaryRoot,
      responseTimeout: const Duration(seconds: 1),
      bodyIdleTimeout: const Duration(milliseconds: 40),
    );
    const track = Track(
      id: 'test-track',
      title: 'Test track',
      artist: 'Test artist',
      album: '',
      cover: '',
      source: 'online',
      uri: '',
      durationSeconds: 180,
    );

    try {
      body.add([0x49, 0x44, 0x33]);
      await expectLater(
        library.download(
          track: track,
          baseUrl: 'https://example.test',
          client: client,
        ),
        throwsA(isA<OfflineDownloadConnectionException>()),
      );

      expect(requestAborted, isTrue);
      final downloadDirectory = Directory('${temporaryRoot.path}/luma-downloads');
      expect(await downloadDirectory.list().toList(), isEmpty);
      expect(await library.load(), isEmpty);
    } finally {
      await body.close();
      client.close();
      await temporaryRoot.delete(recursive: true);
    }
  });
}

class _StalledAudioClient extends http.BaseClient {
  _StalledAudioClient(this.body, this.onAbort);

  final StreamController<List<int>> body;
  final void Function() onAbort;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final abortable = request as http.AbortableRequest;
    abortable.abortTrigger?.then((_) => onAbort());
    return http.StreamedResponse(
      body.stream,
      200,
      headers: const {
        'content-type': 'audio/mpeg',
        'content-length': '100',
      },
    );
  }
}
