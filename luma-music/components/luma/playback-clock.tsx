"use client";

import { useSyncExternalStore } from "react";
import { Slider } from "@/components/ui/slider";
import type { LyricLine } from "@/features/music/domain/models";

export function createPlaybackClock() {
  let position = 0;
  let positionUpdatedAt = clockNow();
  const listeners = new Set<() => void>();
  return {
    getPosition: () => position,
    getPositionAtTime(isPlaying: boolean) {
      if (!isPlaying) return position;
      const elapsed = Math.min(1000, Math.max(0, clockNow() - positionUpdatedAt));
      return position + elapsed / 1000;
    },
    subscribe(listener: () => void) {
      listeners.add(listener);
      return () => { listeners.delete(listener); };
    },
    setPosition(next: number) {
      if (!Number.isFinite(next)) return;
      positionUpdatedAt = clockNow();
      if (position === next) return;
      position = next;
      listeners.forEach((listener) => listener());
    },
  };
}

function clockNow() {
  return typeof performance !== "undefined" ? performance.now() : Date.now();
}

export type PlaybackClock = ReturnType<typeof createPlaybackClock>;

const initialPosition = () => 0;

export function usePlaybackPosition(clock: PlaybackClock) {
  return useSyncExternalStore(clock.subscribe, clock.getPosition, initialPosition);
}

export function activeLyricAt(lyrics: LyricLine[], position: number) {
  // Plain lyrics have no timing. An untimed line should not hide later cues.
  for (let index = lyrics.length - 1; index >= 0; index -= 1) {
    const start = lyrics[index].start;
    if (typeof start === "number" && start <= position + 0.1) return index;
  }
  return -1;
}

export function createLyricTiming(lyrics: LyricLine[]) {
  const cues = lyrics
    .map((line, index) => typeof line.start === "number" && Number.isFinite(line.start)
      ? { index, start: line.start, duration: line.duration }
      : null)
    .filter((cue): cue is { index: number; start: number; duration: number } => cue !== null)
    .sort((left, right) => left.start - right.start || left.index - right.index);
  const cueByIndex = new Map(cues.map((cue, position) => [cue.index, { ...cue, nextStart: cues[position + 1]?.start }]));

  return {
    activeAt(position: number) {
      let low = 0;
      let high = cues.length;
      const target = position + 0.1;
      while (low < high) {
        const middle = (low + high) >>> 1;
        if (cues[middle].start <= target) low = middle + 1;
        else high = middle;
      }
      return cues[low - 1]?.index ?? -1;
    },
    durationFor(index: number) {
      const cue = cueByIndex.get(index);
      if (!cue) return 4;
      if (cue.duration > 0) return cue.duration;
      return typeof cue.nextStart === "number" ? Math.max(0.5, cue.nextStart - cue.start) : 4;
    },
  };
}

export function formatPlaybackTime(position: number) {
  const seconds = Math.max(0, Math.floor(Number.isFinite(position) ? position : 0));
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
}

export function PlaybackTimeline({ clock, duration, variant, onChange, onSeek }: {
  clock: PlaybackClock;
  duration: number;
  variant: "browse" | "footer" | "detail" | "fullscreen";
  onChange: (position: number) => void;
  onSeek: (position: number) => void;
}) {
  const position = usePlaybackPosition(clock);
  const max = Math.max(1, duration);
  const classes = {
    browse: ["home-focus-progress", "home-focus-slider", "home-focus-time"],
    footer: ["timeline", "playback-progress-slider", ""],
    detail: ["now-playing-scrubber", "", "playback-times"],
    fullscreen: ["luma-frequency-timeline", "", "playback-times"],
  }[variant];
  const slider = <Slider className={classes[1]} value={[Math.min(position, max)]} min={0} max={max} step={0.1}
    onValueChange={([value]) => onChange(value)} onValueCommit={([value]) => onSeek(value)}
    aria-label={variant === "browse" ? "Continue listening progress" : "Track progress"} />;
  const elapsed = <span>{formatPlaybackTime(position)}</span>;
  const total = <span>{formatPlaybackTime(duration)}</span>;
  return <div className={classes[0]}>{variant === "footer"
    ? <>{elapsed}{slider}{total}</>
    : <>{slider}<div className={classes[2]}>{elapsed}{total}</div></>}</div>;
}
