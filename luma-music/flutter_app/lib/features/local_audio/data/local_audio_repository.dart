import 'dart:io';

import 'package:flutter/services.dart';

import '../../../core/models/track.dart';
import '../../../core/models/lyric_line.dart';

/// Android boundary for MediaStore and user-selected document URIs.
class LocalAudioRepository {
  static const _channel = MethodChannel('luma/native');
  final Map<String, Future<String?>> _artworkRequests = {};

  Future<List<Track>> loadLibrary() async {
    final rows =
        await _channel.invokeMethod<List<dynamic>>('loadLibrary') ?? [];
    return _tracks(rows);
  }

  Future<List<Track>> pickAudioFiles() async {
    final rows =
        await _channel.invokeMethod<List<dynamic>>('pickAudioFiles') ?? [];
    return _tracks(rows);
  }

  Future<String?> artworkFor(Track track) {
    if (!track.isLocal || track.uri.isEmpty) return Future.value(null);
    return _artworkRequests.putIfAbsent(track.id, () async {
      try {
        final path = await _channel.invokeMethod<String>('getAudioArtwork', {
          'id': track.id,
          'uri': track.uri,
        });
        return path != null && await File(path).exists() ? path : null;
      } on PlatformException {
        return null;
      }
    });
  }

  Future<List<LyricLine>> lyricsFor(Track track) async {
    final uri = Uri.tryParse(track.uri);
    if (uri?.scheme == 'content') {
      try {
        final bytes = await _channel.invokeMethod<Uint8List>(
          'readAudioId3Tag',
          {'uri': track.uri},
        );
        if (bytes != null) return LyricLine.parseId3v2(bytes);
      } on PlatformException {
        return const [];
      }
      return const [];
    }

    final file = _audioFile(track.uri);
    if (file == null || !await file.exists()) return const [];
    final extensionIndex = file.path.lastIndexOf('.');
    final separatorIndex = file.path.lastIndexOf(Platform.pathSeparator);
    final basePath = extensionIndex > separatorIndex
        ? file.path.substring(0, extensionIndex)
        : file.path;
    final lrcFile = File('$basePath.lrc');
    if (await lrcFile.exists()) {
      try {
        final lrc = LyricLine.parseLrc(await lrcFile.readAsString());
        if (lrc.isNotEmpty) return lrc;
      } on FileSystemException {
        // Fall back to embedded MP3 lyrics when the sidecar is unreadable.
      }
    }

    final extension = file.path.split('.').last.toLowerCase();
    if (extension != 'mp3') return const [];
    try {
      final header = await file
          .openRead(0, 2 * 1024 * 1024)
          .fold<List<int>>(<int>[], (bytes, chunk) => bytes..addAll(chunk));
      return LyricLine.parseId3v2(header);
    } on FileSystemException {
      return const [];
    }
  }

  File? _audioFile(String value) {
    if (value.isEmpty) return null;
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

  List<Track> _tracks(List<dynamic> rows) {
    final tracks = rows.whereType<Map>().map(
      (row) => Track.fromJson(Map<String, dynamic>.from(row)),
    );
    return merge(const [], tracks);
  }

  /// De-duplicates MediaStore and document-picker entries for the same file.
  ///
  /// Their content URIs and IDs differ even when they refer to one audio file,
  /// so use normalized tags and duration as a second identity signal.
  static List<Track> merge(Iterable<Track> existing, Iterable<Track> incoming) {
    final result = <Track>[];
    final ids = <String>{};
    final candidatesByTitleAndDuration = <(String, int), List<Track>>{};
    for (final track in [...existing, ...incoming]) {
      if (track.id.isEmpty || ids.contains(track.id)) continue;

      final title = _normalize(track.title);
      var isDuplicateAudio = false;
      if (title.isNotEmpty) {
        final firstDuration = track.durationSeconds > 3
            ? track.durationSeconds - 3
            : 0;
        final lastDuration = track.durationSeconds + 3;
        for (
          var duration = firstDuration;
          duration <= lastDuration && !isDuplicateAudio;
          duration++
        ) {
          final bucket = candidatesByTitleAndDuration[(title, duration)];
          if (bucket == null) continue;
          isDuplicateAudio = bucket.any(
            (candidate) => _sameAudio(candidate, track),
          );
        }
      }

      if (isDuplicateAudio) continue;
      result.add(track);
      ids.add(track.id);
      if (title.isNotEmpty) {
        candidatesByTitleAndDuration
            .putIfAbsent((title, track.durationSeconds), () => <Track>[])
            .add(track);
      }
    }
    return result;
  }

  static bool _sameAudio(Track first, Track second) {
    final firstTitle = _normalize(first.title);
    if (firstTitle.isEmpty || firstTitle != _normalize(second.title)) {
      return false;
    }

    // Providers often round duration differently, so permit a small drift.
    if ((first.durationSeconds - second.durationSeconds).abs() > 3) {
      return false;
    }

    final firstArtist = _normalizeArtist(first.artist);
    final secondArtist = _normalizeArtist(second.artist);
    if (firstArtist.isNotEmpty &&
        secondArtist.isNotEmpty &&
        firstArtist != secondArtist) {
      return false;
    }

    final firstAlbum = _normalize(first.album);
    final secondAlbum = _normalize(second.album);
    return firstAlbum.isEmpty ||
        secondAlbum.isEmpty ||
        firstAlbum == secondAlbum;
  }

  static String _normalizeArtist(String value) {
    final normalized = _normalize(value);
    const unknownArtists = {
      '',
      'unknown',
      'unknown artist',
      'artista desconocido',
      'desconocido',
      '<unknown>',
    };
    return unknownArtists.contains(normalized) ? '' : normalized;
  }

  static String _normalize(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
}
