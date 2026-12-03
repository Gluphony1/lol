"use client";

import { useEffect, useRef, useState } from "react";
import {
  AudioLines,
  ChevronLeft,
  ChevronRight,
  Clock3,
  Compass,
  Disc3,
  Heart,
  Maximize2,
  Mic2,
  Pause,
  Play,
  Radio,
  RefreshCw,
  Shuffle,
  SkipForward,
  SlidersHorizontal,
  UsersRound,
  X,
} from "lucide-react";
import { motion } from "motion/react";
import { HapticButton } from "@/components/luma/haptic-button";
import {
  MiniSpectrum,
  RadialVisualizerBars,
  VisualizerModeSelector,
  type VisualizerGain,
  type VisualizerMode,
} from "@/components/luma/frequency-visualizer";
import {
  formatPlaybackTime,
  usePlaybackPosition,
  type PlaybackClock,
} from "@/components/luma/playback-clock";
import { TrackArtwork } from "@/components/luma/track-artwork";
import type { MoodCategory, Track } from "@/features/music/domain/models";
import type { FrequencyBandProfile } from "@/features/music/lib/visualizer";
import type { AppView } from "@/features/music/lib/app-route";

export interface StudioDashboardMix {
  id: "forgotten" | "most-played" | "discovery";
  eyebrow: string;
  title: string;
  description: string;
  accent: "amber" | "lime" | "violet";
  tracks: Track[];
}

export interface StudioDashboardAlbum {
  id: string;
  title: string;
  artist: string;
  coverUrl?: string;
  videoId?: string;
  year?: string;
  trackCount?: number;
}

export interface StudioPopularArtist {
  name: string;
  track: Track;
  plays?: number;
}

export interface StudioBrowseViewProps {
  viewerName: string;
  current: Track;
  playing: boolean;
  isCurrentLiked: boolean;
  playbackClock: PlaybackClock;
  timelineDuration: number;
  volume: number;
  visualizerMode: VisualizerMode;
  visualizerGain: VisualizerGain;
  visualizerBands: number[];
  visualizerProfiles: FrequencyBandProfile[];
  likedCount: number;
  recentCount: number;
  topArtist: string;
  unreadCommunityCount: number;
  recommendationsLoading: boolean;
  moreRecommendationsLoading: boolean;
  canLoadMoreSuggestions: boolean;
  suggestedTracks: Track[];
  suggestionLimit: number;
  recentTracks: Track[];
  dashboardMixes: StudioDashboardMix[];
  activeMixId: string | null;
  dashboardAlbums: StudioDashboardAlbum[];
  moodCategories: MoodCategory[];
  moodCategoriesLoading: boolean;
  selectedMoodCategory: MoodCategory | null;
  moodTracks: Track[];
  moodLoading: boolean;
  moodError: string;
  popularArtists: StudioPopularArtist[];
  targetBpm: number;
  liveMixTracks: Track[];
  onSetVisualizerMode: (mode: VisualizerMode) => void;
  onTogglePlayback: () => void;
  onToggleLike: (track: Track) => void;
  onStepTrack: (delta: number) => void;
  onOpenLyrics: () => void;
  onOpenVisualizer: () => void;
  onPreviewPosition: (pos: number) => void;
  onSeekPosition: (pos: number) => void;
  onRefreshFeed: () => void;
  onPlayShuffle: () => void;
  onNavigate: (view: AppView) => void;
  onSelectTrack: (track: Track) => void;
  onLoadMoreSuggestions: () => void;
  onToggleMix: (mixId: StudioDashboardMix["id"]) => void;
  onCloseMix: () => void;
  onPlayMix: (mix: StudioDashboardMix, index?: number) => void;
  onSelectMoodCategory: (category: MoodCategory) => void;
  onStartRadio: (seed: Track) => void;
  onOpenAlbumById: (albumId: string) => void;
  onOpenArtist: (artistName: string) => void;
  onTargetBpmChange: (bpm: number) => void;
}

function getGreeting(): string {
  const hour = new Date().getHours();
  if (hour < 12) return "Good morning";
  if (hour < 18) return "Good afternoon";
  return "Good evening";
}

function HeroScrubber({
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
  const position = usePlaybackPosition(clock);
  const safeMax = Math.max(1, duration || 0);
  const ratio = duration > 0 ? Math.min(1, Math.max(0, position / safeMax)) : 0;

  return (
    <div className="flex w-full items-center gap-3">
      <span className="w-9 font-mono text-[11px] tabular-nums text-[var(--luma-muted)]">
        {formatPlaybackTime(position)}
      </span>
      <div className="group relative flex h-5 flex-1 items-center">
        <div className="h-[3px] w-full overflow-hidden rounded-[2px] bg-[var(--luma-border)]">
          <div
            className="h-full bg-[var(--luma-lime)] transition-[width] duration-100"
            style={{ width: `${ratio * 100}%` }}
          />
        </div>
        <input
          type="range"
          min={0}
          max={safeMax}
          step={0.1}
          value={Math.min(position, safeMax)}
          onChange={(e) => onPreview(Number(e.target.value))}
          onMouseUp={(e) => onSeek(Number((e.target as HTMLInputElement).value))}
          onTouchEnd={(e) => onSeek(Number((e.target as HTMLInputElement).value))}
          onKeyUp={(e) => onSeek(Number((e.target as HTMLInputElement).value))}
          aria-label="Seek track position"
          className="absolute inset-0 h-full w-full cursor-pointer opacity-0"
        />
      </div>
      <span className="w-9 text-right font-mono text-[11px] tabular-nums text-[var(--luma-muted)]">
        {formatPlaybackTime(duration)}
      </span>
    </div>
  );
}

export function StudioBrowseView({
  viewerName,
  current,
  playing,
  isCurrentLiked,
  playbackClock,
  timelineDuration,
  volume,
  visualizerMode,
  visualizerGain,
  visualizerBands,
  visualizerProfiles,
  likedCount,
  recentCount,
  topArtist,
  unreadCommunityCount,
  recommendationsLoading,
  moreRecommendationsLoading,
  canLoadMoreSuggestions,
  suggestedTracks,
  suggestionLimit,
  recentTracks,
  dashboardMixes,
  activeMixId,
  dashboardAlbums,
  moodCategories,
  moodCategoriesLoading,
  selectedMoodCategory,
  moodTracks,
  moodLoading,
  moodError,
  popularArtists,
  targetBpm,
  liveMixTracks,
  onSetVisualizerMode,
  onTogglePlayback,
  onToggleLike,
  onStepTrack,
  onOpenLyrics,
  onOpenVisualizer,
  onPreviewPosition,
  onSeekPosition,
  onRefreshFeed,
  onPlayShuffle,
  onNavigate,
  onSelectTrack,
  onLoadMoreSuggestions,
  onToggleMix,
  onCloseMix,
  onPlayMix,
  onSelectMoodCategory,
  onStartRadio,
  onOpenAlbumById,
  onOpenArtist,
  onTargetBpmChange,
}: StudioBrowseViewProps) {
  const moodRailRef = useRef<HTMLDivElement | null>(null);
  const [greeting, setGreeting] = useState("Welcome");
  useEffect(() => {
    setGreeting(getGreeting());
  }, []);
  const selectedMix = dashboardMixes.find((mix) => mix.id === activeMixId) || null;

  const scrollMoods = (dir: -1 | 1) => {
    moodRailRef.current?.scrollBy({ left: dir * 260, behavior: "smooth" });
  };

  return (
    <div className="space-y-9 pb-6">
      {/* 1. Studio Greeting + Quick Command Strip */}
      <section aria-label="Featured playback" className="space-y-4">
        <header className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
          <div>
            <p className="font-mono text-[10px] uppercase tracking-[0.14em] text-[var(--luma-muted)]">
              LUMA AUDIO CONSOLE
            </p>
            <h1 className="mt-0.5 font-display text-2xl sm:text-3xl font-bold tracking-tight text-[var(--luma-ink)]">
              {greeting}, {viewerName || "Listener"}
            </h1>
          </div>

          <div className="grid grid-cols-2 sm:flex sm:items-center gap-2">
            <button
              type="button"
              onClick={() => onNavigate("Albums")}
              className="inline-flex h-9 items-center justify-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-3 text-xs font-medium text-[var(--luma-ink)] transition-colors hover:bg-[var(--luma-surface-hover)]"
            >
              <Disc3 size={13} className="shrink-0 text-[var(--luma-muted)]" />
              <span>New releases</span>
            </button>
            <button
              type="button"
              onClick={onRefreshFeed}
              className="inline-flex h-9 items-center justify-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-3 text-xs font-medium text-[var(--luma-ink)] transition-colors hover:bg-[var(--luma-surface-hover)]"
            >
              <RefreshCw size={13} className="shrink-0 text-[var(--luma-muted)]" />
              <span>Refresh mix</span>
            </button>
            <button
              type="button"
              onClick={onPlayShuffle}
              className="col-span-2 sm:col-span-1 inline-flex h-9 items-center justify-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-3.5 text-xs font-semibold text-[var(--luma-ink)] transition-colors hover:bg-[var(--luma-surface-hover)]"
            >
              <Shuffle size={13} className="shrink-0 text-[var(--luma-muted)]" />
              <span>Shuffle play</span>
            </button>
          </div>
        </header>

        {/* Continue Listening Console Card (flat architectural surface, 1px border, <=8px radius) */}
        <div className="rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] p-4 sm:p-6">
          <div className="grid grid-cols-1 gap-5 lg:grid-cols-[minmax(0,1fr)_220px] lg:items-center">
            <div className="flex flex-col gap-4 sm:flex-row sm:items-center sm:gap-5">
              {/* Cover Stage */}
              <div className="flex items-center gap-4 sm:block">
                <button
                  type="button"
                  onClick={onOpenLyrics}
                  aria-label={`Open ${current.title}`}
                  className="relative h-20 w-20 sm:h-32 sm:w-32 shrink-0 overflow-hidden rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-canvas)]"
                >
                  {visualizerMode === "radial" && (
                    <RadialVisualizerBars
                      clock={playbackClock}
                      track={current}
                      duration={timelineDuration}
                      volume={volume}
                      gain={visualizerGain}
                      playing={playing}
                      count={20}
                      className="luma-orbital-bars"
                      minHeight={6}
                      maxHeight={22}
                    />
                  )}
                  <TrackArtwork
                    key={current.videoId}
                    cover={current.cover}
                    videoId={current.videoId}
                    alt={`${current.title} cover`}
                    width={240}
                    height={240}
                    priority
                    className="h-full w-full object-cover"
                  />
                </button>

                {/* Mobile Title Beside Artwork */}
                <div className="min-w-0 flex-1 sm:hidden">
                  <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-[var(--luma-muted)]">
                    Continue listening
                  </span>
                  <h2 className="mt-0.5 font-display text-lg font-bold leading-snug tracking-tight text-[var(--luma-ink)]">
                    {current.title}
                  </h2>
                  <button
                    type="button"
                    onClick={() => onOpenArtist(current.artist)}
                    className="mt-0.5 text-left text-xs font-medium text-[var(--luma-muted)] hover:text-[var(--luma-ink)] hover:underline"
                  >
                    {current.artist}
                  </button>
                </div>
              </div>

              {/* Controls + Timeline */}
              <div className="min-w-0 flex-1 space-y-3.5">
                <div className="hidden sm:block">
                  <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-[var(--luma-muted)]">
                    Continue listening
                  </span>
                  <h2 className="mt-0.5 font-display text-2xl font-bold leading-tight tracking-tight text-[var(--luma-ink)]">
                    {current.title}
                  </h2>
                  <div className="mt-1 flex flex-wrap items-center gap-x-2 text-xs text-[var(--luma-muted)]">
                    <button
                      type="button"
                      onClick={() => onOpenArtist(current.artist)}
                      className="font-medium text-[var(--luma-ink)] hover:underline"
                    >
                      {current.artist}
                    </button>
                    {current.album && (
                      <>
                        <span aria-hidden="true">·</span>
                        <span>{current.album}</span>
                      </>
                    )}
                  </div>
                </div>

                <div className="flex flex-wrap items-center gap-2">
                  <HapticButton
                    feedback="play"
                    onClick={onTogglePlayback}
                    className="inline-flex h-9 flex-1 sm:flex-initial items-center justify-center gap-2 rounded-[6px] bg-[var(--luma-lime)] px-4 text-xs font-semibold text-[var(--luma-lime-ink)] transition-opacity hover:opacity-95"
                  >
                    {playing ? (
                      <>
                        <Pause size={14} fill="currentColor" />
                        <span>Pause</span>
                      </>
                    ) : (
                      <>
                        <Play size={14} fill="currentColor" />
                        <span>Play</span>
                      </>
                    )}
                  </HapticButton>

                  <HapticButton
                    feedback="heart"
                    aria-label={isCurrentLiked ? "Unlike current song" : "Like current song"}
                    aria-pressed={isCurrentLiked}
                    onClick={() => onToggleLike(current)}
                    className={`flex h-9 w-9 items-center justify-center rounded-[6px] border transition-colors ${
                      isCurrentLiked
                        ? "border-[var(--luma-border)] bg-[var(--luma-surface-hover)] text-[var(--luma-pink)]"
                        : "border-[var(--luma-border)] bg-[var(--luma-canvas)] text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
                    }`}
                  >
                    <Heart size={15} fill={isCurrentLiked ? "currentColor" : "none"} />
                  </HapticButton>

                  <button
                    type="button"
                    aria-label="Play next song"
                    onClick={() => onStepTrack(1)}
                    className="flex h-9 w-9 items-center justify-center rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] text-[var(--luma-muted)] transition-colors hover:text-[var(--luma-ink)]"
                  >
                    <SkipForward size={15} fill="currentColor" />
                  </button>

                  <button
                    type="button"
                    aria-label="Open lyrics"
                    onClick={onOpenLyrics}
                    className="inline-flex h-9 items-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] px-3 text-xs font-medium text-[var(--luma-muted)] transition-colors hover:text-[var(--luma-ink)]"
                  >
                    <Mic2 size={14} />
                    <span className="hidden sm:inline">Lyrics</span>
                  </button>

                  <button
                    type="button"
                    aria-label="Open fullscreen visualizer"
                    onClick={onOpenVisualizer}
                    className="flex h-9 w-9 items-center justify-center rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] text-[var(--luma-muted)] transition-colors hover:text-[var(--luma-ink)]"
                  >
                    <Maximize2 size={14} />
                  </button>

                  <div className="hidden md:block">
                    <VisualizerModeSelector
                      mode={visualizerMode}
                      onChange={onSetVisualizerMode}
                      compact
                    />
                  </div>
                </div>

                <div className="space-y-2">
                  <HeroScrubber
                    clock={playbackClock}
                    duration={timelineDuration}
                    onPreview={onPreviewPosition}
                    onSeek={onSeekPosition}
                  />
                  {(visualizerMode === "spectrum" || visualizerMode === "horizon") && (
                    <div className="flex w-full">
                      <MiniSpectrum
                        bands={visualizerBands}
                        bandProfiles={visualizerProfiles}
                        mode={visualizerMode}
                        barCount={visualizerMode === "horizon" ? 24 : 16}
                        playing={playing}
                        mirrored={visualizerMode === "horizon"}
                        fullWidth
                        dashboardPreview={visualizerMode === "horizon"}
                        gain={visualizerGain}
                      />
                    </div>
                  )}
                </div>
              </div>
            </div>

            {/* Right / Bottom Stats Summary */}
            <div className="grid grid-cols-3 lg:grid-cols-1 gap-2 border-t lg:border-t-0 lg:border-l border-[var(--luma-border)] pt-3.5 lg:pt-0 lg:pl-5">
              <button
                type="button"
                onClick={() => onNavigate("Favorite Songs")}
                className="rounded-[6px] p-2 text-left transition-colors hover:bg-[var(--luma-surface-hover)]"
              >
                <strong className="block font-mono text-sm font-bold tabular-nums text-[var(--luma-ink)]">
                  {likedCount}
                </strong>
                <span className="block text-[11px] text-[var(--luma-muted)]">
                  Liked songs
                </span>
              </button>
              <button
                type="button"
                onClick={() => onNavigate("Recently Played")}
                className="rounded-[6px] p-2 text-left transition-colors hover:bg-[var(--luma-surface-hover)]"
              >
                <strong className="block font-mono text-sm font-bold tabular-nums text-[var(--luma-ink)]">
                  {recentCount}
                </strong>
                <span className="block text-[11px] text-[var(--luma-muted)]">
                  Recently played
                </span>
              </button>
              <button
                type="button"
                disabled={!topArtist}
                onClick={() => topArtist && onOpenArtist(topArtist)}
                className="rounded-[6px] p-2 text-left transition-colors hover:bg-[var(--luma-surface-hover)] disabled:opacity-60"
              >
                <strong className="block text-xs font-semibold leading-snug text-[var(--luma-ink)]">
                  {topArtist || "—"}
                </strong>
                <span className="block text-[11px] text-[var(--luma-muted)]">
                  Top artist
                </span>
              </button>
            </div>
          </div>
        </div>
      </section>

      {/* 2. Personalized 2x2 Collage Mix Cards (Back in Rotation, Heavy Rotation, Discovery) */}
      <section aria-label="Personalized mixes" className="space-y-4">
        <div className="flex items-end justify-between gap-4">
          <div>
            <h2 className="font-display text-lg sm:text-xl font-bold tracking-tight text-[var(--luma-ink)]">
              Your rotation mixes
            </h2>
            <p className="text-xs text-[var(--luma-muted)]">
              Curated automatically from your listening history and catalog signals.
            </p>
          </div>
          <button
            type="button"
            onClick={() => onNavigate("Community playlists")}
            className="shrink-0 inline-flex items-center gap-1.5 text-xs font-medium text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
          >
            <UsersRound size={13} />
            <span>Community</span>
            {unreadCommunityCount > 0 && (
              <span className="rounded-[4px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-1.5 py-0.5 font-mono text-[10px] text-[var(--luma-ink)]">
                {unreadCommunityCount}
              </span>
            )}
          </button>
        </div>

        <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
          {dashboardMixes.map((mix) => {
            const MixIcon =
              mix.id === "forgotten"
                ? Clock3
                : mix.id === "most-played"
                ? Disc3
                : Compass;
            const collageTracks = mix.tracks.slice(0, 4);
            const isOpen = activeMixId === mix.id;

            return (
              <article
                key={mix.id}
                className={`flex flex-col justify-between rounded-[8px] border p-4 transition-colors ${
                  isOpen
                    ? "border-[var(--luma-ink)]/30 bg-[var(--luma-surface-hover)]"
                    : "border-[var(--luma-border)] bg-[var(--luma-surface)] hover:bg-[var(--luma-surface-hover)]"
                }`}
              >
                <div className="space-y-3.5">
                  {/* 2x2 Collage Artwork */}
                  <button
                    type="button"
                    onClick={() =>
                      mix.tracks.length ? onPlayMix(mix) : onToggleMix(mix.id)
                    }
                    aria-label={`Play ${mix.title}`}
                    className="group relative aspect-[16/10] w-full overflow-hidden rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-canvas)]"
                  >
                    {collageTracks.length >= 4 ? (
                      <div className="grid h-full w-full grid-cols-2 grid-rows-2">
                        {collageTracks.map((t, idx) => (
                          <TrackArtwork
                            key={`${mix.id}-${t.videoId}-${idx}`}
                            cover={t.cover}
                            videoId={t.videoId}
                            alt=""
                            width={180}
                            height={180}
                            className="h-full w-full object-cover"
                          />
                        ))}
                      </div>
                    ) : collageTracks[0] ? (
                      <TrackArtwork
                        cover={collageTracks[0].cover}
                        videoId={collageTracks[0].videoId}
                        alt=""
                        width={320}
                        height={200}
                        className="h-full w-full object-cover"
                      />
                    ) : (
                      <div className="flex h-full w-full items-center justify-center text-[var(--luma-muted)]">
                        <MixIcon size={26} />
                      </div>
                    )}
                    {mix.tracks.length > 0 && (
                      <span className="absolute bottom-2.5 right-2.5 flex h-9 w-9 items-center justify-center rounded-full bg-[var(--luma-ink)] text-[var(--luma-canvas)] opacity-95 transition-transform duration-150 group-hover:scale-105">
                        <Play size={14} fill="currentColor" className="translate-x-[0.5px]" />
                      </span>
                    )}
                  </button>

                  <div>
                    <p className="font-mono text-[10px] uppercase tracking-[0.12em] text-[var(--luma-muted)]">
                      {mix.eyebrow}
                    </p>
                    <h3 className="mt-0.5 font-display text-base font-bold text-[var(--luma-ink)]">
                      {mix.title}
                    </h3>
                    <p className="mt-1 text-xs leading-relaxed text-[var(--luma-muted)]">
                      {mix.description}
                    </p>
                  </div>
                </div>

                <div className="mt-4 flex items-center justify-between border-t border-[var(--luma-border)] pt-3 text-xs">
                  <span className="font-mono text-[11px] text-[var(--luma-muted)]">
                    {mix.tracks.length} {mix.tracks.length === 1 ? "track" : "tracks"}
                  </span>
                  <div className="flex items-center gap-2">
                    <button
                      type="button"
                      onClick={() => onToggleMix(mix.id)}
                      className="rounded-[5px] px-2 py-1 font-medium text-[var(--luma-muted)] hover:bg-[var(--luma-canvas)] hover:text-[var(--luma-ink)]"
                    >
                      {isOpen ? "Hide list" : "Inspect"}
                    </button>
                    <button
                      type="button"
                      disabled={!mix.tracks.length}
                      onClick={() => onPlayMix(mix)}
                      className="inline-flex items-center gap-1 rounded-[5px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] px-2.5 py-1 font-semibold text-[var(--luma-ink)] hover:bg-[var(--luma-surface)] disabled:opacity-40"
                    >
                      <Play size={11} fill="currentColor" />
                      <span>Play</span>
                    </button>
                  </div>
                </div>
              </article>
            );
          })}
        </div>

        {/* Expanded Mix Drawer */}
        {selectedMix && (
          <div className="rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] p-4">
            <div className="flex items-center justify-between gap-3 border-b border-[var(--luma-border)] pb-3">
              <div>
                <p className="font-mono text-[10px] uppercase tracking-wider text-[var(--luma-muted)]">
                  {selectedMix.eyebrow}
                </p>
                <h3 className="font-display text-base font-bold text-[var(--luma-ink)]">
                  {selectedMix.title}
                </h3>
              </div>
              <div className="flex items-center gap-2">
                <button
                  type="button"
                  disabled={!selectedMix.tracks.length}
                  onClick={() => onPlayMix(selectedMix)}
                  className="inline-flex h-8 items-center gap-1.5 rounded-[6px] bg-[var(--luma-lime)] px-3 text-xs font-semibold text-[var(--luma-lime-ink)] disabled:opacity-40"
                >
                  <Play size={12} fill="currentColor" />
                  <span>Play all</span>
                </button>
                <button
                  type="button"
                  onClick={onCloseMix}
                  aria-label="Close mix tracklist"
                  className="flex h-8 w-8 items-center justify-center rounded-[6px] border border-[var(--luma-border)] text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
                >
                  <X size={14} />
                </button>
              </div>
            </div>

            {selectedMix.tracks.length > 0 ? (
              <div className="mt-2 divide-y divide-[var(--luma-border)]">
                {selectedMix.tracks.slice(0, 12).map((track, idx) => (
                  <button
                    key={`${selectedMix.id}-${track.videoId}`}
                    type="button"
                    onClick={() => onPlayMix(selectedMix, idx)}
                    className="flex w-full items-center gap-3 py-2 text-left transition-colors hover:bg-[var(--luma-surface-hover)] px-2 rounded-[5px]"
                  >
                    <span className="w-6 font-mono text-[11px] tabular-nums text-[var(--luma-muted)]">
                      {String(idx + 1).padStart(2, "0")}
                    </span>
                    <TrackArtwork
                      cover={track.cover}
                      videoId={track.videoId}
                      alt=""
                      width={38}
                      height={38}
                      className="h-9 w-9 shrink-0 rounded-[5px] object-cover"
                    />
                    <span className="min-w-0 flex-1">
                      <strong className="block text-xs font-semibold text-[var(--luma-ink)]">
                        {track.title}
                      </strong>
                      <small className="block text-[11px] text-[var(--luma-muted)]">
                        {track.artist}
                      </small>
                    </span>
                    <Play size={13} className="shrink-0 text-[var(--luma-muted)]" />
                  </button>
                ))}
              </div>
            ) : (
              <p className="py-6 text-center text-xs text-[var(--luma-muted)]">
                Play a few songs on LUMA and this mix will populate automatically.
              </p>
            )}
          </div>
        )}
      </section>

      {/* 3. Moods & Genres Strip + Start Station (matching AI Studio design) */}
      {(moodCategoriesLoading || moodCategories.length > 0) && (
        <section aria-label="Moods and genres" className="space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-3 border-b border-[var(--luma-border)] pb-2.5">
            <div
              ref={moodRailRef}
              role="tablist"
              aria-label="Music moods"
              className="luma-scroll flex items-center gap-5 overflow-x-auto"
            >
              {moodCategories.map((cat) => {
                const active = selectedMoodCategory?.id === cat.id;
                return (
                  <button
                    key={cat.id}
                    type="button"
                    role="tab"
                    aria-selected={active}
                    onClick={() => onSelectMoodCategory(cat)}
                    className={`relative pb-2.5 -mb-[11px] text-xs sm:text-[13px] font-medium whitespace-nowrap shrink-0 transition-colors ${
                      active
                        ? "font-semibold text-[var(--luma-ink)]"
                        : "text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
                    }`}
                  >
                    {cat.title}
                    {active && (
                      <motion.span
                        layoutId="luma-studio-mood-indicator"
                        transition={{ duration: 0.15 }}
                        className="absolute bottom-0 left-0 right-0 h-[2px] bg-[var(--luma-ink)]"
                      />
                    )}
                  </button>
                );
              })}
            </div>

            <div className="flex items-center gap-1.5 shrink-0">
              <button
                type="button"
                disabled={!moodTracks[0]}
                onClick={() => moodTracks[0] && onStartRadio(moodTracks[0])}
                className="inline-flex h-8 items-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-3 text-xs font-medium text-[var(--luma-ink)] transition-colors hover:bg-[var(--luma-surface-hover)] disabled:opacity-40"
              >
                <Radio size={13} />
                <span>Start station</span>
              </button>
              <button
                type="button"
                onClick={() => scrollMoods(-1)}
                aria-label="Previous moods"
                className="hidden sm:flex h-8 w-8 items-center justify-center rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
              >
                <ChevronLeft size={14} />
              </button>
              <button
                type="button"
                onClick={() => scrollMoods(1)}
                aria-label="Next moods"
                className="hidden sm:flex h-8 w-8 items-center justify-center rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
              >
                <ChevronRight size={14} />
              </button>
            </div>
          </div>

          {moodLoading ? (
            <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-6 gap-3.5">
              {Array.from({ length: 6 }, (_, idx) => (
                <div
                  key={idx}
                  className="aspect-square rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] animate-pulse"
                />
              ))}
            </div>
          ) : moodError ? (
            <p className="text-xs text-[var(--luma-muted)]">{moodError}</p>
          ) : (
            moodTracks.length > 0 && (
              <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-6 gap-3.5">
                {moodTracks.slice(0, 6).map((track) => (
                  <button
                    key={`mood-${track.videoId}`}
                    type="button"
                    onClick={() => onSelectTrack(track)}
                    className="group text-left"
                  >
                    <div className="relative mb-2 aspect-square overflow-hidden rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)]">
                      <TrackArtwork
                        cover={track.cover}
                        videoId={track.videoId}
                        alt={track.title}
                        width={220}
                        height={220}
                        className="h-full w-full object-cover transition-transform duration-200 group-hover:scale-[1.03]"
                      />
                      <span className="absolute bottom-2 right-2 flex h-8 w-8 items-center justify-center rounded-full bg-[var(--luma-ink)] text-[var(--luma-canvas)] opacity-0 transition-opacity group-hover:opacity-100">
                        <Play size={13} fill="currentColor" className="translate-x-[0.5px]" />
                      </span>
                    </div>
                    <strong className="block line-clamp-2 text-xs font-semibold leading-snug text-[var(--luma-ink)]">
                      {track.title}
                    </strong>
                    <span className="mt-0.5 block truncate text-[11px] text-[var(--luma-muted)]">
                      {track.artist}
                    </span>
                  </button>
                ))}
              </div>
            )
          )}
        </section>
      )}

      {/* 4. Suggested Songs */}
      <section aria-label="Suggested songs" className="space-y-4">
        <div className="flex items-end justify-between gap-4">
          <div>
            <h2 className="font-display text-lg sm:text-xl font-bold tracking-tight text-[var(--luma-ink)]">
              Suggested songs
            </h2>
            <p className="text-xs text-[var(--luma-muted)]">
              {recommendationsLoading
                ? "Updating recommendations…"
                : `${suggestedTracks.length} tracks tailored to your session`}
            </p>
          </div>
          <button
            type="button"
            onClick={() => onNavigate("Songs")}
            className="shrink-0 text-xs font-medium text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
          >
            View all
          </button>
        </div>

        {suggestedTracks.length > 0 ? (
          <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-6 gap-3.5">
            {suggestedTracks.slice(0, suggestionLimit).map((track, index) => {
              const isActive = current.videoId === track.videoId;
              return (
                <HapticButton
                  key={`sug-${track.videoId}`}
                  feedback="play"
                  onClick={() => onSelectTrack(track)}
                  aria-label={`Play ${track.title} by ${track.artist}`}
                  className="group text-left"
                >
                  <div
                    className={`relative mb-2 aspect-square overflow-hidden rounded-[8px] border bg-[var(--luma-surface)] ${
                      isActive
                        ? "border-[var(--luma-ink)]/40"
                        : "border-[var(--luma-border)]"
                    }`}
                  >
                    <TrackArtwork
                      cover={track.cover}
                      videoId={track.videoId}
                      alt=""
                      width={200}
                      height={200}
                      className="h-full w-full object-cover transition-transform duration-200 group-hover:scale-[1.03]"
                    />
                    <span className="absolute left-2 top-2 rounded-[4px] bg-black/75 px-1.5 py-0.5 font-mono text-[10px] font-semibold text-white">
                      {String(index + 1).padStart(2, "0")}
                    </span>
                    <span
                      className={`absolute bottom-2 right-2 flex h-8 w-8 items-center justify-center rounded-full transition-opacity ${
                        isActive && playing
                          ? "bg-[var(--luma-lime)] text-[var(--luma-lime-ink)] opacity-100"
                          : "bg-[var(--luma-ink)] text-[var(--luma-canvas)] opacity-0 group-hover:opacity-100"
                      }`}
                    >
                      {isActive && playing ? (
                        <Pause size={13} fill="currentColor" />
                      ) : (
                        <Play size={13} fill="currentColor" className="translate-x-[0.5px]" />
                      )}
                    </span>
                  </div>
                  <strong className="block line-clamp-2 text-xs font-semibold leading-snug text-[var(--luma-ink)]">
                    {track.title}
                  </strong>
                  <small className="mt-0.5 block truncate text-[11px] text-[var(--luma-muted)]">
                    {track.artist}
                  </small>
                </HapticButton>
              );
            })}
          </div>
        ) : (
          <div className="rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] p-6 text-center text-xs text-[var(--luma-muted)]">
            {recommendationsLoading
              ? "Building recommendations from your listening…"
              : "Play a song to start shaping recommendations."}
          </div>
        )}

        {canLoadMoreSuggestions && (
          <div className="pt-1">
            <button
              type="button"
              disabled={moreRecommendationsLoading}
              onClick={onLoadMoreSuggestions}
              className="inline-flex h-9 items-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-4 text-xs font-medium text-[var(--luma-ink)] hover:bg-[var(--luma-surface-hover)] disabled:opacity-50"
            >
              <span>
                {moreRecommendationsLoading ? "Finding more songs…" : "Show more songs"}
              </span>
              <ChevronRight size={14} />
            </button>
          </div>
        )}
      </section>

      {/* 5. Recently Played Compact Grid + Recommended Albums */}
      {recentTracks.length > 0 && (
        <section aria-label="Recently played" className="space-y-3.5">
          <div className="flex items-center justify-between gap-4">
            <h2 className="font-display text-lg sm:text-xl font-bold tracking-tight text-[var(--luma-ink)]">
              Recently played
            </h2>
            <button
              type="button"
              onClick={() => onNavigate("Recently Played")}
              className="text-xs font-medium text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
            >
              Full history
            </button>
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-2.5">
            {recentTracks.slice(0, 6).map((track, idx) => {
              const isActive = current.videoId === track.videoId;
              return (
                <HapticButton
                  key={`rec-${track.videoId}`}
                  feedback="play"
                  onClick={() => onSelectTrack(track)}
                  className={`flex items-center gap-3 rounded-[8px] border p-2.5 text-left transition-colors ${
                    isActive
                      ? "border-[var(--luma-ink)]/35 bg-[var(--luma-surface-hover)]"
                      : "border-[var(--luma-border)] bg-[var(--luma-surface)] hover:bg-[var(--luma-surface-hover)]"
                  }`}
                >
                  <span className="w-5 font-mono text-[10px] tabular-nums text-[var(--luma-muted)]">
                    {String(idx + 1).padStart(2, "0")}
                  </span>
                  <TrackArtwork
                    cover={track.cover}
                    videoId={track.videoId}
                    alt=""
                    width={46}
                    height={46}
                    className="h-11 w-11 shrink-0 rounded-[5px] object-cover"
                  />
                  <span className="min-w-0 flex-1">
                    <strong className="block line-clamp-1 text-xs font-semibold text-[var(--luma-ink)]">
                      {track.title}
                    </strong>
                    <small className="block truncate text-[11px] text-[var(--luma-muted)]">
                      {track.artist}
                    </small>
                  </span>
                  <Play size={14} className="shrink-0 text-[var(--luma-muted)]" />
                </HapticButton>
              );
            })}
          </div>
        </section>
      )}

      {/* 6. Recommended Albums */}
      {dashboardAlbums.length > 0 && (
        <section aria-label="Recommended albums" className="space-y-4">
          <div className="flex items-center justify-between gap-4">
            <h2 className="font-display text-lg sm:text-xl font-bold tracking-tight text-[var(--luma-ink)]">
              Recommended albums
            </h2>
            <button
              type="button"
              onClick={() => onNavigate("Albums")}
              className="text-xs font-medium text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
            >
              See all
            </button>
          </div>

          <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-6 gap-3.5">
            {dashboardAlbums.slice(0, 6).map((album) => (
              <button
                key={album.id}
                type="button"
                onClick={() => onOpenAlbumById(album.id)}
                className="group text-left"
              >
                <div className="relative mb-2 aspect-square overflow-hidden rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)]">
                  <TrackArtwork
                    cover={album.coverUrl || ""}
                    videoId={album.videoId}
                    alt={album.title}
                    width={220}
                    height={220}
                    className="h-full w-full object-cover transition-transform duration-200 group-hover:scale-[1.03]"
                  />
                </div>
                <strong className="block line-clamp-2 text-xs font-semibold leading-snug text-[var(--luma-ink)]">
                  {album.title}
                </strong>
                <span className="mt-0.5 block truncate text-[11px] text-[var(--luma-muted)]">
                  {album.artist}
                  {album.year ? ` · ${album.year}` : ""}
                </span>
              </button>
            ))}
          </div>
        </section>
      )}

      {/* 7. Two-column Studio Discovery: Tempo Lab + Artists in Frequency */}
      <div className="grid grid-cols-1 xl:grid-cols-2 gap-5">
        {/* Live Mix Tempo Lab */}
        <section
          aria-label="Live Mix Lab"
          className="rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] p-4 sm:p-5 space-y-4"
        >
          <div className="flex items-start justify-between gap-3">
            <div>
              <p className="inline-flex items-center gap-1.5 font-mono text-[10px] uppercase tracking-[0.12em] text-[var(--luma-muted)]">
                <SlidersHorizontal size={12} />
                <span>Live Mix Lab</span>
              </p>
              <h2 className="mt-1 font-display text-base sm:text-lg font-bold text-[var(--luma-ink)]">
                Target tempo · {targetBpm} BPM
              </h2>
              <p className="text-xs text-[var(--luma-muted)]">
                Match tracks in your catalog to a steady pace.
              </p>
            </div>
            <button
              type="button"
              onClick={() => onNavigate("Radio")}
              className="shrink-0 inline-flex h-8 items-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] px-2.5 text-xs font-medium text-[var(--luma-ink)] hover:bg-[var(--luma-surface-hover)]"
            >
              <AudioLines size={13} />
              <span>Radio</span>
            </button>
          </div>

          <label className="flex items-center gap-3 font-mono text-[11px] text-[var(--luma-muted)]">
            <span>70</span>
            <input
              type="range"
              min={70}
              max={180}
              step={1}
              value={targetBpm}
              onChange={(e) => onTargetBpmChange(Number(e.target.value))}
              aria-label="Target tempo in beats per minute"
              className="h-1.5 flex-1 accent-[var(--luma-ink)] cursor-pointer"
            />
            <span>180</span>
          </label>

          {liveMixTracks.length > 0 && (
            <div className="divide-y divide-[var(--luma-border)]">
              {liveMixTracks.slice(0, 4).map((track) => (
                <HapticButton
                  key={`bpm-${track.videoId}`}
                  feedback="play"
                  onClick={() => onSelectTrack(track)}
                  className="flex w-full items-center gap-3 py-2 text-left transition-colors hover:bg-[var(--luma-surface-hover)] px-1.5 rounded-[5px]"
                >
                  <TrackArtwork
                    cover={track.cover}
                    videoId={track.videoId}
                    alt=""
                    width={38}
                    height={38}
                    className="h-9 w-9 shrink-0 rounded-[5px] object-cover"
                  />
                  <span className="min-w-0 flex-1">
                    <strong className="block truncate text-xs font-semibold text-[var(--luma-ink)]">
                      {track.title}
                    </strong>
                    <small className="block truncate text-[11px] text-[var(--luma-muted)]">
                      {track.artist}
                    </small>
                  </span>
                  <span className="shrink-0 font-mono text-[11px] tabular-nums text-[var(--luma-muted)]">
                    {track.bpmEstimated ? "~" : ""}
                    {track.bpm} BPM
                  </span>
                </HapticButton>
              ))}
            </div>
          )}
        </section>

        {/* Artists in Frequency */}
        <section
          aria-label="Artists in frequency"
          className="rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] p-4 sm:p-5 space-y-4"
        >
          <div className="flex items-center justify-between gap-3">
            <div>
              <p className="font-mono text-[10px] uppercase tracking-[0.12em] text-[var(--luma-muted)]">
                In rotation
              </p>
              <h2 className="mt-1 font-display text-base sm:text-lg font-bold text-[var(--luma-ink)]">
                Artists in frequency
              </h2>
            </div>
            <button
              type="button"
              onClick={() => onNavigate("Artists")}
              className="text-xs font-medium text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
            >
              Explore all
            </button>
          </div>

          <div className="grid grid-cols-3 sm:grid-cols-6 xl:grid-cols-3 gap-3">
            {popularArtists.slice(0, 6).map(({ name, track }) => (
              <button
                key={name}
                type="button"
                onClick={() => onOpenArtist(name)}
                className="group flex flex-col items-center rounded-[6px] p-2 text-center transition-colors hover:bg-[var(--luma-surface-hover)]"
              >
                <div className="mb-2 h-16 w-16 overflow-hidden rounded-full border border-[var(--luma-border)] bg-[var(--luma-canvas)]">
                  <TrackArtwork
                    cover={track.cover}
                    videoId={track.videoId}
                    alt={name}
                    width={96}
                    height={96}
                    className="h-full w-full object-cover transition-transform duration-200 group-hover:scale-105"
                  />
                </div>
                <strong className="line-clamp-2 text-xs font-semibold leading-tight text-[var(--luma-ink)]">
                  {name}
                </strong>
              </button>
            ))}
          </div>
        </section>
      </div>
    </div>
  );
}
