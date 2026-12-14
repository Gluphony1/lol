import type { NextRequest } from "next/server";
import { lumaBackendOrigin, lumaBackendProxySecret, requestClientIp, requestDeviceId } from "@/app/api/_lib/request-identity";
import { browserWriteAllowed, isJsonRequest, lumaApiAllowedMethods, lumaApiOptionsMethods, readBoundedBody, RequestBodyTimeout, RequestBodyTooLarge, validatedSessionCookie } from "@/app/api/_lib/request-guards";

export const dynamic = "force-dynamic";

const REQUEST_HEADERS = ["accept", "content-type", "range", "x-luma-room-host", "x-luma-platform", "x-luma-app-version-code"];
const HOP_BY_HOP_HEADERS = ["connection", "keep-alive", "transfer-encoding", "upgrade"];

type RouteContext = { params: Promise<{ path: string[] }> };

const LISTENING_ROOM_CODE_PATTERN = /^[A-Za-z0-9_-]{16,64}$/;
const LISTENING_ROOM_REQUEST_ID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function json(status: number, error: string) {
  return Response.json({ error }, { status, headers: { "Cache-Control": "no-store" } });
}

function methodNotAllowed(allowedMethods: readonly string[]) {
  return Response.json(
    { error: "Method not allowed." },
    { status: 405, headers: { "Cache-Control": "no-store", Allow: allowedMethods.join(", ") } },
  );
}

async function forward(request: NextRequest, context: RouteContext) {
  const { path } = await context.params;
  const allowedMethods = lumaApiAllowedMethods(path);
  if (!allowedMethods) return json(404, "Luma endpoint not found.");
  if (!allowedMethods.includes(request.method)) return methodNotAllowed(allowedMethods);

  const isPlaylistImport = path.length === 2 && path[0] === "playlists" && path[1] === "import" && request.method === "POST";
  const isFounderAdmin = path.length === 2 && path[0] === "admin" && path[1] === "entitlements";
  const isRoomCreate = path.length === 2 && path[0] === "listen-together" && path[1] === "sessions" && request.method === "POST";
  const isRoomState = path.length === 4 && path[0] === "listen-together" && path[1] === "sessions" && LISTENING_ROOM_CODE_PATTERN.test(path[2]) && path[3] === "state" && request.method === "POST";
  const isRoomParticipants = path.length === 4 && path[0] === "listen-together" && path[1] === "sessions" && LISTENING_ROOM_CODE_PATTERN.test(path[2]) && path[3] === "participants" && request.method === "POST";
  const isRoomTrackRequest = path.length === 4 && path[0] === "listen-together" && path[1] === "sessions" && LISTENING_ROOM_CODE_PATTERN.test(path[2]) && path[3] === "requests" && request.method === "POST";
  const isRoomTrackRequestAction = path.length === 5 && path[0] === "listen-together" && path[1] === "sessions" && LISTENING_ROOM_CODE_PATTERN.test(path[2]) && path[3] === "requests" && LISTENING_ROOM_REQUEST_ID_PATTERN.test(path[4]) && request.method === "POST";
  if ((request.method === "POST" || request.method === "DELETE") && !browserWriteAllowed(request)) {
    return json(403, "Origin not allowed.");
  }
  if (request.method === "POST" && !isJsonRequest(request)) {
    return json(415, "A JSON request is required.");
  }

  const target = new URL(`/${path.join("/")}`, `${lumaBackendOrigin()}/`);
  target.search = request.nextUrl.search;

  const headers = new Headers();
  for (const name of REQUEST_HEADERS) {
    const value = request.headers.get(name);
    if (value) headers.set(name, value);
  }
  headers.set("x-luma-client-ip", requestClientIp(request));
  const proxySecret = lumaBackendProxySecret();
  if (proxySecret) headers.set("x-luma-proxy-secret", proxySecret);
  const sessionCookie = validatedSessionCookie(request);
  if (sessionCookie) headers.set("cookie", sessionCookie);
  const deviceId = requestDeviceId(request);
  if (deviceId) headers.set("x-luma-device-id", deviceId);

  try {
    let body: BodyInit | undefined;
    if (request.method === "POST") {
      const bodyLimit = isFounderAdmin ? 4096
        : isPlaylistImport || isRoomCreate || isRoomState || isRoomParticipants || isRoomTrackRequest || isRoomTrackRequestAction ? 16 * 1024
        : path[0] === "reports" ? 512 * 1024
        : 1024 * 1024;
      const requestBody = await readBoundedBody(request, bodyLimit);
      if (path[0] === "profiles") {
        let payload: unknown;
        try {
          payload = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(requestBody));
        } catch {
          return json(400, "A listener profile is required.");
        }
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
        body = requestBody;
      }
    }
    const upstream = await fetch(target, {
      method: request.method,
      headers,
      body,
      redirect: "manual",
    });
    if (upstream.status >= 300 && upstream.status < 400 && upstream.status !== 304) {
      await upstream.body?.cancel();
      return json(502, "The music service returned an unexpected redirect.");
    }
    const responseHeaders = new Headers(upstream.headers);
    for (const name of HOP_BY_HOP_HEADERS) responseHeaders.delete(name);
    // This response is already served on the requesting site's origin.
    responseHeaders.delete("access-control-allow-origin");
    responseHeaders.delete("access-control-allow-methods");
    responseHeaders.delete("access-control-allow-headers");
    responseHeaders.delete("access-control-expose-headers");
    responseHeaders.delete("vary");

    return new Response(upstream.body, { status: upstream.status, headers: responseHeaders });
  } catch (error) {
    if (error instanceof RequestBodyTimeout) return json(408, "The request body did not arrive in time. Try again.");
    if (error instanceof RequestBodyTooLarge) {
      return json(413, path[0] === "reports" ? "The report is too large. Compress the screenshot and try again." : "The request is too large.");
    }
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

export async function OPTIONS(_request: NextRequest, context: RouteContext) {
  const { path } = await context.params;
  const allowedMethods = lumaApiOptionsMethods(path);
  if (!allowedMethods) return json(404, "Luma endpoint not found.");
  return new Response(null, {
    status: 204,
    headers: { Allow: allowedMethods.join(", "), "Cache-Control": "no-store" },
  });
}
