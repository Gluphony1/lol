class Track {
  final String id;
  final String title;
  final String artist;
  final String album;
  final String cover;
  final String source;
  final String uri;
  final int durationSeconds;

  const Track({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.cover,
    required this.source,
    required this.uri,
    required this.durationSeconds,
  });

  bool get isLocal => source == 'device' || source == 'offline' || id.startsWith('local:');
  bool get isOffline => source == 'offline';

  Track copyWith({String? source, String? uri}) => Track(
    id: id,
    title: title,
    artist: artist,
    album: album,
    cover: cover,
    source: source ?? this.source,
    uri: uri ?? this.uri,
    durationSeconds: durationSeconds,
  );

  factory Track.fromJson(Map<String, dynamic> json) {
    final id = '${json['videoId'] ?? json['id'] ?? ''}';
    return Track(
      id: id,
      title: '${json['title'] ?? 'Sin título'}',
      artist: '${json['artist'] ?? 'Artista desconocido'}'.replaceAll('<unknown>', 'Artista desconocido'),
      album: '${json['album'] ?? ''}',
      cover: '${json['cover'] ?? (id.length == 11 ? 'https://i.ytimg.com/vi/$id/hqdefault.jpg' : '')}',
      source: '${json['source'] ?? 'online'}',
      uri: '${json['uri'] ?? ''}',
      durationSeconds: (json['durationSeconds'] as num?)?.round() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'videoId': id,
    'title': title,
    'artist': artist,
    'album': album,
    'cover': cover,
    'source': source,
    'uri': uri,
    'durationSeconds': durationSeconds,
  };
}
