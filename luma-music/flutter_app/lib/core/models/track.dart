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

  static final RegExp _topicSuffixPattern = RegExp(
    r'\s+-\s+topic$',
    caseSensitive: false,
  );

  /// Artist label cleaned of YouTube auto-generated `" - Topic"` channel suffixes.
  String get displayArtist {
    final cleaned = artist.replaceFirst(_topicSuffixPattern, '').trim();
    return cleaned.isEmpty ? artist : cleaned;
  }

  /// True when the available artwork is a video frame rather than square
  /// release art. Downloaded YouTube tracks may keep the original frame under
  /// a local `.cover.*` path, so album-art resolution must also run for those
  /// cached files even when catalog metadata contains an album ID.
  bool get usesVideoThumbnailArtwork {
    final value = cover.trim();
    if (value.startsWith('data:image/')) return false;
    if (value.toLowerCase().contains('.cover.embedded.')) return false;
    final normalizedPath = value.toLowerCase().replaceAll('\\', '/');
    // Old releases cached unverified catalog thumbnails in luma-downloads
    // with an `.album.cover.*` filename. Only the dedicated resolver cache
    // (`luma-album-artwork`) is authoritative; a filename alone is not proof
    // that the image is release artwork.
    if (normalizedPath.contains('/luma-album-artwork/')) return false;
    if (normalizedPath.contains('.album.')) {
      return source == 'offline' &&
          normalizedPath.contains('/luma-downloads/') &&
          normalizedPath.contains('.album.cover.');
    }
    final isVideoBackedTrack = RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id);
    if (value.isEmpty) return source != 'device' && isVideoBackedTrack;
    final uri = Uri.tryParse(value);
    final host = uri?.host.toLowerCase();
    if (host == 'i.ytimg.com' || host == 'img.youtube.com') return true;
    // YouTube Music likes can expose a video thumbnail through Google's image
    // CDN. Without an album identity, send it through the release resolver
    // instead of showing a plausible-looking but incorrect video still.
    if (isVideoBackedTrack &&
        source != 'device' &&
        albumId.trim().isEmpty &&
        (host == 'yt3.googleusercontent.com' ||
            host == 'lh3.googleusercontent.com')) {
      return true;
    }
    if (host?.isNotEmpty ?? false) return false;
    final isCachedOfflineCover =
        source == 'offline' && value.toLowerCase().contains('.cover.');
    return source != 'device' &&
        isVideoBackedTrack &&
        (albumId.trim().isEmpty || isCachedOfflineCover);
  }

  /// True when a YouTube-backed track needs catalog artwork resolved. This
  /// includes legacy video-frame covers and tracks whose cover is missing.
  bool get requiresAlbumArtworkResolution {
    if (usesVideoThumbnailArtwork) return true;
    return cover.trim().isEmpty &&
        source != 'device' &&
        RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id);
  }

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
    final suppliedCover = '${json['cover'] ?? ''}'.trim();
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
      cover: _normalizedCover(suppliedCover, id),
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

  static String _normalizedCover(String cover, String trackId) {
    final uri = Uri.tryParse(cover);
    if (uri == null ||
        !{'i.ytimg.com', 'img.youtube.com'}.contains(uri.host.toLowerCase())) {
      return cover.isNotEmpty
          ? cover
          : trackId.length == 11
          ? 'https://i.ytimg.com/vi/$trackId/hqdefault.jpg'
          : '';
    }
    final segments = uri.pathSegments;
    if (segments.length < 3 ||
        !{'vi', 'vi_webp', 'an_webp'}.contains(segments.first)) {
      return cover;
    }
    final coverVideoId = segments[1];
    if (trackId.length == 11 &&
        RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(trackId) &&
        coverVideoId != trackId) {
      return 'https://i.ytimg.com/vi/$trackId/hqdefault.jpg';
    }
    return cover;
  }

  static int _durationFromText(String value) {
    final parts = value.split(':').map(int.tryParse).toList();
    if (parts.isEmpty || parts.any((part) => part == null)) return 0;
    return parts.fold<int>(0, (total, part) => total * 60 + part!);
  }
}
