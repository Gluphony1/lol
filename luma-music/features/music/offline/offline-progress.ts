export type OfflineProgressGate = {
  trackId: string;
  lastPublishedAt: number;
};

export function shouldPublishOfflineProgress(
  previous: OfflineProgressGate,
  trackId: string,
  now: number,
  intervalMs = 250,
): boolean {
  return previous.trackId !== trackId || now - previous.lastPublishedAt >= intervalMs;
}
