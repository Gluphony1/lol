"use client";

import type { CSSProperties, KeyboardEvent, ReactNode, RefObject } from "react";
import {
  AudioLines,
  Bell,
  ChevronRight,
  Download,
  Moon,
  Search,
  SlidersHorizontal,
  Sun,
  X,
} from "lucide-react";
import { BrandMark } from "@/components/luma/brand-mark";
import { ListenerAvatar } from "@/components/luma/listener-avatar";
import { TrackArtwork } from "@/components/luma/track-artwork";
import type { VisualizerMode } from "@/components/luma/frequency-visualizer";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuLabel,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from "@/components/ui/dropdown-menu";
import {
  Popover,
  PopoverContent,
  PopoverTrigger,
} from "@/components/ui/popover";
import type { SearchSuggestion, Viewer } from "@/features/music/domain/models";
import type { AppView } from "@/features/music/lib/app-route";

export interface StudioTopBarProps {
  query: string;
  searching: boolean;
  searchFocused: boolean;
  searchActiveIndex: number;
  searchSuggestions: SearchSuggestion[];
  searchShellRef: RefObject<HTMLDivElement | null>;
  darkMode: boolean;
  playing: boolean;
  detailOpen: boolean;
  activeNav: AppView;
  visualizerOpen: boolean;
  visualizerMode: VisualizerMode;
  isStandalonePwa: boolean;
  unreadNotificationCount: number;
  notificationPanelContent: ReactNode;
  viewerName: string;
  viewerAvatar: string;
  profileAccent: string;
  fallbackMascotId?: string;
  viewer: Viewer | null;
  canManageReports: boolean;
  onQueryChange: (value: string) => void;
  onClearSearch: () => void;
  onSearchFocus: () => void;
  onSearchBlur: () => void;
  onSearchKeyDown: (event: KeyboardEvent<HTMLInputElement>) => void;
  onSearchHoverIndex: (index: number) => void;
  onChooseSuggestion: (suggestion: SearchSuggestion) => void;
  onViewAllResults: () => void;
  onNavigate: (view: AppView) => void;
  onOpenNowPlaying: () => void;
  onInstall: () => void;
  onOpenVisualizer: () => void;
  onToggleTheme: () => void;
  onOpenProfileModal: () => void;
  googleAccountStatusLabel: string;
  googleReconnectLabel: string;
  googleReconnectBusy: boolean;
  onConnectGoogle: () => void;
  onDisconnectGoogle?: () => void;
  onOpenSettings: () => void;
  onOpenReportCenter: () => void;
}

export function StudioTopBar({
  query,
  searching,
  searchFocused,
  searchActiveIndex,
  searchSuggestions,
  searchShellRef,
  darkMode,
  playing,
  detailOpen,
  activeNav,
  visualizerOpen,
  visualizerMode,
  isStandalonePwa,
  unreadNotificationCount,
  notificationPanelContent,
  viewerName,
  viewerAvatar,
  profileAccent,
  fallbackMascotId,
  viewer,
  canManageReports,
  onQueryChange,
  onClearSearch,
  onSearchFocus,
  onSearchBlur,
  onSearchKeyDown,
  onSearchHoverIndex,
  onChooseSuggestion,
  onViewAllResults,
  onNavigate,
  onOpenNowPlaying,
  onInstall,
  onOpenVisualizer,
  onToggleTheme,
  onOpenProfileModal,
  googleAccountStatusLabel,
  googleReconnectLabel,
  googleReconnectBusy,
  onConnectGoogle,
  onDisconnectGoogle,
  onOpenSettings,
  onOpenReportCenter,
}: StudioTopBarProps) {
  return (
    <header
      className="sticky top-0 z-30 flex shrink-0 items-center justify-between gap-2.5 border-b border-[var(--luma-border)] bg-[var(--luma-canvas)] px-3.5 sm:px-6 lg:px-8"
      style={{
        minHeight: "calc(56px + env(safe-area-inset-top, 0px))",
        paddingTop: "env(safe-area-inset-top, 0px)",
      }}
    >
      {/* Mobile Brand Mark */}
      <button
        type="button"
        onClick={() => onNavigate("Browse")}
        aria-label="LUMA Home"
        className="flex size-10 shrink-0 items-center justify-center rounded-md md:hidden"
      >
        <BrandMark size={25} isPlaying={playing} />
      </button>

      {/* Search Bar + Suggestions */}
      <div
        ref={searchShellRef}
        onBlurCapture={(event) => {
          if (!event.currentTarget.contains(event.relatedTarget as Node | null)) {
            onSearchBlur();
          }
        }}
        className="relative min-w-0 flex-1 max-w-xl"
      >
        <div
          className={`flex h-9 items-center gap-2 rounded-[6px] border px-3 transition-colors ${
            searchFocused
              ? "border-[var(--luma-ink)]/35 bg-[var(--luma-surface)]"
              : "border-[var(--luma-border)] bg-[var(--luma-surface)] hover:bg-[var(--luma-surface-hover)]"
          }`}
        >
          <Search
            size={15}
            aria-hidden="true"
            className="shrink-0 text-[var(--luma-muted)]"
          />
          <input
            value={query}
            onFocus={onSearchFocus}
            onKeyDown={onSearchKeyDown}
            onChange={(event) => onQueryChange(event.target.value)}
            placeholder="Search songs, albums, artists…"
            aria-label="Search music"
            role="combobox"
            aria-expanded={searchFocused}
            aria-controls="luma-studio-search-suggestions"
            aria-activedescendant={
              searchActiveIndex >= 0
                ? `luma-studio-suggestion-${searchActiveIndex}`
                : undefined
            }
            className="w-full min-w-0 bg-transparent text-[16px] sm:text-[13.5px] text-[var(--luma-ink)] placeholder:text-[var(--luma-muted)] focus:outline-none"
          />
          {query ? (
            <button
              type="button"
              onClick={onClearSearch}
              aria-label="Clear search"
              className="flex h-6 w-6 shrink-0 items-center justify-center rounded-[4px] text-[var(--luma-muted)] hover:bg-[var(--luma-surface-hover)] hover:text-[var(--luma-ink)]"
            >
              <X size={14} />
            </button>
          ) : (
            <kbd
              title="Focus search with Ctrl+K"
              className="hidden sm:inline-flex shrink-0 items-center rounded-[4px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] px-1.5 py-0.5 font-mono text-[10px] text-[var(--luma-muted)]"
            >
              Ctrl K
            </kbd>
          )}
        </div>

        {/* Search Suggestions Dropdown */}
        {searchFocused && (
          <div
            id="luma-studio-search-suggestions"
            aria-label="Search suggestions"
            className="fixed left-3 right-3 top-[calc(58px+env(safe-area-inset-top,0px))] sm:absolute sm:left-0 sm:right-0 sm:top-[calc(100%+6px)] z-50 overflow-hidden rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)]"
          >
            <div className="flex items-center justify-between border-b border-[var(--luma-border)] px-3.5 py-2 text-[11px]">
              <strong className="font-semibold text-[var(--luma-ink)]">
                {query ? "Top matches" : "Listen again"}
              </strong>
              <span className="font-mono text-[10px] text-[var(--luma-muted)]">
                {searching
                  ? "Searching…"
                  : query
                  ? `${searchSuggestions.length} matches`
                  : "From your history"}
              </span>
            </div>

            <div
              role="listbox"
              aria-label="Matching songs, artists and albums"
              className="luma-scroll max-h-[min(60dvh,360px)] divide-y divide-[var(--luma-border)] overflow-y-auto"
            >
              {searchSuggestions.map((suggestion, index) => {
                const isSelected = searchActiveIndex === index;
                return (
                  <button
                    key={`${suggestion.kind}-${suggestion.label}-${index}`}
                    id={`luma-studio-suggestion-${index}`}
                    type="button"
                    role="option"
                    aria-selected={isSelected}
                    onMouseDown={(event) => event.preventDefault()}
                    onMouseEnter={() => onSearchHoverIndex(index)}
                    onClick={() => onChooseSuggestion(suggestion)}
                    className={`flex w-full items-center gap-3 px-3.5 py-2.5 text-left transition-colors ${
                      isSelected
                        ? "bg-[var(--luma-surface-hover)]"
                        : "hover:bg-[var(--luma-surface-hover)]"
                    }`}
                  >
                    <TrackArtwork
                      cover={suggestion.cover}
                      videoId={
                        suggestion.kind === "track"
                          ? suggestion.track.videoId
                          : undefined
                      }
                      alt=""
                      width={40}
                      height={40}
                      className="h-10 w-10 shrink-0 rounded-[5px] object-cover"
                    />
                    <span className="min-w-0 flex-1">
                      <strong className="block truncate text-xs font-semibold text-[var(--luma-ink)]">
                        {suggestion.label}
                      </strong>
                      <small className="block truncate text-[11px] text-[var(--luma-muted)]">
                        {suggestion.description}
                      </small>
                    </span>
                    <span className="shrink-0 rounded-[4px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] px-1.5 py-0.5 font-mono text-[10px] uppercase text-[var(--luma-muted)]">
                      {suggestion.kind}
                    </span>
                  </button>
                );
              })}

              {searching && query && searchSuggestions.length === 0 && (
                <div
                  role="status"
                  aria-label={`Searching for ${query}`}
                  className="px-4 py-6 text-center text-xs text-[var(--luma-muted)]"
                >
                  Searching songs, albums, and artists…
                </div>
              )}

              {!searching && query && searchSuggestions.length === 0 && (
                <div className="flex items-center justify-center gap-2 px-4 py-6 text-xs text-[var(--luma-muted)]">
                  <Search size={15} />
                  <span>Press Enter to search the full catalog.</span>
                </div>
              )}

              {!query && searchSuggestions.length === 0 && (
                <div className="px-4 py-5 text-center text-xs text-[var(--luma-muted)]">
                  Type a song, artist, or album to search LUMA.
                </div>
              )}
            </div>

            {query && (
              <button
                type="button"
                onMouseDown={(event) => event.preventDefault()}
                onClick={onViewAllResults}
                className="flex w-full items-center justify-between border-t border-[var(--luma-border)] bg-[var(--luma-canvas)] px-3.5 py-2.5 text-xs font-semibold text-[var(--luma-ink)] transition-colors hover:bg-[var(--luma-surface-hover)]"
              >
                <span>View all search results</span>
                <ChevronRight size={14} />
              </button>
            )}
          </div>
        )}
      </div>

      {/* Right Utility Controls */}
      <div className="flex shrink-0 items-center gap-1.5 sm:gap-2">
        {activeNav !== "Browse" && detailOpen && (
          <button
            type="button"
            onClick={onOpenNowPlaying}
            className="hidden md:inline-flex h-8.5 items-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-2.5 text-xs font-medium text-[var(--luma-ink)] transition-colors hover:bg-[var(--luma-surface-hover)]"
          >
            <span>Now playing</span>
          </button>
        )}

        <button
          type="button"
          onClick={() => onNavigate("Studio")}
          aria-current={activeNav === "Studio" ? "page" : undefined}
          className={`hidden xl:inline-flex h-8.5 items-center gap-1.5 rounded-[6px] border px-3 text-xs font-semibold transition-colors ${
            activeNav === "Studio"
              ? "border-[var(--luma-ink)]/35 bg-[var(--luma-surface-hover)] text-[var(--luma-ink)]"
              : "border-[var(--luma-border)] bg-[var(--luma-surface)] text-[var(--luma-ink)] hover:bg-[var(--luma-surface-hover)]"
          }`}
        >
          <SlidersHorizontal size={13} />
          <span>Studio</span>
        </button>

        {!isStandalonePwa && (
          <button
            type="button"
            onClick={onInstall}
            className="hidden md:inline-flex h-8.5 items-center gap-1.5 rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-2.5 text-xs font-medium text-[var(--luma-muted)] transition-colors hover:bg-[var(--luma-surface-hover)] hover:text-[var(--luma-ink)]"
          >
            <Download size={13} />
            <span>Install app</span>
          </button>
        )}

        <button
          type="button"
          onClick={onOpenVisualizer}
          aria-label={`Open visualizer · ${visualizerMode}`}
          aria-pressed={visualizerOpen}
          title={`Visualizer · ${visualizerMode}`}
          className={`flex h-8.5 w-8.5 items-center justify-center rounded-[6px] border transition-colors ${
            visualizerOpen
              ? "border-[var(--luma-ink)]/35 bg-[var(--luma-surface-hover)] text-[var(--luma-ink)]"
              : "border-[var(--luma-border)] bg-[var(--luma-surface)] text-[var(--luma-muted)] hover:bg-[var(--luma-surface-hover)] hover:text-[var(--luma-ink)]"
          }`}
        >
          <AudioLines size={15} />
        </button>

        <button
          type="button"
          onClick={onToggleTheme}
          aria-label={darkMode ? "Switch to light theme" : "Switch to dark theme"}
          title={darkMode ? "Switch to light theme" : "Switch to dark theme"}
          className="flex h-8.5 w-8.5 items-center justify-center rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] text-[var(--luma-muted)] transition-colors hover:bg-[var(--luma-surface-hover)] hover:text-[var(--luma-ink)]"
        >
          {darkMode ? <Sun size={15} /> : <Moon size={15} />}
        </button>

        <Popover>
          <PopoverTrigger asChild>
            <button
              type="button"
              aria-label={`Notifications: ${unreadNotificationCount} unread`}
              className="relative flex h-8.5 w-8.5 items-center justify-center rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-surface)] text-[var(--luma-muted)] transition-colors hover:bg-[var(--luma-surface-hover)] hover:text-[var(--luma-ink)]"
            >
              <Bell size={15} />
              {unreadNotificationCount > 0 && (
                <span
                  aria-hidden="true"
                  className="absolute -right-1 -top-1 flex h-4 min-w-4 items-center justify-center rounded-full bg-[var(--luma-ink)] px-1 font-mono text-[9px] font-bold text-[var(--luma-canvas)]"
                >
                  {unreadNotificationCount > 9 ? "9+" : unreadNotificationCount}
                </span>
              )}
            </button>
          </PopoverTrigger>
          <PopoverContent
            align="end"
            className={`notification-panel w-[min(340px,calc(100vw-24px))] rounded-[8px] border p-4 shadow-none ${
              darkMode
                ? "is-dark border-zinc-800 bg-zinc-950 text-zinc-200"
                : "is-light border-zinc-300 bg-white text-zinc-900"
            }`}
          >
            {notificationPanelContent}
          </PopoverContent>
        </Popover>

        <DropdownMenu>
          <DropdownMenuTrigger asChild>
            <button
              type="button"
              style={{ "--profile-accent": profileAccent } as CSSProperties}
              aria-label={`Open profile menu · ${viewerName}`}
              aria-haspopup="menu"
              className="flex h-8.5 w-8.5 shrink-0 items-center justify-center rounded-full border border-[var(--luma-border)] transition-opacity hover:opacity-90"
            >
              <ListenerAvatar
                src={viewerAvatar}
                name={viewerName}
                size={32}
                accent={profileAccent}
                fallbackMascotId={fallbackMascotId}
              />
            </button>
          </DropdownMenuTrigger>
          <DropdownMenuContent
            align="end"
            sideOffset={8}
            className={`w-56 rounded-[6px] border p-1 shadow-none ${
              darkMode
                ? "border-zinc-800 bg-zinc-950 text-zinc-200"
                : "border-zinc-300 bg-white text-zinc-800"
            }`}
          >
            <DropdownMenuLabel className="px-3 py-2 text-xs font-semibold">
              {viewerName || "Listener"}
            </DropdownMenuLabel>
            <DropdownMenuSeparator
              className={darkMode ? "my-1 h-px bg-zinc-800" : "my-1 h-px bg-zinc-200"}
            />
            <DropdownMenuItem
              className="rounded-[4px] px-3 py-2 text-xs font-medium cursor-pointer"
              onSelect={() => onNavigate("Profile")}
            >
              Listening profile
            </DropdownMenuItem>
            <DropdownMenuItem
              className="rounded-[4px] px-3 py-2 text-xs font-medium cursor-pointer"
              onSelect={() => onNavigate("Studio")}
            >
              Studio
            </DropdownMenuItem>
            <DropdownMenuItem
              className="rounded-[4px] px-3 py-2 text-xs font-medium cursor-pointer"
              onSelect={onOpenProfileModal}
            >
              Listeners &amp; Google
            </DropdownMenuItem>
            <DropdownMenuLabel className="px-3 py-1.5 text-[10px] font-normal leading-relaxed text-zinc-500">
              Google sync · {googleAccountStatusLabel}
            </DropdownMenuLabel>
            <DropdownMenuItem
              className="rounded-[4px] px-3 py-2 text-xs font-medium cursor-pointer"
              disabled={googleReconnectBusy}
              onSelect={onConnectGoogle}
            >
              {googleReconnectLabel}
            </DropdownMenuItem>
            {onDisconnectGoogle && (
              <DropdownMenuItem
                className="rounded-[4px] px-3 py-2 text-xs font-medium cursor-pointer"
                onSelect={onDisconnectGoogle}
              >
                Disconnect Google account
              </DropdownMenuItem>
            )}
            <DropdownMenuItem
              className="rounded-[4px] px-3 py-2 text-xs font-medium cursor-pointer"
              onSelect={onOpenSettings}
            >
              Settings
            </DropdownMenuItem>
            <DropdownMenuItem
              className="rounded-[4px] px-3 py-2 text-xs font-medium cursor-pointer"
              onSelect={onOpenReportCenter}
            >
              Send feedback
            </DropdownMenuItem>
            {canManageReports && (
              <DropdownMenuItem
                asChild
                className="rounded-[4px] px-3 py-2 text-xs font-medium cursor-pointer"
              >
                <a href="/reports" target="_blank" rel="noopener noreferrer">
                  Manage tickets
                </a>
              </DropdownMenuItem>
            )}
            {viewer && (
              <>
                <DropdownMenuSeparator className={darkMode ? "my-1 h-px bg-zinc-800" : "my-1 h-px bg-zinc-200"} />
                <DropdownMenuItem asChild className="rounded-[4px] px-3 py-2 text-xs font-medium cursor-pointer">
                  <a href="/signout-with-chatgpt?return_to=/" target="_top">Sign out</a>
                </DropdownMenuItem>
              </>
            )}
          </DropdownMenuContent>
        </DropdownMenu>
      </div>
    </header>
  );
}
