"use client";

import Image from "next/image";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  Album,
  ArrowDown,
  ArrowUp,
  Bell,
  Check,
  Clock3,
  ChevronLeft,
  ChevronRight,
  Compass,
  Disc3,
  Download,
  Heart,
  FileAudio,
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
  Sparkles,
  Trash2,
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

type Track = {
  id: string;
  title: string;
  artist: string;
  album: string;
  albumId?: string;
  cover: string;
  color: string;
  duration: string;
  videoId: string;
  reason?: string;
  localUrl?: string;
};

type ListeningRecord = {
  track: Track;
  plays: number;
  lastPlayed: number;
};

type Playlist = {
  id: string;
  name: string;
  tracks: Track[];
  createdAt: number;
};

type LyricLine = {
  start: number | null;
  duration: number;
  text: string;
};

type ApiTrack = {
  videoId: string;
  title: string;
  artist: string;
  album: string;
  albumId?: string;
  cover: string;
  durationSeconds: number;
  reason?: string | null;
};

type SearchEntity = {
  type: "artist" | "album";
  id: string;
  title: string;
  artist: string;
  cover: string;
};

type SearchSuggestion =
  | { kind: "track"; label: string; description: string; cover: string; track: Track }
  | { kind: "artist"; label: string; description: string; cover: string; entity: SearchEntity }
  | { kind: "album"; label: string; description: string; cover: string; entity: SearchEntity };

type AlbumRelease = SearchEntity & {
  year?: string;
  tracks: Track[];
};

type CatalogSection = {
  id: string;
  title: string;
  subtitle: string;
  tracks: Track[];
};

type Viewer = {
  displayName: string;
  email: string;
};

type SavedProfile = {
  liked?: string[];
  likedTracks?: Track[];
  current?: Track;
  volume?: number;
  listeningHistory?: ListeningRecord[];
  playbackHistory?: Track[];
  historyCursor?: number;
  playlists?: Playlist[];
  profileName?: string;
  profileAccent?: string;
  notificationsRead?: boolean;
  upNext?: Track[];
};

type InstallPromptEvent = Event & {
  prompt: () => Promise<void>;
  userChoice: Promise<{ outcome: "accepted" | "dismissed" }>;
};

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

const tracks: Track[] = [
  { id: "4NRXx6U8ABQ", title: "Blinding Lights", artist: "The Weeknd", album: "After Hours", cover: "https://i.ytimg.com/vi/4NRXx6U8ABQ/hqdefault.jpg", color: "#ff2e89", duration: "4:22", videoId: "4NRXx6U8ABQ" },
  { id: "bpOSxM0rNPM", title: "Do I Wanna Know?", artist: "Arctic Monkeys", album: "AM", cover: "https://i.ytimg.com/vi/bpOSxM0rNPM/hqdefault.jpg", color: "#5ae2ff", duration: "4:32", videoId: "bpOSxM0rNPM" },
  { id: "_PJvpq8uOZM", title: "MONACO", artist: "Bad Bunny", album: "Nadie sabe lo que va a pasar mañana", cover: "https://i.ytimg.com/vi/_PJvpq8uOZM/hqdefault.jpg", color: "#a78bfa", duration: "4:28", videoId: "_PJvpq8uOZM" },
  { id: "TUVcZfQe-Kw", title: "Levitating", artist: "Dua Lipa", album: "Future Nostalgia", cover: "https://i.ytimg.com/vi/TUVcZfQe-Kw/hqdefault.jpg", color: "#ff8a3d", duration: "3:51", videoId: "TUVcZfQe-Kw" },
  { id: "DyDfgMOUjCI", title: "bad guy", artist: "Billie Eilish", album: "WHEN WE ALL FALL ASLEEP, WHERE DO WE GO?", cover: "https://i.ytimg.com/vi/DyDfgMOUjCI/hqdefault.jpg", color: "#9c7cff", duration: "3:26", videoId: "DyDfgMOUjCI" },
  { id: "eVli-tstM5E", title: "Espresso", artist: "Sabrina Carpenter", album: "Short n' Sweet", cover: "https://i.ytimg.com/vi/eVli-tstM5E/hqdefault.jpg", color: "#22d3ee", duration: "3:21", videoId: "eVli-tstM5E" },
];

const localAudioApi = () => typeof window !== "undefined" && !["127.0.0.1", "localhost"].includes(window.location.hostname)
  ? `${window.location.protocol}//${window.location.hostname}:8765`
  : "http://127.0.0.1:8765";
const resultColors = ["#ff5ca8", "#60a5fa", "#a78bfa", "#fb7185", "#818cf8", "#22d3ee"];
const profileColors = ["#6f66df", "#bc5d3f", "#397a70", "#9a6b24", "#805475"];
const artworkUrl = (cover: string) => {
  if (!cover.startsWith("https://")) return cover;
  if (typeof window === "undefined") return cover;
  try {
    const hostname = new URL(cover).hostname;
    if (["yt3.googleusercontent.com", "lh3.googleusercontent.com", "i.ytimg.com"].includes(hostname)) {
      return `${localAudioApi()}/artwork?url=${encodeURIComponent(cover)}`;
    }
  } catch {
    return "/icon-192.png";
  }
  return cover;
};

const durationLabel = (seconds: number) => `${Math.floor(seconds / 60)}:${Math.floor(seconds % 60).toString().padStart(2, "0")}`;
const discoveryScore = (value: string, salt: string) => {
  let hash = 2166136261;
  for (const character of `${salt}|${value}`) {
    hash ^= character.charCodeAt(0);
    hash = Math.imul(hash, 16777619);
  }
  return hash >>> 0;
};
const mapApiTracks = (items: ApiTrack[]) => items.map((track, index): Track => ({
  id: track.videoId,
  videoId: track.videoId,
  title: track.title,
  artist: track.artist,
  album: track.album,
  albumId: track.albumId,
  cover: track.cover,
  color: resultColors[index % resultColors.length],
  duration: durationLabel(track.durationSeconds || 0),
  reason: track.reason || undefined,
}));
const normalizeSavedTrack = (track: Track): Track => {
  let title = track.title.split("|")[0]
    .replace(/\s*[\[(](?:official\s*)?(?:music\s*)?(?:video|audio|lyrics?|lyric video|visualizer|mv|hd|4k)[^\])]*[\])]/gi, "")
    .trim();
  let artist = track.artist
    .replace(/^Official\s+/i, "")
    .replace(/\s+Official$/i, "")
    .replace(/\s*-\s*Topic$/i, "")
    .replace(/VEVO$/i, "")
    .trim();
  const parts = title.split(/\s+[-–—]\s+/, 2);
  if (parts.length === 2 && parts[0].length <= 80) {
    artist = parts[0].trim();
    title = parts[1].trim();
  }
  const color = ["#d7ff3f", "#64e4b3", "#38d9a9"].includes(track.color.toLowerCase()) ? "#8b5cf6" : track.color;
  return { ...track, title: title || track.title, artist: artist || track.artist, color };
};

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
  { label: "Local Files", icon: FileAudio },
];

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
  const [profileOpen, setProfileOpen] = useState(false);
  const [notificationsRead, setNotificationsRead] = useState(false);
  const [profileName, setProfileName] = useState("");
  const [profileDraft, setProfileDraft] = useState("");
  const [profileAccent, setProfileAccent] = useState(profileColors[0]);
  const [playlists, setPlaylists] = useState<Playlist[]>([]);
  const [playlistOpen, setPlaylistOpen] = useState(false);
  const [playlistName, setPlaylistName] = useState("");
  const [selectedPlaylistId, setSelectedPlaylistId] = useState<string | null>(null);
  const [detailOpen, setDetailOpen] = useState(false);
  const [lyrics, setLyrics] = useState<LyricLine[]>([]);
  const [lyricsLoading, setLyricsLoading] = useState(false);
  const [lyricsLanguage, setLyricsLanguage] = useState("");
  const [lyricsFollowEnabled, setLyricsFollowEnabled] = useState(true);
  const [trackSuggestions, setTrackSuggestions] = useState<Track[]>([]);
  const [suggestionsLoading, setSuggestionsLoading] = useState(false);
  const [upNext, setUpNext] = useState<Track[]>([]);
  const [queueOpen, setQueueOpen] = useState(false);
  const [shuffleEnabled, setShuffleEnabled] = useState(false);
  const [repeatEnabled, setRepeatEnabled] = useState(false);
  const [backendReady, setBackendReady] = useState(false);
  const [playerError, setPlayerError] = useState(false);
  const [durationSeconds, setDurationSeconds] = useState(0);
  const [viewer, setViewer] = useState<Viewer | null>(null);
  const [remoteResults, setRemoteResults] = useState<Track[]>([]);
  const [searchArtists, setSearchArtists] = useState<SearchEntity[]>([]);
  const [searchAlbums, setSearchAlbums] = useState<SearchEntity[]>([]);
  const [selectedArtist, setSelectedArtist] = useState<string | null>(null);
  const [selectedAlbum, setSelectedAlbum] = useState<SearchEntity | null>(null);
  const [albumRelease, setAlbumRelease] = useState<AlbumRelease | null>(null);
  const [albumLoading, setAlbumLoading] = useState(false);
  const [recommendations, setRecommendations] = useState<Track[]>([]);
  const [moreRecommendationsLoading, setMoreRecommendationsLoading] = useState(false);
  const [localFiles, setLocalFiles] = useState<Track[]>([]);
  const [catalogSections, setCatalogSections] = useState<CatalogSection[]>([]);
  const [catalogLoading, setCatalogLoading] = useState(false);
  const [discoverySalt, setDiscoverySalt] = useState("initial");
  const [listeningHistory, setListeningHistory] = useState<ListeningRecord[]>([]);
  const [playbackHistory, setPlaybackHistory] = useState<Track[]>([tracks[0]]);
  const [historyCursor, setHistoryCursor] = useState(0);
  const [searching, setSearching] = useState(false);
  const [searchError, setSearchError] = useState<string | null>(null);
  const [searchFocused, setSearchFocused] = useState(false);
  const [searchActiveIndex, setSearchActiveIndex] = useState(-1);
  const [activeCatalogId, setActiveCatalogId] = useState("");
  const [playerRecovery, setPlayerRecovery] = useState(false);
  const audioRef = useRef<HTMLAudioElement | null>(null);
  const scrollAreaRef = useRef<HTMLDivElement | null>(null);
  const lyricsScrollRef = useRef<HTMLDivElement | null>(null);
  const pickedCarouselRef = useRef<HTMLDivElement | null>(null);
  const artistCarouselRef = useRef<HTMLDivElement | null>(null);
  const searchShellRef = useRef<HTMLDivElement | null>(null);
  const [pickedScroll, setPickedScroll] = useState({ progress: 0, canPrev: false, canNext: true });
  const [artistScroll, setArtistScroll] = useState({ progress: 0, canPrev: false, canNext: true });
  const lyricLineRefs = useRef<Array<HTMLButtonElement | null>>([]);
  const currentRef = useRef<Track>(current);
  const queueRef = useRef<Track[]>(tracks);
  const availableTracksRef = useRef<Track[]>(tracks);
  const warmedTracksRef = useRef<Set<string>>(new Set());
  const recoveryAttemptedRef = useRef<Set<string>>(new Set());
  const autoplayPlayedRef = useRef<Set<string>>(new Set());
  const suggestionCacheRef = useRef<Map<string, Track[]>>(new Map());
  const upNextRef = useRef<Track[]>([]);
  const playbackHistoryRef = useRef<Track[]>([tracks[0]]);
  const historyCursorRef = useRef(0);
  const selectTrackRef = useRef<(track: Track) => void>(() => undefined);
  const playingRef = useRef(false);
  const viewerName = profileName || viewer?.displayName || "Luma listener";
  const viewerInitials = viewerName.split(/\s+/).map((part) => part[0]).join("").slice(0, 2).toUpperCase() || "LU";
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
  const selectedPlaylist = useMemo(() => playlists.find((playlist) => playlist.id === selectedPlaylistId) || null, [playlists, selectedPlaylistId]);
  const libraryTracks = useMemo(() => selectedPlaylist ? selectedPlaylist.tracks : likedTracks, [likedTracks, selectedPlaylist]);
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
    if (term) return remoteResults;
    if (activeNav === "Favorite Songs" || activeNav === "Library") return libraryTracks;
    if (activeNav === "Recently Played") return listeningHistory.map((item) => item.track);
    if (activeNav === "Local Files") return localFiles;
    if (recommendations.length) return recommendations;
    const catalogTracks = catalogSections.flatMap((section) => section.tracks);
    return catalogTracks.length ? catalogTracks : tracks;
  }, [activeNav, catalogSections, libraryTracks, listeningHistory, localFiles, query, recommendations, remoteResults]);
  const recentTracks = listeningHistory.length ? listeningHistory.map((item) => item.track) : tracks;
  const quickPickTracks = useMemo(() => {
    const unique = new Map<string, Track>();
    for (const track of [current, ...recentTracks, ...recommendations, ...catalogSections.flatMap((section) => section.tracks)]) {
      if (!unique.has(track.videoId)) unique.set(track.videoId, track);
    }
    return [...unique.values()].slice(0, 6);
  }, [catalogSections, current, recentTracks, recommendations]);
  const topArtist = tasteSeeds[0] || current.artist;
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
  const popularArtists = useMemo(() => {
    const unique = new Map<string, Track>();
    for (const track of [...recentTracks, ...recommendations, ...catalogSections.flatMap((section) => section.tracks)]) {
      const key = track.artist.trim().toLowerCase();
      if (key && track.artist.length <= 48 && track.artist.toLowerCase() !== track.title.toLowerCase() && !unique.has(key)) unique.set(key, track);
    }
    return [...unique.values()].slice(0, 12);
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
  const selectedCatalogSection = useMemo(() => (
    catalogSections.find((section) => section.id === activeCatalogId) || catalogSections[0] || null
  ), [activeCatalogId, catalogSections]);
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
    return [
      ...remoteResults.slice(0, 5).map((track) => ({ kind: "track" as const, label: track.title, description: `${track.artist} · ${track.album}`, cover: track.cover, track })),
      ...searchArtists.slice(0, 2).map((entity) => ({ kind: "artist" as const, label: entity.title, description: "Artist", cover: entity.cover, entity })),
      ...searchAlbums.slice(0, 2).map((entity) => ({ kind: "album" as const, label: entity.title, description: `${entity.artist || "Album"} · Album`, cover: entity.cover, entity })),
    ].slice(0, 8);
  }, [query, recentTracks, remoteResults, searchAlbums, searchArtists]);
  const autoplayTracks = useMemo(() => {
    const queuedIds = new Set([current.videoId, ...upNext.map((track) => track.videoId)]);
    const unique = new Map<string, Track>();
    for (const track of [...trackSuggestions, ...recommendations, ...results]) {
      if (!queuedIds.has(track.videoId)) unique.set(track.videoId, track);
    }
    return [...unique.values()].slice(0, 8);
  }, [current.videoId, recommendations, results, trackSuggestions, upNext]);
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

  const selectTrack = useCallback((track: Track, historyMode: "push" | "history" = "push") => {
    const audio = audioRef.current;
    if (historyMode === "push" && track.videoId !== currentRef.current.videoId) {
      const branch = playbackHistoryRef.current.slice(0, historyCursorRef.current + 1);
      const next = [...branch, track].slice(-50);
      playbackHistoryRef.current = next;
      historyCursorRef.current = next.length - 1;
      setPlaybackHistory(next);
      setHistoryCursor(next.length - 1);
    }
    recoveryAttemptedRef.current.delete(track.videoId);
    setCurrent(track);
    currentRef.current = track;
    setTrackSuggestions(suggestionCacheRef.current.get(track.videoId) || []);
    setSuggestionsLoading(true);
    setProgress(0);
    setDurationSeconds(0);
    setPlayerError(false);
    setPlayerRecovery(false);
    setLyricsFollowEnabled(true);
    setDetailOpen(true);
    setActiveNav("Browse");
    setQuery("");
    requestAnimationFrame(() => scrollAreaRef.current?.scrollTo({ top: 0, behavior: "smooth" }));
    setListeningHistory((items) => {
      const existing = items.find((item) => item.track.videoId === track.videoId);
      const next = existing
        ? items.map((item) => item.track.videoId === track.videoId ? { track, plays: item.plays + 1, lastPlayed: Date.now() } : item)
        : [{ track, plays: 1, lastPlayed: Date.now() }, ...items];
      return next.sort((a, b) => b.lastPlayed - a.lastPlayed).slice(0, 60);
    });
    if (!audio) return;
    audio.src = track.localUrl || `${localAudioApi()}/stream?id=${encodeURIComponent(track.videoId)}`;
    audio.load();
    void audio.play().catch(() => setPlayerError(true));
  }, []);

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

  const playFromQueue = useCallback((track: Track) => {
    commitUpNext(upNextRef.current.filter((item) => item.videoId !== track.videoId));
    selectTrack(track);
  }, [commitUpNext, selectTrack]);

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
        selectTrack(previous, "history");
      }
      return;
    }
    const forwardIndex = historyCursorRef.current + 1;
    const forward = playbackHistoryRef.current[forwardIndex];
    if (forward) {
      historyCursorRef.current = forwardIndex;
      setHistoryCursor(forwardIndex);
      selectTrack(forward, "history");
      return;
    }
    if (direction > 0 && upNextRef.current.length) {
      const [next, ...rest] = upNextRef.current;
      commitUpNext(rest);
      selectTrack(next);
      return;
    }
    if (direction > 0 && autoplayTracks.length) {
      let available = autoplayTracks.filter((track) => !autoplayPlayedRef.current.has(track.videoId));
      if (!available.length) {
        autoplayPlayedRef.current.clear();
        available = autoplayTracks;
      }
      const next = shuffleEnabled
        ? available[Math.floor(Math.random() * available.length)]
        : available[0];
      autoplayPlayedRef.current.add(next.videoId);
      selectTrack(next);
      return;
    }
    const queue = queueRef.current.length ? queueRef.current : tracks;
    const index = queue.findIndex((track) => track.videoId === currentRef.current.videoId);
    const nextIndex = shuffleEnabled && direction > 0
      ? Math.floor(Math.random() * queue.length)
      : ((index < 0 ? 0 : index) + direction + queue.length) % queue.length;
    selectTrack(queue[nextIndex]);
  }, [autoplayTracks, commitUpNext, selectTrack, shuffleEnabled]);

  const jumpToHistory = useCallback((track: Track, index: number) => {
    historyCursorRef.current = index;
    setHistoryCursor(index);
    selectTrack(track, "history");
  }, [selectTrack]);

  const togglePlayback = useCallback(() => {
    const audio = audioRef.current;
    if (!audio) return;
    if (!audio.src) {
      selectTrack(currentRef.current);
      return;
    }
    if (playingRef.current) audio.pause();
    else void audio.play().catch(() => setPlayerError(true));
  }, [selectTrack]);

  const recoverPlayback = useCallback(async () => {
    const failed = currentRef.current;
    const audio = audioRef.current;
    const resumeAt = audio?.currentTime || 0;
    playingRef.current = false;
    setPlaying(false);
    if (failed.localUrl) {
      setPlayerRecovery(false);
      setPlayerError(true);
      return;
    }
    if (recoveryAttemptedRef.current.has(failed.videoId)) {
      setPlayerRecovery(false);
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
      audio.src = `${localAudioApi()}/stream?id=${encodeURIComponent(failed.videoId)}&retry=${Date.now()}`;
      audio.load();
      await audio.play();
      setPlayerRecovery(false);
      setPlayerError(false);
    } catch {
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

  const createPlaylist = () => {
    const name = playlistName.trim();
    if (!name) return;
    const playlist: Playlist = { id: crypto.randomUUID(), name: name.slice(0, 60), tracks: [], createdAt: Date.now() };
    setPlaylists((items) => [...items, playlist]);
    setSelectedPlaylistId(playlist.id);
    setPlaylistName("");
    setPlaylistOpen(false);
    setSelectedArtist(null);
    setSelectedAlbum(null);
    setAlbumRelease(null);
    setDetailOpen(false);
    setActiveNav("Library");
    setQuery("");
    requestAnimationFrame(() => scrollAreaRef.current?.scrollTo({ top: 0, behavior: "smooth" }));
  };

  const togglePlaylistTrack = (playlistId: string, track: Track) => {
    setPlaylists((items) => items.map((playlist) => playlist.id !== playlistId ? playlist : {
      ...playlist,
      tracks: playlist.tracks.some((item) => item.videoId === track.videoId)
        ? playlist.tracks.filter((item) => item.videoId !== track.videoId)
        : [...playlist.tracks, track],
    }));
  };

  const openLikedSongs = () => {
    setSelectedPlaylistId(null);
    setActiveNav("Library");
    setQuery("");
  };

  const openPlaylist = (id: string) => {
    setSelectedPlaylistId(id);
    setActiveNav("Library");
    setQuery("");
  };

  const navigate = (destination: string) => {
    setQuery("");
    setSelectedArtist(null);
    setSelectedAlbum(null);
    setAlbumRelease(null);
    setActiveNav(destination);
    if (destination === "Albums" || destination === "Radio") setDiscoverySalt(crypto.randomUUID());
    if (destination === "Library" || destination === "Favorite Songs") setSelectedPlaylistId(null);
  };

  const openNowPlaying = () => {
    setQuery("");
    setSelectedArtist(null);
    setSelectedAlbum(null);
    setAlbumRelease(null);
    setActiveNav("Browse");
    setDetailOpen(true);
    requestAnimationFrame(() => scrollAreaRef.current?.scrollTo({ top: 0, behavior: "smooth" }));
  };

  const openArtist = (artist: string) => {
    setSelectedArtist(artist);
    setSelectedAlbum(null);
    setAlbumRelease(null);
    setActiveNav("Artists");
    setQuery(artist);
  };

  const openAlbum = (album: SearchEntity) => {
    setSelectedAlbum(album);
    setSelectedArtist(null);
    setAlbumRelease(null);
    setActiveNav("Albums");
    setQuery(`${album.title} ${album.artist}`.trim());
  };

  const openTrackAlbum = (track: Track) => {
    if (track.albumId) {
      openAlbum({ type: "album", id: track.albumId, title: track.album || track.title, artist: track.artist, cover: track.cover });
      return;
    }
    setQuery(`${track.album} ${track.artist}`.trim());
  };

  const chooseSearchSuggestion = (suggestion: SearchSuggestion) => {
    setSearchFocused(false);
    setSearchActiveIndex(-1);
    if (suggestion.kind === "track") {
      selectTrack(suggestion.track);
      return;
    }
    if (suggestion.kind === "artist") {
      openArtist(suggestion.entity.title);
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
    if (!searchSuggestions.length) return;
    if (event.key === "ArrowDown") {
      event.preventDefault();
      setSearchFocused(true);
      setSearchActiveIndex((index) => (index + 1) % searchSuggestions.length);
    } else if (event.key === "ArrowUp") {
      event.preventDefault();
      setSearchFocused(true);
      setSearchActiveIndex((index) => (index <= 0 ? searchSuggestions.length - 1 : index - 1));
    } else if (event.key === "Enter" && searchActiveIndex >= 0) {
      event.preventDefault();
      chooseSearchSuggestion(searchSuggestions[searchActiveIndex]);
    }
  };

  const refreshFeed = () => {
    setRecommendations([]);
    setDiscoverySalt(crypto.randomUUID());
    setDetailOpen(false);
    navigate("Browse");
  };

  const loadMoreRecommendations = async () => {
    if (moreRecommendationsLoading || !backendReady) return;
    setMoreRecommendationsLoading(true);
    const seed = tasteSeeds.length ? tasteSeeds.join("|") : current.artist;
    const seedIds = tasteSeedTracks.map((track) => track.videoId).join(",") || current.videoId;
    const excluded = [...new Set([current.videoId, ...recommendations.map((track) => track.videoId)])].slice(-100).join(",");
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

  const scrollPicked = (direction: -1 | 1) => {
    const carousel = pickedCarouselRef.current;
    if (!carousel) return;
    carousel.scrollBy({ left: direction * Math.max(320, carousel.clientWidth * 0.82), behavior: "smooth" });
    if (direction > 0 && carousel.scrollWidth - carousel.scrollLeft - carousel.clientWidth < carousel.clientWidth * 1.5) {
      void loadMoreRecommendations();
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

  useEffect(() => {
    const frame = requestAnimationFrame(() => {
      if (pickedCarouselRef.current) setPickedScroll(readCarouselPosition(pickedCarouselRef.current));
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

  const importLocalFiles = (files: FileList | null) => {
    if (!files) return;
    const imported = Array.from(files).filter((file) => file.type.startsWith("audio/")).map((file, index): Track => ({
      id: `local-${file.name}-${file.lastModified}`,
      videoId: `local-${file.name}-${file.lastModified}`,
      title: file.name.replace(/\.[^.]+$/, ""),
      artist: "Local file",
      album: "On this device",
      cover: "/icon-192.png",
      color: resultColors[index % resultColors.length],
      duration: "0:00",
      localUrl: URL.createObjectURL(file),
    }));
    setLocalFiles((previous) => [...previous, ...imported].filter((track, index, items) => items.findIndex((item) => item.id === track.id) === index));
    setActiveNav("Local Files");
    setQuery("");
  };

  const formatTime = durationLabel;

  useEffect(() => {
    selectTrackRef.current = selectTrack;
  }, [selectTrack]);

  useEffect(() => {
    let mounted = true;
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
        if (typeof saved?.volume === "number" && saved.volume >= 0 && saved.volume <= 100) setVolume(saved.volume);
        if (typeof saved?.profileName === "string") {
          setProfileName(saved.profileName.slice(0, 60));
          setProfileDraft(saved.profileName.slice(0, 60));
        }
        if (typeof saved?.profileAccent === "string" && profileColors.includes(saved.profileAccent)) setProfileAccent(saved.profileAccent);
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
          setListeningHistory(saved.listeningHistory
            .filter((item) => item?.track?.videoId && Number.isFinite(item.plays))
            .map((item) => ({ ...item, track: normalizeSavedTrack(item.track) }))
            .slice(0, 60));
        }
        const restoredPlaybackHistory = Array.isArray(saved.playbackHistory)
          ? saved.playbackHistory.filter((track) => track?.videoId && track?.title).map(normalizeSavedTrack).slice(-50)
          : [];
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
    try {
      applySavedProfile(JSON.parse(localStorage.getItem("luma-profile") || "null") as SavedProfile | null);
    } catch {
      localStorage.removeItem("luma-profile");
    }
    const profileController = new AbortController();
    const profileTimeout = window.setTimeout(() => profileController.abort(), 2500);
    void fetch(`${localAudioApi()}/profile`, { cache: "no-store", signal: profileController.signal })
      .then(async (response) => response.ok ? response.json() as Promise<{ profile?: SavedProfile }> : null)
      .then((payload) => {
        if (payload?.profile && Object.keys(payload.profile).length) applySavedProfile(payload.profile);
      })
      .catch(() => undefined)
      .finally(() => {
        window.clearTimeout(profileTimeout);
        if (mounted) setProfileReady(true);
      });
    void fetch("/api/me", { cache: "no-store" })
      .then((response) => response.ok ? response.json() as Promise<{ user: Viewer | null }> : null)
      .then((payload) => setViewer(payload?.user ?? null))
      .catch(() => setViewer(null));
    void fetch(`${localAudioApi()}/health`)
      .then((response) => setBackendReady(response.ok))
      .catch(() => setBackendReady(false));
    if ("serviceWorker" in navigator) {
      void navigator.serviceWorker.register("/sw.js", { updateViaCache: "none" }).then((registration) => registration.update());
    }
    const captureInstall = (event: Event) => {
      event.preventDefault();
      setInstallPrompt(event as InstallPromptEvent);
    };
    const focusSearch = (event: KeyboardEvent) => {
      if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "k") {
        event.preventDefault();
        document.querySelector<HTMLInputElement>(".search-box input")?.focus();
      }
      if (event.code === "Space" && document.activeElement?.tagName !== "INPUT") {
        event.preventDefault();
        togglePlayback();
      }
    };
    window.addEventListener("beforeinstallprompt", captureInstall);
    window.addEventListener("keydown", focusSearch);
    return () => {
      mounted = false;
      profileController.abort();
      window.clearTimeout(profileTimeout);
      window.removeEventListener("beforeinstallprompt", captureInstall);
      window.removeEventListener("keydown", focusSearch);
    };
  }, [togglePlayback]);

  useEffect(() => {
    const audio = audioRef.current;
    if (audio) audio.volume = volume / 100;
  }, [volume]);

  useEffect(() => {
    const term = query.trim();
    const controller = new AbortController();
    const timer = window.setTimeout(() => {
      if (!term) {
        setRemoteResults([]);
        setSearchArtists([]);
        setSearchAlbums([]);
        setSearching(false);
        setSearchError(null);
        return;
      }
      setSearching(true);
      setSearchError(null);
      void fetch(`${localAudioApi()}/search?q=${encodeURIComponent(term)}`, { signal: controller.signal })
        .then(async (response) => {
          const payload = await response.json() as { tracks?: ApiTrack[]; artists?: SearchEntity[]; albums?: SearchEntity[]; error?: string };
          if (!response.ok) throw new Error(payload.error || "Search failed.");
          setRemoteResults(mapApiTracks(payload.tracks || []));
          setSearchArtists(Array.isArray(payload.artists) ? payload.artists : []);
          setSearchAlbums(Array.isArray(payload.albums) ? payload.albums : []);
          setBackendReady(true);
        })
        .catch((error: unknown) => {
          if (controller.signal.aborted) return;
          setRemoteResults([]);
          setSearchArtists([]);
          setSearchAlbums([]);
          setSearchError(error instanceof Error ? error.message : "Search failed.");
          setBackendReady(false);
        })
        .finally(() => {
          if (!controller.signal.aborted) setSearching(false);
        });
    }, term ? 450 : 0);
    return () => {
      controller.abort();
      window.clearTimeout(timer);
    };
  }, [query]);

  useEffect(() => {
    if (!profileReady || !backendReady || catalogSections.length) return;
    const controller = new AbortController();
    queueMicrotask(() => setCatalogLoading(true));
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
        if (!controller.signal.aborted) setCatalogSections([]);
      })
      .finally(() => {
        if (!controller.signal.aborted) setCatalogLoading(false);
      });
    return () => controller.abort();
  }, [backendReady, catalogSections.length, profileReady]);

  useEffect(() => {
    if (!selectedAlbum?.id || !backendReady) return;
    const controller = new AbortController();
    queueMicrotask(() => setAlbumLoading(true));
    void fetch(`${localAudioApi()}/album?id=${encodeURIComponent(selectedAlbum.id)}`, { signal: controller.signal })
      .then(async (response) => {
        const payload = await response.json() as Omit<AlbumRelease, "tracks"> & { tracks?: ApiTrack[] };
        if (!response.ok) throw new Error("Album unavailable");
        setAlbumRelease({ ...payload, type: "album", tracks: mapApiTracks(payload.tracks || []) });
      })
      .catch(() => {
        if (!controller.signal.aborted) setAlbumRelease(null);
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

    void fetch(`${localAudioApi()}/recommend?seed=${encodeURIComponent(current.artist)}&seedId=${encodeURIComponent(current.videoId)}&exclude=${encodeURIComponent(current.videoId)}`, { signal: suggestionsController.signal })
      .then(async (response) => {
        const payload = await response.json() as { tracks?: ApiTrack[]; error?: string };
        if (!response.ok) throw new Error(payload.error || "Suggestions unavailable.");
        const mapped = mapApiTracks(payload.tracks || []).filter((track) => track.videoId !== current.videoId);
        const contextual = [...cachedSuggestions, ...mapped]
          .filter((track, index, items) => items.findIndex((item) => item.videoId === track.videoId) === index)
          .slice(0, 60);
        suggestionCacheRef.current.set(current.videoId, contextual);
        setTrackSuggestions(contextual);
        mapped.slice(0, 3).forEach(warmTrack);
      })
      .catch(() => undefined)
      .finally(() => {
        if (!suggestionsController.signal.aborted) setSuggestionsLoading(false);
      });

    return () => {
      lyricsController.abort();
      suggestionsController.abort();
    };
  }, [backendReady, current.artist, current.title, current.videoId, detailOpen, timelineDuration, warmTrack]);

  useEffect(() => {
    if (!profileReady || !backendReady || query.trim()) return;
    const controller = new AbortController();
    const storedSeeds = JSON.parse(tasteTrackKey) as Array<{ videoId: string; artist: string }>;
    const seedTracks = storedSeeds.length ? storedSeeds : [{ videoId: current.videoId, artist: current.artist }];
    const seed = seedTracks.map((track) => track.artist).join("|") || tasteSeedKey || current.artist;
    const seedIds = seedTracks.map((track) => track.videoId).join(",");
    const excluded = [...tracks, ...listeningHistory.map((item) => item.track), current]
      .map((track) => track.videoId)
      .filter((videoId, index, items) => items.indexOf(videoId) === index)
      .slice(0, 40)
      .join(",");
    void fetch(`${localAudioApi()}/recommend?seed=${encodeURIComponent(seed)}&seedId=${encodeURIComponent(seedIds)}&exclude=${encodeURIComponent(excluded)}&salt=${encodeURIComponent(discoverySalt)}`, { signal: controller.signal })
      .then(async (response) => {
        const payload = await response.json() as { tracks?: ApiTrack[]; error?: string };
        if (!response.ok) throw new Error(payload.error || "Recommendations failed.");
        const incoming = mapApiTracks(payload.tracks || []);
        setRecommendations((previous) => [...previous, ...incoming]
          .filter((track, index, items) => items.findIndex((item) => item.videoId === track.videoId) === index)
          .slice(0, 120));
        setBackendReady(true);
      })
      .catch(() => undefined);
    return () => controller.abort();
  }, [backendReady, current, discoverySalt, listeningHistory, profileReady, query, tasteSeedKey, tasteTrackKey]);

  useEffect(() => {
    queueRef.current = results;
    availableTracksRef.current = catalog;
  }, [catalog, results]);

  useEffect(() => {
    if (!backendReady) return;
    const queue = results.filter((track) => track.videoId !== current.videoId).slice(0, 3);
    queue.forEach(warmTrack);
  }, [backendReady, current.videoId, results, warmTrack]);

  useEffect(() => {
    if (!backendReady) return;
    upNext.slice(0, 3).forEach(warmTrack);
  }, [backendReady, upNext, warmTrack]);

  useEffect(() => {
    if (!profileReady) return;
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
      profileAccent,
      notificationsRead,
      upNext: upNext.filter((track) => !track.localUrl),
    };
    localStorage.setItem("luma-profile", JSON.stringify(payload));
    const saveTimer = window.setTimeout(() => {
      void fetch(`${localAudioApi()}/profile`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload),
      }).catch(() => undefined);
    }, 250);
    return () => window.clearTimeout(saveTimer);
  }, [current, historyCursor, liked, likedTracks, listeningHistory, notificationsRead, playbackHistory, playlists, profileAccent, profileName, profileReady, upNext, volume]);

  useEffect(() => {
    if (!("mediaSession" in navigator)) return;
    navigator.mediaSession.metadata = new MediaMetadata({
      title: current.title,
      artist: current.artist,
      album: current.album,
      artwork: [{ src: artworkUrl(current.cover), sizes: "512x512", type: "image/jpeg" }],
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
    void register({ name: "search_music", title: "Search Luma", description: "Search the local music catalog by song or artist.", inputSchema: { type: "object", properties: { query: { type: "string" } }, required: ["query"], additionalProperties: false }, annotations: { readOnlyHint: true, untrustedContentHint: false }, execute: ({ query: value }) => { if (typeof value !== "string" || !value.trim()) throw new Error("A search query is required."); setQuery(value); return { query: value, status: "searching" }; } });
    void register({ name: "play_track", title: "Play track", description: "Start a visible Luma search result by its exact title.", inputSchema: { type: "object", properties: { title: { type: "string" } }, required: ["title"], additionalProperties: false }, annotations: { readOnlyHint: false, untrustedContentHint: false }, execute: ({ title }) => { const match = availableTracksRef.current.find((track) => track.title.toLowerCase() === String(title).toLowerCase()); if (!match) throw new Error("Track not found."); selectTrackRef.current(match); return { title: match.title, artist: match.artist, status: "playing" }; } });
    void register({ name: "like_track", title: "Like track", description: "Add a visible Luma track to liked songs.", inputSchema: { type: "object", properties: { title: { type: "string" } }, required: ["title"], additionalProperties: false }, annotations: { readOnlyHint: false, untrustedContentHint: false }, execute: ({ title }) => { const match = availableTracksRef.current.find((track) => track.title.toLowerCase() === String(title).toLowerCase()); if (!match) throw new Error("Track not found."); setLiked((items) => items.includes(match.id) ? items : [...items, match.id]); setSavedLikedTracks((items) => items.some((track) => track.id === match.id) ? items : [...items, match]); return { title: match.title, status: "liked" }; } });
    void register({ name: "queue_track", title: "Queue track", description: "Add a visible Luma track to play next or to the end of the queue.", inputSchema: { type: "object", properties: { title: { type: "string" }, position: { type: "string", enum: ["next", "last"] } }, required: ["title", "position"], additionalProperties: false }, annotations: { readOnlyHint: false, untrustedContentHint: false }, execute: ({ title, position }) => { const match = availableTracksRef.current.find((track) => track.title.toLowerCase() === String(title).toLowerCase()); if (!match) throw new Error("Track not found."); if (position === "next") playNext(match); else addToQueue(match); return { title: match.title, position, status: "queued" }; } });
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

  const surfaceKey = selectedAlbum
    ? `album-${selectedAlbum.id}`
    : selectedArtist
      ? `artist-${selectedArtist}`
      : query
        ? "search"
        : `${activeNav}-${activeNav === "Browse" && detailOpen ? "detail" : "index"}`;

  return (
    <TooltipProvider>
      <div className="app-shell" style={{ "--track-accent": current.color } as React.CSSProperties}>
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
              {myMusicItems.map(({ label, icon: Icon }) => <button key={label} className={activeNav === label ? "side-link active" : "side-link"} onClick={() => navigate(label)}><Icon size={17} /><span>{label}</span>{label === "Favorite Songs" && <small>{likedTracks.length}</small>}</button>)}
            </nav>
            <button className="sidebar-create-playlist" onClick={() => setPlaylistOpen(true)}><Plus size={16} /><span>New playlist</span></button>
            <div className="side-label playlist-label"><span>Your playlists</span><small>{playlists.length}</small></div>
            {playlists.map((playlist) => <button className="collection-item" key={playlist.id} onClick={() => openPlaylist(playlist.id)}><span className="playlist-tile"><ListMusic size={15} /></span><span>{playlist.name}<small>{playlist.tracks.length} tracks</small></span></button>)}
          </div>

          <button className="sidebar-footer" style={{ "--profile-accent": profileAccent } as React.CSSProperties} onClick={() => { setProfileDraft(viewerName); setProfileOpen(true); }} aria-label="Open profile">
            <span className="sidebar-profile-art"><Image src={artworkUrl(current.cover)} alt="" width={48} height={48} unoptimized /><i>{viewerInitials}</i></span>
            <span className="sidebar-profile-copy"><small>Listening profile</small><strong>{viewerName}</strong><em>{topArtist} leads your sound</em></span>
            <ChevronRight size={16} />
          </button>
        </aside>

        <main className="content">
          <header className="topbar">
            <div ref={searchShellRef} className="search-shell" onBlurCapture={(event) => { if (!event.currentTarget.contains(event.relatedTarget as Node | null)) { setSearchFocused(false); setSearchActiveIndex(-1); } }}>
              <div className={query ? "search-box has-query" : "search-box"}>
                <Search size={18} aria-hidden="true" />
                <input value={query} onFocus={() => setSearchFocused(true)} onKeyDown={handleSearchKeyDown} onChange={(event) => { setSelectedArtist(null); setSelectedAlbum(null); setAlbumRelease(null); setSearchFocused(true); setSearchActiveIndex(-1); setQuery(event.target.value); }} placeholder="Search songs, albums, artists…" aria-label="Search music" role="combobox" aria-expanded={searchFocused} aria-controls="search-suggestions" aria-activedescendant={searchActiveIndex >= 0 ? `search-suggestion-${searchActiveIndex}` : undefined} />
                {query ? <button className="search-clear" onClick={() => { setQuery(""); setSearchActiveIndex(-1); }} aria-label="Clear search"><X size={15} /></button> : <kbd title="Focus search with Ctrl+K">Ctrl K</kbd>}
              </div>
              {searchFocused && (
                <div id="search-suggestions" className="search-suggestions" role="listbox" aria-label="Search suggestions">
                  <div className="search-suggestions-heading"><strong>{query ? "Top matches" : "Listen again"}</strong><span>{searching ? "Searching…" : query ? `${searchSuggestions.length} suggestions` : "From your history"}</span></div>
                  {searchSuggestions.map((suggestion, index) => (
                    <button id={`search-suggestion-${index}`} role="option" aria-selected={searchActiveIndex === index} className={searchActiveIndex === index ? "search-suggestion active" : "search-suggestion"} key={`${suggestion.kind}-${suggestion.label}-${index}`} onMouseDown={(event) => event.preventDefault()} onMouseEnter={() => setSearchActiveIndex(index)} onClick={() => chooseSearchSuggestion(suggestion)}>
                      <Image src={artworkUrl(suggestion.cover)} alt="" width={44} height={44} unoptimized />
                      <span><strong>{suggestion.label}</strong><small>{suggestion.description}</small></span>
                      <span className="search-kind">{suggestion.kind}</span>
                    </button>
                  ))}
                  {!searching && query && searchSuggestions.length === 0 && <div className="search-suggestion-empty"><Search size={18} /><span>No exact suggestion yet. Press Enter to see all results.</span></div>}
                </div>
              )}
            </div>
            <div className="top-actions">
              {activeNav !== "Browse" && detailOpen && <button className={playing ? "resume-playing is-playing" : "resume-playing"} onClick={openNowPlaying}><span aria-hidden="true"><i /><i /><i /></span><span>Now playing</span></button>}
              <Button className="upgrade-button" onClick={handleInstall}><Download /> Install app</Button>
              <Popover>
                <PopoverTrigger asChild><button className="icon-button notification-button" aria-label="Notifications"><Bell size={18} />{!notificationsRead && <i />}</button></PopoverTrigger>
                <PopoverContent align="end" className="notification-panel">
                  <div className="notification-heading"><strong>Notifications</strong><button onClick={() => setNotificationsRead(true)}>Mark as read</button></div>
                  {!notificationsRead ? <>
                    <button className="notification-item" onClick={() => { setNotificationsRead(true); refreshFeed(); }}><span className="notification-icon"><Sparkles size={16} /></span><span><strong>Your mix is ready</strong><p>{recommendations.length} songs based on your recent listening.</p><small>Open your new feed</small></span><ChevronRight size={16} /></button>
                    <button className="notification-item" onClick={() => { setNotificationsRead(true); navigate("Favorite Songs"); }}><span className="notification-icon"><Heart size={16} /></span><span><strong>Library updated</strong><p>{likedTracks.length} liked {likedTracks.length === 1 ? "song" : "songs"} · {playlists.length} {playlists.length === 1 ? "playlist" : "playlists"}.</p><small>View your library</small></span><ChevronRight size={16} /></button>
                  </> : <p className="notifications-empty">You&apos;re all caught up.</p>}
                </PopoverContent>
              </Popover>
              <button className="mini-avatar" onClick={() => { setProfileDraft(viewerName); setProfileOpen(true); }} aria-label="Open profile">{viewerInitials}</button>
            </div>
          </header>

          <div ref={scrollAreaRef} className="scroll-area">
            <div className="view-stage" key={surfaceKey}>
            {(!detailOpen || activeNav !== "Browse" || query) && <section className="intro-row">
              <div><p className="eyebrow">Luma music</p><h1>{selectedAlbum ? selectedAlbum.title : selectedArtist || (query ? "Search results" : activeNav === "Library" || activeNav === "Favorite Songs" ? selectedPlaylist?.name || "Favorite songs" : activeNav === "Browse" && detailOpen ? current.title : activeNav)}</h1></div>
              <p>{query ? searching ? "Finding songs and official music releases…" : `${results.length} music results` : activeNav === "Browse" ? "Music, albums and artists tuned to what you actually play." : activeNav === "Local Files" ? "Music from this device stays private in your browser." : "Explore your music without leaving the flow."}</p>
            </section>}

            {query && !selectedArtist && !selectedAlbum && (searchArtists.length > 0 || searchAlbums.length > 0) && (
              <section className="search-entities" aria-label="Artists and albums">
                <div className="section-heading"><div><p className="eyebrow">Best matches</p><h2>Artists & albums</h2></div></div>
                <div className="entity-grid">
                  {searchArtists.slice(0, 2).map((entity) => <button className="entity-card artist-entity" key={`artist-${entity.id}`} onClick={() => openArtist(entity.title)}><Image src={artworkUrl(entity.cover)} alt="" width={72} height={72} unoptimized /><span><small><UserRound size={13} /> Artist</small><strong>{entity.title}</strong><em>Explore songs</em></span><ChevronRight /></button>)}
                  {searchAlbums.slice(0, 4).map((entity) => <button className="entity-card" key={`album-${entity.id}`} onClick={() => openAlbum(entity)}><Image src={artworkUrl(entity.cover)} alt="" width={72} height={72} unoptimized /><span><small><Disc3 size={13} /> Album</small><strong>{entity.title}</strong><em>{entity.artist || "YouTube Music"}</em></span><ChevronRight /></button>)}
                </div>
              </section>
            )}

            {!query && activeNav === "Browse" && !detailOpen && (
              <section className="browse-command-strip" aria-label="Discover music">
                <button onClick={() => navigate("Albums")}><span className="command-icon"><Disc3 /></span><span><strong>New releases</strong><small>Fresh albums from your sound</small></span><ChevronRight /></button>
                <button onClick={refreshFeed}><span className="command-icon"><Sparkles /></span><span><strong>New feed</strong><small>Rebuild recommendations now</small></span><ChevronRight /></button>
                <button onClick={playShuffle}><span className="command-icon"><Shuffle /></span><span><strong>Shuffle play</strong><small>Start with something unexpected</small></span><Play fill="currentColor" /></button>
              </section>
            )}

            {!query && activeNav === "Browse" && !detailOpen && (
              <section className={playing ? "home-focus is-playing" : "home-focus"} aria-label="Continue listening">
                <div className="hero-art-stage">
                  <Image key={current.videoId} className="track-art-motion" src={artworkUrl(current.cover)} alt={`${current.title} cover`} width={280} height={280} priority unoptimized />
                  <span className="playback-wave" aria-hidden="true"><i /><i /><i /><i /><i /></span>
                </div>
                <div className="home-focus-copy">
                  <span className="feature-label"><Sparkles size={14} /> Continue listening</span>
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

            {!query && activeNav === "Browse" && detailOpen && (
              <section className={playing ? "now-playing-stage is-playing" : "now-playing-stage"} aria-label={`Now playing ${current.title}`} aria-live="polite">
                <button className="now-playing-back" onClick={() => setDetailOpen(false)}><ChevronLeft size={17} /> Back to browse</button>
                <div className="now-playing-art">
                  <Image key={current.videoId} className="track-art-motion" src={artworkUrl(current.cover)} alt={`${current.title} cover`} width={520} height={520} priority unoptimized />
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
                  <div className="now-playing-progress">
                    <Slider value={[Math.min(progress, timelineDuration)]} max={timelineDuration} onValueChange={(value) => setProgress(value[0])} onValueCommit={(value) => { if (audioRef.current) audioRef.current.currentTime = value[0]; }} aria-label="Track progress" />
                    <span>{formatTime(progress)}</span><span>{formatTime(timelineDuration)}</span>
                  </div>
                </div>
              </section>
            )}

            {!query && activeNav === "Browse" && !detailOpen && (
              <section className="popular-artists section-block" aria-label="Popular artists">
                <div className="section-heading carousel-heading"><div><h2>Popular artists</h2><p>Artists growing from your recent listening.</p></div><span>Swipe or use the arrows</span></div>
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
                <div className="section-heading"><div><h2>Quick picks</h2><p>Six familiar songs, ready without leaving Browse.</p></div><button onClick={playShuffle}><Shuffle size={14} /> Start a mix</button></div>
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
              <section className="song-experience" aria-label={`Lyrics and suggestions for ${current.title}`}>
                <article className="lyrics-card">
                  <div className="lyrics-heading"><div><h2>Lyrics</h2><p>{current.title}<span>{current.artist}</span></p></div><button type="button" className={lyricsFollowEnabled ? "lyrics-live active" : "lyrics-live"} aria-pressed={lyricsFollowEnabled} aria-label={lyricsFollowEnabled ? "Live lyrics follow enabled" : "Resume live lyrics follow"} onClick={() => { setLyricsFollowEnabled(true); centerActiveLyric("smooth"); }}><Mic2 size={15} /><span>{lyricsFollowEnabled ? "Following" : "Resume"}{lyricsLanguage ? ` · ${lyricsLanguage.toUpperCase()}` : ""}</span></button></div>
                  <div ref={lyricsScrollRef} className="lyrics-scroll" aria-live="polite" tabIndex={0} onWheel={() => setLyricsFollowEnabled(false)} onTouchMove={() => setLyricsFollowEnabled(false)} onPointerDown={(event) => { if (event.target === event.currentTarget) setLyricsFollowEnabled(false); }} onKeyDown={(event) => { if (["ArrowUp", "ArrowDown", "PageUp", "PageDown", "Home", "End"].includes(event.key)) setLyricsFollowEnabled(false); }}>
                    {lyricsLoading && <div className="lyrics-empty">Loading lyrics…</div>}
                    {!lyricsLoading && lyrics.length === 0 && <div className="lyrics-empty"><Mic2 /><strong>Lyrics aren&apos;t available for this release.</strong><span>Try another version of the song.</span></div>}
                    {!lyricsLoading && lyrics.map((line, index) => <button ref={(element) => { lyricLineRefs.current[index] = element; }} key={`${line.start}-${index}`} className={index === activeLyricIndex ? "lyric-line active" : "lyric-line"} onClick={() => { if (typeof line.start !== "number") return; if (audioRef.current) audioRef.current.currentTime = line.start; setProgress(line.start); }}>{line.text}</button>)}
                  </div>
                </article>
                <aside className="suggestions-card">
                  <div className="lyrics-heading suggestion-heading"><div><p>Listening sequence</p><h2>You might also like</h2><span>Your recent path, queue, then related autoplay.</span></div><span className="sequence-count">{listeningSequence.length + previousSessionTracks.length + 1} tracks</span></div>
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
                      return <button key={track.videoId} className="suggestion-row" onMouseEnter={() => warmTrack(track)} onFocus={() => warmTrack(track)} onClick={() => { autoplayPlayedRef.current.add(track.videoId); if (queued) playFromQueue(track); else selectTrack(track); }}><span>{index === 0 ? "NEXT" : String(index + 1).padStart(2, "0")}</span><Image src={artworkUrl(track.cover)} alt="" width={48} height={48} unoptimized /><span><strong>{track.title}</strong><small>{track.artist}{queued ? " · Queue" : " · Autoplay"}</small></span><Play size={15} fill="currentColor" /></button>;
                    })}
                    {suggestionsLoading && <div className="suggestion-loading">Adding more suggestions…</div>}
                    {!suggestionsLoading && listeningSequence.length === 0 && <div className="suggestion-loading">Play another song to build the next sequence.</div>}
                  </div>
                </aside>
              </section>
            )}

            {!query && activeNav === "Songs" && (
              <section className="songs-control-deck" aria-label="Song collection controls">
                <div><p className="eyebrow">Your library, in motion</p><h2>Your rotation</h2><span>Familiar favorites and fresh tracks that belong beside them.</span></div>
                <div className="songs-view-switch" aria-label="Song views">
                  <button className="active" aria-pressed="true">For you</button>
                  <button onClick={() => navigate("Recently Played")}>Recently played</button>
                  <button onClick={() => navigate("Favorite Songs")}>Liked songs</button>
                </div>
                <button className="songs-shuffle" onClick={playShuffle}><Shuffle size={17} /><span>Shuffle all</span></button>
              </section>
            )}

            {!query && (activeNav === "Library" || activeNav === "Favorite Songs") && (
              <div className="library-shelf">
                <button className={!selectedPlaylist ? "library-summary active" : "library-summary"} onClick={openLikedSongs}><span className="liked-tile"><Heart size={20} fill="currentColor" /></span><div><strong>Liked songs</strong><p>{likedTracks.length} saved {likedTracks.length === 1 ? "song" : "songs"}</p></div></button>
                {playlists.map((playlist) => <button className={selectedPlaylistId === playlist.id ? "library-summary active" : "library-summary"} key={playlist.id} onClick={() => openPlaylist(playlist.id)}><span className="playlist-tile"><ListMusic size={20} /></span><div><strong>{playlist.name}</strong><p>{playlist.tracks.length} {playlist.tracks.length === 1 ? "song" : "songs"}</p></div></button>)}
                <button className="library-summary create-playlist" onClick={() => setPlaylistOpen(true)}><span className="playlist-tile"><Plus size={20} /></span><div><strong>New playlist</strong><p>Build your own mix</p></div></button>
              </div>
            )}

            {selectedArtist && (
              <section className="artist-detail" aria-label={`${selectedArtist} artist page`}>
                <div className="artist-detail-hero">
                  <Image src={artworkUrl(searchArtists[0]?.cover || remoteResults[0]?.cover || current.cover)} alt="" width={180} height={180} unoptimized />
                  <div><p className="eyebrow">Artist</p><h2>{selectedArtist}</h2><p>{remoteResults.length} songs available in Luma</p><Button onClick={() => remoteResults[0] && selectTrack(remoteResults[0])}><Play fill="currentColor" /> Play</Button></div>
                </div>
                {searchAlbums.length > 0 && <div className="artist-release-block"><div className="section-heading"><div><p className="eyebrow">Discography</p><h2>Albums & releases</h2></div></div><div className="release-grid">{searchAlbums.map((album) => <button className="catalog-card" key={album.id} onClick={() => openAlbum(album)}><span className="catalog-cover"><Image src={artworkUrl(album.cover)} alt="" width={220} height={220} unoptimized /><i><ChevronRight /></i></span><strong>{album.title}</strong><small>{album.artist || selectedArtist}</small><em>Album</em></button>)}</div></div>}
                <div className="artist-release-block"><div className="section-heading"><div><p className="eyebrow">Popular</p><h2>Songs</h2></div></div><div className="track-list">{remoteResults.slice(0, 12).map((track, index) => <button className="track-row" key={track.videoId} onClick={() => selectTrack(track)}><span className="track-number">{String(index + 1).padStart(2, "0")}</span><Image src={artworkUrl(track.cover)} alt="" width={52} height={52} unoptimized /><span className="track-title"><strong>{track.title}</strong><small>{track.artist}</small></span><span className="track-album">{track.album}</span><span className="track-duration">{track.duration}</span><Play size={16} /></button>)}</div></div>
              </section>
            )}

            {selectedAlbum && (
              <section className="album-detail" aria-label={`${selectedAlbum.title} album page`}>
                <div className="album-detail-hero">
                  <Image src={artworkUrl(albumRelease?.cover || selectedAlbum.cover)} alt="" width={220} height={220} unoptimized />
                  <div><p className="eyebrow">Album{albumRelease?.year ? ` · ${albumRelease.year}` : ""}</p><h2>{albumRelease?.title || selectedAlbum.title}</h2><button className="detail-artist-link" onClick={() => openArtist(albumRelease?.artist || selectedAlbum.artist)}>{albumRelease?.artist || selectedAlbum.artist}</button><p>{albumRelease?.tracks.length || 0} songs</p><Button onClick={() => albumRelease?.tracks[0] && selectTrack(albumRelease.tracks[0])}><Play fill="currentColor" /> Play album</Button></div>
                </div>
                <div className="album-track-list track-list">
                  {albumLoading && <div className="suggestion-loading">Loading album…</div>}
                  {!albumLoading && albumRelease?.tracks.map((track, index) => <button className="track-row" key={track.videoId} onClick={() => selectTrack(track)}><span className="track-number">{String(index + 1).padStart(2, "0")}</span><Image src={artworkUrl(albumRelease.cover)} alt="" width={52} height={52} unoptimized /><span className="track-title"><strong>{track.title}</strong><small>{track.artist}</small></span><span className="track-album">{albumRelease.title}</span><span className="track-duration">{track.duration}</span><Play size={16} /></button>)}
                </div>
              </section>
            )}

            {!query && activeNav === "Local Files" && (
              <section className="local-import">
                <FileAudio size={28} />
                <div><strong>Play music stored on this device</strong><p>MP3, M4A, WAV, FLAC and other browser-supported audio. Nothing is uploaded.</p></div>
                <label><input type="file" accept="audio/*" multiple onChange={(event) => importLocalFiles(event.target.files)} /><span><Plus size={16} /> Add local music</span></label>
              </section>
            )}

            {!query && activeNav === "Albums" && (
              <section className="section-block collection-view album-collection">
                <div className="section-heading collection-heading"><div><h2>Albums for you</h2><p>A living shelf built from artists and songs you return to.</p></div><span className="collection-count">{albumGroups.length} releases</span></div>
                {albumGroups[0] && <button className="album-feature" onClick={() => openTrackAlbum(albumGroups[0])}>
                  <Image src={artworkUrl(albumGroups[0].cover)} alt={`${albumGroups[0].album} cover`} width={360} height={360} unoptimized />
                  <span className="album-feature-copy"><small>FEATURED FROM YOUR LISTENING</small><strong>{albumGroups[0].album || albumGroups[0].title}</strong><em>{albumGroups[0].artist}</em><span>{albumGroups[0].reason || `Because ${albumGroups[0].artist} fits your recent rotation.`}</span><b><Play size={16} fill="currentColor" /> Open album</b></span>
                  <span className="album-feature-number">01</span>
                </button>}
                <div className="album-library-grid">
                  {albumGroups.slice(1, 17).map((track, index) => <button className="album-library-card" key={`${track.album}-${track.artist}`} onClick={() => openTrackAlbum(track)}><span className="catalog-cover"><Image src={artworkUrl(track.cover)} alt={`${track.album} cover`} width={260} height={260} unoptimized /><i><ChevronRight size={18} /></i><small>{String(index + 2).padStart(2, "0")}</small></span><strong>{track.album || track.title}</strong><span>{track.artist}</span><em>Album · For you</em></button>)}
                </div>
              </section>
            )}

            {!query && activeNav === "Artists" && (
              <section className="section-block collection-view">
                <div className="section-heading"><div><p className="eyebrow">Based on your listening</p><h2>Artists to explore</h2></div></div>
                <div className="artist-grid">
                  {popularArtists.map((track) => <button key={track.artist} className="artist-bubble" onClick={() => openArtist(track.artist)}><Image src={artworkUrl(track.cover)} alt="" width={150} height={150} unoptimized /><strong>{track.artist}</strong><span>View songs</span></button>)}
                </div>
              </section>
            )}

            {!query && activeNav === "Radio" && (
              <section className="section-block collection-view">
                <div className="section-heading"><div><p className="eyebrow">Built from your recent listening</p><h2>Radio stations for you</h2></div><span className="section-note">Each station builds a fresh related queue</span></div>
                <div className="radio-grid">
                  {radioStations.map((station, index) => <button key={`${station.artist}-${station.videoId}`} className="radio-card" onClick={() => void startRadio(station)}><span className="radio-art"><Image src={artworkUrl(station.cover)} alt="" width={180} height={180} unoptimized /><Radio /></span><span><small>STATION {String(index + 1).padStart(2, "0")}</small><strong>{station.artist} Radio</strong><em>Starting with {station.title}, then closely related music</em></span></button>)}
                </div>
              </section>
            )}

            {!selectedArtist && !selectedAlbum && (query || !["Albums", "Artists", "Radio"].includes(activeNav)) && <section className={`section-block recommendations-section${!query && activeNav === "Songs" ? " songs-recommendations" : ""}`}>
              {(query || activeNav !== "Recently Played") && <div className="section-heading recommendation-heading"><div><h2>{query ? "Songs" : activeNav === "Library" || activeNav === "Favorite Songs" ? selectedPlaylist?.name || "Favorite songs" : activeNav === "Local Files" ? "Local songs" : activeNav === "Songs" ? "Your rotation" : "Picked for you"}</h2><p>{query ? "Only music releases matching your search." : activeNav === "Library" || activeNav === "Favorite Songs" ? "The music you chose to keep close." : activeNav === "Local Files" ? "Private tracks stored on this device." : activeNav === "Songs" ? "A continuous collection built around what you actually return to." : recommendations.length ? "A growing mix shaped by what you actually play." : "Play a few songs and Luma will learn your taste."}</p></div>{!query && activeNav === "Browse" && <span className="recommendation-status">{moreRecommendationsLoading ? "Finding more…" : `${results.length} songs in your mix`}</span>}</div>}
              {!query && activeNav === "Browse" && <div className="recommendation-context"><span><Sparkles size={14} /> Personal mix</span><span>Based on {tasteSeeds.slice(0, 3).join(", ") || current.artist}</span><span>{results.length} tracks · updates while you listen</span></div>}
              <div className={!query && activeNav === "Browse" ? "carousel-frame recommendation-frame" : undefined}>
              {!query && activeNav === "Browse" && <button className="carousel-arrow previous" onClick={() => scrollPicked(-1)} disabled={!pickedScroll.canPrev} aria-label="Previous recommendations"><ChevronLeft /></button>}
              <div ref={!query && activeNav === "Browse" ? pickedCarouselRef : undefined} className={query ? "album-grid search-grid" : activeNav === "Browse" ? "album-carousel" : "album-grid songs-grid"} onScroll={(event) => { if (query || activeNav !== "Browse") return; const element = event.currentTarget; setPickedScroll(readCarouselPosition(element)); if (element.scrollWidth - element.scrollLeft - element.clientWidth < element.clientWidth) void loadMoreRecommendations(); }}>
                {results.slice(0, query ? 18 : ["Browse", "Songs"].includes(activeNav) ? 60 : 30).map((track) => (
                  <article className={current.videoId === track.videoId ? `album-card selected${playing ? " is-playing" : ""}` : "album-card"} key={track.id}>
                    <button className="cover-button" onMouseEnter={() => warmTrack(track)} onFocus={() => warmTrack(track)} onClick={() => selectTrack(track)} aria-label={`Play ${track.title} by ${track.artist}`}>
                      <Image src={artworkUrl(track.cover)} alt="" width={360} height={360} unoptimized />
                      <span className="card-play"><span className="transport-icon" key={current.videoId === track.videoId && playing ? "pause" : "play"}>{current.videoId === track.videoId && playing ? <Pause fill="currentColor" /> : <Play fill="currentColor" />}</span></span>
                      <span className="card-index">♪</span>
                    </button>
                    <div className="card-meta">
                      <div><h3>{track.title}</h3><p>{track.artist}</p>{track.reason && <small className="recommendation-reason">{track.reason}</small>}</div>
                      <div className="card-actions">
                        <button className={liked.includes(track.id) ? "liked" : ""} onClick={() => toggleLike(track.id)} aria-label={liked.includes(track.id) ? "Remove from liked songs" : "Add to liked songs"}><Heart size={17} fill={liked.includes(track.id) ? "currentColor" : "none"} /></button>
                        <Popover>
                          <PopoverTrigger asChild><button aria-label={`More options for ${track.title}`}><MoreHorizontal size={17} /></button></PopoverTrigger>
                          <PopoverContent align="end" className="playlist-menu track-menu">
                            <strong>Play and save</strong>
                            <button onClick={() => playNext(track)}><span>Play next</span><small>Next</small></button>
                            <button onClick={() => addToQueue(track)}><span>Add to queue</span><small>{upNext.some((item) => item.videoId === track.videoId) ? "Queued" : "Last"}</small></button>
                            <div className="menu-divider" />
                            <strong>Save to playlist</strong>
                            {playlists.map((playlist) => { const included = playlist.tracks.some((item) => item.videoId === track.videoId); return <button key={playlist.id} onClick={() => togglePlaylistTrack(playlist.id, track)}><span>{playlist.name}</span><small>{included ? "Added" : `${playlist.tracks.length} songs`}</small></button>; })}
                            {playlists.length === 0 && <p>Create your first playlist to save this song.</p>}
                            <Button size="sm" onClick={() => setPlaylistOpen(true)}><Plus /> New playlist</Button>
                          </PopoverContent>
                        </Popover>
                      </div>
                    </div>
                  </article>
                ))}
              </div>
              {!query && activeNav === "Browse" && <button className="carousel-arrow next" onClick={() => scrollPicked(1)} disabled={!pickedScroll.canNext} aria-label="More recommendations"><ChevronRight /></button>}
              </div>
              {!query && activeNav === "Browse" && <div className="carousel-footer recommendation-footer"><span className="carousel-progress" aria-hidden="true"><i style={{ "--carousel-progress": pickedScroll.progress } as React.CSSProperties} /></span><span>More music is added as you explore</span></div>}
              {searching && <div className="empty-state"><Search /><h3>Finding songs…</h3><p>Filtering out interviews, reactions and unrelated videos.</p></div>}
              {!searching && results.length === 0 && <div className="empty-state">{(activeNav === "Library" || activeNav === "Favorite Songs") && !query ? <Heart /> : activeNav === "Local Files" ? <FileAudio /> : activeNav === "Recently Played" ? <Clock3 /> : <Search />}<h3>{searchError ? "Local audio service unavailable" : activeNav === "Local Files" ? "No local music yet" : activeNav === "Recently Played" ? "No listening history yet" : (activeNav === "Library" || activeNav === "Favorite Songs") && !query ? selectedPlaylist ? "This playlist is empty" : "Your favorite songs are empty" : "No songs found"}</h3><p>{searchError || (activeNav === "Local Files" ? "Add audio files from this device to play them in Luma." : activeNav === "Recently Played" ? "Play something and it will stay here for the next visit." : (activeNav === "Library" || activeNav === "Favorite Songs") && !query ? selectedPlaylist ? "Use the playlist button on any song to add it here." : "Like a song and it will appear here." : "Try another song or artist.")}</p><Button onClick={() => (activeNav === "Library" || activeNav === "Favorite Songs" || activeNav === "Recently Played") && !query ? navigate("Browse") : setQuery("")}>{(activeNav === "Library" || activeNav === "Favorite Songs" || activeNav === "Recently Played") && !query ? "Explore music" : "Clear search"}</Button></div>}
            </section>}

            {!query && activeNav === "Browse" && !detailOpen && (
              <section className="genre-browser" aria-label="Moods and genres">
                <div className="genre-browser-copy"><h2>Moods & genres</h2><p>Choose a lane, then keep exploring without opening another page.</p></div>
                {catalogLoading && <div className="catalog-loading"><span /><span /><span /><span /></div>}
                {!catalogLoading && catalogSections.length > 0 && <>
                  <div className="genre-tabs" role="tablist" aria-label="Music styles">
                    {catalogSections.map((section, index) => <button role="tab" aria-selected={selectedCatalogSection?.id === section.id} className={selectedCatalogSection?.id === section.id ? "active" : ""} data-tone={index % 6} key={section.id} onClick={() => setActiveCatalogId(section.id)}><span>{section.title}</span><small>{section.tracks.length} tracks</small></button>)}
                    {["Focus", "Feel good", "Workout", "Late night"].map((mood, index) => <button role="tab" aria-selected="false" data-tone={(catalogSections.length + index) % 6} key={mood} onClick={() => { setQuery(mood); setSearchFocused(true); }}><span>{mood}</span><small>Search mood</small></button>)}
                  </div>
                  {selectedCatalogSection && <div className="genre-selection" role="tabpanel">
                    <div className="genre-selection-heading"><div><h3>{selectedCatalogSection.title}</h3><p>{selectedCatalogSection.subtitle}</p></div><button disabled={!selectedCatalogSection.tracks[0]} onClick={() => { const seed = selectedCatalogSection.tracks[0]; if (seed) void startRadio(seed); }}><Radio size={16} /> Start radio</button></div>
                    <div className="catalog-carousel">
                      {selectedCatalogSection.tracks.map((track) => <button className="catalog-card" key={`${selectedCatalogSection.id}-${track.videoId}`} onMouseEnter={() => warmTrack(track)} onFocus={() => warmTrack(track)} onClick={() => selectTrack(track)}>
                        <span className="catalog-cover"><Image src={artworkUrl(track.cover)} alt="" width={220} height={220} unoptimized /><i><Play size={18} fill="currentColor" /></i></span>
                        <strong>{track.title}</strong><small>{track.artist}</small><em>{track.album}</em>
                      </button>)}
                    </div>
                  </div>}
                </>}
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
                    <button className={current.videoId === track.videoId ? "track-row active" : "track-row"} key={track.id} onMouseEnter={() => warmTrack(track)} onFocus={() => warmTrack(track)} onClick={() => selectTrack(track)}>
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

        <audio
          ref={audioRef}
          preload="auto"
          onLoadedMetadata={(event) => setDurationSeconds(Number.isFinite(event.currentTarget.duration) ? event.currentTarget.duration : 0)}
          onTimeUpdate={(event) => setProgress(event.currentTarget.currentTime)}
          onPlay={() => { playingRef.current = true; setPlaying(true); setPlayerRecovery(false); setPlayerError(false); }}
          onPause={() => { playingRef.current = false; setPlaying(false); }}
          onEnded={() => repeatEnabled ? selectTrack(currentRef.current) : stepTrack(1)}
          onError={() => void recoverPlayback()}
        />

        <footer className="player">
          <div className="now-playing">
            <button className={playing ? "player-track-open is-playing" : "player-track-open"} onClick={openNowPlaying} aria-label={`Open ${current.title}`}><Image key={current.videoId} className="track-art-motion" src={artworkUrl(current.cover)} alt={`${current.title} thumbnail`} width={58} height={58} unoptimized /></button>
            <button className="player-track-copy" onClick={openNowPlaying}><strong>{current.title}</strong><span>{current.artist}</span>{playerRecovery && <small>Retrying the same recording…</small>}{playerError && <small>This recording is temporarily unavailable</small>}</button>
            <button className={liked.includes(current.id) ? "liked" : ""} onClick={() => toggleLike(current.id)} aria-label="Like current track"><Heart size={18} fill={liked.includes(current.id) ? "currentColor" : "none"} /></button>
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
            <div className="timeline"><span>{formatTime(progress)}</span><Slider value={[Math.min(progress, timelineDuration)]} max={timelineDuration} onValueChange={(value) => setProgress(value[0])} onValueCommit={(value) => { if (audioRef.current) audioRef.current.currentTime = value[0]; }} aria-label="Track progress" /><span>{formatTime(timelineDuration)}</span></div>
          </div>

          <div className="player-extras"><span className={backendReady ? "service-dot online" : "service-dot"} title={backendReady ? "Audio ready" : "Audio offline"} /><Volume2 size={18} /><Slider value={[volume]} onValueChange={(value) => setVolume(value[0])} aria-label="Volume" /><button className="queue-pill" onClick={() => setQueueOpen(true)}><ListMusic size={15} /> Queue{upNext.length > 0 && <b>{upNext.length}</b>}</button></div>
        </footer>

        <nav className="mobile-nav" aria-label="Mobile navigation">
          {[navItems[0], navItems[1], myMusicItems[1]].map(({ label, icon: Icon }) => <button key={label} onClick={() => navigate(label)} className={activeNav === label ? "active" : ""}><Icon size={20} /><span>{label}</span></button>)}
        </nav>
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
              <div className="queue-section-heading autoplay-heading"><div><span>Autoplay</span><small>Based on what you are listening to</small></div><Sparkles size={17} /></div>
              <div className="autoplay-list">
                {autoplayTracks.map((track) => <article className="autoplay-row" key={track.videoId}><button onClick={() => selectTrack(track)}><Image src={artworkUrl(track.cover)} alt="" width={44} height={44} unoptimized /><span><strong>{track.title}</strong><small>{track.artist}</small></span></button><button onClick={() => addToQueue(track)} aria-label={`Add ${track.title} to queue`}><Plus /></button></article>)}
              </div>
            </div>
          </SheetContent>
        </Sheet>
        <Dialog open={profileOpen} onOpenChange={setProfileOpen}>
          <DialogContent className="profile-dialog profile-dialog-redesigned" style={{ "--profile-accent": profileAccent } as React.CSSProperties}>
            <div className="profile-layout">
              <section className="profile-identity">
                <div className="profile-identity-art"><Image src={artworkUrl(current.cover)} alt="" width={240} height={240} unoptimized /><span>{viewerInitials}</span></div>
                <div className="profile-identity-copy"><small>Listening as</small><h2>{viewerName}</h2><p>{topArtist}{tasteSeeds[1] ? `, ${tasteSeeds[1]}` : ""} and more shape your home.</p></div>
                <div className="profile-stats-line"><span><strong>{likedTracks.length}</strong> liked</span><i /><span><strong>{listeningHistory.length}</strong> played</span></div>
              </section>
              <section className="profile-editor">
                <DialogHeader>
                  <DialogTitle>Your listening identity</DialogTitle>
                  <DialogDescription>{viewer?.email || "Stored privately on this device"}</DialogDescription>
                </DialogHeader>
                <label className="profile-name-field"><span>Display name</span><input value={profileDraft} maxLength={60} onChange={(event) => setProfileDraft(event.target.value)} placeholder="How should Luma call you?" /></label>
                <div className="profile-accent-field"><span>Profile color</span><div>{profileColors.map((color) => <button key={color} style={{ backgroundColor: color }} className={profileAccent === color ? "active" : ""} onClick={() => setProfileAccent(color)} aria-pressed={profileAccent === color} aria-label={`Use ${color} as profile color`}>{profileAccent === color && <Check size={15} />}</button>)}</div></div>
                <div className="profile-taste"><span>Your sound</span><div>{tasteSeeds.slice(0, 4).map((artist) => <button key={artist} onClick={() => { openArtist(artist); setProfileOpen(false); }}>{artist}</button>)}</div></div>
                <div className="profile-status"><span className={backendReady ? "service-dot online" : "service-dot"} />{backendReady ? "Local audio service connected" : "Local audio service offline"}</div>
                <div className="profile-actions"><Button onClick={() => { setProfileName(profileDraft.trim().slice(0, 60)); setProfileOpen(false); }}>Save changes</Button><Button variant="secondary" onClick={() => { navigate("Favorite Songs"); setProfileOpen(false); }}>Open library</Button>{viewer && <a href="/signout-with-chatgpt?return_to=/" target="_top">Sign out</a>}</div>
              </section>
            </div>
          </DialogContent>
        </Dialog>
        <Dialog open={playlistOpen} onOpenChange={setPlaylistOpen}>
          <DialogContent className="playlist-dialog">
            <DialogHeader><div className="playlist-dialog-icon"><ListMusic /></div><DialogTitle>Create a playlist</DialogTitle><DialogDescription>Give your mix a name. You can add any song from its menu.</DialogDescription></DialogHeader>
            <label className="profile-name-field"><span>Playlist name</span><input value={playlistName} maxLength={60} onChange={(event) => setPlaylistName(event.target.value)} onKeyDown={(event) => { if (event.key === "Enter") createPlaylist(); }} placeholder="Late night drive" autoFocus /></label>
            <div className="profile-actions"><Button variant="secondary" onClick={() => setPlaylistOpen(false)}>Cancel</Button><Button onClick={createPlaylist} disabled={!playlistName.trim()}><Plus /> Create playlist</Button></div>
          </DialogContent>
        </Dialog>
        {installHint && <div className="install-hint" role="status">On Android, open your browser menu and choose <strong>Add to Home screen</strong>.</div>}
      </div>
    </TooltipProvider>
  );
}
