import { legacySeedTrackIds, resultColors, seedTracks } from "@/features/music/data/seed-tracks";
import type { ApiTrack, Track } from "@/features/music/domain/models";

export const createUiId = () => {
  if (typeof globalThis.crypto?.randomUUID === "function") return globalThis.crypto.randomUUID();
  return `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`;
};

export const artworkUrl = (coverValue: string | null | undefined, requestedSize = 320) => {
  const cover = typeof coverValue === "string" && coverValue.trim() ? coverValue.trim() : "/icon-192.png";
  const size = requestedSize <= 320 ? 320 : requestedSize <= 480 ? 480 : 720;
  const devicePath = /^(?:file:|content:|[a-z]:[\\/]|\/(?:data\/user|storage\/emulated|sdcard)(?:\/|$))/i.test(cover);
  if (devicePath) {
    // A downloaded Android artwork path is meaningful only on that device.
    // If its filename contains the catalog video ID, use the public thumbnail
    // through Luma's artwork proxy; otherwise render the app placeholder.
    const videoId = cover.match(/(?:^|[\\/])([\w-]{11})\.cover\.(?:jpe?g|png|webp)$/i)?.[1];
    if (!videoId) return "/icon-192.png";
    const fallback = `https://i.ytimg.com/vi/${videoId}/hqdefault.jpg`;
    return `/api/luma/artwork?url=${encodeURIComponent(fallback)}&size=${size}`;
  }
  if (/^(?:data:image\/|blob:)/i.test(cover)) return cover;
  if (cover.startsWith("/") && !cover.startsWith("//")) return cover;
  if (!/^https?:\/\//i.test(cover)) return "/icon-192.png";
  if (!cover.startsWith("https://")) return cover;
  try {
    const hostname = new URL(cover).hostname;
    if (["yt3.googleusercontent.com", "lh3.googleusercontent.com", "i.ytimg.com"].includes(hostname)) {
      // Artwork follows the same single-origin path as search and playback.
      // A Tailscale device therefore needs only Luma's public web port.
      return `/api/luma/artwork?url=${encodeURIComponent(cover)}&size=${size}`;
    }
  } catch {
    return "/icon-192.png";
  }
  return cover;
};

export const durationLabel = (seconds: number) => `${Math.floor(seconds / 60)}:${Math.floor(seconds % 60).toString().padStart(2, "0")}`;

export const discoveryScore = (value: string, salt: string) => {
  let hash = 2166136261;
  for (const character of `${salt}|${value}`) {
    hash ^= character.charCodeAt(0);
    hash = Math.imul(hash, 16777619);
  }
  return hash >>> 0;
};

const recordingText = (value: unknown) => (typeof value === "string" ? value : "")
  .normalize("NFD")
  .replace(/[\u0300-\u036f]/g, "")
  .toLocaleLowerCase()
  // Provider results often differ only by a delivery label. Keep meaningful
  // edits such as remix, live, acoustic, slowed, and sped-up in the identity.
  .replace(/\s*(?:\(|\[|-|–|—)?\s*(?:official\s+)?(?:music\s+)?(?:video|audio|lyrics?(?:\s+video)?|visuali[sz]er|mv|4k|hd)\s*(?:\)|\])?\s*$/i, " ")
  .replace(/[^a-z0-9]+/g, " ")
  .trim()
  .replace(/\s+/g, " ");

/** Stable key for the same catalog recording when providers expose different video IDs. */
export const trackRecordingKey = (track: Pick<Track, "videoId" | "title" | "artist" | "localUrl"> | null | undefined) => {
  const candidate = track && typeof track === "object" ? track as Partial<Track> : {};
  const videoId = typeof candidate.videoId === "string" ? candidate.videoId : "";
  if (candidate.localUrl || videoId.startsWith("local-")) return `local:${videoId || candidate.localUrl || "unknown"}`;
  const title = recordingText(candidate.title);
  const artists = recordingText(candidate.artist)
    .split(/,|\s+&\s+|\s+feat(?:uring)?\.?\s+|\s+with\s+/i)
    .map(recordingText)
    .filter(Boolean)
    .sort();
  return title && artists.length
    ? `online:${title}|${artists.join("|")}`
    : `id:${videoId || (typeof candidate.id === "string" ? candidate.id : "unknown")}`;
};

export const uniqueRecordingTracks = (tracks: Track[], excluded: Track[] = []) => {
  const seen = new Set(excluded.map(trackRecordingKey));
  const unique: Track[] = [];
  for (const track of tracks) {
    const key = trackRecordingKey(track);
    if (seen.has(key)) continue;
    seen.add(key);
    unique.push(track);
  }
  return unique;
};

export const mapApiTracks = (items: ApiTrack[]): Track[] => items.map((track, index) => ({
  id: track.videoId,
  videoId: track.videoId,
  title: track.title,
  artist: track.artist,
  album: track.album,
  albumId: track.albumId,
  cover: track.cover,
  color: resultColors[index % resultColors.length],
  duration: durationLabel(track.durationSeconds || 0),
  reason: track.reason || undefined,
}));

export const normalizeSavedTrack = (track: Track | null | undefined): Track => {
  const source = track && typeof track === "object"
    ? track as Partial<Track> & { durationSeconds?: unknown }
    : {};
  const videoId = typeof source.videoId === "string" && source.videoId.trim()
    ? source.videoId.trim()
    : typeof source.id === "string" && source.id.trim() ? source.id.trim() : `unknown-${createUiId()}`;
  const id = typeof source.id === "string" && source.id.trim() ? source.id.trim() : videoId;
  const titleValue = typeof source.title === "string" ? source.title : "";
  const artistValue = typeof source.artist === "string" ? source.artist : "";
  const durationValue = typeof source.duration === "string" ? source.duration.trim() : "";
  const durationSeconds = typeof source.durationSeconds === "number"
    ? source.durationSeconds
    : typeof source.durationSeconds === "string" ? Number(source.durationSeconds) : Number.NaN;
  const duration = /^\d+(?::\d{1,2}){1,2}$/.test(durationValue)
    ? durationValue
    : Number.isFinite(durationSeconds) && durationSeconds >= 0
      ? durationLabel(durationSeconds)
      : "0:00";
  const suppliedCover = typeof source.cover === "string" ? source.cover.trim() : "";
  const cover = suppliedCover || (/^[\w-]{11}$/.test(videoId)
    ? `https://i.ytimg.com/vi/${videoId}/hqdefault.jpg`
    : "/icon-192.png");
  const legacySeedId = legacySeedTrackIds[videoId];
  const canonicalSeed = legacySeedId ? seedTracks.find((seed) => seed.videoId === legacySeedId) : undefined;
  const savedTrack: Track = {
    ...source,
    id,
    videoId,
    title: titleValue || "Unknown track",
    artist: artistValue || "Unknown artist",
    album: typeof source.album === "string" ? source.album : "",
    albumId: typeof source.albumId === "string" ? source.albumId : undefined,
    cover,
    color: typeof source.color === "string" && source.color.trim() ? source.color.trim() : "",
    duration,
    reason: typeof source.reason === "string" ? source.reason : undefined,
    localUrl: typeof source.localUrl === "string" ? source.localUrl : undefined,
  };
  const hydratedTrack = canonicalSeed ? { ...savedTrack, ...canonicalSeed } : savedTrack;
  let title = hydratedTrack.title.split("|")[0]
    .replace(/\s*[\[(](?:official\s*)?(?:music\s*)?(?:video|audio|lyrics?|lyric video|visualizer|mv|hd|4k)[^\])]*[\])]/gi, "")
    .trim();
  let artist = hydratedTrack.artist
    .replace(/^Official\s+/i, "")
    .replace(/\s+Official$/i, "")
    .replace(/\s*-\s*Topic$/i, "")
    .replace(/VEVO$/i, "")
    .trim();
  const parts = title.split(/\s+[-–—]\s+/, 2);
  if (parts.length === 2 && parts[0].length <= 80) {
    artist = parts[0].trim();
    title = parts[1].trim();
  }
  // Android profile snapshots do not include presentation-only fields such as
  // color. Older web code treated color as required and threw while hydrating
  // the whole liked-track list, leaving the library empty.
  const savedColor = hydratedTrack.color || resultColors[discoveryScore(hydratedTrack.videoId || hydratedTrack.id, "saved-track") % resultColors.length];
  const color = ["#d7ff3f", "#64e4b3", "#38d9a9"].includes(savedColor.toLowerCase()) ? "#8b5cf6" : savedColor;
  return { ...hydratedTrack, title: title || hydratedTrack.title, artist: artist || hydratedTrack.artist, color };
};
