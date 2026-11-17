class Track {
  final String id;
  final String title;
  final String artist;
  final String album;
  final String albumId;
  final String cover;
  final String source;
  final String uri;
  final int durationSeconds;
  final int modifiedAtSeconds;
  final String year;
  final String genre;

  const Track({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    this.albumId = '',
    required this.cover,
    required this.source,
    required this.uri,
    required this.durationSeconds,
    this.modifiedAtSeconds = 0,
    this.year = '',
    this.genre = '',
  });

  bool get isLocal =>
      source == 'device' || source == 'offline' || id.startsWith('local:');
  bool get isOffline => source == 'offline';

  Track copyWith({
    String? source,
    String? uri,
    String? cover,
    int? modifiedAtSeconds,
    String? year,
    String? genre,
  }) => Track(
    id: id,
    title: title,
    artist: artist,
    album: album,
    albumId: albumId,
    cover: cover ?? this.cover,
    source: source ?? this.source,
    uri: uri ?? this.uri,
    durationSeconds: durationSeconds,
    modifiedAtSeconds: modifiedAtSeconds ?? this.modifiedAtSeconds,
    year: year ?? this.year,
    genre: genre ?? this.genre,
  );

  factory Track.fromJson(Map<String, dynamic> json) {
    final id = '${json['videoId'] ?? json['id'] ?? ''}';
    final rawDuration = json['durationSeconds'];
    final durationSeconds = rawDuration is num
        ? rawDuration.round()
        : _durationFromText('${json['duration'] ?? ''}');
    final rawGenre = json['genre'];
    return Track(
      id: id,
      title: '${json['title'] ?? 'Sin título'}',
      artist: '${json['artist'] ?? 'Artista desconocido'}'.replaceAll(
        '<unknown>',
        'Artista desconocido',
      ),
      album: '${json['album'] ?? ''}',
      albumId: '${json['albumId'] ?? ''}',
      cover:
          '${json['cover'] ?? (id.length == 11 ? 'https://i.ytimg.com/vi/$id/hqdefault.jpg' : '')}',
      source: '${json['source'] ?? 'online'}',
      uri: '${json['uri'] ?? ''}',
      durationSeconds: durationSeconds,
      modifiedAtSeconds:
          (json['modifiedAtSeconds'] as num?)?.toInt() ??
          (json['dateModified'] as num?)?.toInt() ??
          0,
      year: '${json['year'] ?? json['releaseYear'] ?? ''}',
      genre: rawGenre is List
          ? rawGenre.map((item) => '$item').join(', ')
          : '${rawGenre ?? ''}',
    );
  }

  Map<String, dynamic> toJson() => {
    'videoId': id,
    'title': title,
    'artist': artist,
    'album': album,
    'albumId': albumId,
    'cover': cover,
    'source': source,
    'uri': uri,
    'durationSeconds': durationSeconds,
    'modifiedAtSeconds': modifiedAtSeconds,
    'year': year,
    'genre': genre,
  };

  static int _durationFromText(String value) {
    final parts = value.split(':').map(int.tryParse).toList();
    if (parts.isEmpty || parts.any((part) => part == null)) return 0;
    return parts.fold<int>(0, (total, part) => total * 60 + part!);
  }
}
