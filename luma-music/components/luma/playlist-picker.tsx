"use client";

import { useMemo, useState, type ReactNode } from "react";
import { BookmarkPlus, Check, ListMusic, Plus, Search, X } from "lucide-react";
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover";
import type { Playlist, Track } from "@/features/music/domain/models";
import { TrackArtwork } from "@/components/luma/track-artwork";

type PlaylistPickerProps = {
  track: Track;
  playlists: Playlist[];
  darkMode: boolean;
  onAdd: (playlistId: string, track: Track) => boolean;
  onSaveForLater: (track: Track) => boolean;
  onCreate: (track: Track) => void;
  triggerLabel?: string;
  children: ReactNode;
};

export function PlaylistPicker({ track, playlists, darkMode, onAdd, onSaveForLater, onCreate, triggerLabel, children }: PlaylistPickerProps) {
  const [open, setOpen] = useState(false);
  const [query, setQuery] = useState("");
  const [feedback, setFeedback] = useState("");
  const listenLater = playlists.find((playlist) => playlist.id.startsWith("listen-later-"));
  const visiblePlaylists = useMemo(() => {
    const term = query.trim().toLocaleLowerCase();
    return playlists
      .filter((playlist) => !playlist.id.startsWith("listen-later-") && (!term || `${playlist.name} ${playlist.description || ""}`.toLocaleLowerCase().includes(term)))
      .sort((left, right) => (right.createdAt || 0) - (left.createdAt || 0));
  }, [playlists, query]);

  const closeForCreate = () => {
    setOpen(false);
    onCreate(track);
  };

  return (
    <Popover open={open} onOpenChange={(nextOpen) => {
      setOpen(nextOpen);
      setFeedback("");
      if (!nextOpen) setQuery("");
    }}>
      <PopoverTrigger asChild>{children}</PopoverTrigger>
      <PopoverContent align="end" side="bottom" collisionPadding={12} className={`now-playing-save-menu playlist-picker-menu${darkMode ? " is-dark" : ""}`}>
        <div className="playlist-save-heading">
          {track.cover ? <TrackArtwork className="h-[42px] w-[42px] shrink-0 rounded-md object-cover" cover={track.cover} videoId={track.videoId} alt="" width={42} height={42} /> : <span className="playlist-save-art"><ListMusic size={17} /></span>}
          <span><strong>{triggerLabel || "Save song"}</strong><small>{track.title} · {track.artist}</small></span>
        </div>
        <button type="button" className="playlist-save-option" onClick={() => setFeedback(onSaveForLater(track) ? "Saved to Listen later." : "This song is already in Listen later.")}>
          <span className="playlist-save-art">{listenLater?.coverUrl || listenLater?.tracks[0]?.cover ? <TrackArtwork className="h-full w-full rounded-md object-cover" cover={listenLater.coverUrl || listenLater.tracks[0]?.cover} videoId={listenLater.tracks[0]?.videoId} alt="" width={36} height={36} /> : <BookmarkPlus size={17} />}</span>
          <span className="playlist-save-copy"><strong>Listen later</strong><small>{listenLater ? `${listenLater.tracks.length} saved ${listenLater.tracks.length === 1 ? "song" : "songs"}` : "Save this song for another time"}</small></span>
          <span className="playlist-save-result">{listenLater?.tracks.some((item) => item.videoId === track.videoId) ? <><Check size={14} /><span>Saved</span></> : <Plus size={15} />}</span>
        </button>
        <label className="playlist-picker-search"><Search size={15} aria-hidden="true" /><input className="playlist-picker-search-input" type="search" value={query} onChange={(event) => setQuery(event.target.value)} placeholder="Find a playlist" aria-label="Find a playlist" />{query && <button type="button" onClick={() => setQuery("")} aria-label="Clear playlist search"><X size={14} /></button>}</label>
        <div className="playlist-picker-section-heading"><strong>Your playlists</strong><span aria-live="polite">{visiblePlaylists.length} {visiblePlaylists.length === 1 ? "playlist" : "playlists"}</span></div>
        <div className="playlist-picker-list" aria-label="Your playlists">
          {visiblePlaylists.map((playlist) => {
            const included = playlist.tracks.some((item) => item.videoId === track.videoId);
            const cover = playlist.coverUrl || playlist.tracks[0]?.cover;
            return <button type="button" className="playlist-save-option" key={playlist.id} disabled={included} onClick={() => setFeedback(onAdd(playlist.id, track) ? `Added to ${playlist.name}.` : `This song is already in ${playlist.name}.`)}>
              <span className="playlist-save-art">{cover ? <TrackArtwork className="h-full w-full rounded-md object-cover" cover={cover} videoId={playlist.tracks[0]?.videoId} alt="" width={36} height={36} /> : <ListMusic size={16} />}</span>
              <span className="playlist-save-copy"><strong>{playlist.name}</strong><small>{playlist.tracks.length} {playlist.tracks.length === 1 ? "song" : "songs"}</small></span>
              <span className="playlist-save-result">{included ? <><Check size={14} /><span>Added</span></> : <Plus size={15} />}</span>
            </button>;
          })}
          {visiblePlaylists.length === 0 && <p>{query ? "No playlists match that name." : "Create a playlist to keep songs together."}</p>}
        </div>
        {feedback && <p className="now-playing-save-feedback" role="status"><Check size={14} /> {feedback}</p>}
        <button type="button" className="now-playing-save-create" onClick={closeForCreate}><Plus size={15} /> New playlist with this song</button>
      </PopoverContent>
    </Popover>
  );
}
