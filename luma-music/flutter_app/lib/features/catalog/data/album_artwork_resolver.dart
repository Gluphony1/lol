import 'dart:async';

import 'package:http/http.dart' as http;

import '../../../core/models/track.dart';
import 'luma_api.dart';

/// Resolves only visible video-backed covers and coalesces the requests that
/// arrive during a short scroll frame into one bounded backend lookup.
class AlbumArtworkResolver {
  AlbumArtworkResolver(this._client);

  final http.Client _client;
  final Map<String, _ArtworkCacheEntry> _cache = {};
  final Map<String, _PendingArtworkRequest> _queued = {};
  final Map<String, _PendingArtworkRequest> _inFlight = {};
  Timer? _flushTimer;
  bool _disposed = false;

  Future<String?> resolve(Track track, {required String baseUrl}) {
    if (_disposed ||
        baseUrl.trim().isEmpty ||
        !track.requiresAlbumArtworkResolution ||
        track.source == 'device') {
      return Future.value(null);
    }

    final cacheKey = _cacheKey(track);
    final cached = _cache[cacheKey];
    if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
      return Future.value(cached.cover);
    }
    if (cached != null) _cache.remove(cacheKey);

    final requestKey = '${baseUrl.trim()}|${track.id}';
    final pending = _queued[requestKey] ?? _inFlight[requestKey];
    if (pending != null) return pending.completer.future;

    final request = _PendingArtworkRequest(
      track: track,
      baseUrl: baseUrl.trim(),
      cacheKey: cacheKey,
    );
    _queued[requestKey] = request;
    _flushTimer ??= Timer(const Duration(milliseconds: 120), _flush);
    return request.completer.future;
  }

  Future<void> _flush() async {
    _flushTimer = null;
    if (_disposed || _queued.isEmpty) return;

    final entries = _queued.entries.take(12).toList(growable: false);
    final batch = <String, _PendingArtworkRequest>{};
    for (final entry in entries) {
      _queued.remove(entry.key);
      _inFlight[entry.key] = entry.value;
      batch[entry.key] = entry.value;
    }
    final first = batch.values.first;
    final api = LumaApi(_client, first.baseUrl);
    Map<String, String>? resolved;
    try {
      resolved = await api.resolveAlbumArtwork(
        batch.values.map((request) => request.track),
      );
    } catch (_) {
      // Leave the neutral artwork placeholder in place. A network failure is
      // retried after the next widget lifecycle instead of becoming a miss.
    }

    for (final entry in batch.entries) {
      _inFlight.remove(entry.key);
      final request = entry.value;
      final cover = resolved?[request.track.id];
      if (resolved != null) {
        _cache[request.cacheKey] = _ArtworkCacheEntry(
          cover: cover,
          expiresAt: DateTime.now().add(
            Duration(minutes: cover == null ? 10 : 24 * 60),
          ),
        );
      }
      if (!request.completer.isCompleted) request.completer.complete(cover);
    }
    _trimCache();
    if (_queued.isNotEmpty && !_disposed) {
      _flushTimer = Timer(const Duration(milliseconds: 120), _flush);
    }
  }

  String _cacheKey(Track track) =>
      '${track.albumId.trim().isEmpty ? track.id : track.albumId.trim()}|'
      '${track.title.trim().toLowerCase()}|${track.artist.trim().toLowerCase()}|'
      '${track.durationSeconds}';

  void _trimCache() {
    if (_cache.length <= 512) return;
    final now = DateTime.now();
    _cache.removeWhere((_, value) => now.isAfter(value.expiresAt));
    while (_cache.length > 512) {
      _cache.remove(_cache.keys.first);
    }
  }

  void dispose() {
    _disposed = true;
    _flushTimer?.cancel();
    _flushTimer = null;
    for (final request in [..._queued.values, ..._inFlight.values]) {
      if (!request.completer.isCompleted) request.completer.complete(null);
    }
    _queued.clear();
    _inFlight.clear();
    _cache.clear();
  }
}

class _ArtworkCacheEntry {
  const _ArtworkCacheEntry({required this.cover, required this.expiresAt});

  final String? cover;
  final DateTime expiresAt;
}

class _PendingArtworkRequest {
  _PendingArtworkRequest({
    required this.track,
    required this.baseUrl,
    required this.cacheKey,
  });

  final Track track;
  final String baseUrl;
  final String cacheKey;
  final Completer<String?> completer = Completer<String?>();
}
