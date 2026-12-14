import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/app_update_policy.dart';

enum AppUpdateErrorCode {
  invalidManifest,
  networkFailed,
  checksumMismatch,
  cancelled,
  installFailed,
}

class AppUpdateException implements Exception {
  const AppUpdateException(this.code, this.message);

  final AppUpdateErrorCode code;
  final String message;

  @override
  String toString() => message;
}

enum AppUpdateInstallOutcome {
  installerLaunched,
  permissionRequired,
}

class AppBuildInfo {
  const AppBuildInfo({
    required this.packageName,
    required this.versionName,
    required this.versionCode,
  });

  final String packageName;
  final String versionName;
  final int versionCode;
}

class AppUpdateService {
  AppUpdateService(
    this._client, {
    required this.serverOrigin,
    MethodChannel? nativeChannel,
  }) : _native = nativeChannel ?? const MethodChannel('luma/native');

  static const _manifestOverride = String.fromEnvironment(
    'LUMA_UPDATE_MANIFEST_URL',
    defaultValue: '',
  );
  static const _cacheKey = 'luma-android-update-policy-v1';
  static const fallbackVersionCode = 145;
  static const fallbackVersionName = '0.6.101';

  final http.Client _client;
  final String serverOrigin;
  final MethodChannel _native;

  Uri get manifestUri {
    final override = _manifestOverride.trim();
    if (override.isNotEmpty) {
      final parsed = Uri.tryParse(override);
      if (parsed != null && parsed.scheme.toLowerCase() == 'https') {
        return parsed;
      }
    }
    final cleanOrigin = serverOrigin.replaceFirst(RegExp(r'/+$'), '');
    return Uri.parse('$cleanOrigin/api/luma/app-version');
  }

  Future<AppBuildInfo> readBuildInfo() async {
    try {
      final raw = await _native.invokeMapMethod<String, dynamic>(
        'getAppBuildInfo',
      );
      if (raw != null) {
        return AppBuildInfo(
          packageName:
              '${raw['packageName'] ?? AppUpdatePolicy.expectedApplicationId}',
          versionName: '${raw['versionName'] ?? fallbackVersionName}',
          versionCode:
              (raw['versionCode'] as num?)?.toInt() ?? fallbackVersionCode,
        );
      }
    } catch (_) {
      // Fallback for unit tests or non-Android environments.
    }
    return const AppBuildInfo(
      packageName: AppUpdatePolicy.expectedApplicationId,
      versionName: fallbackVersionName,
      versionCode: fallbackVersionCode,
    );
  }

  Future<AppUpdatePolicy?> readCachedPolicy() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cacheKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final policy = AppUpdatePolicy.fromJson(decoded);
        return policy.isValidManifest ? policy : null;
      }
    } catch (_) {}
    return null;
  }

  Future<void> cachePolicy(AppUpdatePolicy policy) async {
    if (!policy.isValidManifest) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cacheKey, jsonEncode(policy.toJson()));
  }

  Future<AppUpdatePolicy> fetchPolicy() async {
    final response = await _client
        .get(manifestUri, headers: const {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 10));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AppUpdateException(
        AppUpdateErrorCode.networkFailed,
        'Could not check for updates (HTTP ${response.statusCode}).',
      );
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const AppUpdateException(
        AppUpdateErrorCode.invalidManifest,
        'Update manifest is invalid.',
      );
    }
    final policy = AppUpdatePolicy.fromJson(decoded);
    if (!policy.isValidManifest) {
      throw const AppUpdateException(
        AppUpdateErrorCode.invalidManifest,
        'Update manifest does not match Luma Music.',
      );
    }
    await cachePolicy(policy);
    return policy;
  }

  Future<File> downloadAndVerifyApk(
    AppUpdatePolicy policy, {
    void Function(double progress)? onProgress,
    bool Function()? isCancelled,
    Directory? cacheDirectoryOverride,
  }) async {
    if (!policy.hasValidDownloadSource) {
      throw const AppUpdateException(
        AppUpdateErrorCode.invalidManifest,
        'Update download requires a valid HTTPS APK URL and SHA-256 checksum.',
      );
    }
    final uri = Uri.parse(policy.apkUrl.trim());
    final tempDir = cacheDirectoryOverride ?? await getTemporaryDirectory();
    final updatesDir = Directory('${tempDir.path}/apk-updates');
    await updatesDir.create(recursive: true);
    final targetFile = File(
      '${updatesDir.path}/luma-${policy.latestVersionCode}.apk',
    );
    if (await targetFile.exists()) {
      await targetFile.delete();
    }

    final request = http.Request('GET', uri);
    final streamed = await _client
        .send(request)
        .timeout(const Duration(seconds: 25));
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw AppUpdateException(
        AppUpdateErrorCode.networkFailed,
        'Could not download update (HTTP ${streamed.statusCode}).',
      );
    }

    final totalBytes = streamed.contentLength ?? 0;
    var received = 0;
    final sink = targetFile.openWrite();
    try {
      await for (final chunk in streamed.stream) {
        if (isCancelled?.call() == true) {
          throw const AppUpdateException(
            AppUpdateErrorCode.cancelled,
            'Update download was cancelled.',
          );
        }
        sink.add(chunk);
        received += chunk.length;
        if (totalBytes > 0) {
          onProgress?.call((received / totalBytes).clamp(0.0, 1.0));
        }
      }
      await sink.flush();
      await sink.close();
    } catch (error) {
      await sink.close();
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      rethrow;
    }

    final digest = await sha256.bind(targetFile.openRead()).first;
    if (digest.toString().toLowerCase() != policy.sha256.trim().toLowerCase()) {
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      throw const AppUpdateException(
        AppUpdateErrorCode.checksumMismatch,
        'Downloaded APK checksum verification failed.',
      );
    }
    return targetFile;
  }

  Future<AppUpdateInstallOutcome> triggerInstall(File apkFile) async {
    final canInstall =
        await _native.invokeMethod<bool>('canRequestPackageInstalls') ?? false;
    if (!canInstall) {
      return AppUpdateInstallOutcome.permissionRequired;
    }
    final launched =
        await _native.invokeMethod<bool>('installDownloadedApk', {
          'path': apkFile.path,
        }) ??
        false;
    if (!launched) {
      throw const AppUpdateException(
        AppUpdateErrorCode.installFailed,
        'Android could not open the package installer.',
      );
    }
    return AppUpdateInstallOutcome.installerLaunched;
  }

  Future<void> openUnknownSourcesSettings() async {
    await _native.invokeMethod<void>('openUnknownSourcesSettings');
  }
}
