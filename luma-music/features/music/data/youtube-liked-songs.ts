import { mapApiTracks } from "@/features/music/lib/track-utils";
import type { ApiTrack, Track } from "@/features/music/domain/models";

type YouTubeVideo = {
  id?: string;
  snippet?: {
    title?: string;
    channelTitle?: string;
    categoryId?: string;
    thumbnails?: Record<string, { url?: string }>;
  };
  contentDetails?: { duration?: string };
};

type YouTubeChannelListResponse = {
  items?: Array<{
    contentDetails?: { relatedPlaylists?: { likes?: string } };
  }>;
};

type YouTubePlaylistItemsResponse = {
  nextPageToken?: string;
  pageInfo?: { totalResults?: number };
  items?: Array<{
    snippet?: { resourceId?: { videoId?: string } };
    contentDetails?: { videoId?: string };
  }>;
};

type YouTubeThumbnails = NonNullable<YouTubeVideo["snippet"]>["thumbnails"];
type YouTubeVideosResponse = {
  nextPageToken?: string;
  pageInfo?: { totalResults?: number };
  items?: YouTubeVideo[];
};
type YouTubeErrorResponse = { error?: { message?: string; errors?: Array<{ reason?: string }> } };

export type YouTubeLikesProgress = { phase: "likes"; completed: number; total?: number };

export type YouTubeLikesImportPreview = {
  accountEmail: string;
  sourceCount: number;
  readCount: number;
  duplicateCount: number;
  nonMusicCount: number;
  unavailableCount: number;
  alreadyLikedCount: number;
  truncated: boolean;
  songs: Track[];
  newSongs: Track[];
};

const youtubeApiRequest = async <T>(resource: string, params: URLSearchParams, accessToken: string, signal: AbortSignal): Promise<T> => {
  const response = await fetch(`https://www.googleapis.com/youtube/v3/${resource}?${params.toString()}`, {
    cache: "no-store",
    headers: { Authorization: `Bearer ${accessToken}` },
    signal,
  });
  const payload = await response.json().catch(() => ({})) as YouTubeErrorResponse & T;
  if (response.ok) return payload;

  const reason = payload.error?.errors?.[0]?.reason || "";
  if (response.status === 401) throw new Error("Google's YouTube access expired. Reconnect Google and try again.");
  if (response.status === 403 && reason === "accessNotConfigured") throw new Error("Enable YouTube Data API v3 for Luma's Google Cloud project, then try again.");
  if (response.status === 403 && reason === "insufficientPermissions") throw new Error("Google did not grant YouTube read access. Reconnect and accept the read-only permission.");
  if (response.status === 403 && reason === "quotaExceeded") throw new Error("YouTube temporarily limited this import. Wait a little and try again.");
  if (response.status === 403) throw new Error("Google denied access to your YouTube likes. Check that this account is allowed by Luma's Google OAuth test-user settings.");
  throw new Error(payload.error?.message || `YouTube could not return ${resource}.`);
};

const parseDurationSeconds = (duration: string | undefined) => {
  if (!duration) return 0;
  const match = duration.match(/^PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?$/);
  if (!match) return 0;
  return Number(match[1] || 0) * 3600 + Number(match[2] || 0) * 60 + Number(match[3] || 0);
};

const bestThumbnail = (thumbnails: YouTubeThumbnails) => {
  if (!thumbnails || typeof thumbnails !== "object") return "";
  for (const size of ["maxres", "standard", "high", "medium", "default"]) {
    const url = (thumbnails as Record<string, { url?: string }>)[size]?.url;
    if (url) return url;
  }
  return "";
};

const looksLikeNonMusicVideo = (title: string) => {
  const normalized = title
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase();
  if (/\b(biografia|biography|documental|documentary|review|reaction|reaccion|explained|explainer|tutorial|analisis|analysis|noticias|news|interview|podcast|episode|vlog|challenge|prank|gameplay|walkthrough|behind the scenes|making of)\b/.test(normalized)) {
    return true;
  }
  const artistQuestion = /^\s*[¿?]?\s*(who is|quien es|what is|que es)\b/.test(normalized);
  const socialVideoTag = /#(fyp|shorts|viral|tiktok)\b/.test(normalized);
  return artistQuestion && (normalized.includes("?") || socialVideoTag);
};

/** Reads the authenticated account's likes directly; no public playlist or channel lookup is needed. */
export async function fetchYouTubeLikedSongs({
  accessToken,
  accountEmail,
  existingTracks,
  existingLikedIds,
  onProgress,
  signal,
}: {
  accessToken: string;
  accountEmail: string;
  existingTracks: Track[];
  existingLikedIds: string[];
  onProgress?: (progress: YouTubeLikesProgress) => void;
  signal: AbortSignal;
}): Promise<YouTubeLikesImportPreview> {
  const videos: YouTubeVideo[] = [];
  let sourceCount = 0;
  let readCount = 0;
  let unavailableCount = 0;
  let pageToken = "";
  const seenPageTokens = new Set<string>();

  const channel = await youtubeApiRequest<YouTubeChannelListResponse>(
    "channels",
    new URLSearchParams({ part: "contentDetails", mine: "true" }),
    accessToken,
    signal,
  );
  const likesPlaylistId = channel.items?.[0]?.contentDetails?.relatedPlaylists?.likes?.trim();
  if (!likesPlaylistId) {
    throw new Error("Google did not return a liked-videos playlist for this account.");
  }

  do {
    const params = new URLSearchParams({
      part: "snippet,contentDetails",
      playlistId: likesPlaylistId,
      maxResults: "50",
    });
    if (pageToken) params.set("pageToken", pageToken);
    const page = await youtubeApiRequest<YouTubePlaylistItemsResponse>(
      "playlistItems",
      params,
      accessToken,
      signal,
    );
    if (readCount === 0) sourceCount = Number(page.pageInfo?.totalResults) || 0;
    const playlistItems = page.items || [];
    readCount += playlistItems.length;
    onProgress?.({ phase: "likes", completed: readCount, total: sourceCount || undefined });

    const pageIds = playlistItems
      .map((item) => item.contentDetails?.videoId || item.snippet?.resourceId?.videoId || "")
      .filter(Boolean);
    unavailableCount += playlistItems.length - pageIds.length;

    const detailsById = new Map<string, YouTubeVideo>();
    for (let index = 0; index < pageIds.length; index += 50) {
      const ids = [...new Set(pageIds.slice(index, index + 50))];
      const details = await youtubeApiRequest<YouTubeVideosResponse>(
        "videos",
        new URLSearchParams({ part: "snippet,contentDetails", id: ids.join(",") }),
        accessToken,
        signal,
      );
      for (const video of details.items || []) {
        if (video.id) detailsById.set(video.id, video);
      }
    }
    for (const videoId of pageIds) {
      videos.push(detailsById.get(videoId) || { id: videoId });
    }

    const nextPageToken = page.nextPageToken || "";
    if (nextPageToken && seenPageTokens.has(nextPageToken)) {
      throw new Error("YouTube repeated a page while reading likes. No import was saved; retry later.");
    }
    if (nextPageToken) seenPageTokens.add(nextPageToken);
    pageToken = nextPageToken;
  } while (pageToken);

  const rawIds = videos.map((video) => video.id || "").filter(Boolean);
  const uniqueIds = [...new Set(rawIds)];
  const duplicateCount = rawIds.length - uniqueIds.length;
  const knownTracks = new Map<string, Track>();
  for (const track of existingTracks) {
    if (track.videoId) knownTracks.set(track.videoId, track);
    if (track.id) knownTracks.set(track.id, track);
  }

  const apiTracks: ApiTrack[] = [];
  const eligibleMusicIds = new Set<string>();
  let nonMusicCount = 0;
  for (const video of videos) {
    const videoId = video.id || "";
    if (!videoId) {
      unavailableCount += 1;
      continue;
    }
    const snippet = video.snippet;
    if (!snippet?.title?.trim()) {
      unavailableCount += 1;
      continue;
    }
    if (snippet.categoryId !== "10" || looksLikeNonMusicVideo(snippet.title)) {
      nonMusicCount += 1;
      continue;
    }
    eligibleMusicIds.add(videoId);
    if (knownTracks.has(videoId)) continue;
    apiTracks.push({
      videoId,
      title: snippet.title.trim(),
      artist: (snippet.channelTitle || "YouTube Music").replace(/\s+-\s+Topic$/i, ""),
      album: "",
      cover: bestThumbnail(snippet.thumbnails),
      durationSeconds: parseDurationSeconds(video.contentDetails?.duration),
    });
  }

  const mappedTracks = new Map(mapApiTracks(apiTracks).map((track) => [track.videoId, track]));
  const songs = uniqueIds.flatMap((videoId) => {
    if (!eligibleMusicIds.has(videoId)) return [];
    const knownTrack = knownTracks.get(videoId);
    if (knownTrack) return [knownTrack];
    const mappedTrack = mappedTracks.get(videoId);
    return mappedTrack ? [mappedTrack] : [];
  });
  const existingLiked = new Set(existingLikedIds);
  const alreadyLikedCount = songs.filter((track) => existingLiked.has(track.videoId) || existingLiked.has(track.id)).length;
  const newSongs = songs.filter((track) => !existingLiked.has(track.videoId) && !existingLiked.has(track.id));

  return {
    accountEmail,
    sourceCount: Math.max(sourceCount, readCount),
    readCount,
    duplicateCount,
    nonMusicCount,
    unavailableCount,
    alreadyLikedCount,
    truncated: sourceCount > readCount,
    songs,
    newSongs,
  };
}
