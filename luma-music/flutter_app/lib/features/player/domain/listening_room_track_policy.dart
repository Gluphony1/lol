import '../../../core/models/track.dart';

/// Defines which currently playing tracks can be represented in a room.
///
/// A Luma download keeps its YouTube video ID, so the host may keep playing
/// the local file while guests resolve the same track online. Device-only
/// audio has no such shared catalog identity and remains unsupported.
abstract final class ListeningRoomTrackPolicy {
  static final RegExp _youtubeVideoId = RegExp(r'^[A-Za-z0-9_-]{11}$');

  static bool canShare(Track track) {
    if (!track.isLocal) return true;
    return track.source == 'offline' &&
        _youtubeVideoId.hasMatch(track.id.trim());
  }

  static bool canBeRequested(Track track) =>
      !track.isLocal && _youtubeVideoId.hasMatch(track.id.trim());

  static Track asRoomTrack(Track track) {
    if (!canShare(track)) {
      throw ArgumentError(
        'Listening rooms require an online Luma track or a matching Luma download.',
      );
    }
    if (track.source != 'offline') return track;

    final cover = track.cover.trim();
    final hasRemoteCover =
        cover.startsWith('https://') || cover.startsWith('http://');
    return track.copyWith(
      source: 'online',
      uri: '',
      cover: hasRemoteCover
          ? cover
          : 'https://i.ytimg.com/vi/${track.id}/hqdefault.jpg',
    );
  }
}
