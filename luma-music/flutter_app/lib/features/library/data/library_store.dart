import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/models/track.dart';
import '../../../core/models/playlist.dart';

class LibraryStore {
  static const _likedKey = 'luma-flutter-liked';
  static const _recentKey = 'luma-flutter-recent';
  static const _volumeKey = 'luma-flutter-volume';
  static const _playlistsKey = 'luma-flutter-playlists';

  Future<List<Track>> readTracks(String key) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final decoded = jsonDecode(prefs.getString(key) ?? '[]') as List<dynamic>;
      return decoded.map((item) => Track.fromJson(Map<String, dynamic>.from(item as Map))).toList();
    } catch (_) {
      return [];
    }
  }

  Future<LibrarySnapshot> load() async {
    final prefs = await SharedPreferences.getInstance();
    return LibrarySnapshot(
      liked: await readTracks(_likedKey),
      recent: await readTracks(_recentKey),
      playlists: await _readPlaylists(),
      volume: (prefs.getDouble(_volumeKey) ?? .58).clamp(0.0, 1.0).toDouble(),
    );
  }

  Future<void> save({
    required List<Track> liked,
    required List<Track> recent,
    required List<Playlist> playlists,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_likedKey, jsonEncode(liked.map((item) => item.toJson()).toList()));
    await prefs.setString(_recentKey, jsonEncode(recent.map((item) => item.toJson()).toList()));
    await prefs.setString(_playlistsKey, jsonEncode(playlists.map((item) => item.toJson()).toList()));
  }

  Future<void> saveVolume(double value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_volumeKey, value);
  }

  Future<List<Playlist>> _readPlaylists() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final decoded = jsonDecode(prefs.getString(_playlistsKey) ?? '[]') as List<dynamic>;
      return decoded
          .map((item) => Playlist.fromJson(Map<String, dynamic>.from(item as Map)))
          .where((playlist) => playlist.id.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }
}

class LibrarySnapshot {
  final List<Track> liked;
  final List<Track> recent;
  final List<Playlist> playlists;
  final double volume;

  const LibrarySnapshot({
    required this.liked,
    required this.recent,
    required this.playlists,
    required this.volume,
  });
}
