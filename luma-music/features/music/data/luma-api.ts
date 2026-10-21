/**
 * The browser only talks to the Luma web origin. The web runtime forwards
 * these requests to the audio service over Docker's private network (or to
 * the local service in development). This keeps Tailscale access on :8787.
 */
export const localAudioApi = () => "/api/luma";

export const streamUrl = (videoId: string) => `${localAudioApi()}/stream?id=${encodeURIComponent(videoId)}`;

export const downloadUrl = (videoId: string) => `${localAudioApi()}/download?id=${encodeURIComponent(videoId)}`;
