"use client";

import {
  AudioLines,
  Download,
  Heart,
  ListMusic,
  Maximize2,
  Mic2,
  Pause,
  Play,
  Radio,
  Repeat2,
  Shuffle,
  SkipBack,
  SkipForward,
  Volume2,
} from "lucide-react";
import { HapticButton } from "@/components/luma/haptic-button";
import {
  MiniSpectrum,
  type VisualizerGain,
  type VisualizerMode,
} from "@/components/luma/frequency-visualizer";
import {
  formatPlaybackTime,
  usePlaybackPosition,
  type PlaybackClock,
} from "@/components/luma/playback-clock";
import { TrackArtwork } from "@/components/luma/track-artwork";
import { Slider } from "@/components/ui/slider";
import {
  Tooltip,
  TooltipContent,
  TooltipTrigger,
} from "@/components/ui/tooltip";
import type { Track } from "@/features/music/domain/models";
import type { FrequencyBandProfile } from "@/features/music/lib/visualizer";

export interface StudioPlayerBarProps {
  current: Track;
  playing: boolean;
  trackLoading: boolean;
  playerRecovery: boolean;
  playerError: string;
  isLiked: boolean;
  isDownloaded: boolean;
  networkOnline: boolean;
  backendReady: boolean;
  lyricsFocus: boolean;
  queueOpen: boolean;
  queueCount: number;
  canStepForward: boolean;
  nextTrackLoading: boolean;
  shuffleEnabled: boolean;
  repeatEnabled: boolean;
  djMode: boolean;
  djTransitioning: boolean;
  volume: number;
  playbackClock: PlaybackClock;
  timelineDuration: number;
  visualizerMode: VisualizerMode;
  visualizerGain: VisualizerGain;
  visualizerBands: number[];
  visualizerProfiles: FrequencyBandProfile[];
  onOpenNowPlaying: () => void;
  onTogglePlayback: () => void;
  onStepTrack: (delta: number) => void;
  onToggleLike: () => void;
  onOpenLyrics: () => void;
  onToggleDownload: () => void;
  onOpenQueue: () => void;
  onToggleShuffle: () => void;
  onToggleRepeat: () => void;
  onToggleDjMode: () => void;
  onPreviewPosition: (pos: number) => void;
  onSeekPosition: (pos: number) => void;
  onVolumeChange: (val: number) => void;
  onOpenVisualizer: () => void;
  onCycleVisualizerMode: () => void;
}

function MobileTopProgress({
  clock,
  duration,
}: {
  clock: PlaybackClock;
  duration: number;
}) {
  const pos = usePlaybackPosition(clock);
  const pct =
    duration > 0 ? Math.min(100, Math.max(0, (pos / duration) * 100)) : 0;
  return (
    <div
      aria-hidden="true"
      className="lg:hidden pointer-events-none absolute left-0 right-0 top-0 h-[2px] bg-[var(--luma-border)]"
    >
      <div
        className="h-full bg-[var(--luma-lime)] transition-[width] duration-150"
        style={{ width: `${pct}%` }}
      />
    </div>
  );
}

function DesktopFooterScrubber({
  clock,
  duration,
  onPreview,
  onSeek,
}: {
  clock: PlaybackClock;
  duration: number;
  onPreview: (pos: number) => void;
  onSeek: (pos: number) => void;
}) {
  const pos = usePlaybackPosition(clock);
  const max = Math.max(1, duration || 0);
  const pct = duration > 0 ? Math.min(100, Math.max(0, (pos / max) * 100)) : 0;

  return (
    <div className="flex w-full max-w-md items-center gap-2.5">
      <span className="w-8 text-right font-mono text-[10px] tabular-nums text-[var(--luma-muted)]">
        {formatPlaybackTime(pos)}
      </span>
      <div className="group relative flex h-4 flex-1 items-center">
        <div className="h-[3px] w-full overflow-hidden rounded-[2px] bg-[var(--luma-border)]">
          <div
            className="h-full bg-[var(--luma-lime)] transition-[width] duration-100"
            style={{ width: `${pct}%` }}
          />
        </div>
        <input
          type="range"
          min={0}
          max={max}
          step={0.1}
          value={Math.min(pos, max)}
          onChange={(e) => onPreview(Number(e.target.value))}
          onMouseUp={(e) => onSeek(Number((e.target as HTMLInputElement).value))}
          onTouchEnd={(e) => onSeek(Number((e.target as HTMLInputElement).value))}
          onKeyUp={(e) => onSeek(Number((e.target as HTMLInputElement).value))}
          aria-label="Track progress"
          className="absolute inset-0 h-full w-full cursor-pointer opacity-0"
        />
      </div>
      <span className="w-8 font-mono text-[10px] tabular-nums text-[var(--luma-muted)]">
        {formatPlaybackTime(duration)}
      </span>
    </div>
  );
}

export function StudioPlayerBar({
  current,
  playing,
  trackLoading,
  playerRecovery,
  playerError,
  isLiked,
  isDownloaded,
  networkOnline,
  backendReady,
  lyricsFocus,
  queueOpen,
  queueCount,
  canStepForward,
  nextTrackLoading,
  shuffleEnabled,
  repeatEnabled,
  djMode,
  djTransitioning,
  volume,
  playbackClock,
  timelineDuration,
  visualizerMode,
  visualizerGain,
  visualizerBands,
  visualizerProfiles,
  onOpenNowPlaying,
  onTogglePlayback,
  onStepTrack,
  onToggleLike,
  onOpenLyrics,
  onToggleDownload,
  onOpenQueue,
  onToggleShuffle,
  onToggleRepeat,
  onToggleDjMode,
  onPreviewPosition,
  onSeekPosition,
  onVolumeChange,
  onOpenVisualizer,
  onCycleVisualizerMode,
}: StudioPlayerBarProps) {
  return (
    <>
      {/* Console Audio Bar (Mobile 60px mini-player / Desktop 76px 3-zone bar) */}
      <footer
        aria-label="Audio playback bar"
        className="relative z-20 grid h-[60px] lg:h-[76px] shrink-0 grid-cols-[minmax(0,1fr)_auto] lg:grid-cols-[minmax(0,1fr)_minmax(280px,1.2fr)_minmax(0,1fr)] items-center gap-2.5 lg:gap-4 border-t border-[var(--luma-border)] bg-[var(--luma-canvas)] px-3 sm:px-5 lg:px-6"
      >
        <MobileTopProgress clock={playbackClock} duration={timelineDuration} />

        {/* Left Zone: Artwork + Track Meta + Quick Actions */}
        <div className="flex min-w-0 items-center gap-2.5 sm:gap-3">
          <button
            type="button"
            onClick={onOpenNowPlaying}
            aria-label={`Open ${current.title}`}
            className="h-10 w-10 lg:h-12 lg:w-12 shrink-0 overflow-hidden rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)]"
          >
            <TrackArtwork
              key={current.videoId}
              cover={current.cover}
              videoId={current.videoId}
              alt=""
              width={48}
              height={48}
              className="h-full w-full object-cover"
            />
          </button>

          <button
            type="button"
            onClick={onOpenNowPlaying}
            className="min-w-0 flex-1 text-left"
          >
            <strong className="block truncate text-[13px] lg:text-sm font-semibold text-[var(--luma-ink)]">
              {current.title}
            </strong>
            <span role="status" title={playerError || undefined} className="block truncate text-[11px] lg:text-xs text-[var(--luma-muted)]">
              {playerRecovery
                ? "Recovering audio…"
                : trackLoading
                ? "Preparing audio…"
                : playerError ? "Retry audio" : current.artist}
            </span>
          </button>

          {(visualizerMode === "spectrum" || visualizerMode === "horizon") && (
            <div className="hidden xl:flex shrink-0">
              <MiniSpectrum
                bands={visualizerBands}
                bandProfiles={visualizerProfiles}
                mode={visualizerMode}
                playing={playing}
                gain={visualizerGain}
              />
            </div>
          )}

          <div className="flex shrink-0 items-center gap-0.5 sm:gap-1">
            <HapticButton
              feedback="heart"
              onClick={onToggleLike}
              aria-label={isLiked ? "Unlike current track" : "Like current track"}
              aria-pressed={isLiked}
              className={`flex h-8.5 w-8.5 items-center justify-center rounded-[6px] transition-colors ${
                isLiked
                  ? "text-[var(--luma-pink)]"
                  : "text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
              }`}
            >
              <Heart size={16} fill={isLiked ? "currentColor" : "none"} />
            </HapticButton>

            <button
              type="button"
              onClick={onOpenLyrics}
              aria-label="Open lyrics"
              aria-pressed={lyricsFocus}
              className={`hidden md:flex h-8 w-8 items-center justify-center rounded-[6px] transition-colors ${
                lyricsFocus
                  ? "bg-[var(--luma-surface-hover)] text-[var(--luma-ink)]"
                  : "text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
              }`}
            >
              <Mic2 size={15} />
            </button>

            <button
              type="button"
              disabled={!networkOnline && !isDownloaded}
              onClick={onToggleDownload}
              aria-label={
                isDownloaded
                  ? "Remove current download"
                  : "Save current track offline"
              }
              aria-pressed={isDownloaded}
              className={`hidden xl:flex h-8 w-8 items-center justify-center rounded-[6px] transition-colors disabled:opacity-40 ${
                isDownloaded
                  ? "bg-[var(--luma-surface-hover)] text-[var(--luma-ink)]"
                  : "text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
              }`}
            >
              <Download size={15} />
            </button>

            {/* Mobile Queue Trigger */}
            <button
              type="button"
              onClick={onOpenQueue}
              aria-label={`Open queue (${queueCount} songs)`}
              className="relative flex lg:hidden h-8.5 w-8.5 items-center justify-center rounded-[6px] text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
            >
              <ListMusic size={16} />
              {queueCount > 0 && (
                <span className="absolute -right-0.5 -top-0.5 font-mono text-[9px] font-bold text-[var(--luma-ink)]">
                  {queueCount > 99 ? "99" : queueCount}
                </span>
              )}
            </button>
          </div>
        </div>

        {/* Center Zone: Transport Controls + Desktop Timeline */}
        <div className="flex flex-col items-end lg:items-center justify-center gap-1">
          <div className="flex items-center gap-1.5 sm:gap-2.5">
            <Tooltip>
              <TooltipTrigger asChild>
                <button
                  type="button"
                  onClick={onToggleShuffle}
                  aria-label="Shuffle"
                  aria-pressed={shuffleEnabled}
                  className={`hidden lg:flex h-7.5 w-7.5 items-center justify-center rounded-[6px] transition-colors ${
                    shuffleEnabled
                      ? "bg-[var(--luma-surface-hover)] text-[var(--luma-ink)]"
                      : "text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
                  }`}
                >
                  <Shuffle size={14} />
                </button>
              </TooltipTrigger>
              <TooltipContent>Shuffle</TooltipContent>
            </Tooltip>

            <button
              type="button"
              aria-label="Previous track"
              onClick={() => onStepTrack(-1)}
              className="hidden sm:flex h-8 w-8 items-center justify-center rounded-[6px] text-[var(--luma-ink)]/85 transition-colors hover:text-[var(--luma-ink)]"
            >
              <SkipBack size={16} fill="currentColor" />
            </button>

            <HapticButton
              feedback="play"
              aria-label={playing || trackLoading || playerRecovery ? "Pause" : playerError ? "Retry audio" : "Play"}
              aria-pressed={playing}
              onClick={onTogglePlayback}
              className="flex h-9.5 w-9.5 shrink-0 items-center justify-center rounded-full bg-[var(--luma-lime)] text-[var(--luma-lime-ink)] transition-transform duration-150 hover:scale-[1.03]"
            >
              {playing || trackLoading || playerRecovery ? (
                <Pause size={16} fill="currentColor" />
              ) : (
                <Play size={16} fill="currentColor" className="translate-x-[0.5px]" />
              )}
            </HapticButton>

            <button
              type="button"
              aria-label={canStepForward ? "Next track" : nextTrackLoading ? "Finding songs" : "Next track unavailable"}
              title={canStepForward ? "Next track" : nextTrackLoading ? "Finding songs…" : "No songs coming up"}
              disabled={!canStepForward}
              onClick={() => onStepTrack(1)}
              className="hidden sm:flex h-8 w-8 items-center justify-center rounded-[6px] text-[var(--luma-ink)]/85 transition-colors hover:text-[var(--luma-ink)] disabled:cursor-not-allowed disabled:opacity-40"
            >
              <SkipForward size={16} fill="currentColor" />
            </button>

            <Tooltip>
              <TooltipTrigger asChild>
                <button
                  type="button"
                  onClick={onToggleDjMode}
                  aria-label="DJ mix crossfade"
                  aria-pressed={djMode}
                  className={`hidden lg:flex h-7.5 w-7.5 items-center justify-center rounded-[6px] transition-colors ${
                    djMode
                      ? "bg-[var(--luma-surface-hover)] text-[var(--luma-ink)]"
                      : "text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
                  }`}
                >
                  <Radio size={14} />
                </button>
              </TooltipTrigger>
              <TooltipContent>
                {djTransitioning
                  ? "Mixing into next track"
                  : djMode
                  ? "DJ mix on · 5s crossfade"
                  : "DJ mix · 5s crossfade"}
              </TooltipContent>
            </Tooltip>

            <Tooltip>
              <TooltipTrigger asChild>
                <button
                  type="button"
                  onClick={onToggleRepeat}
                  aria-label="Repeat"
                  aria-pressed={repeatEnabled}
                  className={`hidden lg:flex h-7.5 w-7.5 items-center justify-center rounded-[6px] transition-colors ${
                    repeatEnabled
                      ? "bg-[var(--luma-surface-hover)] text-[var(--luma-ink)]"
                      : "text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
                  }`}
                >
                  <Repeat2 size={15} />
                </button>
              </TooltipTrigger>
              <TooltipContent>Repeat</TooltipContent>
            </Tooltip>
          </div>

          <div className="hidden lg:flex w-full justify-center">
            <DesktopFooterScrubber
              clock={playbackClock}
              duration={timelineDuration}
              onPreview={onPreviewPosition}
              onSeek={onSeekPosition}
            />
          </div>
        </div>

        {/* Right Zone: Volume + Visualizer + Queue (Desktop) */}
        <div className="hidden lg:flex items-center justify-end gap-2.5">
          <span
            title={backendReady ? "Audio service online" : "Audio service offline"}
            className={`h-2 w-2 rounded-full ${
              backendReady ? "bg-[var(--luma-ink)]" : "bg-[var(--luma-muted)]/40"
            }`}
          />
          <Volume2 size={15} className="shrink-0 text-[var(--luma-muted)]" />
          <div className="w-24">
            <Slider
              value={[volume]}
              onValueChange={(val) => onVolumeChange(val[0])}
              aria-label="Volume"
            />
          </div>

          <button
            type="button"
            onClick={onCycleVisualizerMode}
            aria-label={`Visualizer mode: ${visualizerMode}. Cycle mode`}
            title={`Visualizer: ${visualizerMode}`}
            className="flex h-8 w-8 items-center justify-center rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
          >
            <AudioLines size={14} />
          </button>

          <button
            type="button"
            onClick={onOpenVisualizer}
            aria-label="Open fullscreen visualizer"
            title="Fullscreen visualizer"
            className="flex h-8 w-8 items-center justify-center rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
          >
            <Maximize2 size={14} />
          </button>

          <button
            type="button"
            onClick={onOpenQueue}
            aria-haspopup="dialog"
            aria-expanded={queueOpen}
            className={`inline-flex h-8 items-center gap-1.5 rounded-[6px] border px-2.5 text-xs font-medium transition-colors ${
              queueOpen
                ? "border-[var(--luma-ink)]/35 bg-[var(--luma-surface-hover)] text-[var(--luma-ink)]"
                : "border-[var(--luma-border)] bg-[var(--luma-surface)] text-[var(--luma-ink)] hover:bg-[var(--luma-surface-hover)]"
            }`}
          >
            <ListMusic size={14} />
            <span>Queue</span>
            {queueCount > 0 && (
              <span className="font-mono text-[10px] tabular-nums text-[var(--luma-muted)]">
                {queueCount}
              </span>
            )}
          </button>
        </div>
      </footer>

    </>
  );
}
