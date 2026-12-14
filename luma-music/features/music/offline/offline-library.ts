import { streamUrl } from "@/features/music/data/luma-api";
import type { Track } from "@/features/music/domain/models";

const AUDIO_CACHE = "luma-audio-offline-v2";
const AUDIO_DATABASE = "luma-audio-offline-v2";
const AUDIO_STORE = "recordings";
const INDEX_KEY = "luma-offline-index-v1";
const MAX_OFFLINE_TRACK_BYTES = 100 * 1024 * 1024;

export type OfflineEntry = {
  track: Track;
  downloadedAt: number;
  bytes: number | null;
};

const inBrowser = () => typeof window !== "undefined" && "localStorage" in window;
const audioKey = (videoId: string) => `luma-audio:${videoId}`;

const openAudioDatabase = () => new Promise<IDBDatabase>((resolve, reject) => {
  const request = window.indexedDB.open(AUDIO_DATABASE, 1);
  request.onerror = () => reject(request.error);
  request.onupgradeneeded = () => request.result.createObjectStore(AUDIO_STORE);
  request.onsuccess = () => resolve(request.result);
});

const putDatabaseBlob = async (key: string, blob: Blob) => {
  const database = await openAudioDatabase();
  await new Promise<void>((resolve, reject) => {
    const transaction = database.transaction(AUDIO_STORE, "readwrite");
    transaction.oncomplete = () => resolve();
    transaction.onerror = () => reject(transaction.error);
    transaction.objectStore(AUDIO_STORE).put(blob, key);
  });
  database.close();
};

const getDatabaseBlob = async (key: string) => {
  const database = await openAudioDatabase();
  const blob = await new Promise<Blob | null>((resolve, reject) => {
    const request = database.transaction(AUDIO_STORE, "readonly").objectStore(AUDIO_STORE).get(key);
    request.onsuccess = () => resolve(request.result instanceof Blob ? request.result : null);
    request.onerror = () => reject(request.error);
  });
  database.close();
  return blob;
};

const deleteDatabaseBlob = async (key: string) => {
  const database = await openAudioDatabase();
  await new Promise<void>((resolve, reject) => {
    const transaction = database.transaction(AUDIO_STORE, "readwrite");
    transaction.oncomplete = () => resolve();
    transaction.onerror = () => reject(transaction.error);
    transaction.objectStore(AUDIO_STORE).delete(key);
  });
  database.close();
};

const cacheAudio = async (key: string, blob: Blob) => {
  try {
    const cache = await caches.open(AUDIO_CACHE);
    await cache.put(key, new Response(blob, { headers: { "Content-Type": blob.type || "audio/mpeg" } }));
  } catch {
    // IndexedDB is the source of truth; Cache Storage is an optional speedup.
  }
};

const cachedBlob = async (videoId: string) => {
  const key = audioKey(videoId);
  try {
    const blob = await getDatabaseBlob(key);
    if (blob) return blob;
  } catch {
    // Fall through to Cache Storage for recordings saved before this index.
  }
  try {
    const cached = await (await caches.open(AUDIO_CACHE)).match(key);
    if (cached) return await cached.blob();
  } catch {
    // Browsers can deny Cache Storage on plain HTTP IPs.
  }
  return null;
};

export const offlineIsAvailable = () => inBrowser() && "indexedDB" in window;

export const readOfflineIndex = (): OfflineEntry[] => {
  if (!inBrowser()) return [];
  try {
    const parsed = JSON.parse(window.localStorage.getItem(INDEX_KEY) || "[]") as OfflineEntry[];
    return Array.isArray(parsed) ? parsed.filter((entry) => entry?.track?.videoId) : [];
  } catch {
    return [];
  }
};

const writeOfflineIndex = (entries: OfflineEntry[]) => {
  window.localStorage.setItem(INDEX_KEY, JSON.stringify(entries));
};

export const hasOfflineTrack = (videoId: string) => readOfflineIndex().some((entry) => entry.track.videoId === videoId);

export const downloadTrack = async (track: Track, onBytes?: (loaded: number, total: number) => void): Promise<OfflineEntry> => {
  if (!offlineIsAvailable()) throw new Error("Offline downloads need browser storage.");
  if (track.localUrl) throw new Error("Files already on this device do not need a download.");
  try { await navigator.storage?.persist?.(); } catch { /* The browser may decline persistent storage. */ }
  // Use the exact endpoint used by the player. It is range-aware and already
  // proven by normal playback, while a browser's download endpoint may turn a
  // response into a managed file download before IndexedDB can save it.
  const response = await fetch(streamUrl(track.videoId, track), {
    mode: "cors",
    cache: "no-store",
    headers: { Accept: "audio/*,video/*;q=0.9,*/*;q=0.1" },
  });
  if (!response.ok) {
    const payload = await response.json().catch(() => null) as { error?: string } | null;
    throw new Error(payload?.error || "Luma could not download this recording.");
  }
  const contentType = response.headers.get("Content-Type") || "";
  if (contentType && !contentType.startsWith("audio/") && !contentType.startsWith("video/") && !contentType.startsWith("application/octet-stream")) {
    throw new Error("The music service returned an invalid audio file.");
  }
  const contentLength = Number(response.headers.get("Content-Length") || 0);
  if (Number.isFinite(contentLength) && contentLength > MAX_OFFLINE_TRACK_BYTES) {
    throw new Error("This recording is too large to save on this device.");
  }
  if (contentLength > 0 && navigator.storage?.estimate) {
    try {
      const storage = await navigator.storage.estimate();
      if (storage.quota && storage.usage !== undefined && contentLength > storage.quota - storage.usage) {
        throw new Error("There is not enough browser storage for this recording. Remove a few saved tracks and try again.");
      }
    } catch (error) {
      if (error instanceof Error && error.message.startsWith("There is not enough browser storage")) throw error;
      // Storage estimates are advisory; IndexedDB still reports the final quota result.
    }
  }
  if (!response.body) throw new Error("This browser cannot stream downloads. Try a different browser.");
  const reader = response.body.getReader();
  const chunks: ArrayBuffer[] = [];
  let received = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      if (!value) continue;
      received += value.byteLength;
      if (received > MAX_OFFLINE_TRACK_BYTES) {
        await reader.cancel();
        throw new Error("This recording is larger than 100 MB, so Luma stopped before using too much device storage.");
      }
      const chunk = new Uint8Array(value.byteLength);
      chunk.set(value);
      chunks.push(chunk.buffer);
      onBytes?.(received, Number.isFinite(contentLength) ? contentLength : 0);
    }
  } catch (error) {
    await reader.cancel().catch(() => undefined);
    throw error;
  }
  const blob = new Blob(chunks, { type: contentType || "audio/mpeg" });
  if (!blob.size) throw new Error("The download arrived empty. Try another version.");
  const key = audioKey(track.videoId);
  try {
    await putDatabaseBlob(key, blob);
  } catch (error) {
    if (error instanceof DOMException && ["QuotaExceededError", "NS_ERROR_DOM_QUOTA_REACHED"].includes(error.name)) {
      throw new Error("This device is out of storage. Remove a few saved tracks and try again.");
    }
    throw error;
  }
  await cacheAudio(key, blob);
  const entry: OfflineEntry = {
    track: { ...track, localUrl: undefined },
    downloadedAt: Date.now(),
    bytes: blob.size,
  };
  writeOfflineIndex([entry, ...readOfflineIndex().filter((item) => item.track.videoId !== track.videoId)]);
  return entry;
};

export const downloadTracks = async (
  tracks: Track[],
  onProgress?: (completed: number, total: number, track: Track, bytesLoaded: number, bytesTotal: number) => void,
) => {
  const unique = tracks.filter((track, index, all) => !track.localUrl && all.findIndex((item) => item.videoId === track.videoId) === index);
  const entries: OfflineEntry[] = [];
  for (const [index, track] of unique.entries()) {
    if (!hasOfflineTrack(track.videoId)) entries.push(await downloadTrack(track, (bytesLoaded, bytesTotal) => onProgress?.(index, unique.length, track, bytesLoaded, bytesTotal)));
    onProgress?.(index + 1, unique.length, track, 0, 0);
  }
  return entries;
};

export const offlinePlaybackUrl = async (track: Track) => {
  if (!offlineIsAvailable() || track.localUrl) return track.localUrl || null;
  const blob = await cachedBlob(track.videoId);
  return blob ? URL.createObjectURL(blob) : null;
};

export const removeOfflineTrack = async (videoId: string) => {
  if (!inBrowser()) return;
  const key = audioKey(videoId);
  try {
    await deleteDatabaseBlob(key);
  } catch {
    // Already gone from IndexedDB.
  }
  try {
    await (await caches.open(AUDIO_CACHE)).delete(key);
  } catch {
    // Cache Storage may be unavailable on this origin.
  }
  writeOfflineIndex(readOfflineIndex().filter((item) => item.track.videoId !== videoId));
};

export const offlineStorageLabel = (bytes: number | null) => {
  if (!bytes) return "Saved";
  const megabytes = bytes / (1024 * 1024);
  return `${megabytes < 10 ? megabytes.toFixed(1) : Math.round(megabytes)} MB`;
};
