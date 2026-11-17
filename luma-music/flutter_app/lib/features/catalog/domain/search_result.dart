import '../../../core/models/track.dart';

class SearchEntity {
  const SearchEntity({
    required this.type,
    required this.id,
    required this.title,
    required this.artist,
    required this.cover,
    this.year = '',
    this.subtitle = '',
  });

  final String type;
  final String id;
  final String title;
  final String artist;
  final String cover;
  final String year;
  final String subtitle;

  factory SearchEntity.fromJson(Map<String, dynamic> json) => SearchEntity(
    type: '${json['type'] ?? ''}',
    id: '${json['id'] ?? ''}',
    title: '${json['title'] ?? ''}',
    artist: '${json['artist'] ?? ''}',
    cover: '${json['cover'] ?? ''}',
    year: '${json['year'] ?? ''}',
    subtitle: '${json['subtitle'] ?? ''}',
  );
}

class SearchBundle {
  const SearchBundle({
    required this.tracks,
    required this.artists,
    required this.albums,
  });

  final List<Track> tracks;
  final List<SearchEntity> artists;
  final List<SearchEntity> albums;

  factory SearchBundle.fromJson(Map<String, dynamic> json) => SearchBundle(
    tracks: (json['tracks'] as List<dynamic>? ?? const [])
        .map((item) => Track.fromJson(Map<String, dynamic>.from(item as Map)))
        .where((track) => track.id.isNotEmpty)
        .toList(growable: false),
    artists: _entities(json['artists']),
    albums: _entities(json['albums']),
  );

  static List<SearchEntity> _entities(Object? raw) =>
      (raw as List<dynamic>? ?? const [])
          .map(
            (item) =>
                SearchEntity.fromJson(Map<String, dynamic>.from(item as Map)),
          )
          .where((entity) => entity.title.isNotEmpty)
          .toList(growable: false);
}
