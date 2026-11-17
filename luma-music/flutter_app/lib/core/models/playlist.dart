import 'track.dart';

class Playlist {
  final String id;
  final String name;
  final String description;
  final String coverUrl;
  final List<Track> tracks;
  final DateTime createdAt;
  final bool published;
  final int accentColorIndex;

  const Playlist({
    required this.id,
    required this.name,
    this.description = '',
    this.coverUrl = '',
    required this.tracks,
    required this.createdAt,
    this.published = false,
    this.accentColorIndex = -1,
  });

  Playlist copyWith({
    String? name,
    String? description,
    String? coverUrl,
    List<Track>? tracks,
    bool? published,
    int? accentColorIndex,
  }) => Playlist(
    id: id,
    name: name ?? this.name,
    description: description ?? this.description,
    coverUrl: coverUrl ?? this.coverUrl,
    tracks: tracks ?? this.tracks,
    createdAt: createdAt,
    published: published ?? this.published,
    accentColorIndex: accentColorIndex ?? this.accentColorIndex,
  );

  factory Playlist.fromJson(Map<String, dynamic> json) {
    final rawCreatedAt = json['createdAt'];
    final createdAt = rawCreatedAt is num
        ? DateTime.fromMillisecondsSinceEpoch(rawCreatedAt.toInt())
        : DateTime.tryParse('$rawCreatedAt') ?? DateTime.now();
    return Playlist(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? 'Playlist'}',
      description: '${json['description'] ?? ''}',
      coverUrl: '${json['coverUrl'] ?? ''}',
      tracks: (json['tracks'] as List<dynamic>? ?? [])
          .map((item) => Track.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList(),
      createdAt: createdAt,
      published: json['published'] == true,
      accentColorIndex: (json['accentColorIndex'] as num?)?.toInt() ?? -1,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'coverUrl': coverUrl,
    'tracks': tracks.map((track) => track.toJson()).toList(),
    'createdAt': createdAt.millisecondsSinceEpoch,
    'published': published,
    'accentColorIndex': accentColorIndex,
  };
}
