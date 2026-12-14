import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/features/update/domain/app_update_policy.dart';

void main() {
  const validSha =
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';

  AppUpdatePolicy makePolicy({
    String appId = AppUpdatePolicy.expectedApplicationId,
    int latest = 150,
    int minimum = 140,
    String apkUrl = 'https://cdn.example.com/luma-150.apk',
    String sha256 = validSha,
    bool criticalSecurity = false,
  }) => AppUpdatePolicy(
    applicationId: appId,
    latestVersionCode: latest,
    latestVersionName: '0.6.105',
    minimumSupportedVersionCode: minimum,
    apkUrl: apkUrl,
    sha256: sha256,
    criticalSecurity: criticalSecurity,
  );

  group('evaluateUpdatePolicy', () {
    test('returns upToDate when current >= latest', () {
      final eval = evaluateUpdatePolicy(
        policy: makePolicy(latest: 145, minimum: 140),
        currentVersionCode: 145,
        isOffline: false,
      );
      expect(eval.status, UpdateStatus.upToDate);
      expect(eval.blocksOnlineFeatures, isFalse);
      expect(eval.allowsOfflinePlayback, isTrue);
    });

    test('returns optionalUpdate when minimum <= current < latest', () {
      final eval = evaluateUpdatePolicy(
        policy: makePolicy(latest: 150, minimum: 140),
        currentVersionCode: 145,
        isOffline: false,
      );
      expect(eval.status, UpdateStatus.optionalUpdate);
      expect(eval.blocksOnlineFeatures, isFalse);
      expect(eval.allowsOfflinePlayback, isTrue);
    });

    test('returns mandatoryOnlineBlocked when current < minimum online', () {
      final eval = evaluateUpdatePolicy(
        policy: makePolicy(latest: 150, minimum: 146),
        currentVersionCode: 145,
        isOffline: false,
      );
      expect(eval.status, UpdateStatus.mandatoryOnlineBlocked);
      expect(eval.blocksOnlineFeatures, isTrue);
      expect(eval.allowsOfflinePlayback, isTrue);
    });

    test('never blocks offline playback even when below minimum', () {
      final eval = evaluateUpdatePolicy(
        policy: makePolicy(latest: 150, minimum: 146, criticalSecurity: true),
        currentVersionCode: 145,
        isOffline: true,
      );
      expect(eval.status, UpdateStatus.offlineWithOutdatedCache);
      expect(eval.blocksOnlineFeatures, isFalse);
      expect(eval.allowsOfflinePlayback, isTrue);
      expect(eval.isCriticalSecurity, isTrue);
    });
  });

  group('AppUpdatePolicy validation', () {
    test('rejects non-HTTPS apkUrl and invalid sha256', () {
      expect(
        makePolicy(apkUrl: 'http://cdn.example.com/app.apk').hasValidDownloadSource,
        isFalse,
      );
      expect(makePolicy(sha256: 'abc123').hasValidDownloadSource, isFalse);
      expect(
        makePolicy(appId: 'com.other.app').isValidManifest,
        isFalse,
      );
      expect(makePolicy().hasValidDownloadSource, isTrue);
    });
  });
}
