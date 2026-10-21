import type { NextRequest } from "next/server";

import { lumaBackendOrigin, requestClientIp, requestDeviceId } from "@/app/api/_lib/request-identity";

export const dynamic = "force-dynamic";

export async function POST(request: NextRequest) {
  const payload: unknown = await request.json().catch(() => null);
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
    return Response.json({ error: "A Google authorization token is required." }, { status: 400 });
  }
  const accessToken = (payload as Record<string, unknown>).accessToken;
  if (typeof accessToken !== "string" || accessToken.length > 4096 || /\s/.test(accessToken)) {
    return Response.json({ error: "Google authorization token is invalid." }, { status: 400 });
  }

  const headers = new Headers({ "content-type": "application/json", "x-luma-client-ip": requestClientIp(request) });
  const forwardedProto = request.headers.get("x-forwarded-proto")?.split(",", 1)[0]?.trim();
  if (request.nextUrl.protocol === "https:" || forwardedProto === "https") headers.set("x-luma-secure", "1");
  const deviceId = requestDeviceId(request);
  if (deviceId) headers.set("x-luma-device-id", deviceId);

  try {
    const response = await fetch(`${lumaBackendOrigin()}/auth/google`, {
      method: "POST",
      headers,
      body: JSON.stringify({ accessToken }),
      cache: "no-store",
      signal: AbortSignal.timeout(8000),
    });
    const body = await response.text();
    const responseHeaders = new Headers({ "content-type": response.headers.get("content-type") || "application/json", "cache-control": "no-store" });
    const cookie = response.headers.get("set-cookie");
    if (cookie) responseHeaders.set("set-cookie", cookie);
    return new Response(body, {
      status: response.status,
      headers: responseHeaders,
    });
  } catch {
    return Response.json({ error: "The account service is unavailable. Try again shortly." }, { status: 503 });
  }
}
