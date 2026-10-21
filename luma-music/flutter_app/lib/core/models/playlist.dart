import 'track.dart';

class Playlist {
  final String id;
  final String name;
  final List<Track> tracks;
  final DateTime createdAt;

  const Playlist({
    required this.id,
    required this.name,
    required this.tracks,
    required this.createdAt,
  });

  Playlist copyWith({String? name, List<Track>? tracks}) => Playlist(
    id: id,
    name: name ?? this.name,
    tracks: tracks ?? this.tracks,
    createdAt: createdAt,
  );

  factory Playlist.fromJson(Map<String, dynamic> json) => Playlist(
    id: '${json['id'] ?? ''}',
    name: '${json['name'] ?? 'Playlist'}',
    tracks: (json['tracks'] as List<dynamic>? ?? [])
        .map((item) => Track.fromJson(Map<String, dynamic>.from(item as Map)))
        .toList(),
    createdAt: DateTime.tryParse('${json['createdAt'] ?? ''}') ?? DateTime.now(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'tracks': tracks.map((track) => track.toJson()).toList(),
    'createdAt': createdAt.toIso8601String(),
  };
}
