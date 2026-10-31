import { localAudioApi } from "@/features/music/data/luma-api";
import type { PublicListenerProfile } from "@/features/music/domain/models";
import { getListenerDeviceId } from "@/features/music/lib/listener-identity";

type PublicProfileResponse = { profile?: PublicListenerProfile; error?: string };

export async function fetchPublicListenerProfile(profileId: string, signal?: AbortSignal): Promise<PublicListenerProfile> {
  const response = await fetch(`${localAudioApi()}/public-profiles?id=${encodeURIComponent(profileId)}`, {
    cache: "no-store",
    credentials: "same-origin",
    signal,
    headers: { "x-luma-device-id": getListenerDeviceId() },
  });
  const payload = await response.json().catch(() => ({})) as PublicProfileResponse;
  if (!response.ok || !payload.profile) throw new Error(payload.error || "This listener profile is unavailable.");
  return payload.profile;
}
