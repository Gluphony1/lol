import assert from "node:assert/strict";
import { test } from "node:test";
import { build } from "esbuild";

const bundle = await build({
  entryPoints: ["features/music/lib/listener-identity.ts"],
  bundle: true,
  platform: "node",
  format: "esm",
  write: false,
});
const identity = await import(`data:text/javascript;base64,${Buffer.from(bundle.outputFiles[0].text).toString("base64")}`);

const profile = (id, flags = {}) => ({ id, name: id, avatarDataUrl: "", createdAt: 0, ...flags });

test("reconnect restores only listener profiles confirmed by the authenticated Google account", () => {
  const disconnected = ["family-listener", "old-google-account", "local-listener"];
  const authenticated = [
    profile("family-listener", { familySynced: true }),
    profile("new-google-listener", { googleLinked: true }),
    profile("local-listener"),
  ];

  assert.deepEqual(identity.restoreAuthenticatedGoogleProfileIds(disconnected, authenticated), ["old-google-account", "local-listener"]);
});

test("a profile without an authenticated Google link remains hidden after reconnect", () => {
  assert.deepEqual(
    identity.restoreAuthenticatedGoogleProfileIds(["other-account"], [profile("other-account")]),
    ["other-account"],
  );
});

test("forking a profile for another device clears stale Google ownership and email", () => {
  const previousWindow = globalThis.window;
  const previousDocument = globalThis.document;
  const storage = new Map();
  const localStorage = {
    getItem: (key) => storage.get(key) ?? null,
    setItem: (key, value) => storage.set(key, String(value)),
    removeItem: (key) => storage.delete(key),
  };
  globalThis.window = {
    localStorage,
    sessionStorage: { removeItem() {}, setItem() {}, getItem() { return null; } },
    location: { protocol: "https:", href: "https://luma.test/" },
  };
  globalThis.document = { cookie: "" };

  const originalId = "4e84cf70-c248-4a31-9eb1-910e77996320";
  storage.set("luma-listener-profiles-v1", JSON.stringify([profile(originalId, { familySynced: true, googleLinked: true })]));
  storage.set(`luma-listener-identity-v1:${originalId}`, JSON.stringify({
    name: "Christian",
    email: "person@example.com",
    googleEmail: "person@example.com",
    googleName: "Person",
    avatarDataUrl: "luma-avatar:penguin",
    createdAt: 1,
  }));
  storage.set(`luma-profile:${originalId}`, JSON.stringify({
    profileName: "Christian",
    profileEmail: "person@example.com",
    googleEmail: "person@example.com",
    googleName: "Person",
    liked: ["track-1"],
  }));

  try {
    const forked = identity.forkListenerProfileForDevice(profile(originalId, { familySynced: true, googleLinked: true }));
    assert.notEqual(forked.id, originalId);
    assert.equal(forked.familySynced, false);
    assert.equal(forked.googleLinked, false);
    assert.equal(forked.syncPending, true);
    assert.deepEqual(JSON.parse(storage.get("luma-listener-profiles-v1")).map(({ id }) => id), [forked.id]);
    assert.equal(JSON.parse(storage.get(`luma-listener-identity-v1:${forked.id}`)).googleEmail, "");
    assert.equal(JSON.parse(storage.get(`luma-listener-identity-v1:${forked.id}`)).email, "");
    assert.equal(JSON.parse(storage.get(`luma-profile:${forked.id}`)).googleEmail, "");
    assert.equal(JSON.parse(storage.get(`luma-profile:${forked.id}`)).profileEmail, "");
    assert.deepEqual(JSON.parse(storage.get(`luma-profile:${forked.id}`)).liked, ["track-1"]);
    assert.equal(storage.has(`luma-listener-identity-v1:${originalId}`), false);
    assert.equal(storage.has(`luma-profile:${originalId}`), false);
  } finally {
    if (previousWindow === undefined) delete globalThis.window;
    else globalThis.window = previousWindow;
    if (previousDocument === undefined) delete globalThis.document;
    else globalThis.document = previousDocument;
  }
});
