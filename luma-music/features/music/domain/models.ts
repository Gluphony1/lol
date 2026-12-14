export type Track = {
  id: string;
  title: string;
  artist: string;
  album: string;
  albumId?: string;
  cover: string;
  color: string;
  duration: string;
  durationSeconds?: number;
  videoId: string;
  bpm?: number;
  bpmEstimated?: boolean;
  rootMidi?: number;
  genre?: string;
  year?: number;
  reason?: string;
  localUrl?: string;
};

export type ListeningRecord = { track: Track; plays: number; lastPlayed: number; playsByDevice?: Record<string, number> };

export type Playlist = {
  id: string;
  name: string;
  description?: string;
  coverUrl?: string;
  tracks: Track[];
  trackMembership?: Record<string, { present: boolean; updatedAt: number }>;
  detailsUpdatedAt?: number;
  orderUpdatedAt?: number;
  createdAt: number;
  published?: boolean;
};

export type PublicPlaylistSummary = {
  id: string;
  name: string;
  description: string;
  coverUrl: string;
  ownerName: string;
  ownerAvatarUrl: string;
  ownerProfileId: string;
  trackCount: number;
  publishedAt: number;
};

export type PublicPlaylist = PublicPlaylistSummary & { tracks: Track[] };

export type PublicListenerProfile = {
  id: string;
  displayName: string;
  avatarUrl: string;
  profileAccent: string;
  sharesListeningStats: boolean;
  publicPlaylists: PublicPlaylistSummary[];
  topSongs: { videoId: string; title: string; artist: string; album: string; cover: string; duration: string; plays: number }[];
  topArtists: { name: string; cover: string; plays: number }[];
  topAlbums: { name: string; artist: string; cover: string; plays: number }[];
};

export type LyricLine = { start: number | null; duration: number; text: string };

export type ApiTrack = {
  videoId: string;
  title: string;
  artist: string;
  album: string;
  albumId?: string;
  cover: string;
  durationSeconds: number;
  bpm?: number | null;
  rootMidi?: number | null;
  genre?: string | null;
  year?: number | null;
  reason?: string | null;
};

export type SearchEntity = { type: "artist" | "album"; id: string; title: string; artist: string; cover: string; year?: string; subtitle?: string };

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
  removedLikedIds?: string[];
  likedChanges?: Record<string, { liked: boolean; updatedAt: number }>;
  current?: Track;
  volume?: number;
  listeningHistory?: ListeningRecord[];
  playbackHistory?: Track[];
  historyCursor?: number;
  playlists?: Playlist[];
  removedPlaylistIds?: string[];
  profileName?: string;
  profileEmail?: string;
  profileAvatar?: string;
  publicProfileEnabled?: boolean;
  googleEmail?: string;
  googleName?: string;
  profileAccent?: string;
  notificationsRead?: boolean;
  upNext?: Track[];
  manualQueueVideoIds?: string[];
  queueIsLikedCollection?: boolean;
  queueIsFixedSelection?: boolean;
  queueManuallyCleared?: boolean;
  darkMode?: boolean;
};

export type InstallPromptEvent = Event & {
  prompt: () => Promise<void>;
  userChoice: Promise<{ outcome: "accepted" | "dismissed" }>;
};
