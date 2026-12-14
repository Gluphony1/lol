import assert from "node:assert/strict";
import { test } from "node:test";
import { build } from "esbuild";

const bundle = await build({
  entryPoints: ["features/music/lib/playback-sequence.ts"],
  bundle: true,
  platform: "node",
  format: "esm",
  write: false,
  alias: { "@": process.cwd() },
});
const sequence = await import(`data:text/javascript;base64,${Buffer.from(bundle.outputFiles[0].text).toString("base64")}`);

const track = (videoId, title = videoId, artist = "Artist") => ({
  id: videoId,
  videoId,
  title,
  artist,
  album: "Album",
  albumId: "album-id",
  cover: "/cover.jpg",
  color: "#000000",
  duration: "3:00",
});

test("up next orders manual entries, history, then collection without replaying current", () => {
  const current = track("current", "Current");
  const manual = track("manual", "Manual");
  const collection = track("collection", "Collection");
  const nextHistory = track("history-next", "History next");
  const duplicateCurrent = track("other-id", "Current");

  const upcoming = sequence.upcomingPlayback(
    current,
    [manual, collection, duplicateCurrent],
    [manual.videoId],
    [current, nextHistory],
    0,
  );

  assert.deepEqual(upcoming.map(({ track: item }) => item.videoId), [
    "manual",
    "history-next",
    "collection",
  ]);
});

test("reordering collection tracks around manual entries keeps their visible order", () => {
  const current = track("current", "Current");
  const collectionBeforeManual = track("collection-before", "Collection before");
  const manual = track("manual", "Manual");
  const historyNext = track("history-next", "History next");
  const collectionAfterManual = track("collection-after", "Collection after");

  const upcoming = sequence.upcomingPlayback(
    current,
    [collectionBeforeManual, manual, collectionAfterManual],
    [manual.videoId],
    [current, historyNext],
    0,
  );

  assert.deepEqual(upcoming.map(({ track: item }) => item.videoId), [
    "collection-before",
    "manual",
    "history-next",
    "collection-after",
  ]);
});

test("inserting a manual track keeps the unplayed playback history available", () => {
  const history = [track("a"), track("b"), track("c")];
  const inserted = sequence.recordPlayback(history, 0, track("manual"), true);

  assert.deepEqual(inserted.history.map((item) => item.videoId), ["a", "manual", "b", "c"]);
  assert.equal(inserted.cursor, 1);
});

test("skipping to a later history item keeps skipped tracks available after it", () => {
  const history = [track("a"), track("b"), track("c"), track("d")];
  const advanced = sequence.advancePlaybackHistory(history, 0, 3, true);

  assert.deepEqual(advanced.history.map((item) => item.videoId), ["a", "d", "b", "c"]);
  assert.equal(advanced.cursor, 1);
  assert.deepEqual(
    sequence.upcomingPlayback(track("d"), [], [], advanced.history, advanced.cursor).map(({ track: item }) => item.videoId),
    ["b", "c"],
  );
});

test("starting a new playback branch drops stale forward history", () => {
  const history = [track("a"), track("b"), track("c")];
  const branch = sequence.recordPlayback(history, 0, track("new-search-result"), false);

  assert.deepEqual(branch.history.map((item) => item.videoId), ["a", "new-search-result"]);
  assert.equal(branch.cursor, 1);
});

test("queueing a repeated recording does not schedule the same recording twice", () => {
  const current = track("original-id", "Song (Official Audio)", "Artist feat. Guest");
  const repeated = track("alternate-id", "Song", "Guest & Artist");
  const upcoming = sequence.upcomingPlayback(current, [repeated], [repeated.videoId], [current], 0);

  assert.deepEqual(upcoming, []);
});

test("shuffle preserves manual queue positions and every collection track", () => {
  const collection = [track("a"), track("b"), track("c"), track("d")];
  const manual = track("manual");
  const mixed = [collection[0], manual, ...collection.slice(1)];
  const shuffled = sequence.shuffleCollectionTracks(mixed, [manual.videoId]);

  assert.equal(shuffled[1], manual);
  assert.deepEqual(
    shuffled.filter((item) => item.videoId !== manual.videoId).map((item) => item.videoId).sort(),
    ["a", "b", "c", "d"],
  );
});

test("collection continuation starts after the selected track without including it again", () => {
  const tracks = [track("a"), track("b"), track("c")];

  assert.deepEqual(sequence.collectionContinuation(tracks, 1, false).map((item) => item.videoId), ["c"]);
  assert.deepEqual(sequence.collectionContinuation(tracks, 2, false), []);
});

test("queue context follows a collection by default and allows discovery after a Browse mix", () => {
  const tail = [track("collection-next")];

  assert.equal(sequence.resolvePlaybackQueueMode(tail), "collection");
  assert.equal(sequence.resolvePlaybackQueueMode(undefined), "discovery");
  assert.equal(sequence.resolvePlaybackQueueMode(tail, "discovery"), "discovery");
});

test("Next is enabled for ready tracks, not for recommendations that are only loading", () => {
  assert.equal(sequence.canAdvancePlayback(0, "discovery", true, false, false), false);
  assert.equal(sequence.canAdvancePlayback(0, "discovery", true, false, true), true);
  assert.equal(sequence.canAdvancePlayback(1, "collection", false, false, false), true);
  assert.equal(sequence.canAdvancePlayback(0, "manual", true, false, true), false);
  assert.equal(sequence.canAdvancePlayback(0, "discovery", true, true, true), false);
});

test("autoplay shuffle is stable for a session and keeps every candidate", () => {
  const tracks = [track("a"), track("b"), track("c"), track("d")];
  const first = sequence.orderAutoplaySuggestions(tracks, true, "session-1");
  const repeated = sequence.orderAutoplaySuggestions(tracks, true, "session-1");

  assert.deepEqual(first, repeated);
  assert.deepEqual([...first].sort((a, b) => a.videoId.localeCompare(b.videoId)), [...tracks].sort((a, b) => a.videoId.localeCompare(b.videoId)));
});

test("recorded history stays capped while preserving the selected track", () => {
  const history = Array.from({ length: 50 }, (_, index) => track(`track-${index}`));
  const result = sequence.recordPlayback(history, 49, track("new-track"), false);

  assert.equal(result.history.length, 50);
  assert.equal(result.history.at(-1).videoId, "new-track");
  assert.equal(result.cursor, 49);
});
