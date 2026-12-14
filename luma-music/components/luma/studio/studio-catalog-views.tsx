"use client";

import type { ReactNode, RefObject } from "react";
import {
  BookmarkPlus,
  Check,
  ChevronLeft,
  ChevronRight,
  Clock3,
  Disc3,
  Download,
  FileAudio,
  Heart,
  ListMusic,
  MoreHorizontal,
  Pause,
  Play,
  Plus,
  Radio,
  Search,
  Share2,
  Shuffle,
  Trash2,
  UserRound,
  X,
} from "lucide-react";
import { motion } from "motion/react";
import { HapticButton } from "@/components/luma/haptic-button";
import { PlaylistPicker } from "@/components/luma/playlist-picker";
import { TrackArtwork } from "@/components/luma/track-artwork";
import {
  Popover,
  PopoverContent,
  PopoverTrigger,
} from "@/components/ui/popover";
import type {
  AlbumRelease,
  Playlist,
  SearchEntity,
  Track,
} from "@/features/music/domain/models";
import type { OfflineEntry } from "@/features/music/offline/offline-library";
import type { AppView } from "@/features/music/lib/app-route";
import type { StudioPopularArtist } from "./studio-browse-view";

export interface TrackRowCallbacks {
  currentVideoId: string;
  playing: boolean;
  darkMode: boolean;
  networkOnline: boolean;
  playlists: Playlist[];
  downloadedIds: Set<string>;
  downloadingTrackIds: Set<string>;
  queuedVideoIds: Set<string>;
  playlistAddTarget?: Playlist | null;
  isTrackLiked: (track: Track) => boolean;
  onPlayTrack: (track: Track) => void;
  onToggleLike: (track: Track) => void;
  onPlayNext: (track: Track) => void;
  onAddToQueue: (track: Track) => void;
  onShareTrack: (track: Track) => void;
  onSaveForLater: (track: Track) => boolean;
  onSaveToPlaylist: (playlistId: string, track: Track) => boolean;
  onCreatePlaylistWithTrack: (track: Track) => void;
  onSaveOffline: (track: Track) => void;
  onRemoveDownload: (track: Track) => void;
  onQuickAddToActivePlaylist?: (track: Track) => void;
  onRemoveFromPlaylist?: (track: Track) => void;
}

function TrackOverflowMenu({
  track,
  cb,
}: {
  track: Track;
  cb: TrackRowCallbacks;
}) {
  const isDownloaded = cb.downloadedIds.has(track.videoId);
  const isDownloading = cb.downloadingTrackIds.has(track.videoId);
  const isQueued = cb.queuedVideoIds.has(track.videoId);

  return (
    <Popover>
      <PopoverTrigger asChild>
        <button
          type="button"
          aria-label={`More options for ${track.title}`}
          className="flex h-8 w-8 items-center justify-center rounded-[5px] text-[var(--luma-muted)] transition-colors hover:bg-[var(--luma-surface)] hover:text-[var(--luma-ink)]"
        >
          <MoreHorizontal size={15} />
        </button>
      </PopoverTrigger>
      <PopoverContent
        align="end"
        className={`w-52 rounded-[6px] border p-1.5 shadow-none ${
          cb.darkMode
            ? "border-zinc-800 bg-zinc-950 text-zinc-200"
            : "border-zinc-300 bg-white text-zinc-900"
        }`}
      >
        <p className="px-2.5 py-1 font-mono text-[10px] uppercase tracking-wider text-[var(--luma-muted)]">
          Playback &amp; queue
        </p>
        <button
          type="button"
          onClick={() => cb.onPlayNext(track)}
          className="flex w-full items-center justify-between rounded-[4px] px-2.5 py-1.5 text-left text-xs hover:bg-[var(--luma-surface-hover)]"
        >
          <span>Play next</span>
          <small className="text-[10px] text-[var(--luma-muted)]">Next</small>
        </button>
        <button
          type="button"
          onClick={() => cb.onAddToQueue(track)}
          className="flex w-full items-center justify-between rounded-[4px] px-2.5 py-1.5 text-left text-xs hover:bg-[var(--luma-surface-hover)]"
        >
          <span>Add to queue</span>
          <small className="text-[10px] text-[var(--luma-muted)]">
            {isQueued ? "Queued" : "Last"}
          </small>
        </button>
        <button
          type="button"
          onClick={() => cb.onShareTrack(track)}
          className="flex w-full items-center justify-between rounded-[4px] px-2.5 py-1.5 text-left text-xs hover:bg-[var(--luma-surface-hover)]"
        >
          <span>Share song</span>
          <Share2 size={12} className="text-[var(--luma-muted)]" />
        </button>
        <button
          type="button"
          onClick={() => cb.onSaveForLater(track)}
          className="flex w-full items-center justify-between rounded-[4px] px-2.5 py-1.5 text-left text-xs hover:bg-[var(--luma-surface-hover)]"
        >
          <span>Save for later</span>
          <BookmarkPlus size={12} className="text-[var(--luma-muted)]" />
        </button>

        <div className="my-1 h-px bg-[var(--luma-border)]" />
        <p className="px-2.5 py-1 font-mono text-[10px] uppercase tracking-wider text-[var(--luma-muted)]">
          Offline device copy
        </p>
        {isDownloaded ? (
          <button
            type="button"
            onClick={() => cb.onRemoveDownload(track)}
            className="flex w-full items-center justify-between rounded-[4px] px-2.5 py-1.5 text-left text-xs hover:bg-[var(--luma-surface-hover)]"
          >
            <span>Remove download</span>
            <small className="text-[10px] text-[var(--luma-muted)]">Saved</small>
          </button>
        ) : (
          <button
            type="button"
            disabled={!cb.networkOnline || Boolean(track.localUrl) || isDownloading}
            onClick={() => cb.onSaveOffline(track)}
            className="flex w-full items-center justify-between rounded-[4px] px-2.5 py-1.5 text-left text-xs hover:bg-[var(--luma-surface-hover)] disabled:opacity-45"
          >
            <span>{isDownloading ? "Saving audio…" : "Download song"}</span>
            <Download size={12} className="text-[var(--luma-muted)]" />
          </button>
        )}
      </PopoverContent>
    </Popover>
  );
}

/**
 * Clean Single-Column Studio Track Table:
 * Never squishes into 2 columns on mobile; full readable track & artist names.
 */
export function StudioTrackTable({
  tracks,
  cb,
  emptyIcon,
  emptyTitle,
  emptyDescription,
  emptyActionLabel,
  onEmptyAction,
}: {
  tracks: Track[];
  cb: TrackRowCallbacks;
  emptyIcon?: ReactNode;
  emptyTitle?: string;
  emptyDescription?: string;
  emptyActionLabel?: string;
  onEmptyAction?: () => void;
}) {
  if (tracks.length === 0) {
    return (
      <div className="rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-6 py-12 text-center">
        {emptyIcon && (
          <div className="mx-auto mb-3 flex h-10 w-10 items-center justify-center rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] text-[var(--luma-muted)]">
            {emptyIcon}
          </div>
        )}
        <h3 className="font-display text-base font-bold text-[var(--luma-ink)]">
          {emptyTitle || "No tracks here yet"}
        </h3>
        {emptyDescription && (
          <p className="mx-auto mt-1 max-w-md text-xs leading-relaxed text-[var(--luma-muted)]">
            {emptyDescription}
          </p>
        )}
        {emptyActionLabel && onEmptyAction && (
          <button
            type="button"
            onClick={onEmptyAction}
            className="mt-4 inline-flex h-9 items-center justify-center rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] px-4 text-xs font-semibold text-[var(--luma-ink)] hover:bg-[var(--luma-surface-hover)]"
          >
            {emptyActionLabel}
          </button>
        )}
      </div>
    );
  }

  return (
    <div className="overflow-hidden rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)]">
      {/* Desktop Table Header */}
      <div className="hidden md:grid grid-cols-[40px_minmax(0,1.6fr)_minmax(0,1fr)_68px_124px] items-center gap-3 border-b border-[var(--luma-border)] px-4 py-2.5 font-mono text-[10px] uppercase tracking-[0.12em] text-[var(--luma-muted)]">
        <span>#</span>
        <span>Track</span>
        <span>Album</span>
        <span className="text-right">Time</span>
        <span className="sr-only">Actions</span>
      </div>

      <div className="divide-y divide-[var(--luma-border)]">
        {tracks.map((track, idx) => {
          const isActive = track.videoId === cb.currentVideoId;
          const liked = cb.isTrackLiked(track);
          const alreadyInTarget = cb.playlistAddTarget?.tracks.some(
            (item) => item.videoId === track.videoId
          );

          return (
            <div
              key={`${track.videoId}-${idx}`}
              className={`grid grid-cols-[minmax(0,1fr)_auto] md:grid-cols-[40px_minmax(0,1.6fr)_minmax(0,1fr)_68px_124px] items-center gap-2.5 sm:gap-3 px-3 sm:px-4 py-2.5 transition-colors ${
                isActive
                  ? "bg-[var(--luma-surface-hover)]"
                  : "hover:bg-[var(--luma-surface-hover)]"
              }`}
            >
              {/* Index / Playing Indicator (Desktop) */}
              <button
                type="button"
                onClick={() => cb.onPlayTrack(track)}
                aria-label={`Play ${track.title}`}
                className="hidden md:flex h-8 w-8 items-center justify-center font-mono text-xs tabular-nums text-[var(--luma-muted)]"
              >
                {isActive && cb.playing ? (
                  <Pause size={13} fill="currentColor" className="text-[var(--luma-ink)]" />
                ) : (
                  String(idx + 1).padStart(2, "0")
                )}
              </button>

              {/* Artwork + Title + Artist */}
              <button
                type="button"
                onClick={() =>
                  cb.playlistAddTarget && cb.onQuickAddToActivePlaylist
                    ? cb.onQuickAddToActivePlaylist(track)
                    : cb.onPlayTrack(track)
                }
                className="flex min-w-0 items-center gap-3 text-left"
              >
                <TrackArtwork
                  cover={track.cover}
                  videoId={track.videoId}
                  alt=""
                  width={44}
                  height={44}
                  className="h-11 w-11 shrink-0 rounded-[5px] object-cover"
                />
                <span className="min-w-0 flex-1">
                  <strong className="block line-clamp-2 text-[13px] sm:text-sm font-semibold leading-snug text-[var(--luma-ink)]">
                    {track.title}
                  </strong>
                  <small className="mt-0.5 block truncate text-xs text-[var(--luma-muted)]">
                    {track.artist}
                  </small>
                </span>
              </button>

              {/* Album (Desktop) */}
              <span className="hidden md:block truncate text-xs text-[var(--luma-muted)]">
                {track.album || "—"}
              </span>

              {/* Duration (Desktop) */}
              <span
                className="hidden md:block text-right font-mono text-xs tabular-nums text-[var(--luma-muted)]"
                aria-label={track.durationSeconds && track.durationSeconds > 0 ? track.duration : "Duration unavailable"}
              >
                {track.durationSeconds && track.durationSeconds > 0 ? track.duration : "—"}
              </span>

              {/* Row Actions */}
              <div className="flex shrink-0 items-center justify-end gap-0.5 sm:gap-1">
                {cb.playlistAddTarget && cb.onQuickAddToActivePlaylist && (
                  <button
                    type="button"
                    disabled={alreadyInTarget}
                    onClick={() => cb.onQuickAddToActivePlaylist?.(track)}
                    aria-label={
                      alreadyInTarget
                        ? `Already in ${cb.playlistAddTarget.name}`
                        : `Add to ${cb.playlistAddTarget.name}`
                    }
                    className="flex h-8 w-8 items-center justify-center rounded-[5px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] text-[var(--luma-ink)] disabled:opacity-45"
                  >
                    {alreadyInTarget ? <Check size={14} /> : <Plus size={14} />}
                  </button>
                )}

                <HapticButton
                  feedback="heart"
                  onClick={() => cb.onToggleLike(track)}
                  aria-label={liked ? "Remove from liked songs" : "Add to liked songs"}
                  aria-pressed={liked}
                  className={`flex h-8 w-8 items-center justify-center rounded-[5px] transition-colors ${
                    liked
                      ? "text-[var(--luma-pink)]"
                      : "text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
                  }`}
                >
                  <Heart size={15} fill={liked ? "currentColor" : "none"} />
                </HapticButton>

                <PlaylistPicker
                  track={track}
                  playlists={cb.playlists}
                  darkMode={cb.darkMode}
                  onAdd={cb.onSaveToPlaylist}
                  onSaveForLater={cb.onSaveForLater}
                  onCreate={cb.onCreatePlaylistWithTrack}
                  triggerLabel="Add to a playlist"
                >
                  <button
                    type="button"
                    aria-label={`Add ${track.title} to a playlist`}
                    title="Add to playlist"
                    className="flex h-8 w-8 items-center justify-center rounded-[5px] text-[var(--luma-muted)] transition-colors hover:bg-[var(--luma-surface)] hover:text-[var(--luma-ink)]"
                  >
                    <Plus size={15} />
                  </button>
                </PlaylistPicker>

                {cb.onRemoveFromPlaylist ? (
                  <button
                    type="button"
                    onClick={() => cb.onRemoveFromPlaylist?.(track)}
                    aria-label={`Remove ${track.title} from playlist`}
                    className="flex h-8 w-8 items-center justify-center rounded-[5px] text-[var(--luma-muted)] hover:text-[var(--luma-pink)]"
                  >
                    <Trash2 size={15} />
                  </button>
                ) : (
                  <TrackOverflowMenu track={track} cb={cb} />
                )}
              </div>
            </div>
          );
        })}
      </div>
    </div>
  );
}

/* ============================================================================
 * 1. Search Results View (100% clean single-column tracks + entity cards)
 * ============================================================================ */
export interface StudioSearchResultsViewProps {
  query: string;
  searching: boolean;
  searchResultsCurrent: boolean;
  online: boolean;
  searchCategory: "all" | "songs" | "artists" | "albums";
  searchArtists: SearchEntity[];
  searchAlbums: SearchEntity[];
  tracks: Track[];
  searchHasMore: { tracks: boolean; artists: boolean; albums: boolean };
  searchPage: number;
  searchError: string | null;
  cb: TrackRowCallbacks;
  onSetCategory: (cat: "all" | "songs" | "artists" | "albums") => void;
  onOpenArtist: (name: string, id?: string) => void;
  onOpenAlbum: (album: SearchEntity) => void;
  onLoadMore: () => void;
  onRetry: () => void;
  onClearSearch: () => void;
}

export function StudioSearchResultsView({
  query,
  searching,
  searchResultsCurrent,
  online,
  searchCategory,
  searchArtists,
  searchAlbums,
  tracks,
  searchHasMore,
  searchPage,
  searchError,
  cb,
  onSetCategory,
  onOpenArtist,
  onOpenAlbum,
  onLoadMore,
  onRetry,
  onClearSearch,
}: StudioSearchResultsViewProps) {
  const categories = [
    [
      "all",
      "All",
      searchResultsCurrent
        ? tracks.length + searchArtists.length + searchAlbums.length
        : 0,
    ],
    ["songs", "Songs", searchResultsCurrent ? tracks.length : 0],
    ["artists", "Artists", searchResultsCurrent ? searchArtists.length : 0],
    ["albums", "Albums", searchResultsCurrent ? searchAlbums.length : 0],
  ] as const;

  const visibleTracks =
    searchCategory === "all" ? tracks.slice(0, 12) : tracks;
  const resultCount = categories.find(([id]) => id === searchCategory)?.[2] ?? 0;
  const showEmpty = searchResultsCurrent && !searching && !searchError && resultCount === 0;
  const hasMoreEntities = searchCategory === "artists" ? searchHasMore.artists : searchCategory === "albums" && searchHasMore.albums;

  return (
    <div className="space-y-6 pb-8">
      <header className="flex flex-col gap-2 sm:flex-row sm:items-end sm:justify-between">
        <div>
          <h1 className="break-words font-display text-2xl sm:text-3xl font-bold tracking-tight text-[var(--luma-ink)]">
            Results for “{query}”
          </h1>
        </div>
        {online && searching && (
          <span
            role="status"
            className="font-mono text-xs text-[var(--luma-muted)]"
          >
            Searching catalog…
          </span>
        )}
      </header>

      {/* Filter Bar */}
      <nav
        aria-label="Filter search results"
        className="luma-scroll flex items-center gap-2 overflow-x-auto border-b border-[var(--luma-border)] pb-3"
      >
        {categories.map(([cat, label, count]) => {
          const active = searchCategory === cat;
          return (
            <button
              key={cat}
              type="button"
              aria-pressed={active}
              onClick={() => onSetCategory(cat)}
              className={`inline-flex h-8 shrink-0 items-center gap-1.5 rounded-[6px] border px-3 text-xs font-medium transition-colors ${
                active
                  ? "border-[var(--luma-ink)]/35 bg-[var(--luma-surface-hover)] font-semibold text-[var(--luma-ink)]"
                  : "border-[var(--luma-border)] bg-[var(--luma-surface)] text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
              }`}
            >
              <span>{label}</span>
              {searchResultsCurrent && (searchCategory === "all" || searchCategory === "songs" || active) && (
                <span className="font-mono text-[10px] tabular-nums opacity-75">{count}</span>
              )}
            </button>
          );
        })}
      </nav>

      {/* Loading Skeleton */}
      {online && searching && !searchResultsCurrent && (
        <div className="space-y-2" aria-hidden="true">
          {Array.from({ length: 6 }, (_, idx) => (
            <div
              key={idx}
              className="h-14 rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] motion-safe:animate-pulse"
            />
          ))}
        </div>
      )}

      {(!online || searchError) && (
        <div className="community-state" role="status">
          <p className="font-semibold text-[var(--luma-ink)]">{online ? "Catalog search unavailable" : "You’re offline"}</p>
          <p>{online ? searchError : searchResultsCurrent ? "Showing results already loaded. Reconnect to search the catalog again." : "Reconnect to search the catalog. Downloads and local files are available offline."}</p>
          {online && <button type="button" className="community-control" onClick={onRetry}>Try again</button>}
        </div>
      )}

      {showEmpty && (
        <StudioTrackTable
          tracks={[]}
          cb={cb}
          emptyIcon={<Search size={18} />}
          emptyTitle={searchCategory === "all" ? "No matches found" : `No matching ${searchCategory}`}
          emptyDescription="Try another title, artist, or album name."
          emptyActionLabel={searchCategory === "all" ? "Try again" : "View all results"}
          onEmptyAction={searchCategory === "all" ? onRetry : () => onSetCategory("all")}
        />
      )}

      {/* Artists Section */}
      {searchResultsCurrent &&
        searchCategory !== "songs" &&
        searchCategory !== "albums" &&
        searchArtists.length > 0 && (
          <section aria-label="Matching artists" className="space-y-3">
            <div className="flex items-center justify-between">
              <h2 className="font-display text-base sm:text-lg font-bold text-[var(--luma-ink)]">
                Artists
              </h2>
              {searchCategory === "all" && searchArtists.length > 3 && (
                <button
                  type="button"
                  onClick={() => onSetCategory("artists")}
                  className="text-xs font-medium text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
                >
                  View all ({searchArtists.length})
                </button>
              )}
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-2.5">
              {searchArtists
                .slice(0, searchCategory === "all" ? 3 : searchArtists.length)
                .map((entity) => (
                  <button
                    key={`art-${entity.id}`}
                    type="button"
                    onClick={() => onOpenArtist(entity.title, entity.id)}
                    className="flex items-center gap-3 rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] p-3 text-left transition-colors hover:bg-[var(--luma-surface-hover)]"
                  >
                    <TrackArtwork
                      cover={entity.cover}
                      alt={entity.title}
                      width={52}
                      height={52}
                      className="h-12 w-12 shrink-0 rounded-full object-cover"
                    />
                    <span className="min-w-0 flex-1">
                      <small className="block font-mono text-[10px] uppercase text-[var(--luma-muted)]">
                        Artist
                      </small>
                      <strong className="block truncate text-sm font-semibold text-[var(--luma-ink)]">
                        {entity.title}
                      </strong>
                      {entity.subtitle && (
                        <em className="block truncate not-italic text-xs text-[var(--luma-muted)]">
                          {entity.subtitle}
                        </em>
                      )}
                    </span>
                    <ChevronRight size={15} className="shrink-0 text-[var(--luma-muted)]" />
                  </button>
                ))}
            </div>
          </section>
        )}

      {/* Albums Section */}
      {searchResultsCurrent &&
        searchCategory !== "songs" &&
        searchCategory !== "artists" &&
        searchAlbums.length > 0 && (
          <section aria-label="Matching albums" className="space-y-3">
            <div className="flex items-center justify-between">
              <h2 className="font-display text-base sm:text-lg font-bold text-[var(--luma-ink)]">
                Albums
              </h2>
              {searchCategory === "all" && searchAlbums.length > 4 && (
                <button
                  type="button"
                  onClick={() => onSetCategory("albums")}
                  className="text-xs font-medium text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
                >
                  View all ({searchAlbums.length})
                </button>
              )}
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-2.5">
              {searchAlbums
                .slice(0, searchCategory === "all" ? 4 : searchAlbums.length)
                .map((entity) => (
                  <button
                    key={`alb-${entity.id}`}
                    type="button"
                    onClick={() => onOpenAlbum(entity)}
                    className="flex items-center gap-3 rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] p-3 text-left transition-colors hover:bg-[var(--luma-surface-hover)]"
                  >
                    <TrackArtwork
                      cover={entity.cover}
                      alt={entity.title}
                      width={52}
                      height={52}
                      fallbackType="disc"
                      fallbackLabel={entity.title}
                      className="h-12 w-12 shrink-0 rounded-[5px] object-cover"
                    />
                    <span className="min-w-0 flex-1">
                      <small className="block font-mono text-[10px] uppercase text-[var(--luma-muted)]">
                        Album
                      </small>
                      <strong className="block line-clamp-1 text-sm font-semibold text-[var(--luma-ink)]">
                        {entity.title}
                      </strong>
                      <em className="block truncate not-italic text-xs text-[var(--luma-muted)]">
                        {entity.artist}
                      </em>
                    </span>
                    <ChevronRight size={15} className="shrink-0 text-[var(--luma-muted)]" />
                  </button>
                ))}
            </div>
          </section>
        )}

      {/* Songs Section (Clean Single-Column Track Table) */}
      {searchResultsCurrent && tracks.length > 0 &&
        (searchCategory === "all" || searchCategory === "songs") && (
          <section aria-label="Matching songs" className="space-y-3">
            <div className="flex items-center justify-between">
              <h2 className="font-display text-base sm:text-lg font-bold text-[var(--luma-ink)]">
                Songs
              </h2>
              <span className="font-mono text-xs text-[var(--luma-muted)]">
                {tracks.length}
                {searchHasMore.tracks ? "+" : ""} matches
              </span>
            </div>

            <StudioTrackTable tracks={visibleTracks} cb={cb} />

            {searchCategory === "all" && tracks.length > 12 && (
              <button
                type="button"
                onClick={() => onSetCategory("songs")}
                className="inline-flex h-9 items-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-4 text-xs font-medium text-[var(--luma-ink)] hover:bg-[var(--luma-surface-hover)]"
              >
                <span>View all {tracks.length}+ songs</span>
                <ChevronRight size={14} />
              </button>
            )}

            {online && !searchError && searchCategory === "songs" &&
              searchHasMore.tracks &&
              searchPage < 3 && (
                <button
                  type="button"
                  disabled={searching}
                  onClick={onLoadMore}
                  className="inline-flex h-9 items-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-4 text-xs font-medium text-[var(--luma-ink)] hover:bg-[var(--luma-surface-hover)] disabled:opacity-50"
                >
                  <span>{searching ? "Finding more songs…" : "Load more songs"}</span>
                  <ChevronRight size={14} />
                </button>
              )}
          </section>
        )}
      {online && !searchError && searchResultsCurrent && hasMoreEntities && searchPage < 3 && (
        <button type="button" className="community-control" disabled={searching} onClick={onLoadMore}>
          {searching ? "Loading more…" : `Load more ${searchCategory}`}
        </button>
      )}
    </div>
  );
}

/* ============================================================================
 * 2. Songs View (For you / Recently played / Liked songs + 2-to-5 col cards)
 * ============================================================================ */
export interface StudioSongsViewProps {
  songsCollection: "for-you" | "recent" | "liked";
  tracks: Track[];
  songsLimit: number;
  loading: boolean;
  moreLoading: boolean;
  canLoadMore: boolean;
  cb: TrackRowCallbacks;
  onChangeCollection: (col: "for-you" | "recent" | "liked") => void;
  onShuffleAll: () => void;
  onLoadMore: () => void;
  onNavigateBrowse: () => void;
}

export function StudioSongsView({
  songsCollection,
  tracks,
  songsLimit,
  loading,
  moreLoading,
  canLoadMore,
  cb,
  onChangeCollection,
  onShuffleAll,
  onLoadMore,
  onNavigateBrowse,
}: StudioSongsViewProps) {
  const visible = tracks.slice(0, songsLimit);

  return (
    <div className="space-y-6 pb-8">
      <div className="flex flex-col gap-3 sm:flex-row sm:items-end sm:justify-between">
        <div>
          <p className="font-mono text-[10px] uppercase tracking-[0.14em] text-[var(--luma-muted)]">
            Catalog &amp; Rotation
          </p>
          <h1 className="mt-0.5 font-display text-2xl sm:text-3xl font-bold tracking-tight text-[var(--luma-ink)]">
            Songs
          </h1>
        </div>

        <button
          type="button"
          onClick={onShuffleAll}
          className="inline-flex h-9 items-center justify-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-3.5 text-xs font-semibold text-[var(--luma-ink)] transition-colors hover:bg-[var(--luma-surface-hover)]"
        >
          <Shuffle size={13} />
          <span>Shuffle all</span>
        </button>
      </div>

      {/* Tabs */}
      <div
        role="tablist"
        aria-label="Song views"
        className="flex items-center gap-6 border-b border-[var(--luma-border)] pb-2.5"
      >
        {(
          [
            { id: "for-you", label: "For you" },
            { id: "recent", label: "Recently played" },
            { id: "liked", label: "Liked songs" },
          ] as const
        ).map((tab) => {
          const active = songsCollection === tab.id;
          return (
            <button
              key={tab.id}
              type="button"
              role="tab"
              aria-selected={active}
              onClick={() => onChangeCollection(tab.id)}
              className={`relative pb-2.5 -mb-[11px] text-xs sm:text-sm font-medium transition-colors whitespace-nowrap ${
                active
                  ? "font-semibold text-[var(--luma-ink)]"
                  : "text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
              }`}
            >
              {tab.label}
              {active && (
                <motion.span
                  layoutId="luma-studio-songs-tab"
                  transition={{ duration: 0.15 }}
                  className="absolute bottom-0 left-0 right-0 h-[2px] bg-[var(--luma-ink)]"
                />
              )}
            </button>
          );
        })}
      </div>

      {loading && visible.length === 0 ? (
        <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 xl:grid-cols-5 gap-4">
          {Array.from({ length: 10 }, (_, idx) => (
            <div
              key={idx}
              className="aspect-square rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] animate-pulse"
            />
          ))}
        </div>
      ) : visible.length === 0 ? (
        <StudioTrackTable
          tracks={[]}
          cb={cb}
          emptyIcon={<ListMusic size={18} />}
          emptyTitle="No songs in this view yet"
          emptyDescription="Play or like songs on LUMA and they will appear here."
          emptyActionLabel="Explore Home"
          onEmptyAction={onNavigateBrowse}
        />
      ) : (
        <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 xl:grid-cols-5 gap-4">
          {visible.map((track) => {
            const isActive = track.videoId === cb.currentVideoId;
            const liked = cb.isTrackLiked(track);

            return (
              <article
                key={`${songsCollection}-${track.videoId}`}
                className="group flex flex-col justify-between rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] p-2.5 transition-colors hover:bg-[var(--luma-surface-hover)]"
              >
                <div>
                  <div className="relative mb-2.5 aspect-square overflow-hidden rounded-[6px] bg-[var(--luma-canvas)]">
                    <HapticButton
                      feedback="play"
                      onClick={() => cb.onPlayTrack(track)}
                      aria-label={`Play ${track.title} by ${track.artist}`}
                      className="block h-full w-full"
                    >
                      <TrackArtwork
                        cover={track.cover}
                        videoId={track.videoId}
                        alt={track.title}
                        width={260}
                        height={260}
                        className="h-full w-full object-cover transition-transform duration-200 group-hover:scale-[1.03]"
                      />
                    </HapticButton>
                    <button
                      type="button"
                      onClick={() => cb.onPlayTrack(track)}
                      aria-label={isActive && cb.playing ? "Pause" : "Play"}
                      className={`absolute bottom-2 right-2 flex h-8.5 w-8.5 items-center justify-center rounded-full transition-opacity ${
                        isActive && cb.playing
                          ? "bg-[var(--luma-lime)] text-[var(--luma-lime-ink)] opacity-100"
                          : "bg-[var(--luma-ink)] text-[var(--luma-canvas)] opacity-90 sm:opacity-0 sm:group-hover:opacity-100"
                      }`}
                    >
                      {isActive && cb.playing ? (
                        <Pause size={13} fill="currentColor" />
                      ) : (
                        <Play size={13} fill="currentColor" className="translate-x-[0.5px]" />
                      )}
                    </button>
                  </div>

                  {/* Full-width title & artist so names never squish next to buttons */}
                  <h3 className="line-clamp-2 text-xs sm:text-[13px] font-semibold leading-snug text-[var(--luma-ink)]">
                    {track.title}
                  </h3>
                  <p className="mt-0.5 truncate text-[11px] text-[var(--luma-muted)]">
                    {track.artist}
                  </p>
                  {track.reason && (
                    <small className="mt-1 block line-clamp-2 text-[10.5px] leading-snug text-[var(--luma-muted)]">
                      {track.reason}
                    </small>
                  )}
                </div>

                {/* Actions cleanly below metadata */}
                <div className="mt-2 flex items-center justify-between border-t border-[var(--luma-border)] pt-1.5">
                  <div className="flex items-center gap-0.5">
                    <HapticButton
                      feedback="heart"
                      onClick={() => cb.onToggleLike(track)}
                      aria-label={liked ? "Unlike" : "Like"}
                      aria-pressed={liked}
                      className={`flex h-7.5 w-7.5 items-center justify-center rounded-[5px] ${
                        liked
                          ? "text-[var(--luma-pink)]"
                          : "text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
                      }`}
                    >
                      <Heart size={14} fill={liked ? "currentColor" : "none"} />
                    </HapticButton>

                    <PlaylistPicker
                      track={track}
                      playlists={cb.playlists}
                      darkMode={cb.darkMode}
                      onAdd={cb.onSaveToPlaylist}
                      onSaveForLater={cb.onSaveForLater}
                      onCreate={cb.onCreatePlaylistWithTrack}
                      triggerLabel="Add to playlist"
                    >
                      <button
                        type="button"
                        aria-label={`Add ${track.title} to playlist`}
                        className="flex h-7.5 w-7.5 items-center justify-center rounded-[5px] text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
                      >
                        <Plus size={14} />
                      </button>
                    </PlaylistPicker>
                  </div>

                  <TrackOverflowMenu track={track} cb={cb} />
                </div>
              </article>
            );
          })}
        </div>
      )}

      {canLoadMore && (
        <div>
          <button
            type="button"
            disabled={moreLoading}
            onClick={onLoadMore}
            className="inline-flex h-9 items-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-4 text-xs font-medium text-[var(--luma-ink)] hover:bg-[var(--luma-surface-hover)] disabled:opacity-50"
          >
            <span>{moreLoading ? "Finding more songs…" : "Load more songs"}</span>
            <ChevronRight size={14} />
          </button>
        </div>
      )}
    </div>
  );
}

/* ============================================================================
 * 3. Collection Views (Favorites, Recently Played, Downloads, Local Files, Selected Playlist)
 * ============================================================================ */
export interface StudioCollectionViewProps {
  activeNav: AppView;
  tracks: Track[];
  likedTotalCount: number;
  favoriteLimit: number;
  offlineEntries: OfflineEntry[];
  offlineStorageText: string;
  offlineCollectionBusy: boolean;
  offlineTransfer: string | null;
  networkOnline: boolean;
  localFilesCount: number;
  localFilesLoading: boolean;
  localFilesSaving: boolean;
  localFilesNotice: string;
  localFilesError: string;
  localFilesInputRef: RefObject<HTMLInputElement | null>;
  localFolderInputRef: RefObject<HTMLInputElement | null>;
  selectedPlaylist: Playlist | null;
  publishingPlaylistId: string | null;
  communityPlaylistNotice: string;
  playlistTrackQuery: string;
  playlistTrackFilter: "all" | "liked" | "downloaded";
  cb: TrackRowCallbacks;
  onNavigate: (view: AppView) => void;
  onSaveLibraryOffline: () => void;
  onShowMoreFavorites: () => void;
  onImportLocalFiles: (files: FileList | null) => void;
  onPlaySelectedPlaylist: () => void;
  onFocusSearchForPlaylist: () => void;
  onEditPlaylist: (playlist: Playlist) => void;
  onSharePlaylist: (playlist: Playlist) => void;
  onTogglePublishPlaylist: (playlist: Playlist) => void;
  onDeletePlaylist: (playlist: Playlist) => void;
  onPlaylistQueryChange: (q: string) => void;
  onPlaylistFilterChange: (f: "all" | "liked" | "downloaded") => void;
}

export function StudioCollectionView({
  activeNav,
  tracks,
  likedTotalCount,
  favoriteLimit,
  offlineEntries,
  offlineStorageText,
  offlineCollectionBusy,
  offlineTransfer,
  networkOnline,
  localFilesCount,
  localFilesLoading,
  localFilesSaving,
  localFilesNotice,
  localFilesError,
  localFilesInputRef,
  localFolderInputRef,
  selectedPlaylist,
  publishingPlaylistId,
  communityPlaylistNotice,
  playlistTrackQuery,
  playlistTrackFilter,
  cb,
  onNavigate,
  onSaveLibraryOffline,
  onShowMoreFavorites,
  onImportLocalFiles,
  onPlaySelectedPlaylist,
  onFocusSearchForPlaylist,
  onEditPlaylist,
  onSharePlaylist,
  onTogglePublishPlaylist,
  onDeletePlaylist,
  onPlaylistQueryChange,
  onPlaylistFilterChange,
}: StudioCollectionViewProps) {
  // Selected Playlist Detail Mode
  if (selectedPlaylist && activeNav === "Library") {
    const hasPlaylistFilter = Boolean(playlistTrackQuery.trim()) || playlistTrackFilter !== "all";
    return (
      <div className="space-y-6 pb-8">
        <button
          type="button"
          onClick={() => onNavigate("Playlists")}
          className="inline-flex items-center gap-1.5 text-xs font-medium text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
        >
          <ChevronLeft size={14} />
          <span>Back to playlists</span>
        </button>

        <section className="flex flex-col sm:flex-row sm:items-center gap-5 rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] p-4 sm:p-6">
          <div className="flex h-28 w-28 sm:h-36 sm:w-36 shrink-0 items-center justify-center overflow-hidden rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] text-[var(--luma-muted)]">
            {selectedPlaylist.coverUrl || selectedPlaylist.tracks[0]?.cover ? (
              <TrackArtwork
                cover={selectedPlaylist.coverUrl || selectedPlaylist.tracks[0]!.cover}
                videoId={selectedPlaylist.tracks[0]?.videoId}
                alt={selectedPlaylist.name}
                width={160}
                height={160}
                className="h-full w-full object-cover"
              />
            ) : (
              <ListMusic size={30} />
            )}
          </div>

          <div className="min-w-0 flex-1 space-y-2.5">
            <p className="font-mono text-[10px] uppercase tracking-[0.14em] text-[var(--luma-muted)]">
              Playlist · {selectedPlaylist.tracks.length}{" "}
              {selectedPlaylist.tracks.length === 1 ? "track" : "tracks"} · {selectedPlaylist.published ? "Public on Luma" : "Private"}
            </p>
            <h1 className="font-display text-2xl sm:text-3xl font-bold tracking-tight text-[var(--luma-ink)]">
              {selectedPlaylist.name}
            </h1>
            {selectedPlaylist.description && (
              <p className="text-xs leading-relaxed text-[var(--luma-muted)]">
                {selectedPlaylist.description}
              </p>
            )}

            <div className="flex flex-wrap items-center gap-2 pt-1">
              <button
                type="button"
                disabled={!selectedPlaylist.tracks.length}
                onClick={onPlaySelectedPlaylist}
                className="inline-flex h-9 items-center gap-1.5 rounded-[6px] bg-[var(--luma-lime)] px-4 text-xs font-semibold text-[var(--luma-lime-ink)] disabled:opacity-40"
              >
                <Play size={13} fill="currentColor" />
                <span>Play playlist</span>
              </button>
              <button
                type="button"
                onClick={onFocusSearchForPlaylist}
                className="inline-flex h-9 items-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] px-3 text-xs font-medium text-[var(--luma-ink)] hover:bg-[var(--luma-surface-hover)]"
              >
                <Plus size={13} />
                <span>Add songs</span>
              </button>
              <button
                type="button"
                onClick={() => onEditPlaylist(selectedPlaylist)}
                className="inline-flex h-9 items-center rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] px-3 text-xs font-medium text-[var(--luma-ink)] hover:bg-[var(--luma-surface-hover)]"
              >
                Edit
              </button>
              {selectedPlaylist.published && <button
                type="button"
                disabled={publishingPlaylistId === selectedPlaylist.id}
                onClick={() => onSharePlaylist(selectedPlaylist)}
                className="inline-flex h-9 items-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] px-3 text-xs font-medium text-[var(--luma-ink)] hover:bg-[var(--luma-surface-hover)]"
              >
                <Share2 size={13} />
                <span>Share link</span>
              </button>}
              <button
                type="button"
                disabled={publishingPlaylistId === selectedPlaylist.id}
                onClick={() => onTogglePublishPlaylist(selectedPlaylist)}
                className="inline-flex h-9 items-center rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] px-3 text-xs font-medium text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
              >
                {selectedPlaylist.published ? "Make private" : "Publish to Community"}
              </button>
              <button
                type="button"
                disabled={publishingPlaylistId === selectedPlaylist.id}
                onClick={() => onDeletePlaylist(selectedPlaylist)}
                className="inline-flex h-9 items-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] px-3 text-xs font-medium text-[var(--luma-muted)] hover:text-[var(--luma-pink)]"
              >
                <Trash2 size={13} />
                <span>Delete</span>
              </button>
            </div>

            {communityPlaylistNotice && (
              <p role="status" className="text-xs text-[var(--luma-muted)]">
                {communityPlaylistNotice}
              </p>
            )}
          </div>
        </section>

        {/* Filter bar inside playlist */}
        <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2.5">
          <label className="flex h-10 flex-1 max-w-sm items-center gap-2 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-3 focus-within:outline-2 focus-within:outline-offset-2 focus-within:outline-[var(--luma-muted)]">
            <Search size={14} className="text-[var(--luma-muted)]" aria-hidden="true" />
            <input
              type="search"
              aria-label="Filter songs in this playlist"
              value={playlistTrackQuery}
              onChange={(e) => onPlaylistQueryChange(e.target.value)}
              placeholder="Filter tracks in this playlist…"
              className="w-full bg-transparent text-[16px] sm:text-xs text-[var(--luma-ink)] placeholder:text-[var(--luma-muted)] focus:outline-none"
            />
            {playlistTrackQuery && (
              <button
                type="button"
                onClick={() => onPlaylistQueryChange("")}
                aria-label="Clear filter"
              >
                <X size={13} className="text-[var(--luma-muted)]" />
              </button>
            )}
          </label>

          <div className="flex flex-wrap items-center gap-1.5" role="group" aria-label="Playlist filters">
            {(["all", "liked", "downloaded"] as const).map((f) => (
              <button
                key={f}
                type="button"
                aria-pressed={playlistTrackFilter === f}
                onClick={() => onPlaylistFilterChange(f)}
                className={`h-8 rounded-[6px] border px-2.5 text-xs font-medium capitalize ${
                  playlistTrackFilter === f
                    ? "border-[var(--luma-ink)]/35 bg-[var(--luma-surface-hover)] text-[var(--luma-ink)]"
                    : "border-[var(--luma-border)] bg-[var(--luma-surface)] text-[var(--luma-muted)]"
                }`}
              >
                {f}
              </button>
            ))}
          </div>
        </div>

        <StudioTrackTable
          tracks={tracks}
          cb={cb}
          emptyIcon={<ListMusic size={18} />}
          emptyTitle={hasPlaylistFilter ? "No songs match these filters" : "This playlist is empty"}
          emptyDescription={hasPlaylistFilter ? "Clear the filters to see all songs in this playlist." : "Search the catalog to add songs without interrupting playback."}
          emptyActionLabel={hasPlaylistFilter ? "Clear filters" : "Add songs"}
          onEmptyAction={hasPlaylistFilter ? () => { onPlaylistQueryChange(""); onPlaylistFilterChange("all"); } : onFocusSearchForPlaylist}
        />
      </div>
    );
  }

  const isFavorites = activeNav === "Favorite Songs" || activeNav === "Library";
  const isDownloads = activeNav === "Downloads";
  const isLocal = activeNav === "Local Files";
  const isRecent = activeNav === "Recently Played";

  const title = isFavorites
    ? "Favorite songs"
    : isDownloads
    ? "Downloads"
    : isLocal
    ? "Local files"
    : "Recently played";

  const subtitle = isFavorites
    ? `${likedTotalCount} saved ${likedTotalCount === 1 ? "song" : "songs"}`
    : isDownloads
    ? `${offlineEntries.length} offline ${
        offlineEntries.length === 1 ? "track" : "tracks"
      }${offlineStorageText ? ` · ${offlineStorageText}` : ""}`
    : isLocal
    ? localFilesLoading
      ? "Indexing local audio…"
      : `${localFilesCount} private device ${
          localFilesCount === 1 ? "track" : "tracks"
        }`
    : `${tracks.length} recent ${tracks.length === 1 ? "play" : "plays"}`;

  const displayTracks = isDownloads
    ? offlineEntries.map((entry) => entry.track)
    : isFavorites
    ? tracks.slice(0, favoriteLimit)
    : tracks;

  return (
    <div className="space-y-6 pb-8">
      <header className="flex flex-col gap-3 sm:flex-row sm:items-end sm:justify-between">
        <div>
          <p className="font-mono text-[10px] uppercase tracking-[0.14em] text-[var(--luma-muted)]">
            Personal Library
          </p>
          <h1 className="mt-0.5 font-display text-2xl sm:text-3xl font-bold tracking-tight text-[var(--luma-ink)]">
            {title}
          </h1>
          <p className="mt-1 text-xs text-[var(--luma-muted)]">{subtitle}</p>
        </div>

        {isFavorites && (
          <button
            type="button"
            disabled={!networkOnline || offlineCollectionBusy || likedTotalCount === 0}
            onClick={onSaveLibraryOffline}
            className="inline-flex h-9 items-center justify-center gap-2 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-3.5 text-xs font-semibold text-[var(--luma-ink)] transition-colors hover:bg-[var(--luma-surface-hover)] disabled:opacity-45"
          >
            <Download size={14} />
            <span>
              {offlineCollectionBusy ? "Saving offline…" : "Download liked songs"}
            </span>
          </button>
        )}

        {isLocal && (
          <div className="flex flex-wrap items-center gap-2">
            <input
              ref={localFilesInputRef}
              type="file"
              hidden
              accept="audio/*,.aac,.aif,.aiff,.alac,.flac,.m4a,.mp3,.oga,.ogg,.opus,.wav,.weba,.wma"
              multiple
              onChange={(e) => onImportLocalFiles(e.target.files)}
            />
            <input
              ref={localFolderInputRef}
              type="file"
              hidden
              accept="audio/*,.aac,.aif,.aiff,.alac,.flac,.m4a,.mp3,.oga,.ogg,.opus,.wav,.weba,.wma"
              multiple
              onChange={(e) => onImportLocalFiles(e.target.files)}
              {...({ webkitdirectory: "", directory: "" } as Record<string, string>)}
            />
            <button
              type="button"
              disabled={localFilesSaving}
              onClick={() => localFolderInputRef.current?.click()}
              className="inline-flex h-9 items-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-3.5 text-xs font-semibold text-[var(--luma-ink)] hover:bg-[var(--luma-surface-hover)]"
            >
              <Plus size={14} />
              <span>{localFilesSaving ? "Importing…" : "Choose folder"}</span>
            </button>
            <button
              type="button"
              disabled={localFilesSaving}
              onClick={() => localFilesInputRef.current?.click()}
              className="inline-flex h-9 items-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-3.5 text-xs font-medium text-[var(--luma-ink)] hover:bg-[var(--luma-surface-hover)]"
            >
              <span>Choose audio files</span>
            </button>
          </div>
        )}
      </header>

      {offlineTransfer && (
        <div
          role="status"
          className="rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-4 py-2.5 text-xs text-[var(--luma-ink)]"
        >
          {offlineTransfer}
        </div>
      )}

      {(localFilesNotice || localFilesError) && isLocal && (
        <div
          role={localFilesError ? "alert" : "status"}
          className="rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-4 py-2.5 text-xs text-[var(--luma-muted)]"
        >
          {localFilesError || localFilesNotice}
        </div>
      )}

      <StudioTrackTable
        tracks={displayTracks}
        cb={cb}
        emptyIcon={
          isFavorites ? (
            <Heart size={18} />
          ) : isDownloads ? (
            <Download size={18} />
          ) : isLocal ? (
            <FileAudio size={18} />
          ) : (
            <Clock3 size={18} />
          )
        }
        emptyTitle={
          isFavorites
            ? "No liked songs yet"
            : isDownloads
            ? "No offline tracks saved"
            : isLocal
            ? "No local audio files indexed"
            : "No recent listening history"
        }
        emptyDescription={
          isFavorites
            ? "Tap the heart icon on any track to keep it in your library."
            : isDownloads
            ? "Save songs offline from any track menu to listen without a connection."
            : isLocal
            ? "Audio files stay private inside this browser and are never uploaded."
            : isRecent
            ? "Tracks you play during your sessions will appear here."
            : undefined
        }
        emptyActionLabel={isLocal ? undefined : "Explore music"}
        onEmptyAction={isLocal ? undefined : () => onNavigate("Browse")}
      />

      {isFavorites && tracks.length > favoriteLimit && (
        <div>
          <button
            type="button"
            onClick={onShowMoreFavorites}
            className="inline-flex h-9 items-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-4 text-xs font-medium text-[var(--luma-ink)] hover:bg-[var(--luma-surface-hover)]"
          >
            <span>
              Show {Math.min(30, tracks.length - favoriteLimit)} more liked songs
            </span>
          </button>
        </div>
      )}
    </div>
  );
}

/* ============================================================================
 * 4. Albums, Artists, Radio & Detail Views
 * ============================================================================ */
export function StudioAlbumsView({
  albumGroups,
  albumLimit,
  moreLoading,
  onOpenTrackAlbum,
  onLoadMore,
}: {
  albumGroups: Track[];
  albumLimit: number;
  moreLoading: boolean;
  onOpenTrackAlbum: (track: Track) => void;
  onLoadMore: () => void;
}) {
  return (
    <div className="space-y-6 pb-8">
      <header>
        <p className="font-mono text-[10px] uppercase tracking-[0.14em] text-[var(--luma-muted)]">
          Catalog Releases
        </p>
        <h1 className="mt-0.5 font-display text-2xl sm:text-3xl font-bold tracking-tight text-[var(--luma-ink)]">
          Albums
        </h1>
      </header>

      <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-6 gap-4">
        {albumGroups.slice(0, albumLimit).map((track) => {
          const key = track.albumId || `${track.album}-${track.artist}`;
          return (
            <button
              key={key}
              type="button"
              onClick={() => onOpenTrackAlbum(track)}
              className="group text-left"
            >
              <div className="relative mb-2 aspect-square overflow-hidden rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)]">
                <TrackArtwork
                  cover={track.cover}
                  videoId={track.videoId}
                  alt={track.album || track.title}
                  width={240}
                  height={240}
                  className="h-full w-full object-cover transition-transform duration-200 group-hover:scale-[1.03]"
                />
              </div>
              <strong className="block line-clamp-2 text-xs font-semibold leading-snug text-[var(--luma-ink)]">
                {track.album || track.title}
              </strong>
              <span className="mt-0.5 block truncate text-[11px] text-[var(--luma-muted)]">
                {track.artist}
              </span>
            </button>
          );
        })}
      </div>

      <div>
        <button
          type="button"
          disabled={moreLoading}
          onClick={onLoadMore}
          className="inline-flex h-9 items-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-4 text-xs font-medium text-[var(--luma-ink)] hover:bg-[var(--luma-surface-hover)] disabled:opacity-50"
        >
          <span>{moreLoading ? "Finding more albums…" : "Load more albums"}</span>
          <ChevronRight size={14} />
        </button>
      </div>
    </div>
  );
}

export function StudioArtistsView({
  popularArtists,
  artistLimit,
  moreLoading,
  onOpenArtist,
  onLoadMore,
}: {
  popularArtists: StudioPopularArtist[];
  artistLimit: number;
  moreLoading: boolean;
  onOpenArtist: (name: string) => void;
  onLoadMore: () => void;
}) {
  return (
    <div className="space-y-6 pb-8">
      <header>
        <p className="font-mono text-[10px] uppercase tracking-[0.14em] text-[var(--luma-muted)]">
          Catalog Directory
        </p>
        <h1 className="mt-0.5 font-display text-2xl sm:text-3xl font-bold tracking-tight text-[var(--luma-ink)]">
          Artists
        </h1>
      </header>

      <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-6 gap-4">
        {popularArtists.slice(0, artistLimit).map(({ name, track }) => (
          <button
            key={name}
            type="button"
            onClick={() => onOpenArtist(name)}
            className="group flex flex-col items-center rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] p-4 text-center transition-colors hover:bg-[var(--luma-surface-hover)]"
          >
            <div className="mb-3 h-24 w-24 overflow-hidden rounded-full border border-[var(--luma-border)] bg-[var(--luma-canvas)]">
              <TrackArtwork
                cover={track.cover}
                videoId={track.videoId}
                alt={name}
                width={140}
                height={140}
                className="h-full w-full object-cover transition-transform duration-200 group-hover:scale-105"
              />
            </div>
            <strong className="line-clamp-2 text-xs sm:text-sm font-semibold leading-snug text-[var(--luma-ink)]">
              {name}
            </strong>
            <span className="mt-0.5 text-[11px] text-[var(--luma-muted)]">
              Artist
            </span>
          </button>
        ))}
      </div>

      <div>
        <button
          type="button"
          disabled={moreLoading}
          onClick={onLoadMore}
          className="inline-flex h-9 items-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-4 text-xs font-medium text-[var(--luma-ink)] hover:bg-[var(--luma-surface-hover)] disabled:opacity-50"
        >
          <span>{moreLoading ? "Finding artists…" : "Load more artists"}</span>
          <ChevronRight size={14} />
        </button>
      </div>
    </div>
  );
}

export function StudioRadioView({
  radioStyle,
  radioStyleLoading,
  radioStyleError,
  styleStations,
  moreLoading,
  onSelectStyle,
  onStartRadio,
  onLoadMore,
}: {
  radioStyle: string;
  radioStyleLoading: boolean;
  radioStyleError: string;
  styleStations: Track[];
  moreLoading: boolean;
  onSelectStyle: (style: string) => void;
  onStartRadio: (station: Track) => void;
  onLoadMore: () => void;
}) {
  const styles = [
    "For you",
    "Pop",
    "Urban",
    "R&B",
    "Electronic",
    "Indie",
    "Chill",
    "Workout",
  ];

  return (
    <div className="space-y-6 pb-8">
      <header>
        <p className="font-mono text-[10px] uppercase tracking-[0.14em] text-[var(--luma-muted)]">
          Continuous Broadcast
        </p>
        <h1 className="mt-0.5 font-display text-2xl sm:text-3xl font-bold tracking-tight text-[var(--luma-ink)]">
          Radio stations
        </h1>
      </header>

      <div className="luma-scroll flex items-center gap-2 overflow-x-auto border-b border-[var(--luma-border)] pb-3">
        {styles.map((style) => {
          const active = radioStyle === style;
          return (
            <button
              key={style}
              type="button"
              aria-pressed={active}
              onClick={() => onSelectStyle(style)}
              className={`h-8 shrink-0 rounded-[6px] border px-3 text-xs font-medium transition-colors ${
                active
                  ? "border-[var(--luma-ink)]/35 bg-[var(--luma-surface-hover)] font-semibold text-[var(--luma-ink)]"
                  : "border-[var(--luma-border)] bg-[var(--luma-surface)] text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
              }`}
            >
              {style}
            </button>
          );
        })}
      </div>

      {radioStyleLoading ? (
        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-3">
          {Array.from({ length: 6 }, (_, idx) => (
            <div
              key={idx}
              className="h-24 rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] animate-pulse"
            />
          ))}
        </div>
      ) : radioStyleError || styleStations.length === 0 ? (
        <div className="rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] p-6 space-y-3">
          <p className="text-xs text-[var(--luma-muted)]">
            {radioStyleError || "No stations are available for this style right now."}
          </p>
          <button
            type="button"
            onClick={() => onSelectStyle(radioStyle)}
            className="inline-flex h-8 items-center rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] px-3 text-xs font-medium text-[var(--luma-ink)]"
          >
            Try again
          </button>
        </div>
      ) : (
        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-3">
          {styleStations.map((station) => (
            <button
              key={`${station.artist}-${station.videoId}`}
              type="button"
              onClick={() => onStartRadio(station)}
              className="flex items-center gap-3.5 rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] p-3 text-left transition-colors hover:bg-[var(--luma-surface-hover)]"
            >
              <TrackArtwork
                cover={station.cover}
                videoId={station.videoId}
                alt={station.title}
                width={64}
                height={64}
                className="h-14 w-14 shrink-0 rounded-[6px] object-cover"
              />
              <span className="min-w-0 flex-1">
                <small className="block font-mono text-[10px] uppercase tracking-wider text-[var(--luma-muted)]">
                  Start station
                </small>
                <strong className="block truncate text-sm font-semibold text-[var(--luma-ink)]">
                  {station.artist} Radio
                </strong>
                <em className="block truncate not-italic text-xs text-[var(--luma-muted)]">
                  Seed: {station.title}
                </em>
              </span>
              <Radio size={16} className="shrink-0 text-[var(--luma-muted)]" />
            </button>
          ))}
        </div>
      )}

      <div>
        <button
          type="button"
          disabled={moreLoading}
          onClick={onLoadMore}
          className="inline-flex h-9 items-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-4 text-xs font-medium text-[var(--luma-ink)] hover:bg-[var(--luma-surface-hover)] disabled:opacity-50"
        >
          <span>{moreLoading ? "Tuning stations…" : "Load more stations"}</span>
          <ChevronRight size={14} />
        </button>
      </div>
    </div>
  );
}

export function StudioArtistDetailView({
  artistName,
  artistCover,
  artistLoading,
  artistError,
  artistReleases,
  tracks,
  searching,
  searchResultsCurrent,
  cb,
  onBack,
  onRetry,
  onOpenAlbum,
}: {
  artistName: string;
  artistCover: string;
  artistLoading: boolean;
  artistError: string | null;
  artistReleases: SearchEntity[];
  tracks: Track[];
  searching: boolean;
  searchResultsCurrent: boolean;
  cb: TrackRowCallbacks;
  onBack: () => void;
  onRetry: () => void;
  onOpenAlbum: (album: SearchEntity) => void;
}) {
  return (
    <div className="space-y-7 pb-8">
      <button
        type="button"
        onClick={onBack}
        className="inline-flex items-center gap-1.5 text-xs font-medium text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
      >
        <ChevronLeft size={14} />
        <span>Back</span>
      </button>

      <div className="flex flex-col sm:flex-row sm:items-center gap-5 rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] p-5">
        <div className="h-24 w-24 sm:h-32 sm:w-32 shrink-0 overflow-hidden rounded-full border border-[var(--luma-border)] bg-[var(--luma-canvas)]">
          <TrackArtwork
            cover={artistCover}
            videoId={tracks[0]?.videoId}
            alt={artistName}
            width={160}
            height={160}
            className="h-full w-full object-cover"
          />
        </div>
        <div className="space-y-2">
          <p className="font-mono text-[10px] uppercase tracking-[0.14em] text-[var(--luma-muted)]">
            Artist Profile
          </p>
          <h1 className="font-display text-2xl sm:text-3xl font-bold tracking-tight text-[var(--luma-ink)]">
            {artistName}
          </h1>
          <p className="text-xs text-[var(--luma-muted)]">
            {searchResultsCurrent ? `${tracks.length} popular tracks` : "Loading catalog…"}
          </p>
          <button
            type="button"
            disabled={!tracks[0]}
            onClick={() => tracks[0] && cb.onPlayTrack(tracks[0])}
            className="inline-flex h-9 items-center gap-1.5 rounded-[6px] bg-[var(--luma-lime)] px-4 text-xs font-semibold text-[var(--luma-lime-ink)] disabled:opacity-40"
          >
            <Play size={13} fill="currentColor" />
            <span>Play artist</span>
          </button>
        </div>
      </div>

      {/* Popular Songs */}
      <section className="space-y-3">
        <h2 className="font-display text-lg font-bold text-[var(--luma-ink)]">
          Popular tracks
        </h2>
        {!searchResultsCurrent && searching ? (
          <div className="space-y-2">
            {Array.from({ length: 5 }, (_, idx) => (
              <div
                key={idx}
                className="h-14 rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] animate-pulse"
              />
            ))}
          </div>
        ) : (
          <StudioTrackTable tracks={tracks.slice(0, 12)} cb={cb} />
        )}
      </section>

      {/* Discography */}
      <section className="space-y-3">
        <h2 className="font-display text-lg font-bold text-[var(--luma-ink)]">
          Discography
        </h2>
        {artistLoading ? (
          <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-6 gap-3.5">
            {Array.from({ length: 6 }, (_, idx) => (
              <div
                key={idx}
                className="aspect-square rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] animate-pulse"
              />
            ))}
          </div>
        ) : artistError ? (
          <div className="flex items-center gap-3 rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] p-4 text-xs text-[var(--luma-muted)]">
            <span>{artistError}</span>
            <button
              type="button"
              onClick={onRetry}
              className="rounded-[5px] border border-[var(--luma-border)] px-2.5 py-1 text-[var(--luma-ink)]"
            >
              Retry
            </button>
          </div>
        ) : artistReleases.length > 0 ? (
          <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-6 gap-3.5">
            {artistReleases.map((album) => (
              <button
                key={album.id || `${album.title}-${album.year || ""}`}
                type="button"
                onClick={() => album.id && onOpenAlbum(album)}
                className="group text-left"
              >
                <div className="mb-2 aspect-square overflow-hidden rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)]">
                  <TrackArtwork
                    cover={album.cover}
                    alt={album.title}
                    width={220}
                    height={220}
                    fallbackType="disc"
                    fallbackLabel={album.title}
                    className="h-full w-full object-cover transition-transform duration-200 group-hover:scale-[1.03]"
                  />
                </div>
                <strong className="block line-clamp-2 text-xs font-semibold text-[var(--luma-ink)]">
                  {album.title}
                </strong>
                <span className="mt-0.5 block text-[11px] text-[var(--luma-muted)]">
                  {album.year ? `Album · ${album.year}` : "Album"}
                </span>
              </button>
            ))}
          </div>
        ) : (
          <p className="text-xs text-[var(--luma-muted)]">
            No albums listed for this artist.
          </p>
        )}
      </section>
    </div>
  );
}

export function StudioAlbumDetailView({
  selectedAlbum,
  albumRelease,
  albumLoading,
  albumError,
  returnLabel,
  cb,
  onBack,
  onOpenArtist,
  onPlayAlbumTrack,
}: {
  selectedAlbum: SearchEntity;
  albumRelease: AlbumRelease | null;
  albumLoading: boolean;
  albumError: string | null;
  returnLabel: string;
  cb: TrackRowCallbacks;
  onBack: () => void;
  onOpenArtist: (artist: string) => void;
  onPlayAlbumTrack: (index: number) => void;
}) {
  const tracks = albumRelease?.tracks || [];

  return (
    <div className="space-y-6 pb-8">
      <button
        type="button"
        onClick={onBack}
        className="inline-flex items-center gap-1.5 text-xs font-medium text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
      >
        <ChevronLeft size={14} />
        <span>{returnLabel}</span>
      </button>

      <div className="flex flex-col sm:flex-row sm:items-center gap-5 rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] p-5">
        <div className="h-32 w-32 sm:h-40 sm:w-40 shrink-0 overflow-hidden rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-canvas)]">
          <TrackArtwork
            cover={albumRelease?.cover || selectedAlbum.cover}
            videoId={tracks[0]?.videoId}
            alt={selectedAlbum.title}
            width={200}
            height={200}
            className="h-full w-full object-cover"
          />
        </div>
        <div className="space-y-2">
          <p className="font-mono text-[10px] uppercase tracking-[0.14em] text-[var(--luma-muted)]">
            Album{albumRelease?.year ? ` · ${albumRelease.year}` : ""}
          </p>
          <h1 className="font-display text-2xl sm:text-3xl font-bold tracking-tight text-[var(--luma-ink)]">
            {albumRelease?.title || selectedAlbum.title}
          </h1>
          <button
            type="button"
            onClick={() => onOpenArtist(albumRelease?.artist || selectedAlbum.artist)}
            className="text-sm font-medium text-[var(--luma-ink)] hover:underline"
          >
            {albumRelease?.artist || selectedAlbum.artist}
          </button>
          <p
            className="text-xs text-[var(--luma-muted)]"
            aria-live="polite"
            aria-atomic="true"
          >
            {albumLoading
              ? "Loading songs…"
              : albumError
                ? "Album unavailable"
                : `${tracks.length} ${tracks.length === 1 ? "song" : "songs"}`}
          </p>
          <button
            type="button"
            disabled={albumLoading || Boolean(albumError) || !tracks.length}
            onClick={() => onPlayAlbumTrack(0)}
            aria-busy={albumLoading}
            className="inline-flex h-9 items-center gap-1.5 rounded-[6px] bg-[var(--luma-lime)] px-4 text-xs font-semibold text-[var(--luma-lime-ink)] disabled:opacity-40"
          >
            <Play size={13} fill="currentColor" />
            <span>{albumLoading ? "Loading album…" : "Play album"}</span>
          </button>
        </div>
      </div>

      {albumLoading ? (
        <div className="space-y-2">
          {Array.from({ length: 6 }, (_, idx) => (
            <div
              key={idx}
              className="h-14 rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] animate-pulse"
            />
          ))}
        </div>
      ) : albumError ? (
        <div className="rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] p-4 text-xs text-[var(--luma-muted)]">
          {albumError}
        </div>
      ) : tracks.length === 0 ? (
        <div
          role="status"
          className="rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-6 py-12 text-center"
        >
          <h2 className="font-display text-base font-bold text-[var(--luma-ink)]">
            No playable songs found
          </h2>
          <p className="mx-auto mt-1 max-w-md text-xs leading-relaxed text-[var(--luma-muted)]">
            The catalog returned no playable tracks for this album. Try another release or return to the artist.
          </p>
        </div>
      ) : (
        <StudioTrackTable
          tracks={tracks}
          cb={{
            ...cb,
            onPlayTrack: (track) => {
              const idx = tracks.findIndex((t) => t.videoId === track.videoId);
              if (idx >= 0) onPlayAlbumTrack(idx);
              else cb.onPlayTrack(track);
            },
          }}
        />
      )}
    </div>
  );
}
