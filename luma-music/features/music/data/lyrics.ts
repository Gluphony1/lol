import { localAudioApi } from "@/features/music/data/luma-api";
import type { LyricLine, Track } from "@/features/music/domain/models";

export type MatchedLyrics = { lines: LyricLine[]; language: string };

const lyricsCache = new Map<string, MatchedLyrics>();

type LyricsPayload = {
  lines?: unknown;
  language?: unknown;
};

function parsePayload(payload: LyricsPayload): MatchedLyrics | null {
  if (!Array.isArray(payload.lines)) return null;

  const lines = payload.lines.flatMap((value): LyricLine[] => {
    if (!value || typeof value !== "object") return [];
    const line = value as Record<string, unknown>;
    const text = typeof line.text === "string" ? line.text.trim() : "";
    const start = typeof line.start === "number" && Number.isFinite(line.start)
      ? line.start
      : null;
    const duration = typeof line.duration === "number" && Number.isFinite(line.duration)
      ? Math.max(0, line.duration)
      : 0;
    return text ? [{ start, duration, text }] : [];
  }).slice(0, 400);

  if (!lines.length) return null;
  return {
    lines,
    language: typeof payload.language === "string" ? payload.language : "",
  };
}

export async function fetchMatchedLyrics(
  track: Pick<Track, "videoId" | "title" | "artist" | "album">,
  durationSeconds: number,
  signal: AbortSignal,
): Promise<MatchedLyrics | null> {
  const duration = Number.isFinite(durationSeconds)
    ? Math.max(0, Math.round(durationSeconds))
    : 0;
  const cacheKey = [track.videoId, track.title, track.artist, track.album, duration].join("|");
  const cached = lyricsCache.get(cacheKey);
  if (cached) return cached;

  const params = new URLSearchParams({
    id: track.videoId,
    title: track.title,
    artist: track.artist,
    album: track.album,
    duration: String(duration),
  });
  const response = await fetch(`${localAudioApi()}/lyrics?${params}`, {
    cache: "no-store",
    signal,
  });
  if (!response.ok) return null;

  const payload: unknown = await response.json().catch(() => null);
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) return null;
  const result = parsePayload(payload as LyricsPayload);
  if (result) lyricsCache.set(cacheKey, result);
  return result;
}
