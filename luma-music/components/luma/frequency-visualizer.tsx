"use client";

import { useCallback, useEffect, useMemo, useRef, useState, useSyncExternalStore } from "react";
import { AudioLines, Disc3, Heart, LockKeyhole, Mic2, Pause, Play, Radio, SkipBack, SkipForward, Volume2, Waves, X } from "lucide-react";
import { Dialog, DialogContent, DialogDescription, DialogTitle } from "@/components/ui/dialog";
import { Slider } from "@/components/ui/slider";
import { createLyricTiming, PlaybackTimeline, usePlaybackPosition, type PlaybackClock } from "@/components/luma/playback-clock";
import { usePlaybackSpectrum } from "@/components/luma/playback-audio-spectrum";
import { TrackArtwork } from "@/components/luma/track-artwork";
import { HapticButton } from "@/components/luma/haptic-button";
import type { LyricLine, Track } from "@/features/music/domain/models";
import { computeBandProfile, createTrackBandProfile, getBandColor, shapeLiveBandLevel, visualizerGainMultiplier, type FrequencyBandProfile, type VisualizerGain } from "@/features/music/lib/visualizer";

export type VisualizerMode = "standard" | "spectrum" | "radial" | "horizon";
export type { VisualizerGain } from "@/features/music/lib/visualizer";

const modes: { id: VisualizerMode; label: string; icon: typeof Disc3 }[] = [
  { id: "standard", label: "Standard", icon: Disc3 },
  { id: "spectrum", label: "Spectrum", icon: AudioLines },
  { id: "radial", label: "Radial", icon: Radio },
  { id: "horizon", label: "Horizon", icon: Waves },
];

const gains: { id: VisualizerGain; label: string; multiplier: number }[] = [
  { id: "calm", label: "Calm", multiplier: 0.72 },
  { id: "balanced", label: "Balanced", multiplier: 0.96 },
  { id: "overdrive", label: "Overdrive", multiplier: 1.24 },
];

export function createVisualizerProfiles(track: Track, progress: number, duration: number, volume: number, gain: VisualizerGain, total = 44) {
  return createTrackBandProfile(track, duration > 0 ? progress / duration : 0, volume / 100, gain, total);
}

export function VisualizerModeSelector({ mode, onChange, compact = false, isFounder = false }: { mode: VisualizerMode; onChange: (mode: VisualizerMode) => void; compact?: boolean; isFounder?: boolean }) {
  return (
    <div className={`luma-visualizer-modes${compact ? " is-compact" : ""}`} role="group" aria-label="Visualizer mode">
      {modes.map(({ id, label, icon: Icon }) => {
        const locked = !isFounder && (id === "radial" || id === "horizon");
        const accessibleLabel = locked ? `${label} — Founder Pass required` : label;
        return (
          <button
            key={id}
            type="button"
            className={`${mode === id ? "active" : ""}${locked ? " is-locked" : ""}`}
            aria-label={accessibleLabel}
            aria-pressed={mode === id}
            aria-disabled={locked}
            data-locked={locked || undefined}
            onClick={() => { if (!locked) onChange(id); }}
            title={accessibleLabel}
          >
            <Icon size={14} /><span>{label}</span>{locked && <LockKeyhole size={11} aria-hidden="true" />}
          </button>
        );
      })}
    </div>
  );
}

export function MiniSpectrum({ bands, mode, barCount = 12, playing = false, bandProfiles = [], mirrored = false, fullWidth = false, dashboardPreview = false, gain = "balanced" }: { bands: number[]; mode: Exclude<VisualizerMode, "standard" | "radial">; barCount?: number; playing?: boolean; bandProfiles?: FrequencyBandProfile[]; mirrored?: boolean; fullWidth?: boolean; dashboardPreview?: boolean; gain?: VisualizerGain }) {
  const spectrum = usePlaybackSpectrum(playing);
  const visibleBands = spectrum.live ? spectrum.bands : bands;
  const isDashboardHorizon = dashboardPreview && mode === "horizon" && mirrored;
  const sample = (values: number[], index: number) => {
    if (values.length === 0) return 0.18;
    if (values.length === 1 || barCount <= 1) return values[0];
    const position = index * (values.length - 1) / (barCount - 1);
    const lower = Math.floor(position);
    const upper = Math.min(values.length - 1, lower + 1);
    const fraction = position - lower;
    return values[lower] * (1 - fraction) + values[upper] * fraction;
  };
  const renderBars = (keyPrefix = "") => Array.from({ length: Math.max(0, barCount) }, (_, index) => {
    const profile = bandProfiles.length ? bandProfiles[Math.round(index * (bandProfiles.length - 1) / Math.max(1, barCount - 1))] : undefined;
    const rawLevel = sample(visibleBands, index);
    const height = spectrum.live ? shapeLiveBandLevel(rawLevel, gain) : Math.max(isDashboardHorizon ? 0.22 : 0.025, rawLevel);
    return <span className="luma-mini-spectrum-bar flex-1 min-w-0 h-full" key={`${keyPrefix}${index}`}><i className="luma-mini-spectrum-fill w-full" style={{ "--band-level": height, "--band-height": `${height * 100}%`, "--band-index": index, "--band-color": getBandColor(index, barCount), "--band-duration": `${profile?.duration ?? 0.85}s`, "--band-delay": `${profile?.delay ?? 0}s` } as React.CSSProperties} /></span>;
  });
  return (
    <span className={`luma-mini-spectrum mode-${mode}${mirrored ? " is-mirrored" : ""}${fullWidth ? " is-full-width" : ""}${isDashboardHorizon ? " is-dashboard-preview" : ""}`} data-playing={playing ? "true" : undefined} data-reactive={spectrum.live ? "true" : undefined} aria-hidden="true">
      {mirrored ? <><span className="luma-mini-spectrum-half top">{renderBars("top-")}</span><span className="luma-mini-spectrum-half bottom">{renderBars("bottom-")}</span></> : renderBars()}
    </span>
  );
}

export function RadialVisualizerBars({ clock, track, duration, volume, gain, playing, count, className, minHeight, maxHeight }: {
  clock: PlaybackClock;
  track: Track;
  duration: number;
  volume: number;
  gain: VisualizerGain;
  playing: boolean;
  count: number;
  className: string;
  minHeight: number;
  maxHeight: number;
}) {
  const spectrum = usePlaybackSpectrum(playing);
  const getRadialPosition = useCallback(() => Math.floor(clock.getPosition() * 8) / 8, [clock]);
  const position = useSyncExternalStore(clock.subscribe, getRadialPosition, initialRadialPosition);
  const bpm = Number.isFinite(track.bpm) ? Math.max(60, Math.min(200, track.bpm ?? 120)) : 120;
  const beatPhase = duration > 0 ? ((position * bpm) / 60) % 1 : 0;
  const profiles = useMemo(
    () => createVisualizerProfiles(track, beatPhase, 1, volume, gain, count),
    [beatPhase, count, duration, gain, track, volume],
  );

  return <span className={className} data-playing={playing ? "true" : "false"} aria-hidden="true">{profiles.map((profile, index) => {
    const minimumScale = maxHeight > 0 ? Math.min(1, minHeight / maxHeight) : 1;
    const rawLiveLevel = spectrum.live ? spectrum.bands[Math.round(index * (spectrum.bands.length - 1) / Math.max(1, count - 1))] : null;
    const liveLevel = rawLiveLevel === null ? null : shapeLiveBandLevel(rawLiveLevel, gain);
    const level = playing
      ? minimumScale + (liveLevel ?? profile.heightPct / 100) * (1 - minimumScale)
      : minimumScale;
    const color = getBandColor(index, count);
    const angle = index * (360 / count);
    return <i key={index} style={{
      "--bar-angle": `${angle}deg`,
      "--spoke-height": `${maxHeight}px`,
      "--spoke-height-mobile": `${maxHeight}px`,
      "--band-level": level,
      "--band-color": color,
      "--band-duration": `${profile.duration}s`,
      "--band-delay": `${profile.delay}s`,
    } as React.CSSProperties}><span style={{ display: "block", width: "100%", height: "100%", borderRadius: "inherit", background: color }} /></i>;
  })}</span>;
}

const initialRadialPosition = () => 0;

export function FrequencyVisualizerOverlay({
  open,
  onOpenChange,
  track,
  mode,
  onModeChange,
  gain,
  onGainChange,
  playing,
  clock,
  duration,
  volume,
  darkMode,
  lyrics,
  lyricsFollowEnabled,
  onToggleLyricsFollow,
  onProgressChange,
  onSeek,
  onTogglePlayback,
  onPrevious,
  onNext,
  onVolumeChange,
  onMatchBpm,
  onLike,
  liked,
  isFounder,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  track: Track;
  mode: VisualizerMode;
  onModeChange: (mode: VisualizerMode) => void;
  gain: VisualizerGain;
  onGainChange: (gain: VisualizerGain) => void;
  playing: boolean;
  clock: PlaybackClock;
  duration: number;
  volume: number;
  darkMode: boolean;
  lyrics: LyricLine[];
  lyricsFollowEnabled: boolean;
  onToggleLyricsFollow: () => void;
  onProgressChange: (progress: number) => void;
  onSeek: (progress: number) => void;
  onTogglePlayback: () => void;
  onPrevious: () => void;
  onNext: () => void;
  onVolumeChange: (volume: number) => void;
  onMatchBpm: () => void;
  onLike: () => void;
  liked: boolean;
  isFounder: boolean;
}) {
  const spectrum = usePlaybackSpectrum(playing);
  const [hoveredBand, setHoveredBand] = useState<number | null>(null);
  const frequencyProfiles = useMemo(() => Array.from({ length: 44 }, (_, index) => computeBandProfile(
    index,
    44,
    0,
    track.bpm ?? 120,
    track.rootMidi ?? 60,
    volume / 100,
    visualizerGainMultiplier(gain),
    hoveredBand,
  )), [gain, hoveredBand, track.bpm, track.rootMidi, volume]);
  const seekFromBand = (index: number) => {
    if (duration <= 0) return;
    const position = duration * (index / 43);
    onProgressChange(position);
    onSeek(position);
  };

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent fullscreen className={`luma-frequency-dialog fixed inset-0 z-50 flex flex-col justify-between overflow-x-hidden overflow-y-auto bg-[var(--luma-canvas)] px-5 py-4 sm:px-8 sm:py-6 mode-${mode}`} data-playing={playing ? "true" : "false"} data-reactive={spectrum.live ? "true" : undefined} data-theme={darkMode ? "dark" : "light"} showCloseButton={false}>
        <header className="luma-frequency-header w-full min-w-0">
          <div><span>Listening now</span><strong>{mode === "standard" ? "Now playing" : `${mode[0].toUpperCase()}${mode.slice(1)} visualizer`}</strong></div>
          <button type="button" onClick={() => onOpenChange(false)} aria-label="Close visualizer"><X size={19} /></button>
        </header>

        <div className="luma-frequency-toolbar w-full min-w-0">
          <VisualizerModeSelector mode={mode} onChange={onModeChange} compact isFounder={isFounder} />
          <div className="luma-visualizer-gains" role="group" aria-label="Visualizer intensity">
            {gains.map(({ id, label }) => {
              const locked = id === "overdrive" && !isFounder;
              return <button type="button" key={id} className={`${gain === id ? "active" : ""}${locked ? " is-locked" : ""}`} aria-pressed={gain === id} aria-disabled={locked} data-locked={locked || undefined} title={locked ? "Founder Pass required" : label} onClick={() => { if (!locked) onGainChange(id); }}>{label}{locked && <LockKeyhole size={10} aria-hidden="true" />}</button>;
            })}
          </div>
        </div>

        <main className={`luma-frequency-main mode-${mode} w-full min-w-0`}>
          {mode === "standard" && <>
            <div className="luma-frequency-standard-cover">
              <TrackArtwork cover={track.cover} videoId={track.videoId} alt={`${track.title} cover`} width={520} height={520} priority className="h-full w-full rounded-md object-cover" />
            </div>
            <FrequencyTrackCopy track={track} clock={clock} lyrics={lyrics} follow={lyricsFollowEnabled} playing={playing} />
          </>}

          {mode === "spectrum" && <>
            <div className="luma-frequency-track-summary">
              <TrackArtwork cover={track.cover} videoId={track.videoId} alt={`${track.title} cover`} width={96} height={96} priority className="luma-frequency-summary-cover h-20 w-20 shrink-0 rounded-xl object-cover sm:h-24 sm:w-24" />
              <div className="luma-frequency-summary-copy">
                <h2>{track.title}</h2>
                <p>{track.artist}{track.album ? ` · ${track.album}` : ""}</p>
                {lyrics.some((line) => typeof line.start === "number") && <VisualizerLyric clock={clock} lyrics={lyrics} follow={lyricsFollowEnabled} playing={playing} />}
              </div>
            </div>
            <div className="luma-frequency-bands mode-spectrum" aria-label="Seek by frequency band">
              {frequencyProfiles.map((profile, index) => {
                const level = spectrum.live ? shapeLiveBandLevel(spectrum.bands[index] ?? 0, gain) : profile.heightPct / 100;
                return <button key={index} className="luma-frequency-band-column flex h-full flex-1 items-end" type="button" aria-label={`Seek to ${formatVisualizerTime(duration * index / 43)}`} onPointerEnter={() => setHoveredBand(index)} onPointerLeave={() => setHoveredBand(null)} onFocus={() => setHoveredBand(index)} onBlur={() => setHoveredBand(null)} onClick={() => seekFromBand(index)} style={{ "--band-level": level, "--band-index": index, "--band-color": getBandColor(index, 44), "--band-duration": `${profile.duration}s`, "--band-delay": `${profile.delay}s` } as React.CSSProperties}><span style={spectrum.live ? { height: "100%", transform: `scaleY(${Math.max(0.035, level)})` } : { height: `${Math.max(20, Math.min(96, profile.heightPct))}%` }} /></button>;
              })}
            </div>
          </>}

          {mode === "radial" && <>
            <div className="luma-frequency-radial-stage">
              <RadialVisualizerBars clock={clock} track={track} duration={duration} volume={volume} gain={gain} playing={playing} count={32} className="luma-orbital-bars" minHeight={10} maxHeight={40} />
              <div className="luma-frequency-radial-disc">
                <TrackArtwork cover={track.cover} videoId={track.videoId} alt={`${track.title} cover`} width={160} height={160} priority className="luma-frequency-radial-cover h-full w-full rounded-full object-cover" />
              </div>
            </div>
            <FrequencyTrackCopy track={track} clock={clock} lyrics={lyrics} follow={lyricsFollowEnabled} playing={playing} />
          </>}

          {mode === "horizon" && <>
            <div className="luma-horizon-stage" aria-label="Mirrored seekable frequency waveform">
              {["top", "bottom"].map((side) => <div key={side} className={`luma-horizon-row ${side}`}>
                {frequencyProfiles.map((profile, index) => {
                  const fallbackHeight = playing ? profile.heightPct * (side === "bottom" ? 0.78 : 1) : side === "bottom" ? 14 : 18;
                  const level = (spectrum.live ? shapeLiveBandLevel(spectrum.bands[index] ?? 0, gain) : profile.heightPct / 100) * (side === "bottom" ? 0.82 : 1);
                  return <button key={`${side}-${index}`} className="luma-horizon-column" type="button" aria-label={`Seek to ${formatVisualizerTime(duration * index / 43)}`} onPointerEnter={() => setHoveredBand(index)} onPointerLeave={() => setHoveredBand(null)} onFocus={() => setHoveredBand(index)} onBlur={() => setHoveredBand(null)} onClick={() => seekFromBand(index)} style={{ "--band-level": level, "--band-index": index, "--band-color": getBandColor(index, 44), "--band-duration": `${profile.duration}s`, "--band-delay": `${profile.delay}s` } as React.CSSProperties}><span style={spectrum.live ? { height: "100%", transform: `scaleY(${Math.max(0.035, level)})` } : { height: `${Math.max(playing ? 20 : 14, Math.min(96, fallbackHeight))}%` }} /></button>;
                })}
              </div>)}
            </div>
            <FrequencyTrackCopy track={track} clock={clock} lyrics={lyrics} follow={lyricsFollowEnabled} playing={playing} />
          </>}
        </main>

        <div className="luma-frequency-timeline-wrap w-full min-w-0"><PlaybackTimeline clock={clock} duration={duration} variant="fullscreen" onChange={onProgressChange} onSeek={onSeek} /></div>

        <footer className="luma-frequency-controls w-full min-w-0">
          <HapticButton feedback="heart" className={liked ? "liked" : ""} onClick={onLike} aria-label={liked ? "Unlike current song" : "Like current song"} aria-pressed={liked}><Heart size={20} fill={liked ? "currentColor" : "none"} /></HapticButton>
          <HapticButton onClick={onPrevious} aria-label="Previous track"><SkipBack size={22} fill="currentColor" /></HapticButton>
          <HapticButton feedback="play" className="main-play" onClick={onTogglePlayback} aria-label={playing ? "Pause" : "Play"} aria-pressed={playing}>{playing ? <Pause size={26} fill="currentColor" /> : <Play size={26} fill="currentColor" />}</HapticButton>
          <HapticButton onClick={onNext} aria-label="Next track"><SkipForward size={22} fill="currentColor" /></HapticButton>
          <button type="button" className={`lyrics-follow${lyricsFollowEnabled ? " is-active" : ""}`} disabled={!lyrics.some((line) => typeof line.start === "number")} aria-pressed={lyrics.length > 0 && lyricsFollowEnabled} onClick={onToggleLyricsFollow}><Mic2 size={15} />{lyrics.length > 0 && lyricsFollowEnabled ? "Following" : "Follow lyrics"}</button>
          <button type="button" className="luma-frequency-match" onClick={onMatchBpm}>Match BPM</button>
          <label className="luma-frequency-volume"><Volume2 size={16} /><Slider value={[volume]} min={0} max={100} onValueChange={(value) => onVolumeChange(value[0])} aria-label="Volume" /></label>
        </footer>
        <DialogTitle className="sr-only">Luma frequency visualizer</DialogTitle>
        <DialogDescription className="sr-only">Full screen playback visualization for {track.title} by {track.artist}.</DialogDescription>
      </DialogContent>
    </Dialog>
  );
}

function FrequencyTrackCopy({ track, clock, lyrics, follow, playing }: { track: Track; clock: PlaybackClock; lyrics: LyricLine[]; follow: boolean; playing: boolean }) {
  return <section className="luma-frequency-track-copy">
    <h2>{track.title}</h2>
    <p>{track.artist}</p>
    <VisualizerLyric clock={clock} lyrics={lyrics} follow={follow} playing={playing} />
  </section>;
}

function VisualizerLyric({ clock, lyrics, follow, playing }: { clock: PlaybackClock; lyrics: LyricLine[]; follow: boolean; playing: boolean }) {
  const position = usePlaybackPosition(clock);
  const lineRef = useRef<HTMLSpanElement>(null);
  const timing = useMemo(() => createLyricTiming(lyrics), [lyrics]);
  const index = timing.activeAt(position);
  const line = lyrics[index];
  const duration = timing.durationFor(index);

  useEffect(() => {
    const lineNode = lineRef.current;
    const traveler = lineNode?.querySelector<HTMLElement>(".luma-lyric-traveler");
    if (!lineNode || !traveler || typeof line?.start !== "number") return;

    let frame: number | null = null;
    const sync = () => {
      const currentPosition = clock.getPositionAtTime(playing);
      const progress = Math.max(0, Math.min(1, (currentPosition - line.start!) / duration));
      lineNode.style.setProperty("--lyric-progress", `${progress * 100}%`);
      traveler.style.left = `${progress * 100}%`;
    };
    const animate = () => {
      frame = null;
      if (!playing || document.visibilityState === "hidden") return;
      sync();
      frame = window.requestAnimationFrame(animate);
    };
    const startAnimation = () => {
      if (playing && document.visibilityState !== "hidden" && frame === null) frame = window.requestAnimationFrame(animate);
    };
    const onVisibilityChange = () => {
      if (document.visibilityState === "hidden") {
        if (frame !== null) window.cancelAnimationFrame(frame);
        frame = null;
      } else {
        sync();
        startAnimation();
      }
    };
    const unsubscribe = clock.subscribe(() => { if (!playing) sync(); });
    sync();
    startAnimation();
    document.addEventListener("visibilitychange", onVisibilityChange);
    return () => {
      unsubscribe();
      document.removeEventListener("visibilitychange", onVisibilityChange);
      if (frame !== null) window.cancelAnimationFrame(frame);
    };
  }, [clock, duration, index, line?.start, playing]);

  return <blockquote className="luma-visualizer-lyric" data-following={follow ? "true" : "false"} data-playing={playing ? "true" : "false"}>
    <span ref={lineRef} className="luma-visualizer-lyric-line" data-current={line ? "true" : undefined}>{line?.text || "\u00a0"}
      {line && <i className="luma-lyric-traveler" aria-hidden="true" />}
    </span>
  </blockquote>;
}

export const VISUALIZER_MODES = modes;

export function formatVisualizerTime(seconds: number) {
  const safeSeconds = Number.isFinite(seconds) ? Math.max(0, Math.floor(seconds)) : 0;
  return `${Math.floor(safeSeconds / 60)}:${String(safeSeconds % 60).padStart(2, "0")}`;
}
