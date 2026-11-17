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
    this.subscribers = '',
    this.bio = '',
    required this.albums,
    required this.singles,
    required this.topTracks,
    required this.collaborations,
  });

  final String id;
  final String name;
  final String cover;
  final String subscribers;
  final String bio;
  final List<SearchEntity> albums;
  final List<SearchEntity> singles;
  final List<Track> topTracks;
  final List<Track> collaborations;

  factory ArtistDetails.fromJson(Map<String, dynamic> json) {
    final artist = Map<String, dynamic>.from(
      json['artist'] as Map? ?? const {},
    );
    return ArtistDetails(
      id: '${artist['id'] ?? ''}',
      name: '${artist['title'] ?? artist['name'] ?? 'Artist'}',
      cover: '${artist['cover'] ?? ''}',
      subscribers: '${artist['subscribers'] ?? ''}',
      bio: '${artist['bio'] ?? artist['description'] ?? ''}',
      albums: (json['albums'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => SearchEntity.fromJson(Map<String, dynamic>.from(item)))
          .where((album) => album.title.isNotEmpty && album.id.isNotEmpty)
          .toList(growable: false),
      singles: (json['singles'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => SearchEntity.fromJson(Map<String, dynamic>.from(item)))
          .where((single) => single.title.isNotEmpty && single.id.isNotEmpty)
          .toList(growable: false),
      topTracks: (json['topTracks'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => Track.fromJson(Map<String, dynamic>.from(item)))
          .where((track) => track.id.isNotEmpty)
          .toList(growable: false),
      collaborations: (json['collaborations'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => Track.fromJson(Map<String, dynamic>.from(item)))
          .where((track) => track.id.isNotEmpty)
          .toList(growable: false),
    );
  }
}
