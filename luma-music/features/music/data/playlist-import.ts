import { localAudioApi } from "@/features/music/data/luma-api";
import type { ApiTrack, Track } from "@/features/music/domain/models";
import { getListenerDeviceId } from "@/features/music/lib/listener-identity";
import { mapApiTracks } from "@/features/music/lib/track-utils";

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
