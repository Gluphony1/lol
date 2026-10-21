"use client";

import Image from "next/image";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  Album,
  ArrowDown,
  ArrowUp,
  Bell,
  Camera,
  Check,
  Clock3,
  ChevronLeft,
  ChevronRight,
  Compass,
  Disc3,
  Download,
  Heart,
  FileAudio,
  Globe,
  ListMusic,
  Mic2,
  MoreHorizontal,
  Pause,
  Play,
  Plus,
  Radio,
  Repeat2,
  Search,
  Shuffle,
  SkipBack,
  SkipForward,
  Trash2,
  UploadCloud,
  UserRound,
  Volume2,
  X,
} from "lucide-react";

import { Button } from "@/components/ui/button";
import { Slider } from "@/components/ui/slider";
import {
  Tooltip,
  TooltipContent,
  TooltipProvider,
  TooltipTrigger,
} from "@/components/ui/tooltip";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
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
import {
  Sheet,
  SheetContent,
  SheetDescription,
  SheetHeader,
  SheetTitle,
} from "@/components/ui/sheet";
import { localAudioApi, streamUrl } from "@/features/music/data/luma-api";
import { deleteListenerProfileRemote, fetchListenerProfiles, ListenerProfileRequestError, saveListenerProfileRemote } from "@/features/music/data/listener-profiles";
import { publishPlaylist as publishPlaylistRemote, unpublishPlaylist as unpublishPlaylistRemote } from "@/features/music/data/public-playlists";
import { AlbumGrid } from "@/features/music/ui/album-grid";
import { AlbumCard } from "@/features/music/ui/album-card";
import { MediaLoadingSkeleton } from "@/features/music/ui/media-loading-skeleton";
import { ProfileSelectionScreen } from "@/components/luma/profile-selection-screen";
import { CommunityPlaylistsView } from "@/components/luma/community-playlists-view";
import { SplashScreen } from "@/components/luma/splash-screen";
import { profileColors, resultColors, seedTracks } from "@/features/music/data/seed-tracks";
import {
  downloadTrack,
  downloadTracks,
  hasOfflineTrack,
  offlinePlaybackUrl,
  offlineStorageLabel,
  readOfflineIndex,
  removeOfflineTrack,
  type OfflineEntry,
} from "@/features/music/offline/offline-library";
import type {
  AlbumRelease,
  ApiTrack,
  CatalogSection,
  InstallPromptEvent,
  ListeningRecord,
  LyricLine,
  MoodCategory,
  Playlist,
  PublicPlaylist,
  SavedProfile,
  SearchEntity,
  SearchSuggestion,
  Track,
  Viewer,
} from "@/features/music/domain/models";
import {
  forkListenerProfileForDevice,
  getListenerDeviceId,
  activateListenerProfile,
  compressAvatarFile,
  createListenerProfile,
  hasLegacyListenerData,
  getListenerProfileId,
  readListenerProfiles,
  readSelectedListenerProfileId,
  readListenerIdentity,
  saveListenerProfile,
  removeListenerProfileLocal,
  markListenerProfileSynced,
  replaceListenerProfiles,
  hasActiveListenerSession,
  writeListenerIdentity,
} from "@/features/music/lib/listener-identity";
import { googleSignInAvailable, googleSignInErrorMessage, signInWithGoogle } from "@/features/music/lib/google-sign-in";
import { buildAppRouteUrl, parseAppRouteUrl, type AppRoute, type AppView } from "@/features/music/lib/app-route";
import { readLocalAudioFiles, saveLocalAudioFiles, type LocalAudioRecord } from "@/features/music/local-files/local-audio-library";
import {
  artworkUrl,
  createUiId,
  discoveryScore,
  durationLabel,
  mapApiTracks,
  normalizeSavedTrack,
} from "@/features/music/lib/track-utils";

type ModelContext = {
  registerTool: (tool: {
    name: string;
    title: string;
    description: string;
    inputSchema: object;
    annotations?: { readOnlyHint?: boolean; untrustedContentHint?: boolean };
    execute: (input: Record<string, unknown>) => unknown;
  }, options?: { signal?: AbortSignal }) => void | Promise<void>;
};

type RemoteSearchPayload = {
  tracks?: ApiTrack[];
  artists?: SearchEntity[];
  albums?: SearchEntity[];
  hasMore?: { tracks?: boolean; artists?: boolean; albums?: boolean };
  error?: string;
};

type SearchCategory = "all" | "songs" | "artists" | "albums";
type AlbumReturnContext = { activeNav: string; query: string; searchCategory: SearchCategory; scrollTop: number };
type PlaybackReturnContext = {
  activeNav: string;
  query: string;
  searchCategory: SearchCategory;
  searchPage: number;
  scrollTop: number;
  selectedArtist: string | null;
  selectedArtistId: string | null;
  selectedAlbum: SearchEntity | null;
  albumRelease: AlbumRelease | null;
  albumReturnContext: AlbumReturnContext | null;
  selectedPlaylistId: string | null;
  playlistTrackQuery: string;
  playlistTrackFilter: "all" | "liked" | "downloaded";
};

const tracks = seedTracks;
const AUTOPLAY_BATCH_SIZE = 7;
const AUTOPLAY_SEQUENCE_LIMIT = 60;

function localRecordToTrack(record: LocalAudioRecord, localUrl: string, index: number): Track {
  const pathParts = record.relativePath.split(/[\\/]/).filter(Boolean);
  const folder = pathParts.length > 1 ? pathParts[pathParts.length - 2] : "On this device";
  return {
    id: record.id,
    videoId: record.id,
    title: record.name.replace(/\.[^.]+$/, ""),
    artist: "Local file",
    album: folder,
    cover: "/icon-192.png",
    color: resultColors[index % resultColors.length],
    duration: "0:00",
    localUrl,
  };
}

const navItems = [
  { label: "Browse", icon: Compass },
  { label: "Songs", icon: ListMusic },
  { label: "Albums", icon: Album },
  { label: "Artists", icon: UserRound },
  { label: "Radio", icon: Radio },
];

const myMusicItems = [
  { label: "Recently Played", icon: Clock3 },
  { label: "Favorite Songs", icon: Heart },
  { label: "Downloads", icon: Download },
  { label: "Local Files", icon: FileAudio },
  { label: "Community playlists", icon: Globe },
];

const publicPlaylistSignature = (playlist: Playlist, ownerName = "") => JSON.stringify({
  ownerName,
  name: playlist.name,
  description: playlist.description || "",
  coverUrl: playlist.coverUrl || "",
  tracks: playlist.tracks.filter((track) => !track.localUrl).map(({ videoId, title, artist, album, cover, duration }) => ({ videoId, title, artist, album, cover, duration })),
});

export default function HomePage() {
  const [activeNav, setActiveNav] = useState("Browse");
  const [query, setQuery] = useState("");
  const [current, setCurrent] = useState<Track>(tracks[0]);
  const [playing, setPlaying] = useState(false);
  const [liked, setLiked] = useState<string[]>([tracks[1].id]);
  const [savedLikedTracks, setSavedLikedTracks] = useState<Track[]>([tracks[1]]);
  const [progress, setProgress] = useState(0);
  const [volume, setVolume] = useState(68);
  const [installPrompt, setInstallPrompt] = useState<InstallPromptEvent | null>(null);
  const [installHint, setInstallHint] = useState(false);
  const [profileReady, setProfileReady] = useState(false);
  const [profileSelectionRequired, setProfileSelectionRequired] = useState(false);
  const [startupResolved, setStartupResolved] = useState(false);
  const [startupStatus, setStartupStatus] = useState("Starting…");
  const [profileOpen, setProfileOpen] = useState(false);
  const [profileDeleteCandidate, setProfileDeleteCandidate] = useState<string | null>(null);
  const [profileDeleteBusy, setProfileDeleteBusy] = useState(false);
  const [familySyncBusyId, setFamilySyncBusyId] = useState<string | null>(null);
  const [settingsOpen, setSettingsOpen] = useState(false);
  const [listenerProfiles, setListenerProfiles] = useState<ReturnType<typeof readListenerProfiles>>([]);
  const [profileSelectionNotice, setProfileSelectionNotice] = useState("");
  const [newListenerName, setNewListenerName] = useState("");
  const [notificationsRead, setNotificationsRead] = useState(false);
  const [profileName, setProfileName] = useState("");
  const [profileDraft, setProfileDraft] = useState("");
  const [profileEmail, setProfileEmail] = useState("");
  const [profileAvatar, setProfileAvatar] = useState("");
  const [googleEmail, setGoogleEmail] = useState("");
  const googleAccessTokenRef = useRef("");
  const [identityNotice, setIdentityNotice] = useState("");
  const [profileAccent, setProfileAccent] = useState(profileColors[0]);
  const avatarInputRef = useRef<HTMLInputElement | null>(null);
  const [darkMode, setDarkMode] = useState(true);
  const [playlists, setPlaylists] = useState<Playlist[]>([]);
  const [publishingPlaylistId, setPublishingPlaylistId] = useState<string | null>(null);
  const [communityPlaylistNotice, setCommunityPlaylistNotice] = useState("");
  const [communityPlaylistRefresh, setCommunityPlaylistRefresh] = useState(0);
  const publishedPlaylistSyncRef = useRef<Map<string, string>>(new Map());
  const [playlistOpen, setPlaylistOpen] = useState(false);
  const [playlistName, setPlaylistName] = useState("");
  const [playlistDescription, setPlaylistDescription] = useState("");
  const [playlistCoverUrl, setPlaylistCoverUrl] = useState("");
  const [playlistEditorId, setPlaylistEditorId] = useState<string | null>(null);
  const [playlistPendingTrack, setPlaylistPendingTrack] = useState<Track | null>(null);
  const [playlistEditorError, setPlaylistEditorError] = useState("");
  const [playlistSaveOpen, setPlaylistSaveOpen] = useState(false);
  const [playlistSaveFeedback, setPlaylistSaveFeedback] = useState("");
  const [playlistSavedId, setPlaylistSavedId] = useState<string | null>(null);
  const clearPlaylistSaveState = useCallback(() => {
    setPlaylistSaveOpen(false);
    setPlaylistSaveFeedback("");
    setPlaylistSavedId(null);
  }, []);
  const [selectedPlaylistId, setSelectedPlaylistId] = useState<string | null>(null);
  const [playlistLibraryQuery, setPlaylistLibraryQuery] = useState("");
  const [playlistTrackQuery, setPlaylistTrackQuery] = useState("");
  const [playlistTrackFilter, setPlaylistTrackFilter] = useState<"all" | "liked" | "downloaded">("all");
  const playlistCoverInputRef = useRef<HTMLInputElement | null>(null);
  const [detailOpen, setDetailOpen] = useState(false);
  const [lyricsFocus, setLyricsFocus] = useState(false);
  const [lyrics, setLyrics] = useState<LyricLine[]>([]);
  const [lyricsLoading, setLyricsLoading] = useState(false);
  const [lyricsLanguage, setLyricsLanguage] = useState("");
  const [lyricsFollowEnabled, setLyricsFollowEnabled] = useState(true);
  const [trackSuggestions, setTrackSuggestions] = useState<Track[]>([]);
  const [suggestionsLoading, setSuggestionsLoading] = useState(false);
  const [upNext, setUpNext] = useState<Track[]>([]);
  const [autoplaySequence, setAutoplaySequence] = useState<Track[]>([]);
  const [queueOpen, setQueueOpen] = useState(false);
  const [shuffleEnabled, setShuffleEnabled] = useState(false);
  const [repeatEnabled, setRepeatEnabled] = useState(false);
  const [backendReady, setBackendReady] = useState(false);
  const [playerError, setPlayerError] = useState(false);
  const [trackLoading, setTrackLoading] = useState(false);
  const [durationSeconds, setDurationSeconds] = useState(0);
  const [viewer, setViewer] = useState<Viewer | null>(null);
  const [remoteResults, setRemoteResults] = useState<Track[]>([]);
  const [searchArtists, setSearchArtists] = useState<SearchEntity[]>([]);
  const [searchAlbums, setSearchAlbums] = useState<SearchEntity[]>([]);
  const [searchCategory, setSearchCategory] = useState<SearchCategory>("all");
  const [searchResultQuery, setSearchResultQuery] = useState("");
  const [searchPage, setSearchPage] = useState(1);
  const [searchRequestId, setSearchRequestId] = useState(0);
  const [searchHasMore, setSearchHasMore] = useState({ tracks: false, artists: false, albums: false });
  const [focusedAlbumId, setFocusedAlbumId] = useState<string | null>(null);
  const [selectedArtist, setSelectedArtist] = useState<string | null>(null);
  const [selectedArtistId, setSelectedArtistId] = useState<string | null>(null);
  const [artistReleases, setArtistReleases] = useState<SearchEntity[]>([]);
  const [artistCover, setArtistCover] = useState("");
  const [artistLoading, setArtistLoading] = useState(false);
  const [artistError, setArtistError] = useState<string | null>(null);
  const [artistReloadKey, setArtistReloadKey] = useState(0);
  const [selectedAlbum, setSelectedAlbum] = useState<SearchEntity | null>(null);
  const [albumReturnContext, setAlbumReturnContext] = useState<AlbumReturnContext | null>(null);
  const [playbackReturnContext, setPlaybackReturnContext] = useState<PlaybackReturnContext | null>(null);
  const [albumRelease, setAlbumRelease] = useState<AlbumRelease | null>(null);
  const [albumLoading, setAlbumLoading] = useState(false);
  const [albumError, setAlbumError] = useState<string | null>(null);
  const [recommendations, setRecommendations] = useState<Track[]>([]);
  const [recommendationsLoading, setRecommendationsLoading] = useState(true);
  const [moreRecommendationsLoading, setMoreRecommendationsLoading] = useState(false);
  const [localFiles, setLocalFiles] = useState<Track[]>([]);
  const [localFilesLoading, setLocalFilesLoading] = useState(false);
  const [localFilesSaving, setLocalFilesSaving] = useState(false);
  const [localFilesError, setLocalFilesError] = useState("");
  const [localFilesNotice, setLocalFilesNotice] = useState("");
  const [moodCategories, setMoodCategories] = useState<MoodCategory[]>([]);
  const [moodCategoriesLoading, setMoodCategoriesLoading] = useState(false);
  const [moodLoading, setMoodLoading] = useState(false);
  const [moodTracks, setMoodTracks] = useState<Track[]>([]);
  const [selectedMoodId, setSelectedMoodId] = useState("");
  const [moodError, setMoodError] = useState("");
  const [catalogSections, setCatalogSections] = useState<CatalogSection[]>([]);
  const [offlineEntries, setOfflineEntries] = useState<OfflineEntry[]>([]);
  const [offlineTransfer, setOfflineTransfer] = useState<string | null>(null);
  const [offlineProgress, setOfflineProgress] = useState<{ completed: number; total: number; trackTitle: string; bytesLoaded: number; bytesTotal: number } | null>(null);
  const [downloadingTrackIds, setDownloadingTrackIds] = useState<Set<string>>(() => new Set());
  const [offlineCollectionBusy, setOfflineCollectionBusy] = useState(false);
  const offlineDownloadLocksRef = useRef<Set<string>>(new Set());
  const offlineCollectionBusyRef = useRef(false);
  const [networkOnline, setNetworkOnline] = useState(true);
  const [discoverySalt, setDiscoverySalt] = useState("initial");
  const [radioStyle, setRadioStyle] = useState("For you");
  const [radioStyleTracks, setRadioStyleTracks] = useState<Track[]>([]);
  const [radioStyleLoading, setRadioStyleLoading] = useState(false);
  const [radioStyleError, setRadioStyleError] = useState("");
  const radioStyleRequestRef = useRef(0);
  const [albumLimit, setAlbumLimit] = useState(17);
  const [artistLimit, setArtistLimit] = useState(12);
  const [radioLimit, setRadioLimit] = useState(8);
  const [listeningHistory, setListeningHistory] = useState<ListeningRecord[]>([]);
  const [playbackHistory, setPlaybackHistory] = useState<Track[]>([tracks[0]]);
  const [sessionPlayedIds, setSessionPlayedIds] = useState<Set<string>>(() => new Set([tracks[0].videoId]));
  const [historyCursor, setHistoryCursor] = useState(0);
  const [searching, setSearching] = useState(false);
  const [searchError, setSearchError] = useState<string | null>(null);
  const [searchFocused, setSearchFocused] = useState(false);
  const [searchActiveIndex, setSearchActiveIndex] = useState(-1);
  const [mobileMoreOpen, setMobileMoreOpen] = useState(false);
  const [playerRecovery, setPlayerRecovery] = useState(false);
  const audioRef = useRef<HTMLAudioElement | null>(null);
  const progressSeekRef = useRef(false);
  const offlineObjectUrlRef = useRef<string | null>(null);
  const localAudioUrlsRef = useRef<Map<string, string>>(new Map());
  const localFilesInputRef = useRef<HTMLInputElement | null>(null);
  const localFolderInputRef = useRef<HTMLInputElement | null>(null);
  const moodRequestIdRef = useRef(0);
  const moodCacheRef = useRef<Map<string, Track[]>>(new Map());
  const scrollAreaRef = useRef<HTMLDivElement | null>(null);
  const lyricsScrollRef = useRef<HTMLDivElement | null>(null);
  const artistCarouselRef = useRef<HTMLDivElement | null>(null);
  const genreCarouselRef = useRef<HTMLDivElement | null>(null);
  const searchShellRef = useRef<HTMLDivElement | null>(null);
  const [artistScroll, setArtistScroll] = useState({ progress: 0, canPrev: false, canNext: true });
  const lyricLineRefs = useRef<Array<HTMLButtonElement | null>>([]);
  const currentRef = useRef<Track>(current);
  const queueRef = useRef<Track[]>(tracks);
  const availableTracksRef = useRef<Track[]>(tracks);
  const warmedTracksRef = useRef<Set<string>>(new Set());
  const recoveryAttemptedRef = useRef<Set<string>>(new Set());
  const sessionPlayedRef = useRef(sessionPlayedIds);
  const suggestionCacheRef = useRef<Map<string, Track[]>>(new Map());
  const recommendationRequestRef = useRef<Map<string, Promise<Track[]>>>(new Map());
  const searchCacheRef = useRef<Map<string, RemoteSearchPayload>>(new Map());
  const albumCacheRef = useRef<Map<string, AlbumRelease>>(new Map());
  const upNextRef = useRef<Track[]>([]);
  const autoplaySequenceRef = useRef<Track[]>([]);
  const autoplayChainVersionRef = useRef(0);
  const autoplayRefillRequestsRef = useRef<Map<string, Promise<void>>>(new Map());
  const refillAutoplayBufferRef = useRef<(seedTrack: Track, chainVersion: number) => void>(() => undefined);
  const playbackHistoryRef = useRef<Track[]>([tracks[0]]);
  const historyCursorRef = useRef(0);
  const selectTrackRef = useRef<(track: Track, historyMode?: "push" | "history", autoplayContinuation?: Track[] | "keep", viewMode?: "open" | "preserve", refillAutoplay?: boolean) => void>(() => undefined);
  const togglePlaybackRef = useRef<() => void>(() => undefined);
  const playingRef = useRef(false);
  const markTracksPlayed = useCallback((videoIds: string[]) => {
    const next = new Set(sessionPlayedRef.current);
    let changed = false;
    for (const videoId of videoIds) {
      if (!videoId || next.has(videoId)) continue;
      next.add(videoId);
      changed = true;
    }
    if (!changed) return;
    sessionPlayedRef.current = next;
    setSessionPlayedIds(next);
  }, []);
  const commitAutoplaySequence = useCallback((items: Track[]) => {
    const unique = items
      .filter((track, index, all) => all.findIndex((item) => item.videoId === track.videoId) === index)
      .slice(0, AUTOPLAY_SEQUENCE_LIMIT);
    autoplaySequenceRef.current = unique;
    setAutoplaySequence(unique);
  }, []);
  const viewerName = profileName || viewer?.displayName || "";
  const viewerLabel = viewerName || "Add your listener";
  const viewerInitials = viewerLabel.split(/\s+/).map((part) => part[0]).join("").slice(0, 2).toUpperCase() || "LU";
  const viewerAvatar = profileAvatar;
  const googleConfigured = googleSignInAvailable();
  const [fallbackMinutes, fallbackSeconds] = current.duration.split(":").map(Number);
  const timelineDuration = durationSeconds || fallbackMinutes * 60 + fallbackSeconds;
  const catalog = useMemo(() => {
    const unique = new Map<string, Track>();
    for (const track of [...tracks, ...localFiles, ...savedLikedTracks, ...playlists.flatMap((playlist) => playlist.tracks), ...listeningHistory.map((item) => item.track), ...recommendations, ...remoteResults, ...trackSuggestions, ...catalogSections.flatMap((section) => section.tracks), current]) {
      unique.set(track.videoId, track);
    }
    return [...unique.values()];
  }, [catalogSections, current, listeningHistory, localFiles, playlists, recommendations, remoteResults, savedLikedTracks, trackSuggestions]);
  const likedTracks = useMemo(() => catalog.filter((track) => liked.includes(track.id)), [catalog, liked]);
  const downloadedIds = useMemo(() => new Set(offlineEntries.map((entry) => entry.track.videoId)), [offlineEntries]);
  const offlineStorage = useMemo(() => offlineEntries.reduce((total, entry) => total + (entry.bytes || 0), 0), [offlineEntries]);
  const selectedPlaylist = useMemo(() => playlists.find((playlist) => playlist.id === selectedPlaylistId) || null, [playlists, selectedPlaylistId]);
  const visiblePlaylistCards = useMemo(() => {
    const term = playlistLibraryQuery.trim().toLocaleLowerCase();
    if (!term) return playlists;
    return playlists.filter((playlist) => `${playlist.name} ${playlist.description || ""}`.toLocaleLowerCase().includes(term));
  }, [playlistLibraryQuery, playlists]);
  const viewingSelectedPlaylist = !query && activeNav === "Library" && Boolean(selectedPlaylist);
  const viewingLikedSongs = !query && !selectedPlaylist && (activeNav === "Library" || activeNav === "Favorite Songs");
  const libraryTracks = useMemo(() => selectedPlaylist ? selectedPlaylist.tracks : likedTracks, [likedTracks, selectedPlaylist]);
  const filteredPlaylistTracks = useMemo(() => {
    if (!selectedPlaylist) return [];
    const term = playlistTrackQuery.trim().toLocaleLowerCase();
    return selectedPlaylist.tracks
      .map((track, index) => ({ track, index }))
      .filter(({ track }) => {
        const matchesQuery = !term || `${track.title} ${track.artist} ${track.album}`.toLocaleLowerCase().includes(term);
        const matchesFilter = playlistTrackFilter === "all"
          || (playlistTrackFilter === "liked" && liked.includes(track.id))
          || (playlistTrackFilter === "downloaded" && downloadedIds.has(track.videoId));
        return matchesQuery && matchesFilter;
      });
  }, [downloadedIds, liked, playlistTrackFilter, playlistTrackQuery, selectedPlaylist]);
  const tasteSeeds = useMemo(() => {
    const artistScores = new Map<string, number>();
    const add = (artist: string, score: number) => {
      const cleanArtist = artist.trim();
      if (!cleanArtist || cleanArtist.length > 48) return;
      artistScores.set(cleanArtist, (artistScores.get(cleanArtist) || 0) + score);
    };
    for (const [index, item] of listeningHistory.entries()) {
      const recency = Math.max(0, 4 - index * 0.35);
      add(item.track.artist, item.plays * 3 + recency);
    }
    for (const id of liked) {
      const track = catalog.find((item) => item.id === id);
      if (track) add(track.artist, 8);
    }
    for (const playlist of playlists) {
      for (const track of playlist.tracks) add(track.artist, 3);
    }
    add(current.artist, 2);
    return [...artistScores.entries()].sort((a, b) => b[1] - a[1]).slice(0, 5).map(([artist]) => artist);
  }, [catalog, current.artist, liked, listeningHistory, playlists]);
  const tasteSeedKey = tasteSeeds.join("|");
  const tasteSeedTracks = useMemo(() => tasteSeeds.map((artist) => (
    listeningHistory.find((item) => item.track.artist === artist)?.track
    || catalog.find((track) => track.artist === artist && liked.includes(track.id))
    || catalog.find((track) => track.artist === artist)
  )).filter((track): track is Track => Boolean(track)).slice(0, 5), [catalog, liked, listeningHistory, tasteSeeds]);
  const tasteTrackKey = JSON.stringify(tasteSeedTracks.map((track) => ({ videoId: track.videoId, artist: track.artist })));
  const results = useMemo(() => {
    const term = query.trim();
    if (term) return searchResultQuery === term ? remoteResults : [];
    if (activeNav === "Community playlists") return [];
    if (activeNav === "Favorite Songs" || activeNav === "Library") return libraryTracks;
    if (activeNav === "Recently Played") return listeningHistory.map((item) => item.track);
    if (activeNav === "Downloads") return offlineEntries.map((entry) => entry.track);
    if (activeNav === "Local Files") return localFiles;
    if (recommendations.length) return recommendations;
    const catalogTracks = catalogSections.flatMap((section) => section.tracks);
    return catalogTracks.length ? catalogTracks : tracks;
  }, [activeNav, catalogSections, libraryTracks, listeningHistory, localFiles, offlineEntries, query, recommendations, remoteResults, searchResultQuery]);
  const searchResultsCurrent = searchResultQuery === query.trim();
  const recentTracks = listeningHistory.length ? listeningHistory.map((item) => item.track) : tracks;
  const quickPickTracks = useMemo(() => {
    const unique = new Map<string, Track>();
    for (const track of [current, ...recentTracks, ...recommendations, ...catalogSections.flatMap((section) => section.tracks)]) {
      if (!unique.has(track.videoId)) unique.set(track.videoId, track);
    }
    return [...unique.values()].slice(0, 6);
  }, [catalogSections, current, recentTracks, recommendations]);
  const topArtist = tasteSeeds[0] || current.artist;
  const signatureArtists = tasteSeeds.slice(0, 4);
  const updateBrowserRoute = useCallback((route: AppRoute, replace = false) => {
    if (typeof window === "undefined") return;
    const method = replace ? "replaceState" : "pushState";
    window.history[method]({ ...window.history.state, lumaRoute: true }, "", buildAppRouteUrl(route));
  }, []);
  const startSearch = useCallback((term: string) => {
    setAlbumReturnContext(null);
    setPlaybackReturnContext(null);
    setDetailOpen(false);
    setLyricsFocus(false);
    setSearchCategory("all");
    setSearchPage(1);
    setSearchRequestId((id) => id + 1);
    setSearchResultQuery("");
    setSearchError(null);
    setSearching(Boolean(term.trim()));
    setQuery(term);
    updateBrowserRoute({ view: activeNav as AppView, query: term.trim() || undefined }, true);
  }, [activeNav, updateBrowserRoute]);
  const startSearchRef = useRef(startSearch);
  useEffect(() => {
    startSearchRef.current = startSearch;
  }, [startSearch]);
  const loadMoreSearchResults = () => {
    setSearching(true);
    setSearchError(null);
    setSearchPage((page) => Math.min(3, page + 1));
  };
  const mostPlayedTracks = useMemo(
    () => [...listeningHistory].sort((a, b) => b.plays - a.plays || b.lastPlayed - a.lastPlayed).slice(0, 4),
    [listeningHistory],
  );
  const albumGroups = useMemo(() => {
    const unique = new Map<string, Track>();
    const candidates = [
      ...recommendations,
      ...listeningHistory.map((item) => item.track),
      ...catalogSections.flatMap((section) => section.tracks),
    ];
    for (const track of candidates) {
      if (!track.albumId || !track.album || track.album === "Single") continue;
      const key = `${track.album || track.title}|${track.artist}`.toLowerCase();
      if (!unique.has(key)) unique.set(key, track);
    }
    return [...unique.values()].sort((left, right) => (
      discoveryScore(left.albumId || left.id, discoverySalt) - discoveryScore(right.albumId || right.id, discoverySalt)
    ));
  }, [catalogSections, discoverySalt, listeningHistory, recommendations]);
  const dashboardAlbums = useMemo(() => albumGroups.map((track) => ({
    id: track.albumId || `${track.album}-${track.artist}`,
    title: track.album || track.title,
    artist: track.artist,
    coverUrl: artworkUrl(track.cover),
  })), [albumGroups]);
  const popularArtists = useMemo(() => {
    const unique = new Map<string, Track>();
    for (const track of [...recentTracks, ...recommendations, ...catalogSections.flatMap((section) => section.tracks)]) {
      const key = track.artist.trim().toLowerCase();
      if (key && track.artist.length <= 48 && track.artist.toLowerCase() !== track.title.toLowerCase() && !unique.has(key)) unique.set(key, track);
    }
    return [...unique.values()].slice(0, 72);
  }, [catalogSections, recentTracks, recommendations]);
  const radioStations = useMemo(() => {
    const unique = new Map<string, Track>();
    const candidates = [
      ...tasteSeedTracks,
      ...listeningHistory.map((item) => item.track),
      current,
      ...recommendations,
    ];
    for (const track of candidates) {
      const key = track.artist.trim().toLowerCase();
      if (key && track.artist.length <= 48 && !unique.has(key)) unique.set(key, track);
    }
    return [...unique.values()]
      .sort((left, right) => discoveryScore(left.artist, discoverySalt) - discoveryScore(right.artist, discoverySalt))
      .slice(0, 8);
  }, [current, discoverySalt, listeningHistory, recommendations, tasteSeedTracks]);
  const selectedMoodCategory = useMemo(
    () => moodCategories.find((category) => category.id === selectedMoodId) || null,
    [moodCategories, selectedMoodId],
  );
  const styleStations = useMemo(() => {
    const unique = new Map<string, Track>();
    const source = radioStyle !== "For you" && radioStyleTracks.length
      ? radioStyleTracks
      : radioStations;
    for (const track of source) {
      if (!unique.has(track.videoId)) unique.set(track.videoId, track);
    }
    return [...unique.values()].slice(0, radioLimit);
  }, [radioLimit, radioStations, radioStyle, radioStyleTracks]);
  const searchSuggestions = useMemo<SearchSuggestion[]>(() => {
    const term = query.trim();
    if (!term) {
      return recentTracks.slice(0, 5).map((track) => ({
        kind: "track" as const,
        label: track.title,
        description: `${track.artist} · Recently played`,
        cover: track.cover,
        track,
      }));
    }
    if (searchResultQuery !== term) return [];
    return [
      ...remoteResults.slice(0, 5).map((track) => ({ kind: "track" as const, label: track.title, description: `${track.artist} · ${track.album}`, cover: track.cover, track })),
      ...searchArtists.slice(0, 2).map((entity) => ({ kind: "artist" as const, label: entity.title, description: "Artist", cover: entity.cover, entity })),
      ...searchAlbums.slice(0, 2).map((entity) => ({ kind: "album" as const, label: entity.title, description: `${entity.artist || "Album"} · Album`, cover: entity.cover, entity })),
    ].slice(0, 8);
  }, [query, recentTracks, remoteResults, searchAlbums, searchArtists, searchResultQuery]);
  const freshAutoplayTracks = useMemo(() => {
    const queuedIds = new Set([current.videoId, ...upNext.map((track) => track.videoId)]);
    const unique = new Map<string, Track>();
    for (const track of [...trackSuggestions, ...recommendations, ...results]) {
      if (!queuedIds.has(track.videoId) && !sessionPlayedIds.has(track.videoId)) unique.set(track.videoId, track);
    }
    return [...unique.values()].slice(0, AUTOPLAY_BATCH_SIZE);
  }, [current.videoId, recommendations, results, sessionPlayedIds, trackSuggestions, upNext]);
  const autoplayTracks = useMemo(() => {
    const queuedIds = new Set([current.videoId, ...upNext.map((track) => track.videoId)]);
    const source = autoplaySequence.length ? autoplaySequence : freshAutoplayTracks;
    return source.filter((track) => !queuedIds.has(track.videoId) && !sessionPlayedIds.has(track.videoId)).slice(0, AUTOPLAY_SEQUENCE_LIMIT);
  }, [autoplaySequence, current.videoId, freshAutoplayTracks, sessionPlayedIds, upNext]);
  const listeningSequence = useMemo(() => {
    const unique = new Map<string, Track>();
    for (const track of [...upNext, ...autoplayTracks]) {
      if (track.videoId !== current.videoId && !unique.has(track.videoId)) unique.set(track.videoId, track);
    }
    return [...unique.values()].slice(0, 10);
  }, [autoplayTracks, current.videoId, upNext]);
  const previousSessionTracks = useMemo(() => {
    const seen = new Set<string>();
    return playbackHistory
      .map((track, index) => ({ track, index }))
      .slice(0, Math.max(0, historyCursor))
      .reverse()
      .filter(({ track }) => {
        if (track.videoId === current.videoId || seen.has(track.videoId)) return false;
        seen.add(track.videoId);
        return true;
      })
      .slice(0, 6);
  }, [current.videoId, historyCursor, playbackHistory]);
  const activeLyricIndex = useMemo(() => {
    let active = -1;
    for (let index = 0; index < lyrics.length; index += 1) {
      const start = lyrics[index].start;
      if (typeof start === "number" && start <= progress + 0.25) active = index;
      else break;
    }
    return active;
  }, [lyrics, progress]);

  const centerActiveLyric = useCallback((behavior: ScrollBehavior = "smooth") => {
    if (activeLyricIndex < 0) return;
    const container = lyricsScrollRef.current;
    const line = lyricLineRefs.current[activeLyricIndex];
    if (!container || !line) return;
    const top = line.offsetTop - container.clientHeight / 2 + line.clientHeight / 2;
    container.scrollTo({ top: Math.max(0, top), behavior });
  }, [activeLyricIndex]);

  useEffect(() => {
    if (!lyricsFollowEnabled || activeLyricIndex < 0) return;
    centerActiveLyric("smooth");
  }, [activeLyricIndex, centerActiveLyric, lyricsFollowEnabled]);

  const capturePlaybackReturnContext = useCallback(() => {
    setPlaybackReturnContext({
      activeNav,
      query,
      searchCategory,
      searchPage,
      scrollTop: scrollAreaRef.current?.scrollTop || 0,
      selectedArtist,
      selectedArtistId,
      selectedAlbum,
      albumRelease,
      albumReturnContext,
      selectedPlaylistId,
      playlistTrackQuery,
      playlistTrackFilter,
    });
  }, [activeNav, albumRelease, albumReturnContext, playlistTrackFilter, playlistTrackQuery, query, searchCategory, searchPage, selectedAlbum, selectedArtist, selectedArtistId, selectedPlaylistId]);

  const requestTrackRecommendations = useCallback((track: Track, excludedVideoIds: string[] = []) => {
    const excluded = [...new Set([track.videoId, ...excludedVideoIds])].sort();
    const requestKey = `${track.videoId}:${excluded.join(",")}`;
    const pending = recommendationRequestRef.current.get(requestKey)
      || [...recommendationRequestRef.current.entries()].find(([key]) => key.startsWith(`${track.videoId}:`))?.[1];
    if (pending) return pending;

    const params = new URLSearchParams({
      seed: track.artist,
      seedId: track.videoId,
      exclude: excluded.join(","),
    });
    const request = fetch(`${localAudioApi()}/recommend?${params.toString()}`)
      .then(async (response) => {
        const payload = await response.json() as { tracks?: ApiTrack[]; error?: string };
        if (!response.ok) throw new Error(payload.error || "Suggestions unavailable.");
        const mapped = mapApiTracks(payload.tracks || []).filter((item) => item.videoId !== track.videoId);
        const cached = suggestionCacheRef.current.get(track.videoId) || [];
        const contextual = [...cached, ...mapped]
          .filter((item, index, items) => items.findIndex((candidate) => candidate.videoId === item.videoId) === index)
          .slice(0, AUTOPLAY_SEQUENCE_LIMIT);
        suggestionCacheRef.current.set(track.videoId, contextual);
        return contextual;
      })
      .finally(() => {
        if (recommendationRequestRef.current.get(requestKey) === request) {
          recommendationRequestRef.current.delete(requestKey);
        }
      });
    recommendationRequestRef.current.set(requestKey, request);
    return request;
  }, []);

  const refillAutoplayBuffer = useCallback((seedTrack: Track, chainVersion: number) => {
    if (!backendReady || chainVersion !== autoplayChainVersionRef.current) return;
    const sequenceBeforePrune = autoplaySequenceRef.current;
    const unavailable = new Set([
      currentRef.current.videoId,
      ...sessionPlayedRef.current,
      ...upNextRef.current.map((item) => item.videoId),
    ]);
    const availableSequence = sequenceBeforePrune.filter((item) => !unavailable.has(item.videoId));
    if (availableSequence.length !== sequenceBeforePrune.length) commitAutoplaySequence(availableSequence);
    const requestKey = `${chainVersion}:${seedTrack.videoId}`;
    if (availableSequence.length >= AUTOPLAY_BATCH_SIZE || autoplayRefillRequestsRef.current.has(requestKey)) return;
    const activeRequests = [...autoplayRefillRequestsRef.current.keys()]
      .filter((key) => key.startsWith(`${chainVersion}:`)).length;
    if (activeRequests >= 2) return;

    const excluded = [
      ...sessionPlayedRef.current,
      currentRef.current.videoId,
      ...upNextRef.current.map((item) => item.videoId),
      ...availableSequence.map((item) => item.videoId),
    ];
    const request = requestTrackRecommendations(seedTrack, excluded)
      .then((candidates) => {
        if (chainVersion !== autoplayChainVersionRef.current) return;
        const unavailableNow = new Set([
          currentRef.current.videoId,
          ...sessionPlayedRef.current,
          ...upNextRef.current.map((item) => item.videoId),
        ]);
        const latest = autoplaySequenceRef.current.filter((item) => !unavailableNow.has(item.videoId));
        const blocked = new Set([...unavailableNow, ...latest.map((item) => item.videoId)]);
        const missing = Math.max(0, AUTOPLAY_BATCH_SIZE - latest.length);
        const additions = candidates.filter((item) => !blocked.has(item.videoId)).slice(0, missing);
        if (latest.length !== autoplaySequenceRef.current.length || additions.length) {
          commitAutoplaySequence([...latest, ...additions]);
        }
      })
      .catch(() => undefined)
      .finally(() => {
        if (autoplayRefillRequestsRef.current.get(requestKey) === request) {
          autoplayRefillRequestsRef.current.delete(requestKey);
        }
        // A fast skip can move playback while this request is in flight. Use
        // the newest track as a seed if the response did not restore the buffer.
        if (
          chainVersion === autoplayChainVersionRef.current
          && currentRef.current.videoId !== seedTrack.videoId
          && autoplaySequenceRef.current.length < AUTOPLAY_BATCH_SIZE
        ) {
          queueMicrotask(() => refillAutoplayBufferRef.current(currentRef.current, chainVersion));
        }
      });
    autoplayRefillRequestsRef.current.set(requestKey, request);
  }, [backendReady, commitAutoplaySequence, requestTrackRecommendations]);

  useEffect(() => {
    refillAutoplayBufferRef.current = refillAutoplayBuffer;
  }, [refillAutoplayBuffer]);

  useEffect(() => {
    refillAutoplayBuffer(currentRef.current, autoplayChainVersionRef.current);
  }, [refillAutoplayBuffer, upNext]);

  const selectTrack = useCallback(async (track: Track, historyMode: "push" | "history" = "push", autoplayContinuation: Track[] | "keep" = [], viewMode: "open" | "preserve" = "open", refillAutoplay = false) => {
    const audio = audioRef.current;
    if (!audio) return;
    if (autoplayContinuation !== "keep") {
      const continuation = autoplayContinuation.slice(0, AUTOPLAY_SEQUENCE_LIMIT);
      // A new manual selection starts a fresh recommendation chain. Selecting
      // another item from autoplay continues the existing chain so in-flight
      // results can still append to its latest tail.
      if (!refillAutoplay) autoplayChainVersionRef.current += 1;
      commitAutoplaySequence(continuation);
    }
    markTracksPlayed([track.videoId]);
    if (historyMode === "push" && track.videoId !== currentRef.current.videoId) {
      const branch = playbackHistoryRef.current.slice(0, historyCursorRef.current + 1);
      const next = [...branch, track].slice(-50);
      playbackHistoryRef.current = next;
      historyCursorRef.current = next.length - 1;
      setPlaybackHistory(next);
      setHistoryCursor(next.length - 1);
    }
    recoveryAttemptedRef.current.delete(track.videoId);
    if (track.videoId !== currentRef.current.videoId) clearPlaylistSaveState();
    setCurrent(track);
    currentRef.current = track;
    refillAutoplayBuffer(track, autoplayChainVersionRef.current);
    setTrackSuggestions(suggestionCacheRef.current.get(track.videoId) || []);
    setSuggestionsLoading(true);
    setProgress(0);
    setDurationSeconds(0);
    setTrackLoading(true);
    setPlayerError(false);
    setPlayerRecovery(false);
    setLyricsFollowEnabled(true);
    if (viewMode === "open") {
      if (!detailOpen) capturePlaybackReturnContext();
      setLyricsFocus(false);
      setDetailOpen(true);
      setActiveNav("Browse");
      setQuery("");
      setSelectedArtist(null);
      setSelectedArtistId(null);
      setSelectedAlbum(null);
      setAlbumRelease(null);
      requestAnimationFrame(() => scrollAreaRef.current?.scrollTo({ top: 0, behavior: "smooth" }));
    }
    setListeningHistory((items) => {
      const existing = items.find((item) => item.track.videoId === track.videoId);
      const next = existing
        ? items.map((item) => item.track.videoId === track.videoId ? { track, plays: item.plays + 1, lastPlayed: Date.now() } : item)
        : [{ track, plays: 1, lastPlayed: Date.now() }, ...items];
      return next.sort((a, b) => b.lastPlayed - a.lastPlayed).slice(0, 60);
    });
    let source = track.localUrl || streamUrl(track.videoId);
    if (offlineObjectUrlRef.current) {
      URL.revokeObjectURL(offlineObjectUrlRef.current);
      offlineObjectUrlRef.current = null;
    }
    if (!navigator.onLine && !track.localUrl) {
      source = await offlinePlaybackUrl(track) || "";
      if (!source) {
        setTrackLoading(false);
        setPlayerError(true);
        return;
      }
      offlineObjectUrlRef.current = source;
    }
    audio.src = source;
    audio.load();
    void audio.play().catch(() => { setTrackLoading(false); setPlayerError(true); });
  }, [capturePlaybackReturnContext, clearPlaylistSaveState, commitAutoplaySequence, detailOpen, markTracksPlayed, refillAutoplayBuffer]);

  const commitUpNext = useCallback((items: Track[]) => {
    const unique = items.filter((track, index, all) => all.findIndex((item) => item.videoId === track.videoId) === index);
    upNextRef.current = unique;
    setUpNext(unique);
  }, []);

  const playNext = useCallback((track: Track) => {
    commitUpNext([track, ...upNextRef.current.filter((item) => item.videoId !== track.videoId)]);
  }, [commitUpNext]);

  const addToQueue = useCallback((track: Track) => {
    if (track.videoId === currentRef.current.videoId || upNextRef.current.some((item) => item.videoId === track.videoId)) return;
    commitUpNext([...upNextRef.current, track]);
  }, [commitUpNext]);

  const playAlbumTrack = useCallback((index: number) => {
    const albumTracks = albumRelease?.tracks || [];
    const track = albumTracks[index];
    if (!track) return;

    commitUpNext(albumTracks.slice(index + 1));
    selectTrack(track);
  }, [albumRelease, commitUpNext, selectTrack]);

  const playFromQueue = useCallback((track: Track) => {
    commitUpNext(upNextRef.current.filter((item) => item.videoId !== track.videoId));
    selectTrack(track, "push", "keep");
  }, [commitUpNext, selectTrack]);

  const playFromAutoplay = useCallback((track: Track) => {
    const index = autoplayTracks.findIndex((item) => item.videoId === track.videoId);
    selectTrack(track, "push", index >= 0 ? autoplayTracks.slice(index + 1) : [], "open", true);
  }, [autoplayTracks, selectTrack]);

  const removeFromQueue = useCallback((videoId: string) => {
    commitUpNext(upNextRef.current.filter((item) => item.videoId !== videoId));
  }, [commitUpNext]);

  const moveInQueue = useCallback((index: number, direction: number) => {
    const next = [...upNextRef.current];
    const target = index + direction;
    if (target < 0 || target >= next.length) return;
    [next[index], next[target]] = [next[target], next[index]];
    commitUpNext(next);
  }, [commitUpNext]);

  const stepTrack = useCallback((direction: number) => {
    if (direction < 0) {
      const previousIndex = historyCursorRef.current - 1;
      const previous = playbackHistoryRef.current[previousIndex];
      if (previous) {
        historyCursorRef.current = previousIndex;
        setHistoryCursor(previousIndex);
        selectTrack(previous, "history", "keep", "preserve");
      }
      return;
    }
    // Explicit queue entries (including the remainder of an album) define the
    // next-track order. Playback history is only a fallback after that queue.
    if (upNextRef.current.length) {
      const [next, ...rest] = upNextRef.current;
      commitUpNext(rest);
      selectTrack(next, "push", "keep", "preserve");
      return;
    }
    const forwardIndex = historyCursorRef.current + 1;
    const forward = playbackHistoryRef.current[forwardIndex];
    if (forward) {
      historyCursorRef.current = forwardIndex;
      setHistoryCursor(forwardIndex);
      selectTrack(forward, "history", "keep", "preserve");
      return;
    }
    if (direction > 0 && autoplayTracks.length) {
      const available = autoplayTracks.filter((track) => !sessionPlayedRef.current.has(track.videoId));
      if (available.length) {
        const next = shuffleEnabled
          ? available[Math.floor(Math.random() * available.length)]
          : available[0];
        selectTrack(next, "push", autoplayTracks.filter((track) => track.videoId !== next.videoId), "preserve", true);
        return;
      }
    }
    const sourceQueue = queueRef.current.length ? queueRef.current : tracks;
    const queue = sourceQueue.filter((track) => !sessionPlayedRef.current.has(track.videoId));
    if (!queue.length) return;
    const nextIndex = shuffleEnabled && direction > 0
      ? Math.floor(Math.random() * queue.length)
      : 0;
    selectTrack(queue[nextIndex], "push", "keep", "preserve");
  }, [autoplayTracks, commitUpNext, selectTrack, shuffleEnabled]);

  const jumpToHistory = useCallback((track: Track, index: number) => {
    historyCursorRef.current = index;
    setHistoryCursor(index);
    selectTrack(track, "history", "keep");
  }, [selectTrack]);

  const togglePlayback = useCallback(() => {
    const audio = audioRef.current;
    if (!audio) return;
    if (!audio.src) {
      selectTrack(currentRef.current);
      return;
    }
    if (playingRef.current) audio.pause();
    else void audio.play().catch(() => { setTrackLoading(false); setPlayerError(true); });
  }, [selectTrack]);

  const recoverPlayback = useCallback(async () => {
    const failed = currentRef.current;
    const audio = audioRef.current;
    const resumeAt = audio?.currentTime || 0;
    playingRef.current = false;
    setPlaying(false);
    setTrackLoading(true);
    if (failed.localUrl) {
      setPlayerRecovery(false);
      setTrackLoading(false);
      setPlayerError(true);
      return;
    }
    if (!navigator.onLine) {
      const cachedSource = await offlinePlaybackUrl(failed);
      if (cachedSource && audio) {
        if (offlineObjectUrlRef.current) URL.revokeObjectURL(offlineObjectUrlRef.current);
        offlineObjectUrlRef.current = cachedSource;
        audio.src = cachedSource;
        audio.load();
        void audio.play().catch(() => { setTrackLoading(false); setPlayerError(true); });
      } else {
        setTrackLoading(false);
        setPlayerError(true);
      }
      return;
    }
    if (recoveryAttemptedRef.current.has(failed.videoId)) {
      setPlayerRecovery(false);
      setTrackLoading(false);
      setPlayerError(true);
      return;
    }
    recoveryAttemptedRef.current.add(failed.videoId);
    setPlayerRecovery(true);
    setPlayerError(false);
    try {
      const response = await fetch(`${localAudioApi()}/refresh?id=${encodeURIComponent(failed.videoId)}`);
      if (!response.ok || !audio) throw new Error("The selected recording is unavailable");
      audio.addEventListener("loadedmetadata", () => {
        if (resumeAt > 0 && Number.isFinite(audio.duration)) {
          audio.currentTime = Math.min(resumeAt, Math.max(0, audio.duration - 1));
        }
      }, { once: true });
      audio.src = `${streamUrl(failed.videoId)}&retry=${Date.now()}`;
      audio.load();
      await audio.play();
      setTrackLoading(false);
      setPlayerRecovery(false);
      setPlayerError(false);
    } catch {
      setTrackLoading(false);
      setPlayerRecovery(false);
      setPlayerError(true);
    }
  }, []);

  const toggleLike = (id: string) => {
    const isLiked = liked.includes(id);
    setLiked((items) => isLiked ? items.filter((item) => item !== id) : [...items, id]);
    setSavedLikedTracks((items) => {
      if (isLiked) return items.filter((track) => track.id !== id);
      const track = catalog.find((item) => item.id === id);
      return track && !items.some((item) => item.id === id) ? [...items, track] : items;
    });
  };

  const warmTrack = useCallback((track: Track) => {
    if (track.localUrl) return;
    if (warmedTracksRef.current.has(track.videoId)) return;
    warmedTracksRef.current.add(track.videoId);
    void fetch(`${localAudioApi()}/prepare?id=${encodeURIComponent(track.videoId)}`)
      .then((response) => { if (!response.ok) warmedTracksRef.current.delete(track.videoId); })
      .catch(() => warmedTracksRef.current.delete(track.videoId));
  }, []);

  const openPlaylistEditor = (playlist?: Playlist, trackToAdd?: Track) => {
    setPlaylistEditorId(playlist?.id || null);
    setPlaylistName(playlist?.name || "");
    setPlaylistDescription(playlist?.description || "");
    setPlaylistCoverUrl(playlist?.coverUrl || playlist?.tracks[0]?.cover || "");
    setPlaylistPendingTrack(trackToAdd || null);
    setPlaylistEditorError("");
    setPlaylistOpen(true);
  };

  const handlePlaylistCoverChange = async (event: React.ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    event.target.value = "";
    if (!file) return;
    try {
      setPlaylistCoverUrl(await compressAvatarFile(file));
      setPlaylistEditorError("");
    } catch (error) {
      setPlaylistEditorError(error instanceof Error ? error.message : "Could not read that image.");
    }
  };

  const createPlaylist = () => {
    const name = playlistName.trim().slice(0, 60);
    if (!name) return;
    const description = playlistDescription.trim().slice(0, 180) || undefined;
    if (playlistEditorId) {
      setPlaylists((items) => items.map((playlist) => playlist.id !== playlistEditorId ? playlist : {
        ...playlist,
        name,
        description,
        coverUrl: playlistCoverUrl || undefined,
      }));
      setSelectedPlaylistId(playlistEditorId);
    } else {
      const playlist: Playlist = {
        id: createUiId(),
        name,
        description,
        coverUrl: playlistCoverUrl || undefined,
        tracks: playlistPendingTrack ? [playlistPendingTrack] : [],
        createdAt: Date.now(),
      };
      setPlaylists((items) => [...items, playlist]);
      setSelectedPlaylistId(playlist.id);
      setSelectedArtist(null);
      setSelectedAlbum(null);
      setAlbumRelease(null);
      setDetailOpen(false);
      setActiveNav("Library");
      setQuery("");
      requestAnimationFrame(() => scrollAreaRef.current?.scrollTo({ top: 0, behavior: "smooth" }));
    }
    setPlaylistName("");
    setPlaylistDescription("");
    setPlaylistCoverUrl("");
    setPlaylistEditorId(null);
    setPlaylistPendingTrack(null);
    setPlaylistEditorError("");
    setPlaylistOpen(false);
  };

  const focusSearchForPlaylist = () => {
    setSearchFocused(true);
    requestAnimationFrame(() => searchShellRef.current?.querySelector<HTMLInputElement>("input")?.focus());
  };

  const playSelectedPlaylist = () => {
    if (!selectedPlaylist?.tracks.length) return;
    commitUpNext(selectedPlaylist.tracks.slice(1));
    selectTrack(selectedPlaylist.tracks[0]);
  };

  const togglePlaylistTrack = (playlistId: string, track: Track) => {
    setPlaylists((items) => items.map((playlist) => playlist.id !== playlistId ? playlist : {
      ...playlist,
      tracks: playlist.tracks.some((item) => item.videoId === track.videoId)
        ? playlist.tracks.filter((item) => item.videoId !== track.videoId)
        : [...playlist.tracks, track],
    }));
  };

  const saveTrackToPlaylist = (playlistId: string, track: Track) => {
    const playlist = playlists.find((item) => item.id === playlistId);
    if (!playlist || playlist.tracks.some((item) => item.videoId === track.videoId)) return;
    setPlaylists((items) => items.map((item) => item.id !== playlistId ? item : { ...item, tracks: [...item.tracks, track] }));
    setPlaylistSavedId(playlistId);
    setPlaylistSaveFeedback(`Added to ${playlist.name}`);
  };

  const publishOwnPlaylist = async (playlist: Playlist) => {
    if (!backendReady) {
      setCommunityPlaylistNotice("Reconnect to Luma before publishing a playlist.");
      return;
    }
    if (!playlist.tracks.some((track) => !track.localUrl)) {
      setCommunityPlaylistNotice("Add at least one online song before publishing this playlist.");
      return;
    }
    setPublishingPlaylistId(playlist.id);
    setCommunityPlaylistNotice("");
    try {
      await publishPlaylistRemote(getListenerProfileId(), playlist);
      publishedPlaylistSyncRef.current.set(playlist.id, publicPlaylistSignature(playlist, profileName));
      setPlaylists((items) => items.map((item) => item.id === playlist.id ? { ...item, published: true } : item));
      setCommunityPlaylistRefresh((value) => value + 1);
      setCommunityPlaylistNotice("Playlist published. It is now visible to everyone using Luma.");
    } catch (error) {
      setCommunityPlaylistNotice(error instanceof Error ? error.message : "This playlist could not be published.");
    } finally {
      setPublishingPlaylistId(null);
    }
  };

  const unpublishOwnPlaylist = async (playlist: Playlist) => {
    if (!backendReady) {
      setCommunityPlaylistNotice("Reconnect to Luma before changing this playlist.");
      return;
    }
    setPublishingPlaylistId(playlist.id);
    setCommunityPlaylistNotice("");
    try {
      await unpublishPlaylistRemote(getListenerProfileId(), playlist.id);
      publishedPlaylistSyncRef.current.delete(playlist.id);
      setPlaylists((items) => items.map((item) => item.id === playlist.id ? { ...item, published: false } : item));
      setCommunityPlaylistRefresh((value) => value + 1);
      setCommunityPlaylistNotice("Playlist unpublished. It is private again.");
    } catch (error) {
      setCommunityPlaylistNotice(error instanceof Error ? error.message : "This playlist could not be unpublished.");
    } finally {
      setPublishingPlaylistId(null);
    }
  };

  useEffect(() => {
    if (!backendReady || !profileReady) return;
    let active = true;
    const timer = window.setTimeout(() => {
      const syncChangedPublicPlaylists = async () => {
        const profileId = getListenerProfileId();
        for (const playlist of playlists.filter((item) => item.published)) {
          if (!active) return;
          const onlineTracks = playlist.tracks.filter((track) => !track.localUrl);
          if (!onlineTracks.length) {
            try {
              await unpublishPlaylistRemote(profileId, playlist.id);
              publishedPlaylistSyncRef.current.delete(playlist.id);
              if (active) {
                setPlaylists((items) => items.map((item) => item.id === playlist.id ? { ...item, published: false } : item));
                setCommunityPlaylistNotice("An empty playlist was returned to private.");
              }
            } catch { /* Keep the last published copy until the service can update it. */ }
            continue;
          }
          const signature = publicPlaylistSignature(playlist, profileName);
          if (publishedPlaylistSyncRef.current.get(playlist.id) === signature) continue;
          try {
            await publishPlaylistRemote(profileId, playlist);
            publishedPlaylistSyncRef.current.set(playlist.id, signature);
            if (active) setCommunityPlaylistRefresh((value) => value + 1);
          } catch (error) {
            if (active) setCommunityPlaylistNotice(error instanceof Error ? error.message : "A published playlist could not sync its latest changes.");
          }
        }
      };
      void syncChangedPublicPlaylists();
    }, 850);
    return () => {
      active = false;
      window.clearTimeout(timer);
    };
  }, [backendReady, playlists, profileName, profileReady]);

  const playCommunityPlaylist = (playlist: PublicPlaylist, startIndex: number) => {
    const selection = playlist.tracks.slice(startIndex);
    if (!selection.length) return;
    commitUpNext(selection.slice(1));
    selectTrack(selection[0]);
  };

  const addCommunityPlaylistToLibrary = (playlist: PublicPlaylist) => {
    const copy: Playlist = {
      id: createUiId(),
      name: playlist.name,
      description: playlist.description,
      coverUrl: playlist.coverUrl || undefined,
      tracks: playlist.tracks.map((track) => ({ ...track, localUrl: undefined })),
      createdAt: Date.now(),
    };
    setPlaylists((items) => [...items, copy]);
    setSelectedPlaylistId(copy.id);
    setPlaylistTrackQuery("");
    setPlaylistTrackFilter("all");
    setActiveNav("Library");
    setQuery("");
    setCommunityPlaylistNotice("Playlist added to your library.");
  };

  const openLikedSongs = () => {
    updateBrowserRoute({ view: "Library" });
    setSelectedPlaylistId(null);
    setPlaylistTrackQuery("");
    setPlaylistTrackFilter("all");
    setActiveNav("Library");
    setQuery("");
    requestAnimationFrame(() => scrollAreaRef.current?.scrollTo({ top: 0, behavior: "smooth" }));
  };

  const openPlaylist = (id: string) => {
    updateBrowserRoute({ view: "Library", playlistId: id });
    setSelectedPlaylistId(id);
    setPlaylistTrackQuery("");
    setPlaylistTrackFilter("all");
    setActiveNav("Library");
    setQuery("");
    requestAnimationFrame(() => scrollAreaRef.current?.scrollTo({ top: 0, behavior: "smooth" }));
  };

  const navigate = (destination: string) => {
    updateBrowserRoute({ view: destination as AppView });
    clearPlaylistSaveState();
    setAlbumReturnContext(null);
    setPlaybackReturnContext(null);
    if (destination !== "Library") setSelectedPlaylistId(null);
    setQuery("");
    setSelectedArtist(null);
    setSelectedArtistId(null);
    setSelectedAlbum(null);
    setAlbumRelease(null);
    setActiveNav(destination);
    setDetailOpen(false);
    setLyricsFocus(false);
    if (destination === "Downloads" || destination === "Library" || destination === "Favorite Songs" || destination === "Playlists") {
      requestAnimationFrame(() => scrollAreaRef.current?.scrollTo({ top: 0, behavior: "smooth" }));
    }
    if (destination === "Albums") setAlbumLimit(17);
    if (destination === "Artists") setArtistLimit(12);
    if (destination === "Radio") {
      setRadioStyle("For you");
      setRadioStyleTracks([]);
      setRadioStyleError("");
      setRadioLimit(8);
    }
    if (destination === "Library" || destination === "Favorite Songs") setSelectedPlaylistId(null);
  };

  const returnFromPlayback = () => {
    const context = playbackReturnContext;
    clearPlaylistSaveState();
    setDetailOpen(false);
    setLyricsFocus(false);
    setPlaybackReturnContext(null);
    setSearchFocused(false);
    if (!context) {
      setActiveNav("Browse");
      setQuery("");
      updateBrowserRoute({ view: "Browse" }, true);
      requestAnimationFrame(() => scrollAreaRef.current?.scrollTo({ top: 0, behavior: "smooth" }));
      return;
    }
    setActiveNav(context.activeNav);
    setQuery(context.query);
    setSearching(Boolean(context.query.trim()));
    setSearchCategory(context.searchCategory);
    setSearchPage(context.searchPage);
    setSelectedArtist(context.selectedArtist);
    setSelectedArtistId(context.selectedArtistId);
    setSelectedAlbum(context.selectedAlbum);
    setAlbumRelease(context.albumRelease);
    setAlbumReturnContext(context.albumReturnContext);
    setSelectedPlaylistId(context.selectedPlaylistId);
    setPlaylistTrackQuery(context.playlistTrackQuery);
    setPlaylistTrackFilter(context.playlistTrackFilter);
    updateBrowserRoute({
      view: context.selectedAlbum ? "Albums" : context.selectedArtist ? "Artists" : context.selectedPlaylistId ? "Library" : context.activeNav as AppView,
      query: context.query || undefined,
      albumId: context.selectedAlbum?.id,
      albumTitle: context.selectedAlbum?.title,
      albumArtist: context.selectedAlbum?.artist,
      albumCover: context.selectedAlbum?.cover,
      artistId: context.selectedArtistId || undefined,
      artistName: context.selectedArtist || undefined,
      playlistId: context.selectedPlaylistId || undefined,
    }, true);
    requestAnimationFrame(() => scrollAreaRef.current?.scrollTo({ top: context.scrollTop, behavior: "smooth" }));
  };

  const openNowPlaying = () => {
    if (!detailOpen) capturePlaybackReturnContext();
    updateBrowserRoute({ view: "Browse", screen: "player" });
    setAlbumReturnContext(null);
    setQuery("");
    setSelectedArtist(null);
    setSelectedArtistId(null);
    setSelectedAlbum(null);
    setAlbumRelease(null);
    setActiveNav("Browse");
    setDetailOpen(true);
    setLyricsFocus(false);
    requestAnimationFrame(() => scrollAreaRef.current?.scrollTo({ top: 0, behavior: "smooth" }));
  };

  const openLyrics = () => {
    if (!detailOpen) capturePlaybackReturnContext();
    updateBrowserRoute({ view: "Browse", screen: "player", lyrics: true });
    setAlbumReturnContext(null);
    setQuery("");
    setSelectedArtist(null);
    setSelectedArtistId(null);
    setSelectedAlbum(null);
    setAlbumRelease(null);
    setActiveNav("Browse");
    setDetailOpen(true);
    setLyricsFocus(true);
    requestAnimationFrame(() => document.querySelector<HTMLElement>(".lyrics-focus-header")?.scrollIntoView({ behavior: "smooth", block: "start" }));
  };

  const openArtist = (artist: string, artistId?: string) => {
    setSelectedArtist(artist);
    setSelectedArtistId(artistId || null);
    setArtistReleases([]);
    setArtistCover("");
    setArtistLoading(true);
    setArtistError(null);
    setArtistReloadKey((key) => key + 1);
    setSelectedAlbum(null);
    setAlbumRelease(null);
    setAlbumLoading(false);
    setActiveNav("Artists");
    startSearch(artist);
    updateBrowserRoute({ view: "Artists", query: artist, artistName: artist, artistId });
  };

  const openAlbum = (album: SearchEntity) => {
    clearPlaylistSaveState();
    updateBrowserRoute({
      view: "Albums",
      query: query.trim() || undefined,
      albumId: album.id,
      albumTitle: album.title,
      albumArtist: album.artist,
      albumCover: album.cover,
    });
    setAlbumReturnContext({
      activeNav,
      query,
      searchCategory,
      scrollTop: scrollAreaRef.current?.scrollTop || 0,
    });
    setSelectedAlbum(album);
    const cachedRelease = albumCacheRef.current.get(album.id);
    setAlbumRelease(cachedRelease || null);
    setAlbumLoading(!cachedRelease);
    setAlbumError(null);
    setActiveNav("Albums");
    setSearchFocused(false);
    requestAnimationFrame(() => scrollAreaRef.current?.scrollTo({ top: 0, behavior: "smooth" }));
  };

  const returnFromAlbum = () => {
    clearPlaylistSaveState();
    const context = albumReturnContext;
    setSelectedAlbum(null);
    setAlbumRelease(null);
    setAlbumLoading(false);
    setAlbumError(null);
    setAlbumReturnContext(null);
    if (!context) {
      updateBrowserRoute({ view: "Albums" }, true);
      return;
    }
    setActiveNav(context.activeNav);
    setQuery(context.query);
    setSearchCategory(context.searchCategory);
    updateBrowserRoute({ view: context.activeNav as AppView, query: context.query || undefined }, true);
    requestAnimationFrame(() => scrollAreaRef.current?.scrollTo({ top: context.scrollTop, behavior: "smooth" }));
  };

  useEffect(() => {
    const restoreRoute = () => {
      clearPlaylistSaveState();
      const route = parseAppRouteUrl(window.location.search);
      const album = route.albumId ? {
        type: "album" as const,
        id: route.albumId,
        title: route.albumTitle || "Album",
        artist: route.albumArtist || "",
        cover: route.albumCover || "",
      } : null;
      const cachedAlbum = album ? albumCacheRef.current.get(album.id) || null : null;
      setActiveNav(route.screen ? "Browse" : route.view);
      setQuery(route.query || "");
      setSearchCategory("all");
      setSearchPage(1);
      setSearchRequestId((id) => id + 1);
      setSearchFocused(false);
      setSearchResultQuery("");
      setSearchError(null);
      setSelectedArtist(route.artistName || null);
      setSelectedArtistId(route.artistId || null);
      setSelectedAlbum(album);
      setAlbumRelease(cachedAlbum);
      setAlbumLoading(Boolean(album && !cachedAlbum));
      setAlbumError(null);
      setAlbumReturnContext(null);
      setSelectedPlaylistId(route.playlistId || null);
      setDetailOpen(route.screen === "player");
      setLyricsFocus(Boolean(route.screen === "player" && route.lyrics));
      setPlaybackReturnContext(null);
      setPlaylistTrackQuery("");
      setPlaylistTrackFilter("all");
      if (route.artistName) {
        setArtistReleases([]);
        setArtistCover("");
        setArtistLoading(true);
        setArtistError(null);
        setArtistReloadKey((key) => key + 1);
      }
    };

    restoreRoute();
    if (!new URLSearchParams(window.location.search).has("view")) {
      updateBrowserRoute(parseAppRouteUrl(window.location.search), true);
    }
    window.addEventListener("popstate", restoreRoute);
    return () => window.removeEventListener("popstate", restoreRoute);
  }, [clearPlaylistSaveState, updateBrowserRoute]);

  const openTrackAlbum = (track: Track) => {
    if (track.albumId) {
      openAlbum({ type: "album", id: track.albumId, title: track.album || track.title, artist: track.artist, cover: track.cover });
      return;
    }
    startSearch(`${track.album} ${track.artist}`.trim());
  };

  const chooseSearchSuggestion = (suggestion: SearchSuggestion) => {
    setSearchFocused(false);
    setSearchActiveIndex(-1);
    if (suggestion.kind === "track") {
      selectTrack(suggestion.track);
      return;
    }
    if (suggestion.kind === "artist") {
      openArtist(suggestion.entity.title, suggestion.entity.id);
      return;
    }
    openAlbum(suggestion.entity);
  };

  const handleSearchKeyDown = (event: React.KeyboardEvent<HTMLInputElement>) => {
    if (event.key === "Escape") {
      setSearchFocused(false);
      setSearchActiveIndex(-1);
      return;
    }
    if (event.key === "Enter" && query.trim()) {
      event.preventDefault();
      if (searchActiveIndex >= 0 && searchSuggestions[searchActiveIndex]) {
        chooseSearchSuggestion(searchSuggestions[searchActiveIndex]);
      } else {
        setSearchFocused(false);
        setSearchActiveIndex(-1);
      }
      return;
    }
    if (!searchSuggestions.length) return;
    if (event.key === "ArrowDown") {
      event.preventDefault();
      setSearchFocused(true);
      setSearchActiveIndex((index) => (index + 1) % searchSuggestions.length);
    } else if (event.key === "ArrowUp") {
      event.preventDefault();
      setSearchFocused(true);
      setSearchActiveIndex((index) => (index <= 0 ? searchSuggestions.length - 1 : index - 1));
    }
  };

  const refreshFeed = () => {
    setDiscoverySalt(createUiId());
    setDetailOpen(false);
    navigate("Browse");
  };

  const loadMoreRecommendations = async () => {
    if (moreRecommendationsLoading || !backendReady) return;
    setMoreRecommendationsLoading(true);
    const seed = tasteSeeds.length ? tasteSeeds.join("|") : current.artist;
    const seedIds = tasteSeedTracks.map((track) => track.videoId).join(",") || current.videoId;
    const excluded = [...new Set([
      current.videoId,
      ...recommendations.map((track) => track.videoId),
      ...listeningHistory.map((item) => item.track.videoId),
      ...playbackHistory.map((track) => track.videoId),
    ])].slice(-120).join(",");
    try {
      const response = await fetch(`${localAudioApi()}/recommend?seed=${encodeURIComponent(seed)}&seedId=${encodeURIComponent(seedIds)}&exclude=${encodeURIComponent(excluded)}`);
      const payload = await response.json() as { tracks?: ApiTrack[] };
      if (!response.ok) throw new Error("Recommendations unavailable");
      const incoming = mapApiTracks(payload.tracks || []);
      setRecommendations((previous) => [...previous, ...incoming].filter((track, index, items) => items.findIndex((item) => item.videoId === track.videoId) === index).slice(0, 120));
    } catch {
      // Keep the current carousel intact when the local service is briefly unavailable.
    } finally {
      setMoreRecommendationsLoading(false);
    }
  };

  const readCarouselPosition = (element: HTMLDivElement) => {
    const max = Math.max(0, element.scrollWidth - element.clientWidth);
    return {
      progress: max ? Math.min(1, Math.max(0, element.scrollLeft / max)) : 1,
      canPrev: element.scrollLeft > 4,
      canNext: element.scrollLeft < max - 4,
    };
  };

  const scrollArtists = (direction: -1 | 1) => {
    const carousel = artistCarouselRef.current;
    if (!carousel) return;
    carousel.scrollBy({ left: direction * Math.max(260, carousel.clientWidth * 0.72), behavior: "smooth" });
  };

  const loadRadioStyle = async (style: string) => {
    const requestId = ++radioStyleRequestRef.current;
    setRadioStyle(style);
    setRadioLimit(8);
    setRadioStyleError("");
    if (style === "For you") {
      setRadioStyleLoading(false);
      setRadioStyleTracks([]);
      setDiscoverySalt(createUiId());
      return;
    }
    setRadioStyleLoading(true);
    setRadioStyleTracks([]);
    try {
      const categoryTitle: Record<string, string> = {
        Pop: "Pop",
        Urban: "Latin urban",
        "R&B": "R&B & soul",
        Electronic: "Dance & electronic",
        Indie: "Indie & alternative",
        Chill: "Chill",
        Workout: "Workout",
      };
      const targetTitle = categoryTitle[style];
      if (!targetTitle) throw new Error("Choose a supported radio style.");
      let categories = moodCategories;
      if (!categories.length) {
        const categoryResponse = await fetch(`${localAudioApi()}/moods`);
        const categoryPayload = await categoryResponse.json() as { categories?: MoodCategory[]; error?: string };
        if (!categoryResponse.ok) throw new Error(categoryPayload.error || "Radio styles are unavailable right now.");
        categories = categoryPayload.categories || [];
        setMoodCategories(categories);
      }
      const category = categories.find((item) => item.title.localeCompare(targetTitle, undefined, { sensitivity: "accent" }) === 0);
      if (!category) throw new Error(`${style} radio is unavailable right now.`);
      const response = await fetch(`${localAudioApi()}/mood-playlists?params=${encodeURIComponent(category.id)}`);
      const payload = await response.json() as { tracks?: ApiTrack[]; error?: string };
      if (!response.ok) throw new Error(payload.error || `${style} radio is unavailable right now.`);
      const styledTracks = mapApiTracks(payload.tracks || []).slice(0, 40);
      if (requestId === radioStyleRequestRef.current) setRadioStyleTracks(styledTracks);
    } catch (error) {
      if (requestId === radioStyleRequestRef.current) {
        setRadioStyleTracks([]);
        setRadioStyleError(error instanceof Error ? error.message : `${style} radio is unavailable right now.`);
      }
    } finally {
      if (requestId === radioStyleRequestRef.current) setRadioStyleLoading(false);
    }
  };

  const loadMoreAlbums = () => {
    setAlbumLimit((limit) => limit + 16);
    void loadMoreRecommendations();
  };

  const loadMoreArtists = () => {
    setArtistLimit((limit) => limit + 12);
    void loadMoreRecommendations();
  };

  const loadMoreRadio = () => {
    setRadioLimit((limit) => limit + 8);
    if (radioStyle === "For you") void loadMoreRecommendations();
  };

  const scrollGenres = (direction: -1 | 1) => {
    genreCarouselRef.current?.scrollBy({ left: direction * 280, behavior: "smooth" });
  };

  useEffect(() => {
    const frame = requestAnimationFrame(() => {
      if (artistCarouselRef.current) setArtistScroll(readCarouselPosition(artistCarouselRef.current));
    });
    return () => cancelAnimationFrame(frame);
  }, [activeNav, detailOpen, popularArtists.length, recommendations.length]);

  const startRadio = async (seedTrack: Track) => {
    setShuffleEnabled(true);
    try {
      const response = await fetch(`${localAudioApi()}/recommend?seed=${encodeURIComponent(seedTrack.artist)}&seedId=${encodeURIComponent(seedTrack.videoId)}&exclude=${encodeURIComponent(seedTrack.videoId)}`);
      const payload = await response.json() as { tracks?: ApiTrack[] };
      if (response.ok) {
        const stationTracks = mapApiTracks(payload.tracks || []).filter((track) => track.videoId !== seedTrack.videoId);
        commitUpNext(stationTracks);
        stationTracks.slice(0, 4).forEach(warmTrack);
      }
    } catch {
      // Start the seed even if the station cannot be expanded immediately.
    }
    selectTrack(seedTrack);
  };

  const playShuffle = () => {
    const pool = results.length ? results : catalog;
    if (!pool.length) return;
    setShuffleEnabled(true);
    selectTrack(pool[Math.floor(Math.random() * pool.length)]);
  };

  const importLocalFiles = async (files: FileList | null) => {
    if (!files?.length) return;
    setLocalFilesSaving(true);
    setLocalFilesError("");
    setLocalFilesNotice("");
    try {
      const savedCount = await saveLocalAudioFiles(Array.from(files));
      const records = await readLocalAudioFiles();
      const imported = records.map((record, index) => {
        let localUrl = localAudioUrlsRef.current.get(record.id);
        if (!localUrl) {
          localUrl = URL.createObjectURL(record.blob);
          localAudioUrlsRef.current.set(record.id, localUrl);
        }
        return localRecordToTrack(record, localUrl, index);
      });
      setLocalFiles(imported);
      setLocalFilesNotice(`${savedCount} ${savedCount === 1 ? "audio file added" : "audio files added"}. Stored on this device.`);
      setActiveNav("Local Files");
      setQuery("");
    } catch (error) {
      setLocalFilesError(error instanceof Error ? error.message : "Could not save local audio files.");
    } finally {
      setLocalFilesSaving(false);
      if (localFilesInputRef.current) localFilesInputRef.current.value = "";
      if (localFolderInputRef.current) localFolderInputRef.current.value = "";
    }
  };

  const loadMoodCategory = useCallback(async (category: MoodCategory) => {
    setSelectedMoodId(category.id);
    setMoodError("");
    const requestId = ++moodRequestIdRef.current;
    const cached = moodCacheRef.current.get(category.id);
    if (cached) {
      setMoodTracks(cached);
      setMoodLoading(false);
      return;
    }
    if (!backendReady) {
      setMoodTracks([]);
      setMoodLoading(false);
      setMoodError("Connect to the music service to load this mood.");
      return;
    }
    setMoodLoading(true);
    try {
      const response = await fetch(`${localAudioApi()}/mood-playlists?params=${encodeURIComponent(category.id)}`);
      const payload = await response.json() as { tracks?: ApiTrack[]; error?: string };
      if (!response.ok) throw new Error(payload.error || "Could not load this mood.");
      const loadedTracks = mapApiTracks(payload.tracks || []);
      if (requestId !== moodRequestIdRef.current) return;
      moodCacheRef.current.set(category.id, loadedTracks);
      setMoodTracks(loadedTracks);
      if (!loadedTracks.length) setMoodError("No tracks are available for this mood yet.");
    } catch (error) {
      if (requestId !== moodRequestIdRef.current) return;
      setMoodTracks([]);
      setMoodError(error instanceof Error ? error.message : "Could not load this mood.");
    } finally {
      if (requestId === moodRequestIdRef.current) setMoodLoading(false);
    }
  }, [backendReady]);

  const refreshOfflineLibrary = useCallback(() => setOfflineEntries(readOfflineIndex()), []);

  const saveTrackOffline = useCallback(async (track: Track) => {
    if (track.localUrl || hasOfflineTrack(track.videoId) || offlineDownloadLocksRef.current.has(track.videoId)) return;
    if (!navigator.onLine) {
      setOfflineTransfer("Connect to download music first.");
      return;
    }
    offlineDownloadLocksRef.current.add(track.videoId);
    setDownloadingTrackIds((currentIds) => new Set(currentIds).add(track.videoId));
    setOfflineProgress({ completed: 0, total: 1, trackTitle: track.title, bytesLoaded: 0, bytesTotal: 0 });
    setOfflineTransfer(`Saving ${track.title}…`);
    try {
      await downloadTrack(track, (bytesLoaded, bytesTotal) => {
        setOfflineProgress({ completed: 0, total: 1, trackTitle: track.title, bytesLoaded, bytesTotal });
        setOfflineTransfer(bytesTotal > 0
          ? `Saving ${track.title} · ${offlineStorageLabel(bytesLoaded)} of ${offlineStorageLabel(bytesTotal)}`
          : `Saving ${track.title} · ${offlineStorageLabel(bytesLoaded)} received`);
      });
      refreshOfflineLibrary();
      setOfflineTransfer(`${track.title} is ready offline.`);
    } catch (error) {
      setOfflineTransfer(error instanceof Error ? error.message : `Could not save ${track.title}.`);
    } finally {
      offlineDownloadLocksRef.current.delete(track.videoId);
      setDownloadingTrackIds((currentIds) => {
        const next = new Set(currentIds);
        next.delete(track.videoId);
        return next;
      });
      setOfflineProgress(null);
    }
  }, [refreshOfflineLibrary]);

  const saveLibraryOffline = useCallback(async () => {
    if (offlineCollectionBusyRef.current) return;
    const collection = selectedPlaylist?.tracks || likedTracks;
    if (!collection.length) {
      setOfflineTransfer("Add songs to your library before saving them offline.");
      return;
    }
    if (!navigator.onLine) {
      setOfflineTransfer("Connect to download this collection first.");
      return;
    }
    const pendingTracks = collection.filter((track) => !track.localUrl && !hasOfflineTrack(track.videoId));
    if (!pendingTracks.length) {
      setOfflineTransfer("Everything in this collection is already saved offline.");
      return;
    }
    offlineCollectionBusyRef.current = true;
    setOfflineCollectionBusy(true);
    pendingTracks.forEach((track) => offlineDownloadLocksRef.current.add(track.videoId));
    setDownloadingTrackIds((currentIds) => new Set([...currentIds, ...pendingTracks.map((track) => track.videoId)]));
    setOfflineProgress({ completed: 0, total: pendingTracks.length, trackTitle: pendingTracks[0].title, bytesLoaded: 0, bytesTotal: 0 });
    try {
      await downloadTracks(pendingTracks, (completed, total, track, bytesLoaded, bytesTotal) => {
        setOfflineProgress({ completed, total, trackTitle: track.title, bytesLoaded, bytesTotal });
        const progress = `${Math.min(completed + (bytesLoaded && bytesTotal ? bytesLoaded / bytesTotal : 0), total).toFixed(bytesLoaded && bytesTotal ? 1 : 0)} of ${total}`;
        const size = bytesLoaded > 0 ? ` · ${offlineStorageLabel(bytesLoaded)}${bytesTotal > 0 ? ` of ${offlineStorageLabel(bytesTotal)}` : " received"}` : "";
        setOfflineTransfer(`Saving ${progress} · ${track.title}${size}`);
      });
      refreshOfflineLibrary();
      setOfflineTransfer(`${selectedPlaylist?.name || "Liked songs"} is ready offline.`);
    } catch (error) {
      refreshOfflineLibrary();
      setOfflineTransfer(error instanceof Error ? error.message : "Some songs could not be saved. Try again with a stable connection.");
    } finally {
      pendingTracks.forEach((track) => offlineDownloadLocksRef.current.delete(track.videoId));
      setDownloadingTrackIds((currentIds) => {
        const next = new Set(currentIds);
        pendingTracks.forEach((track) => next.delete(track.videoId));
        return next;
      });
      setOfflineProgress(null);
      offlineCollectionBusyRef.current = false;
      setOfflineCollectionBusy(false);
    }
  }, [likedTracks, refreshOfflineLibrary, selectedPlaylist]);

  const removeSavedTrack = useCallback(async (track: Track) => {
    await removeOfflineTrack(track.videoId);
    refreshOfflineLibrary();
  }, [refreshOfflineLibrary]);

  const formatTime = durationLabel;

  useEffect(() => {
    selectTrackRef.current = selectTrack;
  }, [selectTrack]);

  useEffect(() => {
    togglePlaybackRef.current = togglePlayback;
  }, [togglePlayback]);

  useEffect(() => {
    const syncOfflineState = () => {
      setNetworkOnline(navigator.onLine);
      refreshOfflineLibrary();
    };
    syncOfflineState();
    window.addEventListener("online", syncOfflineState);
    window.addEventListener("offline", syncOfflineState);
    return () => {
      window.removeEventListener("online", syncOfflineState);
      window.removeEventListener("offline", syncOfflineState);
      if (offlineObjectUrlRef.current) URL.revokeObjectURL(offlineObjectUrlRef.current);
    };
  }, [refreshOfflineLibrary]);

  useEffect(() => {
    let mounted = true;
    const startupControllers: AbortController[] = [];
    const startupTimeouts: number[] = [];
    const applySavedProfile = (saved: SavedProfile | null) => {
      if (!mounted || !saved) return;
      try {
        if (saved?.liked?.every((id) => typeof id === "string")) setLiked(saved.liked);
        if (Array.isArray(saved?.likedTracks)) setSavedLikedTracks(saved.likedTracks.map(normalizeSavedTrack));
        let restoredCurrent = currentRef.current;
        if (saved?.current && typeof saved.current.videoId === "string" && typeof saved.current.title === "string") {
          restoredCurrent = normalizeSavedTrack(saved.current);
          setCurrent(restoredCurrent);
          currentRef.current = restoredCurrent;
        }
        markTracksPlayed([restoredCurrent.videoId]);
        if (typeof saved?.volume === "number" && saved.volume >= 0 && saved.volume <= 100) setVolume(saved.volume);
        if (typeof saved?.profileName === "string" && saved.profileName.trim()) {
          setProfileName(saved.profileName.slice(0, 60));
          setProfileDraft(saved.profileName.slice(0, 60));
        }
        if (typeof saved?.profileEmail === "string") setProfileEmail(saved.profileEmail.slice(0, 120));
        if (typeof saved?.profileAvatar === "string") setProfileAvatar(saved.profileAvatar);
        if (typeof saved?.googleEmail === "string") setGoogleEmail(saved.googleEmail.slice(0, 120));
        if (typeof saved?.profileAccent === "string" && profileColors.includes(saved.profileAccent)) setProfileAccent(saved.profileAccent);
        if (typeof saved?.darkMode === "boolean") setDarkMode(saved.darkMode);
        if (typeof saved?.notificationsRead === "boolean") setNotificationsRead(saved.notificationsRead);
        if (Array.isArray(saved?.playlists)) {
          setPlaylists(saved.playlists.filter((playlist) => playlist?.id && playlist?.name && Array.isArray(playlist.tracks)).map((playlist) => ({
            ...playlist,
            tracks: playlist.tracks.map(normalizeSavedTrack),
          })));
        }
        if (Array.isArray(saved?.upNext)) {
          const restoredQueue = saved.upNext.filter((track) => track?.videoId && track?.title).map(normalizeSavedTrack).slice(0, 100);
          upNextRef.current = restoredQueue;
          setUpNext(restoredQueue);
        }
        if (Array.isArray(saved?.listeningHistory)) {
          const restoredListeningHistory = saved.listeningHistory
            .filter((item) => item?.track?.videoId && Number.isFinite(item.plays))
            .map((item) => ({ ...item, track: normalizeSavedTrack(item.track) }))
            .slice(0, 60);
          markTracksPlayed(restoredListeningHistory.map((item) => item.track.videoId));
          setListeningHistory(restoredListeningHistory);
        }
        const restoredPlaybackHistory = Array.isArray(saved.playbackHistory)
          ? saved.playbackHistory.filter((track) => track?.videoId && track?.title).map(normalizeSavedTrack).slice(-50)
          : [];
        markTracksPlayed(restoredPlaybackHistory.map((track) => track.videoId));
        const sessionHistory = restoredPlaybackHistory.length ? restoredPlaybackHistory : [restoredCurrent];
        const sessionCursor = Math.min(Math.max(0, Number(saved.historyCursor) || sessionHistory.length - 1), sessionHistory.length - 1);
        playbackHistoryRef.current = sessionHistory;
        historyCursorRef.current = sessionCursor;
        setHistoryCursor(sessionCursor);
        setPlaybackHistory(sessionHistory);
      } catch {
        // A malformed remote profile must not erase the valid local fallback.
      }
    };
    let listenerId: string | null = null;
    try {
      const deviceId = getListenerDeviceId();
      const selectedId = readSelectedListenerProfileId();
      const profiles = readListenerProfiles().filter((profile) => profile.deviceId === deviceId || profile.syncPending || profile.id === selectedId);
      queueMicrotask(() => { if (mounted) setListenerProfiles(profiles); });
      let selectedListenerId = selectedId;
      if (!selectedListenerId && hasLegacyListenerData()) selectedListenerId = getListenerProfileId();
      const sessionProfileSelected = Boolean(selectedListenerId && hasActiveListenerSession(selectedListenerId));
      listenerId = sessionProfileSelected ? selectedListenerId : null;

      if (!sessionProfileSelected) {
        queueMicrotask(() => { if (mounted) setProfileSelectionRequired(true); });
      } else if (listenerId) {
        queueMicrotask(() => { if (mounted) setProfileSelectionRequired(false); });
        const localProfile = localStorage.getItem(`luma-profile:${listenerId}`)
          || (profiles.length <= 1 ? localStorage.getItem("luma-profile") : null);
        applySavedProfile(JSON.parse(localProfile || "null") as SavedProfile | null);
        const storedIdentity = readListenerIdentity(listenerId);
        queueMicrotask(() => {
          if (!mounted) return;
          if (storedIdentity.name) {
            setProfileName(storedIdentity.name);
            setProfileDraft(storedIdentity.name);
          }
          if (storedIdentity.email) setProfileEmail(storedIdentity.email);
          if (storedIdentity.avatarDataUrl) setProfileAvatar(storedIdentity.avatarDataUrl);
          if (storedIdentity.googleEmail) setGoogleEmail(storedIdentity.googleEmail);
        });

        if (!profiles.some((profile) => profile.id === listenerId)) {
          let savedName = "";
          try {
            const parsed = JSON.parse(localProfile || "null") as SavedProfile | null;
            savedName = typeof parsed?.profileName === "string" ? parsed.profileName : "";
          } catch { /* Use the listener identity as the fallback name. */ }
          saveListenerProfile({
            id: listenerId,
            name: storedIdentity.name || savedName || "Listener",
            avatarDataUrl: storedIdentity.avatarDataUrl,
            createdAt: storedIdentity.createdAt || Date.now(),
          });
          const updatedProfiles = readListenerProfiles();
          queueMicrotask(() => { if (mounted) setListenerProfiles(updatedProfiles); });
        }
      }
    } catch {
      queueMicrotask(() => { if (mounted) setListenerProfiles([]); });
      listenerId = null;
      queueMicrotask(() => { if (mounted) setProfileSelectionRequired(true); });
    }
    const requestWithTimeout = async (url: string, timeoutMs: number, headers?: HeadersInit) => {
      const controller = new AbortController();
      startupControllers.push(controller);
      const timeout = window.setTimeout(() => controller.abort(), timeoutMs);
      startupTimeouts.push(timeout);
      try {
        return await fetch(url, { cache: "no-store", signal: controller.signal, headers });
      } finally {
        window.clearTimeout(timeout);
      }
    };
    queueMicrotask(() => { if (mounted) setStartupStatus("Checking audio service"); });
    void (async () => {
      setStartupStatus("Loading your listening space");
      const profilesController = new AbortController();
      startupControllers.push(profilesController);
      const profilesTimeout = window.setTimeout(() => profilesController.abort(), 2200);
      startupTimeouts.push(profilesTimeout);
      const healthRequest = requestWithTimeout(`${localAudioApi()}/health`, 1600)
        .then((response) => response.ok)
        .catch(() => false);
      const profilesRequest = fetchListenerProfiles(profilesController.signal)
        .then((profiles) => ({ profiles, failed: false as const }))
        .catch(() => ({ profiles: [] as ReturnType<typeof readListenerProfiles>, failed: true as const }))
        .finally(() => window.clearTimeout(profilesTimeout));
      const profileRequest = listenerId
        ? requestWithTimeout(`${localAudioApi()}/profile?profile=${encodeURIComponent(listenerId)}`, 2200, { "x-luma-device-id": getListenerDeviceId() })
          .then(async (response) => response.ok ? await response.json() as { profile?: SavedProfile } : null)
          .catch(() => null)
        : Promise.resolve(null);
      const [healthReady, profileResult, savedProfile] = await Promise.all([healthRequest, profilesRequest, profileRequest]);
      if (!mounted) return;
      const serviceReady = healthReady || !profileResult.failed;
      setBackendReady(serviceReady);

      if (!profileResult.failed) {
        const remoteProfiles = profileResult.profiles;
        const deviceId = getListenerDeviceId();
        const localProfiles = readListenerProfiles().filter((profile) => profile.deviceId === deviceId || profile.syncPending || profile.id === listenerId);
        const localById = new Map(localProfiles.map((profile) => [profile.id, profile]));
        const remoteIds = new Set(remoteProfiles.map((profile) => profile.id));
        const localProfilesToSync = localProfiles
          .filter((profile) => !remoteIds.has(profile.id) && (profile.syncPending || profile.id === listenerId))
          .map((profile) => profile.id === listenerId && !profile.syncPending ? { ...profile, syncPending: true } : profile);
        const mergedProfiles = [
          ...remoteProfiles.map((remote) => {
            const local = localById.get(remote.id);
            return local?.syncPending
              ? local
              : { ...remote, avatarDataUrl: remote.avatarDataUrl || local?.avatarDataUrl || "", syncPending: false };
          }),
          ...localProfilesToSync,
        ];
        replaceListenerProfiles(mergedProfiles);
        setListenerProfiles(mergedProfiles);

        // Pending local identities sync in the background so they do not hold
        // the first mobile paint behind a chain of profile writes.
        void (async () => {
          for (const profile of mergedProfiles) {
            if (!profile.syncPending || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(profile.id)) continue;
            try {
              await saveListenerProfileRemote(profile);
              markListenerProfileSynced(profile.id);
            } catch (error) {
              if (error instanceof ListenerProfileRequestError && error.code === "profile_device_conflict" && profile.id === listenerId) {
                const forkedProfile = forkListenerProfileForDevice(profile);
                try {
                  await saveListenerProfileRemote(forkedProfile);
                  markListenerProfileSynced(forkedProfile.id);
                } catch {
                  setProfileSelectionNotice("Your profile was separated for this device and will sync when the server is available.");
                }
                window.location.reload();
                return;
              }
              if (error instanceof ListenerProfileRequestError && error.status === 409 && mounted) setProfileSelectionNotice(error.message);
            }
          }
          if (mounted) setListenerProfiles(readListenerProfiles());
        })();
      }

      if (savedProfile?.profile && Object.keys(savedProfile.profile).length) applySavedProfile(savedProfile.profile);
      if (!mounted) return;
      if (listenerId) setProfileReady(true);
      setStartupResolved(true);
    })();
    void fetch("/api/me", { cache: "no-store" })
      .then((response) => response.ok ? response.json() as Promise<{ user: Viewer | null }> : null)
      .then((payload) => setViewer(payload?.user ?? null))
      .catch(() => setViewer(null));
    if ("serviceWorker" in navigator) {
      void navigator.serviceWorker.register("/sw.js", { updateViaCache: "none" }).then((registration) => registration.update());
    }
    const captureInstall = (event: Event) => {
      event.preventDefault();
      setInstallPrompt(event as InstallPromptEvent);
    };
    const focusSearch = (event: KeyboardEvent) => {
      if (document.querySelector("[data-profile-selection]")) return;
      if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "k") {
        event.preventDefault();
        document.querySelector<HTMLInputElement>(".search-box input")?.focus();
      }
      if (event.code === "Space" && document.activeElement?.tagName !== "INPUT") {
        event.preventDefault();
        togglePlaybackRef.current();
      }
    };
    window.addEventListener("beforeinstallprompt", captureInstall);
    window.addEventListener("keydown", focusSearch);
    return () => {
      mounted = false;
      startupControllers.forEach((controller) => controller.abort());
      startupTimeouts.forEach((timeout) => window.clearTimeout(timeout));
      window.removeEventListener("beforeinstallprompt", captureInstall);
      window.removeEventListener("keydown", focusSearch);
    };
  }, [markTracksPlayed]);

  useEffect(() => {
    const audio = audioRef.current;
    if (audio) audio.volume = volume / 100;
  }, [volume]);

  useEffect(() => {
    const audio = audioRef.current;
    if (!audio || !playing) return;

    const syncProgress = () => {
      if (audio.paused || audio.seeking || progressSeekRef.current) return;
      if (Number.isFinite(audio.currentTime)) setProgress(audio.currentTime);
    };

    syncProgress();
    const interval = window.setInterval(syncProgress, 250);
    return () => window.clearInterval(interval);
  }, [current.videoId, playing]);

  useEffect(() => {
    const term = query.trim();
    const controller = new AbortController();
    if (!term) {
      queueMicrotask(() => {
        if (controller.signal.aborted) return;
        setSearching(false);
        setSearchError(null);
      });
      return () => controller.abort();
    }

    const trackLimit = Math.min(72, searchPage * 24);
    const entityLimit = Math.min(36, searchPage * 12);
    const cacheKey = `${term.toLocaleLowerCase()}|${searchPage}`;
    const cached = searchCacheRef.current.get(cacheKey);
    if (cached) {
      queueMicrotask(() => {
        if (controller.signal.aborted) return;
        setRemoteResults(mapApiTracks(cached.tracks || []));
        setSearchArtists(Array.isArray(cached.artists) ? cached.artists : []);
        setSearchAlbums(Array.isArray(cached.albums) ? cached.albums : []);
        setSearchHasMore({ tracks: Boolean(cached.hasMore?.tracks), artists: Boolean(cached.hasMore?.artists), albums: Boolean(cached.hasMore?.albums) });
        setSearchResultQuery(term);
        setSearchError(null);
        setBackendReady(true);
        setSearching(false);
      });
      return () => controller.abort();
    }

    const timer = window.setTimeout(() => {
      setSearching(true);
      setSearchError(null);
      void fetch(`${localAudioApi()}/search?q=${encodeURIComponent(term)}&limit=${trackLimit}&entityLimit=${entityLimit}`, { signal: controller.signal })
        .then(async (response) => {
          const payload = await response.json() as RemoteSearchPayload;
          if (!response.ok) throw new Error(payload.error || "Search failed.");
          searchCacheRef.current.delete(cacheKey);
          searchCacheRef.current.set(cacheKey, payload);
          if (searchCacheRef.current.size > 48) searchCacheRef.current.delete(searchCacheRef.current.keys().next().value as string);
          setRemoteResults(mapApiTracks(payload.tracks || []));
          setSearchArtists(Array.isArray(payload.artists) ? payload.artists : []);
          setSearchAlbums(Array.isArray(payload.albums) ? payload.albums : []);
          setSearchHasMore({ tracks: Boolean(payload.hasMore?.tracks), artists: Boolean(payload.hasMore?.artists), albums: Boolean(payload.hasMore?.albums) });
          setSearchResultQuery(term);
          setBackendReady(true);
        })
        .catch((error: unknown) => {
          if (controller.signal.aborted) return;
          setSearchError(error instanceof Error ? error.message : "Search failed.");
          setBackendReady(false);
        })
        .finally(() => {
          if (!controller.signal.aborted) setSearching(false);
        });
    }, term ? 180 : 0);
    return () => {
      controller.abort();
      window.clearTimeout(timer);
    };
  }, [query, searchPage, searchRequestId]);

  useEffect(() => {
    if (!selectedArtist) return;
    if (!backendReady) {
      let active = true;
      queueMicrotask(() => {
        if (!active) return;
        setArtistLoading(false);
        setArtistError("The music service is unavailable. Try again when it is online.");
      });
      return () => { active = false; };
    }
    const controller = new AbortController();
    const params = new URLSearchParams(selectedArtistId
      ? { id: selectedArtistId }
      : { name: selectedArtist });
    queueMicrotask(() => {
      if (controller.signal.aborted) return;
      setArtistLoading(true);
      setArtistError(null);
    });
    void fetch(`${localAudioApi()}/artist?${params.toString()}`, { signal: controller.signal })
      .then(async (response) => {
        const payload = await response.json() as {
          artist?: { cover?: string };
          albums?: SearchEntity[];
          error?: string;
        };
        if (!response.ok) throw new Error(payload.error || "Artist discography unavailable.");
        setArtistCover(payload.artist?.cover || "");
        setArtistReleases(Array.isArray(payload.albums) ? payload.albums : []);
      })
      .catch((error: unknown) => {
        if (controller.signal.aborted) return;
        setArtistReleases([]);
        setArtistCover("");
        setArtistError(error instanceof Error ? error.message : "Artist discography unavailable.");
      })
      .finally(() => {
        if (!controller.signal.aborted) setArtistLoading(false);
      });
    return () => controller.abort();
  }, [artistReloadKey, backendReady, selectedArtist, selectedArtistId]);

  useEffect(() => {
    if (!profileReady) return;
    if (!backendReady || catalogSections.length) {
      let active = true;
      queueMicrotask(() => { if (active) setStartupResolved(true); });
      return () => { active = false; };
    }
    const controller = new AbortController();
    let active = true;
    queueMicrotask(() => {
      if (!active) return;
      setStartupStatus("Loading music catalog");
    });
    const timeout = window.setTimeout(() => {
      controller.abort();
      if (active) {
        setCatalogSections([]);
        setStartupResolved(true);
      }
    }, 3500);
    void fetch(`${localAudioApi()}/catalog`, { signal: controller.signal })
      .then(async (response) => {
        const payload = await response.json() as { sections?: Array<{ id: string; title: string; subtitle: string; tracks?: ApiTrack[] }> };
        if (!response.ok) throw new Error("Catalog unavailable");
        setCatalogSections((payload.sections || []).map((section) => ({
          id: section.id,
          title: section.title,
          subtitle: section.subtitle,
          tracks: mapApiTracks(section.tracks || []),
        })).filter((section) => section.tracks.length > 0));
      })
      .catch(() => {
        if (active) setCatalogSections([]);
      })
      .finally(() => {
        window.clearTimeout(timeout);
        if (active) {
          setStartupResolved(true);
        }
      });
    return () => {
      active = false;
      window.clearTimeout(timeout);
      controller.abort();
    };
  }, [backendReady, catalogSections.length, profileReady]);

  useEffect(() => {
    if (!profileReady) return;
    let active = true;
    queueMicrotask(() => { if (active) setLocalFilesLoading(true); });
    void readLocalAudioFiles()
      .then((records) => {
        if (!active) return;
        setLocalFiles(records.map((record, index) => {
          let localUrl = localAudioUrlsRef.current.get(record.id);
          if (!localUrl) {
            localUrl = URL.createObjectURL(record.blob);
            localAudioUrlsRef.current.set(record.id, localUrl);
          }
          return localRecordToTrack(record, localUrl, index);
        }));
      })
      .catch((error: unknown) => {
        if (active) setLocalFilesError(error instanceof Error ? error.message : "Could not read local audio files.");
      })
      .finally(() => { if (active) setLocalFilesLoading(false); });
    return () => { active = false; };
  }, [profileReady]);

  useEffect(() => () => {
    for (const localUrl of localAudioUrlsRef.current.values()) URL.revokeObjectURL(localUrl);
    localAudioUrlsRef.current.clear();
  }, []);

  useEffect(() => {
    if (!profileReady || !backendReady || moodCategories.length) return;
    const controller = new AbortController();
    let active = true;
    queueMicrotask(() => { if (active) setMoodCategoriesLoading(true); });
    void fetch(`${localAudioApi()}/moods`, { signal: controller.signal })
      .then(async (response) => {
        const payload = await response.json() as { categories?: MoodCategory[]; error?: string };
        if (!response.ok) throw new Error(payload.error || "Could not load moods and genres.");
        const categories = (payload.categories || []).filter((category) => category?.id && category?.title);
        if (!active) return;
        setMoodCategories(categories);
        const initialCategory = categories.find((category) => category.id === selectedMoodId) || categories[0];
        if (initialCategory) void loadMoodCategory(initialCategory);
        else setMoodError("No moods or genres are available right now.");
      })
      .catch((error: unknown) => {
        if (active && !controller.signal.aborted) setMoodError(error instanceof Error ? error.message : "Could not load moods and genres.");
      })
      .finally(() => { if (active) setMoodCategoriesLoading(false); });
    return () => { active = false; controller.abort(); };
  }, [backendReady, loadMoodCategory, moodCategories.length, profileReady, selectedMoodId]);

  useEffect(() => {
    if (!selectedAlbum?.id) return;
    const cachedRelease = albumCacheRef.current.get(selectedAlbum.id);
    if (cachedRelease) {
      setAlbumRelease(cachedRelease);
      setAlbumLoading(false);
      setAlbumError(null);
      return;
    }
    if (!backendReady) {
      let active = true;
      queueMicrotask(() => {
        if (!active) return;
        setAlbumLoading(false);
        setAlbumRelease(null);
        setAlbumError("Local audio service is unavailable. Start the backend and try again.");
      });
      return () => { active = false; };
    }
    const controller = new AbortController();
    queueMicrotask(() => {
      if (controller.signal.aborted) return;
      setAlbumLoading(true);
      setAlbumError(null);
    });
    void fetch(`${localAudioApi()}/album?id=${encodeURIComponent(selectedAlbum.id)}`, { signal: controller.signal })
      .then(async (response) => {
        const payload = await response.json() as Omit<AlbumRelease, "tracks"> & { tracks?: ApiTrack[] };
        if (!response.ok) throw new Error("Album unavailable");
        const release = { ...payload, type: "album" as const, tracks: mapApiTracks(payload.tracks || []) };
        albumCacheRef.current.set(selectedAlbum.id, release);
        setAlbumRelease(release);
      })
      .catch(() => {
        if (!controller.signal.aborted) {
          setAlbumRelease(null);
          setAlbumError("Couldn't load this album. Check the audio service and try again.");
        }
      })
      .finally(() => {
        if (!controller.signal.aborted) setAlbumLoading(false);
      });
    return () => controller.abort();
  }, [backendReady, selectedAlbum]);

  useEffect(() => {
    if (!detailOpen || !backendReady) return;
    const lyricsController = new AbortController();
    const suggestionsController = new AbortController();
    const cachedSuggestions = suggestionCacheRef.current.get(current.videoId) || [];
    const pendingRecommendations = [...recommendationRequestRef.current.entries()]
      .find(([key]) => key.startsWith(`${current.videoId}:`))?.[1];
    const suggestionsRequest = pendingRecommendations
      || (suggestionCacheRef.current.has(current.videoId)
        ? Promise.resolve(cachedSuggestions)
        : requestTrackRecommendations(current, [current.videoId]));
    queueMicrotask(() => {
      if (lyricsController.signal.aborted || suggestionsController.signal.aborted) return;
      setLyricsLoading(true);
      setSuggestionsLoading(true);
      setLyrics([]);
      setTrackSuggestions(cachedSuggestions);
    });

    const lyricParams = new URLSearchParams({ id: current.videoId, title: current.title, artist: current.artist, duration: String(Math.round(timelineDuration || 0)) });
    void fetch(`${localAudioApi()}/lyrics?${lyricParams.toString()}`, { signal: lyricsController.signal })
      .then(async (response) => {
        const payload = await response.json() as { lines?: LyricLine[]; language?: string; error?: string };
        if (!response.ok) throw new Error(payload.error || "Lyrics unavailable.");
        setLyrics(Array.isArray(payload.lines) ? payload.lines : []);
        setLyricsLanguage(payload.language || "");
      })
      .catch(() => {
        if (!lyricsController.signal.aborted) setLyrics([]);
      })
      .finally(() => {
        if (!lyricsController.signal.aborted) setLyricsLoading(false);
      });

    void suggestionsRequest
      .then((contextual) => {
        if (suggestionsController.signal.aborted) return;
        setTrackSuggestions(contextual);
        contextual.slice(0, 3).forEach(warmTrack);
      })
      .catch(() => undefined)
      .finally(() => {
        if (!suggestionsController.signal.aborted) setSuggestionsLoading(false);
      });

    return () => {
      lyricsController.abort();
      suggestionsController.abort();
    };
  }, [backendReady, current, detailOpen, requestTrackRecommendations, timelineDuration, warmTrack]);

  useEffect(() => {
    if (!profileReady || !startupResolved) return;
    if (!backendReady || query.trim()) {
      let active = true;
      queueMicrotask(() => { if (active) setRecommendationsLoading(false); });
      return () => { active = false; };
    }
    const controller = new AbortController();
    queueMicrotask(() => { if (!controller.signal.aborted) setRecommendationsLoading(true); });
    const storedSeeds = JSON.parse(tasteTrackKey) as Array<{ videoId: string; artist: string }>;
    const seedTracks = storedSeeds.length ? storedSeeds : [{ videoId: current.videoId, artist: current.artist }];
    const seed = seedTracks.map((track) => track.artist).join("|") || tasteSeedKey || current.artist;
    const seedIds = seedTracks.map((track) => track.videoId).join(",");
    const recentSessionIds = [...sessionPlayedRef.current].slice(-160).reverse();
    const excluded = [...new Set([
      current.videoId,
      ...recentSessionIds,
      ...playbackHistory.slice(-50).reverse().map((track) => track.videoId),
      ...listeningHistory.slice(0, 40).map((item) => item.track.videoId),
      ...tracks.map((track) => track.videoId),
    ])].slice(0, 180).join(",");
    void fetch(`${localAudioApi()}/recommend?seed=${encodeURIComponent(seed)}&seedId=${encodeURIComponent(seedIds)}&exclude=${encodeURIComponent(excluded)}&salt=${encodeURIComponent(discoverySalt)}`, { signal: controller.signal })
      .then(async (response) => {
        const payload = await response.json() as { tracks?: ApiTrack[]; error?: string };
        if (!response.ok) throw new Error(payload.error || "Recommendations failed.");
        const incoming = mapApiTracks(payload.tracks || []);
        setRecommendations(incoming
          .filter((track, index, items) => items.findIndex((item) => item.videoId === track.videoId) === index)
          .slice(0, 60));
        setBackendReady(true);
      })
      .catch(() => undefined)
      .finally(() => {
        if (!controller.signal.aborted) setRecommendationsLoading(false);
      });
    return () => controller.abort();
  }, [backendReady, current, discoverySalt, listeningHistory, playbackHistory, profileReady, query, startupResolved, tasteSeedKey, tasteTrackKey]);

  useEffect(() => {
    queueRef.current = results;
    availableTracksRef.current = catalog;
  }, [catalog, results]);

  useEffect(() => {
    if (!backendReady || !startupResolved) return;
    const queue = results.filter((track) => track.videoId !== current.videoId).slice(0, 3);
    queue.forEach(warmTrack);
  }, [backendReady, current.videoId, results, startupResolved, warmTrack]);

  useEffect(() => {
    if (!backendReady || !startupResolved) return;
    upNext.slice(0, 3).forEach(warmTrack);
  }, [backendReady, startupResolved, upNext, warmTrack]);

  useEffect(() => {
    if (!profileReady || !startupResolved) return;
    currentRef.current = current;
    const persistentCurrent = current.localUrl ? tracks[0] : current;
    const persistentHistory = listeningHistory.filter((item) => !item.track.localUrl);
    const payload: SavedProfile = {
      liked,
      likedTracks: likedTracks.filter((track) => !track.localUrl),
      current: persistentCurrent,
      volume,
      listeningHistory: persistentHistory,
      playbackHistory: playbackHistory.filter((track) => !track.localUrl),
      historyCursor,
      playlists: playlists.map((playlist) => ({ ...playlist, tracks: playlist.tracks.filter((track) => !track.localUrl) })),
      profileName,
      profileEmail,
      profileAvatar,
      googleEmail,
      googleName: googleEmail ? profileName.trim().slice(0, 60) : "",
      profileAccent,
      notificationsRead,
      darkMode,
      upNext: upNext.filter((track) => !track.localUrl),
    };
    const listenerId = getListenerProfileId();
    localStorage.setItem(`luma-profile:${listenerId}`, JSON.stringify(payload));
    writeListenerIdentity({
      name: profileName.trim().slice(0, 60),
      email: profileEmail.trim().slice(0, 120),
      avatarDataUrl: profileAvatar,
      googleEmail,
      googleName: googleEmail ? profileName.trim().slice(0, 60) : "",
      createdAt: readListenerIdentity().createdAt || Date.now(),
    }, listenerId);
    saveListenerProfile({ id: listenerId, name: profileName.trim().slice(0, 60) || "Listener", avatarDataUrl: profileAvatar, createdAt: readListenerIdentity(listenerId).createdAt || Date.now() });
    const saveTimer = window.setTimeout(() => {
      void fetch(`${localAudioApi()}/profile?profile=${encodeURIComponent(getListenerProfileId())}`, {
        method: "POST",
        headers: { "Content-Type": "application/json", "x-luma-device-id": getListenerDeviceId() },
        body: JSON.stringify(payload),
      }).catch(() => undefined);
    }, 250);
    return () => window.clearTimeout(saveTimer);
  }, [current, darkMode, googleEmail, historyCursor, liked, likedTracks, listeningHistory, notificationsRead, playbackHistory, playlists, profileAccent, profileAvatar, profileEmail, profileName, profileReady, startupResolved, upNext, volume]);

  useEffect(() => {
    document.documentElement.classList.toggle("dark-mode", darkMode);
    document.body.classList.toggle("dark-mode", darkMode);
  }, [darkMode]);

  useEffect(() => {
    if (!("mediaSession" in navigator)) return;
    navigator.mediaSession.metadata = new MediaMetadata({
      title: current.title,
      artist: current.artist,
      album: current.album,
      artwork: [{ src: artworkUrl(current.cover, 720), sizes: "512x512", type: "image/jpeg" }],
    });
    navigator.mediaSession.playbackState = playing ? "playing" : "paused";
    navigator.mediaSession.setActionHandler("play", () => void audioRef.current?.play());
    navigator.mediaSession.setActionHandler("pause", () => audioRef.current?.pause());
    navigator.mediaSession.setActionHandler("previoustrack", () => stepTrack(-1));
    navigator.mediaSession.setActionHandler("nexttrack", () => stepTrack(1));
    return () => {
      navigator.mediaSession.setActionHandler("play", null);
      navigator.mediaSession.setActionHandler("pause", null);
      navigator.mediaSession.setActionHandler("previoustrack", null);
      navigator.mediaSession.setActionHandler("nexttrack", null);
    };
  }, [current, playing, stepTrack]);

  useEffect(() => {
    const context = (document as Document & { modelContext?: ModelContext }).modelContext;
    if (!context?.registerTool) return;
    const lifecycle = new AbortController();
    const register = (tool: Parameters<ModelContext["registerTool"]>[0]) => Promise.resolve(context.registerTool(tool, { signal: lifecycle.signal })).catch(() => undefined);
    void register({ name: "search_music", title: "Search music", description: "Search the local music catalog by song or artist.", inputSchema: { type: "object", properties: { query: { type: "string" } }, required: ["query"], additionalProperties: false }, annotations: { readOnlyHint: true, untrustedContentHint: false }, execute: ({ query: value }) => { if (typeof value !== "string" || !value.trim()) throw new Error("A search query is required."); startSearchRef.current(value); return { query: value, status: "searching" }; } });
    void register({ name: "play_track", title: "Play track", description: "Start a visible search result by its exact title.", inputSchema: { type: "object", properties: { title: { type: "string" } }, required: ["title"], additionalProperties: false }, annotations: { readOnlyHint: false, untrustedContentHint: false }, execute: ({ title }) => { const match = availableTracksRef.current.find((track) => track.title.toLowerCase() === String(title).toLowerCase()); if (!match) throw new Error("Track not found."); selectTrackRef.current(match); return { title: match.title, artist: match.artist, status: "playing" }; } });
    void register({ name: "like_track", title: "Like track", description: "Add a visible track to liked songs.", inputSchema: { type: "object", properties: { title: { type: "string" } }, required: ["title"], additionalProperties: false }, annotations: { readOnlyHint: false, untrustedContentHint: false }, execute: ({ title }) => { const match = availableTracksRef.current.find((track) => track.title.toLowerCase() === String(title).toLowerCase()); if (!match) throw new Error("Track not found."); setLiked((items) => items.includes(match.id) ? items : [...items, match.id]); setSavedLikedTracks((items) => items.some((track) => track.id === match.id) ? items : [...items, match]); return { title: match.title, status: "liked" }; } });
    void register({ name: "queue_track", title: "Queue track", description: "Add a visible track to play next or to the end of the queue.", inputSchema: { type: "object", properties: { title: { type: "string" }, position: { type: "string", enum: ["next", "last"] } }, required: ["title", "position"], additionalProperties: false }, annotations: { readOnlyHint: false, untrustedContentHint: false }, execute: ({ title, position }) => { const match = availableTracksRef.current.find((track) => track.title.toLowerCase() === String(title).toLowerCase()); if (!match) throw new Error("Track not found."); if (position === "next") playNext(match); else addToQueue(match); return { title: match.title, position, status: "queued" }; } });
    return () => lifecycle.abort();
  }, [addToQueue, playNext]);

  const handleInstall = async () => {
    if (!installPrompt) {
      setInstallHint(true);
      window.setTimeout(() => setInstallHint(false), 3200);
      return;
    }
    await installPrompt.prompt();
    await installPrompt.userChoice;
    setInstallPrompt(null);
  };

  const saveListeningIdentity = async () => {
    const name = profileDraft.trim().slice(0, 60) || viewer?.displayName || "Listener";
    const identity = {
      name,
      email: profileEmail.trim().slice(0, 120),
      avatarDataUrl: profileAvatar,
      googleEmail,
      googleName: googleEmail ? name : "",
      createdAt: readListenerIdentity().createdAt || Date.now(),
    };
    setProfileName(name);
    setProfileDraft(name);
    setListenerProfiles(readListenerProfiles());
    writeListenerIdentity(identity);
    const profileId = getListenerProfileId();
    const persistentCurrent = current.localUrl ? tracks[0] : current;
    const libraryPayload: SavedProfile = {
      liked,
      likedTracks: likedTracks.filter((track) => !track.localUrl),
      current: persistentCurrent,
      volume,
      listeningHistory: listeningHistory.filter((item) => !item.track.localUrl),
      playbackHistory: playbackHistory.filter((track) => !track.localUrl),
      historyCursor,
      playlists: playlists.map((playlist) => ({ ...playlist, tracks: playlist.tracks.filter((track) => !track.localUrl) })),
      profileName: name,
      profileEmail: identity.email,
      profileAvatar: identity.avatarDataUrl,
      googleEmail,
      googleName: googleEmail ? name : "",
      profileAccent,
      notificationsRead,
      darkMode,
      upNext: upNext.filter((track) => !track.localUrl),
    };
    localStorage.setItem(`luma-profile:${profileId}`, JSON.stringify(libraryPayload));
    const currentProfile = readListenerProfiles().find((profile) => profile.id === profileId);
    if (!currentProfile || !backendReady) {
      setIdentityNotice("Your listening identity is saved on this device.");
      return;
    }
    const updatedProfile = { ...currentProfile, name, avatarDataUrl: profileAvatar, syncPending: true };
    const googleFamilyConnected = Boolean(googleEmail || googleAccessTokenRef.current);
    saveListenerProfile(updatedProfile);
    try {
      await saveListenerProfileRemote(updatedProfile, googleAccessTokenRef.current || undefined);
      const libraryResponse = await fetch(`${localAudioApi()}/profile?profile=${encodeURIComponent(profileId)}`, {
        method: "POST",
        headers: { "Content-Type": "application/json", "x-luma-device-id": getListenerDeviceId() },
        body: JSON.stringify(libraryPayload),
      });
      if (!libraryResponse.ok) {
        const payload = await libraryResponse.json().catch(() => null) as { error?: string } | null;
        throw new Error(payload?.error || "Your profile details saved, but the listening library could not sync yet.");
      }
      markListenerProfileSynced(profileId);
      if (googleFamilyConnected) {
        const remoteProfiles = await fetchListenerProfiles();
        replaceListenerProfiles([...readListenerProfiles(), ...remoteProfiles]);
      }
      googleAccessTokenRef.current = "";
      setListenerProfiles(readListenerProfiles());
      setIdentityNotice("Your listening identity is saved.");
    } catch (error) {
      setIdentityNotice(error instanceof Error ? error.message : "Your identity is saved here. It will sync when the server is available.");
    }
  };

  const chooseProfileAvatar = async (event: React.ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    event.target.value = "";
    if (!file) return;
    try {
      setProfileAvatar(await compressAvatarFile(file));
      setIdentityNotice("Photo compressed on this device. Save changes to sync it to your profile.");
    } catch (error) {
      setIdentityNotice(error instanceof Error ? error.message : "Could not read that photo.");
    }
  };

  const connectGoogleProfile = async () => {
    if (!googleConfigured) {
      setIdentityNotice("Google needs a web Client ID before it can connect. Add NEXT_PUBLIC_GOOGLE_CLIENT_ID to .env, then rebuild the app.");
      return;
    }
    setIdentityNotice("Opening Google…");
    try {
      const googleProfile = await signInWithGoogle();
      const activeProfileId = getListenerProfileId();
      if (googleProfile.profileId && googleProfile.profileId !== activeProfileId) {
        const remoteProfiles = await fetchListenerProfiles();
        const linkedProfile = remoteProfiles.find((profile) => profile.id === googleProfile.profileId);
        if (!linkedProfile) throw new Error("This Google account already has a library, but Luma could not load it. Check the connection and try again.");
        replaceListenerProfiles([...readListenerProfiles(), ...remoteProfiles]);
        const linkedIdentity = readListenerIdentity(linkedProfile.id);
        writeListenerIdentity({
          ...linkedIdentity,
          name: linkedProfile.name,
          email: googleProfile.email,
          avatarDataUrl: linkedProfile.avatarDataUrl || googleProfile.picture,
          googleEmail: googleProfile.email,
          googleName: googleProfile.name,
          createdAt: linkedIdentity.createdAt || linkedProfile.createdAt,
        }, linkedProfile.id);
        saveListenerProfile({ ...linkedProfile, avatarDataUrl: linkedProfile.avatarDataUrl || googleProfile.picture, syncPending: false });
        setListenerProfiles(readListenerProfiles());
        setIdentityNotice("That Google account already has a separate library. Opening it now; this listener stays saved on this device.");
        activateListenerProfile(linkedProfile.id);
        return;
      }
      googleAccessTokenRef.current = googleProfile.accessToken;
      if (!profileDraft.trim()) setProfileDraft(googleProfile.name);
      setProfileEmail(googleProfile.email);
      setGoogleEmail(googleProfile.email);
      if (googleProfile.picture) setProfileAvatar(googleProfile.picture);
      setIdentityNotice("Google is linked. Save changes to sync this listener and its existing library across devices.");
    } catch (error) {
      setIdentityNotice(googleSignInErrorMessage(error));
    }
  };

  const listenerProfileLimitReached = listenerProfiles.length >= 7 && !googleEmail;

  const continueWithGoogle = async () => {
    if (!googleConfigured) throw new Error("Google sign-in needs a Web Client ID before a listener can continue.");
    const googleProfile = await signInWithGoogle();
    if (googleProfile.profileId) {
      const remoteProfiles = await fetchListenerProfiles();
      const linkedProfile = remoteProfiles.find((profile) => profile.id === googleProfile.profileId);
      if (!linkedProfile) throw new Error("Luma verified this Google account but could not load its saved library. Check the connection and try again.");
      replaceListenerProfiles([...readListenerProfiles(), ...remoteProfiles]);
      const previousIdentity = readListenerIdentity(linkedProfile.id);
      writeListenerIdentity({
        ...previousIdentity,
        name: linkedProfile.name || googleProfile.name,
        email: googleProfile.email,
        avatarDataUrl: linkedProfile.avatarDataUrl || googleProfile.picture,
        googleEmail: googleProfile.email,
        googleName: googleProfile.name,
        createdAt: previousIdentity.createdAt || linkedProfile.createdAt,
      }, linkedProfile.id);
      saveListenerProfile({ ...linkedProfile, avatarDataUrl: linkedProfile.avatarDataUrl || googleProfile.picture, syncPending: false });
      setListenerProfiles(readListenerProfiles());
      activateListenerProfile(linkedProfile.id);
      return;
    }

    const profile = createListenerProfile(googleProfile.name || googleProfile.email.split("@")[0], false);
    const linkedProfile = { ...profile, avatarDataUrl: googleProfile.picture, syncPending: true };
    saveListenerProfile(linkedProfile);
    writeListenerIdentity({
      name: linkedProfile.name,
      email: googleProfile.email,
      avatarDataUrl: googleProfile.picture,
      googleEmail: googleProfile.email,
      googleName: googleProfile.name,
      createdAt: linkedProfile.createdAt,
    }, linkedProfile.id);
    localStorage.setItem(`luma-profile:${linkedProfile.id}`, JSON.stringify({
      profileName: linkedProfile.name,
      profileEmail: googleProfile.email,
      profileAvatar: googleProfile.picture,
      googleEmail: googleProfile.email,
      googleName: googleProfile.name,
      profileAccent: profileColors[0],
      darkMode,
    }));
    try {
      await saveListenerProfileRemote(linkedProfile, googleProfile.accessToken);
      markListenerProfileSynced(linkedProfile.id);
    } catch (error) {
      setProfileSelectionNotice(error instanceof Error ? `${error.message} This profile remains saved in this browser.` : "This profile remains saved in this browser and will sync when the server is available.");
    }
    setListenerProfiles(readListenerProfiles());
    activateListenerProfile(linkedProfile.id);
  };

  const deleteProfile = async (profileId: string) => {
    const profile = listenerProfiles.find((item) => item.id === profileId) || readListenerProfiles().find((item) => item.id === profileId);
    if (!profile) throw new Error("This listener profile is no longer available.");
    if (!backendReady) throw new Error("Reconnect to the server to delete a shared profile.");
    setProfileDeleteBusy(true);
    try {
      try {
        await deleteListenerProfileRemote(profileId);
      } catch (error) {
        // A profile saved only in this browser may not have reached the server yet.
        if (!(profile.syncPending && error instanceof Error && error.message === "Listener profile not found.")) throw error;
      }
      const wasActive = readSelectedListenerProfileId() === profileId && hasActiveListenerSession(profileId);
      removeListenerProfileLocal(profileId);
      setListenerProfiles(readListenerProfiles());
      setProfileSelectionNotice(`${profile.name} was deleted.`);
      setIdentityNotice(`${profile.name} was deleted.`);
      setProfileDeleteCandidate(null);
      if (wasActive) {
        setProfileOpen(false);
        window.location.assign(window.location.pathname);
      }
    } finally {
      setProfileDeleteBusy(false);
    }
  };

  const syncProfileWithGoogleFamily = async (profile: (typeof listenerProfiles)[number]) => {
    if (!googleEmail) {
      setIdentityNotice("Connect Google first, then add this listener to the family.");
      return;
    }
    if (!backendReady) {
      setIdentityNotice("Reconnect to Luma before syncing a family profile.");
      return;
    }
    setFamilySyncBusyId(profile.id);
    setIdentityNotice("");
    try {
      await saveListenerProfileRemote(profile, undefined, true);
      const savedLibrary = localStorage.getItem("luma-profile:" + profile.id);
      if (savedLibrary) {
        let payload: unknown = null;
        try { payload = JSON.parse(savedLibrary); } catch { payload = null; }
        if (payload && typeof payload === "object" && !Array.isArray(payload) && Object.keys(payload).length) {
          const response = await fetch(localAudioApi() + "/profile?profile=" + encodeURIComponent(profile.id), {
            method: "POST",
            headers: { "Content-Type": "application/json", "x-luma-device-id": getListenerDeviceId() },
            body: JSON.stringify(payload),
          });
          const result = await response.json().catch(() => null) as { error?: string } | null;
          if (!response.ok) throw new Error(result?.error || "The listener was added, but its library could not sync yet.");
        }
      }
      const remoteProfiles = await fetchListenerProfiles();
      replaceListenerProfiles([...readListenerProfiles(), ...remoteProfiles]);
      setListenerProfiles(readListenerProfiles());
      setIdentityNotice(profile.name + " now syncs through your Google family. Their library stays separate.");
    } catch (error) {
      setIdentityNotice(error instanceof Error ? error.message : "This listener could not join the Google family.");
    } finally {
      setFamilySyncBusyId(null);
    }
  };

  return (
    <>
    {profileSelectionRequired ? (
      <ProfileSelectionScreen
        profiles={listenerProfiles}
        googleAvailable={googleConfigured}
        onGoogleContinue={continueWithGoogle}
        notice={profileSelectionNotice || (backendReady ? "Device profiles stay on this device. Google profiles can restore their library on another device." : "The audio service is offline. New profiles stay on this device until it reconnects.")}
        onSelect={activateListenerProfile}
        onDelete={deleteProfile}
        onCreate={async (name) => {
          const profile = createListenerProfile(name, false);
          localStorage.setItem(`luma-profile:${profile.id}`, JSON.stringify({ profileName: profile.name, profileAccent: profileColors[0], darkMode }));
          setListenerProfiles(readListenerProfiles());
          setProfileSelectionNotice(backendReady ? "Saving profile…" : "Profile saved on this device. It will sync when the server is available.");
          if (backendReady) {
            try {
              await saveListenerProfileRemote(profile);
              markListenerProfileSynced(profile.id);
              setListenerProfiles(readListenerProfiles());
              setProfileSelectionNotice("Profile added. Choose it to open its library.");
            } catch (error) {
              if (error instanceof ListenerProfileRequestError && (error.status === 401 || error.status === 409)) {
                removeListenerProfileLocal(profile.id);
                setListenerProfiles(readListenerProfiles());
                setProfileSelectionNotice(error.message);
                throw error;
              }
              setProfileSelectionNotice("Profile saved on this device. It will sync when the server is available.");
            }
          }
        }}
        onRename={async (profileId, name) => {
          const profile = readListenerProfiles().find((item) => item.id === profileId);
          if (!profile) return;
          const updated = { ...profile, name: name.trim().slice(0, 60), syncPending: true };
          saveListenerProfile(updated);
          const identity = readListenerIdentity(profileId);
          if (identity.name) writeListenerIdentity({ ...identity, name: updated.name }, profileId);
          try {
            const storedProfile = JSON.parse(localStorage.getItem(`luma-profile:${profileId}`) || "null") as SavedProfile | null;
            if (storedProfile) localStorage.setItem(`luma-profile:${profileId}`, JSON.stringify({ ...storedProfile, profileName: updated.name }));
          } catch { /* The metadata name remains available even if an old profile document is malformed. */ }
          setListenerProfiles(readListenerProfiles());
          if (backendReady) {
            try {
              await saveListenerProfileRemote(updated);
              markListenerProfileSynced(profileId);
              setProfileSelectionNotice("Profile name updated.");
            } catch {
              setProfileSelectionNotice("Name updated here. It will sync when the server is available.");
            }
          } else {
            setProfileSelectionNotice("Name updated on this device. It will sync when the server is available.");
          }
          setListenerProfiles(readListenerProfiles());
        }}
      />
    ) : <TooltipProvider>
      <div className={`app-shell h-screen w-screen overflow-hidden flex flex-col${darkMode ? " dark-mode" : ""}`} style={{ "--track-accent": "#d7ff3f" } as React.CSSProperties}>
        <div className="app-workspace">
          <aside className="sidebar">
          <div className="brand" aria-label="Luma home">
            <span className="brand-mark"><i /><i /><i /></span>
            <span className="brand-copy"><strong>LUMA</strong><small>Your frequency</small></span>
          </div>

          <p className="sidebar-group-label">Discover</p>
          <nav className="primary-nav" aria-label="Main navigation">
            {navItems.map(({ label, icon: Icon }) => (
              <button key={label} className={activeNav === label ? "nav-item active" : "nav-item"} onClick={() => navigate(label)}>
                <Icon size={19} strokeWidth={activeNav === label ? 2.4 : 1.8} />
                <span>{label}</span>
              </button>
            ))}
          </nav>

          <div className="library-block">
            <div className="side-label"><span>Your music</span></div>
            <nav className="secondary-nav" aria-label="My music">
              {myMusicItems.map(({ label, icon: Icon }) => <button key={label} className={activeNav === label ? "side-link active" : "side-link"} onClick={() => navigate(label)}>
                <span className="side-link-label"><Icon size={17} /><span>{label}</span></span>
                {label === "Favorite Songs" && <small className="favorite-count" aria-label={`${likedTracks.length} liked songs`}>{likedTracks.length}</small>}
              </button>)}
            </nav>
            <button className="sidebar-create-playlist" onClick={() => openPlaylistEditor()}><Plus size={16} /><span>New playlist</span></button>
            <button type="button" className={`side-label playlist-label playlist-nav-trigger${activeNav === "Playlists" ? " active" : ""}`} onClick={() => navigate("Playlists")} aria-label={`View all ${playlists.length} playlists`} aria-current={activeNav === "Playlists" ? "page" : undefined}>
              <span className="playlist-nav-title"><span>Your playlists</span><small>{playlists.length}</small></span>
              <span className="playlist-nav-action"><span>View all</span><ChevronRight size={13} /></span>
            </button>
            <div className="playlist-shortcuts">
              {playlists.slice(0, 4).map((playlist) => <button className="collection-item" key={playlist.id} onClick={() => openPlaylist(playlist.id)}><span className="playlist-tile playlist-cover-tile">{playlist.coverUrl || playlist.tracks[0]?.cover ? <Image src={artworkUrl(playlist.coverUrl || playlist.tracks[0]!.cover)} alt="" width={36} height={36} unoptimized /> : <ListMusic size={15} />}</span><span>{playlist.name}<small>{playlist.tracks.length} tracks</small></span></button>)}
            </div>
          </div>

          <button className="sidebar-footer" style={{ "--profile-accent": profileAccent } as React.CSSProperties} onClick={() => { setProfileDraft(viewerName); setProfileOpen(true); }} aria-label="Open profile">
            <span className="sidebar-profile-art"><Image src={viewerAvatar || artworkUrl(current.cover)} alt="" width={48} height={48} unoptimized /><i>{viewerInitials}</i></span>
            <span className="sidebar-profile-copy"><small>Listening profile</small><strong>{viewerName}</strong><em>{topArtist} leads your sound</em></span>
            <ChevronRight size={16} />
          </button>
          </aside>

          <main className="content">
          <header className="topbar">
            <div ref={searchShellRef} className="search-shell" onBlurCapture={(event) => { if (!event.currentTarget.contains(event.relatedTarget as Node | null)) { setSearchFocused(false); setSearchActiveIndex(-1); } }}>
              <div className={query ? "search-box has-query" : "search-box"}>
                <Search size={16} className={query ? "search-icon is-active" : "search-icon"} aria-hidden="true" />
                <input value={query} onFocus={() => setSearchFocused(true)} onKeyDown={handleSearchKeyDown} onChange={(event) => { setSelectedArtist(null); setSelectedArtistId(null); setSelectedAlbum(null); setAlbumRelease(null); setSearchFocused(true); setSearchActiveIndex(-1); startSearch(event.target.value); }} placeholder="Search songs, albums, artists…" aria-label="Search music" role="combobox" aria-expanded={searchFocused} aria-controls="search-suggestions-list" aria-activedescendant={searchActiveIndex >= 0 ? `search-suggestion-${searchActiveIndex}` : undefined} />
                {query ? <button className="search-clear" onClick={() => { startSearch(""); setSearchActiveIndex(-1); }} aria-label="Clear search"><X size={15} /></button> : <kbd title="Focus search with Ctrl+K">Ctrl K</kbd>}
              </div>
              {searchFocused && (
                <div id="search-suggestions" className="search-suggestions" aria-label="Search suggestions">
                  <div className="search-suggestions-heading"><strong>{query ? "Top matches" : "Listen again"}</strong><span>{searching ? <span className="search-suggestion-searching"><span className="luma-search-equalizer" aria-hidden="true"><i /><i /><i /></span>Searching</span> : query ? `${searchSuggestions.length} suggestions` : "From your history"}</span></div>
                  <div id="search-suggestions-list" role="listbox" aria-label="Matching songs, artists and albums">
                    {searchSuggestions.map((suggestion, index) => (
                      <button id={`search-suggestion-${index}`} role="option" aria-selected={searchActiveIndex === index} className={searchActiveIndex === index ? "search-suggestion active" : "search-suggestion"} key={`${suggestion.kind}-${suggestion.label}-${index}`} onMouseDown={(event) => event.preventDefault()} onMouseEnter={() => setSearchActiveIndex(index)} onClick={() => chooseSearchSuggestion(suggestion)}>
                        <Image src={artworkUrl(suggestion.cover)} alt="" width={44} height={44} unoptimized />
                        <span><strong>{suggestion.label}</strong><small>{suggestion.description}</small></span>
                        <span className="search-kind">{suggestion.kind}</span>
                      </button>
                    ))}
                    {searching && query && searchSuggestions.length === 0 && <div className="search-suggestion-loading" role="status" aria-label={`Searching for ${query}`}>
                      {Array.from({ length: 3 }, (_, index) => <span key={index}><i /><b><i /><i /></b></span>)}
                    </div>}
                    {!searching && query && searchSuggestions.length === 0 && <div className="search-suggestion-empty"><Search size={18} /><span>No exact suggestion yet. Press Enter to see all results.</span></div>}
                  </div>
                  {query && <button type="button" className="search-suggestions-all" onMouseDown={(event) => event.preventDefault()} onClick={() => { setSearchCategory("all"); setSearchFocused(false); setSearchActiveIndex(-1); }}>View all search results<ChevronRight size={15} /></button>}
                </div>
              )}
            </div>
            <div className="top-actions flex items-center gap-4">
              {activeNav !== "Browse" && detailOpen && <button className={playing ? "resume-playing is-playing" : "resume-playing"} onClick={openNowPlaying}><span aria-hidden="true"><i /><i /><i /></span><span>Now playing</span></button>}
              <Button className="upgrade-button" onClick={handleInstall}><Download /> Install app</Button>
              <Popover>
                <PopoverTrigger asChild><button className="notification-button relative grid size-8 place-items-center border-0 bg-transparent p-0 text-zinc-400 transition-colors hover:text-white" aria-label={`Notifications: ${notificationsRead ? 0 : 2} unread`}><Bell size={18} />{!notificationsRead && <span className="notification-count absolute -right-1 -top-1 flex size-4 items-center justify-center rounded-full bg-red-500 font-mono text-[9px] font-bold text-white" aria-hidden="true">2</span>}</button></PopoverTrigger>
                <PopoverContent align="end" className={`notification-panel w-80 rounded-md border p-4 shadow-xl ${darkMode ? "is-dark border-zinc-800 bg-zinc-950 text-zinc-200" : "is-light border-zinc-300 bg-white text-zinc-900"}`}>
                  <div className="notification-heading"><strong>Notifications</strong><button className="notification-mark-read font-mono text-[10px] uppercase" onClick={() => setNotificationsRead(true)}>Mark as read</button></div>
                  {!notificationsRead ? <>
                    <button className="notification-item group" onClick={() => { setNotificationsRead(true); refreshFeed(); }}><span className="notification-icon text-zinc-400"><ListMusic size={16} /></span><span><strong>Your mix is ready</strong><p>{recommendations.length} songs based on your recent listening.</p><small className="notification-link text-xs text-zinc-200 group-hover:text-white hover:underline">Open your new feed</small></span><ChevronRight size={16} /></button>
                    <button className="notification-item group" onClick={() => { setNotificationsRead(true); navigate("Favorite Songs"); }}><span className="notification-icon text-zinc-400"><Heart size={16} /></span><span><strong>Library updated</strong><p>{likedTracks.length} liked {likedTracks.length === 1 ? "song" : "songs"} · {playlists.length} {playlists.length === 1 ? "playlist" : "playlists"}.</p><small className="notification-link text-xs text-zinc-200 group-hover:text-white hover:underline">View your library</small></span><ChevronRight size={16} /></button>
                  </> : <p className="notifications-empty">You&apos;re all caught up.</p>}
                </PopoverContent>
              </Popover>
              <DropdownMenu>
                <DropdownMenuTrigger asChild>
                  <button className={viewerAvatar ? "mini-avatar has-photo" : "mini-avatar"} aria-label="Open profile menu" aria-haspopup="menu">
                    {viewerAvatar ? <Image src={viewerAvatar} alt="" width={32} height={32} unoptimized /> : viewerInitials || "?"}
                  </button>
                </DropdownMenuTrigger>
                <DropdownMenuContent align="end" sideOffset={8} className={`profile-menu-content w-56 rounded-[6px] border p-1 shadow-none ${darkMode ? "is-dark border-zinc-800 bg-zinc-950 text-zinc-200" : "is-light border-zinc-300 bg-white text-zinc-800"}`}>
                  <DropdownMenuLabel className="profile-menu-label px-3 py-2 text-xs font-medium text-zinc-400">{viewerName || "Listener"}</DropdownMenuLabel>
                  <DropdownMenuSeparator className="profile-menu-separator my-1 h-px bg-zinc-900" />
                  <DropdownMenuItem className="profile-menu-item rounded-[4px] px-3 py-2 text-xs font-medium text-zinc-400 transition-colors duration-150 focus:bg-zinc-900 focus:text-white data-[highlighted]:bg-zinc-900 data-[highlighted]:text-white" onSelect={() => { setProfileDraft(viewerName); setIdentityNotice(""); setProfileOpen(true); }}>View profile</DropdownMenuItem>
                  <DropdownMenuItem className="profile-menu-item rounded-[4px] px-3 py-2 text-xs font-medium text-zinc-400 transition-colors duration-150 focus:bg-zinc-900 focus:text-white data-[highlighted]:bg-zinc-900 data-[highlighted]:text-white" onSelect={() => setSettingsOpen(true)}>Settings</DropdownMenuItem>
                  <DropdownMenuSeparator className="profile-menu-separator my-1 h-px bg-zinc-900" />
                  {viewer ? (
                    <DropdownMenuItem asChild className="profile-menu-item rounded-[4px] px-3 py-2 text-xs font-medium text-zinc-400 transition-colors duration-150 focus:bg-zinc-900 focus:text-white data-[highlighted]:bg-zinc-900 data-[highlighted]:text-white">
                      <a href="/signout-with-chatgpt?return_to=/" target="_top">Sign out</a>
                    </DropdownMenuItem>
                  ) : (
                    <DropdownMenuItem className="profile-menu-item rounded-[4px] px-3 py-2 text-xs font-medium text-zinc-400 transition-colors duration-150 focus:bg-zinc-900 focus:text-white data-[highlighted]:bg-zinc-900 data-[highlighted]:text-white" onSelect={() => setProfileSelectionRequired(true)}>Switch listener</DropdownMenuItem>
                  )}
                </DropdownMenuContent>
              </DropdownMenu>
            </div>
          </header>

          <div ref={scrollAreaRef} className="scroll-area flex-1 min-h-0 overflow-y-auto bg-zinc-900/10 p-10">
            <div className={`view-stage${!query && activeNav === "Browse" && !detailOpen ? " browse-view" : ""}`}>
            {(!detailOpen || activeNav !== "Browse" || query) && <section className={`intro-row${viewingSelectedPlaylist ? " playlist-selection-intro" : ""}`}>
              <div>
                {!query && activeNav === "Library" && selectedPlaylist && <button type="button" className="library-back-button" onClick={openLikedSongs}><ChevronLeft size={15} /> Back to playlists</button>}
                {!query && activeNav === "Downloads" && <button type="button" className="library-back-button" onClick={openLikedSongs}><ChevronLeft size={15} /> Back to library</button>}
                {!viewingSelectedPlaylist && <h1 className={!query && activeNav === "Browse" && !detailOpen ? "browse-view-title" : undefined}>{selectedAlbum ? selectedAlbum.title : selectedArtist || (query ? "Search results" : activeNav === "Library" || activeNav === "Favorite Songs" ? selectedPlaylist?.name || "Favorite songs" : activeNav === "Browse" && detailOpen ? current.title : activeNav)}</h1>}
              </div>
              {(selectedAlbum || selectedArtist || query || activeNav === "Local Files") && <p>{selectedAlbum ? albumLoading ? "Loading album tracks…" : albumError || `${albumRelease?.tracks.length || 0} songs` : selectedArtist ? artistLoading ? "Loading the full discography…" : artistError || `${artistReleases.length} albums` : query ? searching ? "Searching songs, artists and albums…" : `${results.length} results` : "Tracks stored on this device only."}</p>}
            </section>}

            {viewingLikedSongs && <div className="favorites-collection-toolbar">
              <span>{likedTracks.length} {likedTracks.length === 1 ? "song" : "songs"} saved</span>
              <div className="library-heading-actions"><button className="save-library-offline" aria-label="Download liked songs offline" onClick={() => void saveLibraryOffline()} disabled={!networkOnline || offlineCollectionBusy || likedTracks.length === 0}><Download size={16} /><span>{offlineCollectionBusy ? "Saving…" : "Download liked songs"}</span></button></div>
            </div>}

            {offlineTransfer && <div className={`offline-transfer-panel${offlineProgress ? " is-active" : ""}`} role="status" aria-live="polite" aria-busy={Boolean(offlineProgress)}>
              {offlineProgress && <span className="offline-transfer-spinner" aria-hidden="true" />}
              <span className="offline-transfer-message">{offlineTransfer}</span>
              {offlineProgress && <span className={`offline-transfer-meter${offlineProgress.bytesTotal <= 0 ? " is-indeterminate" : ""}`} role="progressbar" aria-label={`Saving ${offlineProgress.trackTitle}`} aria-valuemin={0} aria-valuemax={offlineProgress.total} aria-valuenow={Math.min(offlineProgress.completed + (offlineProgress.bytesTotal > 0 ? offlineProgress.bytesLoaded / offlineProgress.bytesTotal : 0), offlineProgress.total)}><i style={offlineProgress.bytesTotal > 0 ? { transform: `scaleX(${Math.min(offlineProgress.completed + offlineProgress.bytesLoaded / offlineProgress.bytesTotal, offlineProgress.total) / offlineProgress.total})` } : undefined} /></span>}
            </div>}

            {!query && recommendationsLoading && !detailOpen && ["Browse", "Songs", "Albums", "Artists"].includes(activeNav) && <div className="recommendation-loading-status" role="status"><span aria-hidden="true" />Updating recommendations from your listening</div>}

            {query && !selectedArtist && !selectedAlbum && (
              <nav className="search-filter-bar" aria-label="Filter search results" aria-busy={searching}>
                {([
                  ["all", "All", searchResultsCurrent ? remoteResults.length + searchArtists.length + searchAlbums.length : 0],
                  ["songs", "Songs", searchResultsCurrent ? remoteResults.length : 0],
                  ["artists", "Artists", searchResultsCurrent ? searchArtists.length : 0],
                  ["albums", "Albums", searchResultsCurrent ? searchAlbums.length : 0],
                ] as const).map(([category, label, count]) => (
                  <button type="button" key={category} className={searchCategory === category ? "active" : ""} aria-pressed={searchCategory === category} onClick={() => setSearchCategory(category)}>
                    {label}<span>{searching && !searchResultsCurrent ? "…" : `${count}${searchResultsCurrent && ((category === "songs" && searchHasMore.tracks) || (category === "artists" && searchHasMore.artists) || (category === "albums" && searchHasMore.albums)) ? "+" : ""}`}</span>
                  </button>
                ))}
              </nav>
            )}

            {query && searching && searchResultsCurrent && !selectedArtist && !selectedAlbum && <div className="search-loading-status" role="status" aria-live="polite" aria-label={`Searching ${searchCategory}`}>
              <span className="media-loading-mark" aria-hidden="true"><i /><i /><i /></span>
              <span className="search-loading-copy"><strong>Checking more matches</strong><small>Your current results stay here while we search {searchCategory === "all" ? "songs, artists and albums" : searchCategory}.</small></span>
              <span className="media-loading-rail" aria-hidden="true"><i /></span>
            </div>}

            {query && !selectedArtist && !selectedAlbum && searching && !searchResultsCurrent && <MediaLoadingSkeleton layout={searchCategory === "songs" ? "rows" : "grid"} count={searchCategory === "songs" ? 5 : 6} label={`Searching ${searchCategory === "all" ? "music" : searchCategory}`} />}

            {query && searchResultsCurrent && !selectedArtist && !selectedAlbum && searchCategory !== "songs" && (searchCategory !== "all" || searchArtists.length > 0 || searchAlbums.length > 0) && (
              <section className="search-entities" aria-label={searchCategory === "all" ? "Artists and albums" : searchCategory}>
                {searchCategory !== "albums" && (searchCategory !== "all" || searchArtists.length > 0) && (
                  <div className="search-entity-group">
                    <div className="search-group-heading"><div><p className="eyebrow">Artists</p><h2>{searchCategory === "all" ? "Artists" : "Artists matching your search"}</h2></div>{searchCategory === "all" && searchArtists.length > 3 && <button type="button" onClick={() => setSearchCategory("artists")}>View all {searchArtists.length}<ChevronRight size={15} /></button>}</div>
                    {searchArtists.length > 0 ? <div className="entity-grid">
                      {searchArtists.slice(0, searchCategory === "all" ? 3 : searchArtists.length).map((entity) => <button className="entity-card artist-entity" key={`artist-${entity.id}`} onClick={() => openArtist(entity.title, entity.id)}><Image src={artworkUrl(entity.cover)} alt="" width={72} height={72} unoptimized onError={(event) => { event.currentTarget.onerror = null; event.currentTarget.src = "/icon-192.png"; }} /><span><small><UserRound size={13} /> Artist</small><strong>{entity.title}</strong><em>Explore songs</em></span><ChevronRight /></button>)}
                    </div> : !searching && searchCategory === "artists" && <p className="search-type-empty">No artists found. Try another spelling or search term.</p>}
                    {searchCategory === "artists" && searchHasMore.artists && searchPage < 3 && <button className="collection-load-more" disabled={searching} onClick={loadMoreSearchResults}>{searching ? "Finding more artists…" : "Load more artists"}<ChevronRight size={16} /></button>}
                  </div>
                )}
                {searchCategory !== "artists" && (searchCategory !== "all" || searchAlbums.length > 0) && (
                  <div className="search-entity-group">
                    <div className="search-group-heading"><div><p className="eyebrow">Albums</p><h2>{searchCategory === "all" ? "Albums" : "Albums matching your search"}</h2></div>{searchCategory === "all" && searchAlbums.length > 4 && <button type="button" onClick={() => setSearchCategory("albums")}>View all {searchAlbums.length}<ChevronRight size={15} /></button>}</div>
                    {searchAlbums.length > 0 ? <div className="entity-grid">
                      {searchAlbums.slice(0, searchCategory === "all" ? 4 : searchAlbums.length).map((entity) => <button className="entity-card" key={`album-${entity.id}`} onClick={() => openAlbum(entity)}><Image src={artworkUrl(entity.cover)} alt="" width={72} height={72} unoptimized onError={(event) => { event.currentTarget.onerror = null; event.currentTarget.src = "/icon-192.png"; }} /><span><small><Disc3 size={13} /> Album</small><strong>{entity.title}</strong><em>{entity.artist || "YouTube Music"}</em></span><ChevronRight /></button>)}
                    </div> : !searching && searchCategory === "albums" && <p className="search-type-empty">No albums found. Try another spelling or search term.</p>}
                    {searchCategory === "albums" && searchHasMore.albums && searchPage < 3 && <button className="collection-load-more" disabled={searching} onClick={loadMoreSearchResults}>{searching ? "Finding more albums…" : "Load more albums"}<ChevronRight size={16} /></button>}
                  </div>
                )}
                {searchCategory === "all" && (searchHasMore.artists || searchHasMore.albums) && searchPage < 3 && <button className="collection-load-more" disabled={searching} onClick={loadMoreSearchResults}>{searching ? "Searching the catalog…" : "Load more artists and albums"}<ChevronRight size={16} /></button>}
              </section>
            )}

            {!query && activeNav === "Browse" && !detailOpen && (
              <section className="browse-command-strip" aria-label="Discover music">
                <button onClick={() => navigate("Albums")}><span className="command-icon"><Disc3 /></span><span><strong>New releases</strong><small>Albums by artists you play</small></span><ChevronRight /></button>
                <button onClick={refreshFeed}><span className="command-icon"><ListMusic /></span><span><strong>Refresh your mix</strong><small>More from your recent plays</small></span><ChevronRight /></button>
                <button onClick={playShuffle}><span className="command-icon"><Shuffle /></span><span><strong>Shuffle play</strong><small>Play your library at random</small></span><Play fill="currentColor" /></button>
              </section>
            )}

            {!query && activeNav === "Browse" && !detailOpen && (
              <section className={playing ? "home-focus is-playing" : "home-focus"} aria-label="Continue listening">
                <div className="hero-art-stage">
                  <Image key={current.videoId} className="track-art-motion" src={artworkUrl(current.cover, 720)} alt={`${current.title} cover`} width={280} height={280} priority unoptimized />
                  <span className="playback-wave" aria-hidden="true"><i /><i /><i /><i /><i /></span>
                </div>
                <div className="home-focus-copy">
                  <span className="feature-label">Continue listening</span>
                  <h2>{current.title}</h2>
                  <button className="hero-artist" onClick={() => openArtist(current.artist)}>{current.artist}</button>
                  <div className="hero-actions">
                    <Button className="hero-play" onClick={togglePlayback}><span className="transport-icon" key={playing ? "pause" : "play"}>{playing ? <Pause fill="currentColor" /> : <Play fill="currentColor" />}</span> {playing ? "Pause" : "Play"}</Button>
                    <button className={liked.includes(current.id) ? "round-secondary liked" : "round-secondary"} aria-label="Like current song" onClick={() => toggleLike(current.id)}><Heart size={19} fill={liked.includes(current.id) ? "currentColor" : "none"} /></button>
                  </div>
                </div>
                <div className="taste-summary">
                  <div><strong>{likedTracks.length}</strong><span>Liked songs</span></div>
                  <div><strong>{listeningHistory.length}</strong><span>Recently played</span></div>
                  <div><strong>{topArtist}</strong><span>Top artist</span></div>
                </div>
              </section>
            )}

            {!query && activeNav === "Browse" && detailOpen && !lyricsFocus && (
              <section className={playing ? "now-playing-stage is-playing" : "now-playing-stage"} aria-label={`Now playing ${current.title}`} aria-live="polite" aria-busy={trackLoading}>
                <button className="now-playing-back" onClick={returnFromPlayback}><ChevronLeft size={17} />{playbackReturnContext?.selectedAlbum ? "Back to album" : playbackReturnContext?.selectedArtist ? "Back to artist" : playbackReturnContext?.query ? "Back to search results" : playbackReturnContext?.selectedPlaylistId ? "Back to playlist" : playbackReturnContext?.activeNav && playbackReturnContext.activeNav !== "Browse" ? `Back to ${playbackReturnContext.activeNav.toLowerCase()}` : "Back to browse"}</button>
                <div className="now-playing-art">
                  <Image key={current.videoId} className="track-art-motion" src={artworkUrl(current.cover, 720)} alt={`${current.title} cover`} width={520} height={520} priority unoptimized />
                  {trackLoading && <div className="track-loading-card" role="status" aria-live="polite" aria-label={`Preparing ${current.title}`}>
                    <span className="media-loading-mark" aria-hidden="true"><i /><i /><i /></span><span><strong>Preparing your track</strong><small>Connecting to the audio source</small></span><span className="media-loading-rail" aria-hidden="true"><i /></span>
                  </div>}
                  <span className="now-playing-equalizer" aria-hidden="true"><i /><i /><i /><i /><i /><i /><i /></span>
                </div>
                <div className="now-playing-copy">
                  <span className="now-playing-status"><i />{playing ? "Now playing" : "Ready to play"}</span>
                  <h1>{current.title}</h1>
                  <button className="now-playing-artist" onClick={() => openArtist(current.artist)}>{current.artist}</button>
                  <p>{current.album}</p>
                  <div className="now-playing-controls">
                    <button className={liked.includes(current.id) ? "now-playing-like liked" : "now-playing-like"} onClick={() => toggleLike(current.id)} aria-label="Like current song"><Heart size={21} fill={liked.includes(current.id) ? "currentColor" : "none"} /></button>
                    <button onClick={() => stepTrack(-1)} aria-label="Previous track"><SkipBack size={24} fill="currentColor" /></button>
                    <button className="now-playing-main" onClick={togglePlayback} aria-label={playing ? "Pause" : "Play"}><span className="transport-icon" key={playing ? "pause" : "play"}>{playing ? <Pause size={28} fill="currentColor" /> : <Play size={28} fill="currentColor" />}</span></button>
                    <button onClick={() => stepTrack(1)} aria-label="Next track"><SkipForward size={24} fill="currentColor" /></button>
                    <button onClick={() => setQueueOpen(true)} aria-label="Open play queue"><ListMusic size={21} /></button>
                  </div>
                  <Popover open={playlistSaveOpen} onOpenChange={(open) => { setPlaylistSaveOpen(open); setPlaylistSaveFeedback(""); setPlaylistSavedId(null); }}>
                    <PopoverTrigger asChild><button type="button" className={`now-playing-save-trigger${darkMode ? " is-dark" : ""}`}><Plus size={16} /> Add to playlist</button></PopoverTrigger>
                    <PopoverContent align="start" side="bottom" className={`now-playing-save-menu${darkMode ? " is-dark" : ""}`}>
                      <div className="playlist-save-heading">
                        <Image src={artworkUrl(current.cover)} alt="" width={42} height={42} unoptimized />
                        <span><strong>Add to a playlist</strong><small>{current.title} · {current.artist}</small></span>
                      </div>
                      {playlists.length === 0 && <p>You don’t have a playlist yet. Create one with this song included.</p>}
                      {playlists.map((playlist) => {
                        const included = playlist.tracks.some((item) => item.videoId === current.videoId);
                        const cover = playlist.coverUrl || playlist.tracks[0]?.cover;
                        return <button type="button" className={`playlist-save-option${playlistSavedId === playlist.id ? " is-added-now" : ""}`} key={playlist.id} disabled={included} onClick={() => saveTrackToPlaylist(playlist.id, current)}>
                          <span className="playlist-save-art">{cover ? <Image src={artworkUrl(cover)} alt="" width={36} height={36} unoptimized /> : <ListMusic size={16} />}</span>
                          <span className="playlist-save-copy"><strong>{playlist.name}</strong><small>{playlist.tracks.length} {playlist.tracks.length === 1 ? "song" : "songs"}</small></span>
                          <span className="playlist-save-result">{included ? <><Check size={14} /><span>Added</span></> : <Plus size={15} />}</span>
                        </button>;
                      })}
                      {playlistSaveFeedback && <p className="now-playing-save-feedback" role="status"><Check size={14} /> {playlistSaveFeedback}</p>}
                      <button type="button" className="now-playing-save-create" onClick={() => { clearPlaylistSaveState(); openPlaylistEditor(undefined, current); }}><Plus size={15} /> New playlist with this song</button>
                    </PopoverContent>
                  </Popover>
                  <div className="now-playing-progress">
                    <Slider className="playback-progress-slider" value={[Math.min(progress, timelineDuration)]} max={timelineDuration} onValueChange={(value) => { progressSeekRef.current = true; setProgress(value[0]); }} onValueCommit={(value) => { if (audioRef.current) audioRef.current.currentTime = value[0]; setProgress(value[0]); progressSeekRef.current = false; }} aria-label="Track progress" />
                    <span>{formatTime(progress)}</span><span>{formatTime(timelineDuration)}</span>
                  </div>
                </div>
              </section>
            )}

            {!query && activeNav === "Browse" && !detailOpen && (
              <section className="popular-artists section-block" aria-label="Popular artists">
                <div className="section-heading carousel-heading"><div><h2>Popular artists</h2></div><span>Swipe or use the arrows</span></div>
                <div className="carousel-frame artist-carousel-frame">
                  <button className="carousel-arrow previous" onClick={() => scrollArtists(-1)} disabled={!artistScroll.canPrev} aria-label="Previous artists"><ChevronLeft /></button>
                  <div ref={artistCarouselRef} className="artist-carousel" onScroll={(event) => setArtistScroll(readCarouselPosition(event.currentTarget))}>
                    {popularArtists.map((track) => <button key={track.artist} className="artist-bubble" onClick={() => openArtist(track.artist)}><Image src={artworkUrl(track.cover)} alt="" width={112} height={112} unoptimized /><strong>{track.artist}</strong><span>Artist</span></button>)}
                  </div>
                  <button className="carousel-arrow next" onClick={() => scrollArtists(1)} disabled={!artistScroll.canNext} aria-label="More artists"><ChevronRight /></button>
                </div>
                <div className="carousel-footer"><span className="carousel-progress" aria-hidden="true"><i style={{ "--carousel-progress": artistScroll.progress } as React.CSSProperties} /></span><button onClick={() => navigate("Artists")}>Explore artists <ChevronRight size={15} /></button></div>
              </section>
            )}

            {!query && activeNav === "Browse" && !detailOpen && (
              <section className="quick-picks section-block" aria-label="Quick picks">
                <div className="section-heading"><div><h2>Quick picks</h2></div><button onClick={playShuffle}><Shuffle size={14} /> Start a mix</button></div>
                <div className="quick-picks-grid">
                  {quickPickTracks.map((track, index) => <button key={`quick-${track.videoId}`} className={current.videoId === track.videoId ? "quick-pick active" : "quick-pick"} onClick={() => selectTrack(track)} onMouseEnter={() => warmTrack(track)} onFocus={() => warmTrack(track)}>
                    <span className="quick-index">{String(index + 1).padStart(2, "0")}</span>
                    <Image src={artworkUrl(track.cover)} alt="" width={58} height={58} unoptimized />
                    <span><strong>{track.title}</strong><small>{track.artist}</small></span>
                    <Play size={16} fill="currentColor" />
                  </button>)}
                </div>
              </section>
            )}

            {!query && activeNav === "Browse" && detailOpen && (
              <>{lyricsFocus && <section className="lyrics-focus-header"><button onClick={() => setLyricsFocus(false)}><ChevronLeft size={17} /> Back to player</button><div className="lyrics-focus-track"><Image src={artworkUrl(current.cover)} alt="" width={48} height={48} unoptimized /><span><small>LYRICS</small><strong>{current.title}</strong><em>{current.artist}</em></span></div><button onClick={returnFromPlayback}>Return</button></section>}
              <section className={lyricsFocus ? "song-experience lyrics-focus-mode" : "song-experience"} aria-label={`Lyrics and suggestions for ${current.title}`}>
                <article className="lyrics-card">
                  <div className="lyrics-heading"><div><h2>Lyrics</h2><p>{current.title}<span>{current.artist}</span></p></div><button type="button" className={lyricsFollowEnabled ? "lyrics-live active" : "lyrics-live"} aria-pressed={lyricsFollowEnabled} aria-label={lyricsFollowEnabled ? "Live lyrics follow enabled" : "Resume live lyrics follow"} onClick={() => { setLyricsFollowEnabled(true); centerActiveLyric("smooth"); }}><Mic2 size={15} /><span>{lyricsFollowEnabled ? "Following" : "Resume"}{lyricsLanguage ? ` · ${lyricsLanguage.toUpperCase()}` : ""}</span></button></div>
                  <div ref={lyricsScrollRef} className="lyrics-scroll" aria-live="polite" tabIndex={0} onWheel={() => setLyricsFollowEnabled(false)} onTouchMove={() => setLyricsFollowEnabled(false)} onPointerDown={(event) => { if (event.target === event.currentTarget) setLyricsFollowEnabled(false); }} onKeyDown={(event) => { if (["ArrowUp", "ArrowDown", "PageUp", "PageDown", "Home", "End"].includes(event.key)) setLyricsFollowEnabled(false); }}>
                    {lyricsLoading && <div className="lyrics-loading-state" role="status" aria-live="polite"><span className="media-loading-mark" aria-hidden="true"><i /><i /><i /></span><span><strong>Finding synced lyrics</strong><small>Matching lines to this recording</small></span><span className="media-loading-rail" aria-hidden="true"><i /></span></div>}
                    {!lyricsLoading && lyrics.length === 0 && <div className="lyrics-empty"><Mic2 /><strong>Lyrics aren&apos;t available for this release.</strong><span>Try another version of the song.</span></div>}
                    {!lyricsLoading && lyrics.map((line, index) => <button ref={(element) => { lyricLineRefs.current[index] = element; }} key={`${line.start}-${index}`} className={index === activeLyricIndex ? "lyric-line active" : "lyric-line"} onClick={() => { if (typeof line.start !== "number") return; if (audioRef.current) audioRef.current.currentTime = line.start; setProgress(line.start); }}>{line.text}</button>)}
                  </div>
                </article>
                <aside className="suggestions-card">
                  <div className="lyrics-heading suggestion-heading"><h2>Listening sequence</h2><span className="sequence-count">{listeningSequence.length} up next</span></div>
                  <div className="suggestion-list">
                    <button className="suggestion-now" onClick={togglePlayback} aria-label={playing ? `Pause ${current.title}` : `Play ${current.title}`}>
                      <span className={playing ? "sequence-art is-playing" : "sequence-art"}><Image src={artworkUrl(current.cover)} alt="" width={64} height={64} unoptimized /><i /><i /><i /></span>
                      <span><small>NOW PLAYING</small><strong>{current.title}</strong><em>{current.artist} · {formatTime(progress)} / {formatTime(timelineDuration)}</em><span className="sequence-progress"><i style={{ transform: `scaleX(${timelineDuration ? Math.min(1, progress / timelineDuration) : 0})` }} /></span></span>
                      {playing ? <Pause size={18} fill="currentColor" /> : <Play size={18} fill="currentColor" />}
                    </button>
                    {previousSessionTracks.length > 0 && <><div className="sequence-divider history-divider"><span>Previously played</span><i /></div>{previousSessionTracks.map(({ track, index }, position) => <button key={`history-${index}-${track.videoId}`} className="suggestion-row history-suggestion" onClick={() => jumpToHistory(track, index)}><span>{String(position + 1).padStart(2, "0")}</span><Image src={artworkUrl(track.cover)} alt="" width={48} height={48} unoptimized /><span><strong>{track.title}</strong><small>{track.artist} · History</small></span><SkipBack size={15} /></button>)}</>}
                    <div className="sequence-divider"><span>Coming up</span><i /></div>
                    {listeningSequence.map((track, index) => {
                      const queued = upNext.some((item) => item.videoId === track.videoId);
                      return <button key={track.videoId} className="suggestion-row" onMouseEnter={() => warmTrack(track)} onFocus={() => warmTrack(track)} onClick={() => { if (queued) playFromQueue(track); else playFromAutoplay(track); }}><span>{index === 0 ? "NEXT" : String(index + 1).padStart(2, "0")}</span><Image src={artworkUrl(track.cover)} alt="" width={48} height={48} unoptimized /><span><strong>{track.title}</strong><small>{track.artist}{queued ? " · Queue" : " · Autoplay"}</small></span><Play size={15} fill="currentColor" /></button>;
                    })}
                    {suggestionsLoading && <div className="sequence-loading-state" role="status" aria-live="polite"><span className="media-loading-mark" aria-hidden="true"><i /><i /><i /></span><span><strong>Building your next picks</strong><small>Following this song and your listening history</small></span><span className="media-loading-rail" aria-hidden="true"><i /></span></div>}
                    {!suggestionsLoading && listeningSequence.length === 0 && <div className="suggestion-loading">Play another song to build the next sequence.</div>}
                  </div>
                </aside>
              </section>
              </>
            )}

            {!query && activeNav === "Songs" && (
              <section className="songs-control-deck" aria-label="Song collection controls">
                <div className="songs-view-switch" aria-label="Song views">
                  <button className="active" aria-pressed="true">For you</button>
                  <button onClick={() => navigate("Recently Played")}>Recently played</button>
                  <button onClick={() => navigate("Favorite Songs")}>Liked songs</button>
                </div>
                <button className="songs-shuffle" onClick={playShuffle}><Shuffle size={17} /><span>Shuffle all</span></button>
              </section>
            )}

            {!query && ((activeNav === "Library" && selectedPlaylist) || activeNav === "Downloads") && (
              <section className={`playlist-library${viewingSelectedPlaylist ? " has-selected-playlist" : ""}`}>
                {viewingSelectedPlaylist && selectedPlaylist && <section className="playlist-detail-hero" aria-label={`${selectedPlaylist.name} playlist details`}>
                  <div className="playlist-detail-cover">{selectedPlaylist.coverUrl || selectedPlaylist.tracks[0]?.cover ? <Image src={artworkUrl(selectedPlaylist.coverUrl || selectedPlaylist.tracks[0]!.cover)} alt={`${selectedPlaylist.name} cover`} width={180} height={180} unoptimized /> : <ListMusic size={34} />}</div>
                  <div className="playlist-detail-copy"><p>{selectedPlaylist.tracks.length} {selectedPlaylist.tracks.length === 1 ? "TRACK" : "TRACKS"}</p><h1>{selectedPlaylist.name}</h1>{selectedPlaylist.description && <span>{selectedPlaylist.description}</span>}<div className="playlist-detail-actions"><button className="playlist-play-button" disabled={!selectedPlaylist.tracks.length} onClick={playSelectedPlaylist}><Play size={16} fill="currentColor" /> Play</button><button onClick={focusSearchForPlaylist}><Plus size={16} /> Add songs</button><button onClick={() => openPlaylistEditor(selectedPlaylist)}>Edit playlist</button><button type="button" disabled={publishingPlaylistId === selectedPlaylist.id} onClick={() => void (selectedPlaylist.published ? unpublishOwnPlaylist(selectedPlaylist) : publishOwnPlaylist(selectedPlaylist))}>{publishingPlaylistId === selectedPlaylist.id ? "Saving…" : selectedPlaylist.published ? "Unpublish" : "Publish"}</button></div></div>
                </section>}
                <div className="playlist-library-heading"><div><h2>{activeNav === "Downloads" ? "Saved tracks" : "Your playlists"}</h2></div>{activeNav === "Downloads" ? <span className={networkOnline ? "offline-network online" : "offline-network"}>{networkOnline ? "Online" : "Offline"}</span> : <div className="library-heading-actions"><button className="save-library-offline" aria-label={selectedPlaylist ? `Download ${selectedPlaylist.name} offline` : "Download liked songs offline"} onClick={() => void saveLibraryOffline()} disabled={!networkOnline || offlineCollectionBusy || !(selectedPlaylist?.tracks.length || likedTracks.length)}><Download size={16} /><span className="download-collection-label">{offlineCollectionBusy ? "Saving collection…" : "Download collection"}</span><span className="download-short-label">{offlineCollectionBusy ? "Saving…" : "Download"}</span></button><button onClick={() => openPlaylistEditor()}><Plus size={16} /> New playlist</button></div>}</div>
              {activeNav !== "Downloads" ? <>
                <div className="library-shelf">
                  <button className={!selectedPlaylist ? "library-summary active" : "library-summary"} onClick={openLikedSongs}><span className="liked-tile"><Heart size={20} fill="currentColor" /></span><div><strong>Liked songs</strong><p>{likedTracks.length} saved {likedTracks.length === 1 ? "song" : "songs"}</p></div></button>
                  <button className="library-summary" onClick={() => navigate("Downloads")}><span className="playlist-tile"><Download size={20} /></span><div><strong>Downloads</strong><p>{offlineEntries.length} ready offline</p></div></button>
                  {playlists.map((playlist) => <button className={selectedPlaylistId === playlist.id ? "library-summary active" : "library-summary"} key={playlist.id} onClick={() => openPlaylist(playlist.id)}><span className="playlist-tile playlist-cover-tile">{playlist.coverUrl || playlist.tracks[0]?.cover ? <Image src={artworkUrl(playlist.coverUrl || playlist.tracks[0].cover)} alt="" width={44} height={44} unoptimized /> : <ListMusic size={20} />}</span><div><strong>{playlist.name}</strong><p>{playlist.tracks.length} {playlist.tracks.length === 1 ? "song" : "songs"}</p></div></button>)}
                </div>
                {communityPlaylistNotice && <p className="profile-notice" role="status">{communityPlaylistNotice}</p>}
              </> : <div className="offline-library-summary"><Download size={20} /><div><strong>{offlineEntries.length} {offlineEntries.length === 1 ? "track" : "tracks"} stored on this device{offlineStorage ? ` · ${offlineStorageLabel(offlineStorage)}` : ""}</strong><p>{networkOnline ? "Available without a connection." : "Offline copies stay on this device."}</p></div></div>}
              </section>
            )}

            {!query && activeNav === "Playlists" && (
              <section className="playlist-index-page" aria-label="Playlist library">
                <div className="playlist-index-toolbar">
                  <div className="playlist-index-tools">
                    {playlists.length > 0 && <label className="playlist-index-search"><Search size={17} aria-hidden="true" /><input type="search" value={playlistLibraryQuery} onChange={(event) => setPlaylistLibraryQuery(event.target.value)} placeholder="Find a playlist" aria-label="Find a playlist" />{playlistLibraryQuery && <button type="button" onClick={() => setPlaylistLibraryQuery("")} aria-label="Clear playlist search"><X size={15} /></button>}</label>}
                    <p className="playlist-index-count">{playlists.length} {playlists.length === 1 ? "playlist" : "playlists"}<span>{playlists.length === 0 ? "Create one to keep your favorite tracks together." : "Search by playlist name or description."}</span></p>
                  </div>
                  <button type="button" className="playlist-index-create" onClick={() => openPlaylistEditor()}><Plus size={17} /> New playlist</button>
                </div>
                {visiblePlaylistCards.length > 0 ? <div className="playlist-index-grid" aria-label="Your playlists">
                  {visiblePlaylistCards.map((playlist) => <button type="button" className="playlist-index-card" key={playlist.id} onClick={() => openPlaylist(playlist.id)}>
                    <span className="playlist-index-cover">{playlist.coverUrl || playlist.tracks[0]?.cover ? <Image src={artworkUrl(playlist.coverUrl || playlist.tracks[0]!.cover)} alt="" width={320} height={320} unoptimized /> : <ListMusic size={28} />}<span className="playlist-index-open" aria-hidden="true"><ChevronRight size={18} /></span></span>
                    <span className="playlist-index-copy"><strong>{playlist.name}</strong><span className="playlist-index-meta">{playlist.tracks.length} {playlist.tracks.length === 1 ? "song" : "songs"}</span>{playlist.description && <span className="playlist-index-description">{playlist.description}</span>}</span>
                  </button>)}
                </div> : playlists.length > 0 ? <div className="playlist-index-empty"><Search size={20} /><strong>No playlists match</strong><span>Try another title or description.</span></div> : <div className="playlist-index-empty"><ListMusic size={22} /><strong>No playlists yet</strong><span>Your playlists will be easy to find here.</span></div>}
              </section>
            )}

            {!query && activeNav === "Community playlists" && <CommunityPlaylistsView refreshKey={communityPlaylistRefresh} onPlay={playCommunityPlaylist} onAddToLibrary={addCommunityPlaylistToLibrary} />}
            {!query && activeNav === "Community playlists" && communityPlaylistNotice && <p className="profile-notice" role="status">{communityPlaylistNotice}</p>}

            {selectedArtist && !selectedAlbum && (
              <section className="artist-detail" aria-label={`${selectedArtist} artist page`}>
                <div className="artist-detail-hero">
                  <Image src={artworkUrl(artistCover || searchArtists.find((entity) => entity.id === selectedArtistId)?.cover || remoteResults[0]?.cover || current.cover)} alt="" width={180} height={180} unoptimized />
                  <div><p className="eyebrow">Artist</p><h2>{selectedArtist}</h2><p>{searchResultsCurrent ? remoteResults.length : 0} songs found</p><Button disabled={!searchResultsCurrent || !remoteResults[0]} onClick={() => searchResultsCurrent && remoteResults[0] && selectTrack(remoteResults[0])}><Play fill="currentColor" /> Play</Button></div>
                </div>
                <div className="artist-release-block">
                  <div className="section-heading"><div><p className="eyebrow">Discography</p><h2>Albums</h2></div></div>
                  {artistLoading && <MediaLoadingSkeleton layout="grid" count={6} label={`Loading albums by ${selectedArtist}`} />}
                  {!artistLoading && artistError && <div className="artist-discography-status is-error" role="alert"><span>{artistError}</span><button type="button" onClick={() => setArtistReloadKey((key) => key + 1)}>Retry</button></div>}
                  {!artistLoading && !artistError && artistReleases.length === 0 && <div className="artist-discography-status">No albums were found for this artist.</div>}
                  {artistReleases.length > 0 && <div className="album-release-grid grid grid-cols-2 md:grid-cols-4 lg:grid-cols-6 gap-6">{artistReleases.map((album) => <AlbumCard key={album.id || `${album.title}-${album.year || ""}`} album={{ ...album, artist: album.artist || selectedArtist || "Unknown artist" }} caption={album.year ? `Album · ${album.year}` : "Album"} active={current.albumId === album.id} focused={focusedAlbumId === `artist:${album.id}`} onFocus={() => setFocusedAlbumId(`artist:${album.id}`)} onBlur={() => setFocusedAlbumId(null)} onSelect={() => album.id && openAlbum(album)} />)}</div>}
                </div>
                <div className="artist-release-block"><div className="section-heading"><div><p className="eyebrow">Popular</p><h2>Songs</h2></div></div><div className="track-list">{!searchResultsCurrent && searching ? <MediaLoadingSkeleton layout="rows" count={5} label={`Finding songs by ${selectedArtist}`} /> : searchResultsCurrent && remoteResults.slice(0, 12).map((track, index) => <button className="track-row" key={track.videoId} onClick={() => selectTrack(track)}><span className="track-number">{String(index + 1).padStart(2, "0")}</span><Image src={artworkUrl(track.cover)} alt="" width={52} height={52} unoptimized /><span className="track-title"><strong>{track.title}</strong><small>{track.artist}</small></span><span className="track-album">{track.album}</span><span className="track-duration">{track.duration}</span><Play size={16} /></button>)}</div></div>
              </section>
            )}

            {selectedAlbum && (
              <section className="album-detail" aria-label={`${selectedAlbum.title} album page`}>
                {albumReturnContext && <button type="button" className="album-detail-back" onClick={returnFromAlbum}><ChevronLeft size={16} />{albumReturnContext.query ? albumReturnContext.activeNav === "Artists" ? "Back to artist" : "Back to search results" : albumReturnContext.activeNav === "Browse" ? "Back to browse" : `Back to ${albumReturnContext.activeNav.toLowerCase()}`}</button>}
                <div className="album-detail-hero">
                  <Image src={artworkUrl(albumRelease?.cover || selectedAlbum.cover, 480)} alt="" width={220} height={220} unoptimized />
                  <div><p className="eyebrow">Album{albumRelease?.year ? ` · ${albumRelease.year}` : ""}</p><h2>{albumRelease?.title || selectedAlbum.title}</h2><button className="detail-artist-link" onClick={() => openArtist(albumRelease?.artist || selectedAlbum.artist)}>{albumRelease?.artist || selectedAlbum.artist}</button><p>{albumRelease?.tracks.length || 0} songs</p><Button disabled={!albumRelease?.tracks.length} onClick={() => playAlbumTrack(0)}><Play fill="currentColor" /> Play album</Button></div>
                </div>
                <div className="album-track-list track-list">
                  {albumLoading && <MediaLoadingSkeleton layout="rows" count={8} label={`Loading ${selectedAlbum.title}`} />}
                  {!albumLoading && albumError && <div className="album-load-error" role="alert">{albumError}</div>}
                  {!albumLoading && albumRelease?.tracks.map((track, index) => <button className="track-row" key={track.videoId} onClick={() => playAlbumTrack(index)}><span className="track-number">{String(index + 1).padStart(2, "0")}</span><Image src={artworkUrl(albumRelease.cover)} alt="" width={52} height={52} unoptimized /><span className="track-title"><strong>{track.title}</strong><small>{track.artist}</small></span><span className="track-album">{albumRelease.title}</span><span className="track-duration">{track.duration}</span><Play size={16} /></button>)}
                  {!albumLoading && !albumError && albumRelease?.tracks.length === 0 && <div className="album-load-error">No tracks were found for this album.</div>}
                </div>
              </section>
            )}

            {!query && activeNav === "Local Files" && (
              <section className="local-import">
                <FileAudio size={28} />
                <div><strong>Music on this device</strong><p>Audio is indexed privately in this browser. Nothing is uploaded.</p><small>{localFilesLoading ? "Reading your library…" : `${localFiles.length} ${localFiles.length === 1 ? "track" : "tracks"} saved here`}</small>{localFilesNotice && <small role="status">{localFilesNotice}</small>}{localFilesError && <small role="alert">{localFilesError}</small>}</div>
                <input ref={localFilesInputRef} className="local-file-input" type="file" accept="audio/*,.aac,.aif,.aiff,.alac,.flac,.m4a,.mp3,.oga,.ogg,.opus,.wav,.weba,.wma" multiple onChange={(event) => void importLocalFiles(event.target.files)} />
                <input ref={localFolderInputRef} className="local-file-input" type="file" accept="audio/*,.aac,.aif,.aiff,.alac,.flac,.m4a,.mp3,.oga,.ogg,.opus,.wav,.weba,.wma" multiple onChange={(event) => void importLocalFiles(event.target.files)} {...({ webkitdirectory: "", directory: "" } as Record<string, string>)} />
                <div className="local-file-actions"><button type="button" disabled={localFilesSaving} onClick={() => localFolderInputRef.current?.click()}><Plus size={16} /> {localFilesSaving ? "Saving…" : "Choose folder"}</button><button type="button" disabled={localFilesSaving} onClick={() => localFilesInputRef.current?.click()}>Choose audio files</button></div>
              </section>
            )}

            {!query && activeNav === "Albums" && (
              <section className="section-block collection-view album-collection">
                <div className="section-heading collection-heading"><div><h2>Recent albums</h2></div><span className="collection-count">{albumGroups.length} releases</span></div>
                {albumGroups[0] && <button className="album-feature" onClick={() => openTrackAlbum(albumGroups[0])}>
                  <Image src={artworkUrl(albumGroups[0].cover, 480)} alt={`${albumGroups[0].album} cover`} width={360} height={360} unoptimized />
                  <span className="album-feature-copy"><strong>{albumGroups[0].album || albumGroups[0].title}</strong><em>{albumGroups[0].artist}</em><b><Play size={16} fill="currentColor" /> Open album</b></span>
                </button>}
                <div className="album-release-grid grid grid-cols-2 md:grid-cols-4 lg:grid-cols-6 gap-6">
                  {albumGroups.slice(1, albumLimit).map((track) => {
                    const albumId = track.albumId || `${track.album}-${track.artist}`;
                    const focusId = `library:${albumId}`;
                    return <AlbumCard key={albumId} album={{ id: albumId, title: track.album || track.title, artist: track.artist, cover: track.cover }} active={current.albumId === track.albumId} focused={focusedAlbumId === focusId} caption="Album · For you" onFocus={() => setFocusedAlbumId(focusId)} onBlur={() => setFocusedAlbumId(null)} onSelect={() => openTrackAlbum(track)} />;
                  })}
                </div>
                <button className="collection-load-more" disabled={moreRecommendationsLoading} onClick={loadMoreAlbums}>{moreRecommendationsLoading ? "Finding more albums…" : "Load more albums"}<ChevronRight size={16} /></button>
              </section>
            )}

            {!query && activeNav === "Artists" && (
              <section className="section-block collection-view">
                <div className="section-heading"><span className="collection-count">{popularArtists.length} artists</span></div>
                <div className="artist-grid">
                  {popularArtists.slice(0, artistLimit).map((track) => <button key={track.artist} className="artist-bubble" onClick={() => openArtist(track.artist)}><Image src={artworkUrl(track.cover)} alt="" width={150} height={150} unoptimized /><strong>{track.artist}</strong><span>View songs</span></button>)}
                </div>
                <button className="collection-load-more" disabled={moreRecommendationsLoading} onClick={loadMoreArtists}>{moreRecommendationsLoading ? "Finding artists…" : "Load more artists"}<ChevronRight size={16} /></button>
              </section>
            )}

            {!query && activeNav === "Radio" && (
              <section className="section-block collection-view">
                <div className="section-heading"><div><h2>Stations</h2></div></div>
                <div className="radio-style-row" aria-label="Radio by style">{["For you", "Pop", "Urban", "R&B", "Electronic", "Indie", "Chill", "Workout"].map((style) => <button aria-pressed={radioStyle === style} className={radioStyle === style ? "active" : ""} key={style} onClick={() => void loadRadioStyle(style)}>{style}</button>)}</div>
                {radioStyleLoading && <MediaLoadingSkeleton layout="grid" count={4} label={`Finding ${radioStyle} radio stations`} />}
                {!radioStyleLoading && (radioStyleError || styleStations.length === 0) && <div className={`grid justify-items-start gap-3 rounded-md border p-4 text-sm ${darkMode ? "border-zinc-800 bg-zinc-950 text-zinc-400" : "border-zinc-200 bg-white text-zinc-600"}`} role="status"><p>{radioStyleError || "No stations are available for this style right now."}</p><button type="button" className={`rounded-[5px] border px-3 py-2 text-xs font-medium ${darkMode ? "border-zinc-700 text-zinc-200 hover:bg-zinc-900" : "border-zinc-300 text-zinc-800 hover:bg-zinc-100"}`} onClick={() => void loadRadioStyle(radioStyle)}>Try again</button></div>}
                {!radioStyleLoading && !radioStyleError && styleStations.length > 0 && <div className="radio-grid">
                  {styleStations.map((station) => <button key={`${station.artist}-${station.videoId}`} className="radio-card" onClick={() => void startRadio(station)}><span className="radio-art"><Image src={artworkUrl(station.cover)} alt="" width={180} height={180} unoptimized /><Radio /></span><span><small>START WITH</small><strong>{station.artist} Radio</strong><em>{station.title}</em></span></button>)}
                </div>}
                <button className="collection-load-more" disabled={moreRecommendationsLoading} onClick={loadMoreRadio}>{moreRecommendationsLoading ? "Tuning stations…" : "Load more stations"}<ChevronRight size={16} /></button>
              </section>
            )}

            {!selectedArtist && !selectedAlbum && ((query && searchResultsCurrent) || (!query && !["Albums", "Artists", "Radio", "Community playlists", "Playlists"].includes(activeNav))) && <section className={`section-block${(!query && activeNav === "Browse") || viewingLikedSongs ? "" : " recommendations-section"}${!query && activeNav === "Songs" ? " songs-recommendations" : ""}${viewingLikedSongs ? " favorites-view" : ""}`}>
              {!query && activeNav === "Browse" ? (
                <AlbumGrid
                  albums={dashboardAlbums.slice(0, albumLimit)}
                  activeAlbumId={current.albumId ?? undefined}
                  focusedAlbumId={focusedAlbumId ?? undefined}
                  onAlbumFocus={setFocusedAlbumId}
                  onAlbumBlur={() => setFocusedAlbumId(null)}
                  onAlbumClick={(id) => {
                    const albumTrack = albumGroups.find((track) => (track.albumId || `${track.album}-${track.artist}`) === id);
                    if (albumTrack) openTrackAlbum(albumTrack);
                  }}
                  onViewAll={() => navigate("Albums")}
                />
              ) : (
                <>
                  {(!query || searchCategory === "all" || searchCategory === "songs") && <>
                  {(query || (activeNav !== "Recently Played" && !viewingLikedSongs)) && <div className="section-heading recommendation-heading"><div><h2>{query ? "Songs" : selectedPlaylist ? "Tracks" : activeNav === "Library" || activeNav === "Favorite Songs" ? "Favorite songs" : activeNav === "Local Files" ? "Local songs" : activeNav === "Songs" ? "Your rotation" : "Picked for you"}</h2>{(query || selectedPlaylist || activeNav !== "Songs") && <p>{query ? searchCategory === "all" ? "A few song matches. Choose Songs to explore the full list." : "Songs matching your search." : selectedPlaylist ? `${selectedPlaylist.tracks.length} songs in this playlist.` : activeNav === "Library" || activeNav === "Favorite Songs" ? "The music you chose to keep close." : activeNav === "Local Files" ? "Private tracks stored on this device." : recommendations.length ? "Based on your recent plays." : "Play a few songs to build recommendations."}</p>}</div>{query && <span className="search-result-count">{results.length}{searchHasMore.tracks ? "+" : ""} songs</span>}</div>}
                {!query && selectedPlaylist ? <>
                  <section className="playlist-track-tools" aria-label="Find tracks in this playlist">
                    <label className="playlist-track-search"><Search size={16} /><input type="search" value={playlistTrackQuery} onChange={(event) => setPlaylistTrackQuery(event.target.value)} placeholder="Search this playlist" aria-label="Search this playlist" />{playlistTrackQuery && <button type="button" onClick={() => setPlaylistTrackQuery("")} aria-label="Clear playlist search"><X size={15} /></button>}</label>
                    <div className="playlist-track-filters" aria-label="Filter playlist tracks">
                      {([ ["all", "All", selectedPlaylist.tracks.length], ["liked", "Liked", selectedPlaylist.tracks.filter((track) => liked.includes(track.id)).length], ["downloaded", "Downloaded", selectedPlaylist.tracks.filter((track) => downloadedIds.has(track.videoId)).length] ] as const).map(([filter, label, count]) => <button key={filter} type="button" className={playlistTrackFilter === filter ? "active" : ""} aria-pressed={playlistTrackFilter === filter} onClick={() => setPlaylistTrackFilter(filter)}>{label}<span>{count}</span></button>)}
                    </div>
                    <span className="playlist-track-match-count" aria-live="polite">{filteredPlaylistTracks.length} of {selectedPlaylist.tracks.length}</span>
                  </section>
                  <div className="playlist-track-list" aria-label={`${selectedPlaylist.name} tracks`}>
                    {filteredPlaylistTracks.length > 0 && <div className="playlist-track-head"><span>TRACK</span><span>ALBUM</span><span>TIME</span><span aria-hidden="true" /></div>}
                    {filteredPlaylistTracks.map(({ track, index }) => <div className={`playlist-track-row${current.videoId === track.videoId ? " is-playing" : ""}`} key={track.videoId}>
                      <button className="playlist-track-main" onMouseEnter={() => warmTrack(track)} onFocus={() => warmTrack(track)} onClick={() => selectTrack(track)} aria-label={`Play ${track.title} by ${track.artist}`}>
                        <span className="playlist-track-number">{String(index + 1).padStart(2, "0")}</span><Image src={artworkUrl(track.cover)} alt="" width={44} height={44} unoptimized /><span className="playlist-track-copy"><strong>{track.title}</strong><small>{track.artist}</small></span>
                      </button>
                      <span className="playlist-track-album">{track.album}</span><span className="playlist-track-duration">{track.duration}</span>
                      <div className="playlist-track-actions">
                        <Popover>
                          <PopoverTrigger asChild><button aria-label={`Add ${track.title} to another playlist`}><Plus size={17} /></button></PopoverTrigger>
                          <PopoverContent align="end" className="playlist-menu track-menu"><strong>Add to another playlist</strong>{playlists.filter((playlist) => playlist.id !== selectedPlaylist.id).map((playlist) => { const included = playlist.tracks.some((item) => item.videoId === track.videoId); return <button key={playlist.id} onClick={() => togglePlaylistTrack(playlist.id, track)}><span>{playlist.name}</span><small>{included ? "Added" : `${playlist.tracks.length} songs`}</small></button>; })}{playlists.length <= 1 && <p>Create another playlist to keep a copy there too.</p>}<Button size="sm" onClick={() => openPlaylistEditor(undefined, track)}><Plus /> New playlist with this song</Button></PopoverContent>
                        </Popover>
                        <button aria-label={`Remove ${track.title} from ${selectedPlaylist.name}`} onClick={() => togglePlaylistTrack(selectedPlaylist.id, track)}><Trash2 size={16} /></button>
                      </div>
                    </div>)}
                    {!selectedPlaylist.tracks.length ? <div className="playlist-track-empty"><ListMusic size={22} /><strong>This playlist is empty</strong><span>Search for a song, then choose “Save to playlist” to add it here.</span><button onClick={focusSearchForPlaylist}><Search size={15} /> Find songs</button></div> : filteredPlaylistTracks.length === 0 && <div className="playlist-track-empty"><Search size={22} /><strong>No tracks match</strong><span>Try a different title, artist, or filter.</span><button onClick={() => { setPlaylistTrackQuery(""); setPlaylistTrackFilter("all"); }}>Clear filters</button></div>}
                  </div>
                </> : <div className={query ? `album-grid search-grid${selectedPlaylist ? " in-playlist" : ""}` : viewingLikedSongs ? "album-grid favorites-grid" : activeNav === "Downloads" ? "download-track-list" : "album-grid songs-grid"} role={activeNav === "Downloads" && !query ? "list" : undefined} aria-label={viewingLikedSongs ? "Liked songs" : activeNav === "Downloads" && !query ? "Downloaded tracks" : undefined}>
                {!query && activeNav === "Songs" && recommendationsLoading && recommendations.length === 0
                  ? <MediaLoadingSkeleton layout="grid" count={8} label="Building your rotation from your listening" />
                  : viewingLikedSongs && likedTracks.length === 0 ? <div className="favorites-empty-state"><Heart size={22} /><strong>No liked songs yet</strong><span>Use the heart on a song to save it here.</span><button type="button" onClick={() => navigate("Browse")}>Browse music</button></div>
                  : activeNav === "Downloads" ? offlineEntries.map((entry, index) => <article className="download-track-row" role="listitem" key={entry.track.videoId}>
                    <button className="download-track-main" onClick={() => selectTrack(entry.track)} aria-label={`Play ${entry.track.title} by ${entry.track.artist}`}>
                      <span className="track-number">{String(index + 1).padStart(2, "0")}</span><Image src={artworkUrl(entry.track.cover)} alt="" width={48} height={48} unoptimized /><span className="download-track-copy"><strong>{entry.track.title}</strong><small>{entry.track.artist}</small></span>
                    </button>
                    <span className="download-track-album">{entry.track.album || "—"}</span><span className="download-track-duration">{entry.track.duration}</span><button className="download-remove" onClick={() => void removeSavedTrack(entry.track)} aria-label={`Remove ${entry.track.title} from downloads`} title="Remove download"><Trash2 size={16} /></button>
                  </article>) : results.slice(0, query ? searchCategory === "all" ? 10 : results.length : ["Browse", "Songs"].includes(activeNav) ? 60 : 30).map((track) => (
                  <article className={`${current.videoId === track.videoId ? `album-card selected${playing ? " is-playing" : ""}` : "album-card"}${viewingLikedSongs ? " favorite-song-row" : ""}`} key={track.id}>
                    <button className="cover-button" onMouseEnter={() => warmTrack(track)} onFocus={() => warmTrack(track)} onClick={() => selectTrack(track)} aria-label={`Play ${track.title} by ${track.artist}`}>
                      <Image src={artworkUrl(track.cover)} alt="" width={360} height={360} unoptimized />
                      <span className="card-play"><span className="transport-icon" key={current.videoId === track.videoId && playing ? "pause" : "play"}>{current.videoId === track.videoId && playing ? <Pause fill="currentColor" /> : <Play fill="currentColor" />}</span></span>
                      <span className="card-index">♪</span>
                    </button>
                    <div className="card-meta">
                      <div><h3>{track.title}</h3><p>{track.artist}</p>{track.reason && <small className="recommendation-reason">{track.reason}</small>}</div>
                      <div className="card-actions">
                        {viewingLikedSongs && <span className="favorite-song-duration">{track.duration}</span>}
                        <button className={liked.includes(track.id) ? "liked" : ""} onClick={() => toggleLike(track.id)} aria-label={liked.includes(track.id) ? "Remove from liked songs" : "Add to liked songs"}><Heart size={17} fill={liked.includes(track.id) ? "currentColor" : "none"} /></button>
                        {selectedPlaylist && query && <button className={selectedPlaylist.tracks.some((item) => item.videoId === track.videoId) ? "playlist-quick-add is-added" : "playlist-quick-add"} onClick={() => togglePlaylistTrack(selectedPlaylist.id, track)} aria-label={`${selectedPlaylist.tracks.some((item) => item.videoId === track.videoId) ? "Remove from" : "Add to"} ${selectedPlaylist.name}`} title={`${selectedPlaylist.tracks.some((item) => item.videoId === track.videoId) ? "In" : "Add to"} ${selectedPlaylist.name}`}>{selectedPlaylist.tracks.some((item) => item.videoId === track.videoId) ? <Check size={17} /> : <Plus size={17} />}</button>}
                        <Popover>
                          <PopoverTrigger asChild><button aria-label={`More options for ${track.title}`}><MoreHorizontal size={17} /></button></PopoverTrigger>
                          <PopoverContent align="end" className="playlist-menu track-menu">
                            <strong>Play and save</strong>
                            <button onClick={() => playNext(track)}><span>Play next</span><small>Next</small></button>
                            <button onClick={() => addToQueue(track)}><span>Add to queue</span><small>{upNext.some((item) => item.videoId === track.videoId) ? "Queued" : "Last"}</small></button>
                            <div className="menu-divider" />
                            <strong>Offline</strong>
                            {downloadedIds.has(track.videoId)
                              ? <button onClick={() => void removeSavedTrack(track)}><span>Remove download</span><small>Saved</small></button>
                              : <button disabled={!networkOnline || Boolean(track.localUrl) || downloadingTrackIds.has(track.videoId)} onClick={() => void saveTrackOffline(track)}><span>{downloadingTrackIds.has(track.videoId) ? "Saving audio…" : "Download song"}</span><small>{downloadingTrackIds.has(track.videoId) ? "In progress" : networkOnline ? "Keep on this device" : "No connection"}</small></button>}
                            <div className="menu-divider" />
                            <strong>Save to playlist</strong>
                            {playlists.map((playlist) => { const included = playlist.tracks.some((item) => item.videoId === track.videoId); return <button key={playlist.id} onClick={() => togglePlaylistTrack(playlist.id, track)}><span>{playlist.name}</span><small>{included ? "Added" : `${playlist.tracks.length} songs`}</small></button>; })}
                            {playlists.length === 0 && <p>Create your first playlist to save this song.</p>}
                            <Button size="sm" onClick={() => openPlaylistEditor(undefined, track)}><Plus /> New playlist with this song</Button>
                          </PopoverContent>
                        </Popover>
                      </div>
                    </div>
                  </article>
                ))}
                  </div>}
                  {query && searchCategory === "all" && results.length > 10 && <button type="button" className="collection-load-more" onClick={() => setSearchCategory("songs")}>View all {results.length}{searchHasMore.tracks ? "+" : ""} songs<ChevronRight size={16} /></button>}
                  {query && searchCategory === "songs" && searchHasMore.tracks && searchPage < 3 && <button type="button" className="collection-load-more" disabled={searching} onClick={loadMoreSearchResults}>{searching ? "Finding more songs…" : "Load more songs"}<ChevronRight size={16} /></button>}
                {!searching && results.length === 0 && !(activeNav === "Songs" && recommendationsLoading) && !(selectedPlaylist && !query) && <div className="empty-state">{(activeNav === "Library" || activeNav === "Favorite Songs") && !query ? <Heart /> : activeNav === "Local Files" ? <FileAudio /> : activeNav === "Recently Played" ? <Clock3 /> : activeNav === "Downloads" ? <Download /> : <Search />}<h3>{searchError ? "Local audio service unavailable" : activeNav === "Downloads" ? "No downloads yet" : activeNav === "Local Files" ? "No local music yet" : activeNav === "Recently Played" ? "No listening history yet" : (activeNav === "Library" || activeNav === "Favorite Songs") && !query ? selectedPlaylist ? "This playlist is empty" : "Your favorite songs are empty" : "No songs found"}</h3><p>{searchError || (activeNav === "Downloads" ? "Save a song offline from its menu or the player controls and it will appear here." : activeNav === "Local Files" ? "Add audio files from this device to play them here." : activeNav === "Recently Played" ? "Play something and it will stay here for the next visit." : (activeNav === "Library" || activeNav === "Favorite Songs") && !query ? selectedPlaylist ? "Use the playlist button on any song to add it here." : "Like a song and it will appear here." : "Try another song or artist.")}</p><Button onClick={() => (activeNav === "Library" || activeNav === "Favorite Songs" || activeNav === "Recently Played" || activeNav === "Downloads") && !query ? navigate("Browse") : setQuery("")}>{(activeNav === "Library" || activeNav === "Favorite Songs" || activeNav === "Recently Played" || activeNav === "Downloads") && !query ? "Explore music" : "Clear search"}</Button></div>}
                  </>}
                </>
              )}
            </section>}

            {!query && activeNav === "Browse" && !detailOpen && (
              <section className="genre-browser" aria-label="Moods and genres">
                <div className="genre-browser-copy"><h2>Moods & genres</h2><p>Pick a mood or style to hear a fresh mix.</p></div>
                {moodCategoriesLoading && <div className="catalog-loading" role="status" aria-label="Loading moods and genres"><span /><span /><span /><span /></div>}
                {!moodCategoriesLoading && moodCategories.length > 0 && <>
                  <div className="genre-tabs-frame"><button className="genre-scroll-button" onClick={() => scrollGenres(-1)} aria-label="Previous styles"><ChevronLeft size={16} /></button><div ref={genreCarouselRef} className="genre-tabs" role="tablist" aria-label="Music styles">
                    {moodCategories.map((category) => <button type="button" role="tab" aria-selected={selectedMoodCategory?.id === category.id} className={selectedMoodCategory?.id === category.id ? "active" : ""} key={category.id} onClick={() => void loadMoodCategory(category)}><span>{category.title}</span><small>{category.group}</small></button>)}
                  </div><button className="genre-scroll-button" onClick={() => scrollGenres(1)} aria-label="More styles"><ChevronRight size={16} /></button></div>
                  {selectedMoodCategory && <div className="genre-selection" role="tabpanel" aria-label={`${selectedMoodCategory.title} tracks`}>
                    <div className="genre-selection-heading"><div><h3>{selectedMoodCategory.title}</h3><p>{selectedMoodCategory.group} · Related mixes from YouTube Music.</p></div><button disabled={!moodTracks[0]} onClick={() => { const seed = moodTracks[0]; if (seed) void startRadio(seed); }}><Radio size={16} /> Start radio</button></div>
                    {moodLoading && <MediaLoadingSkeleton layout="grid" count={6} label={`Loading ${selectedMoodCategory.title}`} />}
                    {!moodLoading && moodError && <p className="mood-load-message" role="status">{moodError}</p>}
                    {!moodLoading && moodTracks.length > 0 && <div className="catalog-carousel">
                      {moodTracks.map((track) => <button className="catalog-card" key={`${selectedMoodCategory.id}-${track.videoId}`} onMouseEnter={() => warmTrack(track)} onFocus={() => warmTrack(track)} onClick={() => selectTrack(track)}>
                        <span className="catalog-cover"><Image src={artworkUrl(track.cover)} alt="" width={220} height={220} unoptimized /><i><Play size={18} fill="currentColor" /></i></span>
                        <strong>{track.title}</strong><small>{track.artist}</small><em>{track.album}</em>
                      </button>)}
                    </div>}
                  </div>}
                </>}
                {!moodCategoriesLoading && !moodCategories.length && <p className="mood-load-message" role="status">{moodError || "Moods and genres are unavailable right now."}</p>}
              </section>
            )}

            {!query && activeNav === "Browse" && (
              <section className="section-block track-section">
                <div className="section-heading rotation-heading"><div><h2>Back in rotation</h2><p>Your latest plays, with the records they came from.</p></div><span>{listeningHistory.length || recentTracks.length} recently played</span></div>
                <div className="track-list rotation-list">
                  <div className="rotation-columns" aria-hidden="true"><span>#</span><span>Track</span><span>Album</span><span>Listening</span><span>Time</span><span /></div>
                  {recentTracks.slice(0, 8).map((track, index) => {
                    const historyItem = listeningHistory.find((item) => item.track.videoId === track.videoId);
                    return (
                    <button className={current.videoId === track.videoId ? "track-row active group" : "track-row group"} key={track.id} style={{ "--rotation-delay": `${Math.min(index, 7) * 28}ms` } as React.CSSProperties} onMouseEnter={() => warmTrack(track)} onFocus={() => warmTrack(track)} onClick={() => selectTrack(track)}>
                      <span className="track-number">{current.videoId === track.videoId && playing ? <span className="playing-bars"><i /><i /><i /></span> : String(index + 1).padStart(2, "0")}</span>
                      <Image src={artworkUrl(track.cover)} alt="" width={52} height={52} unoptimized />
                      <span className="track-title"><strong>{track.title}</strong><small>{track.artist}</small></span>
                      <span className="track-album">{track.album}</span>
                      <span className="track-history">{historyItem ? `${historyItem.plays} ${historyItem.plays === 1 ? "play" : "plays"}` : "From your mix"}</span>
                      <span className="track-duration">{track.duration}</span>
                      <MoreHorizontal size={18} />
                    </button>
                  );})}
                </div>
              </section>
            )}
            </div>
          </div>
          </main>
        </div>

        <audio
          ref={audioRef}
          preload="auto"
          onLoadStart={() => setTrackLoading(true)}
          onLoadedMetadata={(event) => setDurationSeconds(Number.isFinite(event.currentTarget.duration) ? event.currentTarget.duration : 0)}
          onCanPlay={() => setTrackLoading(false)}
          onWaiting={() => setTrackLoading(true)}
          onTimeUpdate={(event) => { if (!progressSeekRef.current) setProgress(event.currentTarget.currentTime); }}
          onSeeked={(event) => { progressSeekRef.current = false; setProgress(event.currentTarget.currentTime); }}
          onPlay={() => { playingRef.current = true; setPlaying(true); setTrackLoading(false); setPlayerRecovery(false); setPlayerError(false); }}
          onPause={() => { playingRef.current = false; setPlaying(false); setTrackLoading(false); }}
          onEnded={() => repeatEnabled ? selectTrack(currentRef.current, "push", "keep", "preserve") : stepTrack(1)}
          onError={() => { setTrackLoading(false); void recoverPlayback(); }}
        />

        <footer className="player grid grid-cols-3 items-center h-20 px-6 bg-zinc-950 border-t border-zinc-900">
          <div className="now-playing">
            <button className={playing ? "player-track-open is-playing" : "player-track-open"} onClick={openNowPlaying} aria-label={`Open ${current.title}`}><Image key={current.videoId} className="track-art-motion" src={artworkUrl(current.cover)} alt={`${current.title} thumbnail`} width={58} height={58} unoptimized /></button>
              <button className="player-track-copy" onClick={openNowPlaying}><strong>{current.title}</strong><span>{current.artist}</span>{trackLoading && <small className="player-loading" role="status" aria-live="polite"><i aria-hidden="true"><b /><b /><b /></i>Preparing audio</small>}{playerRecovery && <small>Retrying the same recording…</small>}{playerError && <small>This recording is temporarily unavailable</small>}</button>
            <button className={liked.includes(current.id) ? "liked" : ""} onClick={() => toggleLike(current.id)} aria-label="Like current track"><Heart size={18} fill={liked.includes(current.id) ? "currentColor" : "none"} /></button>
            <button className="lyrics-open" onClick={openLyrics} aria-label="Open lyrics"><Mic2 size={18} /></button>
            <button className={downloadedIds.has(current.videoId) ? "lyrics-open downloaded" : "lyrics-open"} disabled={!networkOnline && !downloadedIds.has(current.videoId)} onClick={() => downloadedIds.has(current.videoId) ? void removeSavedTrack(current) : void saveTrackOffline(current)} aria-label={downloadedIds.has(current.videoId) ? "Remove current download" : "Save current track offline"}><Download size={18} /></button>
            <button className="queue-open-short" onClick={() => setQueueOpen(true)} aria-label={`Open queue with ${upNext.length} songs`}><ListMusic size={18} />{upNext.length > 0 && <i>{upNext.length}</i>}</button>
          </div>

          <div className="transport">
            <div className="transport-buttons">
              <Tooltip><TooltipTrigger asChild><button className={shuffleEnabled ? "active" : ""} aria-label="Shuffle" aria-pressed={shuffleEnabled} onClick={() => setShuffleEnabled((value) => !value)}><Shuffle size={16} /></button></TooltipTrigger><TooltipContent>Shuffle</TooltipContent></Tooltip>
              <button aria-label="Previous track" onClick={() => stepTrack(-1)}><SkipBack size={19} fill="currentColor" /></button>
              <button className="main-play" aria-label={playing ? "Pause" : "Play"} onClick={togglePlayback}><span className="transport-icon" key={playing ? "pause" : "play"}>{playing ? <Pause fill="currentColor" /> : <Play fill="currentColor" />}</span></button>
              <button aria-label="Next track" onClick={() => stepTrack(1)}><SkipForward size={19} fill="currentColor" /></button>
              <Tooltip><TooltipTrigger asChild><button className={repeatEnabled ? "active" : ""} aria-label="Repeat" aria-pressed={repeatEnabled} onClick={() => setRepeatEnabled((value) => !value)}><Repeat2 size={17} /></button></TooltipTrigger><TooltipContent>Repeat</TooltipContent></Tooltip>
            </div>
          <div className="timeline"><span>{formatTime(progress)}</span><Slider className="playback-progress-slider" value={[Math.min(progress, timelineDuration)]} max={timelineDuration} onValueChange={(value) => { progressSeekRef.current = true; setProgress(value[0]); }} onValueCommit={(value) => { if (audioRef.current) audioRef.current.currentTime = value[0]; setProgress(value[0]); progressSeekRef.current = false; }} aria-label="Track progress" /><span>{formatTime(timelineDuration)}</span></div>
          </div>

          <div className="player-extras"><span className={backendReady ? "service-dot online" : "service-dot"} title={backendReady ? "Audio ready" : "Audio offline"} /><Volume2 size={18} /><Slider value={[volume]} onValueChange={(value) => setVolume(value[0])} aria-label="Volume" /><button className="queue-pill" onClick={() => setQueueOpen(true)}><ListMusic size={15} /> Queue{upNext.length > 0 && <b>{upNext.length}</b>}</button></div>
        </footer>

        <nav className="mobile-nav" aria-label="Mobile navigation">
          {[navItems[0], navItems[1], myMusicItems[1]].map(({ label, icon: Icon }) => <button key={label} onClick={() => navigate(label)} className={activeNav === label ? "active" : ""}><Icon size={20} /><span>{label}</span></button>)}
          <button type="button" className={mobileMoreOpen ? "active" : ""} onClick={() => setMobileMoreOpen(true)} aria-haspopup="dialog" aria-expanded={mobileMoreOpen}><MoreHorizontal size={20} /><span>More</span></button>
        </nav>
        <Sheet open={mobileMoreOpen} onOpenChange={setMobileMoreOpen}>
          <SheetContent className="mobile-more-sheet" side="bottom">
            <SheetHeader className="mobile-more-header"><SheetTitle>More</SheetTitle><SheetDescription>Browse the library and music sections.</SheetDescription></SheetHeader>
            <nav className="mobile-more-links" aria-label="More sections">
              {[...navItems.slice(2), { label: "Playlists", icon: ListMusic }, myMusicItems[0], myMusicItems[2], myMusicItems[3], myMusicItems[4]].map(({ label, icon: Icon }) => <button type="button" key={label} onClick={() => { navigate(label); setMobileMoreOpen(false); }} className={activeNav === label ? "active" : ""}><Icon size={19} /><span>{label}</span><ChevronRight size={16} /></button>)}
            </nav>
          </SheetContent>
        </Sheet>
        <Sheet open={queueOpen} onOpenChange={setQueueOpen}>
          <SheetContent className="queue-sheet" side="right">
            <SheetHeader className="queue-header">
              <SheetTitle>Play queue</SheetTitle>
              <SheetDescription>{upNext.length ? `${upNext.length} ${upNext.length === 1 ? "song" : "songs"} waiting` : "Add songs or keep autoplay on."}</SheetDescription>
            </SheetHeader>
            <div className="queue-current">
              <Image src={artworkUrl(current.cover)} alt="" width={72} height={72} unoptimized />
              <div><span>Now playing</span><strong>{current.title}</strong><small>{current.artist}</small></div>
              {playing ? <span className="playing-bars"><i /><i /><i /></span> : <Play size={18} fill="currentColor" />}
            </div>
            <div className="queue-content">
              {previousSessionTracks.length > 0 && <><div className="queue-section-heading history-heading"><div><span>Previously played</span><small>Return to any song from this session</small></div><Clock3 size={17} /></div><div className="queue-list history-list">{previousSessionTracks.map(({ track, index }, position) => <article className="queue-row" key={`queue-history-${index}-${track.videoId}`}><button className="queue-track" onClick={() => { jumpToHistory(track, index); setQueueOpen(false); }}><span>{String(position + 1).padStart(2, "0")}</span><Image src={artworkUrl(track.cover)} alt="" width={48} height={48} unoptimized /><span><strong>{track.title}</strong><small>{track.artist}</small></span></button></article>)}</div></>}
              <div className="queue-section-heading"><div><span>Next in queue</span><small>Use arrows to reorder</small></div>{upNext.length > 0 && <button onClick={() => commitUpNext([])}><Trash2 size={15} /> Clear</button>}</div>
              {upNext.length === 0 && <div className="queue-empty"><ListMusic /><strong>Your queue is empty</strong><span>Use a song menu and choose Play next or Add to queue.</span></div>}
              <div className="queue-list">
                {upNext.map((track, index) => <article className="queue-row" key={track.videoId}>
                  <button className="queue-track" onClick={() => playFromQueue(track)}><span>{String(index + 1).padStart(2, "0")}</span><Image src={artworkUrl(track.cover)} alt="" width={48} height={48} unoptimized /><span><strong>{track.title}</strong><small>{track.artist}</small></span></button>
                  <div className="queue-actions"><button disabled={index === 0} onClick={() => moveInQueue(index, -1)} aria-label={`Move ${track.title} up`}><ArrowUp /></button><button disabled={index === upNext.length - 1} onClick={() => moveInQueue(index, 1)} aria-label={`Move ${track.title} down`}><ArrowDown /></button><button onClick={() => removeFromQueue(track.videoId)} aria-label={`Remove ${track.title} from queue`}><X /></button></div>
                </article>)}
              </div>
              <div className="queue-section-heading autoplay-heading"><div><span>Autoplay</span><small>Based on what you are listening to</small></div><ListMusic size={17} /></div>
              <div className="autoplay-list">
                {autoplayTracks.map((track) => <article className="autoplay-row" key={track.videoId}><button onClick={() => playFromAutoplay(track)}><Image src={artworkUrl(track.cover)} alt="" width={44} height={44} unoptimized /><span><strong>{track.title}</strong><small>{track.artist}</small></span></button><button onClick={() => addToQueue(track)} aria-label={`Add ${track.title} to queue`}><Plus /></button></article>)}
              </div>
            </div>
          </SheetContent>
        </Sheet>
        <Dialog open={profileOpen} onOpenChange={setProfileOpen}>
          <DialogContent className="profile-dialog profile-dialog-redesigned max-w-md" style={{ "--profile-accent": profileAccent } as React.CSSProperties}>
            <div className="profile-layout">
              <section className="profile-identity">
                <div className="profile-identity-art"><Image src={viewerAvatar || artworkUrl(current.cover, 480)} alt="" width={240} height={240} unoptimized /><span>{viewerInitials}</span></div>
                <div className="profile-identity-copy"><small>{profileName ? "Listening as" : "Create your listener"}</small><h2>{viewerName}</h2><p>{topArtist}{tasteSeeds[1] ? `, ${tasteSeeds[1]}` : ""} and more shape your home.</p></div>
                <div className="profile-stats-line"><span><strong>{likedTracks.length}</strong> liked</span><i /><span><strong>{listeningHistory.length}</strong> played</span></div>
              </section>
              <section className="profile-editor">
                <DialogHeader>
                  <DialogTitle>Your listening identity</DialogTitle>
                  <DialogDescription>{googleEmail ? `Google · ${googleEmail}` : profileEmail || viewer?.email || "Stored privately on this device"}</DialogDescription>
                </DialogHeader>
                <section className="listener-manager" aria-label="Listener profiles">
                  <div className="listener-manager-heading"><div><strong>{googleEmail ? "Google family" : "People on this device"}</strong><span>{googleEmail ? "Up to seven listeners can sync across devices. Every person keeps a separate library." : listenerProfiles.length >= 7 ? "Seven local profiles fit on this device. Connect Google to sync a family across devices." : "Each listener has a separate library. Connect Google to carry selected profiles across devices."}</span></div><small>{googleEmail ? listenerProfiles.filter((listener) => listener.familySynced).length + " / 7 synced" : listenerProfiles.length + " / 7"}</small></div>
                  <div className="listener-profile-list">
                    {listenerProfiles.map((listener) => {
                      const isActiveListener = listener.id === readSelectedListenerProfileId();
                      return <div className="listener-profile-item" key={listener.id}>
                        <div className={googleEmail && !listener.familySynced ? "listener-profile-controls has-family-sync" : "listener-profile-controls"}>
                          <button className={isActiveListener ? "listener-profile-row active" : "listener-profile-row"} onClick={() => !isActiveListener && activateListenerProfile(listener.id)} aria-current={isActiveListener ? "true" : undefined}>
                            <span className="listener-profile-avatar" style={{ "--profile-accent": isActiveListener ? profileAccent : "#805475" } as React.CSSProperties}>{listener.avatarDataUrl ? <Image src={listener.avatarDataUrl} alt="" width={38} height={38} unoptimized /> : listener.name.slice(0, 2).toUpperCase()}</span>
                            <span><strong>{listener.name}</strong><small>{isActiveListener ? "Currently listening" : listener.familySynced ? "Google family · synced" : googleEmail ? "This device · not synced" : "Switch profile"}</small></span>
                            {isActiveListener ? <Check size={16} /> : <ChevronRight size={16} />}
                          </button>
                          {googleEmail && !listener.familySynced && <button className="listener-profile-sync" type="button" disabled={familySyncBusyId !== null} title={"Add " + listener.name + " to your Google family"} aria-label={"Sync " + listener.name + " with Google"} onClick={() => void syncProfileWithGoogleFamily(listener)}>{familySyncBusyId === listener.id ? <span className="listener-sync-spinner" /> : <UploadCloud size={15} />}</button>}
                          <button className="listener-profile-delete" type="button" disabled={listenerProfiles.length <= 1 || profileDeleteBusy} title={listenerProfiles.length <= 1 ? "Keep at least one listener" : `Delete ${listener.name}`} aria-label={`Delete ${listener.name}`} onClick={() => setProfileDeleteCandidate(listener.id)}><Trash2 size={15} /></button>
                        </div>
                        {profileDeleteCandidate === listener.id && <div className="listener-profile-confirm" role="group" aria-label={`Confirm deleting ${listener.name}`}>
                          <p>Delete {listener.name} and their likes, playlists, and history?</p>
                          <button type="button" disabled={profileDeleteBusy} onClick={() => void deleteProfile(listener.id).catch((error: unknown) => setIdentityNotice(error instanceof Error ? error.message : "Could not delete this profile."))}>{profileDeleteBusy ? "Deleting…" : "Delete profile"}</button>
                          <button type="button" disabled={profileDeleteBusy} onClick={() => setProfileDeleteCandidate(null)}>Cancel</button>
                        </div>}
                      </div>;
                    })}
                    {!listenerProfiles.length && <p className="listener-manager-empty">Save your name to create the first listener profile.</p>}
                  </div>
                  <form className="listener-add-form" onSubmit={async (event) => {
                    event.preventDefault();
                    const name = newListenerName.trim();
                    if (!name || listenerProfileLimitReached) return;
                    if (listenerProfiles.length >= 7 && !backendReady) {
                      setIdentityNotice("Reconnect to the server before adding profiles beyond the seven-profile network limit.");
                      return;
                    }
                    let verifiedGoogleProfile: Awaited<ReturnType<typeof signInWithGoogle>> | null = null;
                    if (listenerProfiles.length >= 7) {
                      if (!googleConfigured) {
                        setIdentityNotice("Connect a Google account with a valid web Client ID before adding more than seven profiles.");
                        return;
                      }
                      setIdentityNotice("Confirming the connected Google account…");
                      try {
                        verifiedGoogleProfile = await signInWithGoogle();
                        if (googleEmail && verifiedGoogleProfile.email.toLowerCase() !== googleEmail.toLowerCase()) {
                          setIdentityNotice("Use the same Google account connected to this listener profile.");
                          return;
                        }
                        googleAccessTokenRef.current = verifiedGoogleProfile.accessToken;
                      } catch (error) {
                        setIdentityNotice(googleSignInErrorMessage(error));
                        return;
                      }
                    }
                    const profile = createListenerProfile(name, false);
                    if (verifiedGoogleProfile?.picture) {
                      saveListenerProfile({ ...profile, avatarDataUrl: verifiedGoogleProfile.picture });
                      profile.avatarDataUrl = verifiedGoogleProfile.picture;
                    }
                    const linkedIdentity = verifiedGoogleProfile
                      ? { ...readListenerIdentity(profile.id), name: profile.name, email: verifiedGoogleProfile.email, avatarDataUrl: verifiedGoogleProfile.picture || "", googleEmail: verifiedGoogleProfile.email, googleName: verifiedGoogleProfile.name, createdAt: profile.createdAt }
                      : null;
                    if (linkedIdentity) writeListenerIdentity(linkedIdentity, profile.id);
                    localStorage.setItem(`luma-profile:${profile.id}`, JSON.stringify({
                      profileName: profile.name,
                      profileAccent: profileColors[0],
                      darkMode,
                      ...(verifiedGoogleProfile ? { profileEmail: verifiedGoogleProfile.email, profileAvatar: verifiedGoogleProfile.picture, googleEmail: verifiedGoogleProfile.email, googleName: verifiedGoogleProfile.name } : {}),
                    }));
                    if (backendReady) {
                      try {
                        await saveListenerProfileRemote(profile, verifiedGoogleProfile?.accessToken, Boolean(googleEmail));
                        markListenerProfileSynced(profile.id);
                        if (googleEmail) {
                          const remoteProfiles = await fetchListenerProfiles();
                          replaceListenerProfiles([...readListenerProfiles(), ...remoteProfiles]);
                        }
                      } catch (error) {
                        if (error instanceof ListenerProfileRequestError && (error.status === 401 || error.status === 409)) {
                          removeListenerProfileLocal(profile.id);
                          setListenerProfiles(readListenerProfiles());
                          setIdentityNotice(error.message);
                          return;
                        }
                        setIdentityNotice("Listener added here. It will sync when the server is available.");
                      }
                    }
                    setListenerProfiles(readListenerProfiles());
                    activateListenerProfile(profile.id);
                  }}>
                    <input aria-label="New listener name" value={newListenerName} maxLength={60} onChange={(event) => setNewListenerName(event.target.value)} placeholder="Add a person" />
                    <Button type="submit" variant="secondary" size="sm" disabled={!newListenerName.trim() || listenerProfileLimitReached}><Plus size={15} /> Add listener</Button>
                  </form>
                </section>
                <input ref={avatarInputRef} className="profile-avatar-input" type="file" accept="image/*" onChange={(event) => void chooseProfileAvatar(event)} />
                <div className="profile-photo-row"><div><strong>Profile photo</strong><span>{viewerAvatar ? "Compressed before saving · syncs with your library" : "Images are compressed on this device before saving"}</span></div><div><Button variant="secondary" size="sm" onClick={() => avatarInputRef.current?.click()}><Camera size={15} /> {viewerAvatar ? "Change" : "Add photo"}</Button>{viewerAvatar && <button className="profile-text-button" onClick={() => { setProfileAvatar(""); setIdentityNotice("Photo removed. Save changes to keep it."); }}>Remove</button>}</div></div>
                <label className="profile-name-field"><span>Display name</span><input value={profileDraft} maxLength={60} onChange={(event) => setProfileDraft(event.target.value)} placeholder="How should we call you?" /></label>
                <div className="profile-accent-field"><span>Profile color</span><div>{profileColors.map((color) => <button key={color} style={{ backgroundColor: color }} className={profileAccent === color ? "active" : ""} onClick={() => setProfileAccent(color)} aria-pressed={profileAccent === color} aria-label={`Use ${color} as profile color`}>{profileAccent === color && <Check size={15} />}</button>)}</div></div>
                <div className="profile-taste"><span>Your sound</span><div>{signatureArtists.map((artist) => <button key={artist} onClick={() => { openArtist(artist); setProfileOpen(false); }}>{artist}</button>)}{signatureArtists.length === 0 && <p>Your top artists will show up after you listen for a while.</p>}</div></div>
                <div className="profile-most-played"><span>Most played</span>{mostPlayedTracks.length ? <div>{mostPlayedTracks.map(({ track, plays }) => <button key={track.videoId} onClick={() => { selectTrack(track); setProfileOpen(false); }}><Image src={artworkUrl(track.cover)} alt="" width={34} height={34} unoptimized /><span><strong>{track.title}</strong><small>{plays} {plays === 1 ? "play" : "plays"}</small></span></button>)}</div> : <p>Your most-played songs will appear here.</p>}</div>
                <div className={googleConfigured || googleEmail ? "profile-google" : "profile-google is-unavailable"}><div><strong>{googleEmail ? "Google connected" : googleConfigured ? "Connect Google" : "Google needs setup"}</strong><span>{googleEmail ? googleEmail : googleConfigured ? "Use your Google name and photo here." : "A valid Google web Client ID is required before an account can connect."}</span>{!googleConfigured && <a className="profile-setup-link" href="https://developers.google.com/identity/gsi/web/guides/get-google-api-clientid" target="_blank" rel="noreferrer">Create a Client ID</a>}</div><Button variant="secondary" size="sm" disabled={!googleConfigured} title={googleConfigured ? "Connect Google" : "Google Client ID is not configured"} onClick={() => void connectGoogleProfile()}>{googleEmail ? "Reconnect" : googleConfigured ? "Connect" : "Unavailable"}</Button></div>
                <div className="profile-status"><span className={backendReady ? "service-dot online" : "service-dot"} />{backendReady ? "Local audio service connected" : "Local audio service offline"}</div>
                {identityNotice && <p className="profile-notice" role="status">{identityNotice}</p>}
                <div className="profile-actions"><Button onClick={saveListeningIdentity}>Save changes</Button><Button variant="secondary" onClick={() => { navigate("Favorite Songs"); setProfileOpen(false); }}>Open library</Button>{viewer && <a href="/signout-with-chatgpt?return_to=/" target="_top">Sign out</a>}</div>
              </section>
            </div>
          </DialogContent>
        </Dialog>
        <Dialog open={settingsOpen} onOpenChange={setSettingsOpen}>
          <DialogContent className={`w-[calc(100%-2rem)] max-w-sm rounded-[6px] border p-5 shadow-none ${darkMode ? "border-zinc-800 bg-zinc-950 text-zinc-200" : "border-zinc-300 bg-white text-zinc-900"}`}>
            <DialogHeader className="text-left">
              <DialogTitle className="tracking-tight">Settings</DialogTitle>
              <DialogDescription className={darkMode ? "text-zinc-400" : "text-zinc-600"}>Playback and account preferences for this device.</DialogDescription>
            </DialogHeader>
            <div className={`flex items-center justify-between gap-4 border-y py-3 ${darkMode ? "border-zinc-800" : "border-zinc-200"}`}>
              <div>
                <strong className="block text-xs font-medium">Appearance</strong>
                <span className={`mt-1 block text-xs ${darkMode ? "text-zinc-500" : "text-zinc-600"}`}>{darkMode ? "Dark theme" : "Light theme"} · saved to this profile</span>
              </div>
              <button
                type="button"
                role="switch"
                aria-checked={darkMode}
                aria-label="Use dark theme"
                onClick={() => setDarkMode((enabled) => !enabled)}
                className={`relative h-6 w-11 shrink-0 rounded-full border transition-colors focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 ${darkMode ? "border-zinc-600 bg-zinc-700 focus-visible:outline-zinc-400" : "border-zinc-300 bg-zinc-200 focus-visible:outline-zinc-500"}`}
              >
                <span className={`absolute top-[3px] h-4 w-4 rounded-full transition-transform ${darkMode ? "translate-x-[22px] bg-white" : "translate-x-[3px] bg-zinc-700"}`} />
              </button>
            </div>
            <section className={`grid gap-2 rounded-md border p-3 ${darkMode ? "border-zinc-800 bg-zinc-900/50" : "border-zinc-200 bg-zinc-50"}`} aria-labelledby="data-privacy-title">
              <h3 id="data-privacy-title" className="text-xs font-semibold">Your data</h3>
              <p className={`text-xs leading-relaxed ${darkMode ? "text-zinc-400" : "text-zinc-600"}`}>
                Likes, playlists and listening history belong to this listener profile. Google can restore linked profiles on another device; Luma stores synced profiles on its server and records the registration IP for profile limits. Published playlists are visible to people who can access that server. Local audio files stay in this browser.
              </p>
            </section>
          </DialogContent>
        </Dialog>
        <Dialog open={playlistOpen} onOpenChange={(open) => { setPlaylistOpen(open); if (!open) { setPlaylistEditorId(null); setPlaylistPendingTrack(null); setPlaylistEditorError(""); } }}>
          <DialogContent className={`playlist-dialog playlist-editor-dialog${darkMode ? " is-dark" : ""}`}>
            <DialogHeader className="playlist-editor-heading"><div className="playlist-dialog-icon"><ListMusic /></div><div className="playlist-editor-heading-copy"><DialogTitle>{playlistEditorId ? "Edit playlist" : "Create a playlist"}</DialogTitle><DialogDescription>Give this mix a name, a little context, and its own cover.</DialogDescription></div></DialogHeader>
            <label className="profile-name-field"><span>Playlist name</span><input value={playlistName} maxLength={60} onChange={(event) => setPlaylistName(event.target.value)} onKeyDown={(event) => { if (event.key === "Enter") createPlaylist(); }} placeholder="Late night drive" autoFocus /></label>
            <label className="playlist-description-field"><span>Description <small>Optional</small></span><textarea value={playlistDescription} maxLength={180} onChange={(event) => setPlaylistDescription(event.target.value)} placeholder="A few words about this mix" rows={3} /><small>{playlistDescription.length}/180</small></label>
            <div className="playlist-cover-editor"><div className="playlist-cover-preview">{playlistCoverUrl ? <Image src={playlistCoverUrl} alt="Playlist cover preview" width={104} height={104} unoptimized /> : playlistPendingTrack ? <Image src={artworkUrl(playlistPendingTrack.cover)} alt="" width={104} height={104} unoptimized /> : <ListMusic size={24} />}</div><div><strong>Playlist cover</strong><span>Use a square image saved on this device.</span><div><input hidden tabIndex={-1} aria-hidden="true" ref={playlistCoverInputRef} type="file" accept="image/*" onChange={(event) => void handlePlaylistCoverChange(event)} /><button type="button" onClick={() => playlistCoverInputRef.current?.click()}><Plus size={15} /> {playlistCoverUrl ? "Change cover" : "Choose image"}</button>{playlistCoverUrl && <button type="button" className="playlist-cover-remove" onClick={() => setPlaylistCoverUrl("")}>Remove</button>}</div></div></div>
            {playlistPendingTrack && !playlistEditorId && <p className="playlist-pending-track"><Check size={14} /> {playlistPendingTrack.title} will be added when you create this playlist.</p>}
            {playlistEditorError && <p className="playlist-editor-error" role="alert">{playlistEditorError}</p>}
            <div className="playlist-editor-actions"><button type="button" onClick={() => setPlaylistOpen(false)}>Cancel</button><button type="button" onClick={createPlaylist} disabled={!playlistName.trim()}>{playlistEditorId ? "Save changes" : <><Plus size={16} /> Create playlist</>}</button></div>
          </DialogContent>
        </Dialog>
        {installHint && <div className="install-hint" role="status">On Android, open your browser menu and choose <strong>Add to Home screen</strong>.</div>}
      </div>
    </TooltipProvider>}
    <SplashScreen visible={!startupResolved} status={startupStatus} />
    </>
  );
}
