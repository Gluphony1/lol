"use client";

import { useCallback, useSyncExternalStore } from "react";

const BAND_COUNT = 44;
const SAMPLE_INTERVAL_MS = 1000 / 20;
const EMPTY_BANDS = Array.from({ length: BAND_COUNT }, () => 0);

export type PlaybackSpectrumSnapshot = {
  bands: number[];
  live: boolean;
};

const EMPTY_SNAPSHOT: PlaybackSpectrumSnapshot = { bands: EMPTY_BANDS, live: false };
const NOOP_UNSUBSCRIBE = () => undefined;

let snapshot = EMPTY_SNAPSHOT;
let context: AudioContext | null = null;
let analyser: AnalyserNode | null = null;
let analyserConnected = false;
let bins: Uint8Array<ArrayBuffer> | null = null;
let bandRanges: Array<{ start: number; end: number }> = [];
let frameId = 0;
let lastFrameAt = 0;
let previousBands = EMPTY_BANDS;
const listeners = new Set<() => void>();
const sources = new WeakMap<HTMLMediaElement, MediaElementAudioSourceNode>();
const audioElements = new Set<HTMLAudioElement>();

function notify() {
  listeners.forEach((listener) => listener());
}

function anyAudioPlaying() {
  return [...audioElements].some((audio) => !audio.paused && !audio.ended);
}

function stopSampling() {
  if (frameId) cancelAnimationFrame(frameId);
  frameId = 0;
  lastFrameAt = 0;
  if (snapshot.live) {
    snapshot = { ...snapshot, live: false };
    notify();
  }
}

function readBands() {
  const binData = bins;
  if (!context || !analyser || !binData || bandRanges.length !== BAND_COUNT) return EMPTY_BANDS;
  analyser.getByteFrequencyData(binData);
  const next = new Array<number>(BAND_COUNT);
  for (let index = 0; index < BAND_COUNT; index += 1) {
    const { start, end } = bandRanges[index];
    let peak = 0;
    let sum = 0;
    for (let bin = start; bin < end; bin += 1) {
      const value = binData[bin] / 255;
      peak = Math.max(peak, value);
      sum += value;
    }
    const mean = sum / Math.max(1, end - start);
    const level = Math.min(1, Math.max(0, (peak * 0.68 + mean * 0.32 - 0.04) * 1.48));
    next[index] = previousBands[index] * 0.22 + level * 0.78;
  }
  previousBands = next;
  return next;
}

function createBandRanges(sampleRate: number, fftSize: number, binCount: number) {
  const hzPerBin = sampleRate / fftSize;
  const minHz = 45;
  const maxHz = Math.min(14000, sampleRate / 2);
  return Array.from({ length: BAND_COUNT }, (_, index) => {
    const lowHz = minHz * (maxHz / minHz) ** (index / BAND_COUNT);
    const highHz = minHz * (maxHz / minHz) ** ((index + 1) / BAND_COUNT);
    const start = Math.max(1, Math.floor(lowHz / hzPerBin));
    const end = Math.min(binCount, Math.max(start + 1, Math.ceil(highHz / hzPerBin)));
    return { start, end };
  });
}

function sampleFrame(now: number) {
  frameId = 0;
  if (!listeners.size || document.visibilityState === "hidden" || !anyAudioPlaying() || context?.state !== "running") {
    stopSampling();
    return;
  }
  if (now - lastFrameAt >= SAMPLE_INTERVAL_MS) {
    lastFrameAt = now;
    snapshot = { bands: readBands(), live: true };
    notify();
  }
  frameId = requestAnimationFrame(sampleFrame);
}

function startSampling() {
  if (frameId || !listeners.size || document.visibilityState === "hidden" || !anyAudioPlaying()) return;
  frameId = requestAnimationFrame(sampleFrame);
}

function ensureAudioGraph(audio: HTMLAudioElement) {
  const audioContext = context;
  if (typeof window === "undefined" || !window.AudioContext || !audioContext) return false;
  audioElements.add(audio);
  try {
    analyser ||= audioContext.createAnalyser();
    if (!bins) {
      analyser.fftSize = 2048;
      analyser.smoothingTimeConstant = 0.74;
      analyser.minDecibels = -78;
      analyser.maxDecibels = -18;
      bins = new Uint8Array(new ArrayBuffer(analyser.frequencyBinCount));
      bandRanges = createBandRanges(audioContext.sampleRate, analyser.fftSize, bins.length);
    }
    if (!analyserConnected) {
      analyser.connect(audioContext.destination);
      analyserConnected = true;
    }
    let source = sources.get(audio);
    if (!source) {
      source = audioContext.createMediaElementSource(audio);
      sources.set(audio, source);
      source.connect(analyser);
    }
    return true;
  } catch {
    // Keep native playback usable on browsers that reject Web Audio routing.
    const source = sources.get(audio);
    if (source) {
      try { source.connect(audioContext.destination); } catch { /* Already connected. */ }
    }
    return false;
  }
}

export function activatePlaybackSpectrum(audio: HTMLAudioElement) {
  audioElements.add(audio);
  if (typeof window === "undefined" || !window.AudioContext) return;
  try {
    context ||= new AudioContext();
    void context.resume().then(() => {
      if (ensureAudioGraph(audio)) startSampling();
    }).catch(() => undefined);
  } catch {
    // AudioContext is an enhancement; native playback remains untouched.
  }
}

export function syncPlaybackSpectrumPlayback(audio: HTMLAudioElement, playing: boolean) {
  audioElements.add(audio);
  if (playing) activatePlaybackSpectrum(audio);
  else if (!anyAudioPlaying()) stopSampling();
}

function handleVisibilityChange() {
  if (document.visibilityState === "hidden") stopSampling();
  else startSampling();
}

function subscribe(listener: () => void) {
  listeners.add(listener);
  if (listeners.size === 1 && typeof document !== "undefined") {
    document.addEventListener("visibilitychange", handleVisibilityChange);
  }
  startSampling();
  return () => {
    listeners.delete(listener);
    if (!listeners.size) {
      if (typeof document !== "undefined") document.removeEventListener("visibilitychange", handleVisibilityChange);
      stopSampling();
    }
  };
}

export function usePlaybackSpectrum(enabled: boolean) {
  const subscribeWhenEnabled = useCallback((listener: () => void) => enabled ? subscribe(listener) : NOOP_UNSUBSCRIBE, [enabled]);
  return useSyncExternalStore(subscribeWhenEnabled, () => snapshot, () => EMPTY_SNAPSHOT);
}
