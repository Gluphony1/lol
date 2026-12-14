import type { NextRequest } from "next/server";

const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

export function requestClientIp(request: NextRequest) {
  const candidates = [
    // Cloudflare overwrites this value at its edge. Prefer it over the
    // forwarding headers that a client can include in its own request.
    request.headers.get("cf-connecting-ip")?.trim(),
    request.headers.get("x-forwarded-for")?.split(",", 1)[0]?.trim(),
    request.headers.get("x-real-ip")?.trim(),
  ];
  return candidates.find((candidate) => candidate && candidate.toLowerCase() !== "unknown") || "unknown";
}

export function requestDeviceId(request: NextRequest) {
  const value = (request.headers.get("x-luma-device-id") || request.cookies.get("luma-device-id")?.value || "").trim();
  return UUID_PATTERN.test(value) ? value : "";
}

export function lumaBackendOrigin() {
  return (
    process.env.LUMA_INTERNAL_AUDIO_ORIGIN ||
    process.env.LUMA_BACKEND_ORIGIN ||
    "http://127.0.0.1:8765"
  ).replace(/\/+$/, "");
}

/** Secret shared only by the web server and backend, never sent from the browser. */
export function lumaBackendProxySecret() {
  const value = process.env.LUMA_BACKEND_PROXY_SECRET?.trim() || "";
  return /^[A-Za-z0-9_-]{32,256}$/.test(value) ? value : "";
}
