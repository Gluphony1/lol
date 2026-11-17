import '../../../core/models/track.dart';

class SpotifyArtistProfile {
  const SpotifyArtistProfile({
    required this.id,
    required this.name,
    required this.cover,
    required this.bio,
    required this.followers,
    required this.monthlyListeners,
    required this.spotifyUrl,
  });

  final String id;
  final String name;
  final String cover;
  final String bio;
  final int followers;
  final int monthlyListeners;
  final String spotifyUrl;

  factory SpotifyArtistProfile.fromJson(Map<String, dynamic> json) =>
      SpotifyArtistProfile(
        id: '${json['id'] ?? ''}',
        name: '${json['name'] ?? 'Artist'}',
        cover: '${json['cover'] ?? ''}',
        bio: '${json['bio'] ?? ''}',
        followers: (json['followers'] as num?)?.toInt() ?? 0,
        monthlyListeners: (json['monthlyListeners'] as num?)?.toInt() ?? 0,
        spotifyUrl: '${json['spotifyUrl'] ?? ''}',
      );
}

class SpotifyRelease {
  const SpotifyRelease({
    required this.id,
    required this.title,
    required this.type,
    required this.cover,
    required this.spotifyUrl,
  });

  final String id;
  final String title;
  final String type;
  final String cover;
  final String spotifyUrl;

  factory SpotifyRelease.fromJson(Map<String, dynamic> json) => SpotifyRelease(
    id: '${json['id'] ?? ''}',
    title: '${json['title'] ?? 'Release'}',
    type: '${json['type'] ?? 'album'}',
    cover: '${json['cover'] ?? ''}',
    spotifyUrl: '${json['spotifyUrl'] ?? ''}',
  );
}

class SpotifyCatalogTrack {
  const SpotifyCatalogTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.artists,
    required this.album,
    required this.cover,
    required this.durationSeconds,
    required this.spotifyUrl,
    required this.lumaTrack,
  });

  final String id;
  final String title;
  final String artist;
  final List<String> artists;
  final String album;
  final String cover;
  final int durationSeconds;
  final String spotifyUrl;
  final Track? lumaTrack;

  factory SpotifyCatalogTrack.fromJson(Map<String, dynamic> json) {
    final match = json['lumaTrack'];
    return SpotifyCatalogTrack(
      id: '${json['id'] ?? ''}',
      title: '${json['title'] ?? 'Untitled'}',
      artist: '${json['artist'] ?? ''}',
      artists: (json['artists'] as List<dynamic>? ?? const [])
          .map((artist) => '$artist')
          .where((artist) => artist.isNotEmpty)
          .toList(growable: false),
      album: '${json['album'] ?? ''}',
      cover: '${json['cover'] ?? ''}',
      durationSeconds: (json['durationSeconds'] as num?)?.toInt() ?? 0,
      spotifyUrl: '${json['spotifyUrl'] ?? ''}',
      lumaTrack: match is Map
          ? Track.fromJson(Map<String, dynamic>.from(match))
          : null,
    );
  }
}

class SpotifyArtistDetails {
  const SpotifyArtistDetails({
    required this.artist,
    required this.releases,
    required this.topTracks,
  });

  final SpotifyArtistProfile artist;
  final List<SpotifyRelease> releases;
  final List<SpotifyCatalogTrack> topTracks;

  factory SpotifyArtistDetails.fromJson(Map<String, dynamic> json) {
    final artist = Map<String, dynamic>.from(
      json['artist'] as Map? ?? const {},
    );
    return SpotifyArtistDetails(
      artist: SpotifyArtistProfile.fromJson(artist),
      releases: (json['releases'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => SpotifyRelease.fromJson(Map<String, dynamic>.from(item)))
          .where((release) => release.id.isNotEmpty)
          .toList(growable: false),
      topTracks: (json['topTracks'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => SpotifyCatalogTrack.fromJson(Map<String, dynamic>.from(item)))
          .where((track) => track.id.isNotEmpty)
          .toList(growable: false),
    );
  }
}

class SpotifyAlbumDetails {
  const SpotifyAlbumDetails({
    required this.id,
    required this.title,
    required this.artist,
    required this.cover,
    required this.year,
    required this.spotifyUrl,
    required this.tracks,
  });

  final String id;
  final String title;
  final String artist;
  final String cover;
  final String year;
  final String spotifyUrl;
  final List<SpotifyCatalogTrack> tracks;

  factory SpotifyAlbumDetails.fromJson(Map<String, dynamic> json) =>
      SpotifyAlbumDetails(
        id: '${json['id'] ?? ''}',
        title: '${json['title'] ?? 'Release'}',
        artist: '${json['artist'] ?? ''}',
        cover: '${json['cover'] ?? ''}',
        year: '${json['year'] ?? ''}',
        spotifyUrl: '${json['spotifyUrl'] ?? ''}',
        tracks: (json['tracks'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((item) => SpotifyCatalogTrack.fromJson(Map<String, dynamic>.from(item)))
            .where((track) => track.id.isNotEmpty)
            .toList(growable: false),
      );
}
