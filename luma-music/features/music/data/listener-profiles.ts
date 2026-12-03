import { localAudioApi } from "@/features/music/data/luma-api";
import { getListenerDeviceId, type ListenerProfile } from "@/features/music/lib/listener-identity";

type ApiListenerProfile = {
  id: string;
  name: string;
  avatarDataUrl: string;
  createdAt: number;
  familySynced?: boolean;
  profileAccent?: string;
};

type ProfilesResponse = { profiles?: ApiListenerProfile[]; error?: string };
export type GoogleSession = { authenticated: boolean; email: string | null; profileId: string | null };

export class ListenerProfileRequestError extends Error {
  constructor(message: string, readonly status: number, readonly code?: string) {
    super(message);
    this.name = "ListenerProfileRequestError";
  }
}

export function isGoogleSessionExpired(status?: number, code?: string, message?: string): boolean {
  return status === 401 || /token[_ -]?expired|invalid[_ -]?grant/i.test(`${code || ""} ${message || ""}`);
}

function reportExpiredGoogleResponse(status: number, code?: string, message?: string) {
  if (typeof window !== "undefined" && isGoogleSessionExpired(status, code, message)) {
    window.dispatchEvent(new Event("luma:google-session-expired"));
  }
}

export async function fetchGoogleSession(signal?: AbortSignal): Promise<GoogleSession> {
  const response = await fetch(`${localAudioApi()}/google-session`, { cache: "no-store", credentials: "same-origin", signal });
  const payload = await response.json().catch(() => ({})) as GoogleSession & { error?: string; code?: string };
  if (!response.ok) {
    reportExpiredGoogleResponse(response.status, payload.code, payload.error);
    throw new ListenerProfileRequestError(payload.error || "Could not check the Google session.", response.status, payload.code);
  }
  return { authenticated: Boolean(payload.authenticated), email: payload.email || null, profileId: payload.profileId || null };
}

export async function fetchListenerProfiles(signal?: AbortSignal): Promise<ListenerProfile[]> {
  const response = await fetch(`${localAudioApi()}/profiles`, { cache: "no-store", signal, headers: { "x-luma-device-id": getListenerDeviceId() } });
  const payload = await response.json().catch(() => ({})) as ProfilesResponse & { code?: string };
  if (!response.ok) {
    reportExpiredGoogleResponse(response.status, payload.code, payload.error);
    throw new ListenerProfileRequestError(payload.error || "Could not load listener profiles.", response.status, payload.code);
  }
  return Array.isArray(payload.profiles)
    ? payload.profiles.filter((profile) => profile && typeof profile.id === "string" && typeof profile.name === "string")
      .map((profile) => ({ ...profile, avatarDataUrl: profile.avatarDataUrl || "", createdAt: Number(profile.createdAt) || Date.now(), profileAccent: profile.profileAccent || "#606B78", deviceId: getListenerDeviceId(), syncPending: false }))
    : [];
}

export async function saveListenerProfileRemote(profile: Pick<ListenerProfile, "id" | "name" | "avatarDataUrl"> & Partial<Pick<ListenerProfile, "profileAccent">>, googleAccessToken?: string, joinGoogleGroup = false): Promise<void> {
  const response = await fetch(`${localAudioApi()}/profiles`, {
    method: "POST",
    headers: { "Content-Type": "application/json", "x-luma-device-id": getListenerDeviceId() },
    body: JSON.stringify({
      id: profile.id,
      displayName: profile.name,
      avatarId: profile.avatarDataUrl,
      ...(profile.profileAccent ? { profileAccent: profile.profileAccent } : {}),
      ...(googleAccessToken ? { googleAccessToken } : {}),
      ...(joinGoogleGroup ? { joinGoogleGroup: true } : {}),
    }),
  });
  const payload = await response.json().catch(() => ({})) as { error?: string; code?: string };
  if (!response.ok) {
    reportExpiredGoogleResponse(response.status, payload.code, payload.error);
    throw new ListenerProfileRequestError(payload.error || "Could not save listener profile.", response.status, payload.code);
  }
}

export async function deleteListenerProfileRemote(profileId: string): Promise<void> {
  const response = await fetch(`${localAudioApi()}/profiles?id=${encodeURIComponent(profileId)}`, {
    method: "DELETE",
    cache: "no-store",
    headers: { "x-luma-device-id": getListenerDeviceId() },
  });
  const payload = await response.json().catch(() => ({})) as { error?: string; code?: string };
  if (!response.ok) {
    reportExpiredGoogleResponse(response.status, payload.code, payload.error);
    throw new ListenerProfileRequestError(payload.error || "Could not delete listener profile.", response.status, payload.code);
  }
}
