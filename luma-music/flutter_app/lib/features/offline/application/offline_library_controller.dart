import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../core/di/providers.dart';
import '../../../core/models/lyric_line.dart';
import '../../../core/models/track.dart';
import '../../catalog/data/luma_api.dart';
import '../data/offline_library.dart';

@immutable
class DownloadCollectionIssue {
  const DownloadCollectionIssue({
    required this.track,
    required this.message,
    this.skipped = false,
    this.retryable = true,
  });

  final Track track;
  final String message;
  final bool skipped;
  final bool retryable;
}

@immutable
class DownloadCollectionProgress {
  const DownloadCollectionProgress({
    required this.label,
    required this.total,
    required this.completed,
    required this.failed,
    required this.skipped,
    required this.isRunning,
    this.isCancelling = false,
    this.currentTitle,
    this.currentBytes = 0,
    this.currentTotalBytes,
    this.activeDownloads = 0,
    this.inFlightFraction = 0,
    this.message,
    this.issues = const [],
    this.canResume = false,
  });

  final String label;
  final int total;
  final int completed;
  final int failed;
  final int skipped;
  final bool isRunning;
  final bool isCancelling;
  final String? currentTitle;
  final int currentBytes;
  final int? currentTotalBytes;
  final int activeDownloads;
  final double inFlightFraction;
  final String? message;
  final List<DownloadCollectionIssue> issues;
  final bool canResume;

  int get downloaded => (completed - failed - skipped).clamp(0, total);

  double get fraction =>
      total == 0 ? 1 : ((completed + inFlightFraction) / total).clamp(0.0, 1.0);
}

final offlineDownloadQueueProvider =
    NotifierProvider<
      OfflineDownloadQueueController,
      DownloadCollectionProgress?
    >(OfflineDownloadQueueController.new);

class OfflineDownloadQueueController
    extends Notifier<DownloadCollectionProgress?> {
  static const _nativeChannel = MethodChannel('luma/native');
  static bool _nativeHandlerRegistered = false;
  static OfflineDownloadQueueController? _activeNotificationOwner;

  http.Client? _activeClient;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  final Map<String, String> _activeTitles = {};
  final Map<String, int> _activeBytes = {};
  final Map<String, int?> _activeTotals = {};
  final List<DownloadCollectionIssue> _issues = [];
  List<Track> _lastRequestedTracks = const [];
  String _lastRequestedLabel = '';
  String _lastBaseUrl = '';
  String _label = '';
  int _total = 0;
  int _completed = 0;
  int _failed = 0;
  int _skipped = 0;
  bool _cancelRequested = false;
  bool _connectionLost = false;
  bool _sourceUnavailable = false;
  bool _canResume = false;
  Completer<void>? _cancelSignal;
  String? _stopMessage;
  Duration _lastProgressEmission = Duration.zero;

  @override
  DownloadCollectionProgress? build() {
    _activeNotificationOwner = this;
    if (!_nativeHandlerRegistered) {
      _nativeHandlerRegistered = true;
      _nativeChannel.setMethodCallHandler((call) async {
        if (call.method == 'cancelCollectionDownload') {
          _activeNotificationOwner?.cancel();
        }
      });
    }
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen((
      results,
    ) {
      if (results.isEmpty ||
          results.every((result) => result == ConnectivityResult.none)) {
        // Android frequently emits a brief `none` event during Wi-Fi/cellular
        // handoffs or screen-off transitions; wait briefly and re-check before
        // aborting a large batch download.
        unawaited(
          Future<void>.delayed(const Duration(seconds: 6), () async {
            if (_activeClient == null || _cancelRequested) return;
            final current = await Connectivity().checkConnectivity();
            if (current.isEmpty ||
                current.every((result) => result == ConnectivityResult.none)) {
              _stopBatch(connectionLost: true);
            }
          }),
        );
      }
    });
    ref.onDispose(() {
      unawaited(_connectivitySubscription?.cancel() ?? Future<void>.value());
      if (!(_cancelSignal?.isCompleted ?? true)) _cancelSignal!.complete();
      _activeClient?.close();
    });
    return null;
  }

  Future<void> downloadCollection({
    required List<Track> tracks,
    required String label,
    required String baseUrl,
  }) async {
    if (state?.isRunning == true) return;

    _lastRequestedTracks = List.unmodifiable(tracks);
    _lastRequestedLabel = label;
    _lastBaseUrl = baseUrl;
    _canResume = false;
    _issues.clear();

    final savedIds = ref
        .read(offlineTracksProvider.notifier)
        .tracks
        .map((track) => track.id)
        .toSet();
    final seen = <String>{};
    final pending = tracks
        .where(
          (track) =>
              !track.isLocal &&
              track.id.isNotEmpty &&
              !savedIds.contains(track.id) &&
              seen.add(track.id),
        )
        .toList(growable: false);

    if (pending.isEmpty) {
      state = DownloadCollectionProgress(
        label: label,
        total: 0,
        completed: 0,
        failed: 0,
        skipped: 0,
        isRunning: false,
        issues: const [],
        canResume: false,
        message: 'All songs in $label are already downloaded.',
      );
      return;
    }

    _label = label;
    _total = pending.length;
    _completed = 0;
    _failed = 0;
    _skipped = 0;
    _cancelRequested = false;
    _connectionLost = false;
    _sourceUnavailable = false;
    _cancelSignal = Completer<void>();
    _stopMessage = null;
    _lastProgressEmission = Duration.zero;
    _activeTitles.clear();
    _activeBytes.clear();
    _activeTotals.clear();
    final progressClock = Stopwatch()..start();
    final batchClient = http.Client();
    _activeClient = batchClient;
    _emitProgress(isRunning: true);

    var cursor = 0;
    final library = ref.read(offlineTracksProvider.notifier);

    Future<void> downloadNext() async {
      while (!_cancelRequested) {
        final index = cursor++;
        if (index >= pending.length) return;
        final track = pending[index];
        _activeTitles[track.id] = track.title;
        _activeBytes[track.id] = 0;
        _activeTotals[track.id] = null;
        _emitProgress(isRunning: true);

        var downloaded = false;
        var failed = false;
        var skipped = false;
        String? rateLimitedTitle;
        var retryAfterSeconds = 0;
        try {
          await library.download(
            track,
            baseUrl: baseUrl,
            client: batchClient,
            onProgress: (receivedBytes, totalBytes) {
              if (_cancelRequested) return;
              _activeBytes[track.id] = receivedBytes;
              _activeTotals[track.id] = totalBytes;
              final elapsed = progressClock.elapsed;
              if (elapsed - _lastProgressEmission >=
                      const Duration(milliseconds: 350) ||
                  (totalBytes != null && receivedBytes >= totalBytes)) {
                _lastProgressEmission = elapsed;
                _emitProgress(isRunning: true);
              }
            },
          );
          downloaded = true;
        } catch (error) {
          if (_cancelRequested) {
            _skipped++;
            skipped = true;
            _issues.add(
              DownloadCollectionIssue(
                track: track,
                message: _connectionLost
                    ? 'Connection was lost during this download.'
                    : 'Download was cancelled before it finished.',
                skipped: true,
              ),
            );
          } else {
            if (error is OfflineSourceUnavailableException) {
              _sourceUnavailable = true;
              if (error.code == 'source_rate_limited') {
                _skipped++;
                skipped = true;
                rateLimitedTitle = track.title;
                retryAfterSeconds = error.retryAfterSeconds;
                _issues.add(
                  DownloadCollectionIssue(
                    track: track,
                    message: 'The source rate-limited this download.',
                    skipped: true,
                  ),
                );
              } else {
                _failed++;
                failed = true;
                _issues.add(
                  DownloadCollectionIssue(
                    track: track,
                    message: error.message,
                    retryable: error.code != 'source_download_unavailable',
                  ),
                );
              }
            } else if (error is OfflineDownloadConnectionException) {
              _failed++;
              failed = true;
              _issues.add(
                DownloadCollectionIssue(track: track, message: error.message),
              );
              _stopBatch(connectionLost: true);
            } else if (error is OfflineDownloadServiceException) {
              _failed++;
              failed = true;
              _issues.add(
                DownloadCollectionIssue(track: track, message: error.message),
              );
              _stopBatch(connectionLost: false, message: error.message);
            } else {
              _failed++;
              failed = true;
              _issues.add(
                DownloadCollectionIssue(track: track, message: '$error'),
              );
            }
          }
        } finally {
          _activeTitles.remove(track.id);
          _activeBytes.remove(track.id);
          _activeTotals.remove(track.id);
        }

        if (downloaded || failed || skipped) _completed++;
        if (rateLimitedTitle != null && !_cancelRequested) {
          final waitSeconds = retryAfterSeconds > 15 ? retryAfterSeconds : 15;
          final message =
              'Skipped $rateLimitedTitle · cooling down for ${waitSeconds}s';
          _emitProgress(isRunning: true, message: message);
          await Future.any<void>([
            Future<void>.delayed(Duration(seconds: waitSeconds)),
            _cancelSignal!.future,
          ]);
        }
        _emitProgress(
          isRunning: true,
          isCancelling: _cancelRequested,
          message: _connectionLost
              ? 'Connection lost · stopping downloads…'
              : _cancelRequested
              ? 'Stopping downloads…'
              : null,
        );
      }
    }

    try {
      await downloadNext();
    } finally {
      batchClient.close();
      if (identical(_activeClient, batchClient)) _activeClient = null;
      progressClock.stop();
    }

    final savedCount = _completed - _failed - _skipped;
    final currentSavedIds = library.tracks.map((track) => track.id).toSet();
    final unsavedIds = _lastRequestedTracks
        .where((track) => !track.isLocal && !currentSavedIds.contains(track.id))
        .map((track) => track.id)
        .toSet();
    final unsavedCount = unsavedIds.length;
    _canResume =
        (_connectionLost || _cancelRequested || _stopMessage != null) &&
        unsavedCount > 0;
    final message =
        _stopMessage ??
        (_connectionLost
            ? 'Connection lost · $savedCount saved, $unsavedCount still need downloading.'
            : _cancelRequested
            ? 'Download cancelled · $savedCount saved, $unsavedCount still need downloading.'
            : _failed == 0 && _skipped == 0
            ? '$label is ready offline.'
            : _skipped > 0
            ? '$label: $savedCount downloaded, $_skipped skipped after rate limits, $_failed could not be saved.'
            : _sourceUnavailable
            ? '$label: $savedCount downloaded, $_failed could not be saved. One or more sources are unavailable for offline download; try streaming while connected.'
            : '$label: $savedCount downloaded, $_failed could not be saved.');
    _emitProgress(isRunning: false, message: message);
  }

  Future<void> resumeInterrupted() async {
    if (state?.canResume != true || state?.isRunning == true) return;
    await downloadCollection(
      tracks: _lastRequestedTracks,
      label: _lastRequestedLabel,
      baseUrl: _lastBaseUrl,
    );
  }

  Future<void> retryFailed() async {
    if (state?.isRunning == true) return;
    final seen = <String>{};
    final retryTracks = _issues
        .where((issue) => issue.retryable && seen.add(issue.track.id))
        .map((issue) => issue.track)
        .toList(growable: false);
    if (retryTracks.isEmpty) return;
    await downloadCollection(
      tracks: retryTracks,
      label: _lastRequestedLabel,
      baseUrl: _lastBaseUrl,
    );
  }

  void cancel() => _stopBatch(connectionLost: false);

  void _stopBatch({required bool connectionLost, String? message}) {
    if (_activeClient == null || state?.isRunning != true || _cancelRequested) {
      return;
    }
    _cancelRequested = true;
    _connectionLost = connectionLost;
    _stopMessage = message;
    if (!(_cancelSignal?.isCompleted ?? true)) _cancelSignal!.complete();
    _emitProgress(
      isRunning: true,
      isCancelling: true,
      message:
          message ??
          (connectionLost
              ? 'Connection lost · stopping downloads…'
              : 'Stopping downloads…'),
    );
    _activeClient?.close();
  }

  void _emitProgress({
    required bool isRunning,
    bool isCancelling = false,
    String? message,
  }) {
    final activeIds = _activeTitles.keys.toList(growable: false);
    final firstActiveId = activeIds.isEmpty ? null : activeIds.first;
    var inFlightFraction = 0.0;
    for (final id in activeIds) {
      final totalBytes = _activeTotals[id];
      if (totalBytes == null || totalBytes <= 0) continue;
      inFlightFraction +=
          (_activeBytes[id] ?? 0) / totalBytes.clamp(1, 1 << 62);
    }
    state = DownloadCollectionProgress(
      label: _label,
      total: _total,
      completed: _completed,
      failed: _failed,
      skipped: _skipped,
      isRunning: isRunning,
      isCancelling: isCancelling,
      currentTitle: firstActiveId == null ? null : _activeTitles[firstActiveId],
      currentBytes: firstActiveId == null
          ? 0
          : _activeBytes[firstActiveId] ?? 0,
      currentTotalBytes: firstActiveId == null
          ? null
          : _activeTotals[firstActiveId],
      activeDownloads: activeIds.length,
      inFlightFraction: inFlightFraction,
      message: message,
      issues: List.unmodifiable(_issues),
      canResume: _canResume,
    );
    _syncNativeDownloadNotification(
      isRunning: isRunning,
      currentTitle: firstActiveId == null ? '' : (_activeTitles[firstActiveId] ?? ''),
    );
  }

  void _syncNativeDownloadNotification({
    required bool isRunning,
    required String currentTitle,
  }) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    if (isRunning) {
      unawaited(
        _nativeChannel.invokeMethod<void>('updateDownloadNotification', {
          'label': _label,
          'completed': _completed,
          'total': _total,
          'title': currentTitle,
        }).catchError((Object _) {}),
      );
    } else {
      unawaited(
        _nativeChannel
            .invokeMethod<void>('stopDownloadNotification')
            .catchError((Object _) {}),
      );
    }
  }

  void dismiss() => state = null;
}

final offlineTracksProvider =
    AsyncNotifierProvider<OfflineLibraryController, List<Track>>(
      OfflineLibraryController.new,
    );

class OfflineSourceUnavailableException implements Exception {
  const OfflineSourceUnavailableException(
    this.message, {
    this.code = '',
    this.retryAfterSeconds = 0,
  });

  final String message;
  final String code;
  final int retryAfterSeconds;

  @override
  String toString() => message;
}

class OfflineLibraryController extends AsyncNotifier<List<Track>> {
  @override
  Future<List<Track>> build() => ref.read(offlineLibraryProvider).load();

  Future<Track> download(
    Track track, {
    required String baseUrl,
    http.Client? client,
    void Function(int receivedBytes, int? totalBytes)? onProgress,
  }) async {
    final library = ref.read(offlineLibraryProvider);
    final http.Client downloadClient;
    if (client == null) {
      downloadClient = ref.read(httpClientProvider);
    } else {
      downloadClient = client;
    }
    Track saved;
    try {
      saved = await library.download(
        track: track,
        baseUrl: baseUrl,
        client: downloadClient,
        onProgress: onProgress,
      );
    } on OfflineDownloadServiceException catch (error) {
      if (error.code == 'source_download_unavailable' ||
          error.code == 'source_rate_limited' ||
          error.code == 'source_authentication_required') {
        throw OfflineSourceUnavailableException(
          error.message,
          code: error.code,
          retryAfterSeconds: error.retryAfterSeconds,
        );
      }
      rethrow;
    }
    final savedCover = Uri.tryParse(saved.cover.trim());
    if (saved.isOffline &&
        (saved.cover.trim().isEmpty ||
            savedCover?.scheme == 'http' ||
            savedCover?.scheme == 'https')) {
      try {
        final artworkPath = await ref
            .read(localAudioRepositoryProvider)
            .artworkFor(saved);
        if (artworkPath != null) {
          saved = await library.persistEmbeddedArtwork(
            track: saved,
            artworkPath: artworkPath,
          );
        }
      } catch (_) {
        // Missing embedded artwork must never fail an audio download.
      }
    }
    final current = _tracks;
    state = AsyncData([saved, ...current.where((item) => item.id != saved.id)]);
    unawaited(
      _cacheLyrics(track, library, ref.read(httpClientProvider), baseUrl),
    );
    return saved;
  }

  Future<Track> persistEmbeddedArtwork({
    required Track track,
    required String artworkPath,
  }) async {
    final saved = await ref
        .read(offlineLibraryProvider)
        .persistEmbeddedArtwork(track: track, artworkPath: artworkPath);
    if (saved.cover != track.cover) {
      final current = _tracks;
      state = AsyncData([
        saved,
        ...current.where((item) => item.id != saved.id),
      ]);
    }
    return saved;
  }

  Future<void> _cacheLyrics(
    Track track,
    OfflineLibrary library,
    http.Client client,
    String baseUrl,
  ) async {
    try {
      final response = await LumaApi(
        client,
        baseUrl,
      ).lyrics(track).timeout(const Duration(seconds: 18));
      final lines = response
          .map(LyricLine.fromJson)
          .where((line) => line.text.isNotEmpty)
          .toList(growable: false);
      if (lines.isNotEmpty) await library.saveLyrics(track, lines);
    } catch (_) {
      // Audio downloads stay usable if lyrics are missing or the request fails.
    }
  }

  Future<void> remove(Track track) async {
    await removeMany([track]);
  }

  Future<void> removeMany(List<Track> tracks) async {
    if (tracks.isEmpty) return;
    await ref.read(offlineLibraryProvider).removeMany(tracks);
    final current = _tracks;
    final removedIds = tracks.map((track) => track.id).toSet();
    state = AsyncData(
      current.where((track) => !removedIds.contains(track.id)).toList(),
    );
  }

  Future<Track> ensureArtwork(
    Track track, {
    required String baseUrl,
    http.Client? client,
  }) async {
    final saved = await ref
        .read(offlineLibraryProvider)
        .ensureArtwork(
          track: track,
          baseUrl: baseUrl,
          client: client ?? ref.read(httpClientProvider),
        );
    if (saved.cover != track.cover) {
      final current = _tracks;
      state = AsyncData([
        saved,
        ...current.where((item) => item.id != saved.id),
      ]);
    }
    return saved;
  }

  Future<Track> cacheArtworkForSystem(
    Track track, {
    required String baseUrl,
    http.Client? client,
  }) => ref
      .read(offlineLibraryProvider)
      .cacheArtworkForSystem(
        track: track,
        baseUrl: baseUrl,
        client: client ?? ref.read(httpClientProvider),
      );

  List<Track> get tracks => _tracks;

  List<Track> get _tracks => switch (state) {
    AsyncData(:final value) => value,
    _ => const <Track>[],
  };
}
