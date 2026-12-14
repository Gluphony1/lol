"use client";

import { useMemo, type ChangeEvent, type CSSProperties } from "react";
import { motion } from "motion/react";
import {
  AudioLines,
  Camera,
  Check,
  ChevronRight,
  Disc3,
  Download,
  Heart,
  Music2,
  Plus,
  Play,
  Settings2,
  UserRound,
  Volume2,
} from "lucide-react";
import { BrandMark } from "@/components/luma/brand-mark";
import { ListenerAvatar } from "@/components/luma/listener-avatar";
import { ProfileMascotIllustration } from "@/components/luma/profile-mascot-illustration";
import { CoverArt } from "@/components/luma/track-artwork";
import { isProfileAvatarToken } from "@/components/luma/profile-avatar";
import type { ListeningRecord, Playlist, Track } from "@/features/music/domain/models";

type ListenerOption = {
  id: string;
  name: string;
  avatarDataUrl?: string;
  profileAccent?: string;
  familySynced?: boolean;
};
type MascotOption = { id: string; label: string };

type ProfileViewProps = {
  name: string;
  email: string;
  googleSyncNotice: string;
  googleSessionExpired: boolean;
  googleReconnectBusy: boolean;
  onReconnectGoogle: () => void;
  avatar: string;
  accent: string;
  accentOptions: string[];
  syncBrandAccent: boolean;
  publicStats: boolean;
  likedCount: number;
  recentCount: number;
  downloadedCount: number;
  playlists: Playlist[];
  listenerProfiles: ListenerOption[];
  activeProfileId: string;
  mascots: readonly MascotOption[];
  topArtist: string;
  signatureArtists: string[];
  mostPlayed: ListeningRecord[];
  listeningHistory: ListeningRecord[];
  syncMessage: string;
  notice: string;
  onNameChange: (name: string) => void;
  onChooseAvatar: (event: ChangeEvent<HTMLInputElement>) => void;
  onRemoveAvatar: () => void;
  onChooseMascot: (mascotId: string) => void;
  onAccentChange: (accent: string) => void;
  onToggleSyncBrandAccent: () => void;
  onTogglePublicStats: () => void;
  onSave: () => void;
  onManageListeners: () => void;
  onSwitchListener: (id: string) => void;
  onPlayTrack: (track: Track) => void;
  onOpenArtist: (artist: string) => void;
  onOpenPlaylist: (id: string) => void;
  onOpenLibrary: () => void;
};

const frequencyColor = "var(--luma-ink)";

function genreForTrack(track: Track) {
  const rawGenre = track.genre?.trim() || "";
  const normalized = rawGenre.toLocaleLowerCase();
  const album = track.album?.trim().toLocaleLowerCase() || "";
  const artist = track.artist.trim().toLocaleLowerCase();
  const isFallback = !normalized
    || ["unclassified", "single", "unknown"].includes(normalized)
    || normalized === album
    || normalized === artist;

  if (!isFallback) {
    if (/\b(k[ -]?pop|korean pop)\b/.test(normalized)) return "K-pop";
    if (/\b(j[ -]?pop|japanese pop)\b/.test(normalized)) return "J-pop";
    if (/\b(reggaeton|latin|urbano|dembow|bachata|salsa|merengue)\b/.test(normalized)) return "Latin / Urban";
    if (/\b(electronic|edm|house|techno|trance|dubstep|drum\s?&?\s?bass|dnb|synthwave)\b/.test(normalized)) return "Electronic";
    if (/\b(hip[ -]?hop|rap|trap)\b/.test(normalized)) return "Hip-Hop";
    if (/\b(r&b|rnb|soul|funk)\b/.test(normalized)) return "R&B / Soul";
    if (/\b(indie|rock|alternative|alt[ -]?rock)\b/.test(normalized)) return "Indie / Rock";
    if (/\b(pop|dance[ -]?pop)\b/.test(normalized)) return "Pop";
    return rawGenre.replace(/\s+/g, " ");
  }

  if (/twice|newjeans|illit|blackpink|bts|le sserafim|stray kids|aespa|ive|itzy|seventeen/.test(artist)) return "K-pop";
  if (/bad bunny|karol g|j balvin|daddy yankee|rauw alejandro|feid|peso pluma|maluma|tyla/.test(artist)) return "Latin / Urban";
  if (/deadmau5|daft punk|calvin harris|avicii|skrillex|four tet|swedish house mafia|tiesto|tïesto|above & beyond/.test(artist)) return "Electronic";
  if (/arctic monkeys|coldplay|the killers|radiohead|paramore|fall out boy|the 1975|tame impala/.test(artist)) return "Indie / Rock";
  if (/the weeknd|sza|frank ocean|tyler, the creator|brent faiyaz|summer walker|daniel caesar/.test(artist)) return "R&B / Soul";
  if (/dua lipa|sabrina carpenter|taylor swift|lady gaga|katy perry|olivia rodrigo|tyla/.test(artist)) return "Pop";
  return "Other";
}

export function ProfileView({
  name,
  email,
  googleSyncNotice,
  googleSessionExpired,
  googleReconnectBusy,
  onReconnectGoogle,
  avatar,
  accent,
  accentOptions,
  syncBrandAccent,
  publicStats,
  likedCount,
  recentCount,
  downloadedCount,
  playlists,
  listenerProfiles,
  activeProfileId,
  mascots,
  topArtist,
  signatureArtists,
  mostPlayed,
  listeningHistory,
  syncMessage,
  notice,
  onNameChange,
  onChooseAvatar,
  onRemoveAvatar,
  onChooseMascot,
  onAccentChange,
  onToggleSyncBrandAccent,
  onTogglePublicStats,
  onSave,
  onManageListeners,
  onSwitchListener,
  onPlayTrack,
  onOpenArtist,
  onOpenPlaylist,
  onOpenLibrary,
}: ProfileViewProps) {
  const activeListener = listenerProfiles.find((profile) => profile.id === activeProfileId);
  const role = googleSessionExpired ? "Google session expired" : googleSyncNotice ? "Google sync needs attention" : activeListener?.familySynced ? "Google-synced listener" : email ? "Google account not linked" : "On-device listener";
  // The avatar component falls back to the first mascot when no custom avatar is saved.
  // Reflect that same visible fallback as selected in the picker.
  const selectedMascot = isProfileAvatarToken(avatar)
    ? avatar.slice("luma-avatar:".length)
    : avatar.trim() ? "" : mascots[0]?.id || "";

  const topTracks = useMemo(
    () => [...mostPlayed].sort((left, right) => right.plays - left.plays).slice(0, 5),
    [mostPlayed],
  );
  const totalPlays = useMemo(
    () => listeningHistory.reduce((sum, record) => sum + (Number.isFinite(record.plays) ? Math.max(0, record.plays) : 0), 0),
    [listeningHistory],
  );
  const frequencyBreakdown = useMemo(() => {
    const totals = new Map<string, { plays: number; tracks: Set<string> }>();
    for (const record of listeningHistory) {
      const plays = Number.isFinite(record.plays) ? Math.max(0, Math.floor(record.plays)) : 0;
      if (!plays) continue;
      const genre = genreForTrack(record.track);
      const entry = totals.get(genre) || { plays: 0, tracks: new Set<string>() };
      entry.plays += plays;
      entry.tracks.add(record.track.videoId || record.track.id);
      totals.set(genre, entry);
    }
    return [...totals.entries()]
      .map(([genre, entry]) => ({
        genre,
        plays: entry.plays,
        tracks: entry.tracks.size,
        percentage: totalPlays ? Math.round(entry.plays / totalPlays * 100) : 0,
      }))
      .sort((left, right) => right.plays - left.plays || left.genre.localeCompare(right.genre))
      .slice(0, 4);
  }, [listeningHistory, totalPlays]);
  const leadArtistTrack = [...mostPlayed, ...listeningHistory].find(
    ({ track }) => track.artist.toLocaleLowerCase() === topArtist.toLocaleLowerCase() && (track.cover || track.videoId),
  )?.track;

  return (
    <section
      className="listener-profile-page space-y-6"
      aria-label="Listener profile"
      style={{ "--profile-accent": accent } as CSSProperties}
    >
      <section className="listener-profile-hero" aria-label="Listener identity and customizer">
        <div className="listener-profile-identity">
          <div className="listener-profile-hero-avatar" aria-label={`${name || "Listener"} profile image`}>
            <ListenerAvatar src={avatar} name={name} size={84} accent={accent} fallbackMascotId={mascots[0]?.id} />
          </div>
          <div className="listener-profile-identity-copy">
            <p className="listener-profile-kicker"><UserRound size={14} /> Your listening profile <span>· {role}</span></p>
            <p className="listener-profile-purpose">Personalize this listener, review listening stats, and choose what to share.</p>
            <label className="sr-only" htmlFor="listener-profile-name">Listener name</label>
            <input
              id="listener-profile-name"
              className="listener-profile-display-name font-display"
              value={name}
              maxLength={60}
              onChange={(event) => onNameChange(event.target.value)}
              placeholder="Listener name"
            />
            <p className="listener-profile-email">{email || "Your library is stored on this device."}</p>
            <p className="listener-profile-handle">LUMA LISTENER · PERSONAL LIBRARY</p>
            <p className="listener-profile-lead">{topArtist ? `${topArtist} leads your sound` : "Your listening shapes this profile."}</p>
            {googleSessionExpired && <div className="listener-profile-google-expired" role="alert"><span>Google session expired</span><button type="button" disabled={googleReconnectBusy} onClick={onReconnectGoogle}>{googleReconnectBusy ? "Checking Google…" : "Reconnect Google"}</button></div>}
            {!googleSessionExpired && googleSyncNotice && <div className="listener-profile-google-sync" role="status"><span>{googleSyncNotice}</span><button type="button" disabled={googleReconnectBusy} onClick={onReconnectGoogle}>{googleReconnectBusy ? "Checking Google…" : "Connect / sync Google"}</button></div>}
          </div>
          <div className="listener-profile-hero-actions">
            <button type="button" className="listener-profile-secondary-action" aria-pressed={publicStats} onClick={onTogglePublicStats}>
              <Volume2 size={15} /> {publicStats ? "Public stats on" : "Stats private"}
            </button>
            <button type="button" className="listener-profile-save" onClick={onSave}><Check size={15} /> Save profile</button>
            {(notice || syncMessage) && <p role="status">{notice || syncMessage}</p>}
          </div>
        </div>

        <div className="listener-profile-customizer-grid">
          <div className="listener-profile-mascots">
            <div className="listener-profile-field-heading">
              <span>Choose your LUMA mascot</span>
              <small>{selectedMascot ? mascots.find((mascot) => mascot.id === selectedMascot)?.label : "Photo or character"}</small>
            </div>
            <div className="listener-profile-mascot-grid">
              {mascots.map((mascot) => (
                <button
                  type="button"
                  key={mascot.id}
                  className={selectedMascot === mascot.id ? "active" : ""}
                  onClick={() => onChooseMascot(mascot.id)}
                  aria-label={selectedMascot === mascot.id ? `${mascot.label} mascot selected` : `Choose ${mascot.label} mascot`}
                  aria-pressed={selectedMascot === mascot.id}
                >
                  <ProfileMascotIllustration mascotId={mascot.id} />
                  <small>{mascot.label}</small>
                </button>
              ))}
            </div>
            <div className="listener-profile-photo-row">
              <span><strong>Profile photo</strong><small>{avatar && !selectedMascot ? "A photo is saved for this listener" : "Choose a photo or keep your mascot"}</small></span>
              <div>
                <label className="listener-profile-photo-button"><Camera size={15} /><span>{avatar && !selectedMascot ? "Change photo" : "Add photo"}<input type="file" accept="image/*" onChange={onChooseAvatar} aria-label="Choose profile photo" /></span></label>
                {avatar && <button type="button" onClick={onRemoveAvatar}>Remove</button>}
              </div>
            </div>
          </div>

          <div className="listener-profile-accent-panel">
            <div className="listener-profile-accent-heading">
              <span><BrandMark size={20} animated={syncBrandAccent} colorOverride={syncBrandAccent ? accent : undefined} /> Profile accent frequency</span>
              <small>{syncBrandAccent ? `Synced (${accent})` : "Classic LUMA"}</small>
            </div>
            <div className="listener-profile-accent-swatches" aria-label="Profile accent color">
              {accentOptions.map((color) => (
                <button
                  type="button"
                  key={color}
                  className={color.toLowerCase() === accent.toLowerCase() ? "active" : ""}
                  style={{ backgroundColor: color }}
                  onClick={() => onAccentChange(color)}
                  aria-label={`Set profile color ${color}`}
                  aria-pressed={color.toLowerCase() === accent.toLowerCase()}
                >
                  {color.toLowerCase() === accent.toLowerCase() && <Check size={14} />}
                </button>
              ))}
            </div>
            <div className="listener-profile-sync-toggle">
              <BrandMark size={22} animated={syncBrandAccent} colorOverride={syncBrandAccent ? accent : undefined} />
              <span><strong>Sync LUMA icon &amp; UI to profile color</strong><small>Use this listener’s accent for the logo and playback controls.</small></span>
              <button type="button" role="switch" aria-checked={syncBrandAccent} aria-label="Sync LUMA icon and interface to profile color" className={syncBrandAccent ? "active" : ""} onClick={onToggleSyncBrandAccent}><i /></button>
            </div>
          </div>
        </div>
      </section>

      <section className="listener-profile-stat-grid" aria-label="Listening snapshot">
        <button type="button" onClick={onOpenLibrary}>
          <Heart size={18} aria-hidden="true" /><strong className="stat-favorites">{likedCount}</strong><span>Saved favorites</span>
        </button>
        <button type="button" onClick={() => playlists[0] ? onOpenPlaylist(playlists[0].id) : onOpenLibrary()}>
          <Music2 size={18} aria-hidden="true" /><strong className="stat-playlists">{playlists.length}</strong><span>Playlists built</span>
        </button>
        <button type="button" onClick={onOpenLibrary}>
          <Download size={18} aria-hidden="true" /><strong className="stat-offline">{downloadedCount}</strong><span>Offline cached</span>
        </button>
        <button type="button" className="listener-profile-stat-artist" onClick={() => topArtist && onOpenArtist(topArtist)} disabled={!topArtist}>
          {leadArtistTrack ? <CoverArt cover={leadArtistTrack.cover} videoId={leadArtistTrack.videoId} alt="" width={34} height={34} className="listener-profile-artist-art" /> : <Disc3 size={20} aria-hidden="true" />}
          <strong>{topArtist || "—"}</strong><span>Lead artist</span>
        </button>
      </section>

      <div className="listener-profile-main-grid">
        <section className="listener-profile-panel listener-profile-most-played" aria-label="Your most played">
          <header className="listener-profile-panel-heading"><div><p>Saved listening history</p><h2>Your most played</h2></div><span className="listener-profile-panel-icon"><AudioLines size={18} /></span></header>
          {topTracks.length ? (
            <div className="listener-profile-top-tracks">
              {topTracks.map(({ track, plays }, index) => (
                <button type="button" key={`${track.videoId || track.id}-${index}`} onClick={() => onPlayTrack(track)}>
                  <span className="listener-profile-track-rank">{String(index + 1).padStart(2, "0")}</span>
                  <CoverArt cover={track.cover} videoId={track.videoId} alt="" width={40} height={40} className="listener-profile-track-art" />
                  <span className="listener-profile-track-copy"><strong>{track.title}</strong><small>{track.artist}</small></span>
                  <em>{plays} {plays === 1 ? "play" : "plays"}</em>
                  <span className="listener-profile-play-icon"><Play size={15} fill="currentColor" aria-hidden="true" /></span>
                </button>
              ))}
            </div>
          ) : <p className="listener-profile-empty">Your top tracks will appear after LUMA records some listens.</p>}
          {signatureArtists.length > 0 && <div className="listener-profile-artist-chips" aria-label="Artists that shape your sound">
            {signatureArtists.map((artist) => <button type="button" key={artist} onClick={() => onOpenArtist(artist)}>{artist}</button>)}
          </div>}
        </section>

        <section className="listener-profile-panel listener-profile-frequency" aria-label="Frequency breakdown">
          <header className="listener-profile-panel-heading"><div><p>{totalPlays.toLocaleString()} saved plays</p><h2>Frequency breakdown</h2></div><AudioLines size={18} aria-hidden="true" /></header>
          {frequencyBreakdown.length ? (
            <div className="listener-profile-frequency-list">
              {frequencyBreakdown.map((item) => (
                <div className="listener-profile-frequency-row" key={item.genre}>
                  <div className="listener-profile-frequency-label"><strong>{item.genre}</strong><small>{item.plays.toLocaleString()} {item.plays === 1 ? "play" : "plays"} · {item.tracks} {item.tracks === 1 ? "track" : "tracks"}</small></div>
                  <span className="listener-profile-frequency-track" role="progressbar" aria-label={`${item.genre} listening share`} aria-valuemin={0} aria-valuemax={100} aria-valuenow={item.percentage}>
                  <motion.span initial={{ width: 0 }} animate={{ width: `${item.percentage}%` }} transition={{ duration: 0.35, ease: [0.16, 1, 0.3, 1] }} style={{ "--frequency-color": frequencyColor } as CSSProperties} />
                  </span>
                  <span className="listener-profile-frequency-percent">{item.percentage}%</span>
                </div>
              ))}
            </div>
          ) : <p className="listener-profile-empty">Your listening breakdown will appear after LUMA records some plays.</p>}
          <div className="listener-profile-playlists">
            <div className="listener-profile-playlists-heading"><span>Playlists on your profile</span><button type="button" onClick={onOpenLibrary}>Open library <ChevronRight size={14} /></button></div>
            {playlists.length ? <div className="listener-profile-playlist-chips">
              {playlists.slice(0, 4).map((playlist) => {
                const firstTrack = playlist.tracks[0];
                return <button type="button" key={playlist.id} onClick={() => onOpenPlaylist(playlist.id)}>
                  {firstTrack ? <CoverArt cover={firstTrack.cover} videoId={firstTrack.videoId} alt="" width={30} height={30} className="listener-profile-playlist-art" /> : <Disc3 size={17} aria-hidden="true" />}
                  <span><strong>{playlist.name}</strong><small>{playlist.tracks.length} {playlist.tracks.length === 1 ? "song" : "songs"}</small></span>
                  <ChevronRight size={14} aria-hidden="true" />
                </button>;
              })}
            </div> : <p className="listener-profile-empty">Create a playlist and it will appear here.</p>}
          </div>
        </section>
      </div>

      <section className="listener-profile-panel listener-profile-family" aria-label="Listener profiles on this device">
        <header className="listener-profile-panel-heading">
          <div><p>Separate libraries for everyone</p><h2>Listener profiles on this device</h2></div>
          <button type="button" onClick={onManageListeners} aria-label="Manage listeners and sync"><Settings2 size={17} /></button>
        </header>
        <div className="listener-profile-listeners">
          {listenerProfiles.slice(0, 7).map((profile) => {
            const active = profile.id === activeProfileId;
            return <button type="button" key={profile.id} className={active ? "active" : ""} style={{ "--listener-accent": profile.profileAccent || accent } as CSSProperties} onClick={() => !active && onSwitchListener(profile.id)} aria-current={active ? "true" : undefined} aria-label={`${profile.name}${active ? ", current listener" : ", switch listener"}`}>
              <span className="listener-profile-listener-avatar"><ListenerAvatar src={profile.avatarDataUrl || ""} name={profile.name} size={40} accent={profile.profileAccent || accent} fallbackMascotId={mascots[0]?.id} /></span>
              <span className="listener-profile-listener-copy"><strong>{profile.name}</strong><small>{active ? "Current listener" : profile.familySynced ? "Synced with Google" : "On this device"}</small></span>
              {active ? <Check size={16} aria-hidden="true" /> : <ChevronRight size={16} aria-hidden="true" />}
            </button>;
          })}
          {!listenerProfiles.length && <p className="listener-profile-empty">Listener profiles will appear here.</p>}
        </div>
        <div className="listener-profile-family-actions">
          <button type="button" onClick={onManageListeners}><Plus size={15} /> New listener</button>
          <button type="button" onClick={onManageListeners}><Settings2 size={15} /> Manage listeners and sync</button>
        </div>
      </section>
    </section>
  );
}
