import type { LyricLine, Track } from "@/features/music/domain/models";

type LrclibRecord = {
  trackName?: string;
  artistName?: string;
  albumName?: string;
  duration?: number;
  instrumental?: boolean;
  plainLyrics?: string | null;
  syncedLyrics?: string | null;
};

export type MatchedLyrics = { lines: LyricLine[]; language: string };

const lyricsCache = new Map<string, MatchedLyrics>();

function normalizeSignature(value: string): string {
  return value
    .normalize("NFKD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLocaleLowerCase()
    .replace(/&/g, " and ")
    .replace(/[^a-z0-9]+/g, " ")
    .trim()
    .replace(/\s+/g, " ");
}

function normalizeArtistSignature(value: string): string {
  return normalizeSignature(value)
    .replace(/\b(?:and|feat|featuring|with)\b/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

function sameArtist(requested: string, matched: string): boolean {
  const normalizedRequested = normalizeArtistSignature(requested);
  const normalizedMatched = normalizeArtistSignature(matched);
  if (!normalizedRequested || !normalizedMatched) return false;
  const requestedArtists = normalizedRequested.split(" ");
  const matchedArtists = new Set(normalizedMatched.split(" "));
  return requestedArtists.every((artist) => matchedArtists.has(artist));
}

function usableAlbumName(value: string): string {
  const album = value.trim();
  const normalized = normalizeSignature(album);
  if (["", "single", "unknown", "unknown album", "youtube music"].includes(normalized)) return "";
  return album;
}

function isSameAlbum(requestedAlbum: string, matchedAlbum: string): boolean {
  const requested = normalizeSignature(requestedAlbum);
  const matched = normalizeSignature(matchedAlbum);
  return matched === requested || matched.startsWith(`${requested} single`) || matched.startsWith(`${requested} ep`);
}

function parseLyrics(record: LrclibRecord): LyricLine[] {
  const syncedLyrics = record.syncedLyrics || "";
  const lines = syncedLyrics.split(/\r?\n/).flatMap((line): LyricLine[] => {
    const match = line.match(/^\[(\d{1,2}):(\d{2}(?:\.\d{1,3})?)\]\s*(.*)$/);
    const text = match?.[3]?.split("^")[0].trim();
    if (!match || !text) return [];
    return [{ start: Number(match[1]) * 60 + Number(match[2]), duration: 0, text }];
  });
  if (lines.length) return lines.slice(0, 400);
  return (record.plainLyrics || "")
    .split(/\r?\n/)
    .map((line) => line.split("^")[0].trim())
    .filter(Boolean)
    .slice(0, 400)
    .map((text) => ({ start: null, duration: 0, text }));
}

export async function fetchMatchedLyrics(track: Pick<Track, "title" | "artist" | "album">, durationSeconds: number, signal: AbortSignal): Promise<MatchedLyrics | null> {
  const cacheKey = [track.title, track.artist, track.album, Math.round(durationSeconds)].map((value) => normalizeSignature(String(value))).join("|");
  const cached = lyricsCache.get(cacheKey);
  if (cached) return cached;

  const requestedAlbum = usableAlbumName(track.album);
  const params = new URLSearchParams({ track_name: track.title, artist_name: track.artist });
  if (requestedAlbum) params.set("album_name", requestedAlbum);
  // Generic provider labels often come with a different cut length than the
  // canonical lyric entry. Without a real release name, let LRCLIB match the
  // exact title + artist instead of turning harmless metadata drift into a 404.
  if (requestedAlbum && durationSeconds > 0) params.set("duration", String(Math.round(durationSeconds)));

  const response = await fetch(`https://lrclib.net/api/get?${params.toString()}`, {
    cache: "force-cache",
    headers: { "X-User-Agent": "Luma Music (https://luma.tail7625a9.ts.net)" },
    signal,
  });
  const isUsableMatch = (record: LrclibRecord, requireAlbum: boolean) => {
    const titleMatches = normalizeSignature(record.trackName || "") === normalizeSignature(track.title);
    const artistMatches = sameArtist(track.artist, record.artistName || "");
    const albumMatches = !requireAlbum || !requestedAlbum || isSameAlbum(requestedAlbum, record.albumName || "");
    const durationTolerance = Math.max(20, Math.round(durationSeconds * 0.12));
    const durationMatches =
      !durationSeconds ||
      !Number.isFinite(record.duration) ||
      Math.abs((record.duration || 0) - durationSeconds) <= durationTolerance;
    return titleMatches && artistMatches && albumMatches && durationMatches && !record.instrumental;
  };

  let matchedRecord: LrclibRecord | null = null;
  if (response.ok) {
    const payload: unknown = await response.json().catch(() => null);
    if (payload && typeof payload === "object" && !Array.isArray(payload)) {
      const record = payload as LrclibRecord;
      if (isUsableMatch(record, true)) matchedRecord = record;
    }
  }

  if (!matchedRecord) {
    const searchParams = new URLSearchParams({ track_name: track.title, artist_name: track.artist });
    if (requestedAlbum) searchParams.set("album_name", requestedAlbum);
    const searchResponse = await fetch(`https://lrclib.net/api/search?${searchParams.toString()}`, {
      cache: "force-cache",
      headers: { "X-User-Agent": "Luma Music (https://luma.tail7625a9.ts.net)" },
      signal,
    });
    if (!searchResponse.ok) return null;
    const payload: unknown = await searchResponse.json();
    if (!Array.isArray(payload)) return null;
    const records = payload.filter(
      (record): record is LrclibRecord => Boolean(record && typeof record === "object"),
    );
    const candidates = records
      .filter((record) => isUsableMatch(record, false))
      .sort((left, right) => {
        const leftAlbumMatch = Boolean(
          requestedAlbum && isSameAlbum(requestedAlbum, left.albumName || ""),
        );
        const rightAlbumMatch = Boolean(
          requestedAlbum && isSameAlbum(requestedAlbum, right.albumName || ""),
        );
        const albumDifference = Number(rightAlbumMatch) - Number(leftAlbumMatch);
        if (albumDifference) return albumDifference;
        const leftDistance = durationSeconds && Number.isFinite(left.duration)
          ? Math.abs((left.duration || 0) - durationSeconds)
          : Number.POSITIVE_INFINITY;
        const rightDistance = durationSeconds && Number.isFinite(right.duration)
          ? Math.abs((right.duration || 0) - durationSeconds)
          : Number.POSITIVE_INFINITY;
        if (leftDistance !== rightDistance) return leftDistance - rightDistance;
        return Number(Boolean(right.syncedLyrics)) - Number(Boolean(left.syncedLyrics));
      });
    matchedRecord = candidates[0] || null;
  }

  if (!matchedRecord) return null;
  const lines = parseLyrics(matchedRecord);
  if (!lines.length) return null;
  const result = { lines, language: "" };
  lyricsCache.set(cacheKey, result);
  return result;
}
