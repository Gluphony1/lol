const APP_VIEWS = [
  "Browse",
  "Songs",
  "Albums",
  "Artists",
  "Radio",
  "Recently Played",
  "Favorite Songs",
  "Downloads",
  "Local Files",
  "Community playlists",
  "Listener profile",
  "Library",
  "Playlists",
  "Profile",
  "Studio",
] as const;

export type AppView = (typeof APP_VIEWS)[number];

export type AppRoute = {
  view: AppView;
  query?: string;
  albumId?: string;
  albumTitle?: string;
  albumArtist?: string;
  albumCover?: string;
  artistId?: string;
  artistName?: string;
  playlistId?: string;
  publicProfileId?: string;
  screen?: "player";
  trackId?: string;
  trackTitle?: string;
  trackArtist?: string;
  trackAlbum?: string;
  trackAlbumId?: string;
  trackCover?: string;
  songsCollection?: "for-you" | "recent" | "liked";
  lyrics?: boolean;
};

function viewSlug(view: AppView): string {
  return view.toLowerCase().replaceAll(" ", "-");
}

function parseView(value: string | null): AppView {
  if (!value) return "Browse";
  return APP_VIEWS.find((view) => viewSlug(view) === value.toLowerCase()) || "Browse";
}

export function buildAppRouteUrl(route: AppRoute): string {
  const params = new URLSearchParams({ view: viewSlug(route.view) });
  const values: Record<string, string | undefined> = {
    q: route.query,
    album: route.albumId,
    title: route.albumTitle,
    albumArtist: route.albumArtist,
    cover: route.albumCover,
    artist: route.artistName,
    artistId: route.artistId,
    playlist: route.playlistId,
    user: route.publicProfileId,
    screen: route.screen,
    track: route.trackId,
    trackTitle: route.trackTitle,
    trackArtist: route.trackArtist,
    trackAlbum: route.trackAlbum,
    trackAlbumId: route.trackAlbumId,
    trackCover: route.trackCover,
    songs: route.songsCollection && route.songsCollection !== "for-you" ? route.songsCollection : undefined,
    lyrics: route.lyrics ? "1" : undefined,
  };
  for (const [key, value] of Object.entries(values)) {
    if (value) params.set(key, value);
  }
  return `/?${params.toString()}`;
}

export function parseAppRouteUrl(search: string): AppRoute {
  const params = new URLSearchParams(search.startsWith("?") ? search.slice(1) : search);
  return {
    view: parseView(params.get("view")),
    query: params.get("q") || undefined,
    albumId: params.get("album") || undefined,
    albumTitle: params.get("title") || undefined,
    albumArtist: params.get("albumArtist") || undefined,
    albumCover: params.get("cover") || undefined,
    artistId: params.get("artistId") || undefined,
    artistName: params.get("artist") || undefined,
    playlistId: params.get("playlist") || undefined,
    publicProfileId: params.get("user") || undefined,
    screen: params.get("screen") === "player" || params.has("track") ? "player" : undefined,
    trackId: params.get("track") || undefined,
    trackTitle: params.get("trackTitle") || undefined,
    trackArtist: params.get("trackArtist") || undefined,
    trackAlbum: params.get("trackAlbum") || undefined,
    trackAlbumId: params.get("trackAlbumId") || undefined,
    trackCover: params.get("trackCover") || undefined,
    songsCollection: params.get("songs") === "recent" || params.get("songs") === "liked" ? params.get("songs") as "recent" | "liked" : "for-you",
    lyrics: params.get("lyrics") === "1",
  };
}
