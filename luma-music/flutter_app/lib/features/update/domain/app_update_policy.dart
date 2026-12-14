/// Remote Android version policy and offline-safe evaluation rules.
class AppUpdatePolicy {
  const AppUpdatePolicy({
    required this.applicationId,
    required this.latestVersionCode,
    required this.latestVersionName,
    required this.minimumSupportedVersionCode,
    required this.apkUrl,
    required this.sha256,
    this.releaseNotes = '',
    this.criticalSecurity = false,
  });

  static const expectedApplicationId = 'com.lumamusic.app';
  static final RegExp _sha256Pattern = RegExp(r'^[a-f0-9]{64}$');

  final String applicationId;
  final int latestVersionCode;
  final String latestVersionName;
  final int minimumSupportedVersionCode;
  final String apkUrl;
  final String sha256;
  final String releaseNotes;
  final bool criticalSecurity;

  bool get isValidManifest =>
      applicationId == expectedApplicationId &&
      latestVersionCode > 0 &&
      minimumSupportedVersionCode > 0;

  bool get hasValidDownloadSource {
    final uri = Uri.tryParse(apkUrl.trim());
    return isValidManifest &&
        uri != null &&
        uri.scheme.toLowerCase() == 'https' &&
        uri.host.isNotEmpty &&
        _sha256Pattern.hasMatch(sha256.trim().toLowerCase());
  }

  factory AppUpdatePolicy.fromJson(Map<String, dynamic> json) => AppUpdatePolicy(
    applicationId: '${json['applicationId'] ?? expectedApplicationId}'.trim(),
    latestVersionCode: (json['latestVersionCode'] as num?)?.toInt() ?? 0,
    latestVersionName: '${json['latestVersionName'] ?? ''}'.trim(),
    minimumSupportedVersionCode:
        (json['minimumSupportedVersionCode'] as num?)?.toInt() ?? 1,
    apkUrl: '${json['apkUrl'] ?? ''}'.trim(),
    sha256: '${json['sha256'] ?? ''}'.trim().toLowerCase(),
    releaseNotes: '${json['releaseNotes'] ?? ''}'.trim(),
    criticalSecurity: json['criticalSecurity'] == true,
  );

  Map<String, dynamic> toJson() => {
    'applicationId': applicationId,
    'latestVersionCode': latestVersionCode,
    'latestVersionName': latestVersionName,
    'minimumSupportedVersionCode': minimumSupportedVersionCode,
    'apkUrl': apkUrl,
    'sha256': sha256,
    'releaseNotes': releaseNotes,
    'criticalSecurity': criticalSecurity,
  };
}

enum UpdateStatus {
  upToDate,
  optionalUpdate,
  mandatoryOnlineBlocked,
  offlineWithOutdatedCache,
}

class UpdateEvaluation {
  const UpdateEvaluation({
    required this.status,
    required this.blocksOnlineFeatures,
    required this.allowsOfflinePlayback,
    this.policy,
    this.isCriticalSecurity = false,
  });

  final UpdateStatus status;
  final bool blocksOnlineFeatures;
  final bool allowsOfflinePlayback;
  final AppUpdatePolicy? policy;
  final bool isCriticalSecurity;
}

UpdateEvaluation evaluateUpdatePolicy({
  required AppUpdatePolicy? policy,
  required int currentVersionCode,
  required bool isOffline,
}) {
  if (policy == null || !policy.isValidManifest) {
    return const UpdateEvaluation(
      status: UpdateStatus.upToDate,
      blocksOnlineFeatures: false,
      allowsOfflinePlayback: true,
    );
  }
  if (isOffline) {
    final outdated = currentVersionCode < policy.minimumSupportedVersionCode;
    return UpdateEvaluation(
      status: outdated
          ? UpdateStatus.offlineWithOutdatedCache
          : UpdateStatus.upToDate,
      blocksOnlineFeatures: false,
      allowsOfflinePlayback: true,
      policy: policy,
      isCriticalSecurity: outdated && policy.criticalSecurity,
    );
  }
  if (currentVersionCode < policy.minimumSupportedVersionCode) {
    return UpdateEvaluation(
      status: UpdateStatus.mandatoryOnlineBlocked,
      blocksOnlineFeatures: true,
      allowsOfflinePlayback: true,
      policy: policy,
      isCriticalSecurity: policy.criticalSecurity,
    );
  }
  if (currentVersionCode < policy.latestVersionCode) {
    return UpdateEvaluation(
      status: UpdateStatus.optionalUpdate,
      blocksOnlineFeatures: false,
      allowsOfflinePlayback: true,
      policy: policy,
    );
  }
  return UpdateEvaluation(
    status: UpdateStatus.upToDate,
    blocksOnlineFeatures: false,
    allowsOfflinePlayback: true,
    policy: policy,
  );
}
