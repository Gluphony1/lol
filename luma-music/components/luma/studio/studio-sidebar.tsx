"use client";

import { useEffect, useState } from "react";
import {
  ChevronRight,
  Clock3,
  Disc3,
  Download,
  FileAudio,
  Globe,
  Heart,
  Home,
  ListMusic,
  Mic2,
  Music2,
  PanelLeftClose,
  PanelLeftOpen,
  Pause,
  Play,
  Plus,
  Radio,
  SlidersHorizontal,
} from "lucide-react";
import { BrandMark } from "@/components/luma/brand-mark";
import { ListenerAvatar } from "@/components/luma/listener-avatar";
import { TrackArtwork } from "@/components/luma/track-artwork";
import type { Playlist, Track } from "@/features/music/domain/models";
import type { AppView } from "@/features/music/lib/app-route";

export interface StudioSidebarProps {
  activeNav: AppView;
  selectedPlaylistId: string | null;
  currentTrack: Track;
  isPlaying: boolean;
  likedCount: number;
  downloadedCount: number;
  playlists: Playlist[];
  viewerName: string;
  viewerAvatar: string;
  profileAccent: string;
  topArtist: string;
  googleSynced: boolean;
  onNavigate: (view: AppView) => void;
  onOpenPlaylist: (playlistId: string) => void;
  onCreatePlaylist: () => void;
  onOpenNowPlaying: () => void;
  onTogglePlayback: () => void;
}

const PRIMARY_ITEMS: { view: AppView; label: string; icon: typeof Home }[] = [
  { view: "Browse", label: "Home", icon: Home },
  { view: "Songs", label: "Songs", icon: Music2 },
  { view: "Albums", label: "Albums", icon: Disc3 },
  { view: "Artists", label: "Artists", icon: Mic2 },
  { view: "Radio", label: "Radio", icon: Radio },
];

const LIBRARY_ITEMS: { view: AppView; label: string; icon: typeof Clock3 }[] = [
  { view: "Recently Played", label: "Recently Played", icon: Clock3 },
  { view: "Favorite Songs", label: "Favorites", icon: Heart },
  { view: "Playlists", label: "Playlists", icon: ListMusic },
  { view: "Downloads", label: "Downloads", icon: Download },
  { view: "Local Files", label: "Local Files", icon: FileAudio },
  { view: "Community playlists", label: "Community", icon: Globe },
];

const SIDEBAR_STORAGE_KEY = "luma:sidebar-collapsed";

export function StudioSidebar({
  activeNav,
  selectedPlaylistId,
  currentTrack,
  isPlaying,
  likedCount,
  downloadedCount,
  playlists,
  viewerName,
  viewerAvatar,
  profileAccent,
  topArtist,
  googleSynced,
  onNavigate,
  onOpenPlaylist,
  onCreatePlaylist,
  onOpenNowPlaying,
  onTogglePlayback,
}: StudioSidebarProps) {
  const [collapsed, setCollapsed] = useState(false);

  useEffect(() => {
    try {
      if (window.localStorage.getItem(SIDEBAR_STORAGE_KEY) === "true") {
        setCollapsed(true);
      }
    } catch {
      /* Ignore storage errors */
    }
  }, []);

  const toggleCollapsed = () => {
    setCollapsed((prev) => {
      const next = !prev;
      try {
        window.localStorage.setItem(SIDEBAR_STORAGE_KEY, String(next));
      } catch {
        /* Keep in-memory state if storage is unavailable */
      }
      return next;
    });
  };

  return (
    <aside
      aria-label="Primary navigation"
      className={`hidden lg:flex shrink-0 flex-col border-r border-[var(--luma-border)] bg-[var(--luma-sidebar)] select-none transition-[width] duration-150 ${
        collapsed ? "w-[68px]" : "w-[244px]"
      }`}
    >
      {/* Brand Header */}
      <div
        className={`flex h-14 shrink-0 items-center border-b border-[var(--luma-border)] ${
          collapsed ? "justify-center px-2" : "justify-between px-3.5"
        }`}
      >
        <button
          type="button"
          onClick={() => onNavigate("Browse")}
          title="LUMA Home"
          aria-label="LUMA Home"
          className="flex items-center gap-2.5 text-left transition-opacity duration-150 hover:opacity-85 whitespace-nowrap shrink-0"
        >
          <BrandMark size={22} isPlaying={isPlaying} />
          {!collapsed && (
            <span className="flex items-center gap-2">
              <span className="font-display text-[15px] font-bold tracking-[0.14em] text-[var(--luma-ink)]">
                LUMA
              </span>
              <span className="rounded-[4px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-1.5 py-0.5 font-mono text-[9px] uppercase tracking-wider text-[var(--luma-muted)]">
                {isPlaying ? "ON AIR" : "DECK"}
              </span>
            </span>
          )}
        </button>

        {!collapsed && (
          <button
            type="button"
            onClick={toggleCollapsed}
            title="Collapse sidebar"
            aria-label="Collapse sidebar"
            className="flex h-7 w-7 items-center justify-center rounded-[6px] text-[var(--luma-muted)] transition-colors hover:bg-[var(--luma-surface-hover)] hover:text-[var(--luma-ink)]"
          >
            <PanelLeftClose size={15} />
          </button>
        )}
      </div>

      {/* Expand toggle when compact */}
      {collapsed && (
        <div className="flex justify-center border-b border-[var(--luma-border)] py-2">
          <button
            type="button"
            onClick={toggleCollapsed}
            title="Expand sidebar"
            aria-label="Expand sidebar"
            className="flex h-8 w-8 items-center justify-center rounded-[6px] text-[var(--luma-muted)] transition-colors hover:bg-[var(--luma-surface-hover)] hover:text-[var(--luma-ink)]"
          >
            <PanelLeftOpen size={15} />
          </button>
        </div>
      )}

      {/* Active Mini-Deck */}
      <div className={collapsed ? "px-2 pt-2.5" : "px-3 pt-3"}>
        {collapsed ? (
          <button
            type="button"
            onClick={onOpenNowPlaying}
            title={`${currentTrack.title} · ${currentTrack.artist}`}
            aria-label={`Open Now Playing: ${currentTrack.title}`}
            className="group relative mx-auto flex h-10 w-10 items-center justify-center overflow-hidden rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)]"
          >
            <TrackArtwork
              cover={currentTrack.cover}
              videoId={currentTrack.videoId}
              alt=""
              width={40}
              height={40}
              className="h-full w-full object-cover"
            />
          </button>
        ) : (
          <div className="flex items-center gap-2 rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] p-2">
            <button
              type="button"
              onClick={onOpenNowPlaying}
              title={`Open ${currentTrack.title}`}
              className="flex min-w-0 flex-1 items-center gap-2.5 text-left"
            >
              <TrackArtwork
                cover={currentTrack.cover}
                videoId={currentTrack.videoId}
                alt=""
                width={34}
                height={34}
                className="h-[34px] w-[34px] shrink-0 rounded-[5px] object-cover"
              />
              <span className="min-w-0 flex-1">
                <strong className="block truncate text-xs font-semibold text-[var(--luma-ink)]">
                  {currentTrack.title}
                </strong>
                <small className="block truncate text-[11px] text-[var(--luma-muted)]">
                  {currentTrack.artist}
                </small>
              </span>
            </button>
            <button
              type="button"
              onClick={onTogglePlayback}
              aria-label={isPlaying ? "Pause current track" : "Play current track"}
              aria-pressed={isPlaying}
              className={`flex h-7 w-7 shrink-0 items-center justify-center rounded-full transition-colors ${
                isPlaying
                  ? "bg-[var(--luma-lime)] text-[var(--luma-lime-ink)]"
                  : "border border-[var(--luma-border)] bg-[var(--luma-canvas)] text-[var(--luma-ink)] hover:bg-[var(--luma-surface-hover)]"
              }`}
            >
              {isPlaying ? (
                <Pause size={12} fill="currentColor" />
              ) : (
                <Play size={12} fill="currentColor" className="translate-x-[0.5px]" />
              )}
            </button>
          </div>
        )}
      </div>

      {/* Scrollable Navigation */}
      <div
        className={`luma-scroll flex-1 min-h-0 overflow-y-auto ${
          collapsed ? "px-2 py-3 space-y-3" : "px-3 py-3 space-y-5"
        }`}
      >
        {/* Discover */}
        <div>
          {!collapsed && (
            <p className="px-2.5 pb-1.5 font-mono text-[10px] font-medium uppercase tracking-[0.12em] text-[var(--luma-muted)]">
              Discover
            </p>
          )}
          <nav aria-label="Discover music" className="space-y-0.5">
            {PRIMARY_ITEMS.map(({ view, label, icon: Icon }) => {
              const isActive = activeNav === view && !selectedPlaylistId;
              return (
                <button
                  key={view}
                  type="button"
                  onClick={() => onNavigate(view)}
                  title={collapsed ? label : undefined}
                  aria-label={label}
                  aria-current={isActive ? "page" : undefined}
                  className={`flex w-full items-center rounded-[6px] transition-colors duration-150 whitespace-nowrap ${
                    collapsed
                      ? "h-9 justify-center px-0"
                      : "h-8.5 gap-2.5 px-2.5 text-[13px]"
                  } ${
                    isActive
                      ? "border border-[var(--luma-border)] bg-[var(--luma-surface-hover)] font-semibold text-[var(--luma-ink)]"
                      : "border border-transparent font-medium text-[var(--luma-muted)] hover:bg-[var(--luma-surface)] hover:text-[var(--luma-ink)]"
                  }`}
                >
                  <Icon
                    size={15}
                    strokeWidth={isActive ? 2.1 : 1.75}
                    className="shrink-0"
                  />
                  {!collapsed && <span className="truncate">{label}</span>}
                </button>
              );
            })}
          </nav>
        </div>

        {/* Library */}
        <div>
          {!collapsed && (
            <p className="px-2.5 pb-1.5 font-mono text-[10px] font-medium uppercase tracking-[0.12em] text-[var(--luma-muted)]">
              Library
            </p>
          )}
          <nav aria-label="Personal library" className="space-y-0.5">
            {LIBRARY_ITEMS.map(({ view, label, icon: Icon }) => {
              const isActive =
                (activeNav === view && !selectedPlaylistId) ||
                (view === "Favorite Songs" && activeNav === "Library" && !selectedPlaylistId);
              const badge =
                view === "Favorite Songs" && likedCount > 0
                  ? likedCount
                  : view === "Downloads" && downloadedCount > 0
                  ? downloadedCount
                  : null;

              return (
                <button
                  key={view}
                  type="button"
                  onClick={() => onNavigate(view)}
                  title={collapsed ? label : undefined}
                  aria-label={label}
                  aria-current={isActive ? "page" : undefined}
                  className={`flex w-full items-center rounded-[6px] transition-colors duration-150 whitespace-nowrap ${
                    collapsed
                      ? "h-9 justify-center px-0"
                      : "h-8.5 justify-between gap-2 px-2.5 text-[13px]"
                  } ${
                    isActive
                      ? "border border-[var(--luma-border)] bg-[var(--luma-surface-hover)] font-semibold text-[var(--luma-ink)]"
                      : "border border-transparent font-medium text-[var(--luma-muted)] hover:bg-[var(--luma-surface)] hover:text-[var(--luma-ink)]"
                  }`}
                >
                  <span className="flex min-w-0 items-center gap-2.5">
                    <Icon
                      size={15}
                      strokeWidth={isActive ? 2.1 : 1.75}
                      className="shrink-0"
                    />
                    {!collapsed && <span className="truncate">{label}</span>}
                  </span>
                  {!collapsed && badge !== null && (
                    <span className="font-mono text-[11px] tabular-nums text-[var(--luma-muted)]">
                      {badge}
                    </span>
                  )}
                </button>
              );
            })}
          </nav>
        </div>

        {/* Playlists Quick List */}
        <div className="border-t border-[var(--luma-border)] pt-3">
          {collapsed ? (
            <div className="flex justify-center">
              <button
                type="button"
                onClick={onCreatePlaylist}
                title="New playlist"
                aria-label="New playlist"
                className="flex h-9 w-9 items-center justify-center rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] text-[var(--luma-muted)] transition-colors hover:bg-[var(--luma-surface-hover)] hover:text-[var(--luma-ink)]"
              >
                <Plus size={15} />
              </button>
            </div>
          ) : (
            <div className="space-y-1.5">
              <div className="flex items-center justify-between px-2.5">
                <button
                  type="button"
                  onClick={() => onNavigate("Playlists")}
                  className="font-mono text-[10px] font-medium uppercase tracking-[0.12em] text-[var(--luma-muted)] hover:text-[var(--luma-ink)]"
                >
                  Playlists ({playlists.length})
                </button>
                <button
                  type="button"
                  onClick={onCreatePlaylist}
                  title="New playlist"
                  aria-label="New playlist"
                  className="flex h-6 w-6 items-center justify-center rounded-[5px] border border-[var(--luma-border)] bg-[var(--luma-surface)] text-[var(--luma-muted)] transition-colors hover:bg-[var(--luma-surface-hover)] hover:text-[var(--luma-ink)]"
                >
                  <Plus size={13} />
                </button>
              </div>
              {playlists.length > 0 && (
                <div className="space-y-0.5">
                  {playlists.slice(0, 5).map((playlist) => {
                    const isSelected = selectedPlaylistId === playlist.id;
                    return (
                      <button
                        key={playlist.id}
                        type="button"
                        onClick={() => onOpenPlaylist(playlist.id)}
                        className={`flex w-full items-center justify-between gap-2 rounded-[6px] px-2.5 py-1.5 text-left text-xs transition-colors ${
                          isSelected
                            ? "bg-[var(--luma-surface-hover)] font-semibold text-[var(--luma-ink)]"
                            : "text-[var(--luma-muted)] hover:bg-[var(--luma-surface)] hover:text-[var(--luma-ink)]"
                        }`}
                      >
                        <span className="truncate">{playlist.name}</span>
                        <span className="shrink-0 font-mono text-[10px] tabular-nums opacity-70">
                          {playlist.tracks.length}
                        </span>
                      </button>
                    );
                  })}
                </div>
              )}
            </div>
          )}
        </div>

        {/* LUMA Studio / Founder Pass */}
        <div className="border-t border-[var(--luma-border)] pt-3">
          {collapsed ? (
            <div className="flex justify-center">
              <button
                type="button"
                onClick={() => onNavigate("Studio")}
                title="LUMA Studio · Founder Pass"
                aria-label="LUMA Studio · Founder Pass"
                aria-current={activeNav === "Studio" ? "page" : undefined}
                className={`flex h-9 w-9 items-center justify-center rounded-[6px] border transition-colors ${
                  activeNav === "Studio"
                    ? "border-[var(--luma-ink)]/40 bg-[var(--luma-surface-hover)] text-[var(--luma-ink)]"
                    : "border-[var(--luma-border)] bg-[var(--luma-surface)] text-[var(--luma-muted)] hover:bg-[var(--luma-surface-hover)] hover:text-[var(--luma-ink)]"
                }`}
              >
                <SlidersHorizontal size={15} />
              </button>
            </div>
          ) : (
            <button
              type="button"
              onClick={() => onNavigate("Studio")}
              aria-current={activeNav === "Studio" ? "page" : undefined}
              className={`flex w-full items-center justify-between gap-2.5 rounded-[8px] border p-2.5 text-left transition-colors ${
                activeNav === "Studio"
                  ? "border-[var(--luma-ink)]/35 bg-[var(--luma-surface-hover)] text-[var(--luma-ink)]"
                  : "border-[var(--luma-border)] bg-[var(--luma-surface)] text-[var(--luma-ink)] hover:bg-[var(--luma-surface-hover)]"
              }`}
            >
              <span className="flex min-w-0 items-center gap-2.5">
                <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-[5px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] text-[var(--luma-ink)]">
                  <SlidersHorizontal size={13} />
                </span>
                <span className="min-w-0">
                  <strong className="block text-xs font-semibold leading-tight">
                    LUMA Studio
                  </strong>
                  <small className="block text-[11px] text-[var(--luma-muted)]">
                    Founder Pass &amp; skins
                  </small>
                </span>
              </span>
              <ChevronRight size={14} className="shrink-0 text-[var(--luma-muted)]" />
            </button>
          )}
        </div>
      </div>

      {/* Listener Profile Footer */}
      <div className="border-t border-[var(--luma-border)] p-2.5">
        <button
          type="button"
          onClick={() => onNavigate("Profile")}
          title={collapsed ? `${viewerName} · Listening profile` : undefined}
          aria-label={`Open listening profile for ${viewerName}`}
          aria-current={activeNav === "Profile" ? "page" : undefined}
          className={`flex w-full items-center rounded-[6px] transition-colors ${
            collapsed
              ? "justify-center p-1.5"
              : "justify-between gap-2.5 px-2 py-1.5"
          } ${
            activeNav === "Profile"
              ? "bg-[var(--luma-surface-hover)] text-[var(--luma-ink)]"
              : "hover:bg-[var(--luma-surface)] text-[var(--luma-ink)]"
          }`}
        >
          <span className="flex min-w-0 items-center gap-2.5">
            <span className="relative shrink-0">
              <ListenerAvatar
                src={viewerAvatar}
                name={viewerName}
                size={32}
                accent={profileAccent}
              />
              {googleSynced && (
                <span
                  title="Synced with Google"
                  className="absolute -bottom-0.5 -right-0.5 h-2.5 w-2.5 rounded-full border-2 border-[var(--luma-sidebar)] bg-[var(--luma-ink)]"
                />
              )}
            </span>
            {!collapsed && (
              <span className="min-w-0 text-left">
                <strong className="block truncate text-xs font-semibold text-[var(--luma-ink)]">
                  {viewerName}
                </strong>
                <small className="block truncate text-[11px] text-[var(--luma-muted)]">
                  {topArtist ? `${topArtist} in rotation` : "Personal library"}
                </small>
              </span>
            )}
          </span>
          {!collapsed && (
            <ChevronRight size={14} className="shrink-0 text-[var(--luma-muted)]" />
          )}
        </button>
      </div>
    </aside>
  );
}
