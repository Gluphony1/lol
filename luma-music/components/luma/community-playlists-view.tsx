"use client";

import Image from "next/image";
import { useEffect, useMemo, useState } from "react";
import { ArrowLeft, Globe, ListMusic, Play, Plus, Search } from "lucide-react";
import { fetchPublicPlaylist, fetchPublicPlaylists } from "@/features/music/data/public-playlists";
import type { PublicPlaylist, PublicPlaylistSummary, Track } from "@/features/music/domain/models";

type CommunityPlaylistsViewProps = {
  refreshKey: number;
  onPlay: (playlist: PublicPlaylist, index: number) => void;
  onAddToLibrary: (playlist: PublicPlaylist) => void;
};

export function CommunityPlaylistsView({ refreshKey, onPlay, onAddToLibrary }: CommunityPlaylistsViewProps) {
  const [playlists, setPlaylists] = useState<PublicPlaylistSummary[]>([]);
  const [selected, setSelected] = useState<PublicPlaylist | null>(null);
  const [query, setQuery] = useState("");
  const [loading, setLoading] = useState(true);
  const [detailLoading, setDetailLoading] = useState(false);
  const [error, setError] = useState("");

  useEffect(() => {
    const controller = new AbortController();
    void fetchPublicPlaylists(controller.signal).then((items) => {
      if (!controller.signal.aborted) {
        setPlaylists(items);
        setError("");
      }
    }).catch((cause: unknown) => {
      if (!controller.signal.aborted) setError(cause instanceof Error ? cause.message : "Could not load community playlists.");
    }).finally(() => {
      if (!controller.signal.aborted) setLoading(false);
    });
    return () => controller.abort();
  }, [refreshKey]);

  const visiblePlaylists = useMemo(() => {
    const term = query.trim().toLocaleLowerCase();
    if (!term) return playlists;
    return playlists.filter((playlist) => (playlist.name + " " + playlist.description + " " + playlist.ownerName).toLocaleLowerCase().includes(term));
  }, [playlists, query]);

  const openPlaylist = async (playlist: PublicPlaylistSummary) => {
    setDetailLoading(true);
    setError("");
    try {
      setSelected(await fetchPublicPlaylist(playlist.id));
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "This playlist could not be opened.");
    } finally {
      setDetailLoading(false);
    }
  };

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
          <p>{selected ? selected.description || (selected.trackCount + " songs · shared by " + selected.ownerName) : "Public mixes made by people listening on Luma."}</p>
        </div>
        {selected && (
          <div className="community-playlist-actions">
            <button type="button" onClick={() => setSelected(null)}><ArrowLeft size={15} /> All playlists</button>
            <button type="button" onClick={() => onAddToLibrary(selected)}><Plus size={15} /> Add to my library</button>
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
              {track.cover ? <Image src={track.cover} alt="" width={44} height={44} unoptimized /> : selected.coverUrl ? <Image src={selected.coverUrl} alt="" width={44} height={44} unoptimized /> : <span className="community-playlist-track-placeholder"><ListMusic size={17} /></span>}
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
                    <span className="community-playlist-cover">{playlist.coverUrl ? <Image src={playlist.coverUrl} alt="" width={60} height={60} unoptimized /> : <ListMusic size={20} />}</span>
                    <span className="community-playlist-copy"><strong>{playlist.name}</strong><small>{playlist.description || (playlist.trackCount + " songs")}</small><em>{playlist.ownerName} · {playlist.trackCount} {playlist.trackCount === 1 ? "song" : "songs"}</em></span>
                    <Globe size={15} aria-label="Public playlist" />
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
