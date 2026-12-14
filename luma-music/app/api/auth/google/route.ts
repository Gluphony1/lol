import type { NextRequest } from "next/server";

import { lumaBackendOrigin, lumaBackendProxySecret, requestClientIp, requestDeviceId } from "@/app/api/_lib/request-identity";
import { browserWriteAllowed, isJsonRequest, readBoundedBody, RequestBodyTimeout, RequestBodyTooLarge, validatedSessionCookie } from "@/app/api/_lib/request-guards";

export const dynamic = "force-dynamic";

export async function POST(request: NextRequest) {
  if (!browserWriteAllowed(request)) return Response.json({ error: "Origin not allowed." }, { status: 403 });
  if (!isJsonRequest(request)) return Response.json({ error: "A JSON request is required." }, { status: 415 });
  let payload: unknown;
  try {
    const body = await readBoundedBody(request, 8192);
    payload = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(body));
  } catch (error) {
    if (error instanceof RequestBodyTimeout) return Response.json({ error: "The request body did not arrive in time. Try again." }, { status: 408 });
    const oversized = error instanceof RequestBodyTooLarge;
    return Response.json({ error: oversized ? "The request is too large." : "A Google authorization token is required." }, { status: oversized ? 413 : 400 });
  }
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
    return Response.json({ error: "A Google authorization token is required." }, { status: 400 });
  }
  const { accessToken, purpose = "session", expectedEmail } = payload as Record<string, unknown>;
  if (typeof accessToken !== "string" || !accessToken || accessToken.length > 4096 || /\s/.test(accessToken)) {
    return Response.json({ error: "Google authorization token is invalid." }, { status: 400 });
  }
  if (purpose !== "session" && purpose !== "import-likes") {
    return Response.json({ error: "Invalid Google authorization purpose." }, { status: 400 });
  }
  if (expectedEmail !== undefined && (typeof expectedEmail !== "string" || expectedEmail.length > 120)) {
    return Response.json({ error: "Invalid linked Google account." }, { status: 400 });
  }

  const headers = new Headers({ "content-type": "application/json", "x-luma-client-ip": requestClientIp(request) });
  const proxySecret = lumaBackendProxySecret();
  if (proxySecret) headers.set("x-luma-proxy-secret", proxySecret);
  const sessionCookie = validatedSessionCookie(request);
  if (purpose === "session" && sessionCookie) headers.set("cookie", sessionCookie);
  const forwardedProto = request.headers.get("x-forwarded-proto")?.split(",", 1)[0]?.trim();
  if (request.nextUrl.protocol === "https:" || forwardedProto === "https") headers.set("x-luma-secure", "1");
  const deviceId = requestDeviceId(request);
  if (deviceId) headers.set("x-luma-device-id", deviceId);

  try {
    const response = await fetch(`${lumaBackendOrigin()}/auth/google`, {
      method: "POST",
      headers,
      body: JSON.stringify({ accessToken, purpose, expectedEmail }),
      cache: "no-store",
      redirect: "manual",
      signal: AbortSignal.timeout(8000),
    });
    if (response.status >= 300 && response.status < 400) {
      await response.body?.cancel();
      return Response.json({ error: "The account service returned an unexpected redirect." }, { status: 502 });
    }
    const body = await response.text();
    const responseHeaders = new Headers({ "content-type": response.headers.get("content-type") || "application/json", "cache-control": "no-store" });
    const cookie = response.headers.get("set-cookie");
    if (purpose === "session" && response.ok && cookie) responseHeaders.set("set-cookie", cookie);
    return new Response(body, {
      status: response.status,
      headers: responseHeaders,
    });
  } catch {
    return Response.json({ error: "The account service is unavailable. Try again shortly." }, { status: 503 });
  }
}

export async function DELETE(request: NextRequest) {
  if (!browserWriteAllowed(request)) return Response.json({ error: "Origin not allowed." }, { status: 403 });
  const forwardedProto = request.headers.get("x-forwarded-proto")?.split(",", 1)[0]?.trim();
  const isSecure = request.nextUrl.protocol === "https:" || forwardedProto === "https";
  const expiredCookie = `luma-session=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0${isSecure ? "; Secure" : ""}`;
  const headers = new Headers({
    "x-luma-client-ip": requestClientIp(request),
  });
  const proxySecret = lumaBackendProxySecret();
  if (proxySecret) headers.set("x-luma-proxy-secret", proxySecret);
  if (isSecure) headers.set("x-luma-secure", "1");
  const cookieHeader = validatedSessionCookie(request);
  if (cookieHeader) headers.set("cookie", cookieHeader);
  const deviceId = requestDeviceId(request);
  if (deviceId) headers.set("x-luma-device-id", deviceId);

  try {
    const response = await fetch(`${lumaBackendOrigin()}/auth/google`, {
      method: "DELETE",
      headers,
      cache: "no-store",
      redirect: "manual",
      signal: AbortSignal.timeout(5000),
    });
    if (!response.ok) throw new Error("Session revocation failed.");
    const setCookie = response.headers.get("set-cookie") || expiredCookie;
    return Response.json(
      { ok: true, authenticated: false },
      {
        status: 200,
        headers: {
          "cache-control": "no-store",
          "set-cookie": setCookie,
        },
      },
    );
  } catch {
    return Response.json(
      { ok: false, error: "The server could not confirm sign-out. Try again shortly." },
      {
        status: 503,
        headers: {
          "cache-control": "no-store",
        },
      },
    );
  }
}
