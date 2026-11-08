import type { ListeningRecord, Playlist, SavedProfile, Track } from "@/features/music/domain/models";

const trackKey = (track: Track) => track.videoId || track.id;
const MAX_LISTENING_PLAY_COUNT = 10_000;
const CORRUPTED_PLAY_COUNT_THRESHOLD = 10_000;

function playbackFrequencies(history: Track[] = []) {
  const frequencies = new Map<string, number>();
  for (const track of history) {
    const key = track && !track.localUrl ? trackKey(track) : "";
    if (key) frequencies.set(key, (frequencies.get(key) || 0) + 1);
  }
  return frequencies;
}

function normalizePlayCount(value: number, recoverFromPlayback = 0) {
  const count = Math.max(0, Math.trunc(Number.isFinite(value) ? value : 0));
  if (count > CORRUPTED_PLAY_COUNT_THRESHOLD) return Math.max(1, Math.min(50, recoverFromPlayback || 1));
  return Math.min(MAX_LISTENING_PLAY_COUNT, count);
}

function mergeTracks(primary: Track[] = [], incoming: Track[] = []) {
  const tracks = new Map<string, Track>();
  for (const track of [...primary, ...incoming]) {
    if (!track || track.localUrl) continue;
    const key = trackKey(track);
    if (key && !tracks.has(key)) tracks.set(key, track);
  }
  return [...tracks.values()];
}

function mergePlaylists(primary: Playlist[] = [], incoming: Playlist[] = []) {
  const playlists = new Map<string, Playlist>();
  for (const playlist of primary) {
    if (playlist?.id && Array.isArray(playlist.tracks)) playlists.set(playlist.id, { ...playlist, tracks: mergeTracks(playlist.tracks) });
  }
  for (const playlist of incoming) {
    if (!playlist?.id || !Array.isArray(playlist.tracks)) continue;
    const existing = playlists.get(playlist.id);
    playlists.set(playlist.id, existing
      ? { ...playlist, ...existing, tracks: mergeTracks(existing.tracks, playlist.tracks) }
      : { ...playlist, tracks: mergeTracks(playlist.tracks) });
  }
  return [...playlists.values()];
}

function mergeListeningHistory(primary: ListeningRecord[] = [], incoming: ListeningRecord[] = [], combinePlayCounts: "sum" | "max", recoveredCounts = new Map<string, number>()) {
  const records = new Map<string, ListeningRecord>();
  for (const record of [...primary, ...incoming]) {
    const key = record?.track ? trackKey(record.track) : "";
    if (!key || record.track.localUrl) continue;
    const normalized = {
      ...record,
      plays: normalizePlayCount(record.plays, recoveredCounts.get(key) || 0),
      lastPlayed: Math.max(0, Math.trunc(Number.isFinite(record.lastPlayed) ? record.lastPlayed : 0)),
    };
    const existing = records.get(key);
    records.set(key, existing
      ? {
          track: existing.track,
          plays: normalizePlayCount(combinePlayCounts === "sum" ? existing.plays + normalized.plays : Math.max(existing.plays, normalized.plays), recoveredCounts.get(key) || 0),
          lastPlayed: Math.max(existing.lastPlayed, normalized.lastPlayed),
        }
      : normalized);
  }
  return [...records.values()].sort((left, right) => right.lastPlayed - left.lastPlayed).slice(0, 60);
}

/** Repair inflated legacy counters from the retained playback trail. */
export function normalizeListeningHistory(history: ListeningRecord[] = [], playbackHistory: Track[] = []) {
  return mergeListeningHistory([], history, "max", playbackFrequencies(playbackHistory));
}

function mergeLikedChanges(primary: SavedProfile["likedChanges"] = {}, incoming: SavedProfile["likedChanges"] = {}) {
  const changes: NonNullable<SavedProfile["likedChanges"]> = {};
  for (const source of [primary, incoming]) {
    for (const [id, change] of Object.entries(source)) {
      if (!id || !change || typeof change.liked !== "boolean" || !Number.isFinite(change.updatedAt)) continue;
      const previous = changes[id];
      if (!previous || change.updatedAt >= previous.updatedAt) changes[id] = change;
    }
  }
  return changes;
}

/** Add a device library to an existing Google library without removing either library's saved items. */
export function mergeSavedProfiles(primary: SavedProfile, incoming: SavedProfile, options: { combinePlayCounts?: "sum" | "max"; includeIncomingPlayback?: boolean } = {}): SavedProfile {
  const playbackHistory = [...(primary.playbackHistory || []), ...(options.includeIncomingPlayback === false ? [] : incoming.playbackHistory || [])]
    .filter((track) => track && !track.localUrl)
    .slice(-50);
  const likedChanges = mergeLikedChanges(primary.likedChanges, incoming.likedChanges);
  const removedLikedIds = [...new Set([...(primary.removedLikedIds || []), ...(incoming.removedLikedIds || [])])]
    .filter((id) => likedChanges[id]?.liked !== true);
  const removedLiked = new Set(removedLikedIds);
  const likedTracks = mergeTracks(primary.likedTracks, incoming.likedTracks)
    .filter((track) => !removedLiked.has(trackKey(track)) && !removedLiked.has(track.id) && likedChanges[trackKey(track)]?.liked !== false && likedChanges[track.id]?.liked !== false);
  const liked = [...new Set([...(primary.liked || []), ...(incoming.liked || [])])]
    .filter((id) => !removedLiked.has(id) && likedChanges[id]?.liked !== false);
  for (const [id, change] of Object.entries(likedChanges)) {
    if (change.liked && !removedLiked.has(id) && !liked.includes(id)) liked.push(id);
  }
  const recoveredCounts = new Map(playbackFrequencies(primary.playbackHistory || []));
  for (const [id, count] of playbackFrequencies(options.includeIncomingPlayback === false ? [] : incoming.playbackHistory || [])) {
    recoveredCounts.set(id, Math.max(recoveredCounts.get(id) || 0, count));
  }
  const removedPlaylistIds = [...new Set([...(primary.removedPlaylistIds || []), ...(incoming.removedPlaylistIds || [])])]
    .filter((id) => typeof id === "string" && id.length > 0)
    .slice(-1000);
  const removedPlaylists = new Set(removedPlaylistIds);

  return {
    ...incoming,
    ...primary,
    liked: [...new Set([...liked, ...likedTracks.map((track) => track.id)])],
    likedTracks,
    removedLikedIds,
    likedChanges,
    current: primary.current || incoming.current,
    volume: primary.volume ?? incoming.volume,
    // Device snapshots overlap; summing the same snapshot on every save compounds
    // play counts until PostgreSQL rejects the profile write.
    listeningHistory: mergeListeningHistory(primary.listeningHistory, incoming.listeningHistory, options.combinePlayCounts || "max", recoveredCounts),
    playbackHistory,
    historyCursor: playbackHistory.length ? playbackHistory.length - 1 : 0,
    playlists: mergePlaylists(primary.playlists, incoming.playlists).filter((playlist) => !removedPlaylists.has(playlist.id)),
    removedPlaylistIds,
    upNext: mergeTracks(primary.upNext, incoming.upNext),
    profileName: primary.profileName || incoming.profileName,
    profileEmail: primary.profileEmail || incoming.profileEmail,
    profileAvatar: incoming.profileAvatar || primary.profileAvatar,
    publicProfileEnabled: primary.publicProfileEnabled ?? incoming.publicProfileEnabled,
    googleEmail: primary.googleEmail || incoming.googleEmail,
    googleName: primary.googleName || incoming.googleName,
    profileAccent: primary.profileAccent || incoming.profileAccent,
    notificationsRead: primary.notificationsRead ?? incoming.notificationsRead,
    darkMode: primary.darkMode ?? incoming.darkMode,
  };
}
