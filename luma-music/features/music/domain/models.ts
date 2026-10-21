export type Track = {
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

export type ListeningRecord = { track: Track; plays: number; lastPlayed: number };

export type Playlist = {
  id: string;
  name: string;
  description?: string;
  coverUrl?: string;
  tracks: Track[];
  createdAt: number;
  published?: boolean;
};

export type PublicPlaylistSummary = {
  id: string;
  name: string;
  description: string;
  coverUrl: string;
  ownerName: string;
  trackCount: number;
  publishedAt: number;
};

export type PublicPlaylist = PublicPlaylistSummary & { tracks: Track[] };

export type LyricLine = { start: number | null; duration: number; text: string };

export type ApiTrack = {
  videoId: string;
  title: string;
  artist: string;
  album: string;
  albumId?: string;
  cover: string;
  durationSeconds: number;
  reason?: string | null;
};

export type SearchEntity = { type: "artist" | "album"; id: string; title: string; artist: string; cover: string; year?: string };

export type SearchSuggestion =
  | { kind: "track"; label: string; description: string; cover: string; track: Track }
  | { kind: "artist"; label: string; description: string; cover: string; entity: SearchEntity }
  | { kind: "album"; label: string; description: string; cover: string; entity: SearchEntity };

export type AlbumRelease = SearchEntity & { year?: string; tracks: Track[] };
export type CatalogSection = { id: string; title: string; subtitle: string; tracks: Track[] };
export type MoodCategory = { id: string; title: string; group: string };
export type Viewer = { displayName: string; email: string };

export type SavedProfile = {
  liked?: string[];
  likedTracks?: Track[];
  current?: Track;
  volume?: number;
  listeningHistory?: ListeningRecord[];
  playbackHistory?: Track[];
  historyCursor?: number;
  playlists?: Playlist[];
  profileName?: string;
  profileEmail?: string;
  profileAvatar?: string;
  googleEmail?: string;
  googleName?: string;
  profileAccent?: string;
  notificationsRead?: boolean;
  upNext?: Track[];
  darkMode?: boolean;
};

export type InstallPromptEvent = Event & {
  prompt: () => Promise<void>;
  userChoice: Promise<{ outcome: "accepted" | "dismissed" }>;
};
