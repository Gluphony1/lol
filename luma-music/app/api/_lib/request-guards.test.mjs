import assert from "node:assert/strict";
import { test } from "node:test";
import { build } from "esbuild";

const bundle = await build({
  entryPoints: ["app/api/_lib/request-guards.ts"],
  bundle: true,
  platform: "node",
  format: "esm",
  write: false,
});
const guards = await import(`data:text/javascript;base64,${Buffer.from(bundle.outputFiles[0].text).toString("base64")}`);
const identityBundle = await build({
  entryPoints: ["app/api/_lib/request-identity.ts"],
  bundle: true,
  platform: "node",
  format: "esm",
  write: false,
});
const identity = await import(`data:text/javascript;base64,${Buffer.from(identityBundle.outputFiles[0].text).toString("base64")}`);

function browserRequest(headers = {}, origin = "https://luma.example") {
  return { headers: new Headers(headers), nextUrl: { origin } };
}

test("trusted Cloudflare client IP takes precedence over spoofed forwarding headers", () => {
  const request = browserRequest({
    "cf-connecting-ip": "203.0.113.8",
    "x-forwarded-for": "198.51.100.42, 203.0.113.8",
    "x-real-ip": "192.0.2.7",
  });
  assert.equal(identity.requestClientIp(request), "203.0.113.8");
});

test("forwarded client IP remains available for non-Cloudflare local proxies", () => {
  assert.equal(identity.requestClientIp(browserRequest({ "x-forwarded-for": "198.51.100.42, 10.0.0.2" })), "198.51.100.42");
});

test("same-origin fetch metadata permits a browser write", () => {
  assert.equal(guards.browserWriteAllowed(browserRequest({ "sec-fetch-site": "same-origin" })), true);
});

test("cross-site fetch metadata rejects a browser write even with a matching Origin", () => {
  assert.equal(guards.browserWriteAllowed(browserRequest({
    "sec-fetch-site": "cross-site",
    origin: "https://luma.example",
  })), false);
});

test("same-origin Origin fallback is accepted when fetch metadata is absent", () => {
  assert.equal(guards.browserWriteAllowed(browserRequest({ origin: "https://luma.example" })), true);
});

test("native clients without browser Origin metadata remain supported", () => {
  assert.equal(guards.browserWriteAllowed(browserRequest()), true);
});

test("configured public Origin is accepted for a reverse-proxy request", () => {
  const previousOrigin = process.env.LUMA_PUBLIC_ORIGIN;
  process.env.LUMA_PUBLIC_ORIGIN = "https://listen.luma.example/";
  try {
    assert.equal(guards.browserWriteAllowed(browserRequest({ origin: "https://listen.luma.example" }, "http://web:8787")), true);
  } finally {
    if (previousOrigin === undefined) delete process.env.LUMA_PUBLIC_ORIGIN;
    else process.env.LUMA_PUBLIC_ORIGIN = previousOrigin;
  }
});

test("unconfigured foreign Origin is rejected", () => {
  const previousOrigin = process.env.LUMA_PUBLIC_ORIGIN;
  delete process.env.LUMA_PUBLIC_ORIGIN;
  try {
    assert.equal(guards.browserWriteAllowed(browserRequest({ origin: "https://attacker.example" })), false);
  } finally {
    if (previousOrigin !== undefined) process.env.LUMA_PUBLIC_ORIGIN = previousOrigin;
  }
});

test("Luma read endpoints do not accept write methods", () => {
  assert.deepEqual(guards.lumaApiAllowedMethods(["stream"]), ["GET"]);
  assert.deepEqual(guards.lumaApiAllowedMethods(["album"]), ["GET"]);
  assert.equal(guards.lumaApiAllowedMethods(["stream"]).includes("POST"), false);
  assert.equal(guards.lumaApiAllowedMethods(["search"]).includes("DELETE"), false);
});

test("OPTIONS advertises only methods supported by known routes", () => {
  assert.deepEqual(guards.lumaApiOptionsMethods(["health"]), ["GET", "OPTIONS"]);
  assert.deepEqual(guards.lumaApiOptionsMethods(["profiles"]), ["GET", "POST", "DELETE", "OPTIONS"]);
  assert.equal(guards.lumaApiOptionsMethods(["unknown"]), null);
});

test("Luma profile and playlist endpoints expose only implemented methods", () => {
  assert.deepEqual(guards.lumaApiAllowedMethods(["profiles"]), ["GET", "POST", "DELETE"]);
  assert.deepEqual(guards.lumaApiAllowedMethods(["profile"]), ["GET", "POST"]);
  assert.deepEqual(guards.lumaApiAllowedMethods(["public-playlists"]), ["GET", "POST"]);
  assert.deepEqual(guards.lumaApiAllowedMethods(["public-profiles"]), ["GET"]);
  assert.deepEqual(guards.lumaApiAllowedMethods(["playlists", "import"]), ["POST"]);
});

test("privileged and room writes are limited to their documented route shapes", () => {
  assert.deepEqual(guards.lumaApiAllowedMethods(["system", "maintenance"]), ["POST"]);
  assert.deepEqual(guards.lumaApiAllowedMethods(["admin", "entitlements"]), ["GET", "POST"]);
  assert.deepEqual(guards.lumaApiAllowedMethods(["listen-together", "sessions"]), ["POST"]);
  assert.deepEqual(guards.lumaApiAllowedMethods(["listen-together", "sessions", "room_code_123456"]), ["GET", "DELETE"]);
  assert.deepEqual(guards.lumaApiAllowedMethods(["listen-together", "sessions", "room_code_123456", "state"]), ["POST"]);
  assert.equal(guards.lumaApiAllowedMethods(["listen-together", "sessions", "bad", "state"]), null);
  assert.equal(guards.lumaApiAllowedMethods(["reports", "updates", "not-read"]), null);
  assert.equal(guards.lumaApiAllowedMethods(["admin", "unknown"]), null);
});

test("backend proxy secret accepts a URL-safe secret of at least 32 characters", () => {
  const previousSecret = process.env.LUMA_BACKEND_PROXY_SECRET;
  process.env.LUMA_BACKEND_PROXY_SECRET = "trusted-proxy-secret-value-with-enough-entropy-123";
  try {
    assert.equal(identity.lumaBackendProxySecret(), "trusted-proxy-secret-value-with-enough-entropy-123");
  } finally {
    if (previousSecret === undefined) delete process.env.LUMA_BACKEND_PROXY_SECRET;
    else process.env.LUMA_BACKEND_PROXY_SECRET = previousSecret;
  }
});

test("backend proxy secret rejects short or malformed configuration", () => {
  const previousSecret = process.env.LUMA_BACKEND_PROXY_SECRET;
  try {
    process.env.LUMA_BACKEND_PROXY_SECRET = "too-short";
    assert.equal(identity.lumaBackendProxySecret(), "");
    process.env.LUMA_BACKEND_PROXY_SECRET = "not a valid secret because spaces are rejected";
    assert.equal(identity.lumaBackendProxySecret(), "");
  } finally {
    if (previousSecret === undefined) delete process.env.LUMA_BACKEND_PROXY_SECRET;
    else process.env.LUMA_BACKEND_PROXY_SECRET = previousSecret;
  }
});

test("JSON content type accepts parameters and case variation", () => {
  assert.equal(guards.isJsonRequest(new Request("https://luma.example", {
    method: "POST",
    headers: { "content-type": "Application/JSON; charset=UTF-8" },
    body: "{}",
  })), true);
});

test("non-JSON writes are rejected", () => {
  assert.equal(guards.isJsonRequest(new Request("https://luma.example", {
    method: "POST",
    headers: { "content-type": "text/plain" },
    body: "{}",
  })), false);
});

test("bounded body returns the full payload under its limit", async () => {
  const request = new Request("https://luma.example", { method: "POST", body: "hello" });
  const body = await guards.readBoundedBody(request, 5);
  assert.equal(new TextDecoder().decode(body), "hello");
});

test("declared oversized body is rejected before reading", async () => {
  const request = new Request("https://luma.example", {
    method: "POST",
    headers: { "content-length": "6" },
    body: "123456",
  });
  await assert.rejects(guards.readBoundedBody(request, 5), guards.RequestBodyTooLarge);
});

test("streamed body is rejected when chunks exceed the limit", async () => {
  const request = {
    headers: new Headers(),
    body: new ReadableStream({
      start(controller) {
        controller.enqueue(new TextEncoder().encode("123"));
        controller.enqueue(new TextEncoder().encode("456"));
        controller.close();
      },
    }),
  };
  await assert.rejects(guards.readBoundedBody(request, 5), guards.RequestBodyTooLarge);
});

test("slow body is cancelled and rejected after the deadline", async () => {
  const request = {
    headers: new Headers(),
    body: new ReadableStream({ start() {} }),
  };
  await assert.rejects(guards.readBoundedBody(request, 5, 20), guards.RequestBodyTimeout);
});
