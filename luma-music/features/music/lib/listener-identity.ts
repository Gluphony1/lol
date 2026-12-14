const LISTENER_KEY = "luma-listener-identity-v1";
export const LISTENER_ID_KEY = "luma-listener-profile-id-v1";
export const LISTENER_PROFILES_KEY = "luma-listener-profiles-v1";
export const LISTENER_SESSION_KEY = "luma-listener-session-profile-v1";
export const SYNC_BRAND_ACCENT_KEY = "luma:sync-brand-accent";
const LISTENER_DEVICE_KEY = "luma-listener-device-id-v1";

export type ListenerProfile = { id: string; name: string; avatarDataUrl: string; createdAt: number; profileAccent?: string; syncPending?: boolean; deviceId?: string; familySynced?: boolean; googleLinked?: boolean };

/** Only unhide listener profiles confirmed by the Google account authenticated in this browser. */
export const restoreAuthenticatedGoogleProfileIds = (disconnectedIds: string[], authenticatedProfiles: ListenerProfile[]) => {
  const authenticatedIds = new Set(
    authenticatedProfiles
      .filter((profile) => profile.familySynced || profile.googleLinked)
      .map((profile) => profile.id),
  );
  return disconnectedIds.filter((id) => !authenticatedIds.has(id));
};

const validProfileId = (value: string) => /^[A-Za-z0-9_-]{8,80}$/.test(value);

const createProfileId = () => {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") return crypto.randomUUID();
  if (typeof crypto !== "undefined" && typeof crypto.getRandomValues === "function") {
    const bytes = crypto.getRandomValues(new Uint8Array(16));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    const hex = Array.from(bytes, (value) => value.toString(16).padStart(2, "0")).join("");
    return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
  }
  return `listener-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`;
};

export const getListenerDeviceId = () => {
  if (typeof window === "undefined") return "";
  const existing = window.localStorage.getItem(LISTENER_DEVICE_KEY);
  const id = existing && validProfileId(existing) ? existing : createProfileId();
  if (id !== existing) window.localStorage.setItem(LISTENER_DEVICE_KEY, id);
  const secureCookie = window.location.protocol === "https:" ? "; Secure" : "";
  document.cookie = `luma-device-id=${encodeURIComponent(id)}; Path=/; Max-Age=31536000; SameSite=Lax${secureCookie}`;
  return id;
};

export const readSelectedListenerProfileId = () => {
  if (typeof window === "undefined") return null;
  const session = window.sessionStorage.getItem(LISTENER_SESSION_KEY);
  if (session && validProfileId(session)) return session;
  const existing = window.localStorage.getItem(LISTENER_ID_KEY);
  return existing && validProfileId(existing) ? existing : null;
};

export const hasActiveListenerSession = (id: string) => {
  if (typeof window === "undefined") return false;
  return window.sessionStorage.getItem(LISTENER_SESSION_KEY) === id;
};

export const hasLegacyListenerData = () => {
  if (typeof window === "undefined") return false;
  return Boolean(window.localStorage.getItem(LISTENER_KEY) || window.localStorage.getItem("luma-profile"));
};

export const getListenerProfileId = () => {
  if (typeof window === "undefined") return "default";
  const existing = readSelectedListenerProfileId();
  if (existing) return existing;
  const id = createProfileId();
  const legacyIdentity = window.localStorage.getItem(LISTENER_KEY);
  window.localStorage.setItem(LISTENER_ID_KEY, id);
  if (legacyIdentity) {
    window.localStorage.setItem(`${LISTENER_KEY}:${id}`, legacyIdentity);
    window.localStorage.removeItem(LISTENER_KEY);
  }
  const legacyProfile = window.localStorage.getItem("luma-profile");
  if (legacyProfile) window.localStorage.setItem(`luma-profile:${id}`, legacyProfile);
  let legacyName = "Listener";
  let legacyAvatar = "";
  let legacyCreatedAt = Date.now();
  try {
    const parsed = JSON.parse(legacyIdentity || legacyProfile || "{}") as { name?: string; profileName?: string; avatarDataUrl?: string; profileAvatar?: string; createdAt?: number };
    legacyName = parsed.name || parsed.profileName || legacyName;
    legacyAvatar = parsed.avatarDataUrl || parsed.profileAvatar || "";
    legacyCreatedAt = parsed.createdAt || legacyCreatedAt;
  } catch { /* Existing malformed local data stays available for manual recovery. */ }
  saveListenerProfile({ id, name: legacyName, avatarDataUrl: legacyAvatar, createdAt: legacyCreatedAt });
  return id;
};

export const readListenerProfiles = (): ListenerProfile[] => {
  if (typeof window === "undefined") return [];
  try {
    const parsed = JSON.parse(window.localStorage.getItem(LISTENER_PROFILES_KEY) || "[]") as ListenerProfile[];
    return Array.isArray(parsed) ? parsed.filter((profile) => profile && validProfileId(profile.id) && typeof profile.name === "string") : [];
  } catch { return []; }
};

export const replaceListenerProfiles = (profiles: ListenerProfile[]) => {
  if (typeof window === "undefined") return;
  const unique = new Map<string, ListenerProfile>();
  for (const profile of profiles) {
    if (!profile || !validProfileId(profile.id) || typeof profile.name !== "string") continue;
    unique.set(profile.id, { ...profile, name: profile.name.trim().slice(0, 60) || "Listener" });
  }
  window.localStorage.setItem(LISTENER_PROFILES_KEY, JSON.stringify([...unique.values()]));
};

export const removeListenerProfileLocal = (profileId: string) => {
  if (typeof window === "undefined" || !validProfileId(profileId)) return;
  replaceListenerProfiles(readListenerProfiles().filter((profile) => profile.id !== profileId));
  window.localStorage.removeItem(`${LISTENER_KEY}:${profileId}`);
  window.localStorage.removeItem(`luma-profile:${profileId}`);
  if (hasActiveListenerSession(profileId)) window.sessionStorage.removeItem(LISTENER_SESSION_KEY);
  if (window.localStorage.getItem(LISTENER_ID_KEY) === profileId) {
    window.localStorage.removeItem(LISTENER_ID_KEY);
    window.localStorage.removeItem(LISTENER_KEY);
    window.localStorage.removeItem("luma-profile");
  }
};

export const saveListenerProfile = (profile: ListenerProfile) => {
  const existingProfiles = readListenerProfiles();
  const existing = existingProfiles.find((item) => item.id === profile.id);
  const profiles = existingProfiles.filter((item) => item.id !== profile.id);
  const updated = { ...profile, deviceId: profile.deviceId || existing?.deviceId || getListenerDeviceId(), syncPending: profile.syncPending ?? existing?.syncPending };
  window.localStorage.setItem(LISTENER_PROFILES_KEY, JSON.stringify([...profiles, updated]));
};

export const createListenerProfile = (name: string, activate = true): ListenerProfile => {
  const id = createProfileId();
  const profile = { id, name: name.trim().slice(0, 60) || "New listener", avatarDataUrl: "", createdAt: Date.now(), syncPending: true };
  saveListenerProfile(profile);
  writeListenerIdentity(emptyListener(), id);
  if (activate) window.localStorage.setItem(LISTENER_ID_KEY, id);
  return profile;
};

export const markListenerProfileSynced = (id: string) => {
  replaceListenerProfiles(readListenerProfiles().map((profile) => profile.id === id ? { ...profile, deviceId: getListenerDeviceId(), syncPending: false } : profile));
};

/** Fork an old network-shared profile into this installation without importing server data. */
export const forkListenerProfileForDevice = (profile: ListenerProfile) => {
  const nextId = createProfileId();
  const identityKey = `${LISTENER_KEY}:${profile.id}`;
  const savedProfileKey = `luma-profile:${profile.id}`;
  const identity = window.localStorage.getItem(identityKey);
  const savedProfile = window.localStorage.getItem(savedProfileKey);
  if (identity) {
    try {
      const parsed = JSON.parse(identity) as Record<string, unknown>;
      const forkedIdentity = parsed && typeof parsed === "object" && !Array.isArray(parsed)
        ? JSON.stringify({ ...parsed, email: "", googleEmail: "", googleName: "" })
        : identity;
      window.localStorage.setItem(`${LISTENER_KEY}:${nextId}`, forkedIdentity);
    } catch {
      window.localStorage.setItem(`${LISTENER_KEY}:${nextId}`, identity);
    }
  }
  if (savedProfile) {
    try {
      const parsed = JSON.parse(savedProfile) as Record<string, unknown>;
      const forkedSavedProfile = parsed && typeof parsed === "object" && !Array.isArray(parsed)
        ? JSON.stringify({ ...parsed, profileEmail: "", googleEmail: "", googleName: "" })
        : savedProfile;
      window.localStorage.setItem(`luma-profile:${nextId}`, forkedSavedProfile);
    } catch {
      window.localStorage.setItem(`luma-profile:${nextId}`, savedProfile);
    }
  }

  const nextProfile = {
    ...profile,
    id: nextId,
    deviceId: getListenerDeviceId(),
    syncPending: true,
    familySynced: false,
    googleLinked: false,
  };
  replaceListenerProfiles([...readListenerProfiles().filter((item) => item.id !== profile.id), nextProfile]);
  window.localStorage.removeItem(identityKey);
  window.localStorage.removeItem(savedProfileKey);
  window.localStorage.setItem(LISTENER_ID_KEY, nextId);
  window.sessionStorage.setItem(LISTENER_SESSION_KEY, nextId);
  return nextProfile;
};

export const activateListenerProfile = (id: string) => {
  if (!validProfileId(id)) return;
  window.localStorage.setItem(LISTENER_ID_KEY, id);
  window.sessionStorage.setItem(LISTENER_SESSION_KEY, id);
  const url = new URL(window.location.href);
  url.searchParams.delete("listener");
  window.location.assign(url.toString());
};

export const clearActiveListenerSession = () => {
  if (typeof window === "undefined") return;
  const session = window.sessionStorage.getItem(LISTENER_SESSION_KEY);
  if (!session || window.localStorage.getItem(LISTENER_ID_KEY) === session) {
    window.localStorage.removeItem(LISTENER_ID_KEY);
  }
  window.sessionStorage.removeItem(LISTENER_SESSION_KEY);
};

export type ListenerIdentity = {
  name: string;
  email: string;
  avatarDataUrl: string;
  googleEmail: string;
  googleName: string;
  createdAt: number;
};

const emptyListener = (): ListenerIdentity => ({
  name: "",
  email: "",
  avatarDataUrl: "",
  googleEmail: "",
  googleName: "",
  createdAt: 0,
});

export const readListenerIdentity = (profileId = getListenerProfileId()): ListenerIdentity => {
  if (typeof window === "undefined") return emptyListener();
  try {
    const parsed = JSON.parse(window.localStorage.getItem(`${LISTENER_KEY}:${profileId}`) || (profileId === "default" ? window.localStorage.getItem(LISTENER_KEY) : "null") || "null") as Partial<ListenerIdentity> | null;
    if (!parsed || typeof parsed !== "object") return emptyListener();
    return {
      ...emptyListener(),
      name: typeof parsed.name === "string" ? parsed.name.slice(0, 60) : "",
      email: typeof parsed.email === "string" ? parsed.email.slice(0, 120) : "",
      avatarDataUrl: typeof parsed.avatarDataUrl === "string" ? parsed.avatarDataUrl : "",
      googleEmail: typeof parsed.googleEmail === "string" ? parsed.googleEmail : "",
      googleName: typeof parsed.googleName === "string" ? parsed.googleName : "",
      createdAt: Number(parsed.createdAt) || 0,
    };
  } catch {
    return emptyListener();
  }
};

export const writeListenerIdentity = (identity: ListenerIdentity, profileId = getListenerProfileId()) => {
  window.localStorage.setItem(`${LISTENER_KEY}:${profileId}`, JSON.stringify(identity));
};

const MAX_AVATAR_UPLOAD_BYTES = 20 * 1024 * 1024;
const MAX_AVATAR_DATA_URL_LENGTH = 150_000;

export const compressAvatarFile = (file: File) => new Promise<string>((resolve, reject) => {
  if (!file.type.startsWith("image/")) {
    reject(new Error("Choose a photo."));
    return;
  }
  if (file.size > MAX_AVATAR_UPLOAD_BYTES) {
    reject(new Error("Choose an image smaller than 20 MB. Luma will compress it before saving."));
    return;
  }
  const image = new Image();
  const source = URL.createObjectURL(file);
  const releaseSource = () => URL.revokeObjectURL(source);
  image.onload = () => {
    if (!image.width || !image.height || image.width * image.height > 40_000_000) {
      releaseSource();
      reject(new Error("This image is too large to process. Choose a photo with fewer than 40 megapixels."));
      return;
    }
    const exportAt = (size: number, qualityIndex = 0) => {
      const canvas = document.createElement("canvas");
      canvas.width = size;
      canvas.height = size;
      const context = canvas.getContext("2d");
      if (!context) {
        releaseSource();
        reject(new Error("Could not read that photo."));
        return;
      }
      const scale = Math.max(size / image.width, size / image.height);
      const width = image.width * scale;
      const height = image.height * scale;
      context.drawImage(image, (size - width) / 2, (size - height) / 2, width, height);
      const qualities = [0.82, 0.72, 0.62, 0.52];
      canvas.toBlob((blob) => {
        if (!blob) {
          releaseSource();
          reject(new Error("Could not compress that photo."));
          return;
        }
        if (blob.size > MAX_AVATAR_DATA_URL_LENGTH * 0.7 && qualityIndex < qualities.length - 1) {
          exportAt(size, qualityIndex + 1);
          return;
        }
        if (blob.size > MAX_AVATAR_DATA_URL_LENGTH * 0.7 && size > 128) {
          exportAt(Math.max(128, Math.round(size * 0.75)));
          return;
        }
        const reader = new FileReader();
        reader.onload = () => {
          releaseSource();
          const result = typeof reader.result === "string" ? reader.result : "";
          if (!result || result.length > MAX_AVATAR_DATA_URL_LENGTH) {
            reject(new Error("This photo could not be compressed enough to save."));
            return;
          }
          resolve(result);
        };
        reader.onerror = () => {
          releaseSource();
          reject(new Error("Could not finish compressing that photo."));
        };
        reader.readAsDataURL(blob);
      }, "image/jpeg", qualities[qualityIndex]);
    };
    exportAt(320);
  };
  image.onerror = () => {
    releaseSource();
    reject(new Error("Could not read that photo."));
  };
  image.src = source;
});
