import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:luma_music_mobile/features/update/data/app_update_service.dart';
import 'package:luma_music_mobile/features/update/domain/app_update_policy.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('fetchPolicy caches valid manifest and throws on HTTP error', () async {
    final okClient = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'applicationId': 'com.lumamusic.app',
          'latestVersionCode': 146,
          'latestVersionName': '0.6.102',
          'minimumSupportedVersionCode': 140,
          'apkUrl': 'https://cdn.example.com/luma.apk',
          'sha256':
              'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
        }),
        200,
      ),
    );
    final service = AppUpdateService(
      okClient,
      serverOrigin: 'https://luma.example.com',
    );
    final policy = await service.fetchPolicy();
    expect(policy.latestVersionCode, 146);
    expect((await service.readCachedPolicy())?.latestVersionCode, 146);

    final failService = AppUpdateService(
      MockClient((_) async => http.Response('err', 503)),
      serverOrigin: 'https://luma.example.com',
    );
    expect(
      failService.fetchPolicy(),
      throwsA(
        isA<AppUpdateException>().having(
          (e) => e.code,
          'code',
          AppUpdateErrorCode.networkFailed,
        ),
      ),
    );
  });

  test('downloadAndVerifyApk verifies SHA-256 and deletes bad files', () async {
    final tempDir = await Directory.systemTemp.createTemp('luma_upd_test_');
    addTearDown(() => tempDir.delete(recursive: true));

    final payload = utf8.encode('fake-apk-bytes');
    final goodHash = sha256.convert(payload).toString();

    final okClient = MockClient.streaming(
      (request, _) async => http.StreamedResponse(
        Stream.value(payload),
        200,
        contentLength: payload.length,
      ),
    );
    final service = AppUpdateService(
      okClient,
      serverOrigin: 'https://luma.example.com',
    );

    final goodPolicy = AppUpdatePolicy(
      applicationId: 'com.lumamusic.app',
      latestVersionCode: 146,
      latestVersionName: '0.6.102',
      minimumSupportedVersionCode: 140,
      apkUrl: 'https://cdn.example.com/luma.apk',
      sha256: goodHash,
    );
    final file = await service.downloadAndVerifyApk(
      goodPolicy,
      cacheDirectoryOverride: tempDir,
    );
    expect(await file.exists(), isTrue);

    final badPolicy = AppUpdatePolicy(
      applicationId: 'com.lumamusic.app',
      latestVersionCode: 147,
      latestVersionName: '0.6.103',
      minimumSupportedVersionCode: 140,
      apkUrl: 'https://cdn.example.com/luma.apk',
      sha256: '0' * 64,
    );
    await expectLater(
      service.downloadAndVerifyApk(badPolicy, cacheDirectoryOverride: tempDir),
      throwsA(
        isA<AppUpdateException>().having(
          (e) => e.code,
          'code',
          AppUpdateErrorCode.checksumMismatch,
        ),
      ),
    );
    expect(
      await File('${tempDir.path}/apk-updates/luma-147.apk').exists(),
      isFalse,
    );
  });
}
