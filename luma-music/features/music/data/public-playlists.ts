import { localAudioApi } from "@/features/music/data/luma-api";
import type { Playlist, PublicPlaylist, PublicPlaylistSummary, Track } from "@/features/music/domain/models";
import { getListenerDeviceId } from "@/features/music/lib/listener-identity";

type PublicPlaylistResponse = {
  playlists?: PublicPlaylistSummary[];
  playlist?: PublicPlaylist;
  error?: string;
};

async function requestPublicPlaylists(url: string, init?: RequestInit) {
  const response = await fetch(url, {
    cache: "no-store",
    credentials: "same-origin",
    ...init,
    headers: {
      "x-luma-device-id": getListenerDeviceId(),
      ...(init?.headers || {}),
    },
  });
  const payload = await response.json() as PublicPlaylistResponse;
  if (!response.ok) throw new Error(payload.error || "Could not load community playlists.");
  return payload;
}

export async function fetchPublicPlaylists(signal?: AbortSignal): Promise<PublicPlaylistSummary[]> {
  const payload = await requestPublicPlaylists(localAudioApi() + "/public-playlists", { signal });
  return Array.isArray(payload.playlists) ? payload.playlists : [];
}

export async function fetchPublicPlaylist(playlistId: string): Promise<PublicPlaylist> {
  const payload = await requestPublicPlaylists(localAudioApi() + "/public-playlists?id=" + encodeURIComponent(playlistId));
  if (!payload.playlist) throw new Error("This public playlist is no longer available.");
  return payload.playlist;
}

export async function publishPlaylist(profileId: string, playlist: Playlist): Promise<void> {
  await requestPublicPlaylists(localAudioApi() + "/public-playlists?profile=" + encodeURIComponent(profileId), {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      action: "publish",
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
