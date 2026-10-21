import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/models/track.dart';

class OfflineLibrary {
  static const _indexKey = 'luma-flutter-offline';

  Future<List<Track>> load() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final parsed =
          jsonDecode(prefs.getString(_indexKey) ?? '[]') as List<dynamic>;
      final tracks = parsed
          .map((item) => Track.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList();
      return [
        for (final track in tracks)
          if (track.uri.isNotEmpty && await File(track.uri).exists()) track,
      ];
    } catch (_) {
      return [];
    }
  }

  Future<Track> download({
    required Track track,
    required String baseUrl,
    required http.Client client,
  }) async {
    if (track.isLocal) return track;
    final request = http.Request(
      'GET',
      Uri.parse('$baseUrl/stream').replace(queryParameters: {'id': track.id}),
    );
    final response = await client
        .send(request)
        .timeout(const Duration(minutes: 2));
    if (response.statusCode != 200) {
      throw HttpException('No se pudo descargar el audio.');
    }

    final directory = await _downloadDirectory();
    final extension = _extensionFor(response.headers['content-type']);
    final file = File(
      '${directory.path}${Platform.pathSeparator}${_safeName(track.id)}.$extension',
    );
    final sink = file.openWrite();
    try {
      await response.stream.pipe(sink);
    } catch (_) {
      await sink.close();
      if (await file.exists()) await file.delete();
      rethrow;
    }
    final saved = track.copyWith(source: 'offline', uri: file.path);
    final entries = await load();
    await _save([saved, ...entries.where((item) => item.id != saved.id)]);
    return saved;
  }

  Future<void> remove(Track track) async {
    if (track.uri.isNotEmpty) {
      final file = File(track.uri);
      if (await file.exists()) await file.delete();
    }
    await _save((await load()).where((item) => item.id != track.id).toList());
  }

  Future<void> _save(List<Track> tracks) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _indexKey,
      jsonEncode(tracks.map((item) => item.toJson()).toList()),
    );
  }

  Future<Directory> _downloadDirectory() async {
    final root = await getApplicationDocumentsDirectory();
    final directory = Directory(
      '${root.path}${Platform.pathSeparator}luma-downloads',
    );
    if (!await directory.exists()) await directory.create(recursive: true);
    return directory;
  }

  String _safeName(String value) =>
      value.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  String _extensionFor(String? contentType) {
    if (contentType?.contains('mpeg') ?? false) return 'mp3';
    if (contentType?.contains('mp4') ?? false) return 'm4a';
    if (contentType?.contains('webm') ?? false) return 'webm';
    return 'audio';
  }
}
