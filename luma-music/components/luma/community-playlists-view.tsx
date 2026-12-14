"use client";

import { useEffect, useMemo, useState } from "react";
import { ArrowLeft, ChevronRight, Globe, ListMusic, Play, Plus, Search, Share2 } from "lucide-react";
import { fetchPublicPlaylist, fetchPublicPlaylists, getCachedPublicPlaylists, PublicPlaylistRequestError } from "@/features/music/data/public-playlists";
import type { PublicPlaylist, PublicPlaylistSummary } from "@/features/music/domain/models";
import { ListenerAvatar } from "@/components/luma/listener-avatar";
import { TrackArtwork } from "@/components/luma/track-artwork";

type CommunityPlaylistsViewProps = {
  refreshKey: number;
  playlistId: string | null;
  online: boolean;
  query: string;
  onQueryChange: (query: string) => void;
  onPlay: (playlist: PublicPlaylist, index: number) => void;
  onAddToLibrary: (playlist: PublicPlaylist) => void;
  onPlaylistChange: (playlistId: string | null) => void;
  onShare: (playlist: PublicPlaylist) => void;
  onOpenProfile: (profileId: string) => void;
};

type PlaylistDetail = { id: string; state: "loading" | "unavailable" | "error" } | { id: string; state: "ready"; playlist: PublicPlaylist };

export function CommunityPlaylistsView({ refreshKey, playlistId, online, query, onQueryChange, onPlay, onAddToLibrary, onPlaylistChange, onShare, onOpenProfile }: CommunityPlaylistsViewProps) {
  const [playlists, setPlaylists] = useState<PublicPlaylistSummary[] | null>(getCachedPublicPlaylists);
  const [detail, setDetail] = useState<PlaylistDetail | null>(null);
  const [listError, setListError] = useState(false);
  const [retryKey, setRetryKey] = useState(0);

  const retry = () => {
    if (playlistId) setDetail({ id: playlistId, state: "loading" });
    else setListError(false);
    setRetryKey((key) => key + 1);
  };

  useEffect(() => {
    if (playlistId || !online) return;
    const controller = new AbortController();
    void fetchPublicPlaylists(controller.signal).then((items) => {
      if (!controller.signal.aborted) {
        setPlaylists(items);
        setListError(false);
      }
    }).catch(() => {
      if (!controller.signal.aborted) setListError(true);
    });
    return () => controller.abort();
  }, [online, playlistId, refreshKey, retryKey]);

  useEffect(() => {
    if (!playlistId || !online) return;
    const controller = new AbortController();
    let checking = false;
    const checkDetail = async () => {
      if (checking || controller.signal.aborted || document.visibilityState === "hidden") return;
      checking = true;
      try {
        const playlist = await fetchPublicPlaylist(playlistId, controller.signal);
        if (!controller.signal.aborted) setDetail({ id: playlistId, state: "ready", playlist });
      } catch (cause) {
        if (controller.signal.aborted) return;
        const unavailable = cause instanceof PublicPlaylistRequestError && cause.status === 404;
        if (unavailable) setPlaylists((items) => items?.filter((item) => item.id !== playlistId) ?? null);
        setDetail({ id: playlistId, state: unavailable ? "unavailable" : "error" });
      } finally {
        checking = false;
      }
    };
    const checkWhenVisible = () => { void checkDetail(); };
    checkWhenVisible();
    const timer = window.setInterval(checkWhenVisible, 30_000);
    document.addEventListener("visibilitychange", checkWhenVisible);
    return () => {
      controller.abort();
      window.clearInterval(timer);
      document.removeEventListener("visibilitychange", checkWhenVisible);
    };
  }, [online, playlistId, refreshKey, retryKey]);

  const visiblePlaylists = useMemo(() => {
    const term = query.trim().toLocaleLowerCase();
    if (!term) return playlists ?? [];
    return playlists?.filter((playlist) => (playlist.name + " " + playlist.description + " " + playlist.ownerName).toLocaleLowerCase().includes(term)) ?? [];
  }, [playlists, query]);

  const songCount = (count: number) => count === 1 ? "1 song" : count + " songs";
  const currentDetail = detail?.id === playlistId ? detail : null;
  const selected = online && currentDetail?.state === "ready" ? currentDetail.playlist : null;

  return (
    <section className="community-shelf" aria-label="Community playlists">
      {playlistId ? (
        <>
          <button type="button" className="community-control community-back" onClick={() => onPlaylistChange(null)}>
            <ArrowLeft size={16} /> All playlists
          </button>
          {!online ? (
            <p className="community-state" role="status">You’re offline. Reconnect to open this playlist.</p>
          ) : !currentDetail || currentDetail.state === "loading" ? (
            <p className="community-state" role="status">Opening playlist…</p>
          ) : currentDetail.state === "unavailable" ? (
            <p className="community-state" role="status">This playlist is no longer public or has been removed.</p>
          ) : currentDetail.state === "error" && (
            <div className="community-state" role="status">
              <p>Couldn’t open this playlist. Try again in a moment.</p>
              <button type="button" className="community-control" onClick={retry}>Try again</button>
            </div>
          )}
          {selected && (
            <>
              <header className="community-detail">
                <div className="community-art">
                  {selected.coverUrl ? <TrackArtwork cover={selected.coverUrl} alt="" width={224} height={224} /> : <ListMusic size={36} />}
                </div>
                <div className="community-detail-copy">
                  <h1 id="community-title">{selected.name}</h1>
                  <div className="community-detail-meta">
                    <button type="button" className="community-owner" onClick={() => selected.ownerProfileId && onOpenProfile(selected.ownerProfileId)} disabled={!selected.ownerProfileId} aria-label={`View ${selected.ownerName}'s profile`}>
                      <ListenerAvatar src={selected.ownerAvatarUrl} name={selected.ownerName} size={24} />
                      {selected.ownerName}
                    </button>
                    <span>{songCount(selected.trackCount)}</span>
                  </div>
                  {selected.description && <p>{selected.description}</p>}
                  <div className="community-actions">
                    <button type="button" className="community-control community-play" onClick={() => onPlay(selected, 0)} disabled={!selected.tracks.length}><Play size={16} fill="currentColor" /> Play</button>
                    <button type="button" className="community-control" onClick={() => onAddToLibrary(selected)}><Plus size={16} /> Add to library</button>
                    <button type="button" className="community-control" onClick={() => onShare(selected)}><Share2 size={15} /> Share</button>
                  </div>
                </div>
              </header>
              <section aria-labelledby="community-tracks-title">
                <h2 id="community-tracks-title" className="community-track-heading">Tracks</h2>
                {selected.tracks.length ? (
                  <ol className="community-tracks">
                    {selected.tracks.map((track, index) => (
                      <li key={track.videoId + "-" + index}>
                        <button type="button" className="community-song" onClick={() => onPlay(selected, index)} aria-label={`Play ${track.title}`}>
                          <span className="community-song-number">{String(index + 1).padStart(2, "0")}</span>
                          <span className="community-art">
                            {track.cover || selected.coverUrl ? <TrackArtwork cover={track.cover || selected.coverUrl} videoId={track.videoId} alt="" width={44} height={44} /> : <ListMusic size={17} />}
                          </span>
                          <span className="community-song-copy"><strong>{track.title}</strong><small>{track.artist}{track.album ? " · " + track.album : ""}</small></span>
                          <span className="community-song-duration">{track.duration}</span>
                          <Play size={15} fill="currentColor" aria-hidden="true" />
                        </button>
                      </li>
                    ))}
                  </ol>
                ) : <p className="community-state">There are no tracks in this playlist.</p>}
              </section>
            </>
          )}
        </>
      ) : (
        <>
          <header className="community-shelf-header">
            <h1 id="community-title">Community playlists</h1>
            <label className="community-discovery-search">
              <Search size={16} aria-hidden="true" />
              <input type="search" value={query} onChange={(event) => onQueryChange(event.target.value)} placeholder="Search playlists or listeners" aria-label="Search public playlists" />
            </label>
          </header>
          {!online ? (
            <p className="community-state" role="status">{playlists?.length ? "You’re offline. Showing playlists from your last visit." : "You’re offline. Reconnect to see public playlists."}</p>
          ) : listError ? (
            <div className="community-state" role="status">
              <p>{playlists?.length ? "Couldn’t refresh. Showing playlists from your last visit." : "Couldn’t load public playlists."}</p>
              <button type="button" className="community-control" onClick={retry}>Try again</button>
            </div>
          ) : !playlists && <p className="community-state" role="status">Loading public playlists…</p>}
          {Boolean(playlists?.length || (online && !listError && playlists)) && (
            <>
              <p className="community-shelf-count" aria-live="polite">
                {visiblePlaylists.length} {visiblePlaylists.length === 1 ? "playlist" : "playlists"}
              </p>
              {visiblePlaylists.length ? (
                <ul className="community-shelf-grid">
                  {visiblePlaylists.map((playlist) => (
                    <li key={playlist.id} className="community-shelf-card">
                      <button type="button" className="community-shelf-open" onClick={() => onPlaylistChange(playlist.id)}>
                        <span className="community-art">
                          {playlist.coverUrl ? <TrackArtwork cover={playlist.coverUrl} alt="" width={256} height={256} /> : <ListMusic size={36} />}
                          <span className="community-shelf-arrow"><ChevronRight size={19} aria-hidden="true" /></span>
                        </span>
                        <span className="community-card-copy">
                          <strong>{playlist.name}</strong>
                          <small>{songCount(playlist.trackCount)}</small>
                        </span>
                      </button>
                      {playlist.description && <p className="community-card-description">{playlist.description}</p>}
                      <button type="button" className="community-owner" onClick={() => playlist.ownerProfileId && onOpenProfile(playlist.ownerProfileId)} disabled={!playlist.ownerProfileId} aria-label={`View ${playlist.ownerName}'s profile`}>
                        <ListenerAvatar src={playlist.ownerAvatarUrl} name={playlist.ownerName} size={24} />
                        {playlist.ownerName}
                      </button>
                    </li>
                  ))}
                </ul>
              ) : (
                <div className="community-state">
                  <Globe size={20} aria-hidden="true" />
                  <p>{query.trim() ? "No playlists match your search." : "No public playlists yet."}</p>
                  {query.trim() && <button type="button" className="community-control" onClick={() => onQueryChange("")}>Clear search</button>}
                </div>
              )}
            </>
          )}
        </>
      )}
    </section>
  );
}
