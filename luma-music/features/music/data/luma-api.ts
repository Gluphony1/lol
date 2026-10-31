/**
 * The browser only talks to the Luma web origin. The web runtime forwards
 * these requests to the audio service over Docker's private network (or to
 * the local service in development). This keeps Tailscale access on :8787.
 */
import type { Track } from "@/features/music/domain/models";

export const localAudioApi = () => "/api/luma";

export const audioTrackQuery = (track: Track) => {
  const params = new URLSearchParams({ id: track.videoId, title: track.title, artist: track.artist });
  if (track.album) params.set("album", track.album);
  if (track.albumId) params.set("albumId", track.albumId);
  if (track.duration) params.set("duration", track.duration);
  return params.toString();
};

export const audioTrackActionUrl = (action: "prepare" | "refresh", track: Track) =>
  `${localAudioApi()}/${action}?${audioTrackQuery(track)}`;

export const streamUrl = (videoId: string, track?: Track) => {
  const query = track
    ? audioTrackQuery({ ...track, videoId })
    : new URLSearchParams({ id: videoId }).toString();
  return `${localAudioApi()}/stream?${query}`;
};

export const downloadUrl = (videoId: string) => `${localAudioApi()}/download?id=${encodeURIComponent(videoId)}`;
