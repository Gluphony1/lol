import { localAudioApi } from "@/features/music/data/luma-api";
import type { ApiTrack, Track } from "@/features/music/domain/models";
import { getListenerDeviceId } from "@/features/music/lib/listener-identity";
import { mapApiTracks, trackRecordingKey } from "@/features/music/lib/track-utils";

export type UnmatchedPlaylistTrack = { title: string; artist: string; reason?: string };

export type ImportedPlaylist = {
  provider: "spotify" | "youtube_music";
  sourceType: "playlist" | "track";
  name: string;
  sourceUrl: string;
  sourceTrackCount: number;
  checkedTrackCount: number;
  unmatchedCount: number;
  unmatched: UnmatchedPlaylistTrack[];
  duplicateCount: number;
  duplicates: UnmatchedPlaylistTrack[];
  unavailableCount: number;
  unavailable: UnmatchedPlaylistTrack[];
  unsupportedCount: number;
  unsupported: UnmatchedPlaylistTrack[];
  unprocessedTrackCount: number;
  accountedTrackCount: number;
  accountingGapCount: number;
  truncated: boolean;
  tracks: Track[];
};

type ImportResponse = Omit<Partial<ImportedPlaylist>, "tracks"> & {
  provider?: string;
  tracks?: ApiTrack[];
  error?: string;
  code?: string;
};

type SearchResponse = { tracks?: ApiTrack[]; error?: string };
type MatchProgress = { completed: number; total: number };

const RETRY_BATCH_LIMIT = 50;
const RETRY_CONCURRENCY = 3;

const matchText = (value: string) => value
  .normalize("NFKD")
  .replace(/[\u0300-\u036f]/g, "")
  .toLocaleLowerCase()
  .replace(/\s*(?:\(|\[|-|–|—)?\s*(?:official\s+)?(?:music\s+)?(?:video|audio|lyrics?(?:\s+video)?|visuali[sz]er|mv|4k|hd)\s*(?:\)|\])?\s*$/i, " ")
  .replace(/\s+-\s+topic\s*$/i, " ")
  .replace(/[^\p{L}\p{N}]+/gu, " ")
  .trim()
  .replace(/\s+/g, " ");

export const playlistMatchKey = (track: Pick<UnmatchedPlaylistTrack, "title" | "artist">) =>
  `${matchText(track.title)}|${matchText(track.artist)}`;

const words = (value: string) => matchText(value).split(" ").filter(Boolean);

const overlap = (left: string[], right: string[]) => {
  if (!left.length || !right.length) return 0;
  const rightSet = new Set(right);
  const shared = left.filter((word) => rightSet.has(word)).length;
  return (2 * shared) / (left.length + right.length);
};

const artistSimilarity = (source: string, candidate: string) => {
  const sourceParts = source.split(/[,;&]|\bfeat(?:uring)?\.?\b|\bwith\b/i).map(words).filter((part) => part.length);
  const candidateParts = candidate.split(/[,;&]|\bfeat(?:uring)?\.?\b|\bwith\b/i).map(words).filter((part) => part.length);
  return Math.max(0, ...sourceParts.flatMap((left) => candidateParts.map((right) => overlap(left, right))));
};

const confidentMatch = (source: UnmatchedPlaylistTrack, candidate: ApiTrack) => {
  const sourceTitle = matchText(source.title);
  const candidateTitle = matchText(candidate.title || "");
  if (!sourceTitle || !candidateTitle) return false;
  const titleScore = sourceTitle === candidateTitle ? 1 : overlap(words(source.title), words(candidate.title || ""));
  // Keep remix/live/acoustic/version words in the title comparison to avoid
  // silently replacing an alternate recording with the studio original.
  const artistScore = artistSimilarity(source.artist, candidate.artist || "");
  return titleScore >= 0.78 && artistScore >= 0.35;
};

const matchScore = (source: UnmatchedPlaylistTrack, candidate: ApiTrack) => {
  const titleScore = matchText(source.title) === matchText(candidate.title || "")
    ? 1
    : overlap(words(source.title), words(candidate.title || ""));
  const artistScore = artistSimilarity(source.artist, candidate.artist || "");
  return titleScore * 0.75 + artistScore * 0.25;
};

const searchCatalog = async (query: string): Promise<ApiTrack[]> => {
  const params = new URLSearchParams({ q: query.slice(0, 150), scope: "songs", limit: "12", entityLimit: "1" });
  const response = await fetch(`${localAudioApi()}/search?${params}`, {
    cache: "no-store",
    credentials: "same-origin",
    signal: AbortSignal.timeout(20_000),
  });
  const payload = await response.json().catch(() => ({})) as SearchResponse;
  if (!response.ok) throw new Error(payload.error || "Luma could not search its song catalog.");
  return Array.isArray(payload.tracks) ? payload.tracks.filter((track) =>
    track && typeof track.videoId === "string" && typeof track.title === "string",
  ) : [];
};

/** Retry provider misses against Luma's playable catalog, without accepting weak title-only matches. */
export async function retryUnmatchedPlaylistMatches(
  playlist: ImportedPlaylist,
  alreadySearched: string[],
  onProgress?: (progress: MatchProgress) => void,
): Promise<{ playlist: ImportedPlaylist; attemptedKeys: string[]; recoveredCount: number; searchedCount: number; failedSearchCount: number }> {
  const searched = new Set(alreadySearched);
  const pending = playlist.unmatched
    .map((track) => ({ track, key: playlistMatchKey(track) }))
    .filter((entry) => entry.track.title && !searched.has(entry.key))
    .slice(0, RETRY_BATCH_LIMIT);
  if (!pending.length) return { playlist, attemptedKeys: [], recoveredCount: 0, searchedCount: 0, failedSearchCount: 0 };

  const results: Array<{ track: UnmatchedPlaylistTrack; key: string; candidate?: ApiTrack; searched: boolean } | undefined> = new Array(pending.length);
  let nextIndex = 0;
  let successfulSearches = 0;
  const worker = async () => {
    while (true) {
      const index = nextIndex++;
      if (index >= pending.length) return;
      const item = pending[index];
      let candidates: ApiTrack[] = [];
      let firstSearchSucceeded = false;
      try {
        candidates = await searchCatalog(`${item.track.title} ${item.track.artist}`);
        successfulSearches += 1;
        firstSearchSucceeded = true;
        let match: ApiTrack | undefined = candidates
          .filter((candidate) => confidentMatch(item.track, candidate))
          .sort((left, right) => matchScore(item.track, right) - matchScore(item.track, left))[0];
        if (!match && matchText(item.track.title) !== matchText(`${item.track.title} ${item.track.artist}`)) {
          const titleOnly = await searchCatalog(item.track.title);
          successfulSearches += 1;
          candidates = [...candidates, ...titleOnly];
          match = candidates.find((candidate) => confidentMatch(item.track, candidate));
        }
        results[index] = { ...item, candidate: match, searched: true };
      } catch {
        results[index] = { ...item, searched: firstSearchSucceeded };
      } finally {
        onProgress?.({ completed: results.filter(Boolean).length, total: pending.length });
      }
    }
  };
  await Promise.all(Array.from({ length: Math.min(RETRY_CONCURRENCY, pending.length) }, worker));
  if (!successfulSearches) throw new Error("Luma's song catalog could not be reached. Check the connection and try again.");

  const existingVideoIds = new Set(playlist.tracks.map((track) => track.videoId));
  const existingRecordings = new Set(playlist.tracks.map(trackRecordingKey));
  const recovered: Track[] = [];
  const recoveredSourceKeys = new Set<string>();
  const recoveredDuplicates: UnmatchedPlaylistTrack[] = [];
  for (const result of results) {
    if (!result?.candidate) continue;
    const [track] = mapApiTracks([result.candidate]);
    const recordingKey = trackRecordingKey(track);
    recoveredSourceKeys.add(result.key);
    if (existingVideoIds.has(track.videoId) || existingRecordings.has(recordingKey)) {
      recoveredDuplicates.push({ ...result.track, reason: "This recording is already in the imported playlist." });
      continue;
    }
    recovered.push(track);
    existingVideoIds.add(track.videoId);
    existingRecordings.add(recordingKey);
  }

  const remainingUnmatched = playlist.unmatched.filter((track) =>
    !recoveredSourceKeys.has(playlistMatchKey(track)),
  );
  const classifiedCount = results.filter((result) => Boolean(result?.candidate)).length;
  return {
    playlist: {
      ...playlist,
      tracks: [...playlist.tracks, ...recovered],
      unmatched: remainingUnmatched,
      unmatchedCount: Math.max(0, playlist.unmatchedCount - classifiedCount),
      duplicateCount: playlist.duplicateCount + recoveredDuplicates.length,
      duplicates: [...playlist.duplicates, ...recoveredDuplicates].slice(0, 100),
    },
    attemptedKeys: results.flatMap((entry) => entry?.searched ? [entry.key] : []),
    recoveredCount: recovered.length,
    searchedCount: results.filter((entry) => entry?.searched).length,
    failedSearchCount: results.filter((entry) => !entry?.searched).length,
  };
}

export async function importPlaylistFromUrl(sourceUrl: string): Promise<ImportedPlaylist> {
  const response = await fetch(`${localAudioApi()}/playlists/import`, {
    method: "POST",
    cache: "no-store",
    credentials: "same-origin",
    headers: {
      "Content-Type": "application/json",
      "x-luma-device-id": getListenerDeviceId(),
    },
    signal: AbortSignal.timeout(10 * 60 * 1000),
    body: JSON.stringify({ url: sourceUrl.trim() }),
  });
  const payload = await response.json().catch(() => ({})) as ImportResponse;
  if (!response.ok) {
    if (response.status === 404 && !payload.code && payload.error?.toLowerCase() === "not found.") {
      throw new Error("This Luma server is using an older playlist importer. Rebuild the backend container, then try again.");
    }
    throw new Error(payload.error || "Luma could not import that playlist.");
  }

  const apiTracks = Array.isArray(payload.tracks) ? payload.tracks.filter((track) =>
    track && typeof track.videoId === "string" && typeof track.title === "string",
  ) : [];
  const unmatched = Array.isArray(payload.unmatched) ? payload.unmatched.filter((track) =>
    track && typeof track.title === "string",
  ).map((track) => ({ title: track.title, artist: typeof track.artist === "string" ? track.artist : "", reason: typeof track.reason === "string" ? track.reason : undefined })) : [];
  const diagnostics = (items: unknown) => Array.isArray(items) ? items.filter((track): track is { title: string; artist?: string; reason?: string } =>
    Boolean(track && typeof track === "object" && typeof (track as { title?: unknown }).title === "string"),
  ).map((track) => ({ title: track.title, artist: typeof track.artist === "string" ? track.artist : "", reason: typeof track.reason === "string" ? track.reason : undefined })) : [];
  const duplicates = diagnostics(payload.duplicates);
  const unavailable = diagnostics(payload.unavailable);
  const unsupported = diagnostics(payload.unsupported);
  const sourceTrackCount = Number.isFinite(payload.sourceTrackCount)
    ? Number(payload.sourceTrackCount)
    : apiTracks.length + unmatched.length + duplicates.length + unavailable.length + unsupported.length;
  const checkedTrackCount = Number.isFinite(payload.checkedTrackCount)
    ? Number(payload.checkedTrackCount)
    : apiTracks.length + unmatched.length + duplicates.length + unavailable.length + unsupported.length;

  return {
    provider: payload.provider === "spotify" ? "spotify" : "youtube_music",
    sourceType: payload.sourceType === "track" ? "track" : "playlist",
    name: typeof payload.name === "string" && payload.name.trim() ? payload.name.trim() : "Imported playlist",
    sourceUrl: typeof payload.sourceUrl === "string" ? payload.sourceUrl : sourceUrl.trim(),
    sourceTrackCount,
    checkedTrackCount,
    unmatchedCount: Number.isFinite(payload.unmatchedCount) ? Number(payload.unmatchedCount) : unmatched.length,
    unmatched,
    duplicateCount: Number.isFinite(payload.duplicateCount) ? Number(payload.duplicateCount) : duplicates.length,
    duplicates,
    unavailableCount: Number.isFinite(payload.unavailableCount) ? Number(payload.unavailableCount) : unavailable.length,
    unavailable,
    unsupportedCount: Number.isFinite(payload.unsupportedCount) ? Number(payload.unsupportedCount) : unsupported.length,
    unsupported,
    unprocessedTrackCount: Number.isFinite(payload.unprocessedTrackCount) ? Number(payload.unprocessedTrackCount) : Math.max(0, sourceTrackCount - checkedTrackCount),
    accountedTrackCount: Number.isFinite(payload.accountedTrackCount) ? Number(payload.accountedTrackCount) : apiTracks.length + unmatched.length + duplicates.length + unavailable.length + unsupported.length,
    accountingGapCount: Number.isFinite(payload.accountingGapCount) ? Number(payload.accountingGapCount) : 0,
    truncated: payload.truncated === true || sourceTrackCount > checkedTrackCount,
    tracks: mapApiTracks(apiTracks),
  };
}
