import '../../../core/models/track.dart';

/// Stable identity for queue entries, including local files that can share a
/// media-provider ID while pointing to different files on the device.
String queueTrackIdentity(Track track) =>
    '${track.source}\u001f${track.id}\u001f${track.isLocal ? track.uri : ''}';

/// Uses file identity for local playback history while retaining provider IDs
/// for online songs that represent the same catalog recording.
String listeningTrackIdentity(Track track) =>
    track.source == 'device' || track.id.startsWith('local:')
    ? queueTrackIdentity(track)
    : track.id;

/// Stable marker persisted with played IDs. Local paths must be namespaced so
/// a provider ID shared by two files does not mark both files as played.
String playedTrackIdentity(Track track) =>
    track.isLocal ? 'local-played\u001f${queueTrackIdentity(track)}' : track.id;

bool isLocalPlayedTrackIdentity(String identity) =>
    identity.startsWith('local-played\u001f');

bool hasPlayedTrackIdentity(Set<String> playedIds, Track track) =>
    playedIds.contains(playedTrackIdentity(track));
