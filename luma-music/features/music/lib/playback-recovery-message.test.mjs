import assert from "node:assert/strict";
import { test } from "node:test";
import { build } from "esbuild";

const bundle = await build({
  entryPoints: ["features/music/lib/playback-recovery-message.ts"],
  bundle: true,
  platform: "node",
  format: "esm",
  write: false,
});
const recovery = await import(`data:text/javascript;base64,${Buffer.from(bundle.outputFiles[0].text).toString("base64")}`);

test("playback recovery explains a track unavailable from its source", () => {
  assert.match(recovery.playbackRecoveryMessage("source_unavailable"), /track isn’t available/i);
});

test("playback recovery distinguishes provider rate limits from outages", () => {
  assert.match(recovery.playbackRecoveryMessage("source_rate_limited"), /limiting requests/i);
  assert.match(recovery.playbackRecoveryMessage("source_temporarily_unavailable"), /temporarily unavailable/i);
});

test("playback recovery identifies provider verification challenges", () => {
  assert.match(recovery.playbackRecoveryMessage("source_authentication_required"), /requested verification/i);
  assert.match(recovery.playbackRecoveryMessage("source_authentication_required"), /try again in a little while/i);
});

test("playback recovery explains temporary backend capacity limits", () => {
  assert.match(recovery.playbackRecoveryMessage("service_busy"), /handling many requests/i);
});

test("unknown playback errors keep the generic service message", () => {
  assert.match(recovery.playbackRecoveryMessage("other"), /Luma’s audio service/i);
  assert.match(recovery.playbackRecoveryMessage(undefined), /Luma’s audio service/i);
});
