import '../../../core/models/track.dart';
import 'search_result.dart';

class AlbumDetails {
  const AlbumDetails({
    required this.id,
    required this.title,
    required this.artist,
    required this.cover,
    required this.year,
    required this.tracks,
  });

  final String id;
  final String title;
  final String artist;
  final String cover;
  final String year;
  final List<Track> tracks;

  factory AlbumDetails.fromJson(Map<String, dynamic> json) => AlbumDetails(
    id: '${json['id'] ?? ''}',
    title: '${json['title'] ?? 'Album'}',
    artist: '${json['artist'] ?? 'Unknown artist'}',
    cover: '${json['cover'] ?? ''}',
    year: '${json['year'] ?? ''}',
    tracks: (json['tracks'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Track.fromJson(Map<String, dynamic>.from(item)))
        .where((track) => track.id.isNotEmpty)
        .toList(growable: false),
  );
}

class ArtistDetails {
  const ArtistDetails({
    required this.id,
    required this.name,
    required this.cover,
    required this.albums,
    required this.topTracks,
  });

  final String id;
  final String name;
  final String cover;
  final List<SearchEntity> albums;
  final List<Track> topTracks;

  factory ArtistDetails.fromJson(Map<String, dynamic> json) {
    final artist = Map<String, dynamic>.from(
      json['artist'] as Map? ?? const {},
    );
    return ArtistDetails(
      id: '${artist['id'] ?? ''}',
      name: '${artist['title'] ?? artist['name'] ?? 'Artist'}',
      cover: '${artist['cover'] ?? ''}',
      albums: (json['albums'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => SearchEntity.fromJson(Map<String, dynamic>.from(item)))
          .where((album) => album.title.isNotEmpty && album.id.isNotEmpty)
          .toList(growable: false),
      topTracks: (json['topTracks'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => Track.fromJson(Map<String, dynamic>.from(item)))
          .where((track) => track.id.isNotEmpty)
          .toList(growable: false),
    );
  }
}
