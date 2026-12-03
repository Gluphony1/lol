import type { Track } from "@/features/music/domain/models";

export type VisualizerGain = "calm" | "balanced" | "overdrive";

export type FrequencyBandProfile = {
  heightPct: number;
  duration: number;
  delay: number;
};

const gainMultipliers: Record<VisualizerGain, number> = {
  calm: 0.72,
  balanced: 0.96,
  overdrive: 1.24,
};

const clamp = (value: number, min: number, max: number) => Math.min(max, Math.max(min, value));

/** A stable per-band profile driven by playback position and track metadata. */
export function computeBandProfile(
  index: number,
  total: number,
  progress: number,
  bpm: number,
  rootMidi: number,
  volume: number,
  gainMultiplier: number,
  hoveredBand: number | null = null,
): FrequencyBandProfile {
  const count = Math.max(1, Math.floor(total));
  const band = clamp(Math.floor(index), 0, count - 1);
  const safeBpm = clamp(Number.isFinite(bpm) ? bpm : 120, 60, 200);
  const safeRoot = clamp(Number.isFinite(rootMidi) ? rootMidi : 60, 0, 127);
  const phase = clamp(Number.isFinite(progress) ? progress : 0, 0, 1) * Math.PI * 2;
  const normalizedVolume = clamp(Number.isFinite(volume) ? volume : 0.75, 0, 1);
  const gain = clamp(Number.isFinite(gainMultiplier) ? gainMultiplier : 0.96, 0.3, 1.6);
  const position = band / Math.max(1, count - 1);
  const beatScale = safeBpm / 120;
  const pitchPhase = (safeRoot - 60) * 0.13;
  const wave = Math.sin(position * Math.PI * 5.4 + phase * beatScale + pitchPhase) * 0.24
    + Math.cos(position * Math.PI * 2.1 - phase * 0.72 + pitchPhase * 1.7) * 0.15;
  const pulse = Math.sin(phase * beatScale + position * Math.PI * 2) * 0.08;
  const distance = hoveredBand === null ? Number.POSITIVE_INFINITY : Math.abs(band - hoveredBand);
  const neighborBoost = distance === 0 ? 0.14 : distance === 1 ? 0.08 : distance === 2 ? 0.035 : 0;
  const loudness = 0.26 + normalizedVolume * 0.54;
  const heightPct = clamp((loudness + wave + pulse + neighborBoost) * gain, 0.12, 1) * 100;
  const duration = clamp((60 / safeBpm) * (0.82 + (band % 5) * 0.035), 0.24, 1.1);
  const delay = ((band * 7) % count) * 0.008;

  return { heightPct, duration, delay };
}

export function getBandColor(index: number, total: number) {
  const position = clamp((Math.max(0, index) + 0.5) / Math.max(1, total), 0, 1);
  const strength = Math.round(70 + 30 * Math.sin(Math.PI * position));
  const midpoint = position <= 0.5;
  const segmentPosition = midpoint ? position * 2 : (position - 0.5) * 2;
  const startColor = midpoint ? "var(--visualizer-accent, var(--luma-lime))" : "var(--luma-violet)";
  const endColor = midpoint ? "var(--luma-violet)" : "var(--luma-pink)";
  const blend = Math.round(segmentPosition * 100);
  const paletteColor = `color-mix(in srgb, ${startColor} ${100 - blend}%, ${endColor})`;
  return `color-mix(in srgb, ${paletteColor} ${strength}%, var(--luma-muted))`;
}

export function createTrackBandProfile(
  track: Pick<Track, "bpm" | "rootMidi">,
  progress: number,
  volume: number,
  gain: VisualizerGain,
  total = 44,
  hoveredBand: number | null = null,
) {
  const normalizedProgress = clamp(progress, 0, 1);
  return Array.from({ length: Math.max(1, total) }, (_, index) => computeBandProfile(
    index,
    total,
    normalizedProgress,
    track.bpm ?? 120,
    track.rootMidi ?? 60,
    volume,
    gainMultipliers[gain],
    hoveredBand,
  ));
}

export function visualizerGainMultiplier(gain: VisualizerGain) {
  return gainMultipliers[gain];
}

/** Lifts quiet FFT values into a readable range while keeping gain presets distinct. */
export function shapeLiveBandLevel(level: number, gain: VisualizerGain) {
  const normalized = clamp(Number.isFinite(level) ? level : 0, 0, 1);
  const perceptualLevel = Math.pow(normalized, 0.62) * visualizerGainMultiplier(gain);
  return clamp(perceptualLevel, 0.075, 1);
}
