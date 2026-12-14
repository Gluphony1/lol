"use client";

import { createPlaybackClock, PlaybackTimeline } from "@/components/luma/playback-clock";
import { useRouter } from "next/navigation";
import dynamic from "next/dynamic";
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { motion, useReducedMotion } from "motion/react";
import {
  Album,
  AudioLines,
  ArrowDown,
  ArrowUp,
  BookmarkPlus,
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
  GripVertical,
  ListMusic,
  Maximize2,
  MessageSquareText,
  Mic2,
  Moon,
  MoreHorizontal,
  Pause,
  Play,
  Plus,
  Radio,
  Repeat2,
  Search,
  Share2,
  Shuffle,
  SlidersHorizontal,
  SkipBack,
  SkipForward,
  Sun,
  Trash2,
  UploadCloud,
  UserRound,
  UsersRound,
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
  DialogClose,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import { AlertDialog, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle } from "@/components/ui/alert-dialog";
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
import { audioTrackActionUrl, localAudioApi, streamUrl } from "@/features/music/data/luma-api";
import { fetchMatchedLyrics } from "@/features/music/data/lyrics";
import { deleteListenerProfileRemote, fetchGoogleSession, fetchListenerProfiles, isGoogleSessionExpired, ListenerProfileRequestError, saveListenerProfileRemote } from "@/features/music/data/listener-profiles";
import { fetchPublicPlaylists, PublicPlaylistRequestError, publishPlaylist as publishPlaylistRemote, unpublishPlaylist as unpublishPlaylistRemote } from "@/features/music/data/public-playlists";
import { AlbumGrid } from "@/features/music/ui/album-grid";
import { AlbumCard } from "@/features/music/ui/album-card";
import { MediaLoadingSkeleton } from "@/features/music/ui/media-loading-skeleton";
import { ProfileSelectionScreen } from "@/components/luma/profile-selection-screen";
import { BrandMark, getAccentInkColor } from "@/components/luma/brand-mark";
import { ListenerAvatar } from "@/components/luma/listener-avatar";
import { isProfileAvatarToken, profileAvatarId } from "@/components/luma/profile-avatar";
import { ProfileMascotIllustration } from "@/components/luma/profile-mascot-illustration";
import { PlaylistPicker } from "@/components/luma/playlist-picker";
import { TrackArtwork } from "@/components/luma/track-artwork";
import { syncPlaybackSpectrumPlayback } from "@/components/luma/playback-audio-spectrum";
import { FrequencyVisualizerOverlay, MiniSpectrum, RadialVisualizerBars, createVisualizerProfiles, type VisualizerGain, type VisualizerMode, VISUALIZER_MODES } from "@/components/luma/frequency-visualizer";
import { getBandColor } from "@/features/music/lib/visualizer";
import { HapticButton } from "@/components/luma/haptic-button";
import { checkReportInboxAccess, listMyReportUpdates, listUserReports, markMyReportUpdatesRead, type UserReport, type UserReportUpdate } from "@/features/music/data/user-reports";
import { fetchMaintenanceState, saveMaintenanceState, type LumaMaintenanceState } from "@/features/music/data/system-status";
import { SplashScreen } from "@/components/luma/splash-screen";

const CommunityPlaylistsView = dynamic(
  () => import("@/components/luma/community-playlists-view").then((module) => module.CommunityPlaylistsView),
  { ssr: false },
);
const PublicListenerProfileView = dynamic(
  () => import("@/components/luma/public-listener-profile-view").then((module) => module.PublicListenerProfileView),
  { ssr: false },
);
const NowPlayingView = dynamic(
  () => import("@/components/luma/now-playing-view").then((module) => module.NowPlayingView),
  { ssr: false },
);
const PlaylistStudioView = dynamic(
  () => import("@/components/luma/playlist-studio-view").then((module) => module.PlaylistStudioView),
  { ssr: false },
);
const ProfileView = dynamic(
  () => import("@/components/luma/profile-view").then((module) => module.ProfileView),
  { ssr: false },
);
const PlaylistImportDialog = dynamic(
  () => import("@/components/luma/playlist-import-dialog").then((module) => module.PlaylistImportDialog),
  { ssr: false },
);
const ReportCenterDialog = dynamic(
  () => import("@/components/luma/report-center-dialog").then((module) => module.ReportCenterDialog),
  { ssr: false },
);
import { Toaster } from "@/components/ui/sonner";
import { toast } from "sonner";
import { legacySeedTrackIds, profileColors, resultColors, seedTracks } from "@/features/music/data/seed-tracks";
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
import { shouldPublishOfflineProgress } from "@/features/music/offline/offline-progress";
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
  clearActiveListenerSession,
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
  restoreAuthenticatedGoogleProfileIds,
  replaceListenerProfiles,
  hasActiveListenerSession,
  writeListenerIdentity,
  LISTENER_ID_KEY,
  LISTENER_PROFILES_KEY,
  LISTENER_SESSION_KEY,
  SYNC_BRAND_ACCENT_KEY,
} from "@/features/music/lib/listener-identity";
import { StudioSidebar } from "@/components/luma/studio/studio-sidebar";
import { StudioTopBar } from "@/components/luma/studio/studio-topbar";
import { StudioBrowseView } from "@/components/luma/studio/studio-browse-view";
import {
  StudioAlbumDetailView,
  StudioAlbumsView,
  StudioArtistDetailView,
  StudioArtistsView,
  StudioCollectionView,
  StudioRadioView,
  StudioSearchResultsView,
  StudioSongsView,
  type TrackRowCallbacks,
} from "@/components/luma/studio/studio-catalog-views";
import { StudioPlayerBar } from "@/components/luma/studio/studio-player-bar";
import { StudioMobileNavigation } from "@/components/luma/studio/studio-mobile-navigation";
import { StudioFounderView } from "@/components/luma/studio/studio-founder-view";
import { IosInstallDialog } from "@/components/luma/studio/ios-install-dialog";
import { googleSignInAvailable, googleSignInErrorMessage, preloadGoogleSignIn, signInWithGoogle } from "@/features/music/lib/google-sign-in";
import { editPlaylistTracks, incrementDevicePlay, mergeSavedProfiles, normalizeListeningHistory } from "@/features/music/lib/profile-merge";
import { advancePlaybackHistory, canAdvancePlayback, collectionContinuation, orderAutoplaySuggestions, recordPlayback, resolvePlaybackQueueMode, shuffleCollectionTracks, upcomingPlayback } from "@/features/music/lib/playback-sequence";
import { playbackRecoveryMessage } from "@/features/music/lib/playback-recovery-message";
import { buildAppRouteUrl, parseAppRouteUrl, type AppRoute, type AppView } from "@/features/music/lib/app-route";
import type { ImportedPlaylist } from "@/features/music/data/playlist-import";
import { readLocalAudioFiles, saveLocalAudioFiles, type LocalAudioRecord } from "@/features/music/local-files/local-audio-library";
import {
  artworkUrl,
  createUiId,
  discoveryScore,
  mapApiTracks,
  normalizeTrackAudioMetadata,
  normalizeSavedTrack,
  trackRecordingKey,
  uniqueRecordingTracks,
} from "@/features/music/lib/track-utils";

function reportUpdateMessage(update: UserReportUpdate) {
  if (update.type === "claimed") return "A Luma maintainer picked up your report.";
  if (update.type === "released") return "Your report is back in the review queue.";
  if (update.type === "updated") return "A maintainer updated your report.";
  const statusNames: Record<UserReportUpdate["status"], string> = {
    new: "New",
    reviewing: "Reviewing",
    accepted: "Accepted",
    duplicate: "Duplicate",
    rejected: "Rejected",
    resolved: "Resolved",
  };
  return `Your report is now ${statusNames[update.status]}.`;
}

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

type DashboardMix = {
  id: "forgotten" | "most-played" | "discovery";
  title: string;
  eyebrow: string;
  description: string;
  tracks: Track[];
  accent: "lime" | "amber" | "violet";
};

const localRotationDate = () => {
  const now = new Date();
  return `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, "0")}-${String(now.getDate()).padStart(2, "0")}`;
};

const rotatingWindow = (tracks: Track[], rotationDate: string, mixId: DashboardMix["id"], size = 12) => {
  if (!tracks.length) return tracks;
  if (rotationDate === "initial") return tracks.slice(0, size);
  const dateOrdinal = Math.floor(Date.parse(`${rotationDate}T00:00:00Z`) / 86_400_000);
  const mixOffset = [...mixId].reduce((sum, character) => sum + character.charCodeAt(0), 0);
  const start = (dateOrdinal + mixOffset) % tracks.length;
  return Array.from({ length: Math.min(size, tracks.length) }, (_, index) => tracks[(start + index) % tracks.length]);
};

type RemoteSearchPayload = {
  tracks?: ApiTrack[];
  artists?: SearchEntity[];
  albums?: SearchEntity[];
  hasMore?: { tracks?: boolean; artists?: boolean; albums?: boolean };
  error?: string;
};

type SearchCategory = "all" | "songs" | "artists" | "albums";
type AlbumReturnContext = { activeNav: string; query: string; searchCategory: SearchCategory; scrollTop: number; fromPlayer: boolean };
type PlaybackReturnContext = {
  activeNav: string;
  songsCollection: "for-you" | "recent" | "liked";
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
  communityPlaylistId: string | null;
  communityQuery: string;
  publicProfileId: string | null;
  playlistAddMode: boolean;
  playlistTrackQuery: string;
  playlistTrackFilter: "all" | "liked" | "downloaded";
};

type PlaybackNavigationState = {
  lumaPlaybackSource?: string;
  lumaPlaybackPlayer?: string;
  lumaPlaybackSourcePosition?: Pick<PlaybackReturnContext, "scrollTop" | "searchCategory" | "searchPage">;
};

function playbackSourceRoute(context: PlaybackReturnContext): AppRoute {
  return {
    view: context.selectedAlbum ? "Albums" : context.selectedArtist ? "Artists" : context.activeNav as AppView,
    query: context.query.trim() || undefined,
    albumId: context.selectedAlbum?.id,
    albumTitle: context.selectedAlbum?.title,
    albumArtist: context.selectedAlbum?.artist,
    albumCover: context.selectedAlbum?.cover,
    artistId: context.selectedArtistId || undefined,
    artistName: context.selectedArtist || undefined,
    playlistId: (context.activeNav === "Community playlists" ? context.communityPlaylistId : context.selectedPlaylistId) || undefined,
    publicProfileId: context.activeNav === "Listener profile" ? context.publicProfileId || undefined : undefined,
    songsCollection: context.activeNav === "Songs" ? context.songsCollection : undefined,
  };
}

const tracks = seedTracks;
const profileMascots = [
  { id: "fox", label: "Fox" },
  { id: "bear", label: "Bear" },
  { id: "panda", label: "Panda" },
  { id: "frog", label: "Frog" },
  { id: "cat", label: "Cat" },
  { id: "rabbit", label: "Rabbit" },
  { id: "penguin", label: "Penguin" },
] as const;
const AUTOPLAY_BATCH_SIZE = 7;
const AUTOPLAY_SEQUENCE_LIMIT = 60;
const DJ_MIX_CROSSFADE_SECONDS = 5;
const PLAYBACK_START_TIMEOUT_MS = 30_000;
const PLAYBACK_SOURCE_REFRESH_TIMEOUT_MS = 45_000;
const TRACK_PREPARE_TIMEOUT_MS = 30_000;
const RELEASE_VERSION = "2026.11.09";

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
const PUBLISHED_PLAYLIST_CONFLICTS_PREFIX = "luma:published-playlist-conflicts:v1:";
const publishedPlaylistConflictStorageKey = (profileId: string) => `${PUBLISHED_PLAYLIST_CONFLICTS_PREFIX}${profileId}`;
function readPublishedPlaylistConflicts(profileId: string) {
  if (typeof window === "undefined") return new Set<string>();
  try {
    const stored = JSON.parse(window.localStorage.getItem(publishedPlaylistConflictStorageKey(profileId)) || "[]") as unknown;
    return new Set(Array.isArray(stored) ? stored.filter((id): id is string => typeof id === "string") : []);
  } catch {
    return new Set<string>();
  }
}
function rememberPublishedPlaylistConflict(profileId: string, playlistId: string) {
  const conflicts = readPublishedPlaylistConflicts(profileId);
  conflicts.add(playlistId);
  try { window.localStorage.setItem(publishedPlaylistConflictStorageKey(profileId), JSON.stringify([...conflicts].slice(-200))); } catch { /* The in-memory sync loop will still stop retrying until reload. */ }
}
function forgetPublishedPlaylistConflict(profileId: string, playlistId: string) {
  const conflicts = readPublishedPlaylistConflicts(profileId);
  if (!conflicts.delete(playlistId)) return;
  try { window.localStorage.setItem(publishedPlaylistConflictStorageKey(profileId), JSON.stringify([...conflicts])); } catch { /* The remote playlist action still proceeds. */ }
}
const isPublishedPlaylistConflict = (error: unknown) => error instanceof Error && /playlist ID is already published by another listener/i.test(error.message);

const communityNotificationKey = (item: import("@/features/music/domain/models").PublicPlaylistSummary) => `${item.id}:${item.publishedAt}`;
const maintenanceNotificationKey = (notice: { enabled: boolean; updatedAt: string }) => `${notice.updatedAt}:${notice.enabled ? "active" : "complete"}`;
const PENDING_LIBRARY_SYNC_PREFIX = "luma-pending-library-sync-v1:";
const LIBRARY_SYNC_DEBOUNCE_MS = 750;
const LIBRARY_SYNC_TIMEOUT_MS = 12_000;
const librarySyncFingerprint = (profile: SavedProfile) => JSON.stringify({
  liked: profile.liked || [],
  removedLikedIds: profile.removedLikedIds || [],
  likedChanges: profile.likedChanges || {},
  likedTracks: profile.likedTracks || [],
  current: profile.current || null,
  listeningHistory: profile.listeningHistory || [],
  playbackHistory: profile.playbackHistory || [],
  historyCursor: profile.historyCursor ?? 0,
  playlists: profile.playlists || [],
  removedPlaylistIds: profile.removedPlaylistIds || [],
  profileName: profile.profileName || "",
  profileEmail: profile.profileEmail || "",
  profileAvatar: profile.profileAvatar || "",
  publicProfileEnabled: profile.publicProfileEnabled ?? false,
  googleEmail: profile.googleEmail || "",
  googleName: profile.googleName || "",
  profileAccent: profile.profileAccent || "",
  notificationsRead: profile.notificationsRead ?? false,
  upNext: profile.upNext || [],
  manualQueueVideoIds: profile.manualQueueVideoIds || [],
  queueIsFixedSelection: profile.queueIsFixedSelection ?? false,
  queueManuallyCleared: profile.queueManuallyCleared ?? false,
});

export default function HomePage() {
  const prefersReducedMotion = useReducedMotion();
  const [activeNav, setActiveNav] = useState("Browse");
  const [songsCollection, setSongsCollection] = useState<"for-you" | "recent" | "liked">("for-you");
  const [query, setQuery] = useState("");
  const [current, setCurrent] = useState<Track>(() => ({ ...tracks[0], ...normalizeTrackAudioMetadata(tracks[0]) }));
  const [playing, setPlaying] = useState(false);
  const [liked, setLiked] = useState<string[]>([tracks[1].id]);
  const [removedLikedIds, setRemovedLikedIds] = useState<string[]>([]);
  const [likedChanges, setLikedChanges] = useState<NonNullable<SavedProfile["likedChanges"]>>({});
  const [savedLikedTracks, setSavedLikedTracks] = useState<Track[]>([tracks[1]]);
  const [playbackClock] = useState(createPlaybackClock);
  const [volume, setVolume] = useState(68);
  const [visualizerMode, setVisualizerMode] = useState<VisualizerMode>("standard");
  const [visualizerGain, setVisualizerGain] = useState<VisualizerGain>("balanced");
  const [visualizerOpen, setVisualizerOpen] = useState(false);
  const [targetBpm, setTargetBpm] = useState(112);
  const [installPrompt, setInstallPrompt] = useState<InstallPromptEvent | null>(null);
  const [installHint, setInstallHint] = useState(false);
  const [isIosDevice, setIsIosDevice] = useState(false);
  const [isStandalonePwa, setIsStandalonePwa] = useState(false);
  const isIosDeviceRef = useRef(false);
  const [profileReady, setProfileReady] = useState(false);
  const [profileSelectionRequired, setProfileSelectionRequired] = useState(false);
  const [disconnectedGoogleProfiles, setDisconnectedGoogleProfiles] = useState<string[]>([]);
  useEffect(() => {
    let active = true;
    try {
      const saved = JSON.parse(localStorage.getItem("luma-disconnected-google-profiles") || "[]");
      if (Array.isArray(saved)) {
        const profileIds = saved.filter((id): id is string => typeof id === "string");
        queueMicrotask(() => { if (active) setDisconnectedGoogleProfiles(profileIds); });
      }
    } catch { /* A damaged list must not prevent the app from starting. */ }
    return () => { active = false; };
  }, []);
  const restoreGoogleProfilesForSession = (authenticatedProfiles: ReturnType<typeof readListenerProfiles>) => {
    let disconnected: string[] = [];
    try {
      const saved = JSON.parse(localStorage.getItem("luma-disconnected-google-profiles") || "[]");
      if (Array.isArray(saved)) disconnected = saved.filter((id): id is string => typeof id === "string");
    } catch { /* Keep the current state if local storage is malformed. */ }
    const restored = restoreAuthenticatedGoogleProfileIds(disconnected, authenticatedProfiles);
    try { localStorage.setItem("luma-disconnected-google-profiles", JSON.stringify(restored)); } catch { /* The authenticated session still remains usable in memory. */ }
    setDisconnectedGoogleProfiles(restored);
    setListenerProfiles(readListenerProfiles().filter((profile) => !restored.includes(profile.id)));
  };
  const [startupResolved, setStartupResolved] = useState(false);
  const [startupStatus, setStartupStatus] = useState("Starting…");
  const [profileOpen, setProfileOpen] = useState(false);
  const [profileDeleteCandidate, setProfileDeleteCandidate] = useState<string | null>(null);
  const [profileDeleteBusy, setProfileDeleteBusy] = useState(false);
  const [familySyncBusyId, setFamilySyncBusyId] = useState<string | null>(null);
  const [settingsOpen, setSettingsOpen] = useState(false);
  const [reportCenterOpen, setReportCenterOpen] = useState(false);
  const [canManageReports, setCanManageReports] = useState(false);
  const [canManageMaintenance, setCanManageMaintenance] = useState(false);
  const [maintenanceMode, setMaintenanceMode] = useState<LumaMaintenanceState>({ enabled: false, message: "", updatedAt: "" });
  const [maintenanceBusy, setMaintenanceBusy] = useState(false);
  const [maintenanceMessageDraft, setMaintenanceMessageDraft] = useState("Luma is being updated. Please wait before starting another online track.");
  const [maintenanceHistory, setMaintenanceHistory] = useState<NonNullable<LumaMaintenanceState["history"]>>([]);
  const maintenanceRevisionRef = useRef("");
  const applyMaintenanceState = useCallback((status: LumaMaintenanceState) => {
    if (!status.updatedAt || status.updatedAt === maintenanceRevisionRef.current) return;
    if (Date.parse(status.updatedAt) < Date.parse(maintenanceRevisionRef.current)) return;
    maintenanceRevisionRef.current = status.updatedAt;
    setMaintenanceMode(status);
    setMaintenanceHistory(status.history?.length ? status.history : [
      { id: maintenanceNotificationKey(status), enabled: status.enabled, message: status.message, updatedAt: status.updatedAt },
    ]);
  }, []);
  const [maintenanceReadIds, setMaintenanceReadIds] = useState<string[]>([]);
  const [maintenanceExpandedId, setMaintenanceExpandedId] = useState("");
  const previousMaintenanceEnabledRef = useRef<boolean | null>(null);
  const announcedMaintenanceNoticeRef = useRef("");
  const [listenerProfiles, setListenerProfiles] = useState<ReturnType<typeof readListenerProfiles>>([]);
  const [profileSelectionNotice, setProfileSelectionNotice] = useState("");
  const [newListenerName, setNewListenerName] = useState("");
  const [notificationsRead, setNotificationsRead] = useState(false);
  const [communityNotifications, setCommunityNotifications] = useState<import("@/features/music/domain/models").PublicPlaylistSummary[]>([]);
  const [communityNotificationReadKeys, setCommunityNotificationReadKeys] = useState<string[]>([]);
  const communityReadKeysRef = useRef<Set<string>>(new Set());
  const seenCommunityNotificationsRef = useRef<Set<string>>(new Set());
  const [ticketNotificationView, setTicketNotificationView] = useState<{ email: string; reports: UserReport[] }>({ email: "", reports: [] });
  const ticketNotificationStateRef = useRef<{ email: string; storageKey: string; knownIds: Set<string>; unreadIds: Set<string> } | null>(null);
  const ticketNotificationPollInFlightRef = useRef(false);
  const [reporterUpdateView, setReporterUpdateView] = useState<{ profileId: string; updates: UserReportUpdate[] }>({ profileId: "", updates: [] });
  const [releaseNotesOpen, setReleaseNotesOpen] = useState(false);
  const [releaseNoticeRead, setReleaseNoticeRead] = useState(true);
  const [profileName, setProfileName] = useState("");
  const [profileDraft, setProfileDraft] = useState("");
  const [profileEmail, setProfileEmail] = useState("");
  const [profileAvatar, setProfileAvatar] = useState("");
  const [publicProfileEnabled, setPublicProfileEnabled] = useState(false);
  const [googleEmail, setGoogleEmail] = useState("");
  const [googleSessionEmail, setGoogleSessionEmail] = useState("");
  const [googleReconnectBusy, setGoogleReconnectBusy] = useState(false);
  const googleReconnectInFlightRef = useRef(false);
  const googleSessionRevisionRef = useRef(0);
  const [isFounder, setIsFounder] = useState(false);
  const [entitlementResolved, setEntitlementResolved] = useState(false);
  const [googleSessionExpired, setGoogleSessionExpired] = useState(false);
  const [googleSyncNoticeRead, setGoogleSyncNoticeRead] = useState(false);
  const googleSessionExpiredToastRef = useRef(false);
  const markGoogleSessionExpired = useCallback(() => {
    setGoogleSessionExpired(true);
    if (googleSessionExpiredToastRef.current) return;
    googleSessionExpiredToastRef.current = true;
    toast.warning("Google session expired", {
      id: "luma-google-session-expired",
      description: "Reconnect Google in Settings to resume library sync.",
      duration: 8_000,
    });
  }, []);
  const clearGoogleSessionExpired = useCallback(() => {
    googleSessionExpiredToastRef.current = false;
    setGoogleSessionExpired(false);
    toast.dismiss("luma-google-session-expired");
  }, []);
  const [librarySyncPending, setLibrarySyncPending] = useState(false);
  const ticketNotifications = canManageReports && ticketNotificationView.email === googleSessionEmail.trim().toLowerCase()
    ? ticketNotificationView.reports
    : [];
  const reporterProfileId = readSelectedListenerProfileId() || "";
  const reporterUpdates = reporterUpdateView.profileId === reporterProfileId ? reporterUpdateView.updates : [];
  const router = useRouter();
  const googleAccessTokenRef = useRef("");
  useEffect(() => {
    if (!profileReady) return;
    let active = true;
    void checkReportInboxAccess()
      .then((access) => {
        if (!active) return;
        setCanManageReports(access.canManageReports);
        setCanManageMaintenance(access.canManageMaintenance);
      })
      .catch(() => { if (active) { setCanManageReports(false); setCanManageMaintenance(false); } });
    return () => { active = false; };
  }, [googleEmail, googleSessionEmail, profileReady]);
  useEffect(() => {
    if (!profileReady || !reporterProfileId || typeof window === "undefined") return;
    let active = true;
    let initialized = false;
    let inFlight = false;
    const seenIds = new Set<string>();
    const poll = async () => {
      if (!active || inFlight) return;
      inFlight = true;
      try {
        const result = await listMyReportUpdates(reporterProfileId);
        if (!active) return;
        const fresh = initialized
          ? result.updates.filter((update) => !seenIds.has(update.id) && !update.readAt)
          : [];
        result.updates.forEach((update) => seenIds.add(update.id));
        initialized = true;
        setReporterUpdateView({ profileId: reporterProfileId, updates: result.updates });
        fresh.slice(0, 3).forEach((update) => {
          toast.info("Your report was updated", {
            id: `luma-reporter-update-${update.id}`,
            description: `${update.title} · ${reportUpdateMessage(update)}`,
            duration: 7000,
          });
        });
      } catch { /* The bell keeps its last server-confirmed updates until Luma reconnects. */ }
      finally { inFlight = false; }
    };
    void poll();
    const timer = window.setInterval(() => void poll(), 30_000);
    const refreshWhenVisible = () => { if (document.visibilityState === "visible") void poll(); };
    window.addEventListener("focus", refreshWhenVisible);
    document.addEventListener("visibilitychange", refreshWhenVisible);
    return () => {
      active = false;
      window.clearInterval(timer);
      window.removeEventListener("focus", refreshWhenVisible);
      document.removeEventListener("visibilitychange", refreshWhenVisible);
    };
  }, [profileReady, reporterProfileId]);
  useEffect(() => {
    if (!profileReady || !canManageReports || !googleSessionEmail || typeof window === "undefined") {
      ticketNotificationStateRef.current = null;
      return;
    }

    const email = googleSessionEmail.trim().toLowerCase();
    const storageKey = `luma-report-notifications:${email}`;
    let saved: { knownIds?: unknown; unreadIds?: unknown } | null = null;
    try {
      const raw = window.localStorage.getItem(storageKey);
      if (raw) saved = JSON.parse(raw) as { knownIds?: unknown; unreadIds?: unknown };
    } catch { /* A fresh ticket snapshot can recover from malformed local notification state. */ }
    const state = {
      email,
      storageKey,
      knownIds: new Set(Array.isArray(saved?.knownIds) ? saved.knownIds.filter((id): id is string => typeof id === "string") : []),
      unreadIds: new Set(Array.isArray(saved?.unreadIds) ? saved.unreadIds.filter((id): id is string => typeof id === "string") : []),
    };
    ticketNotificationStateRef.current = state;
    let initialized = Boolean(saved);
    let active = true;
    let requestInFlight = false;

    const persist = () => {
      try {
        window.localStorage.setItem(storageKey, JSON.stringify({
          knownIds: [...state.knownIds].slice(-200),
          unreadIds: [...state.unreadIds].slice(-100),
        }));
      } catch { /* The in-memory alert remains available if browser storage is full or blocked. */ }
    };
    const poll = async () => {
      if (!active || requestInFlight || ticketNotificationPollInFlightRef.current) return;
      requestInFlight = true;
      ticketNotificationPollInFlightRef.current = true;
      try {
        const result = await listUserReports();
        if (!active || ticketNotificationStateRef.current !== state) return;
        const reports = result.reports;
        const cutoff = Date.now() - 24 * 60 * 60 * 1000;
        const fresh = reports.filter((report) => {
          const alreadyKnown = state.knownIds.has(report.id);
          if (alreadyKnown) return false;
          if (initialized) return true;
          const createdAt = Date.parse(report.createdAt);
          return Number.isFinite(createdAt) && createdAt >= cutoff;
        });
        reports.forEach((report) => state.knownIds.add(report.id));
        fresh.forEach((report) => state.unreadIds.add(report.id));
        initialized = true;
        persist();
        setTicketNotificationView({ email, reports: reports.filter((report) => state.unreadIds.has(report.id)) });

        if (fresh.length) {
          toast.info(fresh.length === 1 ? "New report received" : `${fresh.length} new reports received`, {
            id: "luma-ticket-notification",
            description: fresh.length === 1 ? `${fresh[0].title} · Open the report desk to review it.` : "Open the report desk to review the new tickets.",
            duration: 8000,
          });
          if (
            document.visibilityState === "hidden"
            && window.localStorage.getItem("luma-report-desk-browser-alerts") === "enabled"
            && "Notification" in window
            && Notification.permission === "granted"
          ) {
            try {
              const notification = new Notification(fresh.length === 1 ? "New Luma report" : `${fresh.length} new Luma reports`, {
                body: fresh[0].title,
                tag: `luma-ticket-${fresh[0].id}`,
              });
              notification.onclick = () => { window.open(`/reports?ticket=${encodeURIComponent(fresh[0].id)}`, "_blank", "noopener,noreferrer"); notification.close(); };
            } catch { /* The in-app notification remains available. */ }
          }
        }
      } catch { /* Keep ticket notifications quiet while the report service is unavailable. */ }
      finally {
        requestInFlight = false;
        ticketNotificationPollInFlightRef.current = false;
      }
    };

    void poll();
    const timer = window.setInterval(() => void poll(), 20_000);
    const refreshWhenVisible = () => { if (document.visibilityState === "visible") void poll(); };
    window.addEventListener("focus", refreshWhenVisible);
    document.addEventListener("visibilitychange", refreshWhenVisible);
    return () => {
      active = false;
      window.clearInterval(timer);
      window.removeEventListener("focus", refreshWhenVisible);
      document.removeEventListener("visibilitychange", refreshWhenVisible);
      if (ticketNotificationStateRef.current === state) ticketNotificationStateRef.current = null;
    };
  }, [canManageReports, googleSessionEmail, profileReady, router]);
  useEffect(() => {
    if (!profileReady || typeof window === "undefined") return;
    let active = true;
    const releaseKey = `luma-release-seen:${RELEASE_VERSION}:${readSelectedListenerProfileId() || "guest"}`;
    const isRead = localStorage.getItem(releaseKey) === "1";
    queueMicrotask(() => setReleaseNoticeRead(isRead));
    // Keep a shared track visible on first entry; the release stays in the bell.
    if (!isRead && !parseAppRouteUrl(window.location.search).trackId) {
      queueMicrotask(() => { if (active) setReleaseNotesOpen(true); });
    }
    return () => { active = false; };
  }, [profileReady]);
  useEffect(() => {
    if (!profileReady) return;
    let active = true;
    const identity = googleEmail.trim().toLocaleLowerCase() || readSelectedListenerProfileId() || "guest";
    const feedStorageKey = `luma-community-feed:${identity}`;
    const legacyStorageKey = `luma-community-seen:${identity}`;
    let known = new Set<string>();
    let feed: import("@/features/music/domain/models").PublicPlaylistSummary[] = [];
    const readKeys = new Set<string>();
    try {
      const saved = JSON.parse(localStorage.getItem(feedStorageKey) || "null") as { knownIds?: unknown; items?: unknown; readIds?: unknown } | null;
      if (saved) {
        known = new Set(Array.isArray(saved.knownIds) ? saved.knownIds.filter((id): id is string => typeof id === "string") : []);
        feed = Array.isArray(saved.items) ? saved.items as typeof feed : [];
        if (Array.isArray(saved.readIds)) saved.readIds.filter((id): id is string => typeof id === "string").forEach((id) => readKeys.add(id));
        const savedFeed = feed;
        const savedReadKeys = [...readKeys];
        queueMicrotask(() => {
          if (!active) return;
          setCommunityNotifications(savedFeed);
          setCommunityNotificationReadKeys(savedReadKeys);
        });
      } else {
        const legacy = JSON.parse(localStorage.getItem(legacyStorageKey) || "[]") as unknown;
        if (Array.isArray(legacy)) known = new Set(legacy.filter((id): id is string => typeof id === "string"));
      }
    } catch { /* A malformed browser cache is rebuilt from the next playlist snapshot. */ }
    communityReadKeysRef.current = readKeys;
    seenCommunityNotificationsRef.current = known;

    const poll = async () => {
      try {
        const items = await fetchPublicPlaylists();
        if (!active) return;
        const fresh = items.filter((item) => !known.has(communityNotificationKey(item)));
        items.forEach((item) => known.add(communityNotificationKey(item)));
        if (!feed.length && !localStorage.getItem(feedStorageKey) && !localStorage.getItem(legacyStorageKey)) {
          // Existing playlists are not retroactive announcements for a new listener.
          fresh.forEach((item) => known.add(communityNotificationKey(item)));
        } else if (fresh.length) {
          feed = [...fresh, ...feed].filter((item, index, all) => all.findIndex((candidate) => communityNotificationKey(candidate) === communityNotificationKey(item)) === index).slice(0, 80);
          setCommunityNotifications(feed);
          toast.info(fresh.length === 1 ? "New community playlist" : `${fresh.length} new community playlists`, {
            id: "luma-community-notification",
            description: fresh.length === 1 ? `${fresh[0].ownerName} published “${fresh[0].name}”.` : "Open notifications to explore the latest playlists.",
            duration: 8000,
          });
        }
        seenCommunityNotificationsRef.current = known;
        localStorage.setItem(legacyStorageKey, JSON.stringify([...known].slice(-240)));
        localStorage.setItem(feedStorageKey, JSON.stringify({ knownIds: [...known].slice(-240), items: feed, readIds: [...communityReadKeysRef.current].slice(-160) }));
      } catch { /* Existing notifications remain available if the server is offline. */ }
    };
    void poll();
    const timer = window.setInterval(() => void poll(), 60_000);
    return () => { active = false; window.clearInterval(timer); };
  }, [googleEmail, profileReady]);
  useEffect(() => {
    if (!profileReady) return;
    const controller = new AbortController();
    let refreshing = false;
    const refresh = async () => {
      if (refreshing || document.hidden) return;
      refreshing = true;
      try {
        const status = await fetchMaintenanceState(controller.signal);
        if (!controller.signal.aborted) applyMaintenanceState(status);
      } catch { /* Keep the last known state if the service temporarily drops. */ }
      finally { refreshing = false; }
    };
    void refresh();
    const timer = window.setInterval(() => void refresh(), 30_000);
    document.addEventListener("visibilitychange", refresh);
    return () => {
      controller.abort();
      window.clearInterval(timer);
      document.removeEventListener("visibilitychange", refresh);
    };
  }, [applyMaintenanceState, profileReady]);
  useEffect(() => {
    if (!profileReady || !maintenanceMode.updatedAt) return;
    if (maintenanceMode.enabled && maintenanceMode.message) {
      const message = maintenanceMode.message;
      queueMicrotask(() => setMaintenanceMessageDraft(message));
    }

    const previouslyEnabled = previousMaintenanceEnabledRef.current;
    const statusChanged = maintenanceMode.enabled
      ? previouslyEnabled !== true
      : previouslyEnabled === true;

    if (statusChanged) {
      const noticeId = maintenanceNotificationKey({
        enabled: maintenanceMode.enabled,
        updatedAt: maintenanceMode.updatedAt,
      });
      const wasRead = localStorage.getItem(`luma-maintenance-notice-read:${noticeId}`) === "1";
      setMaintenanceExpandedId("");
      if (!wasRead && announcedMaintenanceNoticeRef.current !== noticeId) {
        announcedMaintenanceNoticeRef.current = noticeId;
        toast.info(maintenanceMode.enabled ? "Maintenance in progress" : "Luma is back online", {
          description: maintenanceMode.enabled
            ? "Please wait while Luma is updated. Local and downloaded music remain available."
            : "The update is complete. Online listening and account features are available again.",
          id: "luma-maintenance-state",
          duration: 9000,
        });
      }
    }
    previousMaintenanceEnabledRef.current = maintenanceMode.enabled;
  }, [maintenanceMode.enabled, maintenanceMode.message, maintenanceMode.updatedAt, profileReady]);
  useEffect(() => {
    if (!maintenanceHistory.length || typeof window === "undefined") return;
    const readIds = maintenanceHistory.filter((notice) => localStorage.getItem(`luma-maintenance-notice-read:${notice.id || maintenanceNotificationKey(notice)}`) === "1").map((notice) => notice.id || maintenanceNotificationKey(notice));
    queueMicrotask(() => setMaintenanceReadIds(readIds));
  }, [maintenanceHistory]);
  const [identityNotice, setIdentityNotice] = useState("");
  const [profileSyncState, setProfileSyncState] = useState<"saved" | "syncing" | "synced" | "error">("saved");
  const [profileSyncMessage, setProfileSyncMessage] = useState("Saved on this device.");
  const [hapticsEnabled, setHapticsEnabled] = useState(true);
  const [profileAccent, setProfileAccent] = useState(profileColors[0]);
  const [syncBrandAccent, setSyncBrandAccent] = useState(false);
  const brandAccent = syncBrandAccent ? profileAccent : null;
  const [syncBrandAccentReady, setSyncBrandAccentReady] = useState(false);
  const [visualizerPreferencesReady, setVisualizerPreferencesReady] = useState(false);
  useEffect(() => {
    let active = true;
    const storedPreference = localStorage.getItem(SYNC_BRAND_ACCENT_KEY);
    const enabled = storedPreference === "1";
    queueMicrotask(() => {
      if (!active) return;
      setSyncBrandAccent(enabled);
      setSyncBrandAccentReady(true);
    });
    return () => { active = false; };
  }, []);
  useEffect(() => {
    let active = true;
    let enabled = true;
    try {
      enabled = localStorage.getItem("luma:haptics-enabled") !== "0";
    } catch {
      enabled = true;
    }
    queueMicrotask(() => { if (active) setHapticsEnabled(enabled); });
    return () => { active = false; };
  }, []);
  useEffect(() => {
    if (syncBrandAccentReady) localStorage.setItem(SYNC_BRAND_ACCENT_KEY, syncBrandAccent ? "1" : "0");
  }, [syncBrandAccent, syncBrandAccentReady]);
  useEffect(() => {
    if (!syncBrandAccentReady || !startupResolved) return;
    const root = document.documentElement.style;
    root.removeProperty("--luma-startup-accent");
    if (brandAccent) {
      root.setProperty("--luma-lime", brandAccent);
      root.setProperty("--luma-lime-ink", getAccentInkColor(brandAccent));
      root.setProperty("--luma-lime-glow", `color-mix(in srgb, ${brandAccent} 34%, transparent)`);
    } else {
      root.removeProperty("--luma-lime");
      root.removeProperty("--luma-lime-ink");
      root.removeProperty("--luma-lime-glow");
    }
  }, [brandAccent, startupResolved, syncBrandAccentReady]);
  useEffect(() => {
    let active = true;
    const savedMode = localStorage.getItem("luma:visualizer-mode");
    const savedGain = localStorage.getItem("luma:visualizer-gain");
    queueMicrotask(() => {
      if (!active) return;
      if (savedMode === "standard" || savedMode === "spectrum") setVisualizerMode(savedMode);
      if (savedGain === "calm" || savedGain === "balanced") setVisualizerGain(savedGain);
      setVisualizerPreferencesReady(true);
    });
    return () => { active = false; };
  }, []);
  useEffect(() => {
    if (!visualizerPreferencesReady || !entitlementResolved) return;
    localStorage.setItem("luma:visualizer-mode", visualizerMode);
    localStorage.setItem("luma:visualizer-gain", visualizerGain);
  }, [entitlementResolved, visualizerGain, visualizerMode, visualizerPreferencesReady]);
  const avatarInputRef = useRef<HTMLInputElement | null>(null);
  const [darkMode, setDarkMode] = useState(true);
  const [themeReady, setThemeReady] = useState(false);
  useEffect(() => {
    const storedTheme = localStorage.getItem("luma-theme-mode");
    let active = true;
    queueMicrotask(() => {
      if (!active) return;
      if (storedTheme === "light" || storedTheme === "dark") setDarkMode(storedTheme === "dark");
      setThemeReady(true);
    });
    return () => { active = false; };
  }, []);
  const [playlists, setPlaylists] = useState<Playlist[]>([]);
  const [removedPlaylistIds, setRemovedPlaylistIds] = useState<string[]>([]);
  const [publishingPlaylistId, setPublishingPlaylistId] = useState<string | null>(null);
  const [playlistVisibilityAction, setPlaylistVisibilityAction] = useState<{ id: string; action: "publish" | "unpublish" | "delete" } | null>(null);
  const playlistActionInFlightRef = useRef(false);
  const playlistActionTriggerRef = useRef<HTMLElement | null>(null);
  const [communityPlaylistNotice, setCommunityPlaylistNotice] = useState("");
  const [communityPlaylistNeedsProfileSetup, setCommunityPlaylistNeedsProfileSetup] = useState(false);
  const [communityPlaylistRefresh, setCommunityPlaylistRefresh] = useState(0);
  const [communityPlaylistId, setCommunityPlaylistId] = useState<string | null>(null);
  const [communityQuery, setCommunityQuery] = useState("");
  const [publicProfileId, setPublicProfileId] = useState<string | null>(null);
  const publishedPlaylistSyncRef = useRef<Map<string, string>>(new Map());
  const [playlistOpen, setPlaylistOpen] = useState(false);
  const [playlistImportOpen, setPlaylistImportOpen] = useState(false);
  const [playlistName, setPlaylistName] = useState("");
  const [playlistDescription, setPlaylistDescription] = useState("");
  const [playlistCoverUrl, setPlaylistCoverUrl] = useState("");
  const [playlistEditorId, setPlaylistEditorId] = useState<string | null>(null);
  const [playlistPendingTrack, setPlaylistPendingTrack] = useState<Track | null>(null);
  const [playlistEditorError, setPlaylistEditorError] = useState("");
  const [selectedPlaylistId, setSelectedPlaylistId] = useState<string | null>(null);
  const [playlistTrackQuery, setPlaylistTrackQuery] = useState("");
  const [playlistTrackFilter, setPlaylistTrackFilter] = useState<"all" | "liked" | "downloaded">("all");
  const [playlistAddMode, setPlaylistAddMode] = useState(false);
  const [playlistAddFeedback, setPlaylistAddFeedback] = useState("");
  const playlistCoverInputRef = useRef<HTMLInputElement | null>(null);
  const [detailOpen, setDetailOpen] = useState(false);
  const [lyricsFocus, setLyricsFocus] = useState(false);
  const [lyrics, setLyrics] = useState<LyricLine[]>([]);
  const [lyricsLoading, setLyricsLoading] = useState(false);
  const [lyricsLanguage, setLyricsLanguage] = useState("");
  const [lyricsFollowEnabled, setLyricsFollowEnabled] = useState(true);
  const [trackSuggestions, setTrackSuggestions] = useState<Track[]>([]);
  const [suggestionsLoading, setSuggestionsLoading] = useState(false);
  const [suggestionsError, setSuggestionsError] = useState(false);
  const [autoplayRefillLoading, setAutoplayRefillLoading] = useState(false);
  const [autoplayPageLoading, setAutoplayPageLoading] = useState(false);
  const [autoplayPageExhaustedFor, setAutoplayPageExhaustedFor] = useState<string | null>(null);
  const [upNext, setUpNext] = useState<Track[]>([]);
  const [queueMode, setQueueMode] = useState<"collection" | "discovery" | "manual">("discovery");
  const [manualQueueVideoIds, setManualQueueVideoIds] = useState<string[]>([]);
  const [queueNotice, setQueueNotice] = useState("");
  const [draggedQueueTrack, setDraggedQueueTrack] = useState<Track | null>(null);
  const [queueDropTarget, setQueueDropTarget] = useState<{ videoId: string; position: "before" | "after" } | null>(null);
  const [autoplaySequence, setAutoplaySequence] = useState<Track[]>([]);
  const [queueOpen, setQueueOpen] = useState(false);
  const [shuffleEnabled, setShuffleEnabled] = useState(false);
  const [repeatEnabled, setRepeatEnabled] = useState(false);
  const [djMode, setDjMode] = useState(false);
  const [djTransitioning, setDjTransitioning] = useState(false);
  const [backendReady, setBackendReady] = useState(false);
  const [playerError, setPlayerError] = useState("");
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
  const [scrollRestore, setScrollRestore] = useState<{ top: number; focusHeading?: boolean } | null>(null);
  const [albumRelease, setAlbumRelease] = useState<AlbumRelease | null>(null);
  const [albumLoading, setAlbumLoading] = useState(false);
  const [albumError, setAlbumError] = useState<string | null>(null);
  const [recommendations, setRecommendations] = useState<Track[]>([]);
  const [recommendationsLoading, setRecommendationsLoading] = useState(true);
  const [recommendationsError, setRecommendationsError] = useState("");
  const [moreRecommendationsLoading, setMoreRecommendationsLoading] = useState(false);
  const [recommendationsExhausted, setRecommendationsExhausted] = useState(false);
  const [dashboardSuggestionLimit, setDashboardSuggestionLimit] = useState(8);
  const [dashboardMixId, setDashboardMixId] = useState<DashboardMix["id"] | null>(null);
  const [dashboardMixRotation, setDashboardMixRotation] = useState("initial");
  const [dashboardMixReferenceTime, setDashboardMixReferenceTime] = useState(0);
  const [songsLimit, setSongsLimit] = useState(60);
  const [favoriteSongsLimit, setFavoriteSongsLimit] = useState(30);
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
  const offlineProgressGateRef = useRef({ trackId: "", lastPublishedAt: 0 });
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
  useEffect(() => {
    const today = localRotationDate();
    const now = new Date();
    if (dashboardMixRotation !== today) {
      queueMicrotask(() => {
        setDashboardMixRotation(today);
        setDashboardMixReferenceTime(now.getTime());
      });
      return;
    }
    if (dashboardMixReferenceTime === 0) {
      queueMicrotask(() => setDashboardMixReferenceTime(now.getTime()));
    }
    const nextLocalMidnight = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1);
    const rotationTimer = window.setTimeout(() => {
      setDashboardMixRotation(localRotationDate());
      setDashboardMixReferenceTime(Date.now());
    }, nextLocalMidnight.getTime() - now.getTime());
    return () => window.clearTimeout(rotationTimer);
  }, [dashboardMixReferenceTime, dashboardMixRotation]);
  const profileSaveTimeoutRef = useRef<number | null>(null);
  const profileSaveInFlightRef = useRef<Promise<void> | null>(null);
  const profilesSyncingRef = useRef(new Set<string>());
  const librarySyncFingerprintRef = useRef<string | null>(null);
  const profileIdentityDirtyRef = useRef(false);
  const profileIdentityDirtyListenerRef = useRef<string | null>(null);
  const profileIdentityRevisionRef = useRef(0);
  const profileIdentitySyncTimeoutRef = useRef<number | null>(null);
  const profileIdentitySyncInFlightRef = useRef<Promise<void> | null>(null);
  const [searching, setSearching] = useState(false);
  const [searchError, setSearchError] = useState<string | null>(null);
  const [searchResultScope, setSearchResultScope] = useState("all");
  const [searchFocused, setSearchFocused] = useState(false);
  const [searchActiveIndex, setSearchActiveIndex] = useState(-1);
  const [playerRecovery, setPlayerRecovery] = useState(false);
  const audioRef = useRef<HTMLAudioElement | null>(null);
  const primaryAudioRef = useRef<HTMLAudioElement | null>(null);
  const standbyAudioRef = useRef<HTMLAudioElement | null>(null);
  const djPreparedTrackRef = useRef<string | null>(null);
  const djNextTrackRef = useRef<Track | null>(null);
  const djTransitionInProgressRef = useRef(false);
  const djCrossfadeTrackRef = useRef<string | null>(null);
  const djCrossfadeDurationRef = useRef(DJ_MIX_CROSSFADE_SECONDS);
  const djMixTransitionRef = useRef<{ incoming: HTMLAudioElement; outgoing: HTMLAudioElement; startTimeSeconds: number; durationSeconds: number; frameId: number; resume: () => void; onVisibilityChange: () => void } | null>(null);
  const playerVolumeRef = useRef(volume);
  const stepTrackRef = useRef<(direction: number) => boolean>(() => false);
  const attachPrimaryAudio = useCallback((audio: HTMLAudioElement | null) => {
    primaryAudioRef.current = audio;
    if (audio && !audioRef.current) audioRef.current = audio;
  }, []);
  const attachStandbyAudio = useCallback((audio: HTMLAudioElement | null) => {
    standbyAudioRef.current = audio;
  }, []);
  const progressSeekRef = useRef(false);
  const offlineObjectUrlRef = useRef<string | null>(null);
  const localAudioUrlsRef = useRef<Map<string, string>>(new Map());
  const localFilesInputRef = useRef<HTMLInputElement | null>(null);
  const localFolderInputRef = useRef<HTMLInputElement | null>(null);
  const moodRequestIdRef = useRef(0);
  const moodCacheRef = useRef<Map<string, Track[]>>(new Map());
  const scrollAreaRef = useRef<HTMLDivElement | null>(null);
  const viewContentRef = useRef<HTMLDivElement | null>(null);
  const playbackOriginsRef = useRef(new Map<string, PlaybackReturnContext>());
  const playbackBackPendingRef = useRef(false);
  const suggestionListRef = useRef<HTMLDivElement | null>(null);
  const suggestionEndRef = useRef<HTMLDivElement | null>(null);
  const artistCarouselRef = useRef<HTMLDivElement | null>(null);
  const genreCarouselRef = useRef<HTMLDivElement | null>(null);
  const searchShellRef = useRef<HTMLDivElement | null>(null);
  const [artistScroll, setArtistScroll] = useState({ progress: 0, canPrev: false, canNext: true });
  const currentRef = useRef<Track>(current);
  const playbackRequestRef = useRef(0);
  const playbackWantedRef = useRef(false);
  const queueModeRef = useRef<typeof queueMode>("discovery");
  const manualQueueVideoIdsRef = useRef<string[]>([]);
  const availableTracksRef = useRef<Track[]>(tracks);
  const warmedTracksRef = useRef(new Map<string, number>());
  const recoveryAttemptedRef = useRef(false);
  const recoveryControllerRef = useRef<AbortController | null>(null);
  const playbackDeadlineRef = useRef<number | undefined>(undefined);
  const retryPositionRef = useRef<{ request: number; source: string; position: number } | null>(null);
  const recoverPlaybackRef = useRef<() => void>(() => undefined);
  const sessionPlayedRef = useRef(sessionPlayedIds);
  const suggestionCacheRef = useRef<Map<string, Track[]>>(new Map());
  const recommendationRequestRef = useRef<Map<string, Promise<Track[]>>>(new Map());
  const searchCacheRef = useRef<Map<string, RemoteSearchPayload>>(new Map());
  const albumCacheRef = useRef<Map<string, AlbumRelease>>(new Map());
  const upNextRef = useRef<Track[]>([]);
  const autoplaySequenceRef = useRef<Track[]>([]);
  const autoplayChainVersionRef = useRef(0);
  const autoplayRefillRequestsRef = useRef<Map<string, Promise<void>>>(new Map());
  const autoplayPageLoadingRef = useRef(false);
  const refillAutoplayBufferRef = useRef<(seedTrack: Track, chainVersion: number) => void>(() => undefined);
  const playbackHistoryRef = useRef<Track[]>([tracks[0]]);
  const historyCursorRef = useRef(0);
  const selectTrackRef = useRef<(track: Track) => void>(() => undefined);
  const togglePlaybackRef = useRef<() => void>(() => undefined);
  const playingRef = useRef(false);
  const clearPlaybackDeadline = useCallback(() => {
    window.clearTimeout(playbackDeadlineRef.current);
    playbackDeadlineRef.current = undefined;
  }, []);
  const watchPlayback = useCallback((audio: HTMLAudioElement) => {
    if (playbackDeadlineRef.current !== undefined) return;
    const request = playbackRequestRef.current;
    playbackDeadlineRef.current = window.setTimeout(() => {
      playbackDeadlineRef.current = undefined;
      if (playbackWantedRef.current && audioRef.current === audio && request === playbackRequestRef.current && !audio.paused && !audio.ended) {
        recoverPlaybackRef.current();
      }
    }, PLAYBACK_START_TIMEOUT_MS);
  }, []);
  const failPlayback = useCallback((audio: HTMLAudioElement, message = "Couldn’t play this song.") => {
    clearPlaybackDeadline();
    playbackWantedRef.current = false;
    audio.pause();
    playingRef.current = false;
    setPlaying(false);
    setTrackLoading(false);
    setPlayerRecovery(false);
    setPlayerError(message);
  }, [clearPlaybackDeadline]);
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
    const unique = uniqueRecordingTracks(items).slice(0, AUTOPLAY_SEQUENCE_LIMIT);
    autoplaySequenceRef.current = unique;
    setAutoplaySequence(unique);
  }, []);
  const commitQueueMode = useCallback((mode: typeof queueMode) => {
    queueModeRef.current = mode;
    setQueueMode(mode);
    setSuggestionsError(false);
    if (mode !== "discovery") setAutoplayRefillLoading(false);
  }, []);
  const commitUpNext = useCallback((items: Track[], manualIds = manualQueueVideoIdsRef.current) => {
    const activeTrack = currentRef.current;
    const unique = uniqueRecordingTracks(items, [activeTrack])
      .filter((track) => track.videoId !== activeTrack.videoId);
    const manualSet = new Set(manualIds);
    const nextManualIds = unique.filter((track) => manualSet.has(track.videoId)).map((track) => track.videoId);
    upNextRef.current = unique;
    manualQueueVideoIdsRef.current = nextManualIds;
    setUpNext(unique);
    setManualQueueVideoIds(nextManualIds);
  }, []);
  const viewerName = profileName || viewer?.displayName || "";
  const viewerAvatar = profileAvatar;
  const googleConfigured = googleSignInAvailable();
  useEffect(() => {
    if (googleConfigured && (profileOpen || settingsOpen || profileSelectionRequired || googleEmail || googleSessionExpired)) {
      void preloadGoogleSignIn().catch(() => undefined);
    }
  }, [googleConfigured, googleEmail, googleSessionExpired, profileOpen, profileSelectionRequired, settingsOpen]);
  const [fallbackMinutes = 0, fallbackSeconds = 0] = (typeof current.duration === "string" ? current.duration : "0:00")
    .split(":")
    .map((part) => Number(part) || 0);
  const timelineDuration = durationSeconds || fallbackMinutes * 60 + fallbackSeconds;
  const catalog = useMemo(() => {
    const unique = new Map<string, Track>();
    for (const track of [...tracks, ...localFiles, ...savedLikedTracks, ...playlists.flatMap((playlist) => playlist.tracks), ...listeningHistory.map((item) => item.track), ...recommendations, ...remoteResults, ...trackSuggestions, ...catalogSections.flatMap((section) => section.tracks), current]) {
      unique.set(track.videoId, track);
    }
    return [...unique.values()];
  }, [catalogSections, current, listeningHistory, localFiles, playlists, recommendations, remoteResults, savedLikedTracks, trackSuggestions]);
  // Preserve distinct liked video IDs even when title and artist match; one
  // listener may have saved different versions of the same recording.
  const likedTracks = useMemo(() => {
    const likedOrder = new Map(liked.map((id, index) => [id, index]));
    const candidates = new Map<string, Track>();
    for (const track of [...catalog, ...savedLikedTracks]) {
      if (track.videoId) candidates.set(track.videoId, track);
      if (track.id) candidates.set(track.id, track);
    }
    const tracksByLikedId = [...new Set(liked.map((id) => candidates.get(id)).filter((track): track is Track => Boolean(track)))];
    const likedTimestamp = (track: Track) => Math.max(
      likedChanges[track.videoId]?.liked ? likedChanges[track.videoId].updatedAt : 0,
      likedChanges[track.id]?.liked ? likedChanges[track.id].updatedAt : 0,
    );
    return tracksByLikedId.sort((left, right) => {
        const timestampDifference = likedTimestamp(right) - likedTimestamp(left);
        if (timestampDifference) return timestampDifference;
        return Math.min(likedOrder.get(left.videoId) ?? Number.MAX_SAFE_INTEGER, likedOrder.get(left.id) ?? Number.MAX_SAFE_INTEGER)
          - Math.min(likedOrder.get(right.videoId) ?? Number.MAX_SAFE_INTEGER, likedOrder.get(right.id) ?? Number.MAX_SAFE_INTEGER);
      });
  }, [catalog, liked, likedChanges, savedLikedTracks]);
  const likedTrackIds = useMemo(() => new Set(likedTracks.flatMap((track) => [track.id, track.videoId])), [likedTracks]);
  const downloadedIds = useMemo(() => new Set(offlineEntries.map((entry) => entry.track.videoId)), [offlineEntries]);
  const offlineStorage = useMemo(() => offlineEntries.reduce((total, entry) => total + (entry.bytes || 0), 0), [offlineEntries]);
  const selectedPlaylist = useMemo(() => playlists.find((playlist) => playlist.id === selectedPlaylistId) || null, [playlists, selectedPlaylistId]);
  const viewingSelectedPlaylist = !query && activeNav === "Library" && Boolean(selectedPlaylist);
  const viewingLikedSongs = !query && !selectedPlaylist && (activeNav === "Library" || activeNav === "Favorite Songs" || activeNav === "Songs" && songsCollection === "liked");
  const viewingRecentlyPlayed = !query && activeNav === "Songs" && songsCollection === "recent";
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
  const tasteTrackKey = JSON.stringify(tasteSeedTracks.map((track) => ({ videoId: track.videoId, title: track.title, artist: track.artist })));
  const results = useMemo(() => {
    const term = query.trim();
    if (term) return searchResultQuery === term ? remoteResults : [];
    if (activeNav === "Community playlists") return [];
    if (activeNav === "Favorite Songs" || activeNav === "Library") return libraryTracks;
    if (activeNav === "Recently Played") return uniqueRecordingTracks(listeningHistory.map((item) => item.track));
    if (activeNav === "Downloads") return offlineEntries.map((entry) => entry.track);
    if (activeNav === "Local Files") return localFiles;
    if (activeNav === "Songs") {
      if (songsCollection === "liked") return likedTracks;
      if (songsCollection === "recent") return uniqueRecordingTracks(listeningHistory.map((item) => item.track));
      const unique = new Map<string, Track>();
      for (const track of [...recommendations, ...catalogSections.flatMap((section) => section.tracks), ...listeningHistory.map((item) => item.track), ...tracks]) {
        const identity = trackRecordingKey(track);
        if (!unique.has(identity)) unique.set(identity, track);
      }
      return [...unique.values()];
    }
    if (recommendations.length) return uniqueRecordingTracks(recommendations, [current]);
    const catalogTracks = catalogSections.flatMap((section) => section.tracks);
    return uniqueRecordingTracks(catalogTracks.length ? catalogTracks : tracks, [current]);
  }, [activeNav, catalogSections, current, libraryTracks, likedTracks, listeningHistory, localFiles, offlineEntries, query, recommendations, remoteResults, searchResultQuery, songsCollection]);
  const searchResultsCurrent = searchResultQuery === query.trim();
  const searchScope = searchCategory === "artists" || searchCategory === "albums" ? searchCategory : "all";
  const recentTracks = listeningHistory.length ? listeningHistory.map((item) => item.track) : tracks;
  const dashboardRecentTracks = useMemo(() => {
    const unique = new Map<string, Track>();
    for (const { track } of listeningHistory) {
      const identity = trackRecordingKey(track);
      if (!unique.has(identity)) unique.set(identity, track);
    }
    return [...unique.values()].slice(0, 8);
  }, [listeningHistory]);
  const dashboardSuggestedTracks = useMemo(() => {
    const recentRecordings = new Set(dashboardRecentTracks.map(trackRecordingKey));
    const unique = new Map<string, Track>();
    const candidates = [...recommendations, ...catalogSections.flatMap((section) => section.tracks)];
    for (const track of candidates) {
      const identity = trackRecordingKey(track);
      if (identity !== trackRecordingKey(current) && !recentRecordings.has(identity) && !unique.has(identity)) {
        unique.set(identity, track);
      }
    }
    if (unique.size < 8) {
      for (const track of [...candidates, ...recentTracks]) {
        const identity = trackRecordingKey(track);
        if (identity !== trackRecordingKey(current) && !unique.has(identity)) unique.set(identity, track);
      }
    }
    return [...unique.values()];
  }, [catalogSections, current, dashboardRecentTracks, recentTracks, recommendations]);
  const dashboardMixes = useMemo<DashboardMix[]>(() => {
    const recentCutoff = dashboardMixReferenceTime - 14 * 24 * 60 * 60 * 1000;
    const orderedHistory = [...listeningHistory].sort((left, right) => right.lastPlayed - left.lastPlayed);
    const longAbsent = orderedHistory.filter((item) => item.lastPlayed > 0 && item.lastPlayed <= recentCutoff).sort((left, right) => left.lastPlayed - right.lastPlayed);
    const earlierRotation = orderedHistory.slice(8).sort((left, right) => left.lastPlayed - right.lastPlayed);
    const forgottenSource = uniqueRecordingTracks((longAbsent.length ? longAbsent : earlierRotation).map((item) => item.track), [current]);

    const mostPlayedSource = uniqueRecordingTracks(
      [...listeningHistory].sort((left, right) => right.plays - left.plays || right.lastPlayed - left.lastPlayed).map((item) => item.track),
      [current],
    ).slice(0, 40);

    const alreadyHeard = new Set(listeningHistory.map((item) => trackRecordingKey(item.track)));
    const alreadySaved = new Set(likedTracks.map(trackRecordingKey));
    const discoverySource = uniqueRecordingTracks(recommendations.filter((track) => (
      trackRecordingKey(track) !== trackRecordingKey(current)
      && !alreadyHeard.has(trackRecordingKey(track))
      && !alreadySaved.has(trackRecordingKey(track))
    )), [current]);

    return [
      {
        id: "forgotten",
        title: "Back in rotation",
        eyebrow: longAbsent.length ? "Not played in 14+ days" : "Earlier in your listening",
        description: longAbsent.length ? "Songs you have not heard in a while." : "Older plays outside your recent rotation.",
        tracks: rotatingWindow(forgottenSource, dashboardMixRotation, "forgotten"),
        accent: "lime",
      },
      {
        id: "most-played",
        title: "Most played",
        eyebrow: "Your repeat favorites · rotates daily",
        description: "The tracks you return to most, in a fresh slice each day.",
        tracks: rotatingWindow(mostPlayedSource, dashboardMixRotation, "most-played"),
        accent: "amber",
      },
      {
        id: "discovery",
        title: "Made for you",
        eyebrow: "New to your listening · rotates daily",
        description: "Unplayed recommendations shaped by your listening taste.",
        tracks: rotatingWindow(discoverySource, dashboardMixRotation, "discovery"),
        accent: "violet",
      },
    ];
  }, [current, dashboardMixReferenceTime, dashboardMixRotation, likedTracks, listeningHistory, recommendations]);
  const selectedDashboardMix = useMemo(
    () => dashboardMixes.find((mix) => mix.id === dashboardMixId) || null,
    [dashboardMixId, dashboardMixes],
  );
  const topArtist = tasteSeeds[0] || current.artist;
  const signatureArtists = tasteSeeds.slice(0, 4);
  const visualizerProfiles = useMemo(
    () => createVisualizerProfiles(current, 0, 1, volume, visualizerGain, 44),
    [current, volume, visualizerGain],
  );
  const visualizerBands = useMemo(() => visualizerProfiles.map((profile) => profile.heightPct / 100), [visualizerProfiles]);
  const liveMixTracks = useMemo(() => uniqueRecordingTracks(
    [...recommendations, ...catalogSections.flatMap((section) => section.tracks), ...recentTracks, ...likedTracks],
    [current],
  )
    .map((track) => ({ ...track, ...normalizeTrackAudioMetadata(track) }))
    .sort((left, right) => Math.abs((left.bpm || 120) - targetBpm) - Math.abs((right.bpm || 120) - targetBpm)
      || (right.bpm || 120) - (left.bpm || 120)
      || left.title.localeCompare(right.title))
    .slice(0, 8), [catalogSections, current, likedTracks, recentTracks, recommendations, targetBpm]);
  const matchCurrentTempo = () => {
    const tempo = normalizeTrackAudioMetadata(current).bpm || 120;
    setTargetBpm(tempo);
    toast.info(`Live Mix Lab set to ${tempo} BPM`, {
      description: current.bpmEstimated ? "This is an estimated tempo because the catalog does not provide BPM for this track." : "Using the catalog BPM for this track.",
    });
  };
  const cycleVisualizerMode = useCallback(() => {
    setVisualizerMode((mode) => {
      const availableModes = VISUALIZER_MODES.filter(({ id }) => isFounder || id === "standard" || id === "spectrum");
      const index = availableModes.findIndex((item) => item.id === mode);
      return availableModes[(index + 1) % availableModes.length].id;
    });
  }, [isFounder]);
  const selectVisualizerMode = useCallback((mode: VisualizerMode) => {
    if (!isFounder && (mode === "radial" || mode === "horizon")) return;
    setVisualizerMode(mode);
  }, [isFounder]);
  const selectVisualizerGain = useCallback((gain: VisualizerGain) => {
    if (!isFounder && gain === "overdrive") return;
    setVisualizerGain(gain);
  }, [isFounder]);
  const updateBrowserRoute = useCallback((route: AppRoute, replace = false, playbackHistory?: PlaybackNavigationState) => {
    if (typeof window === "undefined") return;
    const url = buildAppRouteUrl(route);
    if (!replace && !playbackHistory && url === window.location.pathname + window.location.search) return;
    const method = replace ? "replaceState" : "pushState";
    window.history[method]({ ...window.history.state, lumaRoute: true, lumaPlaybackSource: null, lumaPlaybackPlayer: null, lumaPlaybackSourcePosition: null, ...playbackHistory }, "", url);
  }, []);

  useLayoutEffect(() => {
    const scroller = scrollAreaRef.current;
    const content = viewContentRef.current;
    if (!scrollRestore || !scroller || !content) return;
    const { top } = scrollRestore;
    const heading = scrollRestore.focusHeading ? content.querySelector<HTMLElement>("h1, h2") : null;
    if (heading) {
      heading.tabIndex = -1;
      heading.focus({ preventScroll: true });
    }
    const restore = () => {
      scroller.scrollTop = top;
      if (scroller.scrollTop >= top - 1) setScrollRestore(null);
    };
    restore();
    if (scroller.scrollTop >= top - 1) return;
    // Search results and playlists may finish loading after the view mounts.
    const observer = new ResizeObserver(restore);
    observer.observe(content);
    const timeout = window.setTimeout(() => setScrollRestore(null), 5_000);
    const cancel = () => setScrollRestore(null);
    scroller.addEventListener("wheel", cancel, { once: true, passive: true });
    scroller.addEventListener("touchstart", cancel, { once: true, passive: true });
    scroller.addEventListener("keydown", cancel, { once: true });
    return () => {
      observer.disconnect();
      window.clearTimeout(timeout);
      scroller.removeEventListener("wheel", cancel);
      scroller.removeEventListener("touchstart", cancel);
      scroller.removeEventListener("keydown", cancel);
    };
  }, [scrollRestore]);
  const startSearch = useCallback((term: string) => {
    if (maintenanceMode.enabled && term.trim()) {
      toast.info("Maintenance in progress", {
        description: "Please wait before searching again. Your local and downloaded music is still available.",
        id: "luma-maintenance-action",
      });
      return;
    }
    setAlbumReturnContext(null);
    setScrollRestore({ top: 0 });
    setPlaybackReturnContext(null);
    setDetailOpen(false);
    setLyricsFocus(false);
    setSearchCategory(playlistAddMode && Boolean(term.trim()) ? "songs" : "all");
    setSearchPage(1);
    setSearchRequestId((id) => id + 1);
    setSearchResultQuery("");
    setSearchError(null);
    setSearching(Boolean(term.trim()));
    setQuery(term);
    updateBrowserRoute({ view: activeNav as AppView, query: term.trim() || undefined }, true);
  }, [activeNav, maintenanceMode.enabled, playlistAddMode, updateBrowserRoute]);
  const startSearchRef = useRef(startSearch);
  useEffect(() => {
    startSearchRef.current = startSearch;
  }, [startSearch]);
  const loadMoreSearchResults = () => {
    setSearching(true);
    setSearchError(null);
    setSearchPage((page) => Math.min(3, page + 1));
  };
  const retrySearch = () => {
    const term = query.trim();
    const cacheKey = `${term.toLocaleLowerCase()}|${searchPage}|${searchScope}`;
    searchCacheRef.current.delete(cacheKey);
    setSearchError(null);
    setSearching(true);
    setSearchRequestId((id) => id + 1);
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
    for (const track of candidates.length ? candidates : tracks) {
      if (!track.album || track.album.trim().toLocaleLowerCase() === "single") continue;
      const normalize = (value: string) => value.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLocaleLowerCase()
        .replace(/\b(deluxe|expanded|remaster(?:ed)?|anniversary|edition|version)\b/g, " ")
        .replace(/[^a-z0-9]+/g, " ").trim().replace(/\s+/g, " ");
      const artist = typeof track.artist === "string" ? track.artist : "Unknown artist";
      const leadArtist = artist.split(/,|·|\b(?:feat\.?|ft\.?|with)\b/i)[0] || artist;
      const key = `${normalize(leadArtist)}|${normalize(track.album)}`;
      if (!unique.has(key)) unique.set(key, track);
    }
    return [...unique.values()].sort((left, right) => (
      discoveryScore(left.albumId || left.id, discoverySalt) - discoveryScore(right.albumId || right.id, discoverySalt)
    ));
  }, [catalogSections, discoverySalt, listeningHistory, recommendations]);
  const albumTrackCounts = useMemo(() => {
    const normalize = (value: string) => value.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLocaleLowerCase()
      .replace(/\b(deluxe|expanded|remaster(?:ed)?|anniversary|edition|version)\b/g, " ")
      .replace(/[^a-z0-9]+/g, " ").trim().replace(/\s+/g, " ");
    const counts = new Map<string, number>();
    for (const candidate of catalog) {
      if (!candidate.album || candidate.album.trim().toLocaleLowerCase() === "single") continue;
      const leadArtist = candidate.artist.split(/,|·|\b(?:feat\.?|ft\.?|with)\b/i)[0] || candidate.artist;
      const key = `${normalize(leadArtist)}|${normalize(candidate.album)}`;
      counts.set(key, (counts.get(key) || 0) + 1);
    }
    return counts;
  }, [catalog]);
  const dashboardAlbums = useMemo(() => albumGroups.map((track) => {
    const normalize = (value: string) => value.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLocaleLowerCase()
      .replace(/\b(deluxe|expanded|remaster(?:ed)?|anniversary|edition|version)\b/g, " ")
      .replace(/[^a-z0-9]+/g, " ").trim().replace(/\s+/g, " ");
    const leadArtist = track.artist.split(/,|·|\b(?:feat\.?|ft\.?|with)\b/i)[0] || track.artist;
    const key = `${normalize(leadArtist)}|${normalize(track.album)}`;
    return {
      id: track.albumId || `${track.album}-${track.artist}`,
      title: track.album || track.title,
      artist: track.artist,
      coverUrl: track.cover,
      videoId: track.videoId,
      year: track.year ? String(track.year) : undefined,
      trackCount: albumTrackCounts.get(key) || 1,
    };
  }), [albumGroups, albumTrackCounts]);
  const nowPlayingAlbums = useMemo(() => {
    const artistKey = current.artist.trim().toLocaleLowerCase();
    const albumKey = (current.album || "").trim().toLocaleLowerCase();
    const candidates = dashboardAlbums.filter((album) => album.id !== current.albumId && !(album.artist.trim().toLocaleLowerCase() === artistKey && album.title.trim().toLocaleLowerCase() === albumKey));
    return candidates
      .sort((left, right) => Number(right.artist.trim().toLocaleLowerCase() === artistKey) - Number(left.artist.trim().toLocaleLowerCase() === artistKey))
      .map((album) => ({ type: "album" as const, id: album.id, title: album.title, artist: album.artist, cover: album.coverUrl || "", videoId: album.videoId, year: album.year, trackCount: album.trackCount }));
  }, [current.album, current.albumId, current.artist, dashboardAlbums]);
  const popularArtists = useMemo(() => {
    const ranked = new Map<string, { name: string; track: Track; plays: number; soloTrack: boolean }>();
    const addArtistCredits = (track: Track, plays = 0) => {
      const artist = typeof track.artist === "string" ? track.artist : "Unknown artist";
      const names = artist.split(/\s*(?:,|&|\bfeat\.?\b|\bft\.?\b|\bx\b|\band\b)\s*/i).map((name) => name.trim()).filter(Boolean);
      for (const name of names) {
        const key = name.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLocaleLowerCase().replace(/[^a-z0-9]+/g, " ").trim();
        if (!key || name.length > 48 || key === track.title.toLocaleLowerCase()) continue;
        const soloTrack = names.length === 1;
        const existing = ranked.get(key);
        if (existing) {
          existing.plays += plays;
          if (soloTrack && !existing.soloTrack) {
            existing.track = track;
            existing.soloTrack = true;
          }
        } else {
          ranked.set(key, { name, track, plays, soloTrack });
        }
      }
    };
    for (const entry of listeningHistory) addArtistCredits(entry.track, Math.max(1, entry.plays));
    for (const track of [...recentTracks, ...recommendations, ...catalogSections.flatMap((section) => section.tracks)]) addArtistCredits(track);
    return [...ranked.values()]
      .sort((left, right) => right.plays - left.plays || left.name.localeCompare(right.name))
      .slice(0, 72)
      .map(({ name, track }) => ({ name, track }));
  }, [catalogSections, listeningHistory, recentTracks, recommendations]);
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
    const blockedRecordings = new Set([current, ...upNext, ...playbackHistory].map(trackRecordingKey));
    const unique: Track[] = [];
    for (const track of [...trackSuggestions, ...recommendations]) {
      if (track.localUrl) continue;
      const identity = trackRecordingKey(track);
      if (queuedIds.has(track.videoId) || sessionPlayedIds.has(track.videoId) || blockedRecordings.has(identity)) continue;
      blockedRecordings.add(identity);
      unique.push(track);
    }
    return unique.slice(0, AUTOPLAY_BATCH_SIZE);
  }, [current, playbackHistory, recommendations, sessionPlayedIds, trackSuggestions, upNext]);
  const autoplayTracks = useMemo(() => {
    if (queueMode !== "discovery" || !networkOnline || maintenanceMode.enabled) return [];
    const queuedIds = new Set([current.videoId, ...upNext.map((track) => track.videoId)]);
    const blockedRecordings = new Set([current, ...upNext, ...playbackHistory].map(trackRecordingKey));
    const source = autoplaySequence.length ? autoplaySequence : freshAutoplayTracks;
    const available = uniqueRecordingTracks(source).filter((track) => {
      const identity = trackRecordingKey(track);
      if (queuedIds.has(track.videoId) || sessionPlayedIds.has(track.videoId) || blockedRecordings.has(identity)) return false;
      blockedRecordings.add(identity);
      return true;
    });
    return orderAutoplaySuggestions(available, shuffleEnabled, discoverySalt).slice(0, AUTOPLAY_SEQUENCE_LIMIT);
  }, [autoplaySequence, queueMode, current, discoverySalt, freshAutoplayTracks, maintenanceMode.enabled, networkOnline, playbackHistory, sessionPlayedIds, shuffleEnabled, upNext]);
  const pendingPlayback = useMemo(() => upcomingPlayback(current, upNext, manualQueueVideoIds, playbackHistory, historyCursor), [current, upNext, manualQueueVideoIds, playbackHistory, historyCursor]);
  const pendingHistory = useMemo(() => new Map(pendingPlayback.flatMap(({ track, historyIndex }) => historyIndex === undefined ? [] : [[track.videoId, historyIndex] as const])), [pendingPlayback]);
  const playableWithoutNetwork = useCallback((track: Track) => Boolean(track.localUrl || downloadedIds.has(track.videoId)), [downloadedIds]);
  const canStartTrack = useCallback((track: Track) => (!maintenanceMode.enabled && navigator.onLine) || playableWithoutNetwork(track), [maintenanceMode.enabled, playableWithoutNetwork]);
  const djNextTrack = useMemo(() => {
    if (repeatEnabled) return null;
    const next = pendingPlayback.find(({ track }) => (networkOnline && !maintenanceMode.enabled) || playableWithoutNetwork(track));
    return next?.track ?? autoplayTracks[0] ?? null;
  }, [autoplayTracks, maintenanceMode.enabled, networkOnline, pendingPlayback, playableWithoutNetwork, repeatEnabled]);
  const listeningSequence = useMemo(() => {
    return [...pendingPlayback.map(({ track }) => track), ...autoplayTracks];
  }, [autoplayTracks, pendingPlayback]);
  const canStepForward = canAdvancePlayback(
    pendingPlayback.length,
    queueMode,
    networkOnline,
    maintenanceMode.enabled,
    autoplayTracks.length > 0,
  );
  const nextTrackLoading = pendingPlayback.length === 0
    && queueMode === "discovery"
    && networkOnline
    && !maintenanceMode.enabled
    && autoplayTracks.length === 0
    && (suggestionsLoading || autoplayPageLoading || autoplayRefillLoading);
  const previousSessionTracks = useMemo(() => {
    const seen = new Set<string>();
    return playbackHistory
      .map((track, index) => ({ track, index }))
      .slice(0, Math.max(0, historyCursor))
      .reverse()
      .filter(({ track }) => {
        const identity = trackRecordingKey(track);
        if (trackRecordingKey(current) === identity || seen.has(identity)) return false;
        seen.add(identity);
        return true;
      })
      .slice(0, 6);
  }, [current, historyCursor, playbackHistory]);
  const capturePlaybackReturnContext = useCallback((): PlaybackReturnContext => {
    return {
      activeNav,
      songsCollection,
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
      communityPlaylistId,
      communityQuery,
      publicProfileId,
      playlistAddMode,
      playlistTrackQuery,
      playlistTrackFilter,
    };
  }, [activeNav, albumRelease, albumReturnContext, communityPlaylistId, communityQuery, playlistAddMode, playlistTrackFilter, playlistTrackQuery, publicProfileId, query, searchCategory, searchPage, selectedAlbum, selectedArtist, selectedArtistId, selectedPlaylistId, songsCollection]);

  const showPlaybackView = useCallback((lyrics = false) => {
    const playerRoute: AppRoute = { view: "Browse", screen: "player", lyrics };
    const currentRoute = parseAppRouteUrl(window.location.search);
    if (currentRoute.screen === "player") {
      const sameTrack = !currentRoute.trackId || currentRoute.trackId === currentRef.current.videoId;
      updateBrowserRoute(sameTrack ? { ...currentRoute, lyrics } : playerRoute, true, { lumaPlaybackPlayer: window.history.state?.lumaPlaybackPlayer });
    } else {
      const context = capturePlaybackReturnContext();
      const originId = createUiId();
      const origins = playbackOriginsRef.current;
      origins.set(originId, context);
      if (origins.size > 24) origins.delete(origins.keys().next().value!);
      setPlaybackReturnContext(context);
      updateBrowserRoute(playbackSourceRoute(context), true, {
        lumaPlaybackSource: originId,
        lumaPlaybackSourcePosition: { scrollTop: context.scrollTop, searchCategory: context.searchCategory, searchPage: context.searchPage },
      });
      updateBrowserRoute(playerRoute, false, { lumaPlaybackPlayer: originId });
    }
    setAlbumReturnContext(null);
    setSearchFocused(false);
    setQuery("");
    setSelectedArtist(null);
    setSelectedArtistId(null);
    setSelectedAlbum(null);
    setAlbumRelease(null);
    setPlaylistAddMode(false);
    setActiveNav("Browse");
    setDetailOpen(true);
    setLyricsFocus(lyrics);
    setScrollRestore({ top: 0 });
  }, [capturePlaybackReturnContext, updateBrowserRoute]);

  const requestTrackRecommendations = useCallback((track: Track, excludedVideoIds: string[] = []) => {
    const excluded = [...new Set([track.videoId, ...excludedVideoIds])].sort();
    const excludedSet = new Set(excluded);
    const requestKey = `${track.videoId}:${excluded.join(",")}`;
    const pending = recommendationRequestRef.current.get(requestKey);
    if (pending) return pending;

    const params = new URLSearchParams({
      seed: track.artist,
      seedId: track.videoId,
      exclude: excluded.join(","),
    });
    const controller = new AbortController();
    const timeout = window.setTimeout(() => controller.abort(), 12_000);
    const request = fetch(`${localAudioApi()}/recommend?${params.toString()}`, { signal: controller.signal })
      .then(async (response) => {
        const payload = await response.json() as { tracks?: ApiTrack[]; error?: string };
        if (!response.ok) throw new Error(payload.error || "Suggestions unavailable.");
        const mapped = mapApiTracks(payload.tracks || []).filter((item) => !excludedSet.has(item.videoId));
        const cached = suggestionCacheRef.current.get(track.videoId) || [];
        const contextual = uniqueRecordingTracks(
          [...cached, ...mapped].filter((item) => !excludedSet.has(item.videoId)),
          [track],
        ).slice(0, AUTOPLAY_SEQUENCE_LIMIT);
        suggestionCacheRef.current.set(track.videoId, contextual);
        return contextual;
      })
      .finally(() => {
        window.clearTimeout(timeout);
        if (recommendationRequestRef.current.get(requestKey) === request) {
          recommendationRequestRef.current.delete(requestKey);
        }
      });
    recommendationRequestRef.current.set(requestKey, request);
    return request;
  }, []);

  const findLocalSimilarTracks = useCallback((seedTrack: Track, blockedTracks: Track[]) => {
    const normalize = (value: string) => value.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLocaleLowerCase().replace(/[^a-z0-9]+/g, " ").trim();
    const artist = normalize(seedTrack.artist);
    const genre = normalize(seedTrack.genre || "");
    const bpm = seedTrack.bpm || 0;
    const blockedIds = new Set(blockedTracks.map((track) => track.videoId));
    const blockedRecordings = new Set(blockedTracks.map(trackRecordingKey));
    const best: { track: Track; score: number; bpmDistance: number }[] = [];
    for (const track of catalog) {
      if (blockedIds.has(track.videoId) || blockedRecordings.has(trackRecordingKey(track))) continue;
      const sameArtist = normalize(track.artist) === artist;
      const sameGenre = Boolean(genre && normalize(track.genre || "") === genre);
      const bpmDistance = bpm > 0 && track.bpm ? Math.abs(track.bpm - bpm) : Number.POSITIVE_INFINITY;
      const score = (sameArtist ? 6 : 0) + (sameGenre ? 4 : 0)
        + (Number.isFinite(bpmDistance) ? 3 / (1 + bpmDistance / 12) : 0);
      const candidate = { track, score, bpmDistance };
      let position = best.findIndex((item) => score > item.score || score === item.score && bpmDistance < item.bpmDistance);
      if (position < 0) position = best.length;
      if (position < 10) best.splice(position, 0, candidate);
      if (best.length > 10) best.pop();
    }
    return best.map(({ track }) => track);
  }, [catalog]);

  const loadMoreSimilarTracks = useCallback(async (excludedTracks: Track[]) => {
    const seedTrack = currentRef.current;
    const blockedTracks = uniqueRecordingTracks([
      seedTrack,
      ...upNextRef.current,
      ...playbackHistoryRef.current,
      ...excludedTracks,
    ]);
    const blockedIds = new Set(blockedTracks.map((track) => track.videoId));
    let remoteTracks: Track[] = [];
    if (networkOnline && !maintenanceMode.enabled) {
      try {
        remoteTracks = await requestTrackRecommendations(seedTrack, [...blockedIds]);
      } catch {
        // Fall back to the already loaded local catalog while the API is unavailable.
      }
    }
    if (currentRef.current.videoId !== seedTrack.videoId) return [];
    const localTracks = findLocalSimilarTracks(seedTrack, blockedTracks);
    return uniqueRecordingTracks([...remoteTracks, ...localTracks], blockedTracks).slice(0, 10);
  }, [findLocalSimilarTracks, maintenanceMode.enabled, networkOnline, requestTrackRecommendations]);

  const refillAutoplayBuffer = useCallback((seedTrack: Track, chainVersion: number) => {
    if (!backendReady || maintenanceMode.enabled || queueModeRef.current !== "discovery" || !navigator.onLine || chainVersion !== autoplayChainVersionRef.current) return;
    const sequenceBeforePrune = autoplaySequenceRef.current;
    const unavailable = new Set([
      currentRef.current.videoId,
      ...sessionPlayedRef.current,
      ...upNextRef.current.map((item) => item.videoId),
    ]);
    const blockedRecordings = new Set([
      currentRef.current,
      ...upNextRef.current,
      ...playbackHistoryRef.current,
    ].map(trackRecordingKey));
    const availableSequence = sequenceBeforePrune.filter((item) => {
      const identity = trackRecordingKey(item);
      if (unavailable.has(item.videoId) || blockedRecordings.has(identity)) return false;
      blockedRecordings.add(identity);
      return true;
    });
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
        setSuggestionsError(false);
        const unavailableNow = new Set([
          currentRef.current.videoId,
          ...sessionPlayedRef.current,
          ...upNextRef.current.map((item) => item.videoId),
        ]);
        const blockedRecordingsNow = new Set([
          currentRef.current,
          ...upNextRef.current,
          ...playbackHistoryRef.current,
        ].map(trackRecordingKey));
        const latest = autoplaySequenceRef.current.filter((item) => {
          const identity = trackRecordingKey(item);
          if (unavailableNow.has(item.videoId) || blockedRecordingsNow.has(identity)) return false;
          blockedRecordingsNow.add(identity);
          return true;
        });
        const blocked = new Set([...unavailableNow, ...latest.map((item) => item.videoId)]);
        const blockedRecordingKeys = new Set([...blockedRecordingsNow, ...latest.map(trackRecordingKey)]);
        const missing = Math.max(0, AUTOPLAY_BATCH_SIZE - latest.length);
        const additions: Track[] = [];
        for (const candidate of candidates) {
          const identity = trackRecordingKey(candidate);
          if (blocked.has(candidate.videoId) || blockedRecordingKeys.has(identity)) continue;
          blocked.add(candidate.videoId);
          blockedRecordingKeys.add(identity);
          additions.push(candidate);
          if (additions.length >= missing) break;
        }
        if (latest.length !== autoplaySequenceRef.current.length || additions.length) {
          commitAutoplaySequence([...latest, ...additions]);
        }
      })
      .catch(() => {
        if (chainVersion === autoplayChainVersionRef.current && queueModeRef.current === "discovery" && navigator.onLine) {
          setSuggestionsError(true);
        }
      })
      .finally(() => {
        if (autoplayRefillRequestsRef.current.get(requestKey) === request) {
          autoplayRefillRequestsRef.current.delete(requestKey);
        }
        const activeCurrentChain = [...autoplayRefillRequestsRef.current.keys()]
          .some((key) => key.startsWith(`${autoplayChainVersionRef.current}:`));
        setAutoplayRefillLoading(activeCurrentChain);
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
    setSuggestionsError(false);
    setAutoplayRefillLoading(true);
  }, [backendReady, commitAutoplaySequence, maintenanceMode.enabled, requestTrackRecommendations]);

  const loadMoreAutoplay = useCallback(async (force = false) => {
    const seedTrack = currentRef.current;
    const chainVersion = autoplayChainVersionRef.current;
    if (
      maintenanceMode.enabled
      || queueModeRef.current !== "discovery"
      || !navigator.onLine
      || !backendReady
      || autoplayPageLoadingRef.current
      || autoplaySequenceRef.current.length >= AUTOPLAY_SEQUENCE_LIMIT
      || (!force && autoplayPageExhaustedFor === seedTrack.videoId)
    ) return;

    autoplayPageLoadingRef.current = true;
    setAutoplayPageLoading(true);
    setSuggestionsError(false);
    const excluded = [
      ...sessionPlayedRef.current,
      seedTrack.videoId,
      ...upNextRef.current.map((item) => item.videoId),
      ...autoplaySequenceRef.current.map((item) => item.videoId),
    ];
    try {
      const candidates = await requestTrackRecommendations(seedTrack, excluded);
      if (chainVersion !== autoplayChainVersionRef.current) return;
      const latest = autoplaySequenceRef.current;
      const blocked = new Set([
        currentRef.current.videoId,
        ...sessionPlayedRef.current,
        ...upNextRef.current.map((item) => item.videoId),
        ...latest.map((item) => item.videoId),
      ]);
      const blockedRecordings = new Set([
        currentRef.current,
        ...upNextRef.current,
        ...latest,
      ].map(trackRecordingKey));
      const room = Math.max(0, AUTOPLAY_SEQUENCE_LIMIT - latest.length);
      const additions: Track[] = [];
      for (const item of candidates) {
        const identity = trackRecordingKey(item);
        if (blocked.has(item.videoId) || blockedRecordings.has(identity)) continue;
        blocked.add(item.videoId);
        blockedRecordings.add(identity);
        additions.push(item);
        if (additions.length >= Math.min(AUTOPLAY_BATCH_SIZE, room)) break;
      }
      if (!additions.length) {
        setSuggestionsError(false);
        setAutoplayPageExhaustedFor(seedTrack.videoId);
        return;
      }
      setSuggestionsError(false);
      setAutoplayPageExhaustedFor(null);
      commitAutoplaySequence([...latest, ...additions]);
    } catch {
      if (chainVersion === autoplayChainVersionRef.current && queueModeRef.current === "discovery") {
        setSuggestionsError(true);
        toast.error("Couldn’t load more suggestions. Try again.");
      }
    } finally {
      autoplayPageLoadingRef.current = false;
      setAutoplayPageLoading(false);
    }
  }, [autoplayPageExhaustedFor, backendReady, commitAutoplaySequence, maintenanceMode.enabled, requestTrackRecommendations]);

  const retryAutoplaySuggestions = useCallback(() => {
    setSuggestionsError(false);
    setAutoplayPageExhaustedFor(null);
    void loadMoreAutoplay(true);
  }, [loadMoreAutoplay]);

  useEffect(() => {
    refillAutoplayBufferRef.current = refillAutoplayBuffer;
  }, [refillAutoplayBuffer]);

  const finishDjMixTransition = useCallback(() => {
    if (djMixTransitionRef.current) {
      const transition = djMixTransitionRef.current;
      window.cancelAnimationFrame(transition.frameId);
      document.removeEventListener("visibilitychange", transition.onVisibilityChange);
      transition.incoming.removeEventListener("playing", transition.resume);
      transition.incoming.removeEventListener("canplay", transition.resume);
      transition.incoming.removeEventListener("timeupdate", transition.resume);
      transition.incoming.volume = playerVolumeRef.current / 100;
      transition.outgoing.pause();
      transition.outgoing.volume = 0;
      if (standbyAudioRef.current === transition.outgoing) {
        transition.outgoing.removeAttribute("src");
        delete transition.outgoing.dataset.trackId;
        transition.outgoing.load();
      }
      djMixTransitionRef.current = null;
      djPreparedTrackRef.current = null;
    } else if (djTransitionInProgressRef.current) {
      if (audioRef.current) audioRef.current.volume = playerVolumeRef.current / 100;
      if (standbyAudioRef.current) {
        standbyAudioRef.current.pause();
        standbyAudioRef.current.volume = 0;
        standbyAudioRef.current.removeAttribute("src");
        delete standbyAudioRef.current.dataset.trackId;
        standbyAudioRef.current.load();
      }
    }
    djCrossfadeTrackRef.current = null;
    djTransitionInProgressRef.current = false;
    setDjTransitioning(false);
  }, []);

  const startDjMixTransition = useCallback((incoming: HTMLAudioElement, outgoing: HTMLAudioElement, durationSeconds: number) => {
    const transition = {
      incoming,
      outgoing,
      startTimeSeconds: incoming.currentTime,
      durationSeconds: Math.max(0.12, durationSeconds),
      frameId: 0,
      resume: () => undefined,
      onVisibilityChange: () => undefined,
    };
    djMixTransitionRef.current = transition;

    const syncVolumes = () => {
      if (djMixTransitionRef.current !== transition) return;
      // Advance the fade only when the incoming media clock advances. A
      // buffering stall must not fade the outgoing song to silence.
      const elapsed = Math.max(0, incoming.currentTime - transition.startTimeSeconds);
      const progress = Math.min(1, elapsed / transition.durationSeconds);
      const masterVolume = playerVolumeRef.current / 100;
      incoming.volume = masterVolume * progress;
      outgoing.volume = masterVolume * (1 - progress);
      if (progress >= 1) {
        finishDjMixTransition();
      }
    };

    const animate = () => {
      if (djMixTransitionRef.current !== transition) return;
      transition.frameId = 0;
      syncVolumes();
      if (djMixTransitionRef.current !== transition) return;
      // Keep sampling while the incoming stream buffers. Its media clock stays
      // still during a stall, so the outgoing song keeps its volume; stopping
      // the animation here can miss the only canplay/timeupdate event and leave
      // the incoming track permanently muted until the user toggles playback.
      if (incoming.paused || document.visibilityState !== "visible") return;
      transition.frameId = window.requestAnimationFrame(animate);
    };

    transition.resume = () => {
      if (djMixTransitionRef.current !== transition) return;
      // Media events keep the fade in sync even when the browser suspends
      // requestAnimationFrame for a background tab.
      syncVolumes();
      if (djMixTransitionRef.current !== transition || transition.frameId || incoming.paused || document.visibilityState !== "visible") return;
      transition.frameId = window.requestAnimationFrame(animate);
    };
    transition.onVisibilityChange = () => {
      if (document.visibilityState === "visible") transition.resume();
      else if (transition.frameId) {
        window.cancelAnimationFrame(transition.frameId);
        transition.frameId = 0;
      }
    };
    incoming.addEventListener("playing", transition.resume);
    incoming.addEventListener("canplay", transition.resume);
    incoming.addEventListener("timeupdate", transition.resume);
    document.addEventListener("visibilitychange", transition.onVisibilityChange);
    transition.resume();
  }, [finishDjMixTransition]);

  useEffect(() => {
    djNextTrackRef.current = djNextTrack;
    const active = audioRef.current;
    const standby = standbyAudioRef.current;
    if (!standby) return;

    const clearStandby = () => {
      standby.pause();
      standby.removeAttribute("src");
      delete standby.dataset.trackId;
      delete standby.dataset.failedTrackId;
      standby.load();
      djPreparedTrackRef.current = null;
    };

    if (djTransitioning || djTransitionInProgressRef.current) return;

    if (!djMode || isIosDeviceRef.current || !playing || !active || !djNextTrack || repeatEnabled) {
      clearStandby();
      return;
    }
    if (standby.dataset.trackId !== djNextTrack.videoId) clearStandby();

    const prepareNext = () => {
      const next = djNextTrackRef.current;
      if (!next || repeatEnabled) return;
      // Keep an in-flight preload alive. Restarting it on every timeupdate
      // prevented the standby audio from ever buffering enough to crossfade.
      if (standby.dataset.failedTrackId === next.videoId || standby.dataset.trackId === next.videoId) return;
      if (!networkOnline && !next.localUrl) return;
      clearStandby();
      standby.preload = "auto";
      standby.volume = 0;
      standby.dataset.trackId = next.videoId;
      djPreparedTrackRef.current = next.videoId;
      standby.src = next.localUrl || streamUrl(next.videoId, next);
      standby.load();
    };

    const beginMixAtEnd = () => {
      prepareNext();
      const next = djNextTrackRef.current;
      const remaining = active.duration - active.currentTime;
      if (
        !next
        || repeatEnabled
        || !Number.isFinite(remaining)
        || remaining <= 0.05
        || remaining > DJ_MIX_CROSSFADE_SECONDS
        || standby.dataset.trackId !== next.videoId
        || standby.readyState < HTMLMediaElement.HAVE_CURRENT_DATA
        || djTransitionInProgressRef.current
      ) return;

      const currentId = currentRef.current.videoId;
      djCrossfadeTrackRef.current = next.videoId;
      djCrossfadeDurationRef.current = Math.min(DJ_MIX_CROSSFADE_SECONDS, remaining);
      djTransitionInProgressRef.current = true;
      setDjTransitioning(true);
      stepTrackRef.current(1);
      if (currentRef.current.videoId === currentId) finishDjMixTransition();
    };

    // Start buffering immediately when DJ mix is enabled, rather than waiting
    // until the last seconds of the current song.
    active.addEventListener("timeupdate", beginMixAtEnd);
    beginMixAtEnd();
    return () => active.removeEventListener("timeupdate", beginMixAtEnd);
  }, [djMode, djNextTrack, djTransitioning, finishDjMixTransition, networkOnline, playing, repeatEnabled]);

  useEffect(() => {
    refillAutoplayBuffer(currentRef.current, autoplayChainVersionRef.current);
  }, [refillAutoplayBuffer, upNext]);

  useEffect(() => {
    const list = suggestionListRef.current;
    const tail = suggestionEndRef.current;
    if (!detailOpen || !list || !tail || !backendReady || autoplayPageLoading || autoplayPageExhaustedFor === current.videoId) return;
    const observer = new IntersectionObserver((entries) => {
      if (!entries.some((entry) => entry.isIntersecting)) return;
      // Keep scrolling as an intentional signal. Short queues can fit inside the
      // panel without a scrollbar; those still expose the explicit load button.
      if (list.scrollHeight <= list.clientHeight + 8) return;
      void loadMoreAutoplay();
    }, { root: list, rootMargin: "0px 0px 48px 0px" });
    observer.observe(tail);
    return () => observer.disconnect();
  }, [autoplayPageExhaustedFor, autoplayPageLoading, autoplayTracks.length, backendReady, current.videoId, detailOpen, loadMoreAutoplay]);

  const selectTrack = useCallback(async (track: Track, historyMode: "push" | "history" | "insert" = "push", autoplayContinuation: Track[] | "keep" = [], viewMode: "open" | "preserve" = "open", refillAutoplay = false, collectionTail?: Track[], queueModeOverride?: "collection" | "discovery") => {
    if (!audioRef.current) return;
    if (!canStartTrack(track)) {
      toast.info(maintenanceMode.enabled ? "Maintenance in progress" : "This song needs a connection", {
        description: "Choose a downloaded song or a local file to keep listening.",
        id: "luma-track-unavailable",
      });
      return;
    }
    const request = ++playbackRequestRef.current;
    playbackWantedRef.current = false;
    setAutoplayRefillLoading(false);
    recoveryControllerRef.current?.abort();
    recoveryControllerRef.current = null;
    clearPlaybackDeadline();
    retryPositionRef.current = null;
    recoveryAttemptedRef.current = false;
    const resetContext = collectionTail !== undefined || (autoplayContinuation !== "keep" && !refillAutoplay);
    if (resetContext) {
      commitQueueMode(resolvePlaybackQueueMode(collectionTail, queueModeOverride));
      setQueueNotice("");
    }
    progressSeekRef.current = false;
    const crossfadeRequested = djCrossfadeTrackRef.current === track.videoId;
    if (!crossfadeRequested && djTransitionInProgressRef.current) finishDjMixTransition();
    if (crossfadeRequested) djCrossfadeTrackRef.current = null;
    const selectedRecordingKey = trackRecordingKey(track);
    if (autoplayContinuation !== "keep") {
      const continuation = uniqueRecordingTracks(
        autoplayContinuation.filter((item) => trackRecordingKey(item) !== selectedRecordingKey),
        [track],
      ).slice(0, AUTOPLAY_SEQUENCE_LIMIT);
      // A new manual selection starts a fresh recommendation chain. Selecting
      // another item from autoplay continues the existing chain so in-flight
      // results can still append to its latest tail.
      if (!refillAutoplay) {
        autoplayChainVersionRef.current += 1;
        setAutoplayPageExhaustedFor(null);
      }
      commitAutoplaySequence(continuation);
    }
    markTracksPlayed([track.videoId]);
    if (historyMode !== "history") {
      const next = recordPlayback(playbackHistoryRef.current, historyCursorRef.current, track, historyMode === "insert");
      playbackHistoryRef.current = next.history;
      historyCursorRef.current = next.cursor;
      setPlaybackHistory(next.history);
      setHistoryCursor(next.cursor);
    }
    const selectedTrack = { ...track, ...normalizeTrackAudioMetadata(track) };
    setCurrent(selectedTrack);
    currentRef.current = selectedTrack;
    if (resetContext) {
      const manualIds = new Set(manualQueueVideoIdsRef.current);
      const manual = upNextRef.current.filter((item) => manualIds.has(item.videoId));
      commitUpNext([...manual, ...(collectionTail ?? [])]);
    }
    else if (upNextRef.current.some((item) => trackRecordingKey(item) === selectedRecordingKey)) {
      commitUpNext(upNextRef.current);
    }
    if (!maintenanceMode.enabled) refillAutoplayBuffer(track, autoplayChainVersionRef.current);
    setTrackSuggestions(suggestionCacheRef.current.get(track.videoId) || []);
    setSuggestionsLoading(false);
    setSuggestionsError(false);
    playbackClock.setPosition(0);
    setDurationSeconds(0);
    setTrackLoading(true);
    setPlayerError("");
    setPlayerRecovery(false);
    setLyricsFollowEnabled(true);
    if (viewMode === "open") {
      showPlaybackView();
    }
    setListeningHistory((items) => {
      const existing = items.find((item) => trackRecordingKey(item.track) === selectedRecordingKey);
      const updated = incrementDevicePlay(existing || { track, plays: 0, lastPlayed: 0 }, getListenerDeviceId());
      const next = existing
        ? items.map((item) => trackRecordingKey(item.track) === selectedRecordingKey ? { ...updated, track } : item)
        : [updated, ...items];
      return next.sort((a, b) => b.lastPlayed - a.lastPlayed).slice(0, 60);
    });
    let source = track.localUrl || streamUrl(track.videoId, track);
    if (offlineObjectUrlRef.current) {
      URL.revokeObjectURL(offlineObjectUrlRef.current);
      offlineObjectUrlRef.current = null;
    }
    if (!track.localUrl && (downloadedIds.has(track.videoId) || maintenanceMode.enabled || !navigator.onLine)) {
      const previousAudio = audioRef.current;
      previousAudio.pause();
      previousAudio.removeAttribute("src");
      previousAudio.load();
      const cachedSource = await offlinePlaybackUrl(track).catch(() => null);
      if (request !== playbackRequestRef.current) {
        if (cachedSource) URL.revokeObjectURL(cachedSource);
        return;
      }
      if (cachedSource) {
        source = cachedSource;
        offlineObjectUrlRef.current = cachedSource;
      } else if (maintenanceMode.enabled || !navigator.onLine) {
        setPlaying(false);
        playingRef.current = false;
        setTrackLoading(false);
        setPlayerError(navigator.onLine ? "Online playback is paused for maintenance." : "This song isn’t saved for offline playback.");
        return;
      }
    }
    let audio = audioRef.current;
    if (!audio) return;
    const standby = standbyAudioRef.current;
    const usePreparedAudio = Boolean(
      djMode
      && !offlineObjectUrlRef.current
      && !isIosDeviceRef.current
      && standby
      && djPreparedTrackRef.current === track.videoId
      && standby.dataset.trackId === track.videoId
      && standby.readyState >= HTMLMediaElement.HAVE_CURRENT_DATA,
    );
    if (crossfadeRequested && !usePreparedAudio) finishDjMixTransition();
    let crossfadeOutgoing: HTMLAudioElement | null = null;
    if (usePreparedAudio && standby) {
      const previous = audio;
      audioRef.current = standby;
      standbyAudioRef.current = previous;
      audio = standby;
      if (crossfadeRequested) {
        crossfadeOutgoing = previous;
      } else {
        previous.pause();
        previous.volume = 0;
        previous.removeAttribute("src");
        delete previous.dataset.trackId;
        previous.load();
      }
      djPreparedTrackRef.current = null;
    } else if (standby && standby.dataset.trackId !== track.videoId) {
      standby.pause();
      standby.removeAttribute("src");
      delete standby.dataset.trackId;
      standby.load();
      djPreparedTrackRef.current = null;
    }
    if (usePreparedAudio) {
      // The standby element is reused after every mix. Never carry a seek
      // position from its previous song into the newly selected recording.
      if (audio.currentTime !== 0) audio.currentTime = 0;
      if (Number.isFinite(audio.duration) && audio.duration > 0) setDurationSeconds(audio.duration);
      playbackClock.setPosition(0);
    }
    if (!usePreparedAudio) {
      audio.src = source;
      audio.load();
    }
    audio.volume = crossfadeOutgoing ? 0 : volume / 100;
    const requestedSource = audio.getAttribute("src");
    playbackWantedRef.current = true;
    const playRequest = audio.play();
    watchPlayback(audio);
    if (crossfadeOutgoing) {
      const outgoing = crossfadeOutgoing;
      void playRequest.then(() => {
        if (request === playbackRequestRef.current && audioRef.current === audio && djTransitionInProgressRef.current) {
          startDjMixTransition(audio, outgoing, djCrossfadeDurationRef.current);
        }
      }).catch(() => {
        if (request !== playbackRequestRef.current || audioRef.current !== audio || audio.getAttribute("src") !== requestedSource) return;
        finishDjMixTransition();
        if (audio.error) recoverPlaybackRef.current();
        else failPlayback(audio);
      });
    } else {
      void playRequest.catch(() => {
        if (request !== playbackRequestRef.current || audioRef.current !== audio || audio.getAttribute("src") !== requestedSource) return;
        if (audio.error) recoverPlaybackRef.current();
        else failPlayback(audio);
      });
    }
  }, [canStartTrack, clearPlaybackDeadline, commitAutoplaySequence, commitQueueMode, commitUpNext, djMode, downloadedIds, failPlayback, finishDjMixTransition, maintenanceMode.enabled, markTracksPlayed, playbackClock, refillAutoplayBuffer, showPlaybackView, startDjMixTransition, volume, watchPlayback]);

  const announceQueueChange = useCallback((message: string) => {
    setQueueNotice(message);
    toast.info(message, { id: "luma-queue-feedback" });
  }, []);

  const toggleQueueShuffle = () => {
    if (!shuffleEnabled && queueModeRef.current === "collection") {
      commitUpNext(shuffleCollectionTracks(upNextRef.current, manualQueueVideoIdsRef.current));
    }
    setShuffleEnabled(!shuffleEnabled);
    announceQueueChange(shuffleEnabled ? "Shuffle is off. The upcoming order is kept." : "Shuffle is on.");
  };

  const playNext = useCallback((track: Track) => {
    const identity = trackRecordingKey(track);
    if (identity === trackRecordingKey(currentRef.current)) {
      announceQueueChange("This song is already playing.");
      return;
    }
    commitUpNext([track, ...upNextRef.current.filter((item) => trackRecordingKey(item) !== identity)], [...manualQueueVideoIdsRef.current, track.videoId]);
    announceQueueChange(`Queued to play next: ${track.title}`);
  }, [announceQueueChange, commitUpNext]);

  const addTracksToQueue = useCallback((candidates: Track[]) => {
    const additions = uniqueRecordingTracks(candidates, [currentRef.current, ...upNextRef.current]);
    if (!additions.length) {
      announceQueueChange(candidates.length === 1 ? "This song is already in the playback sequence." : "No new songs to add.");
      return;
    }
    commitUpNext([...upNextRef.current, ...additions], [...manualQueueVideoIdsRef.current, ...additions.map((track) => track.videoId)]);
    announceQueueChange(additions.length === 1 ? `Added to queue: ${additions[0].title}` : `Added ${additions.length} songs to the queue.`);
  }, [announceQueueChange, commitUpNext]);

  const addToQueue = useCallback((track: Track) => addTracksToQueue([track]), [addTracksToQueue]);

  function clearUpcoming() {
    const history = playbackHistoryRef.current.slice(0, historyCursorRef.current + 1);
    playbackHistoryRef.current = history;
    setPlaybackHistory(history);
    autoplayChainVersionRef.current += 1;
    commitAutoplaySequence([]);
    commitUpNext([], []);
    commitQueueMode("manual");
    if (audioRef.current?.ended) {
      playingRef.current = false;
      setPlaying(false);
      setTrackLoading(false);
    }
    announceQueueChange("Upcoming queue cleared. Autoplay is off.");
  }

  function resumeQueueAutoplay() {
    commitQueueMode("discovery");
    setAutoplayPageExhaustedFor(null);
    refillAutoplayBuffer(currentRef.current, autoplayChainVersionRef.current);
    announceQueueChange("Autoplay is on.");
  }

  const playAlbumTrack = useCallback((index: number) => {
    const albumTracks = albumRelease?.tracks || [];
    const track = albumTracks[index];
    if (!track) return;

    void selectTrack(track, "push", [], "open", false, collectionContinuation(albumTracks, index, shuffleEnabled));
  }, [albumRelease, selectTrack, shuffleEnabled]);

  const playFromQueue = useCallback((track: Track) => {
    void selectTrack(track, "insert", "keep");
  }, [selectTrack]);

  const playFromAutoplay = useCallback((track: Track) => {
    const index = autoplayTracks.findIndex((item) => item.videoId === track.videoId);
    const continuation = index >= 0 ? autoplayTracks.slice(index + 1) : [];
    selectTrack(track, "push", uniqueRecordingTracks(continuation, [track]), "open", true);
  }, [autoplayTracks, selectTrack]);

  const playSimilarTrack = useCallback((track: Track) => {
    void selectTrack(track);
  }, [selectTrack]);

  const removeFromQueue = useCallback((videoId: string) => {
    const track = upNextRef.current.find((item) => item.videoId === videoId);
    if (!track) return;
    commitUpNext(upNextRef.current.filter((item) => item.videoId !== videoId));
    announceQueueChange(`Removed from queue: ${track.title}`);
  }, [announceQueueChange, commitUpNext]);

  const moveInQueue = useCallback((videoId: string, direction: number) => {
    const next = [...upNextRef.current];
    const index = next.findIndex((item) => item.videoId === videoId);
    const target = index + direction;
    if (index < 0 || target < 0 || target >= next.length) return;
    const moved = next[index];
    [next[index], next[target]] = [next[target], moved];
    commitUpNext(next);
    announceQueueChange(`Moved ${moved.title} to position ${target + 1}.`);
  }, [announceQueueChange, commitUpNext]);

  const reorderSequenceDrop = useCallback((source: Track, target: Track, after: boolean) => {
    const sourceKey = trackRecordingKey(source);
    const targetKey = trackRecordingKey(target);
    if (sourceKey === targetKey || sourceKey === trackRecordingKey(currentRef.current)) return;
    const existing = upNextRef.current;
    const reordered = existing.filter((item) => trackRecordingKey(item) !== sourceKey);
    const targetIndex = reordered.findIndex((item) => trackRecordingKey(item) === targetKey);
    if (targetIndex < 0) return;
    const position = targetIndex + (after ? 1 : 0);
    reordered.splice(position, 0, source);
    const wasQueued = existing.some((item) => trackRecordingKey(item) === sourceKey);
    commitUpNext(reordered, wasQueued ? manualQueueVideoIdsRef.current : [...manualQueueVideoIdsRef.current, source.videoId]);
    announceQueueChange(`${wasQueued ? "Moved" : "Added"} ${source.title} at position ${position + 1}.`);
  }, [announceQueueChange, commitUpNext]);

  const beginQueueDrag = (event: React.DragEvent<HTMLElement>, track: Track) => {
    event.dataTransfer.effectAllowed = "move";
    event.dataTransfer.setData("text/plain", track.videoId);
    setDraggedQueueTrack(track);
  };

  const updateQueueDropTarget = (event: React.DragEvent<HTMLElement>, track: Track) => {
    if (!draggedQueueTrack || draggedQueueTrack.videoId === track.videoId) return;
    event.preventDefault();
    event.dataTransfer.dropEffect = "move";
    const bounds = event.currentTarget.getBoundingClientRect();
    const position = event.clientY >= bounds.top + bounds.height / 2 ? "after" : "before";
    setQueueDropTarget((currentTarget) => currentTarget?.videoId === track.videoId && currentTarget.position === position ? currentTarget : { videoId: track.videoId, position });
  };

  const dropQueueTrack = (event: React.DragEvent<HTMLElement>, target: Track) => {
    event.preventDefault();
    const draggedId = event.dataTransfer.getData("text/plain");
    const source = (draggedId && (upNextRef.current.find((item) => item.videoId === draggedId) || autoplayTracks.find((item) => item.videoId === draggedId)))
      || draggedQueueTrack;
    if (source) {
      const bounds = event.currentTarget.getBoundingClientRect();
      reorderSequenceDrop(source, target, event.clientY >= bounds.top + bounds.height / 2);
    }
    setDraggedQueueTrack(null);
    setQueueDropTarget(null);
  };

  const finishQueueDrag = () => {
    setDraggedQueueTrack(null);
    setQueueDropTarget(null);
  };

  const stepTrack = useCallback((direction: number, userAction = false): boolean => {
    const currentRecording = trackRecordingKey(currentRef.current);
    const history = playbackHistoryRef.current;
    if (direction < 0) {
      let previousIndex = historyCursorRef.current - 1;
      while (previousIndex >= 0 && (trackRecordingKey(history[previousIndex]) === currentRecording || !canStartTrack(history[previousIndex]))) previousIndex -= 1;
      const previous = history[previousIndex];
      if (previous) {
        historyCursorRef.current = previousIndex;
        setHistoryCursor(previousIndex);
        selectTrack(previous, "history", "keep", "preserve");
      }
      if (!previous && userAction) announceQueueChange("No previous song available.");
      return Boolean(previous);
    }
    const pending = upcomingPlayback(currentRef.current, upNextRef.current, manualQueueVideoIdsRef.current, history, historyCursorRef.current);
    const nextPosition = pending.findIndex(({ track }) => canStartTrack(track));
    const nextItem = pending[nextPosition];
    if (nextItem) {
      if (nextItem.historyIndex !== undefined) {
        const skippedHistory = pending.slice(0, nextPosition).some(({ historyIndex }) => historyIndex !== undefined);
        const next = advancePlaybackHistory(history, historyCursorRef.current, nextItem.historyIndex, skippedHistory);
        if (next.history !== history) {
          playbackHistoryRef.current = next.history;
          setPlaybackHistory(next.history);
        }
        historyCursorRef.current = next.cursor;
        setHistoryCursor(next.cursor);
      }
      void selectTrack(nextItem.track, nextItem.historyIndex === undefined ? "insert" : "history", "keep", "preserve");
      return true;
    }
    if (queueModeRef.current !== "discovery" || !navigator.onLine || maintenanceMode.enabled) {
      if (userAction) announceQueueChange(pending.length ? "The remaining songs need a connection. Your queue is saved." : "No songs are coming up.");
      return false;
    }
    const source = autoplaySequenceRef.current.length ? autoplaySequenceRef.current : freshAutoplayTracks;
    const blocked = new Set(playbackHistoryRef.current.map(trackRecordingKey));
    const available = source.filter((track) =>
      !sessionPlayedRef.current.has(track.videoId) && !blocked.has(trackRecordingKey(track))
      && trackRecordingKey(track) !== currentRecording,
    );
    if (!available.length) {
      if (userAction) announceQueueChange("No suggestions ready yet. Try again in a moment.");
      return false;
    }
    const prepared = djMode ? available.find((track) => track.videoId === djNextTrackRef.current?.videoId) : undefined;
    const next = prepared ?? orderAutoplaySuggestions(available, shuffleEnabled, discoverySalt)[0];
    const nextRecording = trackRecordingKey(next);
    void selectTrack(next, "push", available.filter((track) => trackRecordingKey(track) !== nextRecording), "preserve", true);
    return true;
  }, [announceQueueChange, canStartTrack, discoverySalt, djMode, freshAutoplayTracks, maintenanceMode.enabled, selectTrack, shuffleEnabled]);

  const jumpToHistory = useCallback((track: Track, index: number) => {
    if (!canStartTrack(track)) {
      void selectTrack(track, "history", "keep");
      return;
    }
    historyCursorRef.current = index;
    setHistoryCursor(index);
    selectTrack(track, "history", "keep");
  }, [canStartTrack, selectTrack]);

  const recoverPlayback = useCallback(async (manual = false) => {
    const track = currentRef.current;
    const audio = audioRef.current;
    if (!audio || recoveryControllerRef.current || (!manual && !playbackWantedRef.current)) return;
    clearPlaybackDeadline();
    if (!manual && recoveryAttemptedRef.current) {
      failPlayback(audio);
      return;
    }

    recoveryAttemptedRef.current = true;
    playbackWantedRef.current = true;
    if (djTransitionInProgressRef.current) finishDjMixTransition();
    const request = ++playbackRequestRef.current;
    const position = retryPositionRef.current?.position || audio.currentTime || playbackClock.getPosition();
    const controller = new AbortController();
    recoveryControllerRef.current = controller;
    const isCurrent = () => request === playbackRequestRef.current && audio === audioRef.current && !controller.signal.aborted;
    audio.pause();
    playingRef.current = false;
    setPlaying(false);
    setPlayerRecovery(true);
    setPlayerError("");
    setTrackLoading(true);
    let source = manual ? track.localUrl || "" : "";
    let cachedSource: string | null = null;

    try {
      if (!source && !track.localUrl && (downloadedIds.has(track.videoId) || !navigator.onLine) && (manual || !offlineObjectUrlRef.current)) {
        cachedSource = await offlinePlaybackUrl(track).catch(() => null);
        source = cachedSource || "";
      }
      if (!isCurrent()) return;
      if (!source) {
        if (track.localUrl || !navigator.onLine || maintenanceMode.enabled) {
          failPlayback(audio, track.localUrl ? "The local audio couldn’t be read."
            : !navigator.onLine ? "This song isn’t available offline."
            : "Online playback is paused for maintenance.");
          return;
        }
        const timeout = window.setTimeout(() => controller.abort(), PLAYBACK_SOURCE_REFRESH_TIMEOUT_MS);
        try {
          const response = await fetch(audioTrackActionUrl("refresh", track), { signal: controller.signal });
          if (!response.ok) {
            const result = await response.json().catch((error: unknown) => {
              if (controller.signal.aborted) throw error;
              return null;
            }) as { code?: string } | null;
            if (isCurrent()) failPlayback(audio, playbackRecoveryMessage(result?.code));
            return;
          }
        } catch {
          if (request === playbackRequestRef.current && audio === audioRef.current) {
            failPlayback(audio, controller.signal.aborted ? "The audio source took too long to respond."
              : !navigator.onLine ? "Connection lost. Reconnect to retry."
              : "Couldn’t reach Luma’s audio service.");
          }
          return;
        } finally {
          window.clearTimeout(timeout);
        }
        if (!isCurrent()) return;
        source = streamUrl(track.videoId, track) + "&retry=" + Date.now();
      }
      const oldSource = offlineObjectUrlRef.current;
      offlineObjectUrlRef.current = cachedSource;
      cachedSource = null;
      audio.src = source;
      retryPositionRef.current = { request, source, position };
      audio.load();
      if (oldSource) URL.revokeObjectURL(oldSource);
      recoveryControllerRef.current = null;
      const play = audio.play();
      watchPlayback(audio);
      await play;
    } catch {
      if (request === playbackRequestRef.current && audio === audioRef.current) failPlayback(audio);
    } finally {
      if (cachedSource) URL.revokeObjectURL(cachedSource);
      if (recoveryControllerRef.current === controller) recoveryControllerRef.current = null;
    }
  }, [clearPlaybackDeadline, downloadedIds, failPlayback, finishDjMixTransition, maintenanceMode.enabled, playbackClock, watchPlayback]);

  useEffect(() => {
    recoverPlaybackRef.current = () => { void recoverPlayback(); };
  }, [recoverPlayback]);

  useEffect(() => () => {
    clearPlaybackDeadline();
    playbackWantedRef.current = false;
    playbackRequestRef.current += 1;
    recoveryControllerRef.current?.abort();
  }, [clearPlaybackDeadline]);

  const pausePlayback = useCallback(() => {
    playbackRequestRef.current += 1;
    playbackWantedRef.current = false;
    if (retryPositionRef.current) retryPositionRef.current.request = playbackRequestRef.current;
    recoveryControllerRef.current?.abort();
    recoveryControllerRef.current = null;
    clearPlaybackDeadline();
    audioRef.current?.pause();
    playingRef.current = false;
    setPlaying(false);
    setTrackLoading(false);
    setPlayerRecovery(false);
  }, [clearPlaybackDeadline]);

  useEffect(() => {
    if (!profileReady) return;
    const checkRemovedListener = (event: StorageEvent) => {
      if (event.storageArea !== localStorage || event.key !== LISTENER_PROFILES_KEY) return;
      const listenerId = sessionStorage.getItem(LISTENER_SESSION_KEY);
      if (!listenerId || readListenerProfiles().some((profile) => profile.id === listenerId)) return;
      pausePlayback();
      clearActiveListenerSession();
      setProfileReady(false);
      setProfileOpen(false);
      setSettingsOpen(false);
      setListenerProfiles(readListenerProfiles());
      setProfileSelectionNotice("This listener is no longer available. Choose another listener to continue.");
      setProfileSelectionRequired(true);
    };
    window.addEventListener("storage", checkRemovedListener);
    return () => window.removeEventListener("storage", checkRemovedListener);
  }, [pausePlayback, profileReady]);

  const resumePlayback = useCallback(() => {
    const audio = audioRef.current;
    if (!audio || playerRecovery || !audio.paused) return;
    if (playerError || audio.error) {
      void recoverPlayback(true);
    } else if (!audio.getAttribute("src")) {
      void selectTrack(currentRef.current, "history", "keep", "preserve");
    } else {
      const request = playbackRequestRef.current;
      playbackWantedRef.current = true;
      const play = audio.play();
      watchPlayback(audio);
      void play.catch(() => {
        if (request !== playbackRequestRef.current || audio !== audioRef.current) return;
        if (audio.error) recoverPlaybackRef.current();
        else failPlayback(audio);
      });
    }
  }, [failPlayback, playerError, playerRecovery, recoverPlayback, selectTrack, watchPlayback]);

  const togglePlayback = useCallback(() => {
    if (playingRef.current || playerRecovery || trackLoading) pausePlayback();
    else resumePlayback();
  }, [pausePlayback, playerRecovery, resumePlayback, trackLoading]);

  const isTrackLiked = (track: Track) => liked.includes(track.id) || liked.includes(track.videoId);

  const toggleLike = (track: Track) => {
    const keys = new Set([track.id, track.videoId]);
    const isLiked = liked.some((id) => keys.has(id));
    setLiked((items) => isLiked
      ? items.filter((id) => !keys.has(id))
      : [track.videoId, ...items.filter((id) => !keys.has(id))]);
    setRemovedLikedIds((items) => isLiked
      ? [...new Set([...items, track.videoId])]
      : items.filter((id) => !keys.has(id)));
    setLikedChanges((items) => {
      const id = track.videoId || track.id;
      const previous = items[id]?.updatedAt || 0;
      return { ...items, [id]: { liked: !isLiked, updatedAt: Math.max(Date.now(), previous + 1) } };
    });
    setSavedLikedTracks((items) => {
      if (isLiked) return items.filter((item) => item.id !== track.id && item.videoId !== track.videoId);
      if (items.some((item) => item.videoId === track.videoId)) return items;
      return [track, ...items.filter((item) => item.videoId !== track.videoId)];
    });
  };

  const warmTrack = useCallback((track: Track) => {
    const warmed = warmedTracksRef.current;
    const now = Date.now();
    if ((warmed.get(track.videoId) || 0) > now) return;
    warmed.delete(track.videoId);
    warmed.set(track.videoId, now + 5 * 60_000);
    if (warmed.size > 128) {
      const oldest = warmed.keys().next().value;
      if (oldest !== undefined) warmed.delete(oldest);
    }
    void fetch(audioTrackActionUrl("prepare", track), { signal: AbortSignal.timeout(TRACK_PREPARE_TIMEOUT_MS) })
      .then((response) => { if (!response.ok) warmed.delete(track.videoId); })
      .catch(() => warmed.delete(track.videoId));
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
      const editedAt = Date.now();
      setPlaylists((items) => items.map((playlist) => playlist.id !== playlistEditorId ? playlist : {
        ...playlist,
        name,
        description,
        coverUrl: playlistCoverUrl || undefined,
        detailsUpdatedAt: Math.max(editedAt, (playlist.detailsUpdatedAt || 0) + 1),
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
      if (activeNav !== "Playlists") {
        setSelectedPlaylistId(playlist.id);
        setSelectedArtist(null);
        setSelectedAlbum(null);
        setAlbumRelease(null);
        setDetailOpen(false);
        setActiveNav("Library");
        setQuery("");
        requestAnimationFrame(() => scrollAreaRef.current?.scrollTo({ top: 0, behavior: "smooth" }));
      }
    }
    setPlaylistName("");
    setPlaylistDescription("");
    setPlaylistCoverUrl("");
    setPlaylistEditorId(null);
    setPlaylistPendingTrack(null);
    setPlaylistEditorError("");
    setPlaylistOpen(false);
    toast.success(playlistEditorId ? "Playlist updated" : "Playlist created", { description: name });
  };

  const focusSearchForPlaylist = () => {
    setPlaylistAddMode(true);
    setPlaylistAddFeedback("");
    setSearchCategory("songs");
    setSearchFocused(true);
    requestAnimationFrame(() => searchShellRef.current?.querySelector<HTMLInputElement>("input")?.focus());
  };

  const finishAddingPlaylistTracks = () => {
    setPlaylistAddMode(false);
    setPlaylistAddFeedback("");
    setSearchFocused(false);
    setSearchCategory("all");
    startSearch("");
    if (selectedPlaylist) updateBrowserRoute({ view: "Library", playlistId: selectedPlaylist.id }, true);
  };

  const playPlaylistTracks = (tracksToPlay: Track[], shuffleFirst = false) => {
    if (!tracksToPlay.length) return;
    const sequence = shuffleFirst || shuffleEnabled ? shuffleCollectionTracks(tracksToPlay) : tracksToPlay;
    if (shuffleFirst) setShuffleEnabled(true);
    void selectTrack(sequence[0], "push", [], "open", false, sequence.slice(1));
  };

  const playFromCollection = (track: Track, collection: Track[]) => {
    const index = collection.findIndex((item) => item.videoId === track.videoId);
    if (index < 0) return;
    void selectTrack(track, "push", [], "open", false, collectionContinuation(collection, index, shuffleEnabled));
  };

  const playSelectedPlaylist = () => {
    if (!selectedPlaylist) return;
    playPlaylistTracks(selectedPlaylist.tracks);
  };

  const playDashboardMix = (mix: DashboardMix, startIndex = 0) => {
    if (!mix.tracks.length) return;
    const startTrack = mix.tracks[startIndex] || mix.tracks[0];
    setDashboardMixId(mix.id);
    void selectTrack(startTrack, "push", [], "open", false, collectionContinuation(mix.tracks, mix.tracks.indexOf(startTrack), shuffleEnabled), "discovery");
  };

  const toggleDashboardMix = (mixId: DashboardMix["id"]) => {
    setDashboardMixId((active) => active === mixId ? null : mixId);
    requestAnimationFrame(() => document.querySelector(".dashboard-mix-detail")?.scrollIntoView({ behavior: "smooth", block: "nearest" }));
  };

  const togglePlaylistTrack = (playlistId: string, track: Track) => {
    const playlist = playlists.find((item) => item.id === playlistId);
    if (!playlist) return;
    const removing = playlist.tracks.some((item) => item.videoId === track.videoId);
    const editedAt = Date.now();
    setPlaylists((items) => items.map((item) => {
      if (item.id !== playlistId) return item;
      return editPlaylistTracks(item, [track], !removing, editedAt);
    }));
    toast.success(removing ? "Removed from playlist" : "Added to playlist", {
      description: `${track.title} · ${playlist.name}`,
      id: `playlist-track-${playlistId}-${track.videoId}`,
    });
  };

  const addTrackToPlaylist = (playlistId: string, track: Track) => {
    const playlist = playlists.find((item) => item.id === playlistId);
    if (!playlist) return;
    if (playlist.tracks.some((item) => item.videoId === track.videoId)) {
      setPlaylistAddFeedback(`${track.title} is already in ${playlist.name}.`);
      return;
    }
    const editedAt = Date.now();
    setPlaylists((items) => items.map((item) => item.id !== playlistId ? item : editPlaylistTracks(item, [track], true, editedAt)));
    setPlaylistAddFeedback(`Added ${track.title} to ${playlist.name}.`);
  };

  const saveTrackToPlaylist = (playlistId: string, track: Track): boolean => {
    const playlist = playlists.find((item) => item.id === playlistId);
    if (!playlist || playlist.tracks.some((item) => item.videoId === track.videoId)) return false;
    const editedAt = Date.now();
    setPlaylists((items) => items.map((item) => item.id !== playlistId ? item : editPlaylistTracks(item, [track], true, editedAt)));
    return true;
  };

  const saveTrackForLater = (track: Track): boolean => {
    const savedList = playlists.find((playlist) => playlist.id.startsWith("listen-later-"));
    if (savedList) return saveTrackToPlaylist(savedList.id, track);
    setPlaylists((items) => [...items, {
      id: `listen-later-${createUiId()}`,
      name: "Listen later",
      description: "Songs you want to play another time.",
      tracks: [track],
      createdAt: Date.now(),
    }]);
    return true;
  };

  const saveTrackForLaterWithToast = (track: Track) => {
    if (saveTrackForLater(track)) toast.success(`${track.title} saved to Listen later.`);
    else toast.info(`${track.title} is already in Listen later.`);
  };

  const shareLink = async (title: string, text: string, url: string) => {
    if (typeof window === "undefined") return;
    if (navigator.share) {
      try {
        await navigator.share({ title, text, url });
        return;
      } catch (error) {
        if (error instanceof DOMException && error.name === "AbortError") return;
      }
    }
    try {
      if (!navigator.clipboard?.writeText) throw new Error("Clipboard unavailable");
      await navigator.clipboard.writeText(url);
      toast.success("Link copied to clipboard");
    } catch {
      window.prompt("Copy this link to share", url);
    }
  };

  const shareTrack = (track: Track) => {
    if (track.localUrl) {
      toast.info("Local files can’t be shared as a Luma link.");
      return;
    }
    const route = buildAppRouteUrl({
      view: "Browse",
      screen: "player",
      trackId: track.videoId,
      trackTitle: track.title,
      trackArtist: track.artist,
      trackAlbum: track.album,
      trackAlbumId: track.albumId,
      trackCover: track.cover,
    });
    const url = new URL(route, window.location.origin).toString();
    void (async () => {
      try {
        if (navigator.clipboard?.writeText) {
          await navigator.clipboard.writeText(url);
        } else {
          const input = document.createElement("textarea");
          input.value = url;
          input.setAttribute("readonly", "");
          input.style.position = "fixed";
          input.style.opacity = "0";
          document.body.appendChild(input);
          input.select();
          const copied = document.execCommand("copy");
          input.remove();
          if (!copied) throw new Error("Clipboard unavailable");
        }
        toast.success("Song link copied");
      } catch {
        toast.error("Could not copy the song link. Check clipboard permissions and try again.");
      }
    })();
  };

  const publishOwnPlaylist = async (playlist: Playlist) => {
    if (!backendReady) {
      setCommunityPlaylistNeedsProfileSetup(false);
      setCommunityPlaylistNotice("Reconnect to Luma before publishing a playlist.");
      return false;
    }
    const activeProfileId = getListenerProfileId();
    const activeProfileIsSynced = listenerProfiles.some((profile) => profile.id === activeProfileId && profile.familySynced);
    if (!googleSessionEmail || !activeProfileIsSynced) {
      setCommunityPlaylistNeedsProfileSetup(true);
      setCommunityPlaylistNotice("To publish, sign in with Google and sync this listener profile.");
      setIdentityNotice("Connect Google and sync this listener profile to publish playlists to the community.");
      return false;
    }
    if (!playlist.tracks.some((track) => !track.localUrl)) {
      setCommunityPlaylistNeedsProfileSetup(false);
      setCommunityPlaylistNotice("Add at least one online song before publishing this playlist.");
      return false;
    }
    setPublishingPlaylistId(playlist.id);
    setCommunityPlaylistNeedsProfileSetup(false);
    setCommunityPlaylistNotice("");
    forgetPublishedPlaylistConflict(activeProfileId, playlist.id);
    try {
      await publishPlaylistRemote(activeProfileId, playlist);
      publishedPlaylistSyncRef.current.set(playlist.id, publicPlaylistSignature(playlist, profileName));
      setPlaylists((items) => items.map((item) => item.id === playlist.id ? { ...item, published: true } : item));
      setCommunityPlaylistRefresh((value) => value + 1);
      setCommunityPlaylistNotice("Playlist published. It is now visible to everyone using Luma.");
      return true;
    } catch (error) {
      setCommunityPlaylistNotice(error instanceof Error ? error.message : "This playlist could not be published.");
      return false;
    } finally {
      setPublishingPlaylistId(null);
    }
  };

  const shareOwnPlaylist = async (playlist: Playlist) => {
    if (!playlist.published) return;
    const url = new URL(buildAppRouteUrl({ view: "Community playlists", playlistId: playlist.id }), window.location.origin).toString();
    await shareLink(playlist.name, `Listen to ${playlist.name} on Luma.`, url);
  };

  const shareCommunityPlaylist = (playlist: PublicPlaylist) => {
    const url = new URL(buildAppRouteUrl({ view: "Community playlists", playlistId: playlist.id }), window.location.origin).toString();
    void shareLink(playlist.name, `Listen to ${playlist.name} on Luma.`, url);
  };

  const saveImportedPlaylist = (imported: ImportedPlaylist) => {
    if (!imported.tracks.length) return;
    const description = `Imported from ${imported.provider === "spotify" ? "Spotify" : "YouTube Music"} · ${imported.sourceUrl}`;
    const existing = playlists.find((item) => item.description === description);
    const existingTrackIds = new Set(existing?.tracks.map((track) => track.videoId || track.id) ?? []);
    const additions = imported.tracks.filter((track) => {
      const id = track.videoId || track.id;
      if (!id || existingTrackIds.has(id)) return false;
      existingTrackIds.add(id);
      return true;
    });
    const playlist: Playlist = existing
      ? editPlaylistTracks(existing, additions, true, Date.now())
      : {
          id: createUiId(),
          name: imported.name.slice(0, 60),
          description,
          coverUrl: imported.tracks[0]?.cover,
          tracks: imported.tracks,
          createdAt: Date.now(),
        };
    setPlaylists((items) => existing
      ? items.map((item) => item.id === existing.id ? playlist : item)
      : [...items, playlist]);
    setSelectedPlaylistId(playlist.id);
    setPlaylistTrackQuery("");
    setPlaylistTrackFilter("all");
    setSelectedArtist(null);
    setSelectedArtistId(null);
    setSelectedAlbum(null);
    setAlbumRelease(null);
    setActiveNav("Library");
    setQuery("");
    setPlaylistImportOpen(false);
    updateBrowserRoute({ view: "Library", playlistId: playlist.id });
    requestAnimationFrame(() => scrollAreaRef.current?.scrollTo({ top: 0, behavior: "smooth" }));
    toast.success(existing ? `“${playlist.name}” was updated` : `“${playlist.name}” is ready in your library`, {
      description: existing
        ? `${additions.length} new ${additions.length === 1 ? "song" : "songs"} added · ${playlist.tracks.length} total${imported.unmatchedCount ? ` · ${imported.unmatchedCount} not found in Luma` : ""}.`
        : `${imported.tracks.length} matched ${imported.tracks.length === 1 ? "song" : "songs"}${imported.unmatchedCount ? ` · ${imported.unmatchedCount} not found` : ""}.`,
    });
  };

  const importYouTubeLikedTracks = (importedTracks: Track[], accountEmail: string) => {
    const uniqueTracks = new Map<string, Track>();
    for (const track of importedTracks) {
      const videoId = track.videoId || track.id;
      if (videoId && !track.localUrl) uniqueTracks.set(videoId, track);
    }
    const additions = [...uniqueTracks.values()];
    if (!additions.length) {
      toast.info("No new songs to add", { description: "All matched YouTube Music likes are already in Favorite Songs." });
      return;
    }

    const importedIds = new Set(additions.flatMap((track) => [track.videoId, track.id]).filter(Boolean));
    setLiked((items) => [...additions.map((track) => track.videoId || track.id), ...items.filter((id) => !importedIds.has(id))]);
    setRemovedLikedIds((items) => items.filter((id) => !importedIds.has(id)));
    setLikedChanges((items) => {
      const updatedAt = Math.max(Date.now(), ...additions.map((track) => items[track.videoId || track.id]?.updatedAt || 0)) + 1;
      const next = { ...items };
      for (const track of additions) {
        const id = track.videoId || track.id;
        next[id] = { liked: true, updatedAt };
      }
      return next;
    });
    setSavedLikedTracks((items) => {
      const byVideoId = new Map(items.map((track) => [track.videoId || track.id, track]));
      for (const track of additions) byVideoId.set(track.videoId || track.id, track);
      return [...byVideoId.values()];
    });
    toast.success(`${additions.length} ${additions.length === 1 ? "song" : "songs"} added to Favorite Songs`, {
      description: `Imported from ${accountEmail}. Your library will sync when Google sync is available.`,
    });
  };

  const openPublicListenerProfile = (profileId: string) => {
    if (!profileId) return;
    setPublicProfileId(profileId);
    setCommunityPlaylistId(null);
    setQuery("");
    setSelectedArtist(null);
    setSelectedArtistId(null);
    setSelectedAlbum(null);
    setAlbumRelease(null);
    setActiveNav("Listener profile");
    setDetailOpen(false);
    setLyricsFocus(false);
    updateBrowserRoute({ view: "Listener profile", publicProfileId: profileId });
    requestAnimationFrame(() => scrollAreaRef.current?.scrollTo({ top: 0, behavior: "smooth" }));
  };

  const openPublicPlaylistFromProfile = (playlistId: string) => {
    setPublicProfileId(null);
    setCommunityPlaylistId(playlistId);
    setQuery("");
    setActiveNav("Community playlists");
    updateBrowserRoute({ view: "Community playlists", playlistId });
    requestAnimationFrame(() => scrollAreaRef.current?.scrollTo({ top: 0, behavior: "smooth" }));
  };

  const unpublishOwnPlaylist = async (playlist: Playlist) => {
    if (!backendReady) {
      setCommunityPlaylistNotice("Reconnect to Luma before changing this playlist.");
      return false;
    }
    setPublishingPlaylistId(playlist.id);
    setCommunityPlaylistNotice("");
    try {
      await unpublishPlaylistRemote(getListenerProfileId(), playlist.id);
      forgetPublishedPlaylistConflict(getListenerProfileId(), playlist.id);
      publishedPlaylistSyncRef.current.delete(playlist.id);
      setPlaylists((items) => items.map((item) => item.id === playlist.id ? { ...item, published: false } : item));
      setCommunityPlaylistRefresh((value) => value + 1);
      setCommunityPlaylistNotice("Playlist unpublished. It is private again.");
      return true;
    } catch (error) {
      setCommunityPlaylistNotice(error instanceof Error ? error.message : "This playlist could not be unpublished.");
      return false;
    } finally {
      setPublishingPlaylistId(null);
    }
  };

  const deleteOwnPlaylist = async (playlist: Playlist) => {
    setPublishingPlaylistId(playlist.id);
    setCommunityPlaylistNotice("");
    try {
      if (playlist.published) {
        if (!backendReady) throw new Error("Reconnect to Luma before deleting a community playlist.");
        await unpublishPlaylistRemote(getListenerProfileId(), playlist.id);
        forgetPublishedPlaylistConflict(getListenerProfileId(), playlist.id);
        publishedPlaylistSyncRef.current.delete(playlist.id);
        setCommunityPlaylistRefresh((value) => value + 1);
      }
      setRemovedPlaylistIds((current) => [...new Set([...current, playlist.id])].slice(-1000));
      setPlaylists((items) => items.filter((item) => item.id !== playlist.id));
      if (selectedPlaylistId === playlist.id) {
        setSelectedPlaylistId(null);
        setActiveNav("Library");
        updateBrowserRoute({ view: "Library" }, true);
      }
      setCommunityPlaylistNotice(`“${playlist.name}” was deleted.`);
      toast.success("Playlist deleted", { description: playlist.name });
      return true;
    } catch (error) {
      const message = error instanceof Error ? error.message : "This playlist could not be deleted.";
      setCommunityPlaylistNotice(message);
      toast.error("Playlist not deleted", { description: message });
      return false;
    } finally {
      setPublishingPlaylistId(null);
    }
  };

  const requestPlaylistVisibility = (playlist: Playlist, action: "publish" | "unpublish" | "delete") => {
    if (playlistActionInFlightRef.current) return;
    playlistActionTriggerRef.current = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    setCommunityPlaylistNotice("");
    setPlaylistVisibilityAction({ id: playlist.id, action });
  };

  const playlistForVisibilityAction = playlists.find((playlist) => playlist.id === playlistVisibilityAction?.id);

  const confirmPlaylistVisibility = async () => {
    if (!playlistVisibilityAction || !playlistForVisibilityAction || playlistActionInFlightRef.current) return;
    playlistActionInFlightRef.current = true;
    try {
      const { action } = playlistVisibilityAction;
      const success = action === "publish" ? await publishOwnPlaylist(playlistForVisibilityAction)
        : action === "unpublish" ? await unpublishOwnPlaylist(playlistForVisibilityAction)
        : await deleteOwnPlaylist(playlistForVisibilityAction);
      if (success) {
        setPlaylistVisibilityAction(null);
        if (action !== "delete") toast.success(action === "publish" ? "Playlist is public" : "Playlist is private", { description: playlistForVisibilityAction.name });
      }
    } finally {
      playlistActionInFlightRef.current = false;
    }
  };

  useEffect(() => {
    const activeProfileId = getListenerProfileId();
    const activeProfileIsSynced = listenerProfiles.some((profile) => profile.id === activeProfileId && profile.familySynced);
    if (!backendReady || !profileReady || !googleSessionEmail || !activeProfileIsSynced) return;
    let active = true;
    const timer = window.setTimeout(() => {
      const syncChangedPublicPlaylists = async () => {
        const profileId = getListenerProfileId();
        const blockedPlaylistIds = readPublishedPlaylistConflicts(profileId);
        for (const playlist of playlists.filter((item) => item.published)) {
          if (!active) return;
          if (blockedPlaylistIds.has(playlist.id)) continue;
          const onlineTracks = playlist.tracks.filter((track) => !track.localUrl);
          if (!onlineTracks.length) {
            try {
              await unpublishPlaylistRemote(profileId, playlist.id);
              forgetPublishedPlaylistConflict(profileId, playlist.id);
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
            await publishPlaylistRemote(profileId, playlist, "update");
            publishedPlaylistSyncRef.current.set(playlist.id, signature);
            if (active) setCommunityPlaylistRefresh((value) => value + 1);
          } catch (error) {
            if (error instanceof PublicPlaylistRequestError && error.status === 404) {
              if (!active || playlistActionInFlightRef.current) continue;
              publishedPlaylistSyncRef.current.delete(playlist.id);
              setPlaylists((items) => items.map((item) => item.id === playlist.id ? { ...item, published: false } : item));
              setCommunityPlaylistRefresh((value) => value + 1);
              setCommunityPlaylistNotice("The public copy was removed. This playlist is private.");
            } else if (isPublishedPlaylistConflict(error)) {
              rememberPublishedPlaylistConflict(profileId, playlist.id);
              blockedPlaylistIds.add(playlist.id);
            } else if (active) {
              setCommunityPlaylistNotice(error instanceof Error ? error.message : "A published playlist could not sync its latest changes.");
            }
          }
        }
      };
      void syncChangedPublicPlaylists();
    }, 850);
    return () => {
      active = false;
      window.clearTimeout(timer);
    };
  }, [backendReady, googleSessionEmail, listenerProfiles, playlists, profileName, profileReady]);

  const playCommunityPlaylist = (playlist: PublicPlaylist, startIndex: number) => {
    const startTrack = playlist.tracks[startIndex];
    if (!startTrack) return;
    void selectTrack(startTrack, "push", [], "open", false, collectionContinuation(playlist.tracks, startIndex, shuffleEnabled));
  };

  const addCommunityPlaylistToLibrary = (playlist: PublicPlaylist, createdAt: number) => {
    const copy: Playlist = {
      id: createUiId(),
      name: playlist.name,
      description: playlist.description,
      coverUrl: playlist.coverUrl || undefined,
      tracks: playlist.tracks.map((track) => ({ ...track, localUrl: undefined })),
      createdAt,
    };
    setPlaylists((items) => [...items, copy]);
    openPlaylist(copy.id);
    setCommunityPlaylistNotice("Playlist added to your library.");
  };

  const openLikedSongs = () => {
    setPlaylistAddMode(false);
    updateBrowserRoute({ view: "Library" });
    setSelectedPlaylistId(null);
    setPlaylistTrackQuery("");
    setPlaylistTrackFilter("all");
    setActiveNav("Library");
    setQuery("");
    requestAnimationFrame(() => scrollAreaRef.current?.scrollTo({ top: 0, behavior: "smooth" }));
  };

  const openPlaylist = (id: string) => {
    setPlaylistAddMode(false);
    updateBrowserRoute({ view: "Library", playlistId: id });
    setSelectedPlaylistId(id);
    setPlaylistTrackQuery("");
    setPlaylistTrackFilter("all");
    setSelectedArtist(null);
    setSelectedArtistId(null);
    setSelectedAlbum(null);
    setAlbumRelease(null);
    setAlbumReturnContext(null);
    setPlaybackReturnContext(null);
    setDetailOpen(false);
    setLyricsFocus(false);
    setActiveNav("Library");
    setQuery("");
    requestAnimationFrame(() => scrollAreaRef.current?.scrollTo({ top: 0, behavior: "smooth" }));
  };

  const navigate = (destination: string) => {
    const offlineViews = new Set(["Downloads", "Local Files", "Library", "Favorite Songs", "Recently Played", "Playlists", "Profile", "Studio"]);
    if (maintenanceMode.enabled && !offlineViews.has(destination)) {
      toast.info("Luma is being updated", {
        description: "Online sections will return when maintenance is complete. Downloads and local files remain available.",
        id: "luma-maintenance-action",
      });
      destination = "Downloads";
    }
    setPlaylistAddMode(false);
    updateBrowserRoute({ view: destination as AppView });
    setCommunityPlaylistId(null);
    setCommunityQuery("");
    setAlbumReturnContext(null);
    setPlaybackReturnContext(null);
    if (destination !== "Library") setSelectedPlaylistId(null);
    setQuery("");
    setSelectedArtist(null);
    setSelectedArtistId(null);
    setSelectedAlbum(null);
    setAlbumRelease(null);
    setActiveNav(destination);
    if (destination === "Songs") setSongsCollection("for-you");
    setDetailOpen(false);
    setLyricsFocus(false);
    setScrollRestore({ top: 0 });
    if (destination === "Albums") setAlbumLimit(17);
    if (destination === "Songs") setSongsLimit(60);
    if (destination === "Artists") setArtistLimit(12);
    if (destination === "Radio") {
      setRadioStyle("For you");
      setRadioStyleTracks([]);
      setRadioStyleError("");
      setRadioLimit(8);
    }
    if (destination === "Library" || destination === "Favorite Songs") setSelectedPlaylistId(null);
  };

  const restorePlaybackSource = useCallback((context: PlaybackReturnContext) => {
    setDetailOpen(false);
    setLyricsFocus(false);
    setPlaybackReturnContext(null);
    setSearchFocused(false);
    setActiveNav(context.activeNav);
    setSongsCollection(context.songsCollection);
    setQuery(context.query);
    setSearching(Boolean(context.query.trim()));
    setSearchRequestId((id) => id + 1);
    setSearchError(null);
    setSearchCategory(context.searchCategory);
    setSearchPage(context.searchPage);
    setSelectedArtist(context.selectedArtist);
    setSelectedArtistId(context.selectedArtistId);
    setSelectedAlbum(context.selectedAlbum);
    setAlbumRelease(context.albumRelease);
    setAlbumReturnContext(context.albumReturnContext);
    setSelectedPlaylistId(context.selectedPlaylistId);
    setCommunityPlaylistId(context.communityPlaylistId);
    setCommunityQuery(context.communityQuery);
    setPublicProfileId(context.publicProfileId);
    setPlaylistAddMode(context.playlistAddMode);
    setPlaylistTrackQuery(context.playlistTrackQuery);
    setPlaylistTrackFilter(context.playlistTrackFilter);
    setScrollRestore({ top: context.scrollTop, focusHeading: true });
  }, []);

  const returnFromPlayback = () => {
    if (playbackBackPendingRef.current) return;
    const sourceId = window.history.state?.lumaPlaybackPlayer;
    if (typeof sourceId === "string" && sourceId && window.history.length > 1) {
      playbackBackPendingRef.current = true;
      window.history.back();
      return;
    }
    if (playbackReturnContext) {
      restorePlaybackSource(playbackReturnContext);
      updateBrowserRoute(playbackSourceRoute(playbackReturnContext), true);
      return;
    }
    setDetailOpen(false);
    setLyricsFocus(false);
    setSearchFocused(false);
    setActiveNav("Browse");
    setQuery("");
    setScrollRestore({ top: 0 });
    updateBrowserRoute({ view: "Browse" }, true);
  };

  const openNowPlaying = () => showPlaybackView();
  const openLyrics = () => showPlaybackView(true);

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
    setDetailOpen(false);
    setLyricsFocus(false);
    setPlaylistAddMode(false);
    setPlaybackReturnContext(null);
    setSearchFocused(false);
    setSearchPage(1);
    setSearchCategory("all");
    setSearchError(null);
    setSearchRequestId((id) => id + 1);
    setSearching(true);
    setQuery(artist);
    setScrollRestore({ top: 0 });
    updateBrowserRoute({ view: "Artists", query: artist, artistName: artist, artistId });
  };

  const openAlbum = (album: SearchEntity) => {
    const fromPlayer = parseAppRouteUrl(window.location.search).screen === "player";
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
      fromPlayer,
    });
    setDetailOpen(false);
    setLyricsFocus(false);
    setSelectedAlbum(album);
    const cachedRelease = albumCacheRef.current.get(album.id);
    setAlbumRelease(cachedRelease || null);
    setAlbumLoading(!cachedRelease);
    setAlbumError(null);
    setActiveNav("Albums");
    setSearchFocused(false);
    setScrollRestore({ top: 0 });
  };

  const returnFromAlbum = () => {
    const context = albumReturnContext;
    if (context?.fromPlayer) {
      window.history.back();
      return;
    }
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
    setScrollRestore({ top: context.scrollTop });
  };

  useEffect(() => {
    const restoreRoute = () => {
      playbackBackPendingRef.current = false;
      const route = parseAppRouteUrl(window.location.search);
      const history = window.history.state;
      const sourcePosition = !route.screen && history?.lumaPlaybackSourcePosition;
      const source = !route.screen && playbackOriginsRef.current.get(history?.lumaPlaybackSource);
      if (source) {
        restorePlaybackSource(source);
        return;
      }
      setSongsCollection(route.songsCollection || "for-you");
      if (route.trackId && !audioRef.current?.getAttribute("src")) {
        const sharedTrack = availableTracksRef.current.find((track) => track.videoId === route.trackId) || {
          id: route.trackId,
          videoId: route.trackId,
          title: route.trackTitle || "Shared track",
          artist: route.trackArtist || "",
          album: route.trackAlbum || "",
          albumId: route.trackAlbumId,
          cover: route.trackCover || "",
          color: "",
          duration: "",
        } satisfies Track;
      const normalizedSharedTrack = { ...sharedTrack, ...normalizeTrackAudioMetadata(sharedTrack) };
      setCurrent(normalizedSharedTrack);
      currentRef.current = normalizedSharedTrack;
      }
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
      const category = sourcePosition?.searchCategory;
      setSearchCategory(category === "songs" || category === "artists" || category === "albums" ? category : "all");
      const page = sourcePosition?.searchPage;
      setSearchPage(Number.isInteger(page) && page >= 1 && page <= 3 ? page : 1);
      setSearching(Boolean(route.query?.trim()));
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
      setPlaylistAddMode(false);
      setSelectedPlaylistId(route.view === "Community playlists" ? null : route.playlistId || null);
      setCommunityPlaylistId(route.view === "Community playlists" ? route.playlistId || null : null);
      setPublicProfileId(route.view === "Listener profile" ? route.publicProfileId || null : null);
      setDetailOpen(route.screen === "player");
      setLyricsFocus(Boolean(route.screen === "player" && route.lyrics));
      setPlaybackReturnContext(route.screen ? playbackOriginsRef.current.get(history?.lumaPlaybackPlayer) ?? null : null);
      setPlaylistTrackQuery("");
      setPlaylistTrackFilter("all");
      const top = sourcePosition?.scrollTop;
      setScrollRestore({ top: Number.isFinite(top) && top >= 0 ? top : 0, focusHeading: Boolean(sourcePosition) });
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
  }, [restorePlaybackSource, updateBrowserRoute]);

  const openTrackAlbum = (track: Track) => {
    if (track.albumId) {
      openAlbum({ type: "album", id: track.albumId, title: track.album || track.title, artist: track.artist, cover: track.cover });
      return;
    }
    startSearch(`${track.album} ${track.artist}`.trim());
  };

  const chooseSearchSuggestion = (suggestion: SearchSuggestion) => {
    setSearchFocused(playlistAddMode && suggestion.kind === "track");
    setSearchActiveIndex(-1);
    if (suggestion.kind === "track") {
      if (playlistAddMode && selectedPlaylist) {
        addTrackToPlaylist(selectedPlaylist.id, suggestion.track);
        requestAnimationFrame(() => searchShellRef.current?.querySelector<HTMLInputElement>("input")?.focus());
        return;
      }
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

  const acknowledgeMaintenanceNotice = (notice: NonNullable<LumaMaintenanceState["history"]>[number]) => {
    const noticeId = notice.id || maintenanceNotificationKey(notice);
    try { localStorage.setItem(`luma-maintenance-notice-read:${noticeId}`, "1"); } catch { /* Keep the acknowledgement for this session. */ }
    setMaintenanceReadIds((current) => current.includes(noticeId) ? current : [...current, noticeId]);
    setMaintenanceExpandedId("");
  };

  const markCommunityNotificationRead = (item: import("@/features/music/domain/models").PublicPlaylistSummary) => {
    const key = communityNotificationKey(item);
    const next = new Set(communityReadKeysRef.current);
    next.add(key);
    communityReadKeysRef.current = next;
    setCommunityNotificationReadKeys([...next]);
    const identity = googleEmail.trim().toLocaleLowerCase() || readSelectedListenerProfileId() || "guest";
    try {
      localStorage.setItem(`luma-community-feed:${identity}`, JSON.stringify({
        knownIds: [...seenCommunityNotificationsRef.current].slice(-240),
        items: communityNotifications,
        readIds: [...next].slice(-160),
      }));
    } catch { /* The visible read state remains until this session ends. */ }
  };

  const markTicketNotificationRead = (reportId: string) => {
    const state = ticketNotificationStateRef.current;
    if (!state) return;
    state.unreadIds.delete(reportId);
    try {
      localStorage.setItem(state.storageKey, JSON.stringify({
        knownIds: [...state.knownIds].slice(-200),
        unreadIds: [...state.unreadIds].slice(-100),
      }));
    } catch { /* Keep the ticket readable in this session if storage is unavailable. */ }
    setTicketNotificationView((view) => view.email === state.email
      ? { ...view, reports: view.reports.filter((report) => report.id !== reportId) }
      : view);
  };

  const acknowledgeReporterUpdate = async (update: UserReportUpdate) => {
    if (!reporterProfileId || update.readAt) return;
    try {
      await markMyReportUpdatesRead(reporterProfileId, [update.id]);
      const readAt = new Date().toISOString();
      setReporterUpdateView((view) => view.profileId === reporterProfileId
        ? { ...view, updates: view.updates.map((item) => item.id === update.id ? { ...item, readAt } : item) }
        : view);
    } catch {
      toast.error("Could not mark this ticket update as read. Try again when Luma is online.");
    }
  };

  const markAllNotificationsRead = () => {
    setNotificationsRead(true);
    setGoogleSyncNoticeRead(true);
    const communityReadKeys = communityNotifications.map(communityNotificationKey);
    communityReadKeysRef.current = new Set(communityReadKeys);
    setCommunityNotificationReadKeys(communityReadKeys);
    const identity = googleEmail.trim().toLocaleLowerCase() || readSelectedListenerProfileId() || "guest";
    try {
      localStorage.setItem(`luma-community-feed:${identity}`, JSON.stringify({
        knownIds: [...seenCommunityNotificationsRef.current].slice(-240),
        items: communityNotifications,
        readIds: communityReadKeys.slice(-160),
      }));
    } catch { /* Keep the read state active for this session. */ }
    setReleaseNoticeRead(true);
    try { localStorage.setItem(`luma-release-seen:${RELEASE_VERSION}:${readSelectedListenerProfileId() || "guest"}`, "1"); } catch { /* Keep current read state. */ }
    const allMaintenanceRead = maintenanceHistory.map((notice) => notice.id || maintenanceNotificationKey(notice));
    allMaintenanceRead.forEach((id) => { try { localStorage.setItem(`luma-maintenance-notice-read:${id}`, "1"); } catch { /* The in-memory read state remains. */ } });
    setMaintenanceReadIds(allMaintenanceRead);
    setMaintenanceExpandedId("");
    const unreadReporterIds = reporterUpdates.filter((update) => !update.readAt).map((update) => update.id);
    if (reporterProfileId && unreadReporterIds.length) {
      const readAt = new Date().toISOString();
      setReporterUpdateView((view) => view.profileId === reporterProfileId
        ? { ...view, updates: view.updates.map((item) => item.readAt ? item : { ...item, readAt }) }
        : view);
      void markMyReportUpdatesRead(reporterProfileId).catch(() => {
        toast.error("Ticket updates could not be marked as read. They will appear again after reconnecting.");
      });
    }
    const reportState = ticketNotificationStateRef.current;
    if (reportState) {
      reportState.unreadIds.clear();
      try {
        window.localStorage.setItem(reportState.storageKey, JSON.stringify({
          knownIds: [...reportState.knownIds].slice(-200),
          unreadIds: [],
        }));
      } catch { /* The read state remains active for this session. */ }
      setTicketNotificationView({ email: reportState.email, reports: [] });
    }
  };

  const toggleMaintenanceMode = async () => {
    if (!canManageMaintenance || maintenanceBusy) return;
    setMaintenanceBusy(true);
    try {
      const enabled = !maintenanceMode.enabled;
      const message = enabled
        ? maintenanceMessageDraft.trim() || "Luma is being updated. Please wait before starting another online track."
        : "The update is complete. Online listening and account features are available again.";
      const next = await saveMaintenanceState(enabled, message);
      applyMaintenanceState(next);
    } catch (error) {
      toast.error(error instanceof Error ? error.message : "Could not update maintenance mode.");
    } finally {
      setMaintenanceBusy(false);
    }
  };

  const refreshFeed = async () => {
    if (maintenanceMode.enabled || !navigator.onLine || recommendationsLoading) return;
    setRecommendationsError("");
    setRecommendationsLoading(true);
    if (!backendReady) {
      try {
        const response = await fetch(`${localAudioApi()}/health`, { cache: "no-store", signal: AbortSignal.timeout(4_000) });
        if (!response.ok) throw new Error("Music service unavailable");
        setBackendReady(true);
      } catch {
        setRecommendationsError("Couldn’t reach the music service. Try again in a moment.");
        setRecommendationsLoading(false);
        return;
      }
    }
    setDiscoverySalt(createUiId());
  };

  const loadMoreRecommendations = async () => {
    if (maintenanceMode.enabled || moreRecommendationsLoading || !backendReady || !navigator.onLine) return;
    setMoreRecommendationsLoading(true);
    const seed = tasteSeeds.length ? tasteSeeds.join("|") : current.artist;
    const seedIds = tasteSeedTracks.map((track) => track.videoId).join(",") || current.videoId;
    const excluded = [...new Set([
      current.videoId,
      ...recommendations.map((track) => track.videoId),
      ...listeningHistory.map((item) => item.track.videoId),
      ...playbackHistory.map((track) => track.videoId),
    ])].slice(-120).join(",");
    const knownRecordings = new Set([
      current,
      ...recommendations,
      ...listeningHistory.map((item) => item.track),
      ...playbackHistory,
    ].map(trackRecordingKey));
    try {
      const response = await fetch(`${localAudioApi()}/recommend?seed=${encodeURIComponent(seed)}&seedId=${encodeURIComponent(seedIds)}&exclude=${encodeURIComponent(excluded)}`, { signal: AbortSignal.timeout(12_000) });
      const payload = await response.json() as { tracks?: ApiTrack[] };
      if (!response.ok) throw new Error("Recommendations unavailable");
      const incoming = mapApiTracks(payload.tracks || []);
      const freshTracks: Track[] = [];
      for (const track of incoming) {
        const identity = trackRecordingKey(track);
        if (knownRecordings.has(identity)) continue;
        knownRecordings.add(identity);
        freshTracks.push(track);
      }
      if (!freshTracks.length) {
        setRecommendationsExhausted(true);
      } else {
        setRecommendationsExhausted(false);
        setRecommendations((previous) => uniqueRecordingTracks([...previous, ...freshTracks]).slice(0, 120));
      }
    } catch {
      toast.error("Couldn’t load more songs", { description: "Try Show more songs again when you’re connected.", id: "luma-more-recommendations" });
    } finally {
      setMoreRecommendationsLoading(false);
    }
  };

  const loadMoreDashboardSuggestions = () => {
    const nextLimit = dashboardSuggestionLimit + 8;
    setDashboardSuggestionLimit(nextLimit);
    if (dashboardSuggestedTracks.length <= nextLimit && backendReady && !recommendationsLoading && !recommendationsExhausted) {
      void loadMoreRecommendations();
    }
  };

  const loadMoreSongs = () => {
    setSongsLimit((limit) => limit + 60);
    if (backendReady && !recommendationsLoading && !recommendationsExhausted) void loadMoreRecommendations();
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
      const response = await fetch(`${localAudioApi()}/mood-playlists?params=${encodeURIComponent(category.id)}`, { signal: AbortSignal.timeout(12_000) });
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
      if (artistCarouselRef.current) {
        artistCarouselRef.current.scrollLeft = 0;
        setArtistScroll(readCarouselPosition(artistCarouselRef.current));
      }
    });
    return () => cancelAnimationFrame(frame);
  }, [activeNav, detailOpen, popularArtists, recommendations]);

  const startRadio = async (seedTrack: Track) => {
    setShuffleEnabled(true);
    const request = ++playbackRequestRef.current;
    try {
      const response = await fetch(`${localAudioApi()}/recommend?seed=${encodeURIComponent(seedTrack.artist)}&seedId=${encodeURIComponent(seedTrack.videoId)}&exclude=${encodeURIComponent(seedTrack.videoId)}`);
      const payload = await response.json() as { tracks?: ApiTrack[] };
      if (request !== playbackRequestRef.current) return;
      if (response.ok) {
        const stationTracks = mapApiTracks(payload.tracks || []).filter((track) => track.videoId !== seedTrack.videoId);
        await selectTrack(seedTrack, "push", stationTracks, "open");
        return;
      }
    } catch {
      // Start the seed even if the station cannot be expanded immediately.
    }
    if (request === playbackRequestRef.current) void selectTrack(seedTrack);
  };

  const playShuffle = () => {
    const pool = results.length ? results : catalog;
    if (!pool.length) return;
    if (activeNav === "Songs" && songsCollection !== "for-you") {
      playPlaylistTracks(pool, true);
      return;
    }
    setShuffleEnabled(true);
    void selectTrack(pool[Math.floor(Math.random() * pool.length)]);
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
      if (loadedTracks.length) moodCacheRef.current.set(category.id, loadedTracks);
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

  const publishOfflineTransferProgress = useCallback((trackId: string, message: string) => {
    const now = performance.now();
    const previous = offlineProgressGateRef.current;
    if (!shouldPublishOfflineProgress(previous, trackId, now)) return;
    offlineProgressGateRef.current = { trackId, lastPublishedAt: now };
    setOfflineTransfer(message);
  }, []);

  const saveTrackOffline = useCallback(async (track: Track) => {
    if (track.localUrl || hasOfflineTrack(track.videoId) || offlineDownloadLocksRef.current.has(track.videoId)) return;
    if (!navigator.onLine) {
      setOfflineTransfer("Connect to download music first.");
      return;
    }
    offlineDownloadLocksRef.current.add(track.videoId);
    setDownloadingTrackIds((currentIds) => new Set(currentIds).add(track.videoId));
    offlineProgressGateRef.current = { trackId: track.videoId, lastPublishedAt: performance.now() };
    setOfflineTransfer(`Saving ${track.title}…`);
    try {
      await downloadTrack(track, (bytesLoaded, bytesTotal) => {
        publishOfflineTransferProgress(track.videoId, bytesTotal > 0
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
    }
  }, [publishOfflineTransferProgress, refreshOfflineLibrary]);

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
    offlineProgressGateRef.current = { trackId: pendingTracks[0].videoId, lastPublishedAt: performance.now() };
    try {
      await downloadTracks(pendingTracks, (completed, total, track, bytesLoaded, bytesTotal) => {
        const progress = `${Math.min(completed + (bytesLoaded && bytesTotal ? bytesLoaded / bytesTotal : 0), total).toFixed(bytesLoaded && bytesTotal ? 1 : 0)} of ${total}`;
        const size = bytesLoaded > 0 ? ` · ${offlineStorageLabel(bytesLoaded)}${bytesTotal > 0 ? ` of ${offlineStorageLabel(bytesTotal)}` : " received"}` : "";
        publishOfflineTransferProgress(track.videoId, `Saving ${progress} · ${track.title}${size}`);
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
      offlineCollectionBusyRef.current = false;
      setOfflineCollectionBusy(false);
    }
  }, [likedTracks, publishOfflineTransferProgress, refreshOfflineLibrary, selectedPlaylist]);

  const removeSavedTrack = useCallback(async (track: Track) => {
    await removeOfflineTrack(track.videoId);
    refreshOfflineLibrary();
  }, [refreshOfflineLibrary]);


  useEffect(() => {
    const controller = new AbortController();
    let active = true;
    let inFlight = false;
    const checkSession = async () => {
      if (!active || inFlight || googleReconnectInFlightRef.current || document.visibilityState === "hidden") return;
      inFlight = true;
      const revision = googleSessionRevisionRef.current;
      try {
        const session = await fetchGoogleSession(controller.signal);
        if (!active || revision !== googleSessionRevisionRef.current || googleReconnectInFlightRef.current) return;
        const email = session.authenticated ? session.email || "" : "";
        setGoogleSessionEmail((current) => current === email ? current : email);
        if (email) clearGoogleSessionExpired();
      } catch (error) {
        // Keep the last known account state on transient failures. Authentication
        // errors are surfaced once and only checked again on an explicit browser event.
        if (!active || controller.signal.aborted || revision !== googleSessionRevisionRef.current || googleReconnectInFlightRef.current) return;
        if (error instanceof ListenerProfileRequestError && isGoogleSessionExpired(error.status, error.code, error.message)) markGoogleSessionExpired();
      } finally {
        inFlight = false;
      }
    };
    const refreshWhenAvailable = () => {
      if (document.visibilityState !== "visible") return;
      void checkSession();
    };
    const onGoogleSessionExpired = () => markGoogleSessionExpired();
    void checkSession();
    window.addEventListener("online", refreshWhenAvailable);
    window.addEventListener("focus", refreshWhenAvailable);
    window.addEventListener("luma:google-session-expired", onGoogleSessionExpired);
    document.addEventListener("visibilitychange", refreshWhenAvailable);
    return () => {
      active = false;
      controller.abort();
      window.removeEventListener("online", refreshWhenAvailable);
      window.removeEventListener("focus", refreshWhenAvailable);
      window.removeEventListener("luma:google-session-expired", onGoogleSessionExpired);
      document.removeEventListener("visibilitychange", refreshWhenAvailable);
    };
  }, [clearGoogleSessionExpired, markGoogleSessionExpired]);

  useEffect(() => {
    if (!profileOpen && !settingsOpen) return;
    const controller = new AbortController();
    const revision = googleSessionRevisionRef.current;
    let active = true;
    void fetchGoogleSession(controller.signal)
      .then((session) => {
        if (!active || revision !== googleSessionRevisionRef.current || googleReconnectInFlightRef.current) return;
        const email = session.authenticated ? session.email || "" : "";
        setGoogleSessionEmail(email);
        if (email) clearGoogleSessionExpired();
      })
      .catch((error: unknown) => {
        if (!active || controller.signal.aborted || revision !== googleSessionRevisionRef.current) return;
        if (error instanceof ListenerProfileRequestError && isGoogleSessionExpired(error.status, error.code, error.message)) markGoogleSessionExpired();
      });
    return () => {
      active = false;
      controller.abort();
    };
  }, [clearGoogleSessionExpired, markGoogleSessionExpired, profileOpen, settingsOpen]);

  useEffect(() => {
    selectTrackRef.current = selectTrack;
  }, [selectTrack]);

  useEffect(() => {
    stepTrackRef.current = stepTrack;
  }, [stepTrack]);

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
    const incomingSharedTrackId = parseAppRouteUrl(window.location.search).trackId;
    const applySavedProfile = (saved: SavedProfile | null) => {
      if (!mounted || !saved) return;
      try {
        if (saved?.liked?.every((id) => typeof id === "string")) {
          setLiked(saved.liked.map((id) => legacySeedTrackIds[id] || id));
        }
        if (Array.isArray(saved?.removedLikedIds)) setRemovedLikedIds(saved.removedLikedIds.filter((id) => typeof id === "string"));
        if (saved?.likedChanges && typeof saved.likedChanges === "object") setLikedChanges(saved.likedChanges);
        if (Array.isArray(saved?.likedTracks)) setSavedLikedTracks(saved.likedTracks.map(normalizeSavedTrack));
        let restoredCurrent = currentRef.current;
        let restoredFromRecent = false;
        // A shared track URL is an explicit navigation request. Do not replace
        // it with the listener's last-played track while hydrating their profile.
        if (!incomingSharedTrackId && saved?.current && typeof saved.current.videoId === "string" && typeof saved.current.title === "string") {
          const history = Array.isArray(saved.listeningHistory) ? saved.listeningHistory : [];
          const latestPlay = history
            .filter((item) => item?.track?.videoId && item?.track?.title && !item.track.localUrl && Number.isFinite(item.lastPlayed))
            .sort((left, right) => right.lastPlayed - left.lastPlayed)[0];
          const currentPlay = history.find((item) => item?.track?.videoId === saved.current?.videoId);
          const savedCursorMatches = Number.isInteger(saved.historyCursor)
            && saved.playbackHistory?.[Number(saved.historyCursor)]?.videoId === saved.current.videoId;
          const savedCurrentIsStale = Boolean(!savedCursorMatches && latestPlay && latestPlay.track.videoId !== saved.current.videoId
            && latestPlay.lastPlayed > (currentPlay?.lastPlayed || 0));
          restoredFromRecent = savedCurrentIsStale;
          restoredCurrent = normalizeSavedTrack(savedCurrentIsStale ? latestPlay.track : saved.current);
          const normalizedCurrent = { ...restoredCurrent, ...normalizeTrackAudioMetadata(restoredCurrent) };
          setCurrent(normalizedCurrent);
          currentRef.current = normalizedCurrent;
        }
        markTracksPlayed([restoredCurrent.videoId]);
        if (typeof saved?.volume === "number" && saved.volume >= 0 && saved.volume <= 100) setVolume(saved.volume);
        if (typeof saved?.profileName === "string" && saved.profileName.trim()) {
          setProfileName(saved.profileName.slice(0, 60));
          setProfileDraft(saved.profileName.slice(0, 60));
        }
        if (typeof saved?.profileEmail === "string") setProfileEmail(saved.profileEmail.slice(0, 120));
        if (typeof saved?.profileAvatar === "string") setProfileAvatar(saved.profileAvatar);
        if (typeof saved?.publicProfileEnabled === "boolean") setPublicProfileEnabled(saved.publicProfileEnabled);
        if (typeof saved?.googleEmail === "string") setGoogleEmail(saved.googleEmail.slice(0, 120));
        if (typeof saved?.profileAccent === "string" && profileColors.includes(saved.profileAccent)) setProfileAccent(saved.profileAccent);
        const deviceTheme = localStorage.getItem("luma-theme-mode");
        if (deviceTheme === "dark" || deviceTheme === "light") setDarkMode(deviceTheme === "dark");
        else if (typeof saved?.darkMode === "boolean") setDarkMode(saved.darkMode);
        if (typeof saved?.notificationsRead === "boolean") setNotificationsRead(saved.notificationsRead);
        const restoredRemovedPlaylistIds = Array.isArray(saved?.removedPlaylistIds)
          ? [...new Set(saved.removedPlaylistIds.filter((id) => typeof id === "string" && id.trim()))].slice(-1000)
          : [];
        setRemovedPlaylistIds(restoredRemovedPlaylistIds);
        if (Array.isArray(saved?.playlists)) {
          const removed = new Set(restoredRemovedPlaylistIds);
          setPlaylists(saved.playlists.filter((playlist) => playlist?.id && playlist?.name && Array.isArray(playlist.tracks) && !removed.has(playlist.id)).map((playlist) => ({
            ...playlist,
            tracks: playlist.tracks.map(normalizeSavedTrack),
          })));
        }
        if (Array.isArray(saved?.upNext)) {
          const restoredQueue = uniqueRecordingTracks(
            saved.upNext.filter((track) => track?.videoId && track?.title).map(normalizeSavedTrack),
            [restoredCurrent],
          ).slice(0, 1000);
          const fixed = saved.queueIsFixedSelection === true || saved.queueIsLikedCollection === true;
          commitQueueMode(saved.queueManuallyCleared === true ? "manual" : fixed ? "collection" : "discovery");
          const savedManualIds = Array.isArray(saved.manualQueueVideoIds)
            ? saved.manualQueueVideoIds.filter((value): value is string => typeof value === "string")
            : fixed ? [] : restoredQueue.map((track) => track.videoId);
          commitUpNext(restoredQueue, savedManualIds);
        }
        if (Array.isArray(saved?.listeningHistory)) {
          const restoredListeningHistory = normalizeListeningHistory(
            saved.listeningHistory.filter((item) => item?.track?.videoId && Number.isFinite(item.plays)),
            Array.isArray(saved.playbackHistory) ? saved.playbackHistory : [],
          ).map((item) => ({ ...item, track: normalizeSavedTrack(item.track) }))
            .slice(0, 60);
          markTracksPlayed(restoredListeningHistory.map((item) => item.track.videoId));
          setListeningHistory(restoredListeningHistory);
        }
        const restoredPlaybackHistory = Array.isArray(saved.playbackHistory)
          ? saved.playbackHistory.filter((track) => track?.videoId && track?.title).map(normalizeSavedTrack).slice(-50)
          : [];
        markTracksPlayed(restoredPlaybackHistory.map((track) => track.videoId));
        const sessionHistory = restoredPlaybackHistory.length ? [...restoredPlaybackHistory] : [restoredCurrent];
        if (restoredFromRecent && sessionHistory[sessionHistory.length - 1]?.videoId !== restoredCurrent.videoId) {
          sessionHistory.push(restoredCurrent);
        }
        const sessionCursor = restoredFromRecent
          ? sessionHistory.length - 1
          : Math.min(Math.max(0, Number.isInteger(saved.historyCursor) ? Number(saved.historyCursor) : sessionHistory.length - 1), sessionHistory.length - 1);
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
      let disconnectedIds: string[] = [];
      try {
        const stored = JSON.parse(localStorage.getItem("luma-disconnected-google-profiles") || "[]");
        if (Array.isArray(stored)) disconnectedIds = stored.filter((id): id is string => typeof id === "string");
      } catch { /* Continue with the locally available profiles. */ }
      const profiles = readListenerProfiles().filter((profile) =>
        !disconnectedIds.includes(profile.id) && (profile.deviceId === deviceId || profile.syncPending || profile.id === selectedId),
      );
      queueMicrotask(() => { if (mounted) setListenerProfiles(profiles); });
      let selectedListenerId = selectedId;
      if (!selectedListenerId && disconnectedIds.length === 0 && hasLegacyListenerData()) selectedListenerId = getListenerProfileId();
      if (!selectedListenerId && profiles.length <= 1 && disconnectedIds.length === 0) {
        selectedListenerId = profiles[0]?.id || getListenerProfileId();
      }
      if (selectedListenerId && !hasActiveListenerSession(selectedListenerId) && profiles.length <= 1) {
        window.localStorage.setItem(LISTENER_ID_KEY, selectedListenerId);
        window.sessionStorage.setItem(LISTENER_SESSION_KEY, selectedListenerId);
      }
      const sessionProfileSelected = Boolean(selectedListenerId && hasActiveListenerSession(selectedListenerId));
      listenerId = sessionProfileSelected ? selectedListenerId : null;

      if (!sessionProfileSelected) {
        queueMicrotask(() => { if (mounted) setProfileSelectionRequired(true); });
      } else if (listenerId) {
        queueMicrotask(() => { if (mounted) setProfileSelectionRequired(false); });
        const localProfile = localStorage.getItem(`luma-profile:${listenerId}`)
          || (profiles.length <= 1 ? localStorage.getItem("luma-profile") : null);
        const localAccent = profiles.find((profile) => profile.id === listenerId)?.profileAccent;
        const savedLocalProfile = JSON.parse(localProfile || "null") as SavedProfile | null;
        applySavedProfile(savedLocalProfile);
        const storedIdentity = readListenerIdentity(listenerId);
        queueMicrotask(() => {
          if (!mounted) return;
          if (!profileColors.includes(savedLocalProfile?.profileAccent || "") && localAccent && profileColors.includes(localAccent)) {
            setProfileAccent(localAccent);
          }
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
              ? { ...local, googleLinked: remote.googleLinked, familySynced: remote.familySynced }
              // A remote profile is authoritative even when its photo is
              // intentionally empty. Falling back to stale device data can
              // make two family listeners display the same avatar.
              : { ...remote, avatarDataUrl: remote.avatarDataUrl, syncPending: false };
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
              await saveListenerProfileRemote({ ...profile, profileAccent: profile.profileAccent || profileColors[0] });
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

      // The retry below merges pending device changes with the server.
      // Hydrating from the server first would overwrite the queued snapshot.
      const libraryPending = listenerId && localStorage.getItem(`${PENDING_LIBRARY_SYNC_PREFIX}${listenerId}`);
      if (!libraryPending && savedProfile?.profile && Object.keys(savedProfile.profile).length) {
        applySavedProfile(savedProfile.profile);
      }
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
      if (event.code !== "Space" || event.repeat || event.defaultPrevented) return;
      const target = event.target;
      if (target instanceof Element && target.closest("input, textarea, select, button, [role='button'], [role='slider'], [role='textbox'], [contenteditable='true']")) return;
      event.preventDefault();
      togglePlaybackRef.current();
    };
    const ua = window.navigator.userAgent || "";
    const iosDetected = /iPad|iPhone|iPod/.test(ua) || (window.navigator.platform === "MacIntel" && window.navigator.maxTouchPoints > 1);
    const standaloneDetected = window.matchMedia("(display-mode: standalone)").matches || Boolean((window.navigator as Navigator & { standalone?: boolean }).standalone);
    isIosDeviceRef.current = iosDetected;
    queueMicrotask(() => {
      if (!mounted) return;
      setIsIosDevice(iosDetected);
      setIsStandalonePwa(standaloneDetected);
    });
    window.addEventListener("beforeinstallprompt", captureInstall);
    window.addEventListener("keydown", focusSearch);
    return () => {
      mounted = false;
      startupControllers.forEach((controller) => controller.abort());
      startupTimeouts.forEach((timeout) => window.clearTimeout(timeout));
      window.removeEventListener("beforeinstallprompt", captureInstall);
      window.removeEventListener("keydown", focusSearch);
    };
  }, [commitQueueMode, commitUpNext, markTracksPlayed]);

  useEffect(() => {
    playerVolumeRef.current = volume;
    const audio = audioRef.current;
    const transition = djMixTransitionRef.current;
    if (transition) {
      const elapsed = Math.max(0, transition.incoming.currentTime - transition.startTimeSeconds);
      const progress = Math.min(1, elapsed / transition.durationSeconds);
      const masterVolume = volume / 100;
      transition.incoming.volume = masterVolume * progress;
      transition.outgoing.volume = masterVolume * (1 - progress);
      return;
    }
    if (audio) audio.volume = volume / 100;
    if (standbyAudioRef.current) standbyAudioRef.current.volume = 0;
  }, [volume]);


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
    const cacheKey = `${term.toLocaleLowerCase()}|${searchPage}|${searchScope}`;
    const cached = searchCacheRef.current.get(cacheKey);
    const applyResult = (payload: RemoteSearchPayload) => {
      setRemoteResults(mapApiTracks(payload.tracks || []));
      setSearchArtists(Array.isArray(payload.artists) ? payload.artists : []);
      setSearchAlbums(Array.isArray(payload.albums) ? payload.albums : []);
      setSearchHasMore({ tracks: Boolean(payload.hasMore?.tracks), artists: Boolean(payload.hasMore?.artists), albums: Boolean(payload.hasMore?.albums) });
      setSearchResultQuery(term);
      setSearchResultScope(searchScope);
      setSearchError(null);
      setSearching(false);
    };
    if (!networkOnline || cached) {
      queueMicrotask(() => {
        if (controller.signal.aborted) return;
        if (cached) applyResult(cached);
        else {
          setSearching(false);
          setSearchError(null);
        }
      });
      return () => controller.abort();
    }

    let requestTimeout: number | undefined;
    const timer = window.setTimeout(() => {
      setSearching(true);
      setSearchError(null);
      requestTimeout = window.setTimeout(() => {
        controller.abort();
        setSearchError("The catalog took too long to respond.");
        setSearching(false);
      }, 20_000);
      void fetch(`${localAudioApi()}/search?q=${encodeURIComponent(term)}&limit=${trackLimit}&entityLimit=${entityLimit}&scope=${searchScope}`, { signal: controller.signal })
        .then(async (response) => {
          if (!response.ok) throw new Error("Search failed.");
          const payload = await response.json() as RemoteSearchPayload | null;
          if (!payload || !Array.isArray(payload.tracks) || !Array.isArray(payload.artists) || !Array.isArray(payload.albums)) {
            throw new Error("The catalog returned an incomplete search response.");
          }
          if (controller.signal.aborted) return;
          const hasMatches = payload.tracks.length > 0 || payload.artists.length > 0 || payload.albums.length > 0;
          if (hasMatches) {
            searchCacheRef.current.delete(cacheKey);
            searchCacheRef.current.set(cacheKey, payload);
            if (searchCacheRef.current.size > 48) searchCacheRef.current.delete(searchCacheRef.current.keys().next().value as string);
          }
          applyResult(payload);
          setBackendReady(true);
        })
        .catch(() => {
          if (controller.signal.aborted) return;
          setSearchError("Try again to reconnect to the catalog.");
        })
        .finally(() => {
          window.clearTimeout(requestTimeout);
          if (!controller.signal.aborted) setSearching(false);
        });
    }, 180);
    return () => {
      controller.abort();
      window.clearTimeout(timer);
      window.clearTimeout(requestTimeout);
    };
  }, [networkOnline, query, searchPage, searchRequestId, searchScope]);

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
    if (!profileReady || !backendReady || !networkOnline || moodCategories.length) return;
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
  }, [backendReady, discoverySalt, loadMoodCategory, moodCategories.length, networkOnline, profileReady, selectedMoodId]);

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

  const lyricsVisible = detailOpen || visualizerOpen;
  useEffect(() => {
    let id = sessionStorage.getItem("luma-presence-id") || "";
    if (!/^[0-9a-f]{32}$/.test(id)) {
      const bytes = new Uint8Array(16);
      crypto.getRandomValues(bytes);
      id = Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
      sessionStorage.setItem("luma-presence-id", id);
    }
    let lastSent = 0;
    const send = () => {
      const now = Date.now();
      if (now - lastSent < 60_000) return;
      lastSent = now;
      void fetch("/api/luma/presence", {
        method: "POST", headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ id, profileId: profileReady ? getListenerProfileId() : "" }), cache: "no-store",
      }).then((response) => {
        if (!response.ok && lastSent === now) lastSent = 0;
      }).catch(() => { if (lastSent === now) lastSent = 0; });
    };
    send();
    const interval = window.setInterval(send, 60_000);
    document.addEventListener("visibilitychange", send);
    // Browsers may throttle timers in background tabs while media events
    // continue; use those events as another opportunity for the same signal.
    document.addEventListener("timeupdate", send, true);
    return () => { window.clearInterval(interval); document.removeEventListener("visibilitychange", send); document.removeEventListener("timeupdate", send, true); };
  }, [profileReady, profileName, playing]);
  const lyricsDuration = fallbackMinutes * 60 + fallbackSeconds || timelineDuration;
  useEffect(() => {
    if (!lyricsVisible) return;
    const controller = new AbortController();
    queueMicrotask(() => {
      if (controller.signal.aborted) return;
      setLyricsLoading(true);
      setLyrics([]);
      setLyricsLanguage("");
    });
    void fetchMatchedLyrics(current, lyricsDuration, controller.signal)
      .then((payload) => {
        if (controller.signal.aborted) return;
        setLyrics(payload?.lines || []);
        setLyricsLanguage(payload?.language || "");
      })
      .catch(() => undefined)
      .finally(() => {
        if (!controller.signal.aborted) setLyricsLoading(false);
      });
    return () => controller.abort();
  }, [current, lyricsDuration, lyricsVisible]);

  useEffect(() => {
    if (!detailOpen) return;
    let active = true;
    if (!networkOnline || maintenanceMode.enabled || !backendReady) {
      queueMicrotask(() => {
        if (!active) return;
        setSuggestionsLoading(false);
        setSuggestionsError(false);
      });
      return () => { active = false; };
    }
    const cachedSuggestions = suggestionCacheRef.current.get(current.videoId) || [];
    const hasCachedSuggestions = suggestionCacheRef.current.has(current.videoId);
    const pendingRecommendations = [...recommendationRequestRef.current.entries()]
      .find(([key]) => key.startsWith(`${current.videoId}:`))?.[1];
    const suggestionsRequest = pendingRecommendations
      || (hasCachedSuggestions
        ? Promise.resolve(cachedSuggestions)
        : requestTrackRecommendations(current, [current.videoId]));
    setTrackSuggestions(cachedSuggestions);
    setSuggestionsLoading(!hasCachedSuggestions || Boolean(pendingRecommendations));
    setSuggestionsError(false);

    void suggestionsRequest
      .then((contextual) => {
        if (!active) return;
        setTrackSuggestions(contextual);
      })
      .catch(() => {
        if (active && queueModeRef.current === "discovery") setSuggestionsError(true);
      })
      .finally(() => {
        if (active) setSuggestionsLoading(false);
      });
    return () => { active = false; };
  }, [backendReady, current, detailOpen, maintenanceMode.enabled, networkOnline, requestTrackRecommendations]);

  const flushPendingLibrarySync = useCallback(async (profileId: string) => {
    if (typeof window === "undefined" || !navigator.onLine) return;
    const pendingKey = `${PENDING_LIBRARY_SYNC_PREFIX}${profileId}`;
    const syncing = profilesSyncingRef.current;
    if (syncing.has(profileId) || !localStorage.getItem(pendingKey)) return;
    syncing.add(profileId);

    const previousSave = profileSaveInFlightRef.current;
    const saveRequest = (previousSave || Promise.resolve()).catch(() => undefined).then(async () => {
      const revision = localStorage.getItem(pendingKey);
      if (!revision) return;
      const localProfileKey = `luma-profile:${profileId}`;
      const localJson = localStorage.getItem(localProfileKey);
      const localLibrary = JSON.parse(localJson || "{}") as SavedProfile;
      const url = `${localAudioApi()}/profile?profile=${encodeURIComponent(profileId)}`;
      const headers = { "Content-Type": "application/json", "x-luma-device-id": getListenerDeviceId() };
      const remoteResponse = await fetch(url, {
        cache: "no-store",
        credentials: "same-origin",
        headers,
        signal: AbortSignal.timeout(LIBRARY_SYNC_TIMEOUT_MS),
      });
      const remoteResult = await remoteResponse.json().catch(() => null) as { profile?: SavedProfile; error?: string; code?: string } | null;
      if (!remoteResponse.ok) {
        if (isGoogleSessionExpired(remoteResponse.status, remoteResult?.code, remoteResult?.error)) markGoogleSessionExpired();
        throw new ListenerProfileRequestError(remoteResult?.error || "Could not read the saved library before syncing.", remoteResponse.status, remoteResult?.code);
      }
      const remoteLibrary = remoteResult?.profile;
      if (!remoteLibrary || typeof remoteLibrary !== "object" || Array.isArray(remoteLibrary)) {
        throw new Error("Luma did not receive the saved library.");
      }
      if (localStorage.getItem(pendingKey) !== revision) return;
      const merged = mergeSavedProfiles(remoteLibrary, localLibrary, { preferIncomingQueue: true });
      const response = await fetch(url, {
        method: "POST",
        credentials: "same-origin",
        headers,
        body: JSON.stringify(merged),
        signal: AbortSignal.timeout(LIBRARY_SYNC_TIMEOUT_MS),
      });
      const saveResult = await response.json().catch(() => null) as { ok?: boolean; error?: string; code?: string } | null;
      if (!response.ok) {
        if (isGoogleSessionExpired(response.status, saveResult?.code, saveResult?.error)) markGoogleSessionExpired();
        throw new ListenerProfileRequestError(saveResult?.error || "Could not sync the saved library.", response.status, saveResult?.code);
      }
      if (saveResult?.ok !== true) throw new Error("Luma did not confirm that the library was saved.");

      // A newer local edit may have happened while this request was in flight.
      // Do not let its older response replace the latest offline-first snapshot.
      if (localStorage.getItem(pendingKey) === revision) {
        // Keep the active browser view aligned with the merged cloud snapshot.
        // Without this, the POST could succeed while the web UI kept displaying
        // its older local like count until a separate Google refresh happened.
        localStorage.setItem(localProfileKey, JSON.stringify(merged));
        if (getListenerProfileId() === profileId) {
          librarySyncFingerprintRef.current = librarySyncFingerprint(merged);
          const nextLiked = Array.isArray(merged.liked) ? merged.liked : [];
          if (JSON.stringify(nextLiked) !== JSON.stringify(localLibrary.liked || [])) setLiked(nextLiked);
          const nextLikedTracks = Array.isArray(merged.likedTracks) ? merged.likedTracks.map(normalizeSavedTrack) : [];
          const previousLikedTrackIds = Array.isArray(localLibrary.likedTracks)
            ? localLibrary.likedTracks.map((track) => track.videoId || track.id)
            : [];
          const nextLikedTrackIds = nextLikedTracks.map((track) => track.videoId || track.id);
          if (JSON.stringify(nextLikedTrackIds) !== JSON.stringify(previousLikedTrackIds)) setSavedLikedTracks(nextLikedTracks);
          const nextLikedChanges = merged.likedChanges && typeof merged.likedChanges === "object" ? merged.likedChanges : {};
          if (JSON.stringify(nextLikedChanges) !== JSON.stringify(localLibrary.likedChanges || {})) setLikedChanges(nextLikedChanges);
          const nextRemovedLikedIds = Array.isArray(merged.removedLikedIds) ? merged.removedLikedIds : [];
          if (JSON.stringify(nextRemovedLikedIds) !== JSON.stringify(localLibrary.removedLikedIds || [])) setRemovedLikedIds(nextRemovedLikedIds);
        }
        localStorage.removeItem(pendingKey);
      }
      const stillPending = Boolean(localStorage.getItem(`${PENDING_LIBRARY_SYNC_PREFIX}${getListenerProfileId()}`));
      setLibrarySyncPending(stillPending);
      if (!stillPending) toast.dismiss("luma-profile-sync");
    });
    profileSaveInFlightRef.current = saveRequest;
    try {
      await saveRequest;
    } catch (error) {
      if (getListenerProfileId() === profileId) {
        setLibrarySyncPending(true);
        toast.error(
          error instanceof ListenerProfileRequestError && error.status === 413
            ? "This library snapshot is too large to sync. Your changes are saved on this device."
            : navigator.onLine
              ? "Your library changes are saved on this device. Luma will retry syncing them."
              : "Your library changes are saved on this device and will sync when your connection returns.",
          { id: "luma-profile-sync" },
        );
      }
    } finally {
      syncing.delete(profileId);
      if (profileSaveInFlightRef.current === saveRequest) profileSaveInFlightRef.current = null;
    }
  }, [markGoogleSessionExpired]);

  useEffect(() => {
    if (!profileReady || !startupResolved || googleSessionExpired) return;
    let active = true;
    let checking = false;
    const retryPendingLibrarySync = async () => {
      if (!active || typeof window === "undefined") return;
      const pendingIds = Object.keys(localStorage)
        .filter((key) => key.startsWith(PENDING_LIBRARY_SYNC_PREFIX))
        .map((key) => key.slice(PENDING_LIBRARY_SYNC_PREFIX.length))
        .filter(Boolean);
      const hasPendingChanges = pendingIds.includes(getListenerProfileId());
      queueMicrotask(() => setLibrarySyncPending((pending) => pending === hasPendingChanges ? pending : hasPendingChanges));
      if (!pendingIds.length || !navigator.onLine || document.visibilityState === "hidden" || checking || profileSaveTimeoutRef.current !== null) return;
      checking = true;
      try {
        const response = await fetch(`${localAudioApi()}/health`, { cache: "no-store", signal: AbortSignal.timeout(4_000) });
        const health = response.ok ? await response.json() as { ok?: boolean } | null : null;
        if (!active || health?.ok !== true) return;
        setBackendReady(true);
        for (const profileId of pendingIds) {
          if (!active) break;
          await flushPendingLibrarySync(profileId);
        }
      } catch {
        // Keep the durable local queue until the Docker audio service responds.
      } finally {
        checking = false;
      }
    };
    const retryWhenAvailable = () => { void retryPendingLibrarySync(); };
    const interval = window.setInterval(retryWhenAvailable, 15_000);
    window.addEventListener("online", retryWhenAvailable);
    window.addEventListener("focus", retryWhenAvailable);
    window.addEventListener("storage", retryWhenAvailable);
    document.addEventListener("visibilitychange", retryWhenAvailable);
    queueMicrotask(retryWhenAvailable);
    return () => {
      active = false;
      window.clearInterval(interval);
      window.removeEventListener("online", retryWhenAvailable);
      window.removeEventListener("focus", retryWhenAvailable);
      window.removeEventListener("storage", retryWhenAvailable);
      document.removeEventListener("visibilitychange", retryWhenAvailable);
    };
  }, [flushPendingLibrarySync, googleSessionExpired, profileReady, startupResolved]);

  useEffect(() => {
    if (!profileReady || !startupResolved) return;
    if (!backendReady || !networkOnline || maintenanceMode.enabled || query.trim()) {
      let active = true;
      queueMicrotask(() => { if (active) setRecommendationsLoading(false); });
      return () => { active = false; };
    }
    const controller = new AbortController();
    const timeout = window.setTimeout(() => {
      controller.abort();
      setRecommendationsError("Recommendations took too long to load.");
      setRecommendationsLoading(false);
    }, 12_000);
    queueMicrotask(() => {
      if (controller.signal.aborted) return;
      setRecommendationsError("");
      setRecommendationsLoading(true);
    });
    const storedSeeds = JSON.parse(tasteTrackKey) as Array<{ videoId: string; title: string; artist: string }>;
    const seedTracks = storedSeeds.length ? storedSeeds : [{ videoId: current.videoId, title: current.title, artist: current.artist }];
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
        if (controller.signal.aborted) return;
        const incoming = mapApiTracks(payload.tracks || []);
        const seedRecordingKeys = new Set([
          current,
          ...seedTracks,
          ...listeningHistory.slice(0, 40).map((item) => item.track),
          ...playbackHistory.slice(-50),
        ].map(trackRecordingKey));
        const freshRecommendations = uniqueRecordingTracks(incoming.filter((track) => !seedRecordingKeys.has(trackRecordingKey(track)))).slice(0, 60);
        setRecommendations(freshRecommendations);
        setRecommendationsExhausted(freshRecommendations.length === 0);
        setBackendReady(true);
      })
      .catch(() => {
        if (!controller.signal.aborted) setRecommendationsError("Couldn’t refresh recommendations.");
      })
      .finally(() => {
        window.clearTimeout(timeout);
        if (!controller.signal.aborted) setRecommendationsLoading(false);
      });
    return () => {
      window.clearTimeout(timeout);
      controller.abort();
    };
  }, [backendReady, current, discoverySalt, listeningHistory, maintenanceMode.enabled, networkOnline, playbackHistory, profileReady, query, startupResolved, tasteSeedKey, tasteTrackKey]);

  useEffect(() => {
    availableTracksRef.current = catalog;
  }, [catalog]);

  useEffect(() => {
    if (!backendReady || !networkOnline || !playing || maintenanceMode.enabled || !djNextTrack || playableWithoutNetwork(djNextTrack)) return;
    warmTrack(djNextTrack);
  }, [backendReady, djNextTrack, maintenanceMode.enabled, networkOnline, playableWithoutNetwork, playing, warmTrack]);

  useEffect(() => {
    if (!profileReady || !startupResolved) return;
    const listenerId = readSelectedListenerProfileId();
    if (!listenerId || !hasActiveListenerSession(listenerId)) return;
    if (!readListenerProfiles().some((profile) => profile.id === listenerId)) return;
    currentRef.current = current;
    const persistentCurrent = current.localUrl ? tracks[0] : current;
    const persistentHistory = listeningHistory.filter((item) => !item.track.localUrl);
    const persistentPlaybackHistory = playbackHistory.filter((track) => !track.localUrl);
    const persistentQueue = upNext.filter((track) => !track.localUrl).slice(0, 1000);
    const persistedIds = new Set(persistentQueue.map((track) => track.videoId));
    const payload: SavedProfile = {
      liked,
      removedLikedIds,
      likedChanges,
      likedTracks: likedTracks.filter((track) => !track.localUrl),
      current: persistentCurrent,
      volume,
      listeningHistory: persistentHistory,
      playbackHistory: persistentPlaybackHistory,
      historyCursor: Math.max(0, playbackHistory.slice(0, historyCursor + 1).filter((track) => !track.localUrl).length - 1),
      playlists: playlists.map((playlist) => ({ ...playlist, tracks: playlist.tracks.filter((track) => !track.localUrl) })),
      removedPlaylistIds,
      profileName,
      profileEmail,
      profileAvatar,
      publicProfileEnabled,
      googleEmail,
      googleName: googleEmail ? profileName.trim().slice(0, 60) : "",
      profileAccent,
      notificationsRead,
      darkMode,
      upNext: persistentQueue,
      manualQueueVideoIds: manualQueueVideoIds.filter((id) => persistedIds.has(id)),
      queueIsLikedCollection: false,
      queueIsFixedSelection: queueMode === "collection",
      queueManuallyCleared: queueMode === "manual",
    };
    localStorage.setItem(`luma-profile:${listenerId}`, JSON.stringify(payload));
    const pendingKey = `${PENDING_LIBRARY_SYNC_PREFIX}${listenerId}`;
    const revision = `${Date.now()}-${Math.random().toString(36).slice(2)}`;
    const nextSyncFingerprint = librarySyncFingerprint(payload);
    const libraryChanged = nextSyncFingerprint !== librarySyncFingerprintRef.current;
    librarySyncFingerprintRef.current = nextSyncFingerprint;
    const alreadyPending = Boolean(localStorage.getItem(pendingKey));
    if (libraryChanged || alreadyPending) {
      // Bump the revision for any local snapshot change while a write is
      // pending so an older response cannot overwrite newer offline data.
      localStorage.setItem(pendingKey, revision);
      queueMicrotask(() => setLibrarySyncPending(true));
    }
    writeListenerIdentity({
      name: profileName.trim().slice(0, 60),
      email: profileEmail.trim().slice(0, 120),
      avatarDataUrl: profileAvatar,
      googleEmail,
      googleName: googleEmail ? profileName.trim().slice(0, 60) : "",
      createdAt: readListenerIdentity().createdAt || Date.now(),
    }, listenerId);
    saveListenerProfile({ id: listenerId, name: profileName.trim().slice(0, 60) || "Listener", avatarDataUrl: profileAvatar, profileAccent, createdAt: readListenerIdentity(listenerId).createdAt || Date.now() });
    if (libraryChanged || alreadyPending) {
      if (profileSaveTimeoutRef.current !== null) window.clearTimeout(profileSaveTimeoutRef.current);
      profileSaveTimeoutRef.current = window.setTimeout(() => {
        profileSaveTimeoutRef.current = null;
        void flushPendingLibrarySync(listenerId);
      }, LIBRARY_SYNC_DEBOUNCE_MS);
    }
    return () => {
      if (profileSaveTimeoutRef.current !== null) window.clearTimeout(profileSaveTimeoutRef.current);
      profileSaveTimeoutRef.current = null;
    };
  }, [current, darkMode, flushPendingLibrarySync, googleEmail, historyCursor, liked, likedChanges, likedTracks, listeningHistory, notificationsRead, playbackHistory, playlists, profileAccent, profileAvatar, profileEmail, profileName, profileReady, publicProfileEnabled, removedLikedIds, removedPlaylistIds, startupResolved, manualQueueVideoIds, queueMode, upNext, volume]);

  useEffect(() => {
    if (!themeReady) return;
    document.documentElement.classList.toggle("dark-mode", darkMode);
    document.documentElement.classList.toggle("dark", darkMode);
    document.documentElement.classList.toggle("light-mode", !darkMode);
    document.documentElement.style.colorScheme = darkMode ? "dark" : "light";
    document.body.classList.toggle("dark-mode", darkMode);
    localStorage.setItem("luma-theme-mode", darkMode ? "dark" : "light");
  }, [darkMode, themeReady]);

  useEffect(() => {
    if (!profileReady || !("mediaSession" in navigator)) return;
    const mediaSession = navigator.mediaSession;
    const coverSrc = current.cover ? artworkUrl(current.cover, 720) : "/icon-512.png";
    if (typeof MediaMetadata === "function") mediaSession.metadata = new MediaMetadata({
      title: current.title,
      artist: current.artist,
      album: current.album,
      artwork: [
        { src: coverSrc, sizes: "512x512", type: "image/jpeg" },
        { src: "/icon-192.png", sizes: "192x192", type: "image/png" },
      ],
    });
    mediaSession.playbackState = playing ? "playing" : "paused";
    const actions: [MediaSessionAction, MediaSessionActionHandler][] = [
      ["play", resumePlayback],
      ["pause", pausePlayback],
      ["previoustrack", () => stepTrack(-1, true)],
      ["nexttrack", () => stepTrack(1, true)],
      ["seekto", (details) => {
        if (typeof details.seekTime === "number" && audioRef.current) {
          audioRef.current.currentTime = details.seekTime;
        }
      }],
    ];
    const registered: MediaSessionAction[] = [];
    for (const [action, handler] of actions) {
      try {
        mediaSession.setActionHandler(action, handler);
        registered.push(action);
      } catch {
        // Media Session can expose only a subset of the available actions.
      }
    }
    return () => {
      for (const action of registered) mediaSession.setActionHandler(action, null);
      mediaSession.metadata = null;
      mediaSession.playbackState = "none";
    };
  }, [current, pausePlayback, playing, profileReady, resumePlayback, stepTrack]);

  useEffect(() => {
    const context = (document as Document & { modelContext?: ModelContext }).modelContext;
    if (!context?.registerTool) return;
    const lifecycle = new AbortController();
    const register = (tool: Parameters<ModelContext["registerTool"]>[0]) => Promise.resolve(context.registerTool(tool, { signal: lifecycle.signal })).catch(() => undefined);
    void register({ name: "search_music", title: "Search music", description: "Search the local music catalog by song or artist.", inputSchema: { type: "object", properties: { query: { type: "string" } }, required: ["query"], additionalProperties: false }, annotations: { readOnlyHint: true, untrustedContentHint: false }, execute: ({ query: value }) => { if (typeof value !== "string" || !value.trim()) throw new Error("A search query is required."); startSearchRef.current(value); return { query: value, status: "searching" }; } });
    void register({ name: "play_track", title: "Play track", description: "Start a visible search result by its exact title.", inputSchema: { type: "object", properties: { title: { type: "string" } }, required: ["title"], additionalProperties: false }, annotations: { readOnlyHint: false, untrustedContentHint: false }, execute: ({ title }) => { const match = availableTracksRef.current.find((track) => track.title.toLowerCase() === String(title).toLowerCase()); if (!match) throw new Error("Track not found."); selectTrackRef.current(match); return { title: match.title, artist: match.artist, status: "playing" }; } });
    void register({ name: "like_track", title: "Like track", description: "Add a visible track to liked songs.", inputSchema: { type: "object", properties: { title: { type: "string" } }, required: ["title"], additionalProperties: false }, annotations: { readOnlyHint: false, untrustedContentHint: false }, execute: ({ title }) => { const match = availableTracksRef.current.find((track) => track.title.toLowerCase() === String(title).toLowerCase()); if (!match) throw new Error("Track not found."); setLiked((items) => items.includes(match.id) ? items : [...items, match.id]); setRemovedLikedIds((items) => items.filter((id) => id !== match.id && id !== match.videoId)); setSavedLikedTracks((items) => items.some((track) => track.id === match.id) ? items : [...items, match]); return { title: match.title, status: "liked" }; } });
    void register({ name: "queue_track", title: "Queue track", description: "Add a visible track to play next or to the end of the queue.", inputSchema: { type: "object", properties: { title: { type: "string" }, position: { type: "string", enum: ["next", "last"] } }, required: ["title", "position"], additionalProperties: false }, annotations: { readOnlyHint: false, untrustedContentHint: false }, execute: ({ title, position }) => { const match = availableTracksRef.current.find((track) => track.title.toLowerCase() === String(title).toLowerCase()); if (!match) throw new Error("Track not found."); if (position === "next") playNext(match); else addToQueue(match); return { title: match.title, position, status: "queued" }; } });
    return () => lifecycle.abort();
  }, [addToQueue, playNext]);

  const handleInstall = async () => {
    if (!installPrompt) {
      setInstallHint(true);
      return;
    }
    await installPrompt.prompt();
    await installPrompt.userChoice;
    setInstallPrompt(null);
  };

  useEffect(() => {
    let active = true;
    if (!backendReady) {
      queueMicrotask(() => {
        if (!active) return;
        setEntitlementResolved(true);
        setIsFounder(false);
        setVisualizerMode((mode) => mode === "radial" || mode === "horizon" ? "standard" : mode);
        setVisualizerGain((gain) => gain === "overdrive" ? "balanced" : gain);
      });
      return () => { active = false; };
    }
    queueMicrotask(() => {
      if (!active) return;
      setEntitlementResolved(false);
      setIsFounder(false);
      setVisualizerMode((mode) => mode === "radial" || mode === "horizon" ? "standard" : mode);
      setVisualizerGain((gain) => gain === "overdrive" ? "balanced" : gain);
    });
    fetch("/api/luma/entitlement", { cache: "no-store" })
      .then((res) => (res.ok ? (res.json() as Promise<{ founder?: boolean } | null>) : null))
      .then((data) => {
        if (!active) return;
        const founder = data?.founder === true;
        setIsFounder(founder);
        if (founder) {
          const savedMode = localStorage.getItem("luma:visualizer-mode");
          const savedGain = localStorage.getItem("luma:visualizer-gain");
          if (savedMode === "standard" || savedMode === "spectrum" || savedMode === "radial" || savedMode === "horizon") setVisualizerMode(savedMode);
          if (savedGain === "calm" || savedGain === "balanced" || savedGain === "overdrive") setVisualizerGain(savedGain);
        }
      })
      .catch(() => {
        if (active) setIsFounder(false);
      })
      .finally(() => {
        if (active) setEntitlementResolved(true);
      });
    return () => {
      active = false;
    };
  }, [backendReady, googleEmail, googleSessionEmail]);

  const disconnectGoogleAccount = useCallback(async () => {
    const response = await fetch("/api/auth/google", { method: "DELETE", cache: "no-store", credentials: "same-origin" }).catch(() => null);
    if (!response?.ok) {
      toast.warning("Couldn’t disconnect Google", {
        description: "Check your connection and try again.",
      });
      return;
    }
    pausePlayback();
    setProfileReady(false);
    if (profileSaveTimeoutRef.current !== null) {
      window.clearTimeout(profileSaveTimeoutRef.current);
      profileSaveTimeoutRef.current = null;
    }
    if (profileIdentitySyncTimeoutRef.current !== null) {
      window.clearTimeout(profileIdentitySyncTimeoutRef.current);
      profileIdentitySyncTimeoutRef.current = null;
    }
    profileIdentityDirtyRef.current = false;
    googleAccessTokenRef.current = "";
    googleSessionRevisionRef.current += 1;
    setGoogleSessionEmail("");
    setGoogleEmail("");
    setProfileEmail("");
    setIsFounder(false);
    setGoogleSessionExpired(false);
    setProfileOpen(false);
    const profiles = readListenerProfiles();
    const googleProfiles = profiles.filter((profile) => profile.familySynced || profile.googleLinked || Boolean(readListenerIdentity(profile.id).googleEmail));
    const previouslyHidden = (() => {
      try {
        const ids = JSON.parse(localStorage.getItem("luma-disconnected-google-profiles") || "[]");
        return Array.isArray(ids) ? ids.filter((id): id is string => typeof id === "string") : [];
      } catch { return []; }
    })();
    const hidden = [...new Set([...previouslyHidden, ...googleProfiles.map((profile) => profile.id)])];
    try { localStorage.setItem("luma-disconnected-google-profiles", JSON.stringify(hidden)); } catch { /* Keep the current screen correct even if storage is full. */ }
    setDisconnectedGoogleProfiles(hidden);
    setListenerProfiles(profiles.filter((profile) => !hidden.includes(profile.id)));
    try {
      const profileId = readSelectedListenerProfileId();
      const activeProfile = profileId ? readListenerProfiles().find((item) => item.id === profileId) : undefined;
      if (profileId && !activeProfile?.familySynced) {
        const identity = readListenerIdentity(profileId);
        writeListenerIdentity({ ...identity, email: "", googleEmail: "", googleName: "" }, profileId);
        const raw = localStorage.getItem(`luma-profile:${profileId}`);
        if (raw) {
          const parsed = JSON.parse(raw) as SavedProfile;
          localStorage.setItem(`luma-profile:${profileId}`, JSON.stringify({ ...parsed, profileEmail: "", googleEmail: "", googleName: "" }));
        }
      }
      clearActiveListenerSession();
    } catch {
      clearActiveListenerSession();
    }
    toast.success("Google account disconnected", {
      description: "Choose a listener or sign in with another Google account.",
    });
    setProfileSelectionRequired(true);
  }, [pausePlayback, setListenerProfiles, setProfileOpen]);

  const markProfileIdentityEdited = useCallback(() => {
    profileIdentityDirtyRef.current = true;
    profileIdentityDirtyListenerRef.current = getListenerProfileId();
    profileIdentityRevisionRef.current += 1;
    setProfileSyncState("saved");
    setProfileSyncMessage(backendReady ? "Saved on this device." : "Saved on this device. Sync will resume when Luma is online.");
    setIdentityNotice("");
  }, [backendReady]);

  const syncProfileIdentity = useCallback(async () => {
    const profileId = getListenerProfileId();
    if (profileIdentityDirtyListenerRef.current !== profileId) return;
    if (!backendReady) {
      setProfileSyncState("saved");
      setProfileSyncMessage("Saved on this device. Sync will resume when Luma is online.");
      return;
    }

    const revision = profileIdentityRevisionRef.current;
    const name = profileName.trim().slice(0, 60) || "Listener";
    const identity = {
      name,
      email: profileEmail.trim().slice(0, 120),
      avatarDataUrl: profileAvatar,
      googleEmail,
      googleName: googleEmail ? name : "",
      createdAt: readListenerIdentity(profileId).createdAt || Date.now(),
    };
    const currentProfile = readListenerProfiles().find((profile) => profile.id === profileId) || {
      id: profileId,
      name,
      avatarDataUrl: "",
      createdAt: identity.createdAt,
    };
    const updatedProfile = { ...currentProfile, name, avatarDataUrl: profileAvatar, profileAccent, syncPending: true };

    setProfileSyncState("syncing");
    setProfileSyncMessage("Syncing your profile…");
    writeListenerIdentity(identity, profileId);
    saveListenerProfile(updatedProfile);
    setListenerProfiles(readListenerProfiles());

    const previousSync = profileIdentitySyncInFlightRef.current;
    const request = (previousSync || Promise.resolve()).catch(() => undefined).then(() =>
      // Updating an existing profile never enrolls it in a Google family.
      // Family enrollment remains an explicit action in the listener manager.
      saveListenerProfileRemote(updatedProfile, undefined, false),
    );
    profileIdentitySyncInFlightRef.current = request;
    try {
      await request;
      markListenerProfileSynced(profileId);
      setListenerProfiles(readListenerProfiles());
      if (profileIdentityRevisionRef.current === revision && profileIdentityDirtyListenerRef.current === profileId) {
        profileIdentityDirtyRef.current = false;
        setProfileSyncState("synced");
        setProfileSyncMessage(currentProfile.familySynced ? "Synced across your devices." : "Profile saved to Luma.");
      }
    } catch {
      if (profileIdentityRevisionRef.current === revision && profileIdentityDirtyListenerRef.current === profileId) {
        setProfileSyncState("error");
        setProfileSyncMessage("Your changes are saved on this device, but cloud sync failed.");
      }
    } finally {
      if (profileIdentitySyncInFlightRef.current === request) profileIdentitySyncInFlightRef.current = null;
    }
  }, [backendReady, googleEmail, profileAccent, profileAvatar, profileEmail, profileName, setListenerProfiles]);

  useEffect(() => {
    if (!profileReady || !startupResolved || !profileIdentityDirtyRef.current) return;
    const profileId = getListenerProfileId();
    if (profileIdentityDirtyListenerRef.current !== profileId) return;
    if (profileIdentitySyncTimeoutRef.current !== null) window.clearTimeout(profileIdentitySyncTimeoutRef.current);
    if (!backendReady) return;
    profileIdentitySyncTimeoutRef.current = window.setTimeout(() => {
      profileIdentitySyncTimeoutRef.current = null;
      void syncProfileIdentity();
    }, 500);
    return () => {
      if (profileIdentitySyncTimeoutRef.current !== null) window.clearTimeout(profileIdentitySyncTimeoutRef.current);
      profileIdentitySyncTimeoutRef.current = null;
    };
  }, [backendReady, profileAccent, profileAvatar, profileName, profileReady, startupResolved, syncProfileIdentity]);
  const chooseProfileAvatar = async (event: React.ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    event.target.value = "";
    if (!file) return;
    try {
      setProfileAvatar(await compressAvatarFile(file));
      markProfileIdentityEdited();
    } catch (error) {
      setIdentityNotice(error instanceof Error ? error.message : "Could not read that photo.");
    }
  };

  const connectGoogleProfile = async (expectedEmail = "", keepListener = false): Promise<{ status: "linked" | "connected"; email: string } | null> => {
    if (!googleConfigured) {
      setIdentityNotice("Google needs a web Client ID before it can connect. Add NEXT_PUBLIC_GOOGLE_CLIENT_ID to .env, then rebuild the app.");
      return null;
    }
    setIdentityNotice("Opening Google…");
    try {
      const googleProfile = await signInWithGoogle(expectedEmail);
      const session = await fetchGoogleSession(AbortSignal.timeout(12_000));
      if (!session.authenticated || session.email?.toLowerCase() !== googleProfile.email.toLowerCase()) {
        throw new Error("Google verified your account, but this browser did not keep the Luma session. Check that first-party cookies are allowed for this address, then reconnect.");
      }
      googleSessionRevisionRef.current += 1;
      clearGoogleSessionExpired();
      setGoogleSessionEmail(googleProfile.email);
      setBackendReady(true);
      const activeProfileId = readSelectedListenerProfileId() || getListenerProfileId();
      const activeProfile = readListenerProfiles().find((profile) => profile.id === activeProfileId);
      const activeIdentity = readListenerIdentity(activeProfileId);
      if (keepListener && activeProfile) {
        const remoteProfiles = await fetchListenerProfiles();
        restoreGoogleProfilesForSession(remoteProfiles);
        const synced = remoteProfiles.find((entry) => entry.id === activeProfileId && entry.familySynced);
        if (synced) {
          const remoteIds = new Set(remoteProfiles.map((entry) => entry.id));
          const deviceProfiles = readListenerProfiles().filter((entry) => !entry.familySynced && !remoteIds.has(entry.id));
          replaceListenerProfiles([...deviceProfiles, ...remoteProfiles]);
          writeListenerIdentity({ ...activeIdentity, email: googleProfile.email, googleEmail: googleProfile.email, googleName: googleProfile.name }, activeProfileId);
          setListenerProfiles(readListenerProfiles());
          setGoogleEmail(googleProfile.email);
          setProfileEmail(googleProfile.email);
          googleAccessTokenRef.current = "";
          setIdentityNotice(`${synced.name} is connected. This listener will keep syncing across devices.`);
          toast.success("Google sync is on", { description: synced.name, id: "luma-google-reconnect" });
          return { status: "linked", email: googleProfile.email };
        }
        if (activeProfile.familySynced) throw new Error("This listener wasn’t found in the connected Google family. Check that you chose its linked account.");
        googleAccessTokenRef.current = googleProfile.accessToken;
        return { status: "connected", email: googleProfile.email };
      }
      const existingOwnerEmail = (googleEmail || activeIdentity.googleEmail || "").trim().toLocaleLowerCase();
      const incomingEmailLower = googleProfile.email.trim().toLocaleLowerCase();
      const switchingFromAnotherGoogle = Boolean(
        (existingOwnerEmail && existingOwnerEmail !== incomingEmailLower)
        || (activeProfile?.familySynced && googleProfile.profileId !== activeProfileId && existingOwnerEmail !== incomingEmailLower),
      );

      if (googleProfile.profileId) {
        if (profileSaveTimeoutRef.current !== null) {
          window.clearTimeout(profileSaveTimeoutRef.current);
          profileSaveTimeoutRef.current = null;
        }
        profileIdentityDirtyRef.current = false;
        await profileSaveInFlightRef.current;
        const remoteProfiles = await fetchListenerProfiles();
        restoreGoogleProfilesForSession(remoteProfiles);
        const googleLibraryProfile = remoteProfiles.find((profile) => profile.id === googleProfile.profileId);
        if (!googleLibraryProfile) throw new Error("Google verified this account, but its saved library could not be loaded. Your local library is unchanged.");

        const remoteResponse = await fetch(`${localAudioApi()}/profile?profile=${encodeURIComponent(googleLibraryProfile.id)}`, { cache: "no-store", credentials: "same-origin", headers: { "x-luma-device-id": getListenerDeviceId() } });
        const remoteResult = await remoteResponse.json().catch(() => null) as { profile?: SavedProfile; error?: string; code?: string } | null;
        if (!remoteResponse.ok) {
          if (isGoogleSessionExpired(remoteResponse.status, remoteResult?.code, remoteResult?.error)) markGoogleSessionExpired();
          throw new ListenerProfileRequestError(remoteResult?.error || "Google's saved library could not be read. Your local library is unchanged.", remoteResponse.status, remoteResult?.code);
        }
        const targetLibrary = remoteResult?.profile || {};
        const shouldMergeActiveLibrary = Boolean(
          activeProfile
          && !switchingFromAnotherGoogle
          && (activeProfileId === googleLibraryProfile.id || !activeProfile.familySynced),
        );
        const fallbackName = shouldMergeActiveLibrary
          ? (profileDraft.trim().slice(0, 60) || profileName.trim().slice(0, 60) || activeProfile?.name || googleProfile.name)
          : (googleLibraryProfile.name || googleProfile.name);
        const avatar = googleLibraryProfile.avatarDataUrl || targetLibrary.profileAvatar || googleProfile.picture || "";

        let syncedLibrary: SavedProfile;
        if (shouldMergeActiveLibrary) {
          const localLibrary: SavedProfile = {
            liked,
            removedLikedIds,
            likedChanges,
            likedTracks: likedTracks.filter((track) => !track.localUrl),
            current: current.localUrl ? tracks[0] : current,
            volume,
            listeningHistory: listeningHistory.filter((item) => !item.track.localUrl),
            playbackHistory: playbackHistory.filter((track) => !track.localUrl),
            historyCursor,
            playlists: playlists.map((playlist) => ({ ...playlist, tracks: playlist.tracks.filter((track) => !track.localUrl) })),
            removedPlaylistIds,
            profileName: fallbackName,
            profileEmail: googleProfile.email,
            profileAvatar: avatar,
            googleEmail: googleProfile.email,
            googleName: googleProfile.name,
            profileAccent,
            notificationsRead,
            darkMode,
            upNext: upNext.filter((track) => !track.localUrl),
          };
          const mergedLibrary = mergeSavedProfiles(targetLibrary, localLibrary);
          const targetName = targetLibrary.profileName?.trim() || fallbackName;
          const targetAvatar = targetLibrary.profileAvatar || avatar || "";
          syncedLibrary = {
            ...mergedLibrary,
            profileName: targetName,
            profileEmail: googleProfile.email,
            profileAvatar: targetAvatar,
            googleEmail: googleProfile.email,
            googleName: googleProfile.name,
          };
          const targetProfile = { ...googleLibraryProfile, name: targetName, avatarDataUrl: targetAvatar, syncPending: true };
          await saveListenerProfileRemote(targetProfile, googleProfile.accessToken);
          const libraryResponse = await fetch(`${localAudioApi()}/profile?profile=${encodeURIComponent(googleLibraryProfile.id)}`, {
            method: "POST",
            credentials: "same-origin",
            headers: { "Content-Type": "application/json", "x-luma-device-id": getListenerDeviceId() },
            body: JSON.stringify(syncedLibrary),
          });
          const libraryResult = await libraryResponse.json().catch(() => null) as { error?: string; code?: string } | null;
          if (!libraryResponse.ok) {
            if (isGoogleSessionExpired(libraryResponse.status, libraryResult?.code, libraryResult?.error)) markGoogleSessionExpired();
            throw new ListenerProfileRequestError(libraryResult?.error || "The merged library could not be saved. Your local copy is still available.", libraryResponse.status, libraryResult?.code);
          }
        } else {
          const targetName = targetLibrary.profileName?.trim() || fallbackName;
          const targetAvatar = targetLibrary.profileAvatar || avatar || "";
          syncedLibrary = {
            ...targetLibrary,
            profileName: targetName,
            profileEmail: googleProfile.email,
            profileAvatar: targetAvatar,
            googleEmail: googleProfile.email,
            googleName: googleProfile.name,
          };
        }

        const resolvedName = syncedLibrary.profileName || fallbackName;
        const resolvedAvatar = syncedLibrary.profileAvatar || avatar || "";
        try {
          localStorage.setItem(`luma-profile:${googleLibraryProfile.id}`, JSON.stringify(syncedLibrary));
        } catch {
          /* Remote hydration still applies on reload if storage quota is full. */
        }
        markListenerProfileSynced(googleLibraryProfile.id);
        const refreshedProfiles = await fetchListenerProfiles().catch(() => remoteProfiles);
        restoreGoogleProfilesForSession(refreshedProfiles);
        const refreshedIds = new Set(refreshedProfiles.map((profile) => profile.id));
        const localOnlyProfiles = readListenerProfiles().filter((profile) => !profile.familySynced && !refreshedIds.has(profile.id));
        replaceListenerProfiles([...localOnlyProfiles, ...refreshedProfiles]);
        const updatedTarget = readListenerProfiles().find((profile) => profile.id === googleLibraryProfile.id) || { ...googleLibraryProfile, name: resolvedName, avatarDataUrl: resolvedAvatar, familySynced: true, syncPending: false };
        saveListenerProfile({ ...updatedTarget, name: resolvedName, avatarDataUrl: resolvedAvatar, familySynced: true, syncPending: false });
        const targetIdentity = readListenerIdentity(googleLibraryProfile.id);
        writeListenerIdentity({
          ...targetIdentity,
          name: resolvedName,
          email: googleProfile.email,
          avatarDataUrl: resolvedAvatar,
          googleEmail: googleProfile.email,
          googleName: googleProfile.name,
          createdAt: targetIdentity.createdAt || googleLibraryProfile.createdAt,
        }, googleLibraryProfile.id);
        googleAccessTokenRef.current = "";
        setGoogleEmail(googleProfile.email);
        setProfileName(resolvedName);
        setProfileDraft(resolvedName);
        setProfileEmail(googleProfile.email);
        setProfileAvatar(resolvedAvatar);
        setListenerProfiles(readListenerProfiles());
        setIdentityNotice(`Switched to ${googleProfile.email}. ${syncedLibrary.liked?.length || 0} liked songs and ${syncedLibrary.playlists?.length || 0} playlists loaded.`);
        clearGoogleSessionExpired();
        activateListenerProfile(googleLibraryProfile.id);
        return { status: "linked", email: googleProfile.email };
      }

      if (switchingFromAnotherGoogle) {
        if (profileSaveTimeoutRef.current !== null) {
          window.clearTimeout(profileSaveTimeoutRef.current);
          profileSaveTimeoutRef.current = null;
        }
        profileIdentityDirtyRef.current = false;
        await profileSaveInFlightRef.current;
        const freshProfile = createListenerProfile(googleProfile.name || googleProfile.email.split("@")[0], false);
        const linkedProfile = { ...freshProfile, avatarDataUrl: googleProfile.picture, familySynced: true, syncPending: true };
        saveListenerProfile(linkedProfile);
        writeListenerIdentity({
          name: linkedProfile.name,
          email: googleProfile.email,
          avatarDataUrl: googleProfile.picture,
          googleEmail: googleProfile.email,
          googleName: googleProfile.name,
          createdAt: linkedProfile.createdAt,
        }, linkedProfile.id);
        const initialLibrary: SavedProfile = {
          liked: [],
          likedTracks: [],
          playlists: [],
          listeningHistory: [],
          playbackHistory: [],
          upNext: [],
          profileName: linkedProfile.name,
          profileEmail: googleProfile.email,
          profileAvatar: googleProfile.picture,
          googleEmail: googleProfile.email,
          googleName: googleProfile.name,
          profileAccent: profileColors[0],
          darkMode,
        };
        try {
          localStorage.setItem(`luma-profile:${linkedProfile.id}`, JSON.stringify(initialLibrary));
        } catch { /* Local identity still persists. */ }
        if (backendReady) {
          await saveListenerProfileRemote(linkedProfile, googleProfile.accessToken);
          await fetch(`${localAudioApi()}/profile?profile=${encodeURIComponent(linkedProfile.id)}`, {
            method: "POST",
            credentials: "same-origin",
            headers: { "Content-Type": "application/json", "x-luma-device-id": getListenerDeviceId() },
            body: JSON.stringify(initialLibrary),
          }).catch(() => undefined);
          markListenerProfileSynced(linkedProfile.id);
          const refreshedProfiles = await fetchListenerProfiles().catch(() => []);
          restoreGoogleProfilesForSession(refreshedProfiles);
          const refreshedIds = new Set(refreshedProfiles.map((profile) => profile.id));
        const localOnlyProfiles = readListenerProfiles().filter((profile) => !profile.familySynced && !refreshedIds.has(profile.id));
        replaceListenerProfiles([...localOnlyProfiles, ...refreshedProfiles]);
        }
        googleAccessTokenRef.current = "";
        setListenerProfiles(readListenerProfiles());
        activateListenerProfile(linkedProfile.id);
        return { status: "linked", email: googleProfile.email };
      }

      googleAccessTokenRef.current = googleProfile.accessToken;
      setGoogleSessionEmail(googleProfile.email);
      if (!profileDraft.trim()) setProfileDraft(googleProfile.name);
      setProfileEmail(googleProfile.email);
      setGoogleEmail(googleProfile.email);
      if (googleProfile.picture) setProfileAvatar(googleProfile.picture);
      setIdentityNotice("Google is connected. Linking this listener and its library…");
      return { status: "connected", email: googleProfile.email };
    } catch (error) {
      const responseStatus = error instanceof ListenerProfileRequestError ? error.status : undefined;
      const responseCode = error instanceof ListenerProfileRequestError ? error.code : typeof error === "object" && error && "code" in error ? String(error.code) : undefined;
      if (isGoogleSessionExpired(responseStatus, responseCode, error instanceof Error ? error.message : "")) markGoogleSessionExpired();
      const message = googleSignInErrorMessage(error);
      setIdentityNotice(message);
      if (keepListener) toast.error("Couldn’t reconnect Google", { description: message, id: "luma-google-reconnect" });
      return null;
    }
  };

  const reconnectGoogleForReports = async () => {
    if (!googleConfigured) throw new Error("Google sign-in needs a Web Client ID before report access can be checked.");
    let googleProfile: Awaited<ReturnType<typeof signInWithGoogle>>;
    try {
      googleProfile = await signInWithGoogle();
    } catch (error) {
      const responseCode = typeof error === "object" && error && "code" in error ? String(error.code) : undefined;
      if (isGoogleSessionExpired(undefined, responseCode, error instanceof Error ? error.message : "")) markGoogleSessionExpired();
      throw error;
    }
    clearGoogleSessionExpired();
    setGoogleSessionEmail(googleProfile.email);
  };

  const listenerProfileLimitReached = listenerProfiles.length >= 7 && !googleEmail;

  const continueWithGoogle = async () => {
    if (!googleConfigured) throw new Error("Google sign-in needs a Web Client ID before a listener can continue.");
    let googleProfile: Awaited<ReturnType<typeof signInWithGoogle>>;
    try {
      googleProfile = await signInWithGoogle();
    } catch (error) {
      const responseCode = typeof error === "object" && error && "code" in error ? String(error.code) : undefined;
      if (isGoogleSessionExpired(undefined, responseCode, error instanceof Error ? error.message : "")) markGoogleSessionExpired();
      throw error;
    }
    clearGoogleSessionExpired();
    setGoogleSessionEmail(googleProfile.email);
    if (googleProfile.profileId) {
      const remoteProfiles = await fetchListenerProfiles();
      restoreGoogleProfilesForSession(remoteProfiles);
      const linkedProfile = remoteProfiles.find((profile) => profile.id === googleProfile.profileId);
      if (!linkedProfile) throw new Error("Luma verified this Google account but could not load its saved library. Check the connection and try again.");

      const selectedId = readSelectedListenerProfileId();
      const selectedIdentity = selectedId ? readListenerIdentity(selectedId) : null;
      const alreadySynced = remoteProfiles.some((profile) => profile.id === selectedId && profile.familySynced);
      const belongsToAnotherGoogle = Boolean(selectedIdentity?.googleEmail && selectedIdentity.googleEmail.toLocaleLowerCase() !== googleProfile.email.toLocaleLowerCase());
      if (selectedId && selectedId !== linkedProfile.id && !alreadySynced && !belongsToAnotherGoogle) {
        let localLibrary: SavedProfile = {};
        try {
          localLibrary = JSON.parse(localStorage.getItem(`luma-profile:${selectedId}`) || "{}") as SavedProfile;
        } catch { /* Keep the malformed local copy untouched and restore the Google library. */ }
        const response = await fetch(`${localAudioApi()}/profile?profile=${encodeURIComponent(linkedProfile.id)}`, { cache: "no-store", credentials: "same-origin", headers: { "x-luma-device-id": getListenerDeviceId() } });
        const remoteResult = await response.json().catch(() => null) as { profile?: SavedProfile; error?: string; code?: string } | null;
        if (!response.ok) {
          if (isGoogleSessionExpired(response.status, remoteResult?.code, remoteResult?.error)) markGoogleSessionExpired();
          throw new ListenerProfileRequestError(remoteResult?.error || "Google's saved library could not be loaded. Your local library is unchanged.", response.status, remoteResult?.code);
        }
        const remoteLibrary = remoteResult?.profile || {};
        const merged = mergeSavedProfiles(remoteLibrary, localLibrary);
        const targetName = remoteLibrary.profileName?.trim() || linkedProfile.name || googleProfile.name;
        // Linking an existing Google account may merge listening data from a
        // local profile, but its avatar belongs to the Google account's primary
        // listener and must not be inherited from another family profile.
        const targetAvatar = linkedProfile.avatarDataUrl || remoteLibrary.profileAvatar || googleProfile.picture || "";
        const payload: SavedProfile = {
          ...merged,
          profileName: targetName,
          profileEmail: googleProfile.email,
          profileAvatar: targetAvatar,
          googleEmail: googleProfile.email,
          googleName: googleProfile.name,
        };
        await saveListenerProfileRemote({ ...linkedProfile, name: targetName, avatarDataUrl: targetAvatar }, googleProfile.accessToken);
        const saveResponse = await fetch(`${localAudioApi()}/profile?profile=${encodeURIComponent(linkedProfile.id)}`, {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json", "x-luma-device-id": getListenerDeviceId() },
          body: JSON.stringify(payload),
        });
        const saveResult = await saveResponse.json().catch(() => null) as { error?: string; code?: string } | null;
        if (!saveResponse.ok) {
          if (isGoogleSessionExpired(saveResponse.status, saveResult?.code, saveResult?.error)) markGoogleSessionExpired();
          throw new ListenerProfileRequestError(saveResult?.error || "The local library could not be merged. Its copy remains on this device.", saveResponse.status, saveResult?.code);
        }
        try {
          localStorage.setItem(`luma-profile:${linkedProfile.id}`, JSON.stringify(payload));
        } catch { /* Remote hydration still runs on reload. */ }
      } else {
        const response = await fetch(`${localAudioApi()}/profile?profile=${encodeURIComponent(linkedProfile.id)}`, { cache: "no-store", credentials: "same-origin", headers: { "x-luma-device-id": getListenerDeviceId() } }).catch(() => null);
        const remoteResult = response && response.ok ? await response.json().catch(() => null) as { profile?: SavedProfile } | null : null;
        if (remoteResult?.profile) {
          try {
            localStorage.setItem(`luma-profile:${linkedProfile.id}`, JSON.stringify({
              ...remoteResult.profile,
              profileName: remoteResult.profile.profileName?.trim() || linkedProfile.name || googleProfile.name,
              profileEmail: googleProfile.email,
              profileAvatar: linkedProfile.avatarDataUrl || remoteResult.profile.profileAvatar || googleProfile.picture || "",
              googleEmail: googleProfile.email,
              googleName: googleProfile.name,
            }));
          } catch { /* Remote hydration still runs on reload. */ }
        }
      }

      const remoteIds = new Set(remoteProfiles.map((profile) => profile.id));
      const localOnlyProfiles = readListenerProfiles().filter((profile) => !profile.familySynced && !remoteIds.has(profile.id));
      replaceListenerProfiles([...localOnlyProfiles, ...remoteProfiles]);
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
      saveListenerProfile({ ...linkedProfile, avatarDataUrl: linkedProfile.avatarDataUrl || googleProfile.picture, familySynced: true, syncPending: false });
      setListenerProfiles(readListenerProfiles());
      activateListenerProfile(linkedProfile.id);
      return;
    }

    const profile = createListenerProfile(googleProfile.name || googleProfile.email.split("@")[0], false);
    const linkedProfile = { ...profile, avatarDataUrl: googleProfile.picture, familySynced: true, syncPending: true };
    saveListenerProfile(linkedProfile);
    writeListenerIdentity({
      name: linkedProfile.name,
      email: googleProfile.email,
      avatarDataUrl: googleProfile.picture,
      googleEmail: googleProfile.email,
      googleName: googleProfile.name,
      createdAt: linkedProfile.createdAt,
    }, linkedProfile.id);
    const freshLibrary: SavedProfile = {
      liked: [],
      likedTracks: [],
      playlists: [],
      listeningHistory: [],
      playbackHistory: [],
      upNext: [],
      profileName: linkedProfile.name,
      profileEmail: googleProfile.email,
      profileAvatar: googleProfile.picture,
      googleEmail: googleProfile.email,
      googleName: googleProfile.name,
      profileAccent: profileColors[0],
      darkMode,
    };
    localStorage.setItem(`luma-profile:${linkedProfile.id}`, JSON.stringify(freshLibrary));
    try {
      await saveListenerProfileRemote(linkedProfile, googleProfile.accessToken);
      await fetch(`${localAudioApi()}/profile?profile=${encodeURIComponent(linkedProfile.id)}`, {
        method: "POST",
        credentials: "same-origin",
        headers: { "Content-Type": "application/json", "x-luma-device-id": getListenerDeviceId() },
        body: JSON.stringify(freshLibrary),
      }).catch(() => undefined);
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
    const profileExistsRemotely = profile.familySynced || profile.syncPending !== true;
    if (profileExistsRemotely && !backendReady) throw new Error("Reconnect to Luma before deleting this synced listener.");
    setProfileDeleteBusy(true);
    try {
      if (profileExistsRemotely) {
        try {
          await deleteListenerProfileRemote(profileId);
        } catch (error) {
          const needsGoogleReconnect = profile.familySynced
            && error instanceof ListenerProfileRequestError
            && [401, 403, 404].includes(error.status);
          if (!needsGoogleReconnect) {
            // A device profile can be stale in this browser after it was removed remotely.
            if (!profile.familySynced && error instanceof ListenerProfileRequestError && error.status === 404) {
              // Its local copy can still be removed below.
            } else {
              throw error;
            }
          } else {
            if (!googleConfigured) throw new Error("Reconnect the Google account that owns this listener, then try deleting it again.");
            setIdentityNotice("Reconnect the Google account that owns this family listener…");
            const googleProfile = await signInWithGoogle(googleEmail);
            googleAccessTokenRef.current = googleProfile.accessToken;
            setGoogleSessionEmail(googleProfile.email);
            clearGoogleSessionExpired();
            try {
              await deleteListenerProfileRemote(profileId);
            } catch (retryError) {
              if (retryError instanceof ListenerProfileRequestError && retryError.status === 404) {
                throw new Error("Google still cannot find this listener in the connected family. Refresh the listener list and confirm the owning account before trying again.");
              }
              throw retryError;
            }
          }
        }
      }
      const wasActive = readSelectedListenerProfileId() === profileId && hasActiveListenerSession(profileId);
      localStorage.removeItem(`${PENDING_LIBRARY_SYNC_PREFIX}${profileId}`);
      removeListenerProfileLocal(profileId);
      setListenerProfiles(readListenerProfiles());
      setProfileSelectionNotice(`${profile.name} was deleted.`);
      setIdentityNotice(`${profile.name} was deleted.`);
      setProfileDeleteCandidate(null);
      if (wasActive) {
        pausePlayback();
        setProfileOpen(false);
        window.location.assign(window.location.pathname);
      }
    } finally {
      setProfileDeleteBusy(false);
    }
  };

  const syncProfileWithGoogleFamily = async (profile: (typeof listenerProfiles)[number], accountEmail = googleEmail, accessToken = "") => {
    if (!accountEmail) {
      setIdentityNotice("Connect Google first, then add this listener to the family.");
      return false;
    }
    if (!navigator.onLine) {
      setIdentityNotice("Reconnect to Luma before syncing a family profile.");
      return false;
    }
    setFamilySyncBusyId(profile.id);
    setIdentityNotice("");
    try {
      await saveListenerProfileRemote(profile, accessToken || undefined, true);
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
          const result = await response.json().catch(() => null) as { error?: string; code?: string } | null;
          if (!response.ok) {
            if (isGoogleSessionExpired(response.status, result?.code, result?.error)) markGoogleSessionExpired();
            throw new ListenerProfileRequestError(result?.error || "The listener was added, but its library could not sync yet.", response.status, result?.code);
          }
        }
      }
      const remoteProfiles = await fetchListenerProfiles();
      if (!remoteProfiles.some((entry) => entry.id === profile.id && entry.familySynced)) {
        throw new Error("Luma could not confirm that this listener is synced. Try syncing again.");
      }
      restoreGoogleProfilesForSession(remoteProfiles);
      const remoteIds = new Set(remoteProfiles.map((profile) => profile.id));
      const localOnlyProfiles = readListenerProfiles().filter((profile) => !profile.familySynced && !remoteIds.has(profile.id));
      replaceListenerProfiles([...localOnlyProfiles, ...remoteProfiles]);
      setListenerProfiles(readListenerProfiles());
      setIdentityNotice(profile.name + " now syncs through your Google family. Their library stays separate.");
      return true;
    } catch (error) {
      const message = error instanceof Error ? error.message : "This listener could not join the Google family.";
      setIdentityNotice(message);
      if (googleReconnectInFlightRef.current) toast.error("Couldn’t sync this listener", { description: message, id: "luma-google-reconnect" });
      return false;
    } finally {
      setFamilySyncBusyId(null);
    }
  };

  const connectAndSyncGoogleProfile = async () => {
    if (googleReconnectInFlightRef.current) return;
    googleReconnectInFlightRef.current = true;
    googleSessionRevisionRef.current += 1;
    setGoogleReconnectBusy(true);
    setIdentityNotice("");
    try {
      const profileId = getListenerProfileId();
      const profile = readListenerProfiles().find((item) => item.id === profileId);
      const identity = readListenerIdentity(profileId);
      const expectedEmail = googleEmail || identity.googleEmail;
      const sessionMatchesProfile = Boolean(googleSessionEmail && (!expectedEmail || expectedEmail.toLowerCase() === googleSessionEmail.toLowerCase()));
      const useSession = !googleSessionExpired && sessionMatchesProfile && profile && !profile.familySynced;
      const result = useSession
        ? { status: "connected" as const, email: googleSessionEmail }
        : await connectGoogleProfile(expectedEmail, Boolean(profile));
      if (!result || result.status === "linked") return;
      if (!profile) {
        setIdentityNotice("Google is connected, but Luma could not find this listener on the device.");
        return;
      }
      const targetName = profileDraft.trim().slice(0, 60) || profileName.trim().slice(0, 60) || profile.name;
      const synced = await syncProfileWithGoogleFamily({ ...profile, name: targetName }, result.email, useSession ? "" : googleAccessTokenRef.current);
      if (!synced) return;
      // Re-read the server session after linking. A successful profile write
      // alone does not prove this browser kept its Google session cookie, and
      // stale local state otherwise leaves the controls showing Connect again.
      const confirmedSession = await fetchGoogleSession(AbortSignal.timeout(12_000));
      if (!confirmedSession.authenticated || confirmedSession.email?.toLocaleLowerCase() !== result.email.toLocaleLowerCase()) {
        setGoogleSessionEmail(confirmedSession.authenticated ? confirmedSession.email || "" : "");
        throw new Error("The listener synced, but this browser did not keep the Google session. Allow first-party cookies and reconnect.");
      }
      clearGoogleSessionExpired();
      setGoogleSessionEmail(confirmedSession.email);
      writeListenerIdentity({
        ...identity,
        name: targetName,
        email: result.email,
        googleEmail: result.email,
        googleName: targetName,
        createdAt: identity.createdAt || profile.createdAt,
      }, profileId);
      const libraryKey = `luma-profile:${profileId}`;
      try {
        const savedLibrary = JSON.parse(localStorage.getItem(libraryKey) || "{}") as SavedProfile;
        localStorage.setItem(libraryKey, JSON.stringify({ ...savedLibrary, profileName: targetName, profileEmail: result.email, googleEmail: result.email, googleName: targetName }));
      } catch { /* The listener identity and visible account status still update locally. */ }
      setGoogleEmail(result.email);
      setProfileEmail(result.email);
      setProfileReady(true);
      setListenerProfiles(readListenerProfiles());
      setProfileName(targetName);
      setProfileDraft(targetName);
      toast.success("Google sync is on", { description: targetName, id: "luma-google-reconnect" });
    } catch (error) {
      const message = error instanceof Error ? error.message : "Try connecting again.";
      setIdentityNotice(message);
      toast.error("Couldn’t sync this listener", { description: message, id: "luma-google-reconnect" });
    } finally {
      googleAccessTokenRef.current = "";
      googleReconnectInFlightRef.current = false;
      setGoogleReconnectBusy(false);
    }
  };

  const activeListener = listenerProfiles.find((profile) => profile.id === readSelectedListenerProfileId());
  const showGoogleDisconnect = Boolean(googleEmail || googleSessionEmail || googleSessionExpired || activeListener?.familySynced || activeListener?.googleLinked);
  const hasActiveGoogleSession = !googleSessionExpired && Boolean(googleSessionEmail && (!googleEmail || googleEmail.toLocaleLowerCase() === googleSessionEmail.toLocaleLowerCase()));
  const activeLibrarySyncedWithGoogle = hasActiveGoogleSession && Boolean(activeListener?.familySynced);
  const googleSessionMismatch = Boolean(googleSessionEmail && googleEmail && googleSessionEmail.toLocaleLowerCase() !== googleEmail.toLocaleLowerCase());
  const googleSyncNeedsAttention = !googleSessionExpired
    && Boolean(googleEmail || hasActiveGoogleSession || activeListener?.familySynced)
    && !activeLibrarySyncedWithGoogle;
  const googleSyncNoticeMessage = googleSessionMismatch
    ? `${googleSessionEmail} is signed in here, but this listener is linked to ${googleEmail}.`
    : hasActiveGoogleSession
      ? `${googleSessionEmail} is connected here, but this listener is saved only on this device.`
      : googleEmail
        ? `${googleEmail} is linked to this listener, but this browser is not connected to Google.`
        : "Google is not connected in this browser. Reconnect to load this listener’s synced library.";
  const googleAccountStatus = googleSessionExpired
    ? "Google session expired. Reconnect here to continue syncing this listener."
    : googleSessionMismatch
      ? `${googleSessionEmail} is active here, but this listener is linked to ${googleEmail}.`
      : activeLibrarySyncedWithGoogle
        ? `${googleSessionEmail} · synced across devices`
        : hasActiveGoogleSession
          ? `${googleSessionEmail} is connected here, but this listener is not linked yet.`
          : googleEmail
            ? `${googleEmail} is linked to this listener, but this browser is not connected.`
            : "This listener is saved only on this device. Connect Google here to sync across devices.";
  const googleAccountMenuStatus = googleSessionExpired
    ? "Session expired"
    : activeLibrarySyncedWithGoogle
      ? "Synced on this browser"
      : googleSessionMismatch
        ? "Different Google account on this browser"
        : hasActiveGoogleSession
          ? "Connected · listener not synced"
          : googleEmail || activeListener?.familySynced
            ? "Linked · reconnect this browser"
            : "Not connected on this browser";
  const googleReconnectLabel = googleReconnectBusy ? "Checking Google…" : !googleConfigured ? "Setup required"
    : activeLibrarySyncedWithGoogle ? "Refresh connection" : hasActiveGoogleSession ? "Sync this listener"
    : showGoogleDisconnect ? "Reconnect Google" : "Connect Google";
  useEffect(() => {
    queueMicrotask(() => setGoogleSyncNoticeRead(false));
  }, [activeListener?.id, googleSyncNeedsAttention]);
  const sharedLibrarySnapshotRef = useRef({ liked, likedTracks, removedLikedIds, likedChanges, playlists, removedPlaylistIds, listeningHistory, profileName, profileEmail, profileAvatar, profileAccent, darkMode, notificationsRead, publicProfileEnabled });
  const flushPendingLibrarySyncRef = useRef(flushPendingLibrarySync);
  useEffect(() => { flushPendingLibrarySyncRef.current = flushPendingLibrarySync; }, [flushPendingLibrarySync]);
  useEffect(() => {
    sharedLibrarySnapshotRef.current = { liked, likedTracks, removedLikedIds, likedChanges, playlists, removedPlaylistIds, listeningHistory, profileName, profileEmail, profileAvatar, profileAccent, darkMode, notificationsRead, publicProfileEnabled };
  }, [darkMode, liked, likedChanges, likedTracks, listeningHistory, notificationsRead, playlists, profileAccent, profileAvatar, profileEmail, profileName, publicProfileEnabled, removedLikedIds, removedPlaylistIds]);

  useEffect(() => {
    const profileId = activeListener?.familySynced ? activeListener.id : "";
    if (!backendReady || !startupResolved || !profileReady || !googleSessionEmail || !profileId || googleSessionExpired) return;
    let active = true;
    let loading = false;
    let pausedUntilVisible = false;
    let retryDelayMs = 20_000;
    let retryAfter = 0;
    const controller = new AbortController();
    const refreshSharedLibrary = async () => {
      if (loading || pausedUntilVisible || Date.now() < retryAfter || document.visibilityState === "hidden" || profileSaveTimeoutRef.current !== null || profileSaveInFlightRef.current) return;
      if (localStorage.getItem(`${PENDING_LIBRARY_SYNC_PREFIX}${profileId}`)) {
        await flushPendingLibrarySyncRef.current(profileId);
        return;
      }
      loading = true;
      const snapshotAtRequest = sharedLibrarySnapshotRef.current;
      try {
        const response = await fetch(`${localAudioApi()}/profile?profile=${encodeURIComponent(profileId)}`, {
          cache: "no-store",
          credentials: "same-origin",
          headers: { "x-luma-device-id": getListenerDeviceId() },
          signal: controller.signal,
        });
        const result = await response.json().catch(() => ({})) as { profile?: SavedProfile; error?: string; code?: string };
        if (!response.ok) {
          if (isGoogleSessionExpired(response.status, result.code, result.error)) markGoogleSessionExpired();
          throw new ListenerProfileRequestError(result.error || "Could not refresh the shared listener library.", response.status, result.code);
        }
        const saved = result.profile;
        if (!saved || !active) return;
        // A refresh may have started before the listener changed a playlist.
        // Never let that older response replace local edits while their debounced
        // write is waiting or in flight.
        if (profileSaveTimeoutRef.current !== null || profileSaveInFlightRef.current || sharedLibrarySnapshotRef.current !== snapshotAtRequest) return;
        const snapshot = sharedLibrarySnapshotRef.current;
        const nextLikedChanges = saved.likedChanges && typeof saved.likedChanges === "object" ? saved.likedChanges : {};
        const nextRemovedLikedIds = (Array.isArray(saved.removedLikedIds) ? saved.removedLikedIds.filter((id) => typeof id === "string") : []).filter((id) => nextLikedChanges[id]?.liked !== true);
        const removedLikedSet = new Set(nextRemovedLikedIds);
        const nextLiked = (Array.isArray(saved.liked) ? saved.liked.map((id) => legacySeedTrackIds[id] || id) : []).filter((id) => !removedLikedSet.has(id) && nextLikedChanges[id]?.liked !== false);
        for (const [id, change] of Object.entries(nextLikedChanges)) if (change.liked && !removedLikedSet.has(id) && !nextLiked.includes(id)) nextLiked.push(id);
        const nextLikedTracks = (Array.isArray(saved.likedTracks) ? saved.likedTracks.map(normalizeSavedTrack) : []).filter((track) => !removedLikedSet.has(track.id) && !removedLikedSet.has(track.videoId) && nextLikedChanges[track.videoId || track.id]?.liked !== false);
        const nextRemovedPlaylistIds = Array.isArray(saved.removedPlaylistIds)
          ? [...new Set(saved.removedPlaylistIds.filter((id) => typeof id === "string" && id.trim()))].slice(-1000)
          : [];
        const removedPlaylistSet = new Set(nextRemovedPlaylistIds);
        const nextPlaylists = Array.isArray(saved.playlists) ? saved.playlists.filter((playlist) => playlist?.id && playlist?.name && Array.isArray(playlist.tracks) && !removedPlaylistSet.has(playlist.id)).map((playlist) => ({
          ...playlist,
          tracks: playlist.tracks.map(normalizeSavedTrack),
        })) : [];
        const nextHistory = Array.isArray(saved.listeningHistory)
          ? normalizeListeningHistory(
              saved.listeningHistory.filter((item) => item?.track?.videoId && Number.isFinite(item.plays)),
              Array.isArray(saved.playbackHistory) ? saved.playbackHistory : [],
            ).map((item) => ({ ...item, track: normalizeSavedTrack(item.track) }))
          : [];
        if (JSON.stringify(snapshot.liked) !== JSON.stringify(nextLiked)) setLiked(nextLiked);
        if (JSON.stringify(snapshot.removedLikedIds) !== JSON.stringify(nextRemovedLikedIds)) setRemovedLikedIds(nextRemovedLikedIds);
        if (JSON.stringify(snapshot.likedChanges) !== JSON.stringify(nextLikedChanges)) setLikedChanges(nextLikedChanges);
        if (JSON.stringify(snapshot.likedTracks) !== JSON.stringify(nextLikedTracks)) setSavedLikedTracks(nextLikedTracks);
        if (JSON.stringify(snapshot.playlists) !== JSON.stringify(nextPlaylists)) setPlaylists(nextPlaylists);
        if (JSON.stringify(snapshot.removedPlaylistIds) !== JSON.stringify(nextRemovedPlaylistIds)) setRemovedPlaylistIds(nextRemovedPlaylistIds);
        if (JSON.stringify(snapshot.listeningHistory) !== JSON.stringify(nextHistory)) setListeningHistory(nextHistory);
        if (typeof saved.profileName === "string" && saved.profileName !== snapshot.profileName) {
          setProfileName(saved.profileName);
          setProfileDraft(saved.profileName);
        }
        if (typeof saved.profileEmail === "string" && saved.profileEmail !== snapshot.profileEmail) setProfileEmail(saved.profileEmail);
        if (typeof saved.profileAvatar === "string" && saved.profileAvatar !== snapshot.profileAvatar) setProfileAvatar(saved.profileAvatar);
        if (typeof saved.publicProfileEnabled === "boolean" && saved.publicProfileEnabled !== snapshot.publicProfileEnabled) setPublicProfileEnabled(saved.publicProfileEnabled);
        if (typeof saved.profileAccent === "string" && profileColors.includes(saved.profileAccent) && saved.profileAccent !== snapshot.profileAccent) setProfileAccent(saved.profileAccent);
        if (typeof saved.notificationsRead === "boolean" && saved.notificationsRead !== snapshot.notificationsRead) setNotificationsRead(saved.notificationsRead);
        retryDelayMs = 20_000;
        retryAfter = 0;
      } catch (error) {
        // Keep the last local library and back off when the service is unavailable.
        if (active && !controller.signal.aborted) {
          if (error instanceof ListenerProfileRequestError && isGoogleSessionExpired(error.status, error.code, error.message)) markGoogleSessionExpired();
          if (error instanceof ListenerProfileRequestError && (error.status === 401 || error.status >= 500)) {
            pausedUntilVisible = true;
            return;
          }
          retryAfter = Date.now() + retryDelayMs;
          retryDelayMs = Math.min(120_000, retryDelayMs * 2);
        }
      } finally {
        loading = false;
      }
    };
    const refreshWhenVisible = () => {
      if (document.visibilityState !== "visible") return;
      pausedUntilVisible = false;
      retryAfter = 0;
      void refreshSharedLibrary();
    };
    const interval = window.setInterval(() => void refreshSharedLibrary(), 20_000);
    document.addEventListener("visibilitychange", refreshWhenVisible);
    window.addEventListener("focus", refreshWhenVisible);
    return () => {
      active = false;
      controller.abort();
      window.clearInterval(interval);
      document.removeEventListener("visibilitychange", refreshWhenVisible);
      window.removeEventListener("focus", refreshWhenVisible);
    };
  }, [activeListener?.familySynced, activeListener?.id, backendReady, googleSessionEmail, googleSessionExpired, markGoogleSessionExpired, profileReady, startupResolved]);

  const handlePlayerAudioLoadStart = (audio: HTMLAudioElement) => {
    if (audioRef.current === audio && playbackWantedRef.current) setTrackLoading(true);
  };
  const handlePlayerAudioMetadata = (audio: HTMLAudioElement) => {
    if (audioRef.current !== audio) return;
    const duration = Number.isFinite(audio.duration) ? audio.duration : 0;
    setDurationSeconds(duration);
    const resume = retryPositionRef.current;
    if (resume?.request === playbackRequestRef.current && resume.source === audio.getAttribute("src")) {
      retryPositionRef.current = null;
      if (resume.position > 0 && duration > 0) {
        audio.currentTime = Math.min(resume.position, Math.max(0, duration - 1));
        playbackClock.setPosition(audio.currentTime);
      }
    }
  };
  const handlePlayerAudioCanPlay = (audio: HTMLAudioElement) => {
    if (audioRef.current === audio && playbackWantedRef.current) setTrackLoading(false);
  };
  const handlePlayerAudioWaiting = (audio: HTMLAudioElement) => {
    if (audioRef.current !== audio || !playbackWantedRef.current || audio.paused || audio.ended) return;
    setTrackLoading(true);
    watchPlayback(audio);
  };
  const previewPlaybackPosition = (position: number) => {
    progressSeekRef.current = true;
    playbackClock.setPosition(position);
  };
  const seekPlaybackPosition = (position: number) => {
    if (audioRef.current) audioRef.current.currentTime = position;
    playbackClock.setPosition(position);
    progressSeekRef.current = false;
  };
  const handlePlayerAudioTimeUpdate = (audio: HTMLAudioElement) => {
    if (audioRef.current === audio && !progressSeekRef.current && !audio.seeking) playbackClock.setPosition(audio.currentTime);
  };
  const handlePlayerAudioSeeked = (audio: HTMLAudioElement) => {
    if (audioRef.current === audio) {
      progressSeekRef.current = false;
      playbackClock.setPosition(audio.currentTime);
    }
  };
  const handlePlayerAudioPlay = (audio: HTMLAudioElement) => {
    syncPlaybackSpectrumPlayback(audio, true);
    if (audioRef.current === audio && playbackWantedRef.current && !audio.paused) {
      playingRef.current = true;
      setPlaying(true);
    }
  };
  const handlePlayerAudioPlaying = (audio: HTMLAudioElement) => {
    if (audioRef.current === audio && playbackWantedRef.current && !audio.paused) {
      clearPlaybackDeadline();
      playingRef.current = true;
      setPlaying(true);
      setTrackLoading(false);
      setPlayerRecovery(false);
      setPlayerError("");
    }
  };
  const handlePlayerAudioPause = (audio: HTMLAudioElement) => {
    syncPlaybackSpectrumPlayback(audio, false);
    if (audioRef.current === audio) {
      // Natural completion fires pause before ended. Keep the media session
      // playing while ended advances the queue, especially in the background.
      if (audio.ended || !audio.paused || recoveryControllerRef.current) return;
      clearPlaybackDeadline();
      if (djTransitionInProgressRef.current) finishDjMixTransition();
      playingRef.current = false;
      setPlaying(false);
      setTrackLoading(false);
    }
  };
  const handlePlayerAudioEnded = (audio: HTMLAudioElement) => {
    if (audioRef.current !== audio || !playbackWantedRef.current || !audio.ended) return;
    playbackWantedRef.current = false;
    clearPlaybackDeadline();
    if (repeatEnabled && canStartTrack(currentRef.current)) selectTrack(currentRef.current, "history", "keep", "preserve");
    else if (!stepTrack(1)) {
      const endedTrack = currentRef.current;
      if (queueModeRef.current !== "discovery" || endedTrack.localUrl || maintenanceMode.enabled || !backendReady || !navigator.onLine) {
        playingRef.current = false;
        setPlaying(false);
        setTrackLoading(false);
        const waitingForNetwork = !navigator.onLine && (upNextRef.current.length > 0 || historyCursorRef.current < playbackHistoryRef.current.length - 1);
        announceQueueChange(waitingForNetwork ? "The remaining songs need a connection. Your queue is saved." : "End of this queue. Add a song to keep listening.");
        return;
      }
      const request = playbackRequestRef.current;
      const queueVersion = autoplayChainVersionRef.current;
      setSuggestionsError(false);
      setAutoplayRefillLoading(true);
      setTrackLoading(true);
      void (async () => {
        const hardExclusions = [
          endedTrack.videoId,
          ...upNextRef.current.map((item) => item.videoId),
          ...[...sessionPlayedRef.current].slice(-160),
        ];
        try {
          for (let attempt = 0; attempt < 2; attempt += 1) {
            if (request !== playbackRequestRef.current || queueVersion !== autoplayChainVersionRef.current || audioRef.current !== audio || !navigator.onLine) return;
            const exclude = attempt === 0
              ? hardExclusions
              : [endedTrack.videoId, ...upNextRef.current.map((item) => item.videoId), ...[...sessionPlayedRef.current].slice(-18)];
            let candidates: Track[];
            try {
              candidates = await requestTrackRecommendations(endedTrack, exclude);
            } catch (error) {
              if (attempt === 0) continue;
              throw error;
            }
            if (request !== playbackRequestRef.current || queueVersion !== autoplayChainVersionRef.current || audioRef.current !== audio || !navigator.onLine) return;
            const blocked = new Set(exclude);
            const blockedRecordings = new Set([
              endedTrack,
              ...upNextRef.current,
              ...playbackHistoryRef.current,
              ...listeningHistory.slice(0, 20).map((item) => item.track),
              ...catalog.filter((track) => sessionPlayedRef.current.has(track.videoId)),
            ].map(trackRecordingKey));
            const additions: Track[] = [];
            for (const item of candidates) {
              const identity = trackRecordingKey(item);
              if (blocked.has(item.videoId) || blockedRecordings.has(identity) || item.localUrl) continue;
              blocked.add(item.videoId);
              blockedRecordings.add(identity);
              additions.push(item);
            }
            if (upNextRef.current.length && stepTrack(1)) return;
            if (!additions.length) continue;
            const next = orderAutoplaySuggestions(additions, shuffleEnabled, discoverySalt)[0];
            const rest = uniqueRecordingTracks(additions, [next]);
            selectTrack(next, "push", rest, "preserve", true);
            return;
          }
          toast.info("No more suggestions right now", { description: "The rest of this queue has finished." });
        } catch {
          if (request === playbackRequestRef.current && queueVersion === autoplayChainVersionRef.current && navigator.onLine) {
            setSuggestionsError(true);
            toast.error("Couldn’t load the next song", { description: "Check your connection and try again." });
          }
        } finally {
          if (request === playbackRequestRef.current && audioRef.current === audio) {
            setTrackLoading(false);
            if (audio.ended) {
              playingRef.current = false;
              setPlaying(false);
            }
            const activeCurrentChain = [...autoplayRefillRequestsRef.current.keys()]
              .some((key) => key.startsWith(`${autoplayChainVersionRef.current}:`));
            setAutoplayRefillLoading(activeCurrentChain);
          }
        }
      })();
    }
  };
  const handlePlayerAudioError = (audio: HTMLAudioElement) => {
    if (!audio.error) return;
    if (audioRef.current === audio) {
      if (!playbackWantedRef.current) return;
      if (djTransitionInProgressRef.current) finishDjMixTransition();
      void recoverPlayback();
      return;
    }
    const failedTrackId = audio.dataset.trackId;
    if (failedTrackId) audio.dataset.failedTrackId = failedTrackId;
    djPreparedTrackRef.current = null;
    delete audio.dataset.trackId;
  };

  const unreadCommunityCount = communityNotifications.filter((item) => !communityNotificationReadKeys.includes(communityNotificationKey(item))).length;
  const newestMaintenanceFirst = [...maintenanceHistory].reverse();
  const activeMaintenanceNotice = maintenanceMode.enabled
    ? newestMaintenanceFirst.find((notice) => notice.enabled) || {
      id: maintenanceNotificationKey(maintenanceMode),
      enabled: true,
      message: maintenanceMode.message,
      updatedAt: maintenanceMode.updatedAt,
    }
    : null;
  const latestUnreadMaintenanceCompletion = newestMaintenanceFirst.find((notice) =>
    !notice.enabled && !maintenanceReadIds.includes(notice.id || maintenanceNotificationKey(notice)),
  );
  const maintenanceInboxItems: NonNullable<LumaMaintenanceState["history"]> = [activeMaintenanceNotice, latestUnreadMaintenanceCompletion]
    .filter((notice): notice is NonNullable<LumaMaintenanceState["history"]>[number] => Boolean(notice))
    .filter((notice, index, items) => items.findIndex((item) => item.id === notice.id) === index);
  const unreadMaintenanceCount = maintenanceInboxItems.filter((notice) => !maintenanceReadIds.includes(notice.id || maintenanceNotificationKey(notice))).length;
  const unreadNotificationCount = unreadCommunityCount
    + ticketNotifications.length
    + reporterUpdates.filter((update) => !update.readAt).length
    + unreadMaintenanceCount
    + (googleSessionExpired ? 1 : 0)
    + (googleSyncNeedsAttention && !googleSyncNoticeRead ? 1 : 0)
    + (releaseNoticeRead ? 0 : 1);

  const studioTrackCallbacks: TrackRowCallbacks = {
    currentVideoId: current.videoId,
    playing,
    darkMode,
    networkOnline,
    playlists,
    downloadedIds,
    downloadingTrackIds,
    queuedVideoIds: new Set(upNext.map((item) => item.videoId)),
    playlistAddTarget: playlistAddMode && selectedPlaylist ? selectedPlaylist : null,
    isTrackLiked,
    onPlayTrack: (track) => {
      if (!query.trim() && activeNav === "Songs" && songsCollection !== "for-you") {
        playFromCollection(track, results);
      } else {
        void selectTrack(track);
      }
    },
    onToggleLike: toggleLike,
    onPlayNext: playNext,
    onAddToQueue: addToQueue,
    onShareTrack: shareTrack,
    onSaveForLater: saveTrackForLater,
    onSaveToPlaylist: saveTrackToPlaylist,
    onCreatePlaylistWithTrack: (item) => openPlaylistEditor(undefined, item),
    onSaveOffline: (track) => { void saveTrackOffline(track); },
    onRemoveDownload: (track) => { void removeSavedTrack(track); },
    onQuickAddToActivePlaylist: selectedPlaylist
      ? (track) => addTrackToPlaylist(selectedPlaylist.id, track)
      : undefined,
  };

  const notificationPanelBody = (
    <>
      <div className="notification-heading"><div><strong>Notifications</strong><span className="notification-unread-summary">{unreadNotificationCount ? `${unreadNotificationCount} unread` : "All caught up"}</span></div><button className="notification-mark-read font-mono text-[10px] uppercase" onClick={markAllNotificationsRead} disabled={!unreadNotificationCount}>Mark all read</button></div>
      <div className="notification-scroll">
        {googleSessionExpired && <section className="notification-section" data-category="google-session" aria-label="Google session"><h3 className="notification-section-heading"><UserRound size={13} />Google account <span>Action needed</span></h3><div className="notification-item is-unread"><span className="notification-icon"><UserRound size={16} /></span><span><strong>Google session expired</strong><p>Reconnect to resume library sync.</p></span><button type="button" className="notification-link" onClick={() => void connectAndSyncGoogleProfile()}>Reconnect</button></div></section>}
        {googleSyncNeedsAttention && <section className="notification-section" data-category="google-session" aria-label="Google library sync"><h3 className="notification-section-heading"><UserRound size={13} />Google account <span>Sync needed</span></h3><div className={`notification-item ${googleSyncNoticeRead ? "is-read" : "is-unread"}`}><span className="notification-icon"><UserRound size={16} /></span><span><strong>This listener is not synced here</strong><p>{googleSyncNoticeMessage}</p></span><button type="button" className="notification-link" onClick={() => void connectAndSyncGoogleProfile()}>{hasActiveGoogleSession ? "Sync" : "Connect"}</button></div></section>}
        {ticketNotifications.length > 0 && <section className="notification-section" data-category="reports" aria-label="New reports">
          <h3 className="notification-section-heading"><MessageSquareText size={13} />Reports <span>{ticketNotifications.length}</span></h3>
          {ticketNotifications.map((report) => <a key={report.id} href={`/reports?ticket=${encodeURIComponent(report.id)}`} target="_blank" rel="noopener noreferrer" className="notification-item group is-unread" data-notification-category="reports" onClick={() => markTicketNotificationRead(report.id)}><span className="notification-icon"><MessageSquareText size={16} /></span><span><strong>New user report</strong><p>{report.title} · {report.submitterName}</p><small className="notification-link">Open report desk</small></span><ChevronRight size={16} /></a>)}
        </section>}
        {reporterUpdates.some((update) => !update.readAt) && <section className="notification-section" data-category="ticket-updates" aria-label="Your ticket updates">
          <h3 className="notification-section-heading"><MessageSquareText size={13} />Your ticket updates <span>{reporterUpdates.filter((update) => !update.readAt).length}</span></h3>
          {reporterUpdates.filter((update) => !update.readAt).map((update) => <button key={update.id} type="button" className="notification-item group is-unread" data-notification-category="ticket-updates" onClick={() => void acknowledgeReporterUpdate(update)}><span className="notification-icon"><MessageSquareText size={16} /></span><span><strong>Your report was updated</strong><p>{update.title}</p><small className="notification-link">{reportUpdateMessage(update)} · Mark as read</small></span><ChevronRight size={16} /></button>)}
        </section>}
        {maintenanceInboxItems.length > 0 && <section className="notification-section" data-category="maintenance" aria-label="Maintenance updates">
          <h3 className="notification-section-heading"><Clock3 size={13} />Maintenance <span>{unreadMaintenanceCount ? `${unreadMaintenanceCount} unread` : maintenanceMode.enabled ? "In progress" : "Latest update"}</span></h3>
          {maintenanceInboxItems.map((notice) => {
            const key = notice.id || maintenanceNotificationKey(notice);
            const isRead = maintenanceReadIds.includes(key);
            const expanded = maintenanceExpandedId === key;
            return <article key={key} className={`maintenance-notification${isRead ? " is-read" : " is-unread"}`}>
              <button type="button" className="notification-item group maintenance-notification-trigger" aria-expanded={expanded} onClick={() => setMaintenanceExpandedId((currentItem) => currentItem === key ? "" : key)}>
                <span className="notification-icon"><Clock3 size={16} /></span>
                <span><strong>{notice.enabled ? "Maintenance in progress" : "Luma is back online"}</strong><p>{notice.enabled ? "Online features are paused while Luma is updated." : "Online playback and account features are available again."}</p><small>{isRead ? "Read" : "Tap to view update"} · {new Date(notice.updatedAt).toLocaleString()}</small></span>
                <ChevronRight className={expanded ? "is-expanded" : ""} size={16} />
              </button>
              {expanded && <div className="maintenance-notification-detail"><p>{notice.enabled ? notice.message || "Luma is being updated. Please wait before starting another online track. Local and downloaded music remain available." : "The update is complete. Online playback and account features are available again."}</p>{!isRead && <button type="button" onClick={() => acknowledgeMaintenanceNotice(notice)}>Mark as read</button>}</div>}
            </article>;
          })}
        </section>}
        <section className="notification-section" data-category="product-updates" aria-label="Luma updates">
          <h3 className="notification-section-heading"><Disc3 size={13} />Luma updates <span>1</span></h3>
          <button type="button" className={`notification-item group ${releaseNoticeRead ? "is-read" : "is-unread"}`} data-notification-category="product-updates" onClick={() => setReleaseNotesOpen(true)}><span className="notification-icon"><Disc3 size={16} /></span><span><strong>What’s new in Luma</strong><p>See the improvements in this release.</p><small className="notification-link">{releaseNoticeRead ? "View release notes" : "Read release notes"}</small></span><ChevronRight size={16} /></button>
        </section>
        {communityNotifications.length > 0 && <section className="notification-section" data-category="community" aria-label="Community playlists">
          <h3 className="notification-section-heading"><Globe size={13} />Community playlists <span>{unreadCommunityCount ? `${unreadCommunityCount} new` : communityNotifications.length}</span></h3>
          {communityNotifications.map((item) => {
            const key = communityNotificationKey(item);
            const isRead = communityNotificationReadKeys.includes(key);
            return <button key={key} type="button" className={`notification-item group ${isRead ? "is-read" : "is-unread"}`} data-notification-category="community" onClick={() => { markCommunityNotificationRead(item); navigate("Community playlists"); setCommunityPlaylistId(item.id); }}><span className="notification-icon"><ListMusic size={16} /></span><span><strong>New community playlist</strong><p>{item.ownerName} published “{item.name}”.</p><small className="notification-link">{isRead ? "Open playlist" : "Open playlist · New"}</small></span><ChevronRight size={16} /></button>;
          })}
        </section>}
        {!googleSessionExpired && !googleSyncNeedsAttention && !ticketNotifications.length && !reporterUpdates.some((update) => !update.readAt) && !maintenanceInboxItems.length && releaseNoticeRead && !unreadCommunityCount && <p className="notifications-empty">No new activity. Your latest Luma update remains here for reference.</p>}
      </div>
    </>
  );

  return (
    <>
    {profileSelectionRequired ? (
      <ProfileSelectionScreen
        profiles={listenerProfiles.filter((profile) => (!profile.googleLinked && !disconnectedGoogleProfiles.includes(profile.id)) || Boolean(googleSessionEmail && profile.familySynced))}
        googleAvailable={googleConfigured}
        onGoogleContinue={continueWithGoogle}
        notice={profileSelectionNotice || (disconnectedGoogleProfiles.length && !googleSessionEmail ? "Google disconnected. Connect an account to see its synced listeners; device profiles remain here." : backendReady ? "Device profiles stay on this device. Google profiles can restore their library on another device." : "The audio service is offline. New profiles stay on this device until it reconnects.")}
        onSelect={activateListenerProfile}
        onDelete={deleteProfile}
        onCreate={async ({ name, avatarDataUrl, profileAccent: accent }) => {
          const created = createListenerProfile(name, false);
          const profile = { ...created, avatarDataUrl, profileAccent: accent };
          saveListenerProfile(profile);
          localStorage.setItem(`luma-profile:${profile.id}`, JSON.stringify({ profileName: profile.name, profileAvatar: avatarDataUrl, profileAccent: accent, darkMode }));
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
        onUpdateAppearance={async (profileId, appearance) => {
          const existing = readListenerProfiles().find((item) => item.id === profileId);
          if (!existing) return;
          const updated = { ...existing, ...appearance, syncPending: true };
          saveListenerProfile(updated);
          try {
            const storedProfile = JSON.parse(localStorage.getItem(`luma-profile:${profileId}`) || "null") as SavedProfile | null;
            if (storedProfile) localStorage.setItem(`luma-profile:${profileId}`, JSON.stringify({ ...storedProfile, profileAvatar: appearance.avatarDataUrl, profileAccent: appearance.profileAccent }));
          } catch { /* Listener appearance remains available in the profile registry. */ }
          setListenerProfiles(readListenerProfiles());
          if (backendReady) {
            try {
              await saveListenerProfileRemote(updated);
              markListenerProfileSynced(profileId);
              setListenerProfiles(readListenerProfiles());
              setProfileSelectionNotice(`${updated.name} appearance updated.`);
            } catch {
              setProfileSelectionNotice("Appearance saved here. It will sync when the server is available.");
            }
          } else {
            setProfileSelectionNotice("Appearance saved on this device. It will sync when the server is available.");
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
      <div data-visualizer-mode={visualizerMode} data-playing={playing ? "true" : "false"} className={`app-shell h-dvh w-screen overflow-hidden flex flex-col${darkMode ? " dark-mode" : ""}${startupResolved ? "" : " is-booting"}`}>
        <Toaster
          position="bottom-right"
          offset={{ bottom: 96, right: 20 }}
          mobileOffset={{ bottom: 96, right: 20 }}
          theme={darkMode ? "dark" : "light"}
          duration={7500}
        />
        <div className="flex flex-1 min-h-0 overflow-hidden bg-[var(--luma-canvas)] text-[var(--luma-ink)]">
          <StudioSidebar
            activeNav={activeNav as AppView}
            selectedPlaylistId={selectedPlaylistId}
            currentTrack={current}
            isPlaying={playing}
            likedCount={likedTracks.length}
            downloadedCount={offlineEntries.length}
            playlists={playlists}
            viewerName={viewerName}
            viewerAvatar={viewerAvatar}
            profileAccent={profileAccent}
            topArtist={topArtist}
            googleSynced={activeLibrarySyncedWithGoogle}
            onNavigate={(view) => navigate(view)}
            onOpenPlaylist={openPlaylist}
            onCreatePlaylist={() => openPlaylistEditor()}
            onOpenNowPlaying={openNowPlaying}
            onTogglePlayback={togglePlayback}
          />

          <main className="flex min-w-0 flex-1 flex-col overflow-hidden bg-[var(--luma-canvas)]">
            <StudioTopBar
              query={query}
              searching={searching}
              searchFocused={searchFocused}
              searchActiveIndex={searchActiveIndex}
              searchSuggestions={searchSuggestions}
              searchShellRef={searchShellRef}
              darkMode={darkMode}
              playing={playing}
              detailOpen={detailOpen}
              activeNav={activeNav as AppView}
              visualizerOpen={visualizerOpen}
              visualizerMode={visualizerMode}
              isStandalonePwa={isStandalonePwa}
              unreadNotificationCount={unreadNotificationCount}
              notificationPanelContent={notificationPanelBody}
              viewerName={viewerName}
              viewerAvatar={viewerAvatar}
              profileAccent={profileAccent}
              fallbackMascotId={profileMascots[0]?.id}
              viewer={viewer}
              canManageReports={canManageReports}
              onQueryChange={(value) => {
                setSelectedArtist(null);
                setSelectedArtistId(null);
                setSelectedAlbum(null);
                setAlbumRelease(null);
                setSearchFocused(true);
                setSearchActiveIndex(-1);
                startSearch(value);
              }}
              onClearSearch={() => {
                startSearch("");
                setSearchActiveIndex(-1);
              }}
              onSearchFocus={() => setSearchFocused(true)}
              onSearchBlur={() => {
                setSearchFocused(false);
                setSearchActiveIndex(-1);
              }}
              onSearchKeyDown={handleSearchKeyDown}
              onSearchHoverIndex={setSearchActiveIndex}
              onChooseSuggestion={chooseSearchSuggestion}
              onViewAllResults={() => {
                setSearchCategory("all");
                setSearchFocused(false);
                setSearchActiveIndex(-1);
              }}
              onNavigate={(view) => navigate(view)}
              onOpenNowPlaying={openNowPlaying}
              onInstall={() => { void handleInstall(); }}
              onOpenVisualizer={() => setVisualizerOpen(true)}
              onToggleTheme={() => setDarkMode((value) => !value)}
              googleAccountStatusLabel={googleAccountMenuStatus}
              googleReconnectLabel={googleReconnectLabel}
              googleReconnectBusy={googleReconnectBusy}
              onConnectGoogle={() => {
                if (googleConfigured) void connectAndSyncGoogleProfile();
                else setSettingsOpen(true);
              }}
              onDisconnectGoogle={showGoogleDisconnect && !googleReconnectBusy ? () => void disconnectGoogleAccount() : undefined}
              onOpenProfileModal={() => {
                setProfileDraft(viewerName);
                setIdentityNotice("");
                setProfileOpen(true);
              }}
              onOpenSettings={() => setSettingsOpen(true)}
              onOpenReportCenter={() => setReportCenterOpen(true)}
            />

            <div
              ref={scrollAreaRef}
              className="luma-scroll flex-1 min-h-0 overflow-y-auto overflow-x-clip px-4 py-5 sm:px-6 sm:py-7 lg:px-9 lg:py-8"
            >
              <div ref={viewContentRef} className="mx-auto w-full max-w-[1440px]">
                {playlistAddMode && selectedPlaylist && (
                  <section
                    role="status"
                    aria-live="polite"
                    className="mb-5 flex flex-wrap items-center justify-between gap-3 rounded-[8px] border border-[var(--luma-border)] bg-[var(--luma-surface)] px-4 py-3 text-xs"
                  >
                    <div>
                      <strong className="block font-semibold text-[var(--luma-ink)]">
                        Adding songs to {selectedPlaylist.name}
                      </strong>
                      <span className="text-[var(--luma-muted)]">
                        {playlistAddFeedback ||
                          "Select tracks below to add them without interrupting playback."}
                      </span>
                    </div>
                    <button
                      type="button"
                      onClick={finishAddingPlaylistTracks}
                      className="rounded-[6px] border border-[var(--luma-border)] bg-[var(--luma-canvas)] px-3 py-1.5 font-semibold text-[var(--luma-ink)] hover:bg-[var(--luma-surface-hover)]"
                    >
                      Done
                    </button>
                  </section>
                )}

                  <motion.div
                    key={`${query.trim() ? "search" : activeNav}:${
                      detailOpen
                        ? "player"
                        : selectedAlbum?.id ||
                          selectedArtistId ||
                          selectedPlaylistId ||
                          "root"
                    }`}
                    initial={prefersReducedMotion ? false : { opacity: 0, y: 6 }}
                    animate={{ opacity: 1, y: 0 }}
                    transition={{
                      duration: prefersReducedMotion ? 0 : 0.14,
                      ease: [0.16, 1, 0.3, 1],
                    }}
                  >
                    {/* 1. Album Detail */}
                    {selectedAlbum ? (
                      <StudioAlbumDetailView
                        selectedAlbum={selectedAlbum}
                        albumRelease={albumRelease}
                        albumLoading={albumLoading}
                        albumError={albumError}
                        returnLabel={
                          albumReturnContext?.fromPlayer ? "Back to player" : albumReturnContext?.query
                            ? albumReturnContext.activeNav === "Artists"
                              ? "Back to artist"
                              : "Back to search"
                            : "Back"
                        }
                        cb={studioTrackCallbacks}
                        onBack={returnFromAlbum}
                        onOpenArtist={openArtist}
                        onPlayAlbumTrack={playAlbumTrack}
                      />
                    ) : /* 2. Artist Detail */ selectedArtist ? (
                      <StudioArtistDetailView
                        artistName={selectedArtist}
                        artistCover={
                          artistCover ||
                          searchArtists.find((e) => e.id === selectedArtistId)?.cover ||
                          remoteResults[0]?.cover ||
                          current.cover
                        }
                        artistLoading={artistLoading}
                        artistError={artistError}
                        artistReleases={artistReleases}
                        tracks={remoteResults}
                        searching={searching}
                        searchResultsCurrent={searchResultsCurrent}
                        cb={studioTrackCallbacks}
                        onBack={() => {
                          setSelectedArtist(null);
                          setSelectedArtistId(null);
                        }}
                        onRetry={() => setArtistReloadKey((k) => k + 1)}
                        onOpenAlbum={openAlbum}
                      />
                    ) : /* 3. Search Results */ query.trim() ? (
                      <StudioSearchResultsView
                        query={query}
                        searching={searching}
                        searchResultsCurrent={searchResultsCurrent && searchResultScope === searchScope}
                        online={networkOnline}
                        searchCategory={searchCategory}
                        searchArtists={searchArtists}
                        searchAlbums={searchAlbums}
                        tracks={results}
                        searchHasMore={searchHasMore}
                        searchPage={searchPage}
                        searchError={searchError}
                        cb={studioTrackCallbacks}
                        onSetCategory={(cat) => {
                          const nextScope = cat === "artists" || cat === "albums" ? cat : "all";
                          if (nextScope !== searchScope) {
                            setSearchPage(1);
                            setSearchError(null);
                            setSearching(networkOnline);
                          }
                          setSearchCategory(cat);
                        }}
                        onOpenArtist={openArtist}
                        onOpenAlbum={openAlbum}
                        onLoadMore={loadMoreSearchResults}
                        onRetry={retrySearch}
                        onClearSearch={() => startSearch("")}
                      />
                    ) : /* 4. Full Now Playing */ activeNav === "Browse" && detailOpen ? (
                      <NowPlayingView
                        key={current.videoId}
                        track={current}
                        isPlaying={playing}
                        isLiked={isTrackLiked(current)}
                        clock={playbackClock}
                        duration={timelineDuration}
                        visualizerMode={visualizerMode}
                        visualizerGain={visualizerGain}
                        isFounder={isFounder}
                        volume={volume}
                        bands={visualizerBands}
                        bandProfiles={visualizerProfiles}
                        lyrics={lyrics}
                        lyricsLoading={lyricsLoading}
                        lyricsLanguage={lyricsLanguage}
                        lyricsFollowEnabled={lyricsFollowEnabled}
                        lyricsFocus={lyricsFocus}
                        sequence={listeningSequence}
                        queueTrackIds={upNext.map((item) => item.videoId)}
                        pendingHistory={pendingHistory}
                        manualQueueVideoIds={manualQueueVideoIds}
                        queueMode={queueMode}
                        networkOnline={networkOnline}
                        canStepForward={canStepForward}
                        nextTrackLoading={nextTrackLoading}
                        onQueueSuggestions={addTracksToQueue}
                        sequenceLoading={suggestionsLoading || autoplayPageLoading || autoplayRefillLoading}
                        sequenceError={suggestionsError}
                        sequenceServiceReady={backendReady && !maintenanceMode.enabled}
                        onRetrySuggestions={retryAutoplaySuggestions}
                        albums={nowPlayingAlbums}
                        onLoadMoreSimilarTracks={loadMoreSimilarTracks}
                        onPlaySimilarTrack={playSimilarTrack}
                        onBrowseAlbums={() => navigate("Albums")}
                        playlists={playlists}
                        darkMode={darkMode}
                        loadingTrack={trackLoading}
                        recoveringTrack={playerRecovery}
                        playbackError={playerError}
                        onRetryPlayback={() => void recoverPlayback(true)}
                        returnLabel={playbackReturnContext?.selectedAlbum ? "Back to album" : playbackReturnContext?.selectedArtist ? "Back to artist" : playbackReturnContext?.query.trim() ? "Back to search" : playbackReturnContext?.selectedPlaylistId || playbackReturnContext?.communityPlaylistId ? "Back to playlist" : `Back to ${playbackReturnContext?.activeNav || "Browse"}`}
                        onBack={returnFromPlayback}
                        onSetVisualizerMode={selectVisualizerMode}
                        onOpenFullscreenVisualizer={() => setVisualizerOpen(true)}
                        onOpenArtist={openArtist}
                        onTogglePlay={togglePlayback}
                        onStepTrack={(delta) => stepTrack(delta, true)}
                        onToggleLike={() => toggleLike(current)}
                        onShareTrack={shareTrack}
                        onOpenQueue={() => setQueueOpen(true)}
                        onOpenLyrics={() =>
                          lyricsFocus ? showPlaybackView() : openLyrics()
                        }
                        onSetLyricsFollow={setLyricsFollowEnabled}
                        onPlayTrack={(track) => {
                          const index = pendingHistory.get(track.videoId);
                          if (index !== undefined) jumpToHistory(track, index);
                          else if (upNext.some((item) => item.videoId === track.videoId)) playFromQueue(track);
                          else playFromAutoplay(track);
                        }}
                        onAddToQueue={addToQueue}
                        onPlayNext={playNext}
                        onMoveQueueItem={(track, direction) =>
                          moveInQueue(track.videoId, direction)
                        }
                        onReorderQueue={(source, target, after) =>
                          reorderSequenceDrop(source, target, after)
                        }
                        onRemoveQueueItem={(item) => removeFromQueue(item.videoId)}
                        onToggleDownload={(item) =>
                          downloadedIds.has(item.videoId)
                            ? void removeSavedTrack(item)
                            : void saveTrackOffline(item)
                        }
                        downloadedIds={downloadedIds}
                        downloadingTrackIds={downloadingTrackIds}
                        onAddToPlaylist={saveTrackToPlaylist}
                        onSaveForLater={saveTrackForLater}
                        onCreatePlaylist={(track) =>
                          openPlaylistEditor(undefined, track)
                        }
                        onOpenAlbum={(album) => openAlbum(album)}
                        onProgressChange={previewPlaybackPosition}
                        onSeek={seekPlaybackPosition}
                        onMatchBpm={matchCurrentTempo}
                      />
                    ) : /* 5. Studio & Founder Pass */ activeNav === "Studio" ? (
                      <StudioFounderView
                        googleEmail={googleEmail || googleSessionEmail || ""}
                        googleConfigured={googleConfigured}
                        isFounder={isFounder}
                        visualizerMode={visualizerMode}
                        visualizerGain={visualizerGain}
                        syncBrandAccent={syncBrandAccent}
                        profileAccent={profileAccent}
                        accentOptions={profileColors}
                        onSetVisualizerMode={selectVisualizerMode}
                        onSetVisualizerGain={selectVisualizerGain}
                        onToggleSyncBrandAccent={() =>
                          setSyncBrandAccent((prev) => !prev)
                        }
                        onSelectAccent={(color) => {
                          setProfileAccent(color);
                          markProfileIdentityEdited();
                        }}
                        onConnectGoogle={() => void connectAndSyncGoogleProfile()}
                      />
                    ) : /* 6. Home / Browse */ activeNav === "Browse" ? (
                      <StudioBrowseView
                        current={current}
                        playing={playing}
                        hasPlayedCurrent={listeningHistory.some(({ track }) => track.videoId === current.videoId)}
                        networkOnline={networkOnline}
                        serviceReady={backendReady && !maintenanceMode.enabled}
                        maintenanceMode={maintenanceMode.enabled}
                        playbackClock={playbackClock}
                        timelineDuration={timelineDuration}
                        unreadCommunityCount={unreadCommunityCount}
                        recommendationsLoading={recommendationsLoading}
                        recommendationsError={recommendationsError}
                        moreRecommendationsLoading={moreRecommendationsLoading}
                        canLoadMoreSuggestions={
                          dashboardSuggestedTracks.length >
                            dashboardSuggestionLimit ||
                          (backendReady && !recommendationsExhausted)
                        }
                        suggestedTracks={dashboardSuggestedTracks}
                        suggestionLimit={dashboardSuggestionLimit}
                        recentTracks={dashboardRecentTracks}
                        dashboardMixes={dashboardMixes}
                        activeMixId={dashboardMixId}
                        dashboardAlbums={dashboardAlbums}
                        moodCategories={moodCategories}
                        moodCategoriesLoading={moodCategoriesLoading}
                        selectedMoodCategory={selectedMoodCategory}
                        moodTracks={moodTracks}
                        moodLoading={moodLoading}
                        moodError={moodError}
                        popularArtists={popularArtists}
                        targetBpm={targetBpm}
                        liveMixTracks={liveMixTracks}
                        onTogglePlayback={togglePlayback}
                        onOpenNowPlaying={openNowPlaying}
                        onPreviewPosition={previewPlaybackPosition}
                        onSeekPosition={seekPlaybackPosition}
                        onRefreshFeed={() => void refreshFeed()}
                        onPlayShuffle={playShuffle}
                        onNavigate={(view) => navigate(view)}
                        onSelectTrack={(track) => {
                          void selectTrack(track);
                        }}
                        onLoadMoreSuggestions={loadMoreDashboardSuggestions}
                        onToggleMix={toggleDashboardMix}
                        onCloseMix={() => setDashboardMixId(null)}
                        onPlayMix={playDashboardMix}
                        onSelectMoodCategory={(cat) => {
                          void loadMoodCategory(cat);
                        }}
                        onPlayMoodMix={() => playPlaylistTracks(moodTracks)}
                        onOpenAlbumById={(albumId) => {
                          const albumTrack = albumGroups.find(
                            (t) =>
                              (t.albumId || `${t.album}-${t.artist}`) === albumId
                          );
                          if (albumTrack) openTrackAlbum(albumTrack);
                        }}
                        onOpenArtist={openArtist}
                        onTargetBpmChange={setTargetBpm}
                      />
                    ) : /* 7. Songs */ activeNav === "Songs" ? (
                      <StudioSongsView
                        songsCollection={songsCollection}
                        tracks={results}
                        songsLimit={songsLimit}
                        loading={
                          songsCollection === "for-you" &&
                          recommendationsLoading &&
                          recommendations.length === 0
                        }
                        moreLoading={moreRecommendationsLoading}
                        canLoadMore={
                          results.length > songsLimit ||
                          (backendReady && !recommendationsExhausted)
                        }
                        cb={studioTrackCallbacks}
                        onChangeCollection={(col) => {
                          setSongsCollection(col);
                          updateBrowserRoute({
                            view: "Songs",
                            songsCollection: col === "for-you" ? undefined : col,
                          });
                        }}
                        onShuffleAll={playShuffle}
                        onLoadMore={loadMoreSongs}
                        onNavigateBrowse={() => navigate("Browse")}
                      />
                    ) : /* 8. Playlists Studio */ activeNav === "Playlists" ? (
                      <PlaylistStudioView
                        playlists={playlists}
                        allTracks={catalog}
                        currentTrackId={current.videoId}
                        isPlaying={playing}
                        likedIds={likedTrackIds}
                        downloadedIds={downloadedIds}
                        onCreate={() => openPlaylistEditor()}
                        onImport={() => setPlaylistImportOpen(true)}
                        onUpdatePlaylist={(playlistId, update) => {
                          const editedAt = Date.now();
                          setPlaylists((items) =>
                            items.map((playlist) =>
                              playlist.id === playlistId
                                ? { ...playlist, ...update, detailsUpdatedAt: Math.max(editedAt, (playlist.detailsUpdatedAt || 0) + 1) }
                                : playlist
                            )
                          );
                        }}
                        onDelete={(playlist) => requestPlaylistVisibility(playlist, "delete")}
                        onTogglePublished={(playlist) => requestPlaylistVisibility(playlist, playlist.published ? "unpublish" : "publish")}
                        onShare={(playlist) => void shareOwnPlaylist(playlist)}
                        onToggleTrack={togglePlaylistTrack}
                        onReorder={(playlistId, orderedTracks) => {
                          const editedAt = Date.now();
                          setPlaylists((items) =>
                            items.map((playlist) =>
                              playlist.id === playlistId
                                ? { ...playlist, tracks: orderedTracks, orderUpdatedAt: Math.max(editedAt, (playlist.orderUpdatedAt || 0) + 1) }
                                : playlist
                            )
                          );
                        }}
                        onPlayTrack={playFromCollection}
                        onPlayPlaylist={playPlaylistTracks}
                        onToggleLike={toggleLike}
                      />
                    ) : /* 9. Profile */ activeNav === "Profile" ? (
                      <ProfileView
                        name={viewerName}
                        email={googleEmail || profileEmail || viewer?.email || ""}
                        googleSyncNotice={
                          googleSyncNeedsAttention ? googleSyncNoticeMessage : ""
                        }
                        googleSessionExpired={googleSessionExpired}
                        googleReconnectBusy={googleReconnectBusy}
                        onReconnectGoogle={() => void connectAndSyncGoogleProfile()}
                        avatar={viewerAvatar}
                        accent={profileAccent}
                        accentOptions={profileColors}
                        syncBrandAccent={syncBrandAccent}
                        publicStats={publicProfileEnabled}
                        likedCount={likedTracks.length}
                        recentCount={listeningHistory.length}
                        downloadedCount={offlineEntries.length}
                        playlists={playlists}
                        listenerProfiles={listenerProfiles.map(
                          ({
                            id,
                            name,
                            avatarDataUrl,
                            profileAccent: accent,
                            familySynced,
                          }) => ({
                            id,
                            name,
                            avatarDataUrl,
                            profileAccent: accent,
                            familySynced,
                          })
                        )}
                        activeProfileId={readSelectedListenerProfileId() || ""}
                        mascots={profileMascots}
                        topArtist={topArtist}
                        signatureArtists={signatureArtists}
                        mostPlayed={mostPlayedTracks}
                        listeningHistory={listeningHistory}
                        syncMessage={profileSyncMessage}
                        notice={identityNotice}
                        onNameChange={(name) => {
                          setProfileDraft(name);
                          setProfileName(name);
                          markProfileIdentityEdited();
                        }}
                        onChooseAvatar={chooseProfileAvatar}
                        onRemoveAvatar={() => {
                          setProfileAvatar("");
                          markProfileIdentityEdited();
                        }}
                        onChooseMascot={(mascotId) => {
                          setProfileAvatar(`luma-avatar:${mascotId}`);
                          markProfileIdentityEdited();
                        }}
                        onAccentChange={(accent) => {
                          setProfileAccent(accent);
                          markProfileIdentityEdited();
                        }}
                        onToggleSyncBrandAccent={() =>
                          setSyncBrandAccent((enabled) => !enabled)
                        }
                        onTogglePublicStats={() =>
                          setPublicProfileEnabled((enabled) => !enabled)
                        }
                        onSave={() => {
                          void syncProfileIdentity();
                        }}
                        onManageListeners={() => {
                          setProfileDraft(viewerName);
                          setProfileOpen(true);
                        }}
                        onSwitchListener={(id) => {
                          void activateListenerProfile(id);
                        }}
                        onPlayTrack={(track) => {
                          void selectTrack(track);
                        }}
                        onOpenArtist={(artist) => openArtist(artist)}
                        onOpenPlaylist={openPlaylist}
                        onOpenLibrary={() => navigate("Favorite Songs")}
                      />
                    ) : /* 10. Community Playlists */ activeNav ===
                      "Community playlists" ? (
                      <>
                        <CommunityPlaylistsView
                          refreshKey={communityPlaylistRefresh}
                          playlistId={communityPlaylistId}
                          online={networkOnline}
                          query={communityQuery}
                          onQueryChange={setCommunityQuery}
                          onPlay={playCommunityPlaylist}
                          onAddToLibrary={(playlist) => addCommunityPlaylistToLibrary(playlist, Date.now())}
                          onPlaylistChange={(id) => {
                            setCommunityPlaylistId(id);
                            updateBrowserRoute({
                              view: "Community playlists",
                              playlistId: id || undefined,
                            });
                          }}
                          onShare={shareCommunityPlaylist}
                          onOpenProfile={openPublicListenerProfile}
                        />
                        {communityPlaylistNotice && (
                          <p className="mt-3 text-xs text-[var(--luma-muted)]" role="status">
                            {communityPlaylistNotice}
                          </p>
                        )}
                      </>
                    ) : /* 11. Public Listener Profile */ activeNav ===
                        "Listener profile" && publicProfileId ? (
                      <PublicListenerProfileView
                        key={publicProfileId}
                        profileId={publicProfileId}
                        onBack={() => {
                          if (window.history.length > 1) window.history.back();
                          else navigate("Community playlists");
                        }}
                        onPlay={(track) => selectTrack(track)}
                        onOpenPlaylist={openPublicPlaylistFromProfile}
                      />
                    ) : /* 12. Albums */ activeNav === "Albums" ? (
                      <StudioAlbumsView
                        albumGroups={albumGroups}
                        albumLimit={albumLimit}
                        moreLoading={moreRecommendationsLoading}
                        onOpenTrackAlbum={openTrackAlbum}
                        onLoadMore={loadMoreAlbums}
                      />
                    ) : /* 13. Artists */ activeNav === "Artists" ? (
                      <StudioArtistsView
                        popularArtists={popularArtists}
                        artistLimit={artistLimit}
                        moreLoading={moreRecommendationsLoading}
                        onOpenArtist={openArtist}
                        onLoadMore={loadMoreArtists}
                      />
                    ) : /* 14. Radio */ activeNav === "Radio" ? (
                      <StudioRadioView
                        radioStyle={radioStyle}
                        radioStyleLoading={radioStyleLoading}
                        radioStyleError={radioStyleError}
                        styleStations={styleStations}
                        moreLoading={moreRecommendationsLoading}
                        onSelectStyle={(style) => {
                          void loadRadioStyle(style);
                        }}
                        onStartRadio={(station) => {
                          void startRadio(station);
                        }}
                        onLoadMore={loadMoreRadio}
                      />
                    ) : (
                      /* 15. Favorites, Recently Played, Downloads, Local Files, Selected Playlist */
                      <StudioCollectionView
                        activeNav={activeNav as AppView}
                        tracks={
                          selectedPlaylist && activeNav === "Library"
                            ? filteredPlaylistTracks.map((item) => item.track)
                            : results
                        }
                        likedTotalCount={likedTracks.length}
                        favoriteLimit={favoriteSongsLimit}
                        offlineEntries={offlineEntries}
                        offlineStorageText={
                          offlineStorage ? offlineStorageLabel(offlineStorage) : ""
                        }
                        offlineCollectionBusy={offlineCollectionBusy}
                        offlineTransfer={offlineTransfer}
                        networkOnline={networkOnline}
                        localFilesCount={localFiles.length}
                        localFilesLoading={localFilesLoading}
                        localFilesSaving={localFilesSaving}
                        localFilesNotice={localFilesNotice}
                        localFilesError={localFilesError}
                        localFilesInputRef={localFilesInputRef}
                        localFolderInputRef={localFolderInputRef}
                        selectedPlaylist={selectedPlaylist}
                        publishingPlaylistId={publishingPlaylistId}
                        communityPlaylistNotice={communityPlaylistNotice}
                        playlistTrackQuery={playlistTrackQuery}
                        playlistTrackFilter={playlistTrackFilter}
                        cb={{
                          ...studioTrackCallbacks,
                          onPlayTrack: (track) => playFromCollection(
                            track,
                            activeNav === "Library" && selectedPlaylist ? filteredPlaylistTracks.map(({ track: entry }) => entry) : results,
                          ),
                          onRemoveFromPlaylist:
                            selectedPlaylist && activeNav === "Library"
                              ? (track) =>
                                  togglePlaylistTrack(selectedPlaylist.id, track)
                              : undefined,
                        }}
                        onNavigate={(view) => navigate(view)}
                        onSaveLibraryOffline={() => {
                          void saveLibraryOffline();
                        }}
                        onShowMoreFavorites={() =>
                          setFavoriteSongsLimit((limit) =>
                            Math.min(limit + 30, results.length)
                          )
                        }
                        onImportLocalFiles={(files) => {
                          void importLocalFiles(files);
                        }}
                        onPlaySelectedPlaylist={playSelectedPlaylist}
                        onFocusSearchForPlaylist={focusSearchForPlaylist}
                        onEditPlaylist={(pl) => openPlaylistEditor(pl)}
                        onSharePlaylist={(pl) => {
                          void shareOwnPlaylist(pl);
                        }}
                        onTogglePublishPlaylist={(pl) => requestPlaylistVisibility(pl, pl.published ? "unpublish" : "publish")}
                        onDeletePlaylist={(pl) => requestPlaylistVisibility(pl, "delete")}
                        onPlaylistQueryChange={setPlaylistTrackQuery}
                        onPlaylistFilterChange={setPlaylistTrackFilter}
                      />
                    )}
                  </motion.div>

                {/* Compliant Public Footer (Google OAuth + Payment Gateways) */}
                <footer className="mt-12 flex flex-col gap-3 border-t border-[var(--luma-border)] pt-5 pb-3 text-xs text-[var(--luma-muted)] sm:flex-row sm:items-center sm:justify-between">
                  <span className="font-mono text-[11px] uppercase tracking-wider">
                    LUMA — Music at Your Pace
                  </span>
                  <nav
                    aria-label="Legal and Studio links"
                    className="flex flex-wrap items-center gap-x-4 gap-y-1.5"
                  >
                    <button
                      type="button"
                      onClick={() => navigate("Studio")}
                      className="hover:text-[var(--luma-ink)] hover:underline underline-offset-4"
                    >
                      LUMA Studio &amp; Founder Pass
                    </button>
                    <a
                      href="/terms"
                      className="hover:text-[var(--luma-ink)] hover:underline underline-offset-4"
                    >
                      Terms &amp; Refunds
                    </a>
                    <a
                      href="/privacy"
                      className="hover:text-[var(--luma-ink)] hover:underline underline-offset-4"
                    >
                      Privacy Policy
                    </a>
                    <a
                      href="mailto:cristhianortiz102@gmail.com"
                      className="hover:text-[var(--luma-ink)] hover:underline underline-offset-4"
                    >
                      Support
                    </a>
                  </nav>
                </footer>
              </div>
            </div>
          </main>
        </div>

        <audio
          ref={attachPrimaryAudio}
          preload="auto"
          onLoadStart={(event) => handlePlayerAudioLoadStart(event.currentTarget)}
          onLoadedMetadata={(event) => handlePlayerAudioMetadata(event.currentTarget)}
          onCanPlay={(event) => handlePlayerAudioCanPlay(event.currentTarget)}
          onWaiting={(event) => handlePlayerAudioWaiting(event.currentTarget)}
          onTimeUpdate={(event) => handlePlayerAudioTimeUpdate(event.currentTarget)}
          onSeeked={(event) => handlePlayerAudioSeeked(event.currentTarget)}
          onPlay={(event) => handlePlayerAudioPlay(event.currentTarget)}
          onPlaying={(event) => handlePlayerAudioPlaying(event.currentTarget)}
          onPause={(event) => handlePlayerAudioPause(event.currentTarget)}
          onEnded={(event) => handlePlayerAudioEnded(event.currentTarget)}
          onError={(event) => handlePlayerAudioError(event.currentTarget)}
        />
        <audio
          ref={attachStandbyAudio}
          preload="none"
          aria-hidden="true"
          className="dj-standby-audio"
          onLoadStart={(event) => handlePlayerAudioLoadStart(event.currentTarget)}
          onLoadedMetadata={(event) => handlePlayerAudioMetadata(event.currentTarget)}
          onCanPlay={(event) => handlePlayerAudioCanPlay(event.currentTarget)}
          onWaiting={(event) => handlePlayerAudioWaiting(event.currentTarget)}
          onTimeUpdate={(event) => handlePlayerAudioTimeUpdate(event.currentTarget)}
          onSeeked={(event) => handlePlayerAudioSeeked(event.currentTarget)}
          onPlay={(event) => handlePlayerAudioPlay(event.currentTarget)}
          onPlaying={(event) => handlePlayerAudioPlaying(event.currentTarget)}
          onPause={(event) => handlePlayerAudioPause(event.currentTarget)}
          onEnded={(event) => handlePlayerAudioEnded(event.currentTarget)}
          onError={(event) => handlePlayerAudioError(event.currentTarget)}
        />

        <StudioPlayerBar
          current={current}
          playing={playing}
          trackLoading={trackLoading}
          playerRecovery={playerRecovery}
          playerError={playerError}
          isLiked={isTrackLiked(current)}
          isDownloaded={downloadedIds.has(current.videoId)}
          networkOnline={networkOnline}
          backendReady={backendReady}
          lyricsFocus={lyricsFocus}
          queueOpen={queueOpen}
          queueCount={pendingPlayback.length}
          canStepForward={canStepForward}
          nextTrackLoading={nextTrackLoading}
          shuffleEnabled={shuffleEnabled}
          repeatEnabled={repeatEnabled}
          djMode={djMode}
          djTransitioning={djTransitioning}
          volume={volume}
          playbackClock={playbackClock}
          timelineDuration={timelineDuration}
          visualizerMode={visualizerMode}
          visualizerGain={visualizerGain}
          visualizerBands={visualizerBands}
          visualizerProfiles={visualizerProfiles}
          onOpenNowPlaying={openNowPlaying}
          onTogglePlayback={togglePlayback}
          onStepTrack={(delta) => stepTrack(delta, true)}
          onToggleLike={() => toggleLike(current)}
          onOpenLyrics={openLyrics}
          onToggleDownload={() =>
            downloadedIds.has(current.videoId)
              ? void removeSavedTrack(current)
              : void saveTrackOffline(current)
          }
          onOpenQueue={() => setQueueOpen(true)}
          onToggleShuffle={toggleQueueShuffle}
          onToggleRepeat={() => setRepeatEnabled((value) => !value)}
          onToggleDjMode={() => setDjMode((value) => !value)}
          onPreviewPosition={previewPlaybackPosition}
          onSeekPosition={seekPlaybackPosition}
          onVolumeChange={setVolume}
          onOpenVisualizer={() => setVisualizerOpen(true)}
          onCycleVisualizerMode={cycleVisualizerMode}
        />
        <StudioMobileNavigation
          activeView={detailOpen ? null : activeNav as AppView}
          searchActive={searchFocused || Boolean(query.trim() && !selectedArtist && !selectedAlbum && !detailOpen)}
          inPlaylist={Boolean(selectedPlaylist)}
          darkMode={darkMode}
          networkOnline={networkOnline}
          isStandalone={isStandalonePwa}
          isIos={isIosDevice}
          onNavigate={navigate}
          onSearch={() => searchShellRef.current?.querySelector<HTMLInputElement>("input")?.focus()}
          onInstall={() => { void handleInstall(); }}
        />
        <Sheet open={queueOpen} onOpenChange={setQueueOpen}>
          <SheetContent className="queue-sheet" side="right" data-theme={darkMode ? "dark" : "light"}>
            <SheetHeader className="queue-header">
              <SheetTitle>Play queue</SheetTitle>
              <SheetDescription>{queueMode === "manual" ? "Autoplay is off." : queueMode === "collection" ? "Playing from your selected collection." : "Suggestions follow your queued songs."}</SheetDescription>
            </SheetHeader>
            <div className="queue-current">
              <TrackArtwork cover={current.cover} videoId={current.videoId} alt="" width={72} height={72} />
              <div><span>{playing ? "Now playing" : "Current track"}</span><strong>{current.title}</strong><small>{current.artist}</small></div>
              {playing && <span className="playing-bars" aria-hidden="true"><i /><i /><i /></span>}
            </div>
            <div className="queue-content">
              <div className="queue-section-heading">
                <div><span>Up next</span><small>{pendingPlayback.length} {pendingPlayback.length === 1 ? "song" : "songs"}</small></div>
                {(upNext.length > 0 || queueMode === "discovery" || historyCursor < playbackHistory.length - 1) && (
                  <button type="button" onClick={clearUpcoming}><Trash2 size={15} aria-hidden="true" /> Clear upcoming</button>
                )}
              </div>
              {queueNotice && <p className="queue-feedback">{queueNotice}</p>}
              {!networkOnline && pendingPlayback.length > 0 && <p className="queue-feedback">You’re offline. Only downloaded songs and local files can play.</p>}
              {pendingPlayback.length === 0 && (
                <div className="queue-empty">
                  <ListMusic aria-hidden="true" />
                  <strong>No songs queued</strong>
                  <span>{queueMode === "discovery" && networkOnline ? "Autoplay can continue with suggestions below." : "Choose Play next or Add to queue from a song’s menu."}</span>
                </div>
              )}
              <div className="queue-list">
                {pendingPlayback.map(({ track, historyIndex }, position) => {
                  const fromHistory = historyIndex !== undefined;
                  const index = fromHistory ? -1 : upNext.findIndex((item) => item.videoId === track.videoId);
                  const dropClass = queueDropTarget?.videoId === track.videoId ? ` is-drop-target drop-${queueDropTarget.position}` : "";
                  const source = fromHistory ? "From playback history" : manualQueueVideoIds.includes(track.videoId) ? "Added to queue" : "From collection";
                  return (
                    <article className={`queue-row${dropClass}`} key={track.videoId} onDragOver={fromHistory ? undefined : (event) => updateQueueDropTarget(event, track)} onDrop={fromHistory ? undefined : (event) => dropQueueTrack(event, track)}>
                      {fromHistory ? <span aria-hidden="true" /> : <span className={`queue-drag-handle${draggedQueueTrack?.videoId === track.videoId ? " is-dragging" : ""}`} draggable onDragStart={(event) => beginQueueDrag(event, track)} onDragEnd={finishQueueDrag} aria-hidden="true" title="Drag to reorder"><GripVertical size={15} /></span>}
                      <button type="button" className="queue-track" aria-label={`Play ${track.title}`} onClick={() => fromHistory ? jumpToHistory(track, historyIndex) : playFromQueue(track)}>
                        <span aria-hidden="true">{String(position + 1).padStart(2, "0")}</span>
                        <TrackArtwork cover={track.cover} videoId={track.videoId} alt="" width={48} height={48} />
                        <span><strong>{track.title}</strong><small>{track.artist}</small><small>{!networkOnline && !playableWithoutNetwork(track) ? "Connection required" : source}</small></span>
                      </button>
                      {!fromHistory && <div className="queue-actions">
                        <DropdownMenu>
                          <DropdownMenuTrigger asChild>
                            <button type="button" aria-label={`Queue actions for ${track.title}`}><MoreHorizontal size={18} /></button>
                          </DropdownMenuTrigger>
                          <DropdownMenuContent align="end" className="queue-row-menu" data-theme={darkMode ? "dark" : "light"}>
                            <DropdownMenuItem onSelect={() => playNext(track)}><SkipForward size={15} /> Play next</DropdownMenuItem>
                            <DropdownMenuItem disabled={index === 0} onSelect={() => moveInQueue(track.videoId, -1)}><ArrowUp size={15} /> Move up</DropdownMenuItem>
                            <DropdownMenuItem disabled={index === upNext.length - 1} onSelect={() => moveInQueue(track.videoId, 1)}><ArrowDown size={15} /> Move down</DropdownMenuItem>
                            <DropdownMenuSeparator />
                            <DropdownMenuItem onSelect={() => removeFromQueue(track.videoId)}><X size={15} /> Remove from queue</DropdownMenuItem>
                          </DropdownMenuContent>
                        </DropdownMenu>
                      </div>}
                    </article>
                  );
                })}
              </div>

              {queueMode === "discovery" && (
                <>
                  <div className="queue-section-heading autoplay-heading">
                    <div><span>Autoplay suggestions</span></div>
                    {autoplayTracks.length > 0 && <button type="button" onClick={() => addTracksToQueue(autoplayTracks)}><Plus size={15} aria-hidden="true" /> Add suggestions</button>}
                  </div>
                  {suggestionsError && networkOnline && backendReady && !maintenanceMode.enabled ? (
                    <div className="queue-feedback queue-feedback-error" role="alert">
                      <span>{autoplayTracks.length ? "Couldn’t load more suggestions. Check your connection and try again." : "Couldn’t load suggestions. Check your connection and try again."}</span>
                      <button type="button" onClick={retryAutoplaySuggestions} disabled={!networkOnline || !backendReady || maintenanceMode.enabled || suggestionsLoading || autoplayPageLoading}>Try again</button>
                    </div>
                  ) : !autoplayTracks.length ? (
                    <p className="queue-feedback" role={suggestionsLoading || autoplayPageLoading || autoplayRefillLoading ? "status" : undefined}>{!networkOnline ? "Suggestions are unavailable offline." : maintenanceMode.enabled || !backendReady ? "Luma’s audio service is unavailable right now." : suggestionsLoading || autoplayPageLoading || autoplayRefillLoading ? "Finding similar songs…" : "No suggestions available right now."}</p>
                  ) : null}
                  <div className="autoplay-list">
                    {autoplayTracks.map((track) => (
                      <article className="autoplay-row" key={track.videoId}>
                        <button type="button" tabIndex={-1} className={`queue-drag-handle autoplay-drag-handle${draggedQueueTrack?.videoId === track.videoId ? " is-dragging" : ""}`} draggable onDragStart={(event) => beginQueueDrag(event, track)} onDragEnd={finishQueueDrag} aria-label={`Drag ${track.title} into the queue`} title="Drag into queue"><GripVertical size={15} /></button>
                        <button type="button" className="autoplay-track" onClick={() => playFromAutoplay(track)} aria-label={`Play ${track.title}`}>
                          <TrackArtwork cover={track.cover} videoId={track.videoId} alt="" width={44} height={44} />
                          <span><strong>{track.title}</strong><small>{track.artist}</small></span>
                        </button>
                        <button type="button" onClick={() => addToQueue(track)} aria-label={`Add ${track.title} to queue`} title="Add to queue"><Plus size={17} /></button>
                      </article>
                    ))}
                  </div>
                </>
              )}
              {queueMode === "manual" && (
                <div className="queue-section-heading">
                  <div><span>Autoplay is off</span><small>{networkOnline ? "Continue with similar songs after the queue." : "Connect to get suggestions."}</small></div>
                  <button type="button" onClick={resumeQueueAutoplay} disabled={!networkOnline}>Turn on autoplay</button>
                </div>
              )}
              {previousSessionTracks.length > 0 && (
                <details className="queue-history">
                  <summary>Previously played</summary>
                  <div className="queue-list history-list">
                    {previousSessionTracks.map(({ track, index }, position) => (
                      <article className="queue-row" key={`queue-history-${index}-${track.videoId}`}>
                        <button type="button" className="queue-track" onClick={() => { jumpToHistory(track, index); setQueueOpen(false); }}>
                          <span aria-hidden="true">{String(position + 1).padStart(2, "0")}</span>
                          <TrackArtwork cover={track.cover} videoId={track.videoId} alt="" width={48} height={48} />
                          <span><strong>{track.title}</strong><small>{track.artist}</small></span>
                        </button>
                      </article>
                    ))}
                  </div>
                </details>
              )}
            </div>
          </SheetContent>
        </Sheet>
        {visualizerOpen && <FrequencyVisualizerOverlay
          open={visualizerOpen}
          onOpenChange={setVisualizerOpen}
          track={current}
          mode={visualizerMode}
          onModeChange={selectVisualizerMode}
          gain={visualizerGain}
          onGainChange={selectVisualizerGain}
          playing={playing}
          clock={playbackClock}
          duration={timelineDuration}
          volume={volume}
          darkMode={darkMode}
          lyrics={lyrics}
          lyricsFollowEnabled={lyricsFollowEnabled}
          onToggleLyricsFollow={() => setLyricsFollowEnabled((enabled) => !enabled)}
          onProgressChange={previewPlaybackPosition}
          onSeek={seekPlaybackPosition}
          onTogglePlayback={togglePlayback}
          onPrevious={() => stepTrack(-1, true)}
          onNext={() => stepTrack(1, true)}
          onVolumeChange={setVolume}
          onMatchBpm={matchCurrentTempo}
          onLike={() => toggleLike(current)}
          liked={isTrackLiked(current)}
          isFounder={isFounder}
        />}
        <Dialog open={profileOpen} onOpenChange={setProfileOpen}>
          <DialogContent className={`profile-dialog profile-dialog-redesigned max-w-none ${darkMode ? "is-dark" : "is-light"}`} style={{ "--profile-accent": profileAccent } as React.CSSProperties}>
            <div className="profile-layout">
              <section className="profile-identity">
                <div className={`profile-identity-art${profileAvatarId(viewerAvatar) ? " is-mascot" : ""}`} style={{ "--profile-accent": profileAccent } as React.CSSProperties}><ListenerAvatar src={viewerAvatar} name={viewerName} size={56} accent={profileAccent} /></div>
                <div className="profile-identity-copy"><small>{profileName ? "Listening as" : "Create your listener"}</small><h2>{viewerName}{isFounder && <span className="luma-founder-badge" aria-label="Luma Founder badge">Founder</span>}</h2><p>{topArtist}{tasteSeeds[1] ? `, ${tasteSeeds[1]}` : ""} and more shape your home.</p></div>
                <div className="profile-stats-line"><span><strong>{likedTracks.length}</strong> liked</span><i /><span><strong>{listeningHistory.length}</strong> played</span></div>
              </section>
              <section className="profile-editor">
                <DialogHeader>
                  <DialogTitle>Your profile</DialogTitle>
                  <DialogDescription>Manage your listeners, account connection, and profile preferences.</DialogDescription>
                </DialogHeader>
                <section className={`profile-google-account ${googleSessionExpired || googleSyncNeedsAttention ? "needs-attention" : activeLibrarySyncedWithGoogle ? "is-connected" : "is-local"}`} aria-label="Google account connection">
                  <span className="profile-google-mark" aria-hidden="true">G</span>
                  <span className="profile-google-account-copy">
                    <strong>{googleEmail || googleSessionEmail ? "Google account" : "Google sync"}</strong>
                    <small>{googleEmail || googleSessionEmail || profileEmail || viewer?.email || "This listener is stored on this device"}</small>
                    <span className="profile-google-account-status">{googleAccountStatus}</span>
                  </span>
                  <Button variant="secondary" size="sm" disabled={!googleConfigured || googleReconnectBusy} onClick={() => void connectAndSyncGoogleProfile()}>
                    {googleReconnectLabel}
                  </Button>
                  {showGoogleDisconnect && (
                    <div className="col-span-full flex flex-wrap gap-2">
                      {googleConfigured && <Button variant="ghost" size="sm" disabled={googleReconnectBusy} onClick={() => void connectGoogleProfile()}>Switch Google account</Button>}
                      <Button variant="ghost" size="sm" disabled={googleReconnectBusy} onClick={() => void disconnectGoogleAccount()}>Disconnect Google account</Button>
                    </div>
                  )}
                </section>
                <section className="listener-manager profile-section" aria-label="Listener profiles">
                  <div className="listener-manager-heading"><div><strong>{googleEmail ? "Google family" : "People on this device"}</strong><span>{googleEmail ? "Up to seven listeners can sync across devices. Every person keeps a separate library." : listenerProfiles.length >= 7 ? "Seven local profiles fit on this device. Connect Google to sync a family across devices." : "Each listener has a separate library. Connect Google to carry selected profiles across devices."}</span></div><small>{googleEmail ? listenerProfiles.filter((listener) => listener.familySynced).length + " / 7 synced" : listenerProfiles.length + " / 7"}</small></div>
                  <div className="listener-profile-list">
                    {listenerProfiles.map((listener) => {
                      const isActiveListener = listener.id === readSelectedListenerProfileId();
                      return <div className="listener-profile-item" key={listener.id}>
                        <div className={googleEmail && !listener.familySynced ? "listener-profile-controls has-family-sync" : "listener-profile-controls"}>
                          <button className={isActiveListener ? "listener-profile-row active" : "listener-profile-row"} onClick={() => !isActiveListener && activateListenerProfile(listener.id)} aria-current={isActiveListener ? "true" : undefined}>
                            <span className="listener-profile-avatar" style={{ "--profile-accent": isActiveListener ? profileAccent : listener.profileAccent || "#606B78" } as React.CSSProperties}><ListenerAvatar src={listener.avatarDataUrl} name={listener.name} size={38} accent={isActiveListener ? profileAccent : listener.profileAccent || "#606B78"} /></span>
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
                        verifiedGoogleProfile = await signInWithGoogle(googleEmail);
                        googleAccessTokenRef.current = verifiedGoogleProfile.accessToken;
                      } catch (error) {
                        setIdentityNotice(googleSignInErrorMessage(error));
                        return;
                      }
                    }
                    const profile = createListenerProfile(name, false);
                    // Google verifies the household membership; its account
                    // photo is not the new listener's personal profile photo.
                    const linkedIdentity = verifiedGoogleProfile
                      ? { ...readListenerIdentity(profile.id), name: profile.name, email: verifiedGoogleProfile.email, avatarDataUrl: "", googleEmail: verifiedGoogleProfile.email, googleName: verifiedGoogleProfile.name, createdAt: profile.createdAt }
                      : null;
                    if (linkedIdentity) writeListenerIdentity(linkedIdentity, profile.id);
                    localStorage.setItem(`luma-profile:${profile.id}`, JSON.stringify({
                      profileName: profile.name,
                      profileAccent: profileColors[0],
                      darkMode,
                      ...(verifiedGoogleProfile ? { profileEmail: verifiedGoogleProfile.email, profileAvatar: "", googleEmail: verifiedGoogleProfile.email, googleName: verifiedGoogleProfile.name } : {}),
                    }));
                    if (backendReady) {
                      try {
                        await saveListenerProfileRemote(profile, verifiedGoogleProfile?.accessToken, Boolean(googleEmail));
                        markListenerProfileSynced(profile.id);
                        if (googleEmail) {
                          const remoteProfiles = await fetchListenerProfiles();
                          const remoteIds = new Set(remoteProfiles.map((profile) => profile.id));
      const localOnlyProfiles = readListenerProfiles().filter((profile) => !profile.familySynced && !remoteIds.has(profile.id));
      replaceListenerProfiles([...localOnlyProfiles, ...remoteProfiles]);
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
                <section className="profile-section profile-appearance-section" aria-label="Profile appearance">
                  <div className="profile-section-heading"><h3>Make it yours</h3><p>Choose a photo, character, name, and color.</p></div>
                  <input ref={avatarInputRef} className="profile-avatar-input" type="file" accept="image/*" onChange={(event) => void chooseProfileAvatar(event)} />
                  <div className="profile-photo-row"><div><strong>Profile photo</strong><span>{viewerAvatar && !isProfileAvatarToken(viewerAvatar) ? "Compressed before saving" : "Choose a photo or an illustrated avatar"}</span></div><div><Button variant="secondary" size="sm" onClick={() => avatarInputRef.current?.click()}><Camera size={15} /> {viewerAvatar && !isProfileAvatarToken(viewerAvatar) ? "Change" : "Add photo"}</Button>{viewerAvatar && <button className="profile-text-button" onClick={() => { setProfileAvatar(""); markProfileIdentityEdited(); }}>Remove</button>}</div></div>
                  <div className="profile-avatar-presets"><span>Or choose a character</span><div>{profileMascots.map((mascot) => { const value = `luma-avatar:${mascot.id}`; return <button key={mascot.id} type="button" className={profileAvatar === value ? "active" : ""} style={{ "--profile-accent": profileAccent } as React.CSSProperties} aria-label={`Use ${mascot.label} avatar`} aria-pressed={profileAvatar === value} onClick={() => { setProfileAvatar(value); markProfileIdentityEdited(); }}><ProfileMascotIllustration mascotId={mascot.id} /></button>; })}</div></div>
                  <label className="profile-name-field"><span>Display name</span><input value={profileDraft} maxLength={60} onChange={(event) => { setProfileDraft(event.target.value); setProfileName(event.target.value); markProfileIdentityEdited(); }} placeholder="How should we call you?" /></label>
                  <div className="profile-accent-field"><span>Profile color</span><div>{profileColors.map((color) => <button key={color} style={{ backgroundColor: color }} className={profileAccent === color ? "active" : ""} onClick={() => { setProfileAccent(color); markProfileIdentityEdited(); }} aria-pressed={profileAccent === color} aria-label={`Use ${color} as profile color`}>{profileAccent === color && <Check size={15} />}</button>)}</div></div>
                  <label className="profile-brand-sync"><input type="checkbox" checked={syncBrandAccent} onChange={(event) => setSyncBrandAccent(event.target.checked)} /><span><strong>Sync LUMA color to profile</strong><small>Use this listener’s color for the logo and playback controls.</small></span></label>
                </section>
                <section className="profile-section profile-listening-section" aria-label="Listening profile">
                  <div className="profile-section-heading"><h3>Your listening</h3><p>Artists and songs that shape your recommendations.</p></div>
                  <div className="profile-taste"><span>Your sound</span><div>{signatureArtists.map((artist) => <button key={artist} onClick={() => { openArtist(artist); setProfileOpen(false); }}>{artist}</button>)}{signatureArtists.length === 0 && <p>Your top artists will show up after you listen for a while.</p>}</div></div>
                  <div className="profile-most-played"><span>Most played</span>{mostPlayedTracks.length ? <div>{mostPlayedTracks.map(({ track, plays }) => <button key={track.videoId} onClick={() => { selectTrack(track); setProfileOpen(false); }}><TrackArtwork className="h-[34px] w-[34px] shrink-0 rounded-md object-cover" cover={track.cover} videoId={track.videoId} alt="" width={34} height={34} /><span><strong>{track.title}</strong><small>{plays} {plays === 1 ? "play" : "plays"}</small></span></button>)}</div> : <p>Your most-played songs will appear here.</p>}</div>
                </section>
                <div className={`profile-sync-status is-${profileSyncState}`} role="status" aria-live="polite"><span className={profileSyncState === "synced" ? "service-dot online" : "service-dot"} /><span>{profileSyncMessage}</span>{profileSyncState === "error" && <button type="button" disabled={!backendReady} onClick={() => void syncProfileIdentity()}>Retry sync</button>}</div>
                {identityNotice && <p className="profile-notice" role="status">{identityNotice}</p>}
                <div className="profile-actions"><Button variant="secondary" onClick={() => { navigate("Favorite Songs"); setProfileOpen(false); }}>Open library</Button>{viewer && <a href="/signout-with-chatgpt?return_to=/" target="_top">Sign out</a>}</div>
              </section>
            </div>
          </DialogContent>
        </Dialog>
        <Dialog open={settingsOpen} onOpenChange={setSettingsOpen}>
          <DialogContent className={`luma-settings-dialog w-[calc(100%-2rem)] max-w-sm rounded-[6px] border p-5 shadow-none ${darkMode ? "border-zinc-800 bg-zinc-950 text-zinc-200" : "border-zinc-300 bg-white text-zinc-900"}`}>
            <DialogHeader className="text-left">
              <DialogTitle className="tracking-tight">Settings</DialogTitle>
              <DialogDescription className={darkMode ? "text-zinc-400" : "text-zinc-600"}>Playback and account preferences for this device.</DialogDescription>
            </DialogHeader>
            <div className={`flex items-center justify-between gap-4 border-y py-3 ${darkMode ? "border-zinc-800" : "border-zinc-200"}`}>
              <div>
                <strong className="block text-xs font-medium">Appearance</strong>
                <span className={`mt-1 block text-xs ${darkMode ? "text-zinc-500" : "text-zinc-600"}`}>{darkMode ? "Dark theme" : "Light theme"} · saved on this device</span>
              </div>
              <button
                type="button"
                role="switch"
                aria-checked={darkMode}
                aria-label="Use dark theme"
                onClick={() => setDarkMode((enabled) => !enabled)}
                className={`settings-switch ${darkMode ? "is-dark" : "is-light"}`}
              >
                <span className="settings-switch-thumb" />
              </button>
            </div>
            <div className={`flex items-center justify-between gap-4 border-b py-3 ${darkMode ? "border-zinc-800" : "border-zinc-200"}`}>
              <div className="min-w-0"><strong className="block text-xs font-medium">Haptic feedback</strong><span className={`mt-1 block text-xs ${darkMode ? "text-zinc-500" : "text-zinc-600"}`}>Touch vibration and brief control feedback on supported devices.</span></div>
              <button type="button" role="switch" aria-checked={hapticsEnabled} aria-label="Enable haptic feedback" onClick={() => setHapticsEnabled((enabled) => {
                const next = !enabled;
                try { localStorage.setItem("luma:haptics-enabled", next ? "1" : "0"); } catch { /* The in-memory preference remains active for this session. */ }
                return next;
              })} className={`settings-switch ${darkMode ? "is-dark" : "is-light"}`}><span className="settings-switch-thumb" /></button>
            </div>
            <label className={`flex cursor-pointer items-start gap-3 border-b py-3 ${darkMode ? "border-zinc-800" : "border-zinc-200"}`}>
              <input type="checkbox" checked={publicProfileEnabled} onChange={(event) => setPublicProfileEnabled(event.target.checked)} className="mt-0.5 size-4 shrink-0 accent-zinc-700" />
              <span className="grid gap-1"><strong className="text-xs font-semibold">Share listening stats</strong><small className={`text-[11px] leading-relaxed ${darkMode ? "text-zinc-400" : "text-zinc-600"}`}>Show your most-played songs, artists, and albums on your public profile. Your email, likes, and private playlists stay private.</small></span>
            </label>
            <section className={`grid gap-2 border-b pb-3 ${darkMode ? "border-zinc-800" : "border-zinc-200"}`}>
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div className="min-w-0"><strong className="block text-xs font-semibold">Google account</strong><span role="status" className={`mt-1 block break-words text-[11px] ${darkMode ? "text-zinc-400" : "text-zinc-600"}`}>{googleAccountStatus}{librarySyncPending && <span className="font-medium text-current"> · Changes are queued on this device until Luma is available.</span>}</span></div>
                <Button className={`settings-google-action ${darkMode ? "is-dark" : "is-light"}`} variant="secondary" size="sm" disabled={!googleConfigured || googleReconnectBusy} onClick={() => void connectAndSyncGoogleProfile()}>{googleReconnectLabel}</Button>
              </div>
              {showGoogleDisconnect && <Button variant="ghost" size="sm" className="justify-self-start" disabled={googleReconnectBusy} onClick={() => void disconnectGoogleAccount()}>Disconnect Google account</Button>}
              {!googleConfigured && <a className="profile-setup-link" href="https://developers.google.com/identity/gsi/web/guides/get-google-api-clientid" target="_blank" rel="noreferrer">Google setup guide</a>}
              {identityNotice && <p className="profile-notice" role="status">{identityNotice}</p>}
            </section>
            {canManageMaintenance && <section className={`grid gap-3 rounded-md border p-3 ${darkMode ? "border-zinc-800 bg-zinc-900/50" : "border-zinc-200 bg-zinc-50"}`}>
              <div className="flex items-start justify-between gap-4">
                <div className="min-w-0"><strong className="block text-xs font-semibold">Maintenance notice</strong><span className={`mt-1 block text-[11px] leading-relaxed ${darkMode ? "text-zinc-400" : "text-zinc-600"}`}>Pause online actions and notify listeners during a server update.</span></div>
                <button type="button" role="switch" aria-label="Enable maintenance notice" aria-checked={maintenanceMode.enabled} disabled={maintenanceBusy} onClick={() => void toggleMaintenanceMode()} className={`settings-switch ${maintenanceMode.enabled ? "is-maintenance-on" : darkMode ? "is-dark" : "is-light"}`}><span className="settings-switch-thumb" /></button>
              </div>
              <label className="grid gap-1.5 text-[11px] font-medium">
                <span>Message for listeners</span>
                <input value={maintenanceMessageDraft} maxLength={180} onChange={(event) => setMaintenanceMessageDraft(event.target.value)} disabled={maintenanceBusy} className={`maintenance-message-input rounded-md border px-3 py-2 text-xs ${darkMode ? "border-zinc-700 bg-zinc-950 text-zinc-200 placeholder:text-zinc-600" : "border-zinc-300 bg-white text-zinc-800 placeholder:text-zinc-400"}`} placeholder="Luma is being updated. Please wait before starting another online track." />
                <small className={`font-normal ${darkMode ? "text-zinc-500" : "text-zinc-600"}`}>This appears in the notification details. A track can keep playing until the audio service is restarted.</small>
              </label>
            </section>}
            <section className={`grid gap-2 rounded-md border p-3 ${darkMode ? "border-zinc-800 bg-zinc-900/50" : "border-zinc-200 bg-zinc-50"}`} aria-labelledby="data-privacy-title">
              <h3 id="data-privacy-title" className="text-xs font-semibold">Your data</h3>
              <p className={`settings-data-copy text-xs leading-relaxed ${darkMode ? "text-zinc-400" : "text-zinc-600"}`}>
                Likes, playlists and listening history belong to this listener profile. Google can restore linked profiles on another device; <span className="inline-block whitespace-nowrap">Luma</span> stores synced profiles on its server and records the registration IP for profile limits. Published playlists are visible to people who can access that server. Local audio files stay in this browser.
              </p>
              <a className={`w-fit text-xs underline-offset-4 hover:underline ${darkMode ? "text-zinc-400 hover:text-zinc-200" : "text-zinc-600 hover:text-zinc-900"}`} href="/privacy">Read Luma’s privacy policy</a>
            </section>
          </DialogContent>
        </Dialog>
        <Dialog open={releaseNotesOpen} onOpenChange={(open) => {
          setReleaseNotesOpen(open);
          if (!open && typeof window !== "undefined") {
            setReleaseNoticeRead(true);
            localStorage.setItem(`luma-release-seen:${RELEASE_VERSION}:${readSelectedListenerProfileId() || "guest"}`, "1");
          }
        }}>
          <DialogContent className={`w-[calc(100%-2rem)] max-w-md rounded-md border p-5 shadow-2xl ${darkMode ? "border-zinc-800 bg-zinc-950 text-zinc-100" : "border-zinc-300 bg-white text-zinc-900"}`}>
            <DialogHeader className="text-left"><div className="mb-2 grid size-9 place-items-center rounded-md border border-lime-400/30 bg-lime-300/10 text-lime-300"><Disc3 size={18} /></div><DialogTitle className="text-xl tracking-tight">What’s new in Luma</DialogTitle><DialogDescription className={darkMode ? "text-zinc-400" : "text-zinc-600"}>A few improvements before you jump back in.</DialogDescription></DialogHeader>
            <ul className={`grid gap-3 py-2 text-sm leading-relaxed ${darkMode ? "text-zinc-300" : "text-zinc-700"}`}><li>Notifications now stay in their own sections for reports, maintenance, releases, and community playlists.</li><li>Maintenance history remains available after you reconnect or reload Luma.</li><li>Owners and admins can assign tickets to authorized team members.</li><li>Genre discovery can load another batch without repeating the same visible songs.</li><li>Artist profiles and song lists have clearer hierarchy on smaller screens.</li><li>Android downloads now save album artwork for offline playback, and media controls refresh the active track’s details.</li></ul>
            <DialogClose asChild><Button className="w-full">Continue to Luma</Button></DialogClose>
          </DialogContent>
        </Dialog>
        {reportCenterOpen && <ReportCenterDialog open={reportCenterOpen} onOpenChange={setReportCenterOpen} onReconnectGoogle={reconnectGoogleForReports} profileGoogleEmail={googleEmail} profileId={readSelectedListenerProfileId() || ""} profileName={viewerName} darkMode={darkMode} />}
        {playlistImportOpen && <PlaylistImportDialog
          open={playlistImportOpen}
          onOpenChange={setPlaylistImportOpen}
          darkMode={darkMode}
          onSave={saveImportedPlaylist}
          onImportYouTubeLikes={importYouTubeLikedTracks}
          expectedGoogleEmail={googleEmail}
          existingTracks={catalog}
          existingLikedIds={[...new Set([...liked, ...likedTrackIds])]}
        />}
        <AlertDialog open={Boolean(playlistForVisibilityAction)} onOpenChange={(open) => { if (!open && !playlistActionInFlightRef.current) setPlaylistVisibilityAction(null); }}>
          <AlertDialogContent
            className={`playlist-visibility-dialog max-h-[85dvh] overflow-y-auto rounded-[8px] shadow-none ${darkMode ? "border-zinc-800 bg-zinc-950 text-zinc-100" : "border-zinc-300 bg-white text-zinc-900"}`}
            onCloseAutoFocus={(event) => {
              if (playlistActionTriggerRef.current?.isConnected) {
                event.preventDefault();
                playlistActionTriggerRef.current.focus();
              }
              playlistActionTriggerRef.current = null;
            }}
          >
            <AlertDialogHeader>
              <AlertDialogTitle className="break-words">{playlistVisibilityAction?.action === "delete" ? "Delete playlist?" : playlistVisibilityAction?.action === "unpublish" ? "Make playlist private?" : "Publish to Community?"}</AlertDialogTitle>
              <AlertDialogDescription className={`break-words ${darkMode ? "text-zinc-400" : "text-zinc-600"}`}>
                {playlistVisibilityAction?.action === "publish" ? `People who can access Luma will see “${playlistForVisibilityAction?.name}”, its cover, description, online songs and your listener name. Local files stay on this device.` : playlistVisibilityAction?.action === "unpublish" ? `“${playlistForVisibilityAction?.name}” will leave Community and its public link will stop working. Your copy stays in your library.` : `“${playlistForVisibilityAction?.name}” will be removed from your library${playlistForVisibilityAction?.published ? " and Community" : ""}. Liked songs and downloads stay in place.`}
              </AlertDialogDescription>
            </AlertDialogHeader>
            {communityPlaylistNotice && <p role="status" className="break-words text-sm">{communityPlaylistNotice}</p>}
            <AlertDialogFooter>
              <AlertDialogCancel disabled={Boolean(publishingPlaylistId)}>Cancel</AlertDialogCancel>
              <Button type="button" variant={playlistVisibilityAction?.action === "delete" ? "destructive" : "secondary"} disabled={Boolean(publishingPlaylistId)} onClick={() => void confirmPlaylistVisibility()}>
                {publishingPlaylistId ? "Saving…" : playlistVisibilityAction?.action === "delete" ? "Delete playlist" : playlistVisibilityAction?.action === "unpublish" ? "Make private" : "Publish playlist"}
              </Button>
            </AlertDialogFooter>
          </AlertDialogContent>
        </AlertDialog>
        <Dialog open={playlistOpen} onOpenChange={(open) => { setPlaylistOpen(open); if (!open) { setPlaylistEditorId(null); setPlaylistPendingTrack(null); setPlaylistEditorError(""); } }}>
          <DialogContent className={`playlist-editor-dialog gap-0 p-0${darkMode ? " is-dark" : ""}`}>
            <DialogHeader className="playlist-editor-heading">
              <DialogTitle>{playlistEditorId ? "Edit playlist" : "New playlist"}</DialogTitle>
              <DialogDescription className="sr-only">Set the name, description, and cover of your playlist.</DialogDescription>
            </DialogHeader>
            <form className="playlist-editor-form" onSubmit={(event) => { event.preventDefault(); createPlaylist(); }}>
              <div className="playlist-editor-scroll">
                <div className="playlist-editor-body">
                  <div className="playlist-editor-artwork">
                    <input hidden ref={playlistCoverInputRef} type="file" accept="image/*" onChange={(event) => void handlePlaylistCoverChange(event)} />
                    <button type="button" className="playlist-cover-picker" onClick={() => playlistCoverInputRef.current?.click()}>
                      <span className="playlist-cover-preview">
                        {playlistCoverUrl ? (
                          <TrackArtwork className="h-full w-full object-cover" cover={playlistCoverUrl} alt="" width={224} height={224} />
                        ) : playlistPendingTrack ? (
                          <TrackArtwork className="h-full w-full object-cover" cover={playlistPendingTrack.cover} videoId={playlistPendingTrack.videoId} alt="" width={224} height={224} />
                        ) : <ListMusic size={36} aria-hidden="true" />}
                      </span>
                      <span className="playlist-cover-label"><Camera size={15} aria-hidden="true" /> {playlistCoverUrl ? "Change cover" : "Choose cover"}</span>
                    </button>
                    {playlistCoverUrl && <button type="button" className="playlist-cover-remove" onClick={() => setPlaylistCoverUrl("")}>Remove cover</button>}
                  </div>
                  <div className="playlist-editor-fields">
                    <label className="playlist-name-field">
                      <span>Playlist name</span>
                      <input value={playlistName} maxLength={60} onChange={(event) => setPlaylistName(event.target.value)} placeholder="Name your playlist" required autoFocus />
                    </label>
                    <label className="playlist-description-field">
                      <span>Description <small>Optional</small></span>
                      <textarea value={playlistDescription} maxLength={180} onChange={(event) => setPlaylistDescription(event.target.value)} rows={3} />
                      <small>{playlistDescription.length}/180</small>
                    </label>
                  </div>
                </div>
                {playlistPendingTrack && !playlistEditorId && (
                  <div className="playlist-pending-track">
                    <TrackArtwork className="size-10 rounded object-cover" cover={playlistPendingTrack.cover} videoId={playlistPendingTrack.videoId} alt="" width={40} height={40} />
                    <div><small>First track</small><strong>{playlistPendingTrack.title}</strong></div>
                    <Check size={16} aria-hidden="true" />
                  </div>
                )}
                {playlistEditorError && <p className="playlist-editor-error" role="alert">{playlistEditorError}</p>}
              </div>
              <div className="playlist-editor-actions">
                <button type="button" onClick={() => setPlaylistOpen(false)}>Cancel</button>
                <button type="submit" disabled={!playlistName.trim()}>{playlistEditorId ? "Save changes" : "Create playlist"}</button>
              </div>
            </form>
          </DialogContent>
        </Dialog>
        <IosInstallDialog
          open={installHint}
          onOpenChange={setInstallHint}
          isIosDevice={isIosDevice}
          darkMode={darkMode}
        />
      </div>
    </TooltipProvider>}
    </>
  );
}
