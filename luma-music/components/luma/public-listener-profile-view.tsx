"use client";

import { useEffect, useState } from "react";
import { ArrowLeft, Disc3, ListMusic, LoaderCircle, Music2, Play, UserRound } from "lucide-react";
import { fetchPublicListenerProfile } from "@/features/music/data/public-profiles";
import type { PublicListenerProfile, Track } from "@/features/music/domain/models";
import { ListenerAvatar } from "@/components/luma/listener-avatar";
import { TrackArtwork } from "@/components/luma/track-artwork";

type PublicListenerProfileViewProps = {
  profileId: string;
  onBack: () => void;
  onPlay: (track: Track) => void;
  onOpenPlaylist: (playlistId: string) => void;
};

export function PublicListenerProfileView({ profileId, onBack, onPlay, onOpenPlaylist }: PublicListenerProfileViewProps) {
  const [profileState, setProfileState] = useState<{ profileId: string; profile: PublicListenerProfile | null; loading: boolean; error: string }>({
    profileId: "",
    profile: null,
    loading: true,
    error: "",
  });

  useEffect(() => {
    const controller = new AbortController();
    void fetchPublicListenerProfile(profileId, controller.signal).then((profile) => {
      if (!controller.signal.aborted) setProfileState({ profileId, profile, loading: false, error: "" });
    }).catch((cause: unknown) => {
      if (!controller.signal.aborted) setProfileState({
        profileId,
        profile: null,
        loading: false,
        error: cause instanceof Error ? cause.message : "This listener profile could not be loaded.",
      });
    });
    return () => controller.abort();
  }, [profileId]);

  const profile = profileState.profileId === profileId ? profileState.profile : null;
  const loading = profileState.profileId !== profileId || profileState.loading;
  const error = profileState.profileId === profileId ? profileState.error : "";

  const playSong = (song: PublicListenerProfile["topSongs"][number]) => {
    onPlay({
      id: song.videoId,
      videoId: song.videoId,
      title: song.title,
      artist: song.artist,
      album: song.album,
      cover: song.cover,
      color: "",
      duration: song.duration,
    });
  };

  return <section className="public-listener-profile grid min-w-0 gap-5" aria-label="Listener profile">
    <button type="button" onClick={onBack} className="inline-flex min-h-9 w-fit items-center gap-2 rounded-[4px] border border-zinc-800 px-3 text-xs font-medium text-zinc-300 transition-colors hover:bg-zinc-900 hover:text-white focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-zinc-400"><ArrowLeft size={14} />Community playlists</button>
    {loading && <div role="status" className="flex min-h-56 items-center justify-center gap-2 text-sm text-zinc-400"><LoaderCircle size={16} className="animate-spin" />Loading listener profile…</div>}
    {error && !loading && <div role="alert" className="rounded-md border border-zinc-800 p-5 text-sm text-zinc-300">{error}</div>}
    {profile && !loading && <>
      <header className="grid min-w-0 gap-4 rounded-md border bg-zinc-950 p-4 sm:p-5" style={{ borderColor: `${profile.profileAccent}70`, boxShadow: `inset 3px 0 0 ${profile.profileAccent}` }}>
        <div className="flex min-w-0 items-center gap-4">
          <ListenerAvatar src={profile.avatarUrl} name={profile.displayName} size={64} accent={profile.profileAccent} />
          <div className="min-w-0 flex-1">
            <p className="mb-1 text-[10px] font-medium uppercase tracking-[.14em] text-zinc-500">Listening profile</p>
            <h1 className="break-words text-2xl font-semibold tracking-tight text-zinc-100 sm:text-3xl">{profile.displayName}</h1>
            <p className="mt-1 text-xs text-zinc-400">A look at the music and mixes they share.</p>
          </div>
        </div>
        <div className="grid grid-cols-2 gap-2 sm:flex sm:flex-wrap">
          <div className="grid min-h-14 content-center gap-0.5 rounded-[4px] border border-zinc-800 px-3 py-2 sm:min-w-32">
            <strong className="font-mono text-sm tabular-nums text-zinc-100">{profile.publicPlaylists.length}</strong>
            <span className="text-[10px] text-zinc-500">Public {profile.publicPlaylists.length === 1 ? "playlist" : "playlists"}</span>
          </div>
          {profile.sharesListeningStats && <>
            <div className="grid min-h-14 content-center gap-0.5 rounded-[4px] border border-zinc-800 px-3 py-2 sm:min-w-32">
              <strong className="font-mono text-sm tabular-nums text-zinc-100">{profile.topSongs.length}</strong>
              <span className="text-[10px] text-zinc-500">Shared songs</span>
            </div>
            <div className="grid min-h-14 content-center gap-0.5 rounded-[4px] border border-zinc-800 px-3 py-2 sm:min-w-32">
              <strong className="font-mono text-sm tabular-nums text-zinc-100">{profile.topArtists.length}</strong>
              <span className="text-[10px] text-zinc-500">Top artists</span>
            </div>
          </>}
        </div>
      </header>

      {profile.sharesListeningStats ? <>
        <section className="grid gap-3" aria-labelledby="listener-top-songs">
          <div className="flex items-end justify-between gap-3 border-b border-zinc-800 pb-2"><div><p className="mb-1 text-[10px] font-medium uppercase tracking-[.13em] text-zinc-500">Listening history</p><h2 id="listener-top-songs" className="text-lg font-semibold tracking-tight">Most played songs</h2></div><Music2 size={17} className="text-zinc-500" /></div>
          {profile.topSongs.length ? <div className="divide-y divide-zinc-800/80">
            {profile.topSongs.map((song, index) => <button key={song.videoId} type="button" onClick={() => playSong(song)} className="group flex min-h-14 w-full min-w-0 items-center gap-3 py-2 text-left focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-zinc-500">
              <span className="w-5 shrink-0 text-center font-mono text-[10px] tabular-nums text-zinc-500">{String(index + 1).padStart(2, "0")}</span>
              {song.cover ? <TrackArtwork className="size-10 shrink-0 rounded-[4px] object-cover" cover={song.cover} videoId={song.videoId} alt="" width={40} height={40} /> : <span className="grid size-10 shrink-0 place-items-center rounded-[4px] border border-zinc-800 text-zinc-500"><Music2 size={15} /></span>}
              <span className="grid min-w-0 flex-1 gap-0.5"><strong className="break-words text-xs font-semibold text-zinc-200 group-hover:text-white">{song.title}</strong><small className="break-words text-[11px] text-zinc-500">{song.artist}</small></span>
              <span className="shrink-0 text-[10px] tabular-nums text-zinc-500">{song.plays} {song.plays === 1 ? "play" : "plays"}</span>
              <Play size={14} className="ml-1 shrink-0 text-zinc-500 group-hover:text-zinc-100" />
            </button>)}
          </div> : <p className="py-3 text-xs text-zinc-500">No listening history to share yet.</p>}
        </section>

        <section className="grid gap-3" aria-labelledby="listener-top-artists">
          <div className="flex items-end justify-between gap-3 border-b border-zinc-800 pb-2"><div><p className="mb-1 text-[10px] font-medium uppercase tracking-[.13em] text-zinc-500">On repeat</p><h2 id="listener-top-artists" className="text-lg font-semibold tracking-tight">Top artists</h2></div><UserRound size={17} className="text-zinc-500" /></div>
          {profile.topArtists.length ? <div className="grid grid-cols-2 gap-x-5 sm:grid-cols-3 lg:grid-cols-5">
            {profile.topArtists.map((artist, index) => <article key={artist.name} className="flex min-w-0 items-center gap-2 border-b border-zinc-800/80 py-3">
              {artist.cover ? <TrackArtwork className="size-9 shrink-0 rounded-full object-cover" cover={artist.cover} alt="" width={36} height={36} /> : <span className="grid size-9 shrink-0 place-items-center rounded-full border border-zinc-800 text-zinc-500"><UserRound size={14} /></span>}
              <span className="grid min-w-0 gap-0.5"><strong className="break-words text-xs font-medium text-zinc-200">{artist.name}</strong><small className="text-[10px] text-zinc-500">#{index + 1} · {artist.plays} plays</small></span>
            </article>)}
          </div> : <p className="py-3 text-xs text-zinc-500">Top artists will appear after more listening.</p>}
        </section>

        <section className="grid gap-3" aria-labelledby="listener-top-albums">
          <div className="flex items-end justify-between gap-3 border-b border-zinc-800 pb-2"><div><p className="mb-1 text-[10px] font-medium uppercase tracking-[.13em] text-zinc-500">Full records</p><h2 id="listener-top-albums" className="text-lg font-semibold tracking-tight">Top albums</h2></div><Disc3 size={17} className="text-zinc-500" /></div>
          {profile.topAlbums.length ? <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-5">
            {profile.topAlbums.map((album) => <article key={`${album.name}-${album.artist}`} className="min-w-0 border-b border-zinc-800 pb-3">
              {album.cover ? <TrackArtwork className="mb-2 aspect-square w-full rounded-[4px] border border-zinc-800 object-cover" cover={album.cover} alt="" width={180} height={180} /> : <span className="mb-2 grid aspect-square w-full place-items-center rounded-[4px] border border-zinc-800 text-zinc-500"><Disc3 size={24} /></span>}
              <strong className="block break-words text-xs font-semibold text-zinc-200">{album.name}</strong><small className="mt-1 block break-words text-[11px] text-zinc-500">{album.artist}</small><small className="mt-1 block text-[10px] tabular-nums text-zinc-500">{album.plays} plays</small>
            </article>)}
          </div> : <p className="py-3 text-xs text-zinc-500">No albums to show yet.</p>}
        </section>
      </> : <section className="flex items-start gap-3 rounded-md border border-zinc-800 px-4 py-3 text-xs text-zinc-400"><span className="mt-0.5 shrink-0 text-zinc-500"><UserRound size={15} /></span><p className="m-0 leading-relaxed">This listener shares public playlists, but keeps listening stats private.</p></section>}

      <section className="grid gap-3" aria-labelledby="listener-public-playlists">
        <div className="flex items-end justify-between gap-3 border-b border-zinc-800 pb-2"><div><p className="mb-1 text-[10px] font-medium uppercase tracking-[.13em] text-zinc-500">Made by this listener</p><h2 id="listener-public-playlists" className="text-lg font-semibold tracking-tight">Public playlists</h2></div><ListMusic size={17} className="text-zinc-500" /></div>
        {profile.publicPlaylists.length ? <div className="grid gap-2 sm:grid-cols-2">
          {profile.publicPlaylists.map((playlist) => <button key={playlist.id} type="button" onClick={() => onOpenPlaylist(playlist.id)} className="flex min-w-0 items-center gap-3 border-b border-zinc-800 px-1 py-2 text-left transition-colors hover:bg-zinc-900/60 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-zinc-500">
            {playlist.coverUrl ? <TrackArtwork className="size-11 shrink-0 rounded-[4px] border border-zinc-800 object-cover" cover={playlist.coverUrl} alt="" width={44} height={44} /> : <span className="grid size-11 shrink-0 place-items-center rounded-[4px] border border-zinc-800 text-zinc-500"><ListMusic size={16} /></span>}
            <span className="grid min-w-0 flex-1 gap-1"><strong className="break-words text-xs font-semibold text-zinc-200">{playlist.name}</strong><small className="break-words text-[11px] text-zinc-500">{playlist.description || `${playlist.trackCount} ${playlist.trackCount === 1 ? "song" : "songs"}`}</small></span>
            <span className="shrink-0 font-mono text-[10px] text-zinc-500">{playlist.trackCount}</span>
          </button>)}
        </div> : <p className="py-3 text-xs text-zinc-500">No public playlists yet.</p>}
      </section>
    </>}
  </section>;
}
