"use client";

import { useEffect, useMemo, useState } from "react";
import { ArrowLeft, ChevronRight, Globe, ListMusic, Play, Plus, Search, Share2 } from "lucide-react";
import { fetchPublicPlaylist, fetchPublicPlaylists, getCachedPublicPlaylists } from "@/features/music/data/public-playlists";
import type { PublicPlaylist, PublicPlaylistSummary, Track } from "@/features/music/domain/models";
import { ListenerAvatar } from "@/components/luma/listener-avatar";
import { TrackArtwork } from "@/components/luma/track-artwork";

type CommunityPlaylistsViewProps = {
  refreshKey: number;
  playlistId: string | null;
  onPlay: (playlist: PublicPlaylist, index: number) => void;
  onAddToLibrary: (playlist: PublicPlaylist) => void;
  onPlaylistChange: (playlistId: string | null) => void;
  onShare: (playlist: PublicPlaylist) => void;
  onOpenProfile: (profileId: string) => void;
};

export function CommunityPlaylistsView({ refreshKey, playlistId, onPlay, onAddToLibrary, onPlaylistChange, onShare, onOpenProfile }: CommunityPlaylistsViewProps) {
  const [playlists, setPlaylists] = useState<PublicPlaylistSummary[]>(() => getCachedPublicPlaylists() || []);
  const [selected, setSelected] = useState<PublicPlaylist | null>(null);
  const [query, setQuery] = useState("");
  const [loading, setLoading] = useState(() => getCachedPublicPlaylists() === null);
  const [detailLoading, setDetailLoading] = useState(Boolean(playlistId));
  const [error, setError] = useState("");

  useEffect(() => {
    const cached = getCachedPublicPlaylists();
    if (cached) {
      setPlaylists(cached);
      setLoading(false);
    } else {
      setLoading(true);
    }
    const controller = new AbortController();
    void fetchPublicPlaylists(controller.signal).then((items) => {
      if (!controller.signal.aborted) {
        setPlaylists(items);
        setError("");
      }
    }).catch((cause: unknown) => {
      if (!controller.signal.aborted && !cached) setError(cause instanceof Error ? cause.message : "Could not load community playlists.");
    }).finally(() => {
      if (!controller.signal.aborted) setLoading(false);
    });
    return () => controller.abort();
  }, [refreshKey]);

  useEffect(() => {
    if (!playlistId) return;
    let active = true;
    const controller = new AbortController();
    setSelected(null);
    setDetailLoading(true);
    void fetchPublicPlaylist(playlistId, controller.signal).then((playlist) => {
      if (active) setSelected(playlist);
    }).catch((cause: unknown) => {
      if (active && !controller.signal.aborted) setError(cause instanceof Error ? cause.message : "This playlist could not be opened.");
    }).finally(() => {
      if (active) setDetailLoading(false);
    });
    return () => { active = false; controller.abort(); };
  }, [playlistId]);

  const visiblePlaylists = useMemo(() => {
    const term = query.trim().toLocaleLowerCase();
    if (!term) return playlists;
    return playlists.filter((playlist) => (playlist.name + " " + playlist.description + " " + playlist.ownerName).toLocaleLowerCase().includes(term));
  }, [playlists, query]);

  const openPlaylist = (playlist: PublicPlaylistSummary) => onPlaylistChange(playlist.id);

  const playTrack = (playlist: PublicPlaylist, track: Track) => {
    const index = playlist.tracks.findIndex((item) => item.videoId === track.videoId);
    if (index >= 0) onPlay(playlist, index);
  };

  return (
    <section className="community-playlists" aria-label="Community playlists">
      <div className="community-playlists-heading">
        <div>
          <p className="eyebrow">Shared by listeners</p>
          <h2>{selected ? selected.name : "Community playlists"}</h2>
          <p>{selected ? selected.description || (selected.trackCount + " songs") : "Public mixes made by people listening on Luma."}</p>
        </div>
        {selected && (
          <div className="community-playlist-actions">
            <button type="button" onClick={() => onPlaylistChange(null)}><ArrowLeft size={15} /> All playlists</button>
            <button type="button" className="community-playlist-author" onClick={() => selected.ownerProfileId && onOpenProfile(selected.ownerProfileId)} disabled={!selected.ownerProfileId} aria-label={`View ${selected.ownerName}'s profile`}>
              <ListenerAvatar src={selected.ownerAvatarUrl} name={selected.ownerName} size={24} />{selected.ownerName}<ChevronRight size={13} />
            </button>
            <button type="button" onClick={() => onAddToLibrary(selected)}><Plus size={15} /> Add to my library</button>
            <button type="button" onClick={() => onShare(selected)}><Share2 size={15} /> Share playlist</button>
            <button type="button" onClick={() => onPlay(selected, 0)} disabled={!selected.tracks.length}><Play size={15} fill="currentColor" /> Play</button>
          </div>
        )}
      </div>

      {!selected && <label className="community-playlist-search"><Search size={16} /><input value={query} onChange={(event) => setQuery(event.target.value)} placeholder="Search public playlists" aria-label="Search public playlists" /></label>}
      {loading && <div className="community-playlist-status" role="status">Loading public playlists…</div>}
      {detailLoading && <div className="community-playlist-status" role="status">Opening playlist…</div>}
      {error && <div className="community-playlist-status is-error" role="alert">{error}</div>}

      {selected ? (
        <div className="community-playlist-track-list" role="list" aria-label={selected.name + " songs"}>
          {selected.tracks.map((track, index) => (
            <article className="community-playlist-track" key={track.videoId + "-" + index} role="listitem">
              <span className="community-playlist-track-number">{String(index + 1).padStart(2, "0")}</span>
              {track.cover || selected.coverUrl ? <TrackArtwork className="h-11 w-11 shrink-0 rounded-md object-cover" cover={track.cover || selected.coverUrl} videoId={track.videoId} alt="" width={44} height={44} /> : <span className="community-playlist-track-placeholder"><ListMusic size={17} /></span>}
              <button type="button" className="community-playlist-track-copy" onClick={() => playTrack(selected, track)}>
                <strong>{track.title}</strong><small>{track.artist}{track.album ? " · " + track.album : ""}</small>
              </button>
              <span className="community-playlist-track-duration">{track.duration}</span>
              <button type="button" className="community-playlist-track-play" aria-label={"Play " + track.title} onClick={() => playTrack(selected, track)}><Play size={16} fill="currentColor" /></button>
            </article>
          ))}
        </div>
      ) : (
        <>
          {!loading && !error && visiblePlaylists.length > 0 && (
            <div className="community-playlist-list" role="list" aria-label="Public playlists">
              {visiblePlaylists.map((playlist) => (
                <article className="community-playlist-row" key={playlist.id} role="listitem">
                  <button type="button" className="community-playlist-open" onClick={() => void openPlaylist(playlist)}>
                    <span className="community-playlist-cover">{playlist.coverUrl ? <TrackArtwork className="h-full w-full rounded-md object-cover" cover={playlist.coverUrl} alt="" width={60} height={60} /> : <ListMusic size={20} />}</span>
                    <span className="community-playlist-copy"><strong>{playlist.name}</strong><small>{playlist.description || (playlist.trackCount + " songs")}</small></span>
                    <Globe size={15} aria-label="Public playlist" />
                  </button>
                  <button type="button" className="community-playlist-owner" onClick={() => playlist.ownerProfileId && onOpenProfile(playlist.ownerProfileId)} disabled={!playlist.ownerProfileId} aria-label={`View ${playlist.ownerName}'s profile`}>
                    <ListenerAvatar src={playlist.ownerAvatarUrl} name={playlist.ownerName} size={24} /><strong>{playlist.ownerName}</strong>
                  </button>
                  <button type="button" className="community-playlist-row-action" aria-label={"Open " + playlist.name} onClick={() => void openPlaylist(playlist)}>Open</button>
                </article>
              ))}
            </div>
          )}
          {!loading && !error && visiblePlaylists.length === 0 && (
            <div className="community-playlist-empty"><Globe size={20} /><strong>{query ? "No playlists match that search" : "No public playlists yet"}</strong><p>{query ? "Try another name, description, or listener." : "When a listener publishes a playlist, it will appear here."}</p></div>
          )}
        </>
      )}
    </section>
  );
}
