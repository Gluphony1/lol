import type { NextRequest } from "next/server";

export function browserWriteAllowed(request: NextRequest): boolean {
  const fetchSite = request.headers.get("sec-fetch-site");
  if (fetchSite) return fetchSite === "same-origin";

  // Native clients have no browser Origin or Fetch Metadata headers.
  const origin = request.headers.get("origin");
  if (!origin) return true;
  if (origin === request.nextUrl.origin) return true;

  try {
    const publicOrigin = process.env.LUMA_PUBLIC_ORIGIN?.trim();
    return Boolean(publicOrigin && origin === new URL(publicOrigin).origin);
  } catch {
    return false;
  }
}

const READ_ONLY = ["GET"] as const;
const READ_WRITE = ["GET", "POST"] as const;
const PROFILE_METHODS = ["GET", "POST", "DELETE"] as const;
const READ_DELETE = ["GET", "DELETE"] as const;
const ROOM_CODE = /^[A-Za-z0-9_-]{16,64}$/;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

const LUMA_ENDPOINT_METHODS: Record<string, readonly string[]> = {
  album: READ_ONLY,
  "app-version": READ_ONLY,
  artist: READ_ONLY,
  artwork: READ_ONLY,
  catalog: READ_ONLY,
  download: READ_ONLY,
  entitlement: READ_ONLY,
  "google-session": READ_ONLY,
  health: READ_ONLY,
  lyrics: READ_ONLY,
  "mood-playlists": READ_ONLY,
  moods: READ_ONLY,
  prepare: READ_ONLY,
  presence: READ_WRITE,
  profile: READ_WRITE,
  profiles: PROFILE_METHODS,
  "public-profiles": READ_ONLY,
  "public-playlists": READ_WRITE,
  recommend: READ_WRITE,
  refresh: READ_ONLY,
  reports: READ_WRITE,
  search: READ_ONLY,
  suggest: READ_ONLY,
  stream: READ_ONLY,
};

/** Return the methods actually implemented for a Luma API path, or null for an unknown path. */
export function lumaApiAllowedMethods(path: string[]): readonly string[] | null {
  if (path.length === 1) return LUMA_ENDPOINT_METHODS[path[0]] || null;
  if (path.length === 2 && path[0] === "playlists" && path[1] === "import") return ["POST"];
  if (path.length === 2 && path[0] === "reports" && UUID.test(path[1])) return READ_ONLY;
  if (path.length === 2 && path[0] === "reports" && path[1] === "admin") return ["POST"];
  if (path.length === 3 && path[0] === "reports" && path[1] === "updates" && path[2] === "read") return ["POST"];
  if (path.length === 2 && path[0] === "reports" && path[1] === "updates") return READ_ONLY;
  if (path.length === 2 && path[0] === "system" && path[1] === "status") return READ_ONLY;
  if (path.length === 2 && path[0] === "system" && path[1] === "app-version") return READ_WRITE;
  if (path.length === 2 && path[0] === "system" && path[1] === "maintenance") return ["POST"];
  if (path.length === 2 && path[0] === "admin" && path[1] === "entitlements") return READ_WRITE;

  if (path[0] !== "listen-together" || path[1] !== "sessions") return null;
  if (path.length === 2) return ["POST"];
  if (!ROOM_CODE.test(path[2])) return null;
  if (path.length === 3) return READ_DELETE;
  if (path.length === 4 && ["state", "participants", "requests"].includes(path[3])) return ["POST"];
  if (path.length === 5 && path[3] === "requests" && UUID.test(path[4])) return ["POST"];
  return null;
}

export function lumaApiOptionsMethods(path: string[]): readonly string[] | null {
  const methods = lumaApiAllowedMethods(path);
  return methods ? [...methods, "OPTIONS"] : null;
}

export function isJsonRequest(request: Request): boolean {
  return request.headers.get("content-type")?.split(";")[0].trim().toLowerCase() === "application/json";
}

export function validatedSessionCookie(request: NextRequest): string {
  const token = request.cookies.get("luma-session")?.value || "";
  return /^[A-Za-z0-9_-]{40,64}$/.test(token) ? `luma-session=${token}` : "";
}

export class RequestBodyTooLarge extends Error {}
export class RequestBodyTimeout extends Error {}

export async function readBoundedBody(request: Request, maxBytes: number, timeoutMs = 15_000): Promise<ArrayBuffer> {
  const length = request.headers.get("content-length");
  if (length && Number(length) > maxBytes) throw new RequestBodyTooLarge();
  if (!request.body) return new ArrayBuffer(0);

  const reader = request.body.getReader();
  const chunks: Uint8Array[] = [];
  let timedOut = false;
  const timer = setTimeout(() => {
    timedOut = true;
    void reader.cancel().catch(() => {});
  }, timeoutMs);
  let total = 0;
  try {
    for (;;) {
      const result = await reader.read();
      if (timedOut) throw new RequestBodyTimeout();
      if (result.done) break;
      total += result.value.byteLength;
      if (total > maxBytes) {
        void reader.cancel().catch(() => {});
        throw new RequestBodyTooLarge();
      }
      chunks.push(result.value);
    }
  } finally {
    clearTimeout(timer);
    reader.releaseLock();
  }
  const buffer = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    buffer.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return buffer.buffer;
}
