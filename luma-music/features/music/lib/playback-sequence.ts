import type { Track } from "@/features/music/domain/models";
import { discoveryScore, trackRecordingKey } from "@/features/music/lib/track-utils";

type UpcomingTrack = { track: Track; historyIndex?: number };
export type PlaybackQueueMode = "collection" | "discovery";

export function canAdvancePlayback(
  pendingTrackCount: number,
  mode: PlaybackQueueMode | "manual",
  networkOnline: boolean,
  maintenanceMode: boolean,
  hasAvailableSuggestion: boolean,
): boolean {
  return pendingTrackCount > 0 || (
    mode === "discovery"
    && networkOnline
    && !maintenanceMode
    && hasAvailableSuggestion
  );
}

export function resolvePlaybackQueueMode(collectionTail: Track[] | undefined, override?: PlaybackQueueMode): PlaybackQueueMode {
  return override ?? (collectionTail === undefined ? "discovery" : "collection");
}

export function upcomingPlayback(current: Track, queue: Track[], manualIds: string[], history: Track[], cursor: number): UpcomingTrack[] {
  const seen = new Set([trackRecordingKey(current)]);
  const manual = new Set(manualIds);
  // Keep the array order the listener created when they move collection rows
  // around manual entries. The forward history belongs after the last manual
  // queue item, before the untouched collection tail.
  const lastManualIndex = queue.reduce((lastIndex, track, index) => manual.has(track.videoId) ? index : lastIndex, -1);
  const historyInsertPosition = lastManualIndex + 1;
  const queued = queue.map((track) => ({ track }));
  const afterCursor = history.slice(cursor + 1).map((track, index) => ({ track, historyIndex: cursor + 1 + index }));
  return [...queued.slice(0, historyInsertPosition), ...afterCursor, ...queued.slice(historyInsertPosition)].filter(({ track }) => {
    const key = trackRecordingKey(track);
    if (seen.has(key)) return false;
    seen.add(key);
    return true;
  });
}

export function recordPlayback(history: Track[], cursor: number, track: Track, preserveForward: boolean) {
  const played = history.slice(0, cursor + 1);
  if (trackRecordingKey(played.at(-1)) === trackRecordingKey(track)) played.pop();
  played.push(track);
  const future = preserveForward ? history.slice(cursor + 1) : [];
  const before = played.slice(-50);
  return { history: [...before, ...future.slice(0, 50 - before.length)], cursor: before.length - 1 };
}

export function advancePlaybackHistory(history: Track[], cursor: number, nextIndex: number, preservePending: boolean) {
  if (!preservePending) return { history, cursor: nextIndex };

  const nextCursor = cursor + 1;
  return {
    history: [
      ...history.slice(0, nextCursor),
      history[nextIndex],
      ...history.slice(nextCursor, nextIndex),
      ...history.slice(nextIndex + 1),
    ],
    cursor: nextCursor,
  };
}

export function shuffleCollectionTracks(tracks: Track[], manualIds: string[] = []): Track[] {
  const manual = new Set(manualIds);
  const collection = tracks.filter((track) => !manual.has(track.videoId));
  for (let index = collection.length - 1; index > 0; index -= 1) {
    const swap = Math.floor(Math.random() * (index + 1));
    [collection[index], collection[swap]] = [collection[swap], collection[index]];
  }
  let index = 0;
  return tracks.map((track) => manual.has(track.videoId) ? track : collection[index++]);
}

export function collectionContinuation(tracks: Track[], startIndex: number, shuffled: boolean): Track[] {
  return shuffled ? shuffleCollectionTracks(tracks.filter((_, index) => index !== startIndex)) : tracks.slice(startIndex + 1);
}

export function orderAutoplaySuggestions(tracks: Track[], shuffled: boolean, salt: string): Track[] {
  if (!shuffled) return tracks;
  return [...tracks].sort((a, b) => discoveryScore(a.videoId, salt) - discoveryScore(b.videoId, salt));
}
