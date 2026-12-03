"use client";

import { useMemo, useState, type FormEvent } from "react";
import { LayoutGroup, motion } from "motion/react";
import { ArrowDownUp, Check, Columns2, Disc3, Globe, Heart, LayoutGrid, List, Lock, Pencil, Play, Plus, Search, Shuffle, Sparkles, Trash2, UploadCloud } from "lucide-react";
import { HapticButton } from "@/components/luma/haptic-button";
import { TrackArtwork } from "@/components/luma/track-artwork";
import type { Playlist, Track } from "@/features/music/domain/models";

type StudioView = "split" | "grid" | "list";
type SmartSort = "bpm" | "year" | "artist";
type MetadataTrack = Track & { bpm?: number; year?: number };

type PlaylistStudioViewProps = {
  playlists: Playlist[];
  allTracks: Track[];
  currentTrackId: string;
  isPlaying: boolean;
  likedIds: Set<string>;
  downloadedIds: Set<string>;
  onCreate: () => void;
  onImport: () => void;
  onUpdatePlaylist: (playlistId: string, update: Partial<Pick<Playlist, "name" | "description">>) => void;
  onDelete: (playlist: Playlist) => void;
  onTogglePublished: (playlist: Playlist) => void;
  onToggleTrack: (playlistId: string, track: Track) => void;
  onReorder: (playlistId: string, tracks: Track[]) => void;
  onPlayTrack: (track: Track) => void;
  onPlayPlaylist: (tracks: Track[], shuffle: boolean) => void;
  onToggleLike: (track: Track) => void;
};

function formatDuration(seconds: number) {
  const total = Math.max(0, Math.floor(seconds));
  const hours = Math.floor(total / 3600);
  const minutes = Math.floor((total % 3600) / 60);
  const remainingSeconds = total % 60;
  return hours ? `${hours}h ${minutes}m` : `${minutes}:${String(remainingSeconds).padStart(2, "0")}`;
}

function PlaylistCover({ playlist, className = "" }: { playlist: Playlist; className?: string }) {
  const covers = [...new Set(playlist.tracks.map((track) => track.cover).filter(Boolean))].slice(0, 4);
  if (!covers.length) return <span className={`playlist-studio-cover-empty ${className}`}><Disc3 size={24} /></span>;
  if (covers.length === 1) return <span className={`playlist-studio-cover ${className}`}><TrackArtwork cover={playlist.coverUrl || covers[0]} alt="" width={180} height={180} /></span>;
  return <span className={`playlist-studio-cover playlist-studio-mosaic ${className}`}>{covers.map((cover, index) => <TrackArtwork key={`${cover}-${index}`} cover={cover} alt="" width={90} height={90} />)}</span>;
}

export function PlaylistStudioView({
  playlists, allTracks, currentTrackId, isPlaying, likedIds, downloadedIds, onCreate, onImport, onUpdatePlaylist,
  onDelete, onTogglePublished, onToggleTrack, onReorder, onPlayTrack, onPlayPlaylist,
  onToggleLike,
}: PlaylistStudioViewProps) {
  const [view, setView] = useState<StudioView>("split");
  const [selectedId, setSelectedId] = useState(playlists[0]?.id || "");
  const [query, setQuery] = useState("");
  const [addQuery, setAddQuery] = useState("");
  const [showAdder, setShowAdder] = useState(false);
  const [smartSort, setSmartSort] = useState<SmartSort | null>(null);
  const [notice, setNotice] = useState("");

  const visiblePlaylists = useMemo(() => {
    const term = query.trim().toLocaleLowerCase();
    return playlists.filter((playlist) => !term || `${playlist.name} ${playlist.description || ""}`.toLocaleLowerCase().includes(term));
  }, [playlists, query]);
  const active = visiblePlaylists.find((playlist) => playlist.id === selectedId) || visiblePlaylists[0] || null;
  const totalSeconds = useMemo(() => active?.tracks.reduce((sum, track) => {
    const [minutes = 0, seconds = 0] = track.duration.split(":").map(Number);
    return sum + minutes * 60 + seconds;
  }, 0) || 0, [active]);
  const candidates = useMemo(() => {
    if (!active) return [];
    const currentIds = new Set(active.tracks.map((track) => track.videoId));
    const term = addQuery.trim().toLocaleLowerCase();
    return allTracks.filter((track) => !currentIds.has(track.videoId) && (!term || `${track.title} ${track.artist} ${track.album}`.toLocaleLowerCase().includes(term))).slice(0, 16);
  }, [active, addQuery, allTracks]);

  const sortTracks = (key: SmartSort) => {
    if (!active || active.tracks.length < 2) return;
    const source = active.tracks as MetadataTrack[];
    if (key !== "artist" && !source.some((track) => typeof track[key] === "number")) {
      setSmartSort(key);
      setNotice(`${key === "bpm" ? "BPM" : "Year"} data is not available for these tracks yet. Your playlist order has been kept.`);
      return;
    }
    setSmartSort(key);
    setNotice("");
    const sorted = [...source].sort((left, right) => {
      if (key === "artist") {
        const artistOrder = left.artist.localeCompare(right.artist, undefined, { sensitivity: "base" });
        return artistOrder || left.title.localeCompare(right.title);
      }
      const leftValue = left[key] ?? Number.POSITIVE_INFINITY;
      const rightValue = right[key] ?? Number.POSITIVE_INFINITY;
      if (leftValue < rightValue) return -1;
      if (leftValue > rightValue) return 1;
      return left.title.localeCompare(right.title);
    });
    onReorder(active.id, sorted);
  };

  const askDelete = (playlist: Playlist) => {
    if (window.confirm(`Delete “${playlist.name}”? This removes it from this listener’s library.`)) onDelete(playlist);
  };

  const trackRows = active ? <LayoutGroup id={`playlist-studio-${active.id}`}>
    <div className="playlist-studio-track-list">
      {active.tracks.map((track, index) => <motion.article layout layoutId={`playlist-track-${track.videoId}`} key={track.videoId} transition={{ layout: { type: "spring", stiffness: 420, damping: 34, mass: 0.85 } }} className={track.videoId === currentTrackId ? "playlist-studio-track is-current" : "playlist-studio-track"}>
        <HapticButton feedback="play" className="playlist-studio-track-main" onClick={() => onPlayTrack(track)} aria-label={`Play ${track.title} by ${track.artist}`}>
          <span className="playlist-studio-track-index">{track.videoId === currentTrackId && isPlaying ? <span className="playlist-studio-playing"><i /><i /><i /></span> : String(index + 1).padStart(2, "0")}</span>
          <span className="playlist-studio-track-art"><TrackArtwork cover={track.cover} videoId={track.videoId} alt="" width={48} height={48} /></span>
          <span className="playlist-studio-track-copy"><strong>{track.title}</strong><small>{track.artist} · {track.album}</small></span>
          {likedIds.has(track.id) && <Heart size={15} className="playlist-studio-liked" fill="currentColor" />}
          {downloadedIds.has(track.videoId) && <span className="playlist-studio-offline" title="Downloaded">Offline</span>}
          <span className="playlist-studio-duration">{track.duration}</span>
        </HapticButton>
        <div className="playlist-studio-track-actions">
          <HapticButton feedback="heart" className={likedIds.has(track.id) ? "is-liked" : ""} onClick={() => onToggleLike(track)} aria-label={likedIds.has(track.id) ? `Unlike ${track.title}` : `Like ${track.title}`} aria-pressed={likedIds.has(track.id)}><Heart size={15} fill={likedIds.has(track.id) ? "currentColor" : "none"} /></HapticButton>
          <button type="button" onClick={() => onToggleTrack(active.id, track)} aria-label={`Remove ${track.title} from ${active.name}`}><Trash2 size={15} /></button>
        </div>
      </motion.article>)}
      {!active.tracks.length && <div className="playlist-studio-empty-track"><Disc3 size={22} /><strong>This playlist is empty</strong><span>Add music from your library to get started.</span></div>}
    </div>
  </LayoutGroup> : null;

  const playlistNav = <div className={`playlist-studio-nav ${view === "grid" ? "is-grid" : ""}`} aria-label="Your playlists">
    {visiblePlaylists.map((playlist) => <button type="button" className={active?.id === playlist.id ? "playlist-studio-nav-card active" : "playlist-studio-nav-card"} key={playlist.id} onClick={() => setSelectedId(playlist.id)} aria-current={active?.id === playlist.id ? "true" : undefined}>
      <PlaylistCover playlist={playlist} className="playlist-studio-nav-art" /><span><strong>{playlist.name}</strong><small>{playlist.tracks.length} {playlist.tracks.length === 1 ? "song" : "songs"}</small></span><span className="playlist-studio-nav-arrow">›</span>
    </button>)}
    {!visiblePlaylists.length && <div className="playlist-studio-empty"><Search size={20} /><strong>{playlists.length ? "No playlists match" : "Your first playlist starts here"}</strong><span>{playlists.length ? "Try another name." : "Collect songs into a mix you can return to."}</span>{!playlists.length && <button type="button" onClick={onCreate}><Plus size={15} /> Create playlist</button>}</div>}
  </div>;

  return <section className="playlist-studio-page" aria-label="Playlist Studio">
    <header className="playlist-studio-heading">
      <div><p className="playlist-studio-kicker">Your collection</p><h1 className="font-display">Playlists</h1><p>Keep the songs you love together, and shape the order whenever you like.</p></div>
      <div className="playlist-studio-heading-actions"><button type="button" className="playlist-index-import" onClick={onImport}><UploadCloud size={16} /> Import playlist</button><button type="button" className="playlist-studio-create" onClick={onCreate}><Plus size={17} /> New playlist</button></div>
    </header>

    <section className="playlist-studio-toolbar">
      <label className="playlist-studio-search"><Search size={17} /><input type="search" value={query} onChange={(event) => setQuery(event.target.value)} placeholder="Search your playlists" aria-label="Search playlists" /></label>
      <div className="playlist-studio-view-switch" role="group" aria-label="Playlist layout">
        {([{ id: "list", label: "List", Icon: List }, { id: "grid", label: "Grid", Icon: LayoutGrid }, { id: "split", label: "Split", Icon: Columns2 }] as const).map(({ id, label, Icon }) => <button type="button" key={id} className={view === id ? "active" : ""} aria-pressed={view === id} onClick={() => setView(id)}><Icon size={15} /><span>{label}</span></button>)}
      </div>
    </section>

    {view === "list" ? <div className="playlist-studio-list-layout">{playlistNav}{active && <section className="playlist-studio-details"><PlaylistHeader playlist={active} totalSeconds={totalSeconds} onPlay={() => onPlayPlaylist(active.tracks, false)} onShuffle={() => onPlayPlaylist(active.tracks, true)} onSaveEdit={(update) => onUpdatePlaylist(active.id, update)} onDelete={() => askDelete(active)} onTogglePublished={() => onTogglePublished(active)} /><SmartSortBar active={active} smartSort={smartSort} onSort={sortTracks} notice={notice} />{showAdder && <AddTrackPanel candidates={candidates} query={addQuery} setQuery={setAddQuery} onAdd={(track) => onToggleTrack(active.id, track)} />}{trackRows}<PlaylistFooter showAdder={showAdder} onToggleAdder={() => setShowAdder((value) => !value)} onCreate={onCreate} /></section>}</div> : view === "grid" ? <>{playlistNav}{active && <section className="playlist-studio-details"><PlaylistHeader playlist={active} totalSeconds={totalSeconds} onPlay={() => onPlayPlaylist(active.tracks, false)} onShuffle={() => onPlayPlaylist(active.tracks, true)} onSaveEdit={(update) => onUpdatePlaylist(active.id, update)} onDelete={() => askDelete(active)} onTogglePublished={() => onTogglePublished(active)} /><SmartSortBar active={active} smartSort={smartSort} onSort={sortTracks} notice={notice} />{showAdder && <AddTrackPanel candidates={candidates} query={addQuery} setQuery={setAddQuery} onAdd={(track) => onToggleTrack(active.id, track)} />}{trackRows}<PlaylistFooter showAdder={showAdder} onToggleAdder={() => setShowAdder((value) => !value)} onCreate={onCreate} /></section>}</> : <div className="playlist-studio-split"><aside className="playlist-studio-sidebar"><header><strong>Your playlists</strong><span>{visiblePlaylists.length}</span></header>{playlistNav}</aside>{active ? <section className="playlist-studio-details"><PlaylistHeader playlist={active} totalSeconds={totalSeconds} onPlay={() => onPlayPlaylist(active.tracks, false)} onShuffle={() => onPlayPlaylist(active.tracks, true)} onSaveEdit={(update) => onUpdatePlaylist(active.id, update)} onDelete={() => askDelete(active)} onTogglePublished={() => onTogglePublished(active)} /><SmartSortBar active={active} smartSort={smartSort} onSort={sortTracks} notice={notice} />{showAdder && <AddTrackPanel candidates={candidates} query={addQuery} setQuery={setAddQuery} onAdd={(track) => onToggleTrack(active.id, track)} />}{trackRows}<PlaylistFooter showAdder={showAdder} onToggleAdder={() => setShowAdder((value) => !value)} onCreate={onCreate} /></section> : <div className="playlist-studio-empty"><Disc3 size={24} /><strong>{playlists.length ? "Select a playlist" : "Start your first playlist"}</strong><span>{playlists.length ? "Choose a playlist from your collection to shape it here." : "Bring together the songs you want to hear again."}</span>{!playlists.length && <button type="button" onClick={onCreate}><Plus size={15} /> New playlist</button>}</div>}</div>}
  </section>;
}

function PlaylistHeader({ playlist, totalSeconds, onPlay, onShuffle, onSaveEdit, onDelete, onTogglePublished }: { playlist: Playlist; totalSeconds: number; onPlay: () => void; onShuffle: () => void; onSaveEdit: (update: Partial<Pick<Playlist, "name" | "description">>) => void; onDelete: () => void; onTogglePublished: () => void }) {
  const [editDraft, setEditDraft] = useState<{ playlistId: string; name: string; description: string } | null>(null);
  const editing = editDraft?.playlistId === playlist.id;
  const name = editing ? editDraft.name : playlist.name;
  const description = editing ? editDraft.description : playlist.description || "";
  const updateDraft = (update: Partial<{ name: string; description: string }>) => {
    setEditDraft((draft) => draft?.playlistId === playlist.id ? { ...draft, ...update } : draft);
  };

  const saveInlineEdit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const cleanName = name.trim();
    if (!cleanName) return;
    onSaveEdit({ name: cleanName, description: description.trim() });
    setEditDraft(null);
  };

  const createdAtLabel = playlist.createdAt
    ? new Date(playlist.createdAt).toLocaleDateString(undefined, { month: "short", year: "numeric" })
    : "";

  return <header className="playlist-studio-hero">
    <PlaylistCover playlist={playlist} className="playlist-studio-hero-cover" />
    <div className="playlist-studio-hero-copy">
      <div className="playlist-studio-hero-meta"><span>PLAYLIST STUDIO</span><button type="button" onClick={onTogglePublished} title={playlist.published ? "Unpublish playlist" : "Publish playlist"}>{playlist.published ? <><Globe size={14} /> Public</> : <><Lock size={14} /> Private</>}</button></div>
      {editing ? <form className="playlist-studio-inline-edit" onSubmit={saveInlineEdit}><label><span>Playlist name</span><input autoFocus maxLength={80} value={name} onChange={(event) => updateDraft({ name: event.target.value })} /></label><label><span>Description</span><input maxLength={180} value={description} onChange={(event) => updateDraft({ description: event.target.value })} placeholder="Add a short description" /></label><div><button type="submit" disabled={!name.trim()}><Check size={14} /> Save</button><button type="button" onClick={() => setEditDraft(null)}>Cancel</button></div></form> : <div className="playlist-studio-hero-title"><div><h2 className="font-display">{playlist.name}</h2><p>{playlist.description || "Your personal listening mix."}</p></div><button className="playlist-studio-icon-button" type="button" onClick={() => setEditDraft({ playlistId: playlist.id, name: playlist.name, description: playlist.description || "" })} aria-label={`Edit ${playlist.name} inline`}><Pencil size={15} /></button></div>}
      <p className="playlist-studio-summary">{playlist.tracks.length} {playlist.tracks.length === 1 ? "track" : "tracks"}<span>·</span>{formatDuration(totalSeconds)}{createdAtLabel && <><span>·</span>{createdAtLabel}</>}</p>
      <div className="playlist-studio-actions"><HapticButton feedback="play" className="playlist-studio-play" onClick={onPlay} disabled={!playlist.tracks.length}><Play size={15} fill="currentColor" /> Play playlist</HapticButton><button type="button" onClick={onShuffle} disabled={!playlist.tracks.length}><Shuffle size={15} /> Shuffle</button><button type="button" className="playlist-studio-delete" onClick={onDelete} aria-label={`Delete ${playlist.name}`}><Trash2 size={15} /></button></div>
    </div>
  </header>;
}

function SmartSortBar({ active, smartSort, onSort, notice }: { active: Playlist; smartSort: SmartSort | null; onSort: (key: SmartSort) => void; notice: string }) {
  const meta = active.tracks as MetadataTrack[];
  const bpmAvailable = meta.some((track) => typeof track.bpm === "number");
  const yearAvailable = meta.some((track) => typeof track.year === "number");
  return <section className="playlist-studio-sort" aria-label="Smart Sort">
    <div><span className="playlist-studio-sort-icon"><Sparkles size={14} /></span><span><strong>Smart Sort</strong><small>Reorder tracks with the music metadata available.</small></span></div>
    <div className="playlist-studio-sort-actions">
      {([{ id: "bpm", label: "BPM", available: bpmAvailable }, { id: "year", label: "Year", available: yearAvailable }, { id: "artist", label: "Artist", available: true }] as const).map(({ id, label, available }) => <button type="button" key={id} className={`${smartSort === id ? "active" : ""}${available ? "" : " is-unavailable"}`} aria-disabled={!available} onClick={() => onSort(id)} title={!available ? `${label} metadata is not available for these tracks` : `Sort by ${label}`}><ArrowDownUp size={13} /><span>{label}</span></button>)}
    </div>
    {notice && <p className="playlist-studio-sort-notice" role="status">{notice}</p>}
  </section>;
}

function AddTrackPanel({ candidates, query, setQuery, onAdd }: { candidates: Track[]; query: string; setQuery: (value: string) => void; onAdd: (track: Track) => void }) {
  return <section className="playlist-studio-adder"><header><div><strong>Add music from your library</strong><small>Only tracks already in this listener’s catalog appear here.</small></div><label><Search size={14} /><input type="search" value={query} onChange={(event) => setQuery(event.target.value)} placeholder="Find a song" /></label></header><div className="playlist-studio-candidates">{candidates.map((track) => <div key={track.videoId}><TrackArtwork cover={track.cover} videoId={track.videoId} alt="" width={40} height={40} /><span><strong>{track.title}</strong><small>{track.artist}</small></span><button type="button" onClick={() => onAdd(track)} aria-label={`Add ${track.title}`}><Plus size={15} /></button></div>)}{!candidates.length && <p>No more matching songs to add.</p>}</div></section>;
}

function PlaylistFooter({ showAdder, onToggleAdder, onCreate }: { showAdder: boolean; onToggleAdder: () => void; onCreate: () => void }) {
  return <footer className="playlist-studio-footer"><button type="button" onClick={onToggleAdder}><Plus size={15} /> {showAdder ? "Close song picker" : "Add tracks"}</button><button type="button" onClick={onCreate}><Check size={14} /> Create another playlist</button></footer>;
}
