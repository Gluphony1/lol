import { localAudioApi } from "@/features/music/data/luma-api";
import type { Playlist, PublicPlaylist, PublicPlaylistSummary, Track } from "@/features/music/domain/models";
import { getListenerDeviceId } from "@/features/music/lib/listener-identity";

type PublicPlaylistResponse = {
  playlists?: PublicPlaylistSummary[];
  playlist?: PublicPlaylist;
  error?: string;
};

export class PublicPlaylistRequestError extends Error {
  constructor(readonly status: number, message: string) {
    super(message);
  }
}

const PUBLIC_PLAYLIST_CACHE_KEY = "luma:community-playlists:v1";
let publicPlaylistsMemoryCache: PublicPlaylistSummary[] | null = null;

export function getCachedPublicPlaylists(): PublicPlaylistSummary[] | null {
  if (publicPlaylistsMemoryCache) return publicPlaylistsMemoryCache;
  if (typeof window === "undefined") return null;
  try {
    const cached = JSON.parse(window.localStorage.getItem(PUBLIC_PLAYLIST_CACHE_KEY) || "null") as unknown;
    if (!Array.isArray(cached)) return null;
    publicPlaylistsMemoryCache = cached.filter((item): item is PublicPlaylistSummary => Boolean(item && typeof item.id === "string" && typeof item.name === "string"));
    return publicPlaylistsMemoryCache;
  } catch {
    return null;
  }
}

function cachePublicPlaylists(playlists: PublicPlaylistSummary[]) {
  publicPlaylistsMemoryCache = playlists;
  try { window.localStorage.setItem(PUBLIC_PLAYLIST_CACHE_KEY, JSON.stringify(playlists)); } catch { /* The memory cache still serves this session. */ }
}

function forgetCachedPublicPlaylist(playlistId: string) {
  const cached = getCachedPublicPlaylists();
  if (cached?.some((playlist) => playlist.id === playlistId)) {
    cachePublicPlaylists(cached.filter((playlist) => playlist.id !== playlistId));
  }
}

async function requestPublicPlaylists(url: string, init?: RequestInit) {
  const controller = new AbortController();
  const parentSignal = init?.signal;
  const timeoutId = init?.method && init.method !== "GET" ? null : setTimeout(() => controller.abort(new DOMException("Request timed out", "TimeoutError")), 8_000);
  const abortFromParent = () => controller.abort(parentSignal?.reason);
  if (parentSignal?.aborted) abortFromParent();
  else parentSignal?.addEventListener("abort", abortFromParent, { once: true });
  try {
    const response = await fetch(url, {
      cache: "no-store",
      credentials: "same-origin",
      ...init,
      signal: controller.signal,
      headers: {
        "x-luma-device-id": getListenerDeviceId(),
        ...(init?.headers || {}),
      },
    });
    const payload = await response.json().catch(() => null) as PublicPlaylistResponse | null;
    if (!response.ok) throw new PublicPlaylistRequestError(response.status, payload?.error || "Could not load community playlists.");
    if (!payload || typeof payload !== "object" || Array.isArray(payload)) throw new Error("Luma returned an invalid community response.");
    return payload;
  } catch (error) {
    if (controller.signal.aborted && !parentSignal?.aborted) throw new Error("Community playlists took too long to load. Try again.");
    throw error;
  } finally {
    if (timeoutId !== null) clearTimeout(timeoutId);
    parentSignal?.removeEventListener("abort", abortFromParent);
  }
}

export async function fetchPublicPlaylists(signal?: AbortSignal): Promise<PublicPlaylistSummary[]> {
  const payload = await requestPublicPlaylists(localAudioApi() + "/public-playlists", { signal });
  if (!Array.isArray(payload.playlists)) throw new Error("Luma did not return the community playlist list.");
  const playlists = payload.playlists;
  if (typeof window !== "undefined") cachePublicPlaylists(playlists);
  return playlists;
}

export async function fetchPublicPlaylist(playlistId: string, signal?: AbortSignal): Promise<PublicPlaylist> {
  try {
    const payload = await requestPublicPlaylists(localAudioApi() + "/public-playlists?id=" + encodeURIComponent(playlistId), { signal });
    if (payload.playlist?.id !== playlistId || !Array.isArray(payload.playlist.tracks)) {
      throw new Error("Luma returned an invalid playlist.");
    }
    return payload.playlist;
  } catch (error) {
    if (!signal?.aborted && error instanceof PublicPlaylistRequestError && error.status === 404) forgetCachedPublicPlaylist(playlistId);
    throw error;
  }
}

export async function publishPlaylist(profileId: string, playlist: Playlist, action: "publish" | "update" = "publish"): Promise<void> {
  await requestPublicPlaylists(localAudioApi() + "/public-playlists?profile=" + encodeURIComponent(profileId), {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      action,
      playlist: {
        id: playlist.id,
        name: playlist.name,
        description: playlist.description || "",
        coverUrl: playlist.coverUrl || "",
        tracks: playlist.tracks.filter((track) => !track.localUrl),
      },
    }),
  });
}

export async function unpublishPlaylist(profileId: string, playlistId: string): Promise<void> {
  await requestPublicPlaylists(localAudioApi() + "/public-playlists?profile=" + encodeURIComponent(profileId), {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ action: "unpublish", playlistId }),
  });
}

export function publicPlaylistTracks(playlist: PublicPlaylist): Track[] {
  return playlist.tracks.map((track) => ({ ...track, localUrl: undefined }));
}
