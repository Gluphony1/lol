import type { ListeningRecord, Playlist, SavedProfile, Track } from "@/features/music/domain/models";

const isValidTrackId = (value: unknown): value is string =>
  typeof value === "string" && value.trim().length > 0 && !["null", "undefined", "none", "nan"].includes(value.trim().toLowerCase());
const trackKey = (track: Track) => {
  const value = track.videoId || track.id;
  return isValidTrackId(value) ? value.trim() : "";
};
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
    if (!key) continue;
    const existing = tracks.get(key);
    if (!existing) {
      tracks.set(key, track);
      continue;
    }
    const hasUsableCover = (cover: unknown) => typeof cover === "string" && /^(https?:\/\/|data:image\/)/i.test(cover.trim()) && !/\/icon-192\.png(?:$|\?)/i.test(cover);
    const hasText = (value: unknown) => typeof value === "string" && Boolean(value.trim()) && !/^(unknown|untitled|n\/a)$/i.test(value.trim());
    tracks.set(key, {
      ...track,
      ...existing,
      title: hasText(existing.title) ? existing.title : track.title,
      artist: hasText(existing.artist) ? existing.artist : track.artist,
      album: hasText(existing.album) ? existing.album : track.album,
      albumId: existing.albumId || track.albumId,
      cover: hasUsableCover(existing.cover) ? existing.cover : hasUsableCover(track.cover) ? track.cover : existing.cover || track.cover,
      color: existing.color || track.color,
      duration: existing.duration && existing.duration !== "0:00" ? existing.duration : track.duration,
    });
  }
  return [...tracks.values()];
}

export function editPlaylistTracks(playlist: Playlist, tracks: Track[], present: boolean, now: number): Playlist {
  const membership = new Map(Object.entries(playlist.trackMembership || {}));
  const changed = new Set(tracks.map(trackKey).filter(Boolean));
  for (const track of tracks) {
    const id = trackKey(track);
    if (!id || id.length > 128 || track.localUrl) continue;
    const previous = membership.get(id)?.updatedAt || 0;
    membership.set(id, { present, updatedAt: Math.max(now, previous + 1) });
  }
  const existingIds = new Set(playlist.tracks.map(trackKey));
  return {
    ...playlist,
    trackMembership: Object.fromEntries(membership),
    tracks: present
      ? [...playlist.tracks, ...tracks.filter((track) => !existingIds.has(trackKey(track)))]
      : playlist.tracks.filter((track) => !changed.has(trackKey(track))),
  };
}

function mergePlaylists(primary: Playlist[] = [], incoming: Playlist[] = []) {
  const playlists = new Map<string, Playlist>();
  for (const playlist of [...primary, ...incoming]) {
    if (!playlist?.id || !Array.isArray(playlist.tracks)) continue;
    const existing = playlists.get(playlist.id);
    const membership = new Map(Object.entries(existing?.trackMembership || {}));
    for (const [id, change] of Object.entries(playlist.trackMembership || {})) {
      if (!isValidTrackId(id) || id.length > 128 || typeof change?.present !== "boolean" || !Number.isSafeInteger(change.updatedAt) || change.updatedAt <= 0) continue;
      const previous = membership.get(id);
      if (!previous || change.updatedAt > previous.updatedAt || (change.updatedAt === previous.updatedAt && !change.present)) membership.set(id, change);
    }
    const details = existing && (existing.detailsUpdatedAt || 0) >= (playlist.detailsUpdatedAt || 0) ? existing : playlist;
    const preferNewOrder = (playlist.orderUpdatedAt || 0) > (existing?.orderUpdatedAt || 0);
    const tracks = preferNewOrder ? mergeTracks(playlist.tracks, existing?.tracks) : mergeTracks(existing?.tracks, playlist.tracks);
    playlists.set(playlist.id, {
      ...playlist,
      ...existing,
      name: details.name,
      description: details.description,
      coverUrl: details.coverUrl,
      detailsUpdatedAt: details.detailsUpdatedAt,
      orderUpdatedAt: preferNewOrder ? playlist.orderUpdatedAt : existing?.orderUpdatedAt,
      trackMembership: membership.size ? Object.fromEntries(membership) : undefined,
      tracks: tracks.filter((track) => membership.get(trackKey(track))?.present !== false),
    });
  }
  return [...playlists.values()];
}

function devicePlayCounts(record: ListeningRecord, recoveredCount = 0) {
  const counts: Record<string, number> = {};
  for (const [device, rawCount] of Object.entries(record.playsByDevice || {})) {
    const key = device.trim().slice(0, 100);
    const count = normalizePlayCount(Number(rawCount));
    if (key && count > 0) counts[key] = Math.max(counts[key] || 0, count);
  }
  // Older clients only stored one aggregate number. Keep it under a legacy
  // bucket so upgraded devices can add their own counters without losing it.
  if (!Object.keys(counts).length) {
    const legacyCount = normalizePlayCount(record.plays, recoveredCount);
    if (legacyCount > 0) counts.legacy = legacyCount;
  }
  return counts;
}

function mergeDevicePlayCounts(primary: Record<string, number>, incoming: Record<string, number>) {
  const merged: Record<string, number> = { ...primary };
  for (const [device, count] of Object.entries(incoming)) {
    merged[device] = Math.max(merged[device] || 0, count);
  }
  return merged;
}

function totalDevicePlays(counts: Record<string, number>) {
  return Math.min(MAX_LISTENING_PLAY_COUNT, Object.values(counts).reduce((total, count) => total + count, 0));
}

/** Increment this installation's counter while preserving aggregate-only legacy plays. */
export function incrementDevicePlay(record: ListeningRecord, deviceId: string, now = Date.now()): ListeningRecord {
  const playsByDevice = devicePlayCounts(record);
  const deviceKey = deviceId.trim().slice(0, 100) || "unknown-device";
  playsByDevice[deviceKey] = Math.min(MAX_LISTENING_PLAY_COUNT, (playsByDevice[deviceKey] || 0) + 1);
  return {
    ...record,
    plays: totalDevicePlays(playsByDevice),
    playsByDevice,
    lastPlayed: now,
  };
}

function mergeListeningHistory(primary: ListeningRecord[] = [], incoming: ListeningRecord[] = [], recoveredCounts = new Map<string, number>()) {
  const records = new Map<string, ListeningRecord>();
  for (const record of [...primary, ...incoming]) {
    const key = record?.track ? trackKey(record.track) : "";
    if (!key || record.track.localUrl) continue;
    const playsByDevice = devicePlayCounts(record, recoveredCounts.get(key) || 0);
    const normalized = {
      ...record,
      plays: totalDevicePlays(playsByDevice),
      playsByDevice,
      lastPlayed: Math.max(0, Math.trunc(Number.isFinite(record.lastPlayed) ? record.lastPlayed : 0)),
    };
    const existing = records.get(key);
    records.set(key, existing
      ? {
          track: existing.track,
          playsByDevice: mergeDevicePlayCounts(existing.playsByDevice || {}, normalized.playsByDevice || {}),
          plays: totalDevicePlays(mergeDevicePlayCounts(existing.playsByDevice || {}, normalized.playsByDevice || {})),
          lastPlayed: Math.max(existing.lastPlayed, normalized.lastPlayed),
        }
      : normalized);
  }
  return [...records.values()].sort((left, right) => right.lastPlayed - left.lastPlayed).slice(0, 60);
}

/** Repair inflated legacy counters from the retained playback trail. */
export function normalizeListeningHistory(history: ListeningRecord[] = [], playbackHistory: Track[] = []) {
  return mergeListeningHistory([], history, playbackFrequencies(playbackHistory));
}

function mergeLikedChanges(primary: SavedProfile["likedChanges"] = {}, incoming: SavedProfile["likedChanges"] = {}) {
  const changes: NonNullable<SavedProfile["likedChanges"]> = {};
  for (const source of [primary, incoming]) {
    for (const [rawId, change] of Object.entries(source)) {
      if (!isValidTrackId(rawId) || !change || typeof change.liked !== "boolean" || !Number.isFinite(change.updatedAt)) continue;
      const id = rawId.trim();
      // Normalize timestamps written by older Android builds (microseconds)
      // to the website's Date.now() milliseconds before resolving conflicts.
      const updatedAt = change.updatedAt >= 100_000_000_000_000 ? change.updatedAt / 1000 : change.updatedAt;
      const previous = changes[id];
      if (!previous || updatedAt >= previous.updatedAt) changes[id] = { ...change, updatedAt };
    }
  }
  return changes;
}

/** Add a device library to an existing Google library without removing either library's saved items. */
export function mergeSavedProfiles(primary: SavedProfile, incoming: SavedProfile, options: { combinePlayCounts?: "sum" | "max"; includeIncomingPlayback?: boolean; preferIncomingQueue?: boolean } = {}): SavedProfile {
  const preferredQueue = options.preferIncomingQueue ? incoming : primary;
  const fallbackQueue = options.preferIncomingQueue ? primary : incoming;
  const queue = preferredQueue.upNext !== undefined || preferredQueue.queueManuallyCleared === true
    ? preferredQueue : fallbackQueue;
  const keepPlaybackSnapshot = options.preferIncomingQueue && queue === incoming;
  const playbackHistory = [...(primary.playbackHistory || []), ...(options.includeIncomingPlayback === false ? [] : incoming.playbackHistory || [])]
    .filter((track) => track && !track.localUrl)
    .slice(-50);
  const likedChanges = mergeLikedChanges(primary.likedChanges, incoming.likedChanges);
  const removedLikedIds = [...new Set([...(primary.removedLikedIds || []), ...(incoming.removedLikedIds || [])].filter(isValidTrackId).map((id) => id.trim()))]
    .filter((id) => likedChanges[id]?.liked !== true);
  const removedLiked = new Set(removedLikedIds);
  const likedTracks = mergeTracks(primary.likedTracks, incoming.likedTracks)
    .filter((track) => !removedLiked.has(trackKey(track)) && !removedLiked.has(track.id) && likedChanges[trackKey(track)]?.liked !== false && likedChanges[track.id]?.liked !== false);
  const liked = [...new Set([...(primary.liked || []), ...(incoming.liked || [])].filter(isValidTrackId).map((id) => id.trim()))]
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
    liked: [...new Set([...liked, ...likedTracks.map(trackKey).filter(isValidTrackId)])],
    likedTracks,
    removedLikedIds,
    likedChanges,
    current: keepPlaybackSnapshot ? incoming.current ?? primary.current : primary.current ?? incoming.current,
    volume: primary.volume ?? incoming.volume,
    // Device snapshots overlap; summing the same snapshot on every save compounds
    // play counts until PostgreSQL rejects the profile write.
    listeningHistory: mergeListeningHistory(primary.listeningHistory, incoming.listeningHistory, recoveredCounts),
    playbackHistory: keepPlaybackSnapshot ? incoming.playbackHistory : playbackHistory,
    historyCursor: keepPlaybackSnapshot ? incoming.historyCursor : playbackHistory.length ? playbackHistory.length - 1 : 0,
    playlists: mergePlaylists(primary.playlists, incoming.playlists).filter((playlist) => !removedPlaylists.has(playlist.id)),
    removedPlaylistIds,
    upNext: queue.upNext ?? [],
    manualQueueVideoIds: queue.manualQueueVideoIds,
    queueIsLikedCollection: queue.queueIsLikedCollection,
    queueIsFixedSelection: queue.queueIsFixedSelection,
    queueManuallyCleared: queue.queueManuallyCleared,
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
