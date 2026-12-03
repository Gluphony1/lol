"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import { ArrowDown, ArrowUp, BookmarkPlus, ChevronLeft, Disc3, Download, GripVertical, Heart, ListMusic, Maximize2, Mic2, Minimize2, MoreHorizontal, Pause, Play, Plus, Share2, Shuffle, SkipBack, SkipForward, X } from "lucide-react";
import { Button } from "@/components/ui/button";
import { createLyricTiming, PlaybackTimeline, usePlaybackPosition, type PlaybackClock } from "@/components/luma/playback-clock";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuSeparator, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { HapticButton } from "@/components/luma/haptic-button";
import { PlaylistPicker } from "@/components/luma/playlist-picker";
import { CoverArt, TrackArtwork } from "@/components/luma/track-artwork";
import { MiniSpectrum, RadialVisualizerBars, type VisualizerMode, VisualizerModeSelector } from "@/components/luma/frequency-visualizer";
import { getBandColor, type FrequencyBandProfile, type VisualizerGain } from "@/features/music/lib/visualizer";
import { uniqueRecordingTracks } from "@/features/music/lib/track-utils";
import type { LyricLine, Playlist, SearchEntity, Track } from "@/features/music/domain/models";

type NowPlayingViewProps = {
  track: Track;
  isPlaying: boolean;
  isLiked: boolean;
  clock: PlaybackClock;
  duration: number;
  visualizerMode: VisualizerMode;
  visualizerGain: VisualizerGain;
  volume: number;
  bands: number[];
  bandProfiles: FrequencyBandProfile[];
  lyrics: LyricLine[];
  lyricsLoading: boolean;
  lyricsLanguage: string;
  lyricsFollowEnabled: boolean;
  lyricsFocus: boolean;
  sequence: Track[];
  queueTrackIds: string[];
  sequenceLoading: boolean;
  albums: (SearchEntity & { videoId?: string; trackCount?: number })[];
  playlists: Playlist[];
  darkMode: boolean;
  loadingTrack: boolean;
  returnLabel: string;
  onBack: () => void;
  onSetVisualizerMode: (mode: VisualizerMode) => void;
  onOpenFullscreenVisualizer: () => void;
  onOpenArtist: (name: string) => void;
  onTogglePlay: () => void;
  onStepTrack: (delta: -1 | 1) => void;
  onToggleLike: () => void;
  onShareTrack: (track: Track) => void;
  onOpenQueue: () => void;
  onOpenLyrics: () => void;
  onSetLyricsFollow: (enabled: boolean) => void;
  onPlayTrack: (track: Track) => void;
  onPlaySimilarTrack: (track: Track) => void;
  onLoadMoreSimilarTracks: (excludedTracks: Track[]) => Promise<Track[]>;
  onAddToQueue: (track: Track) => void;
  onPlayNext: (track: Track) => void;
  onMoveQueueItem: (track: Track, direction: -1 | 1) => void;
  onReorderQueue: (source: Track, target: Track, after: boolean) => void;
  onRemoveQueueItem: (track: Track) => void;
  onToggleDownload: (track: Track) => void;
  downloadedIds: Set<string>;
  downloadingTrackIds: Set<string>;
  onAddToPlaylist: (playlistId: string, track: Track) => boolean;
  onSaveForLater: (track: Track) => boolean;
  onCreatePlaylist: (track: Track) => void;
  onOpenAlbum: (album: SearchEntity) => void;
  onBrowseAlbums: () => void;
  onProgressChange: (value: number) => void;
  onSeek: (value: number) => void;
  onMatchBpm: () => void;
};

export function NowPlayingView({
  track, isPlaying, isLiked, clock, duration, visualizerMode, visualizerGain, volume, bands, bandProfiles,
  lyrics, lyricsLoading, lyricsLanguage, lyricsFollowEnabled, lyricsFocus,
  sequence, queueTrackIds, sequenceLoading, albums, playlists, darkMode, loadingTrack, returnLabel,
  onBack, onSetVisualizerMode, onOpenFullscreenVisualizer, onOpenArtist, onTogglePlay,
  onStepTrack, onToggleLike, onShareTrack, onOpenQueue, onOpenLyrics, onSetLyricsFollow,
  onPlayTrack, onPlaySimilarTrack, onLoadMoreSimilarTracks, onAddToQueue, onPlayNext, onMoveQueueItem, onReorderQueue, onRemoveQueueItem, onToggleDownload, downloadedIds, downloadingTrackIds, onAddToPlaylist, onSaveForLater, onCreatePlaylist,
  onOpenAlbum, onBrowseAlbums, onProgressChange, onSeek,
  onMatchBpm,
}: NowPlayingViewProps) {
  const sequenceScroller = useRef<HTMLDivElement>(null);
  const similarRequestActive = useRef(false);
  const similarRequestGeneration = useRef(0);
  const [similarTracks, setSimilarTracks] = useState<Track[]>([]);
  const [similarLoading, setSimilarLoading] = useState(false);
  const [similarHasMore, setSimilarHasMore] = useState(true);
  const [visibleAlbumCount, setVisibleAlbumCount] = useState(12);
  const [draggedQueueTrackId, setDraggedQueueTrackId] = useState<string | null>(null);
  const [sequenceDropTarget, setSequenceDropTarget] = useState<{ videoId: string; position: "before" | "after" } | null>(null);
  const [reorderedTrackId, setReorderedTrackId] = useState<string | null>(null);
  const pointerQueueDragId = useRef<string | null>(null);
  const reorderFeedbackTimer = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => {
    similarRequestGeneration.current += 1;
    return () => {
      similarRequestGeneration.current += 1;
      similarRequestActive.current = false;
    };
  }, [track.videoId]);

  useEffect(() => () => {
    if (reorderFeedbackTimer.current) clearTimeout(reorderFeedbackTimer.current);
  }, []);

  const completeSequenceDrop = (sourceId: string, targetId: string, after: boolean) => {
    const source = sequence.find((item) => item.videoId === sourceId);
    const target = sequence.find((item) => item.videoId === targetId);
    if (source && target && source.videoId !== target.videoId) {
      onReorderQueue(source, target, after);
      setReorderedTrackId(source.videoId);
      if (reorderFeedbackTimer.current) clearTimeout(reorderFeedbackTimer.current);
      reorderFeedbackTimer.current = setTimeout(() => setReorderedTrackId(null), 650);
    }
    pointerQueueDragId.current = null;
    setDraggedQueueTrackId(null);
    setSequenceDropTarget(null);
  };

  const updatePointerDropTarget = (clientX: number, clientY: number) => {
    const sourceId = pointerQueueDragId.current;
    if (!sourceId) return;
    const targetElement = document.elementFromPoint(clientX, clientY)?.closest<HTMLElement>("[data-queue-track-id]");
    const targetId = targetElement?.dataset.queueTrackId;
    if (!targetElement || !targetId || targetId === sourceId) {
      setSequenceDropTarget(null);
      return;
    }
    const bounds = targetElement.getBoundingClientRect();
    const position = clientY >= bounds.top + bounds.height / 2 ? "after" : "before";
    setSequenceDropTarget((currentTarget) => currentTarget?.videoId === targetId && currentTarget.position === position ? currentTarget : { videoId: targetId, position });
  };

  const loadSimilarTracks = async () => {
    if (similarRequestActive.current || !similarHasMore) return;
    similarRequestActive.current = true;
    setSimilarLoading(true);
    const generation = similarRequestGeneration.current;
    try {
      const excluded = uniqueRecordingTracks([track, ...sequence, ...similarTracks]);
      const additions = await onLoadMoreSimilarTracks(excluded);
      if (generation !== similarRequestGeneration.current) return;
      const next = uniqueRecordingTracks(additions, [...excluded, ...similarTracks]).slice(0, 10);
      if (!next.length) {
        setSimilarHasMore(false);
      } else {
        setSimilarTracks((items) => uniqueRecordingTracks([...items, ...next], [track, ...sequence]));
      }
    } catch {
      if (generation === similarRequestGeneration.current) setSimilarHasMore(false);
    } finally {
      if (generation === similarRequestGeneration.current) {
        similarRequestActive.current = false;
        setSimilarLoading(false);
      }
    }
  };

  const handleSequenceScroll = (event: React.UIEvent<HTMLDivElement>) => {
    const list = event.currentTarget;
    if (list.scrollHeight <= list.clientHeight + 8) return;
    if (list.scrollTop + list.clientHeight >= list.scrollHeight - 80) void loadSimilarTracks();
  };

  return (
    <div className={`now-playing-view${lyricsFocus ? " lyrics-focus-mode" : ""}`} aria-label={`Now playing ${track.title}`} aria-busy={loadingTrack}>
      <section className={`now-playing-hero mode-${visualizerMode} relative overflow-hidden rounded-2xl bg-[var(--luma-surface)] p-5 sm:p-7 lg:p-9`}>
        <div className="now-playing-hero-glow" aria-hidden="true" />
        <header className="now-playing-view-toolbar relative z-10 flex flex-wrap items-center justify-between gap-3">
          <button type="button" onClick={onBack} aria-label={returnLabel} className="inline-flex shrink-0 items-center gap-2 rounded-lg px-2 py-2 text-sm font-semibold text-[var(--luma-muted)] transition-colors hover:text-[var(--luma-ink)]">
            <ChevronLeft size={17} /> <span>{returnLabel}</span>
          </button>
          <div className="flex min-w-0 flex-wrap items-center justify-end gap-2">
            <VisualizerModeSelector mode={visualizerMode} onChange={onSetVisualizerMode} compact />
            <Button type="button" variant="outline" size="sm" onClick={onOpenFullscreenVisualizer} aria-label="Fullscreen visualizer" className="inline-flex shrink-0 items-center gap-2 rounded-lg border-[var(--luma-border)] bg-[var(--luma-canvas)] px-3">
              <Maximize2 size={14} /><span>Fullscreen</span>
            </Button>
          </div>
        </header>

        <div className="now-playing-core">
          <div className={`now-playing-cover-stage${visualizerMode === "radial" ? " is-radial" : ""}`} data-playing={isPlaying ? "true" : undefined}>
            {visualizerMode === "radial" && <RadialVisualizerBars clock={clock} track={track} duration={duration} volume={volume} gain={visualizerGain} playing={isPlaying} count={24} className="now-playing-orbit" minHeight={12} maxHeight={42} />}
            <div className="now-playing-cover">
              <CoverArt cover={track.cover} videoId={track.videoId} alt={`${track.title} by ${track.artist}`} width={520} height={520} priority className="now-playing-cover-image h-full w-full object-cover" />
            </div>
            {loadingTrack && <div className="now-playing-loading" role="status"><span className="media-loading-mark" aria-hidden="true"><i /><i /><i /></span><span>Preparing audio…</span></div>}
          </div>

          <div className="now-playing-details min-w-0 space-y-5">
            <div className="space-y-1.5 text-center sm:text-left">
              <p className="now-playing-eyebrow now-playing-state">
                {isPlaying && <span className="playing-bars" aria-hidden="true"><i /><i /><i /></span>}
                {isPlaying ? "Now playing" : "Ready to play"}
              </p>
              <h1 className="font-display text-3xl font-bold leading-tight tracking-tight text-[var(--luma-ink)] sm:text-4xl lg:text-5xl">{track.title}</h1>
              <div className="flex flex-wrap items-center justify-center gap-x-2 text-sm sm:justify-start">
                <button type="button" onClick={() => onOpenArtist(track.artist)} className="font-semibold text-[var(--luma-ink)] hover:text-[var(--luma-lime)]">{track.artist}</button>
                <span className="text-[var(--luma-muted)]">·</span><span className="text-[var(--luma-muted)]">{track.album}</span>
              </div>
            </div>

            <div className="now-playing-transport flex flex-wrap items-center justify-center gap-2 sm:justify-start" aria-label="Playback controls">
              <HapticButton feedback="heart" className={`now-playing-control${isLiked ? " is-liked" : ""}`} onClick={onToggleLike} aria-label={isLiked ? "Unlike track" : "Like track"} aria-pressed={isLiked}><Heart size={18} fill={isLiked ? "currentColor" : "none"} /></HapticButton>
              <button type="button" className="now-playing-control" onClick={() => onShareTrack(track)} aria-label="Share track"><Share2 size={17} /></button>
              <button type="button" className="now-playing-control" onClick={() => onStepTrack(-1)} aria-label="Previous track"><SkipBack size={19} fill="currentColor" /></button>
              <HapticButton feedback="play" className={`now-playing-play${isPlaying ? " is-playing" : ""}`} onClick={onTogglePlay} aria-label={isPlaying ? "Pause" : "Play"} aria-pressed={isPlaying}>{isPlaying ? <Pause size={23} fill="currentColor" /> : <Play size={23} fill="currentColor" />}</HapticButton>
              <button type="button" className="now-playing-control" onClick={() => onStepTrack(1)} aria-label="Next track"><SkipForward size={19} fill="currentColor" /></button>
              <button type="button" className="now-playing-control" onClick={onOpenQueue} aria-label={`Open queue, ${sequence.length} up next`}><ListMusic size={18} /></button>
              <PlaylistPicker track={track} playlists={playlists} darkMode={darkMode} onAdd={onAddToPlaylist} onSaveForLater={onSaveForLater} onCreate={onCreatePlaylist} triggerLabel="Save this song">
                <button type="button" className="now-playing-add-playlist" aria-label="Add to playlist"><Disc3 size={15} /><span>Add to playlist</span></button>
              </PlaylistPicker>
            </div>

            <PlaybackTimeline clock={clock} duration={duration} variant="detail" onChange={onProgressChange} onSeek={onSeek} />
            {(visualizerMode === "standard" || visualizerMode === "radial") && <PlaybackProgressSpectrum clock={clock} duration={duration} bandProfiles={bandProfiles} playing={isPlaying} />}
            <div className="now-playing-track-data"><span>{track.bpm ? `${track.bpmEstimated ? "~" : ""}${track.bpm} BPM` : "Tempo unavailable"} · {track.genre || "Genre unavailable"}</span><HapticButton feedback="play" onClick={onMatchBpm} aria-label="Match Live Mix Lab to this track's tempo">Match BPM</HapticButton></div>

            {(visualizerMode === "spectrum" || visualizerMode === "horizon") && <div className={`now-playing-spectrum mode-${visualizerMode}${visualizerMode === "horizon" ? " h-20 w-full flex-col justify-center gap-1 rounded-xl border border-[var(--luma-border)] bg-[var(--luma-canvas)] px-3 py-2 sm:h-24" : ""}`} aria-label={visualizerMode + " audio visualizer"}>
              <MiniSpectrum bands={bands} bandProfiles={bandProfiles} mode={visualizerMode} barCount={32} playing={isPlaying} mirrored={visualizerMode === "horizon"} fullWidth gain={visualizerGain} />
            </div>}
            {loadingTrack && <p className="text-center text-xs text-[var(--luma-muted)] sm:text-left">Connecting to the audio source</p>}
          </div>
        </div>
      </section>

      <div className="now-playing-lower">
        <LyricsPanel clock={clock} trackId={track.videoId} lyrics={lyrics} loading={lyricsLoading} language={lyricsLanguage} follow={lyricsFollowEnabled} focus={lyricsFocus} playing={isPlaying} onSetFollow={onSetLyricsFollow} onFocus={onOpenLyrics} onSeek={onSeek} />

          <section className="now-playing-sequence rounded-2xl bg-[var(--luma-surface)]" aria-label="Listening sequence">
            <header className="now-playing-panel-header"><div><p className="now-playing-eyebrow">Up next</p><h2 className="font-display text-xl font-bold">Listening sequence</h2></div><span className="now-playing-count">{sequence.length}</span></header>
            <div ref={sequenceScroller} className="now-playing-track-list" onScroll={handleSequenceScroll}>
              <article className="now-playing-sequence-row now-playing-sequence-current-row">
                <HapticButton feedback="play" className="now-playing-sequence-track now-playing-sequence-current-track" onClick={onTogglePlay} aria-label={`${isPlaying ? "Pause" : "Play"} ${track.title}`}>
                  <span className="now-playing-track-index">—</span>
                  <span className="now-playing-track-art"><TrackArtwork cover={track.cover} videoId={track.videoId} alt="" width={44} height={44} className="h-full w-full object-cover" /></span>
                  <span className="now-playing-track-copy"><small>NOW PLAYING</small><strong>{track.title}</strong><em>{track.artist}</em></span>
                  {isPlaying ? <span className="sequence-playing-indicator" aria-hidden="true"><i /><i /><i /><i /></span> : <Play size={15} className="shrink-0" fill="currentColor" />}
                </HapticButton>
              </article>
              {sequence.map((nextTrack, index) => {
                const queueIndex = queueTrackIds.indexOf(nextTrack.videoId);
                const dropPosition = sequenceDropTarget?.videoId === nextTrack.videoId ? sequenceDropTarget.position : null;
                return <article key={`${nextTrack.videoId}-${index}`} data-queue-track-id={nextTrack.videoId} className={`now-playing-sequence-row${draggedQueueTrackId === nextTrack.videoId ? " is-dragging" : ""}${dropPosition ? ` is-drop-${dropPosition}` : ""}${reorderedTrackId === nextTrack.videoId ? " is-reordered" : ""}`} onDragOver={(event) => {
                  if (!draggedQueueTrackId || draggedQueueTrackId === nextTrack.videoId) return;
                  event.preventDefault();
                  event.dataTransfer.dropEffect = "move";
                  const bounds = event.currentTarget.getBoundingClientRect();
                  const position = event.clientY >= bounds.top + bounds.height / 2 ? "after" : "before";
                  setSequenceDropTarget((currentTarget) => currentTarget?.videoId === nextTrack.videoId && currentTarget.position === position ? currentTarget : { videoId: nextTrack.videoId, position });
                }} onDrop={(event) => {
                  event.preventDefault();
                  const sourceId = event.dataTransfer.getData("text/plain");
                  const bounds = event.currentTarget.getBoundingClientRect();
                  completeSequenceDrop(sourceId || draggedQueueTrackId || "", nextTrack.videoId, event.clientY >= bounds.top + bounds.height / 2);
                }}>
                  <button type="button" className="now-playing-sequence-drag" draggable onPointerDown={(event) => {
                    if (event.pointerType === "mouse") return;
                    pointerQueueDragId.current = nextTrack.videoId;
                    setDraggedQueueTrackId(nextTrack.videoId);
                    event.currentTarget.setPointerCapture(event.pointerId);
                  }} onPointerMove={(event) => {
                    if (pointerQueueDragId.current) updatePointerDropTarget(event.clientX, event.clientY);
                  }} onPointerUp={(event) => {
                    const sourceId = pointerQueueDragId.current;
                    if (sourceId) {
                      const targetElement = document.elementFromPoint(event.clientX, event.clientY)?.closest<HTMLElement>("[data-queue-track-id]");
                      const targetId = targetElement?.dataset.queueTrackId;
                      if (targetElement && targetId) {
                        const bounds = targetElement!.getBoundingClientRect();
                        completeSequenceDrop(sourceId, targetId, event.clientY >= bounds.top + bounds.height / 2);
                      } else {
                        pointerQueueDragId.current = null;
                        setDraggedQueueTrackId(null);
                        setSequenceDropTarget(null);
                      }
                    }
                  }} onPointerCancel={() => {
                    pointerQueueDragId.current = null;
                    setDraggedQueueTrackId(null);
                    setSequenceDropTarget(null);
                  }} onDragStart={(event) => {
                    event.dataTransfer.effectAllowed = "move";
                    event.dataTransfer.setData("text/plain", nextTrack.videoId);
                    setDraggedQueueTrackId(nextTrack.videoId);
                  }} onDragEnd={() => { setDraggedQueueTrackId(null); setSequenceDropTarget(null); }} aria-label={`Drag ${nextTrack.title} to reorder`} title={queueIndex >= 0 ? "Drag to reorder" : "Drag to add to queue and reorder"}><GripVertical size={15} /></button>
                  <HapticButton feedback="play" className="now-playing-sequence-track" onClick={() => onPlayTrack(nextTrack)} aria-label={`Play ${nextTrack.title}`}><span className="now-playing-track-index">{String(index + 1).padStart(2, "0")}</span><span className="now-playing-track-art"><TrackArtwork cover={nextTrack.cover} videoId={nextTrack.videoId} alt="" width={48} height={48} /></span><span className="now-playing-track-copy"><strong>{nextTrack.title}</strong><em>{nextTrack.artist}</em></span><Play size={15} fill="currentColor" /></HapticButton>
                  <SequenceTrackActions track={nextTrack} queueIndex={queueIndex} queueCount={queueTrackIds.length} downloaded={downloadedIds.has(nextTrack.videoId)} downloading={downloadingTrackIds.has(nextTrack.videoId)} onPlayNext={onPlayNext} onPlayLater={onAddToQueue} onSaveForLater={onSaveForLater} onMoveQueueItem={onMoveQueueItem} onRemoveQueueItem={onRemoveQueueItem} onToggleDownload={onToggleDownload} />
                </article>;
              })}
              {similarTracks.map((suggestion, index) => <div className="now-playing-sequence-row is-similar" key={`similar-${suggestion.videoId}`}>
                <HapticButton feedback="play" className="now-playing-sequence-track" onClick={() => onPlaySimilarTrack(suggestion)} aria-label={`Play similar song ${suggestion.title}`}><span className="now-playing-track-index">{String(sequence.length + index + 1).padStart(2, "0")}</span><span className="now-playing-track-art"><TrackArtwork cover={suggestion.cover} videoId={suggestion.videoId} alt="" width={48} height={48} /></span><span className="now-playing-track-copy"><strong>{suggestion.title}</strong><em>{suggestion.artist}</em></span><Play size={15} fill="currentColor" /></HapticButton>
                <SequenceTrackActions track={suggestion} queueIndex={-1} queueCount={queueTrackIds.length} downloaded={downloadedIds.has(suggestion.videoId)} downloading={downloadingTrackIds.has(suggestion.videoId)} onPlayNext={onPlayNext} onPlayLater={onAddToQueue} onSaveForLater={onSaveForLater} onMoveQueueItem={onMoveQueueItem} onRemoveQueueItem={onRemoveQueueItem} onToggleDownload={onToggleDownload} />
              </div>)}
              {sequenceLoading && <p className="now-playing-sequence-empty">Refreshing your next tracks…</p>}
              {!sequenceLoading && sequence.length === 0 && <p className="now-playing-sequence-empty">Play a few songs to build your next sequence.</p>}
              {similarHasMore && <button type="button" className="now-playing-similar-more" onClick={() => void loadSimilarTracks()} disabled={similarLoading}>{similarLoading ? "Loading more similar tracks…" : "Scroll for more similar tracks"}</button>}
            </div>
            <div className="now-playing-sequence-actions"><button type="button" onClick={onOpenQueue}><ListMusic size={15} /> Open full queue</button><button type="button" onClick={() => onStepTrack(1)} disabled={!sequence.length}><Shuffle size={14} /> Play next</button><button type="button" onClick={() => sequence.forEach((item) => onAddToQueue(item))} disabled={!sequence.length}><Plus size={14} /> Queue suggestions</button></div>
          </section>

      </div>

      <section className="now-playing-albums rounded-2xl bg-[var(--luma-surface)]" aria-label="Recommended albums">
            <header className="now-playing-panel-header"><div><p className="now-playing-eyebrow">Keep exploring</p><h2 className="font-display text-xl font-bold">Recommended albums</h2></div><button type="button" className="lyrics-follow" onClick={onBrowseAlbums}>Browse albums</button></header>
            {albums.length ? <>
              <div className="now-playing-album-grid">{albums.slice(0, visibleAlbumCount).map((album) => <button type="button" key={album.id} onClick={() => onOpenAlbum(album)}><span><CoverArt cover={album.cover} videoId={album.videoId} alt={`${album.title} cover`} width={240} height={240} fallbackType="disc" fallbackLabel={album.title} /></span><strong>{album.title}</strong><small>{[album.year, album.trackCount ? `${album.trackCount} tracks` : "", album.artist].filter(Boolean).join(" · ")}</small></button>)}</div>
              {visibleAlbumCount < albums.length && <button type="button" className="now-playing-albums-more" onClick={() => setVisibleAlbumCount((count) => Math.min(albums.length, count + 12))}>Show more albums</button>}
            </> : <p className="now-playing-sequence-empty">Albums will appear as Luma learns what you like.</p>}
      </section>
    </div>
  );
}

function SequenceTrackActions({ track, queueIndex, queueCount, downloaded, downloading, onPlayNext, onPlayLater, onSaveForLater, onMoveQueueItem, onRemoveQueueItem, onToggleDownload }: {
  track: Track;
  queueIndex: number;
  queueCount: number;
  downloaded: boolean;
  downloading: boolean;
  onPlayNext: (track: Track) => void;
  onPlayLater: (track: Track) => void;
  onSaveForLater: (track: Track) => boolean;
  onMoveQueueItem: (track: Track, direction: -1 | 1) => void;
  onRemoveQueueItem: (track: Track) => void;
  onToggleDownload: (track: Track) => void;
}) {
  return <DropdownMenu>
    <DropdownMenuTrigger asChild>
      <button type="button" className="now-playing-sequence-menu" aria-label={`More actions for ${track.title}`} title="More actions"><MoreHorizontal size={18} /></button>
    </DropdownMenuTrigger>
    <DropdownMenuContent align="end" sideOffset={5} className="now-playing-sequence-menu-content">
      <DropdownMenuItem onSelect={() => onPlayNext(track)}><SkipForward size={15} /> Play next</DropdownMenuItem>
      <DropdownMenuItem onSelect={() => onPlayLater(track)}><ListMusic size={15} /> Play later</DropdownMenuItem>
      <DropdownMenuItem onSelect={() => { onSaveForLater(track); }}><BookmarkPlus size={15} /> Save to Listen later</DropdownMenuItem>
      <DropdownMenuSeparator />
      <DropdownMenuItem disabled={downloading} onSelect={() => onToggleDownload(track)}><Download size={15} />{downloading ? "Saving offline…" : downloaded ? "Remove download" : "Download"}</DropdownMenuItem>
      <DropdownMenuSeparator />
      <DropdownMenuItem disabled={queueIndex <= 0} onClick={() => onMoveQueueItem(track, -1)}><ArrowUp size={15} /> Move up</DropdownMenuItem>
      <DropdownMenuItem disabled={queueIndex < 0 || queueIndex >= queueCount - 1} onClick={() => onMoveQueueItem(track, 1)}><ArrowDown size={15} /> Move down</DropdownMenuItem>
      <DropdownMenuItem disabled={queueIndex < 0} variant="destructive" onSelect={() => onRemoveQueueItem(track)}><X size={15} /> Remove from queue</DropdownMenuItem>
    </DropdownMenuContent>
  </DropdownMenu>;
}

function PlaybackProgressSpectrum({ clock, duration, bandProfiles, playing }: {
  clock: PlaybackClock;
  duration: number;
  bandProfiles: FrequencyBandProfile[];
  playing: boolean;
}) {
  const position = usePlaybackPosition(clock);
  const progress = duration > 0 ? position / duration : 0;
  return <div className="now-playing-progress-spectrum" aria-hidden="true">
    {Array.from({ length: 28 }, (_, index) => {
      const profile = bandProfiles[Math.floor(index * bandProfiles.length / 28)];
      const height = Math.round(8 + (profile?.heightPct ?? 50) * 0.12);
      return <i key={index} className={playing ? "luma-eq-bar" : undefined} style={{ "--bar-level": `${height}px`, "--band-color": getBandColor(index, 28), background: getBandColor(index, 28), opacity: index / 27 <= progress ? 1 : 0.52 } as React.CSSProperties} />;
    })}
  </div>;
}

function LyricsPanel({ clock, trackId, lyrics, loading, language, follow, focus, playing, onSetFollow, onFocus, onSeek }: {
  clock: PlaybackClock;
  trackId: string;
  lyrics: LyricLine[];
  loading: boolean;
  language: string;
  follow: boolean;
  focus: boolean;
  playing: boolean;
  onSetFollow: (enabled: boolean) => void;
  onFocus: () => void;
  onSeek: (position: number) => void;
}) {
  const section = useRef<HTMLElement>(null);
  const scroller = useRef<HTMLDivElement>(null);
  const timed = lyrics.some((line) => typeof line.start === "number");
  const timing = useMemo(() => createLyricTiming(lyrics), [lyrics]);

  useEffect(() => {
    if (focus) section.current?.scrollIntoView({ block: "start" });
  }, [focus]);

  useEffect(() => {
    const container = scroller.current;
    if (!container || !timed) return;

    let activeIndex = -1;
    let activeButton: HTMLButtonElement | null = null;
    let activeContent: HTMLElement | null = null;
    let activeTraveler: HTMLElement | null = null;
    let frame: number | null = null;

    const sync = () => {
      const position = clock.getPositionAtTime(playing);
      const nextIndex = timing.activeAt(position);
      if (nextIndex !== activeIndex) {
        activeButton?.classList.remove("active");
        activeButton?.removeAttribute("aria-current");
        activeContent?.removeAttribute("data-current");
        activeIndex = nextIndex;
        activeButton = nextIndex >= 0
          ? container.querySelector<HTMLButtonElement>(`button[data-lyric-index="${nextIndex}"]`)
          : null;
        activeContent = activeButton?.querySelector<HTMLElement>("[data-lyric-content]") ?? null;
        activeTraveler = activeContent?.querySelector<HTMLElement>(".luma-lyric-traveler") ?? null;
        activeButton?.classList.add("active");
        activeButton?.setAttribute("aria-current", "true");
        activeContent?.setAttribute("data-current", "true");

        if (follow && activeButton) {
          const top = container.scrollTop + activeButton.getBoundingClientRect().top - container.getBoundingClientRect().top
            - (container.clientHeight - activeButton.clientHeight) / 2;
          container.scrollTo({ top, behavior: window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "instant" : "smooth" });
        }
      }

      if (activeIndex < 0 || !activeContent || !activeTraveler) return;
      const line = lyrics[activeIndex];
      if (typeof line?.start !== "number") return;
      const progress = Math.max(0, Math.min(1, (position - line.start) / timing.durationFor(activeIndex)));
      activeContent.style.setProperty("--lyric-progress", `${progress * 100}%`);
      activeTraveler.style.left = `${progress * 100}%`;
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
  }, [clock, follow, lyrics, playing, timed, timing, trackId]);

  return (
    <section ref={section} className="now-playing-lyrics" data-playing={playing ? "true" : "false"} aria-label="Lyrics">
      <header className="now-playing-panel-header">
        <div><h2>Lyrics</h2>{language && <small>{language}</small>}</div>
        <div className="lyrics-panel-actions">
          <button type="button" className={`lyrics-follow${follow ? " is-active" : ""}`} aria-pressed={follow} disabled={!timed} onClick={() => onSetFollow(!follow)}>
            <Mic2 size={13} className="shrink-0" /><span>{follow ? "Following" : "Follow"}</span>
          </button>
          <button type="button" className={`lyrics-follow${focus ? " is-active" : ""}`} aria-pressed={focus} onClick={onFocus} aria-label={focus ? "Return to Now Playing" : "Focus lyrics"} title={focus ? "Return to Now Playing" : "Focus lyrics"}>{focus ? <Minimize2 size={15} /> : <Maximize2 size={15} />}</button>
        </div>
      </header>
      <div ref={scroller} className="now-playing-lyrics-scroll luma-scroll" tabIndex={0} aria-label="Song lyrics"
        onWheel={() => { if (follow && timed) onSetFollow(false); }}
        onTouchMove={() => { if (follow && timed) onSetFollow(false); }}
        onKeyDown={(event) => {
          if (follow && timed && ["ArrowUp", "ArrowDown", "PageUp", "PageDown", "Home", "End"].includes(event.key)) onSetFollow(false);
        }}>
        {loading
          ? <p className="now-playing-lyrics-empty" role="status">Finding synced lyrics…</p>
          : lyrics.length
            ? <div className="now-playing-lyric-lines">{lyrics.map((line, index) => {
                const start = line.start;
                return typeof start === "number"
                  ? <button key={index} type="button" data-lyric-index={index} onClick={() => onSeek(start)}><span className="now-playing-lyric-content" data-lyric-content>{line.text}<i className="luma-lyric-traveler" aria-hidden="true" /></span></button>
                  : <p key={index}>{line.text}</p>;
              })}</div>
            : <p className="now-playing-lyrics-empty">Lyrics are not available for this recording.</p>}
      </div>
    </section>
  );
}
