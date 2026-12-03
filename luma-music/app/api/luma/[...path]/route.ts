import type { NextRequest } from "next/server";
import { lumaBackendOrigin, requestClientIp, requestDeviceId } from "@/app/api/_lib/request-identity";

export const dynamic = "force-dynamic";

const ALLOWED_ENDPOINTS = new Set([
  "admin",
  "album",
  "artist",
  "artwork",
  "catalog",
  "download",
  "entitlement",
  "google-session",
  "health",
  "listen-together",
  "lyrics",
  "mood-playlists",
  "moods",
  "prepare",
  "profile",
  "profiles",
  "public-playlists",
  "public-profiles",
  "recommend",
  "refresh",
  "reports",
  "search",
  "suggest",
  "stream",
  "system",
]);

const REQUEST_HEADERS = ["accept", "content-type", "range", "x-luma-room-host"];
const HOP_BY_HOP_HEADERS = ["connection", "keep-alive", "transfer-encoding", "upgrade"];

type RouteContext = { params: Promise<{ path: string[] }> };

const REPORT_ID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const LISTENING_ROOM_CODE_PATTERN = /^[A-Za-z0-9_-]{16,64}$/;
const LISTENING_ROOM_REQUEST_ID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function json(status: number, error: string) {
  return Response.json({ error }, { status, headers: { "Cache-Control": "no-store" } });
}

async function forward(request: NextRequest, context: RouteContext) {
  const { path } = await context.params;
  const isBaseEndpoint = path.length === 1 && ALLOWED_ENDPOINTS.has(path[0]);
  const isPlaylistImport = path.length === 2 && path[0] === "playlists" && path[1] === "import" && request.method === "POST";
  const isReportDetail = path.length === 2 && path[0] === "reports" && REPORT_ID_PATTERN.test(path[1]);
  const isReportAdminAction = path.length === 2 && path[0] === "reports" && path[1] === "admin" && request.method === "POST";
  const isReportUpdates = path.length === 2 && path[0] === "reports" && path[1] === "updates" && request.method === "GET";
  const isReportUpdatesRead = path.length === 3 && path[0] === "reports" && path[1] === "updates" && path[2] === "read" && request.method === "POST";
  const isRoomCreate = path.length === 2 && path[0] === "listen-together" && path[1] === "sessions" && request.method === "POST";
  const isRoomReadOrClose = path.length === 3 && path[0] === "listen-together" && path[1] === "sessions" && LISTENING_ROOM_CODE_PATTERN.test(path[2]) && ["GET", "DELETE"].includes(request.method);
  const isRoomState = path.length === 4 && path[0] === "listen-together" && path[1] === "sessions" && LISTENING_ROOM_CODE_PATTERN.test(path[2]) && path[3] === "state" && request.method === "POST";
  const isRoomParticipants = path.length === 4 && path[0] === "listen-together" && path[1] === "sessions" && LISTENING_ROOM_CODE_PATTERN.test(path[2]) && path[3] === "participants" && request.method === "POST";
  const isRoomTrackRequest = path.length === 4 && path[0] === "listen-together" && path[1] === "sessions" && LISTENING_ROOM_CODE_PATTERN.test(path[2]) && path[3] === "requests" && request.method === "POST";
  const isRoomTrackRequestAction = path.length === 5 && path[0] === "listen-together" && path[1] === "sessions" && LISTENING_ROOM_CODE_PATTERN.test(path[2]) && path[3] === "requests" && LISTENING_ROOM_REQUEST_ID_PATTERN.test(path[4]) && request.method === "POST";
  const isSystemAction = path.length === 2 && path[0] === "system" &&
    ((path[1] === "status" && ["GET", "HEAD"].includes(request.method)) ||
      (path[1] === "maintenance" && request.method === "POST"));
  if (!isBaseEndpoint && !isPlaylistImport && !isReportDetail && !isReportAdminAction && !isReportUpdates && !isReportUpdatesRead && !isRoomCreate && !isRoomReadOrClose && !isRoomState && !isRoomParticipants && !isRoomTrackRequest && !isRoomTrackRequestAction && !isSystemAction) {
    return json(404, "Luma endpoint not found.");
  }
  if (path[0] === "reports" && !["GET", "HEAD", "POST"].includes(request.method)) {
    return json(405, "Method not allowed.");
  }

  const target = new URL(`/${path.join("/")}`, `${lumaBackendOrigin()}/`);
  target.search = request.nextUrl.search;

  const headers = new Headers();
  for (const name of REQUEST_HEADERS) {
    const value = request.headers.get(name);
    if (value) headers.set(name, value);
  }
  headers.set("x-luma-client-ip", requestClientIp(request));
  const sessionToken = request.cookies.get("luma-session")?.value || "";
  if (/^[A-Za-z0-9_-]{40,64}$/.test(sessionToken)) headers.set("cookie", `luma-session=${sessionToken}`);
  const deviceId = requestDeviceId(request);
  if (deviceId) headers.set("x-luma-device-id", deviceId);

  try {
    let body: BodyInit | undefined;
    if (request.method === "POST") {
      if (path[0] === "profiles") {
        const payload: unknown = await request.json().catch(() => null);
        if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
          return json(400, "A listener profile is required.");
        }
        const profilePayload = { ...(payload as Record<string, unknown>) };
        const googleAccessToken = profilePayload.googleAccessToken;
        delete profilePayload.googleIdentity;
        delete profilePayload.registrationIp;
        if (googleAccessToken !== undefined && (typeof googleAccessToken !== "string" || googleAccessToken.length > 4096)) {
          return json(400, "Google authorization token is invalid.");
        }
        // The private Python service verifies this short-lived token and never stores it.
        body = JSON.stringify(profilePayload);
        if (!headers.has("content-type")) headers.set("content-type", "application/json");
      } else {
        const requestBody = await request.arrayBuffer();
        if (path[0] === "reports" && requestBody.byteLength > 512 * 1024) {
          return json(413, "The report is too large. Compress the screenshot and try again.");
        }
        if (isPlaylistImport && requestBody.byteLength > 16 * 1024) {
          return json(413, "The playlist link is too long.");
        }
        body = requestBody;
      }
    }
    const upstream = await fetch(target, {
      method: request.method,
      headers,
      body,
      redirect: "follow",
    });
    const responseHeaders = new Headers(upstream.headers);
    for (const name of HOP_BY_HOP_HEADERS) responseHeaders.delete(name);
    // This response is already served on the requesting site's origin.
    responseHeaders.delete("access-control-allow-origin");
    responseHeaders.delete("access-control-allow-methods");
    responseHeaders.delete("access-control-allow-headers");
    responseHeaders.delete("access-control-expose-headers");
    responseHeaders.delete("vary");

    return new Response(upstream.body, { status: upstream.status, headers: responseHeaders });
  } catch {
    return json(503, "The local music service is unavailable. Start the Luma backend and try again.");
  }
}

export async function GET(request: NextRequest, context: RouteContext) {
  return forward(request, context);
}

export async function HEAD(request: NextRequest, context: RouteContext) {
  return forward(request, context);
}

export async function POST(request: NextRequest, context: RouteContext) {
  return forward(request, context);
}

export async function DELETE(request: NextRequest, context: RouteContext) {
  return forward(request, context);
}

export async function OPTIONS() {
  return new Response(null, { status: 204, headers: { Allow: "GET, HEAD, POST, DELETE, OPTIONS" } });
}
