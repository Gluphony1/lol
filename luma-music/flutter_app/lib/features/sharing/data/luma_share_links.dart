import '../../../core/models/track.dart';

/// Canonical web links shared by the Android app and Luma website.
class LumaShareLinks {
  LumaShareLinks._();

  static const _webOrigin = String.fromEnvironment(
    'LUMA_WEB_ORIGIN',
    defaultValue: 'https://luma.tail7625a9.ts.net',
  );

  static bool canShareTrack(Track track) =>
      track.id.isNotEmpty &&
      track.source != 'device' &&
      !track.id.startsWith('local:');

  static Uri track(Track track) {
    if (!canShareTrack(track)) {
      throw ArgumentError.value(
        track.id,
        'track',
        'This track has no web link.',
      );
    }
    return Uri.parse(_webOrigin).replace(
      path: '/',
      queryParameters: {
        'view': 'browse',
        'screen': 'player',
        'track': track.id,
        'trackTitle': track.title,
        'trackArtist': track.artist,
        if (track.album.isNotEmpty) 'trackAlbum': track.album,
        if (track.albumId.isNotEmpty) 'trackAlbumId': track.albumId,
        if (track.cover.isNotEmpty) 'trackCover': track.cover,
      },
    );
  }

  static Uri playlist(String playlistId) => Uri.parse(_webOrigin).replace(
    path: '/',
    queryParameters: {'view': 'community-playlists', 'playlist': playlistId},
  );
}
