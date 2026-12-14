import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/models/track.dart';
import '../../../core/models/lyric_line.dart';

class OfflineLibrary {
  static const _indexKey = 'luma-flutter-offline';
  static const _albumArtworkCacheKey = 'luma-flutter-album-artwork-cache';

  OfflineLibrary({
    Future<Directory> Function()? documentsDirectory,
    Future<Directory> Function()? supportDirectory,
    this._responseTimeout = const Duration(seconds: 75),
    this._bodyIdleTimeout = const Duration(seconds: 20),
  }) : _documentsDirectory =
           documentsDirectory ?? getApplicationDocumentsDirectory,
       _supportDirectory = supportDirectory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _documentsDirectory;
  final Future<Directory> Function() _supportDirectory;
  final Duration _responseTimeout;
  final Duration _bodyIdleTimeout;
  final Map<String, Future<Track>> _pendingDownloads = {};
  final Map<String, Future<Track>> _pendingArtwork = {};
  final Map<String, Future<Track>> _pendingEmbeddedArtwork = {};
  final Map<String, Future<String?>> _pendingAlbumArtwork = {};
  Future<void> _indexWriteTail = Future<void>.value();
  Future<void> _albumArtworkWriteTail = Future<void>.value();

  Future<List<Track>> load() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final parsed =
          jsonDecode(prefs.getString(_indexKey) ?? '[]') as List<dynamic>;
      final tracks = parsed
          .map((item) => Track.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList();
      final available = <Track>[];
      for (final track in tracks) {
        final file = _fileFromStoredUri(track.uri);
        if (file != null && await file.exists()) {
          available.add(track.copyWith(uri: file.path));
        }
      }
      return available;
    } catch (_) {
      return [];
    }
  }

  /// Returns the local album-art override shared by all lists and profiles.
  /// It is keyed by source video ID because the same recording can be liked,
  /// downloaded, queued, and shown in recent history as separate Track values.
  Future<String?> cachedAlbumArtworkPath(String trackId) async {
    if (trackId.trim().isEmpty) return null;
    final prefs = await SharedPreferences.getInstance();
    final overrides = _readAlbumArtworkOverrides(
      prefs.getString(_albumArtworkCacheKey),
    );
    final path = overrides[trackId];
    if (path == null || path.isEmpty) return null;
    try {
      if (await File(path).exists()) return path;
    } catch (_) {
      // Drop stale files created by a previous install or interrupted write.
    }
    overrides.remove(trackId);
    await prefs.setString(_albumArtworkCacheKey, jsonEncode(overrides));
    return null;
  }

  /// Downloads resolved square release artwork into app-private storage so it
  /// remains available to likes and offline tracks after connectivity ends.
  Future<String?> cacheResolvedAlbumArtwork({
    required String trackId,
    required String artworkUrl,
    required String baseUrl,
    required http.Client client,
  }) async {
    final artworkUri = Uri.tryParse(artworkUrl.trim());
    if (trackId.trim().isEmpty ||
        artworkUri?.scheme != 'https' ||
        !{
          'yt3.googleusercontent.com',
          'lh3.googleusercontent.com',
        }.contains(artworkUri?.host.toLowerCase())) {
      return null;
    }
    final existing = await cachedAlbumArtworkPath(trackId);
    if (existing != null) return existing;
    final pending = _pendingAlbumArtwork[trackId];
    if (pending != null) return pending;
    final operation = () async {
      final directory = await _albumArtworkDirectory();
      final path = await _cacheArtwork(
        artworkUri.toString(),
        '${_safeName(trackId)}.album',
        directory,
        baseUrl,
        client,
      );
      if (path == null) return null;
      await _rememberAlbumArtwork(trackId, path);
      return path;
    }();
    _pendingAlbumArtwork[trackId] = operation;
    try {
      return await operation;
    } finally {
      if (identical(_pendingAlbumArtwork[trackId], operation)) {
        _pendingAlbumArtwork.remove(trackId);
      }
    }
  }

  Future<Track> download({
    required Track track,
    required String baseUrl,
    required http.Client client,
    void Function(int receivedBytes, int? totalBytes)? onProgress,
  }) async {
    if (track.isLocal) return track;
    final pending = _pendingDownloads[track.id];
    if (pending != null) return pending;

    final download = _download(
      track: track,
      baseUrl: baseUrl,
      client: client,
      onProgress: onProgress,
    );
    _pendingDownloads[track.id] = download;
    try {
      return await download;
    } finally {
      if (identical(_pendingDownloads[track.id], download)) {
        _pendingDownloads.remove(track.id);
      }
    }
  }

  Future<Track> _download({
    required Track track,
    required String baseUrl,
    required http.Client client,
    void Function(int receivedBytes, int? totalBytes)? onProgress,
  }) async {
    final abort = Completer<void>();
    final request = http.AbortableRequest(
      'GET',
      Uri.parse('$baseUrl/download').replace(queryParameters: {'id': track.id}),
      abortTrigger: abort.future,
    );
    final directory = await _downloadDirectory();
    final baseName = _safeName(track.id);
    // Fetch artwork while the audio stream is downloading so the image does
    // not add a second full network wait to a completed song download.
    final cachedAlbumArtwork = await cachedAlbumArtworkPath(track.id);
    final fallbackCoverUrl = track.cover.trim().isNotEmpty
        ? track.cover.trim()
        : RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(track.id)
        ? 'https://i.ytimg.com/vi/${track.id}/hqdefault.jpg'
        : '';
    final Future<String?> artworkFuture = cachedAlbumArtwork != null
        ? Future.value(cachedAlbumArtwork)
        : fallbackCoverUrl.isEmpty
        ? Future.value(null)
        : _cacheArtwork(
            fallbackCoverUrl,
            track.usesVideoThumbnailArtwork
                ? '$baseName.cover'
                : '$baseName.album',
            directory,
            baseUrl,
            client,
          );
    final temporaryFile = File(
      '${directory.path}${Platform.pathSeparator}$baseName.part',
    );
    if (await temporaryFile.exists()) await temporaryFile.delete();
    IOSink? sink;
    try {
      final response = await client.send(request).timeout(_responseTimeout);
      if (response.statusCode != 200) {
        final responseText = utf8.decode(
          await response.stream.toBytes(),
          allowMalformed: true,
        );
        Map<String, dynamic> payload = const {};
        try {
          final responseBody = jsonDecode(responseText);
          if (responseBody is Map) {
            payload = Map<String, dynamic>.from(responseBody);
          }
        } on FormatException {
          // Some reverse proxies return an HTML error page instead of JSON.
        }
        final code = '${payload['code'] ?? ''}';
        final message = '${payload['error'] ?? ''}'.trim();
        if (code == 'source_download_unavailable' ||
            code == 'source_rate_limited' ||
            code == 'source_authentication_required') {
          final retryAfterSeconds =
              int.tryParse(response.headers['retry-after'] ?? '') ?? 0;
          throw OfflineDownloadServiceException(
            code: code,
            message: message.isEmpty
                ? 'Source unavailable for offline download. Try streaming while connected.'
                : message,
            retryAfterSeconds: retryAfterSeconds,
          );
        }
        if (response.statusCode == 429) {
          throw OfflineDownloadServiceException(
            code: 'source_rate_limited',
            message: message.isEmpty
                ? 'The audio source is temporarily rate-limiting downloads.'
                : message,
            retryAfterSeconds:
                int.tryParse(response.headers['retry-after'] ?? '') ?? 0,
          );
        }
        if (response.statusCode == 408 || response.statusCode >= 500) {
          throw OfflineDownloadServiceException(
            // A failed response for one track should be reported and skipped;
            // it must not abort the remaining items in a collection download.
            code: 'source_download_unavailable',
            message: message.isEmpty
                ? 'The audio service could not provide this song.'
                : message,
          );
        }
        throw HttpException('No se pudo descargar el audio.');
      }

      final totalBytes = int.tryParse(response.headers['content-length'] ?? '');
      var receivedBytes = 0;
      sink = temporaryFile.openWrite();
      await for (final chunk in response.stream.timeout(_bodyIdleTimeout)) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        onProgress?.call(receivedBytes, totalBytes);
      }
      await sink.flush();
      await sink.close();
      if (!await temporaryFile.exists() || await temporaryFile.length() == 0) {
        throw const FileSystemException('The downloaded audio is empty.');
      }
      final extension = await _extensionFor(
        response.headers['content-type'],
        temporaryFile,
      );
      final file = File(
        '${directory.path}${Platform.pathSeparator}$baseName.$extension',
      );
      if (await file.exists()) await file.delete();
      await temporaryFile.rename(file.path);
      final artworkPath =
          await artworkFuture ?? await cachedAlbumArtworkPath(track.id);
      final saved = track.copyWith(
        source: 'offline',
        uri: file.path,
        cover: artworkPath ?? track.cover,
      );
      await _upsertIndexEntry(saved);
      return saved;
    } catch (error) {
      if (!abort.isCompleted) abort.complete();
      try {
        await sink?.close();
      } catch (_) {
        // The stream may already have closed the sink after a write failure.
      }
      if (await temporaryFile.exists()) await temporaryFile.delete();
      // The image request is deliberately non-fatal to the audio download.
      unawaited(artworkFuture.catchError((_) => null));
      if (error is OfflineDownloadConnectionException) rethrow;
      if (error is TimeoutException ||
          error is SocketException ||
          error is http.ClientException) {
        throw const OfflineDownloadConnectionException(
          'Connection interrupted while downloading audio.',
        );
      }
      rethrow;
    }
  }

  /// Caches artwork for downloads created by older builds when connectivity
  /// is available. Failure leaves the track playable and is never fatal.
  Future<Track> ensureArtwork({
    required Track track,
    required String baseUrl,
    required http.Client client,
  }) async {
    if (!track.isOffline) return track;
    final cachedAlbumArtwork = await cachedAlbumArtworkPath(track.id);
    if (cachedAlbumArtwork != null) {
      if (track.cover == cachedAlbumArtwork) return track;
      final updated = track.copyWith(cover: cachedAlbumArtwork);
      await _upsertIndexEntry(updated);
      return updated;
    }
    // A cached YouTube frame is not a release cover. Keep the offline
    // placeholder or embedded art until the catalog resolver finds album art.
    if (track.usesVideoThumbnailArtwork) return track;
    final cover = track.cover.trim();
    final uri = Uri.tryParse(cover);
    String? artworkUrl;
    if (uri?.scheme == 'https') {
      artworkUrl = cover;
    } else if (uri?.scheme == 'http' && _isTrustedArtworkHost(uri!.host)) {
      artworkUrl = uri.replace(scheme: 'https').toString();
    } else if (cover.startsWith('data:image/')) {
      return track;
    } else {
      final localCover = _fileFromStoredUri(cover);
      if (localCover != null && await localCover.exists()) return track;
    }
    if (artworkUrl == null) return track;
    return _cacheArtworkForTrack(
      track: track,
      baseUrl: baseUrl,
      client: client,
      directory: _downloadDirectory,
      persistInLibrary: true,
      artworkUrl: artworkUrl,
      albumArtwork: true,
    );
  }

  bool _isTrustedArtworkHost(String host) {
    final normalized = host.toLowerCase();
    return normalized == 'i.ytimg.com' ||
        normalized == 'img.youtube.com' ||
        normalized.endsWith('.googleusercontent.com');
  }

  Future<Track> persistEmbeddedArtwork({
    required Track track,
    required String artworkPath,
  }) {
    if (!track.isOffline || track.id.isEmpty) return Future.value(track);
    final pending = _pendingEmbeddedArtwork[track.id];
    if (pending != null) return pending;
    final operation = _persistEmbeddedArtwork(track, artworkPath);
    _pendingEmbeddedArtwork[track.id] = operation;
    return operation.whenComplete(() {
      if (identical(_pendingEmbeddedArtwork[track.id], operation)) {
        _pendingEmbeddedArtwork.remove(track.id);
      }
    });
  }

  Future<Track> _persistEmbeddedArtwork(Track track, String artworkPath) async {
    final source = File(artworkPath);
    if (!await source.exists()) return track;

    final currentCover = _fileFromStoredUri(track.cover);
    if (currentCover != null && await currentCover.exists()) return track;

    final directory = await _downloadDirectory();
    final artwork = File(
      '${directory.path}${Platform.pathSeparator}${_safeName(track.id)}.cover.embedded.jpg',
    );
    if (!await artwork.exists() || await artwork.length() == 0) {
      final temporary = File(
        '${artwork.path}.${DateTime.now().microsecondsSinceEpoch}.part',
      );
      try {
        await source.copy(temporary.path);
        if (await artwork.exists()) await artwork.delete();
        await temporary.rename(artwork.path);
      } finally {
        if (await temporary.exists()) await temporary.delete();
      }
    }

    final updated = track.copyWith(cover: artwork.path);
    await _upsertIndexEntry(updated);
    return updated;
  }

  /// Gives Android's media notification a local artwork URI. System surfaces
  /// do not consistently load remote cover URLs, especially after Luma leaves
  /// the foreground. Temporary storage keeps ordinary streaming from turning
  /// every played song into an offline download.
  Future<Track> cacheArtworkForSystem({
    required Track track,
    required String baseUrl,
    required http.Client client,
  }) async {
    if (track.cover.trim().isEmpty) return track;
    return _cacheArtworkForTrack(
      track: track,
      baseUrl: baseUrl,
      client: client,
      directory: _systemArtworkDirectory,
      persistInLibrary: false,
    );
  }

  Future<Track> _cacheArtworkForTrack({
    required Track track,
    required String baseUrl,
    required http.Client client,
    required Future<Directory> Function() directory,
    required bool persistInLibrary,
    String? artworkUrl,
    bool albumArtwork = false,
  }) async {
    final existingCover = _fileFromStoredUri(track.cover);
    if (existingCover != null && await existingCover.exists()) return track;
    final pending = _pendingArtwork[track.id];
    if (pending != null) return pending;
    final operation = () async {
      final targetDirectory = await directory();
      final path = await _cacheArtwork(
        artworkUrl ?? track.cover,
        '${_safeName(track.id)}${albumArtwork ? '.album' : ''}',
        targetDirectory,
        baseUrl,
        client,
      );
      if (path == null) return track;
      if (!persistInLibrary) {
        await _pruneSystemArtworkCache(targetDirectory, keepPath: path);
      }
      final updated = track.copyWith(cover: path);
      if (persistInLibrary) await _upsertIndexEntry(updated);
      return updated;
    }();
    _pendingArtwork[track.id] = operation;
    try {
      return await operation;
    } finally {
      if (identical(_pendingArtwork[track.id], operation)) {
        _pendingArtwork.remove(track.id);
      }
    }
  }

  Future<Directory> _systemArtworkDirectory() async {
    // Notification artwork must survive the app leaving memory. Temporary
    // storage may be cleared by Android before the media session is restored.
    final root = await _supportDirectory();
    final directory = Directory(
      '${root.path}${Platform.pathSeparator}luma-artwork',
    );
    if (!await directory.exists()) await directory.create(recursive: true);
    return directory;
  }

  Future<Directory> _albumArtworkDirectory() async {
    final root = await _supportDirectory();
    final directory = Directory(
      '${root.path}${Platform.pathSeparator}luma-album-artwork',
    );
    if (!await directory.exists()) await directory.create(recursive: true);
    return directory;
  }

  Map<String, String> _readAlbumArtworkOverrides(String? encoded) {
    try {
      final parsed = jsonDecode(encoded ?? '{}');
      if (parsed is! Map) return <String, String>{};
      return parsed.map(
        (key, value) => MapEntry('$key', value is String ? value : ''),
      )..removeWhere((_, path) => path.isEmpty);
    } catch (_) {
      return <String, String>{};
    }
  }

  Future<void> _rememberAlbumArtwork(String trackId, String path) {
    final operation = _albumArtworkWriteTail.then((_) async {
      final prefs = await SharedPreferences.getInstance();
      final overrides = _readAlbumArtworkOverrides(
        prefs.getString(_albumArtworkCacheKey),
      );
      overrides.remove(trackId);
      overrides[trackId] = path;
      while (overrides.length > 2000) {
        overrides.remove(overrides.keys.first);
      }
      await prefs.setString(_albumArtworkCacheKey, jsonEncode(overrides));
    });
    _albumArtworkWriteTail = operation.catchError((_) {});
    return operation;
  }

  Future<void> _pruneSystemArtworkCache(
    Directory directory, {
    required String keepPath,
  }) async {
    try {
      final entries = <({File file, DateTime modified})>[];
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File || !entity.path.contains('.cover.')) continue;
        final stat = await entity.stat();
        entries.add((file: entity, modified: stat.modified));
      }
      if (entries.length <= 120) return;
      entries.sort((a, b) => b.modified.compareTo(a.modified));
      var kept = 0;
      for (final entry in entries) {
        if (entry.file.path == keepPath || kept < 119) {
          kept++;
          continue;
        }
        try {
          await entry.file.delete();
        } catch (_) {
          // A stale artwork file is harmless if Android still has it open.
        }
      }
    } catch (_) {
      // Cache maintenance must never block playback or notification updates.
    }
  }

  Future<String?> _cacheArtwork(
    String coverUrl,
    String baseName,
    Directory directory,
    String baseUrl,
    http.Client client,
  ) async {
    final parsedCover = Uri.tryParse(coverUrl.trim());
    if (parsedCover == null || parsedCover.scheme != 'https') return null;
    // The backend validates the upstream host and image response, avoiding an
    // arbitrary-URL fetch from the app.
    final request = Uri.parse(baseUrl)
        .resolve('/artwork')
        .replace(
          queryParameters: {'url': parsedCover.toString(), 'size': '512'},
        );
    File? temporary;
    try {
      final response = await client
          .get(request)
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200 ||
          !(response.headers['content-type'] ?? '').toLowerCase().startsWith(
            'image/',
          ) ||
          response.bodyBytes.isEmpty ||
          response.bodyBytes.length > 8 * 1024 * 1024) {
        return null;
      }
      final extension = _imageExtension(response.headers['content-type']);
      final file = File(
        '${directory.path}${Platform.pathSeparator}$baseName.cover.$extension',
      );
      temporary = File('${file.path}.part');
      await temporary.writeAsBytes(response.bodyBytes, flush: true);
      if (await file.exists()) await file.delete();
      await temporary.rename(file.path);
      return file.path;
    } catch (_) {
      return null;
    } finally {
      try {
        if (temporary != null && await temporary.exists()) {
          await temporary.delete();
        }
      } catch (_) {
        // Artwork cleanup must never fail an otherwise valid audio download.
      }
    }
  }

  Future<void> _upsertIndexEntry(Track track) {
    final operation = _indexWriteTail.then((_) async {
      final entries = await load();
      await _save([track, ...entries.where((item) => item.id != track.id)]);
    });
    _indexWriteTail = operation.catchError((_) {});
    return operation;
  }

  Future<void> remove(Track track) => removeMany([track]);

  Future<void> removeMany(List<Track> tracks) async {
    if (tracks.isEmpty) return;
    final downloadDirectory = await _downloadDirectory();
    final downloadPrefix = '${downloadDirectory.path}${Platform.pathSeparator}';
    final filesToDelete = <String, File>{};
    for (final track in tracks) {
      final audio = _fileFromStoredUri(track.uri);
      if (audio != null) filesToDelete[audio.path] = audio;
      final artwork = _fileFromStoredUri(track.cover);
      if (track.isOffline &&
          artwork != null &&
          artwork.path.startsWith(downloadPrefix)) {
        filesToDelete[artwork.path] = artwork;
      }
      final lyrics = await _lyricsFile(track.id);
      final currentLyrics = await _lyricsFile(track.id, currentVersion: true);
      filesToDelete[lyrics.path] = lyrics;
      filesToDelete[currentLyrics.path] = currentLyrics;
    }
    for (final file in filesToDelete.values) {
      if (await file.exists()) await file.delete();
    }

    final removedIds = tracks.map((track) => track.id).toSet();
    final operation = _indexWriteTail.then((_) async {
      final entries = await load();
      await _save(
        entries.where((track) => !removedIds.contains(track.id)).toList(),
      );
    });
    _indexWriteTail = operation.catchError((_) {});
    await operation;
  }

  Future<List<LyricLine>> readLyrics(Track track) async {
    final currentFile = await _lyricsFile(track.id, currentVersion: true);
    final legacyFile = await _lyricsFile(track.id);
    final file = await currentFile.exists() ? currentFile : legacyFile;
    if (await file.exists()) {
      try {
        final parsed = jsonDecode(await file.readAsString());
        if (parsed is List) {
          return List.unmodifiable(
            parsed
                .whereType<Map>()
                .map(
                  (line) => LyricLine.fromJson(Map<String, dynamic>.from(line)),
                )
                .where((line) => line.text.isNotEmpty),
          );
        }
      } catch (_) {
        // Read a legacy LRC sidecar below if the JSON file is incomplete.
      }
    }

    if (!track.isOffline) return const [];
    final baseName = _safeName(track.id);
    final directory = await _downloadDirectory();
    final lrc = File('${directory.path}${Platform.pathSeparator}$baseName.lrc');
    if (!await lrc.exists()) return const [];
    try {
      return LyricLine.parseLrc(await lrc.readAsString());
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveLyrics(Track track, List<LyricLine> lines) async {
    if (lines.isEmpty) return;
    final file = await _lyricsFile(track.id, currentVersion: true);
    await file.writeAsString(
      jsonEncode(lines.map((line) => line.toJson()).toList(growable: false)),
      flush: true,
    );
  }

  Future<bool> hasCurrentLyrics(Track track) async =>
      (await _lyricsFile(track.id, currentVersion: true)).exists();

  Future<void> _save(List<Track> tracks) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _indexKey,
      jsonEncode(tracks.map((item) => item.toJson()).toList()),
    );
  }

  Future<Directory> _downloadDirectory() async {
    final root = await _documentsDirectory();
    final directory = Directory(
      '${root.path}${Platform.pathSeparator}luma-downloads',
    );
    if (!await directory.exists()) await directory.create(recursive: true);
    return directory;
  }

  Future<File> _lyricsFile(
    String trackId, {
    bool currentVersion = false,
  }) async {
    final directory = await _downloadDirectory();
    final suffix = currentVersion ? '.lyrics.v2.json' : '.lyrics.json';
    return File(
      '${directory.path}${Platform.pathSeparator}${_safeName(trackId)}$suffix',
    );
  }

  String _safeName(String value) =>
      value.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  String _imageExtension(String? contentType) {
    final mime = (contentType ?? '').split(';').first.trim().toLowerCase();
    return switch (mime) {
      'image/png' => 'png',
      'image/webp' => 'webp',
      'image/gif' => 'gif',
      _ => 'jpg',
    };
  }

  File? _fileFromStoredUri(String value) {
    if (value.isEmpty) return null;
    // Uri.tryParse treats a Windows drive letter as a URI scheme. Keep local
    // file paths usable by desktop builds and filesystem-backed tests.
    if (RegExp(r'^[A-Za-z]:[\\/]').hasMatch(value)) return File(value);
    final uri = Uri.tryParse(value);
    if (uri?.scheme == 'content') return null;
    if (uri?.scheme == 'file') {
      try {
        return File(uri!.toFilePath());
      } catch (_) {
        return null;
      }
    }
    if (uri?.hasScheme == true) return null;
    return File(value);
  }

  Future<String> _extensionFor(String? contentType, File file) async {
    final type = (contentType ?? '').split(';').first.trim().toLowerCase();
    if (type == 'audio/mpeg' || type == 'audio/mp3' || type == 'audio/x-mp3') {
      return 'mp3';
    }
    if (type == 'audio/mp4' || type == 'audio/x-m4a' || type == 'video/mp4') {
      return 'm4a';
    }
    if (type == 'audio/webm' || type == 'video/webm') return 'webm';
    if (type == 'audio/ogg' ||
        type == 'audio/opus' ||
        type == 'application/ogg') {
      return 'ogg';
    }
    if (type == 'audio/aac' || type == 'audio/aacp') return 'aac';
    if (type == 'audio/wav' || type == 'audio/x-wav') return 'wav';

    final header = await file
        .openRead(0, 16)
        .fold<List<int>>(<int>[], (bytes, chunk) => bytes..addAll(chunk));
    if (header.length >= 8 &&
        header[4] == 0x66 &&
        header[5] == 0x74 &&
        header[6] == 0x79 &&
        header[7] == 0x70) {
      return 'm4a';
    }
    if (header.length >= 4 &&
        header[0] == 0x1a &&
        header[1] == 0x45 &&
        header[2] == 0xdf &&
        header[3] == 0xa3) {
      return 'webm';
    }
    if (header.length >= 4 &&
        header[0] == 0x4f &&
        header[1] == 0x67 &&
        header[2] == 0x67 &&
        header[3] == 0x53) {
      return 'ogg';
    }
    if (header.length >= 12 &&
        header[0] == 0x52 &&
        header[1] == 0x49 &&
        header[2] == 0x46 &&
        header[3] == 0x46 &&
        header[8] == 0x57 &&
        header[9] == 0x41 &&
        header[10] == 0x56 &&
        header[11] == 0x45) {
      return 'wav';
    }
    if (header.length >= 3 &&
        header[0] == 0x49 &&
        header[1] == 0x44 &&
        header[2] == 0x33) {
      return 'mp3';
    }
    if (header.length >= 2 && header[0] == 0xff && (header[1] & 0xe0) == 0xe0) {
      return 'mp3';
    }
    throw const FileSystemException(
      'Downloaded data is not a supported audio file.',
    );
  }
}

class OfflineDownloadConnectionException implements Exception {
  const OfflineDownloadConnectionException(this.message);

  final String message;

  @override
  String toString() => message;
}

class OfflineDownloadServiceException implements Exception {
  const OfflineDownloadServiceException({
    required this.code,
    required this.message,
    this.retryAfterSeconds = 0,
  });

  final String code;
  final String message;
  final int retryAfterSeconds;

  @override
  String toString() => message;
}
