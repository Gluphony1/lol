import assert from "node:assert/strict";
import { test } from "node:test";
import { build } from "esbuild";

const bundle = await build({
  entryPoints: ["features/music/offline/offline-progress.ts"],
  bundle: true,
  platform: "node",
  format: "esm",
  write: false,
});
const progress = await import(`data:text/javascript;base64,${Buffer.from(bundle.outputFiles[0].text).toString("base64")}`);

test("offline progress throttles repeated updates for the same track", () => {
  const gate = { trackId: "track-a", lastPublishedAt: 1000 };
  assert.equal(progress.shouldPublishOfflineProgress(gate, "track-a", 1249), false);
  assert.equal(progress.shouldPublishOfflineProgress(gate, "track-a", 1250), true);
});

test("offline progress updates immediately when the current track changes", () => {
  const gate = { trackId: "track-a", lastPublishedAt: 1000 };
  assert.equal(progress.shouldPublishOfflineProgress(gate, "track-b", 1001), true);
});

test("offline progress respects an explicitly chosen interval", () => {
  const gate = { trackId: "track-a", lastPublishedAt: 1000 };
  assert.equal(progress.shouldPublishOfflineProgress(gate, "track-a", 1199, 200), false);
  assert.equal(progress.shouldPublishOfflineProgress(gate, "track-a", 1200, 200), true);
});
