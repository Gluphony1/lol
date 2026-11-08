import { legacySeedTrackIds, resultColors, seedTracks } from "@/features/music/data/seed-tracks";
import type { ApiTrack, Track } from "@/features/music/domain/models";

export const createUiId = () => {
  if (typeof globalThis.crypto?.randomUUID === "function") return globalThis.crypto.randomUUID();
  return `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`;
};

export const artworkUrl = (cover: string, requestedSize = 320) => {
  if (!cover.startsWith("https://")) return cover;
  try {
    const hostname = new URL(cover).hostname;
    if (["yt3.googleusercontent.com", "lh3.googleusercontent.com", "i.ytimg.com"].includes(hostname)) {
      // Artwork follows the same single-origin path as search and playback.
      // A Tailscale device therefore needs only Luma's public web port.
      const size = requestedSize <= 320 ? 320 : requestedSize <= 480 ? 480 : 720;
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

const recordingText = (value: string) => value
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
export const trackRecordingKey = (track: Pick<Track, "videoId" | "title" | "artist" | "localUrl">) => {
  if (track.localUrl || track.videoId.startsWith("local-")) return `local:${track.videoId}`;
  const title = recordingText(track.title);
  const artists = track.artist
    .split(/,|\s+&\s+|\s+feat(?:uring)?\.?\s+|\s+with\s+/i)
    .map(recordingText)
    .filter(Boolean)
    .sort();
  return title && artists.length
    ? `online:${title}|${artists.join("|")}`
    : `id:${track.videoId}`;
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

export const normalizeSavedTrack = (track: Track): Track => {
  const legacySeedId = legacySeedTrackIds[track.videoId];
  const canonicalSeed = legacySeedId ? seedTracks.find((seed) => seed.videoId === legacySeedId) : undefined;
  const savedTrack = canonicalSeed ? { ...track, ...canonicalSeed } : track;
  let title = savedTrack.title.split("|")[0]
    .replace(/\s*[\[(](?:official\s*)?(?:music\s*)?(?:video|audio|lyrics?|lyric video|visualizer|mv|hd|4k)[^\])]*[\])]/gi, "")
    .trim();
  let artist = savedTrack.artist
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
  const color = ["#d7ff3f", "#64e4b3", "#38d9a9"].includes(savedTrack.color.toLowerCase()) ? "#8b5cf6" : savedTrack.color;
  return { ...savedTrack, title: title || savedTrack.title, artist: artist || savedTrack.artist, color };
};
