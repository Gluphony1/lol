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

/// A delayed typeahead response remains valid when the same query was just
/// submitted for full results. Different queries must never reuse it.
bool isSameSearchQuery(String requested, String active) =>
    requested.trim().toLowerCase() == active.trim().toLowerCase();

/// Keeps the better-ranked typeahead matches at the front of full results,
/// then appends any additional catalog tracks without repeating video IDs.
List<Track> mergePreferredSearchTracks({
  required Iterable<Track> preferred,
  required Iterable<Track> catalog,
}) {
  final seenIds = <String>{};
  return [...preferred, ...catalog]
      .where((track) => track.id.trim().isNotEmpty && seenIds.add(track.id))
      .toList(growable: false);
}

/// Keeps the typeahead entity order and removes duplicate artist/album rows
/// when the complete catalog response arrives.
List<SearchEntity> mergePreferredSearchEntities({
  required Iterable<SearchEntity> preferred,
  required Iterable<SearchEntity> catalog,
}) {
  final seenKeys = <String>{};
  return [...preferred, ...catalog]
      .where((entity) {
        final type = entity.type.trim().toLowerCase();
        final id = entity.id.trim().toLowerCase();
        final key = id.isNotEmpty
            ? '$type:$id'
            : '$type:${entity.title.trim().toLowerCase()}:${entity.artist.trim().toLowerCase()}';
        return entity.title.trim().isNotEmpty && seenKeys.add(key);
      })
      .toList(growable: false);
}
