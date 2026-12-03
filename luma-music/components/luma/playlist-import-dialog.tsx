"use client";

import { useEffect, useState } from "react";
import { Check, Heart, LoaderCircle, Music2, Search, UploadCloud, X } from "lucide-react";

import { Button } from "@/components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import { importPlaylistFromUrl, playlistMatchKey, retryUnmatchedPlaylistMatches, type ImportedPlaylist } from "@/features/music/data/playlist-import";
import { fetchYouTubeLikedSongs, type YouTubeLikesImportPreview, type YouTubeLikesProgress } from "@/features/music/data/youtube-liked-songs";
import type { Track } from "@/features/music/domain/models";
import { googleSignInErrorMessage, preloadGoogleSignIn, requestYouTubeMusicReadAccess } from "@/features/music/lib/google-sign-in";

type PlaylistImportDialogProps = {
  open: boolean;
  darkMode: boolean;
  onOpenChange: (open: boolean) => void;
  onSave: (playlist: ImportedPlaylist) => void;
  onImportYouTubeLikes: (tracks: Track[], accountEmail: string) => void;
  expectedGoogleEmail: string;
  existingTracks: Track[];
  existingLikedIds: string[];
};

const fieldStyle = (darkMode: boolean) => darkMode
  ? "border-zinc-700 bg-zinc-900 text-zinc-100 placeholder:text-zinc-500 focus:border-zinc-500"
  : "border-zinc-300 bg-white text-zinc-900 placeholder:text-zinc-400 focus:border-zinc-500";

export function PlaylistImportDialog({ open, darkMode, onOpenChange, onSave, onImportYouTubeLikes, expectedGoogleEmail, existingTracks, existingLikedIds }: PlaylistImportDialogProps) {
  const [url, setUrl] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [result, setResult] = useState<ImportedPlaylist | null>(null);
  const [likesBusy, setLikesBusy] = useState(false);
  const [googleReady, setGoogleReady] = useState(false);
  const [googleLoadError, setGoogleLoadError] = useState("");
  const [likesProgress, setLikesProgress] = useState<YouTubeLikesProgress | null>(null);
  const [likesError, setLikesError] = useState("");
  const [likesPreview, setLikesPreview] = useState<YouTubeLikesImportPreview | null>(null);
  const [retryBusy, setRetryBusy] = useState(false);
  const [retryProgress, setRetryProgress] = useState({ completed: 0, total: 0 });
  const [retryError, setRetryError] = useState("");
  const [retryAttemptedKeys, setRetryAttemptedKeys] = useState<string[]>([]);
  const [recoveredSongCount, setRecoveredSongCount] = useState(0);

  useEffect(() => {
    if (!open) return;
    let active = true;
    setGoogleReady(false);
    setGoogleLoadError("");
    void preloadGoogleSignIn().then(() => {
      if (active) setGoogleReady(true);
    }).catch((cause: unknown) => {
      if (active) setGoogleLoadError(googleSignInErrorMessage(cause));
    });
    return () => { active = false; };
  }, [open]);

  const handleOpenChange = (nextOpen: boolean) => {
    if (!nextOpen && (busy || likesBusy || retryBusy)) return;
    if (!nextOpen) {
      setUrl("");
      setError("");
      setResult(null);
      setLikesError("");
      setLikesPreview(null);
      setLikesProgress(null);
      setRetryError("");
      setRetryProgress({ completed: 0, total: 0 });
      setRetryAttemptedKeys([]);
      setRecoveredSongCount(0);
    }
    onOpenChange(nextOpen);
  };

  const loadYouTubeLikes = async () => {
    setLikesBusy(true);
    setLikesError("");
    setLikesPreview(null);
    setLikesProgress(null);
    try {
      const grant = await requestYouTubeMusicReadAccess(expectedGoogleEmail);
      const preview = await fetchYouTubeLikedSongs({
        accessToken: grant.accessToken,
        accountEmail: grant.email,
        existingTracks,
        existingLikedIds,
        onProgress: setLikesProgress,
        signal: AbortSignal.timeout(5 * 60 * 1000),
      });
      setLikesPreview(preview);
    } catch (cause) {
      setLikesError(googleSignInErrorMessage(cause));
    } finally {
      setLikesBusy(false);
      setLikesProgress(null);
    }
  };

  const submit = async () => {
    if (busy || likesBusy || retryBusy) return;
    if (!url.trim()) {
      setError("Paste a Spotify track or playlist link, or a YouTube Music track or playlist link.");
      return;
    }
    setBusy(true);
    setError("");
    setResult(null);
    setRetryError("");
    setRetryAttemptedKeys([]);
    setRecoveredSongCount(0);
    try {
      setResult(await importPlaylistFromUrl(url));
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "Luma could not read that playlist.");
    } finally {
      setBusy(false);
    }
  };

  const retryMissingMatches = async () => {
    if (!result || retryBusy) return;
    setRetryBusy(true);
    setRetryError("");
    setRetryProgress({ completed: 0, total: Math.min(50, retryableCount) });
    try {
      const retried = await retryUnmatchedPlaylistMatches(result, retryAttemptedKeys, setRetryProgress);
      setResult(retried.playlist);
      setRetryAttemptedKeys((current) => [...new Set([...current, ...retried.attemptedKeys])]);
      setRecoveredSongCount((current) => current + retried.recoveredCount);
      if (retried.failedSearchCount) {
        setRetryError(`Luma could not reach the catalog for ${retried.failedSearchCount} track${retried.failedSearchCount === 1 ? "" : "s"}. Those tracks can be retried.`);
      } else if (!retried.recoveredCount && retried.searchedCount) {
        setRetryError(`Luma searched ${retried.searchedCount} more tracks but found no confident match. Try another batch or leave them out.`);
      }
    } catch (cause) {
      setRetryError(cause instanceof Error ? cause.message : "Luma could not retry the missing matches.");
    } finally {
      setRetryBusy(false);
    }
  };

  const surface = darkMode ? "border-zinc-800 bg-zinc-950 text-zinc-100" : "border-zinc-200 bg-white text-zinc-900";
  const subdued = darkMode ? "text-zinc-400" : "text-zinc-600";
  const retryableCount = result?.unmatched.filter((track) => !retryAttemptedKeys.includes(playlistMatchKey(track))).length || 0;

  return (
    <Dialog open={open} onOpenChange={handleOpenChange}>
      <DialogContent className={`w-[calc(100%-1rem)] max-w-xl rounded-lg border p-0 shadow-2xl ${surface}`}>
        <div className="grid max-h-[min(88dvh,720px)] grid-rows-[auto_1fr_auto]">
          <DialogHeader className={`border-b p-5 text-left sm:p-6 ${darkMode ? "border-zinc-800" : "border-zinc-200"}`}>
            <div className={`mb-3 grid size-10 place-items-center rounded-md border ${darkMode ? "border-zinc-700 bg-zinc-900 text-zinc-300" : "border-zinc-300 bg-zinc-100 text-zinc-700"}`}><UploadCloud size={19} /></div>
            <DialogTitle className="text-xl tracking-tight">Bring music to Luma</DialogTitle>
            <DialogDescription className={subdued}>
              Paste a Spotify track or playlist, or a YouTube Music track or playlist. Luma matches playable songs and saves them in your library.
            </DialogDescription>
          </DialogHeader>

          <div className="grid content-start gap-4 overflow-y-auto p-5 sm:p-6">
            <section className={`grid gap-3 rounded-md border p-4 ${darkMode ? "border-zinc-800 bg-zinc-900/60" : "border-zinc-200 bg-zinc-50"}`} aria-label="Import YouTube Music likes">
              <div className="flex items-start gap-3">
                <span className={`grid size-9 shrink-0 place-items-center rounded-md border ${darkMode ? "border-zinc-800 bg-zinc-950 text-zinc-300" : "border-zinc-200 bg-white text-zinc-700"}`}><Heart size={18} /></span>
                <div className="min-w-0">
                  <h3 className="text-sm font-semibold">Import liked songs from YouTube Music</h3>
                  <p className={`mt-1 text-xs leading-relaxed ${subdued}`}>Read your Google likes privately. Luma includes music videos and skips other video categories; Google access is read-only.</p>
                </div>
              </div>

              {likesBusy && <div className={`flex items-center gap-3 rounded-md border p-3 text-xs ${darkMode ? "border-zinc-800 bg-zinc-950/70" : "border-zinc-200 bg-white"}`} role="status">
                <LoaderCircle className="animate-spin text-zinc-400" size={16} />
                <span>{`Reading liked songs${likesProgress?.total ? ` · ${likesProgress.completed} of ${likesProgress.total}` : "…"}`}</span>
              </div>}

              {(googleLoadError || likesError) && <p className={`rounded-md border p-3 text-xs ${darkMode ? "border-zinc-700 bg-zinc-950 text-zinc-300" : "border-zinc-300 bg-white text-zinc-700"}`} role="alert">{likesError || googleLoadError}</p>}

              {likesPreview && <div className="grid gap-3" aria-live="polite">
                <div className={`grid grid-cols-2 gap-2 text-xs sm:grid-cols-3 ${subdued}`}>
                  <span className="rounded border border-current/15 p-2"><strong className={darkMode ? "text-zinc-100" : "text-zinc-900"}>{likesPreview.readCount}</strong> of {likesPreview.sourceCount} likes read</span>
                  <span className="rounded border border-current/15 p-2"><strong className={darkMode ? "text-zinc-100" : "text-zinc-900"}>{likesPreview.songs.length}</strong> music tracks</span>
                  <span className="rounded border border-current/15 p-2"><strong className={darkMode ? "text-zinc-100" : "text-zinc-900"}>{likesPreview.newSongs.length}</strong> new to Luma</span>
                  <span className="rounded border border-current/15 p-2"><strong className={darkMode ? "text-zinc-100" : "text-zinc-900"}>{likesPreview.alreadyLikedCount}</strong> already liked</span>
                  <span className="rounded border border-current/15 p-2"><strong className={darkMode ? "text-zinc-100" : "text-zinc-900"}>{likesPreview.nonMusicCount}</strong> non-music skipped</span>
                  <span className="rounded border border-current/15 p-2"><strong className={darkMode ? "text-zinc-100" : "text-zinc-900"}>{likesPreview.duplicateCount + likesPreview.unavailableCount}</strong> duplicate/unavailable</span>
                </div>
                {likesPreview.truncated && <p className={`rounded-md border p-3 text-xs ${darkMode ? "border-zinc-700 bg-zinc-950 text-zinc-300" : "border-zinc-300 bg-white text-zinc-700"}`}>Google reported more liked videos than Luma could read. Some may be unavailable or hidden; refresh the import to try again.</p>}
                <p className={`text-[11px] ${subdued}`}>Google account: <strong className={darkMode ? "text-zinc-200" : "text-zinc-800"}>{likesPreview.accountEmail}</strong></p>
                {likesPreview.songs.length > 0 && <ul className={`grid max-h-32 gap-2 overflow-y-auto rounded border p-2 text-xs ${darkMode ? "border-zinc-800" : "border-zinc-200"}`}>
                  {likesPreview.songs.slice(0, 8).map((track) => <li key={track.videoId} className="truncate"><strong>{track.title}</strong><span className={`ml-1 ${subdued}`}>· {track.artist}</span></li>)}
                  {likesPreview.songs.length > 8 && <li className={subdued}>and {likesPreview.songs.length - 8} more songs</li>}
                </ul>}
                {likesPreview.songs.length === 0 && <p className={`text-xs ${subdued}`}>No music-category likes were found for this account.</p>}
                <div className="flex flex-wrap justify-end gap-2">
                  <Button type="button" variant="outline" size="sm" onClick={() => void loadYouTubeLikes()} disabled={likesBusy || busy}>Refresh likes</Button>
                  <Button type="button" size="sm" onClick={() => { onImportYouTubeLikes(likesPreview.newSongs, likesPreview.accountEmail); handleOpenChange(false); }} disabled={likesBusy || busy || !likesPreview.newSongs.length}><Heart size={15} />Import {likesPreview.newSongs.length} new songs</Button>
                </div>
              </div>}

              {!likesPreview && !likesBusy && <div className="flex flex-wrap items-center justify-between gap-2">
                <p className={`text-[11px] ${subdued}`}>{expectedGoogleEmail ? `Using ${expectedGoogleEmail}` : "Choose the Google account that has your likes."}</p>
                <Button type="button" size="sm" onClick={() => void loadYouTubeLikes()} disabled={busy || (!googleReady && !googleLoadError)}><Heart size={15} />{googleReady || googleLoadError ? "Read my likes" : "Preparing Google…"}</Button>
              </div>}
            </section>

            <div className={`flex items-center gap-3 text-[10px] font-semibold uppercase tracking-[.14em] ${subdued}`}><span className="h-px flex-1 bg-current/20" />Or import a link<span className="h-px flex-1 bg-current/20" /></div>

            <label className="grid gap-2 text-xs font-semibold">
              <span>Music link</span>
              <input
                type="url"
                value={url}
                onChange={(event) => { setUrl(event.target.value); setError(""); setResult(null); }}
                onKeyDown={(event) => { if (event.key === "Enter" && !busy && !likesBusy && !retryBusy) void submit(); }}
                disabled={busy || likesBusy || retryBusy}
                placeholder="Spotify track or playlist URL, or YouTube Music track / playlist URL"
                className={`h-11 min-w-0 rounded-md border px-3 text-sm outline-none transition-colors ${fieldStyle(darkMode)}`}
                autoFocus
              />
            </label>

            <p className={`text-xs leading-relaxed ${subdued}`}>
              Spotify imports use public track details and match them to Luma’s playable catalog. Spotify audio is not copied. A single Spotify or YouTube Music track is saved as a one-song playlist.
            </p>

            {busy && <div className={`flex items-center gap-3 rounded-md border p-3 text-sm ${darkMode ? "border-zinc-800 bg-zinc-900/70" : "border-zinc-200 bg-zinc-50"}`} role="status">
              <LoaderCircle className="animate-spin text-lime-300" size={17} />
              <span>Reading music details and matching playable tracks. Large playlists may take a few minutes; keep Luma open.</span>
            </div>}

            {error && <p className="rounded-md border border-red-900/60 bg-red-950/30 p-3 text-sm text-red-300" role="alert">{error}</p>}

            {result && <section className={`grid gap-3 rounded-md border p-4 ${darkMode ? "border-zinc-800 bg-zinc-900/60" : "border-zinc-200 bg-zinc-50"}`} aria-live="polite">
              <div className="flex items-start gap-3">
                <span className={`grid size-9 shrink-0 place-items-center rounded-md border ${darkMode ? "border-zinc-800 bg-zinc-950 text-zinc-300" : "border-zinc-200 bg-white text-zinc-700"}`}><Music2 size={18} /></span>
                <div className="min-w-0 flex-1"><h3 className="truncate text-sm font-semibold">{result.name}</h3><p className={`mt-1 text-xs ${subdued}`}>{result.tracks.length} of {result.sourceTrackCount} {result.sourceTrackCount === 1 ? "track" : "tracks"} matched · {result.provider === "spotify" ? "Spotify" : "YouTube Music"}{result.sourceType === "track" ? " single" : " playlist"}</p></div>
                {result.tracks.length > 0 && <Check className={`mt-1 shrink-0 ${subdued}`} size={17} />}
              </div>
              <p className={`text-xs leading-relaxed ${subdued}`}>
                Checked {result.checkedTrackCount}: {result.tracks.length} imported · {result.unmatchedCount} not found · {result.duplicateCount} duplicates · {result.unavailableCount} unavailable · {result.unsupportedCount} unsupported.
              </p>
              {recoveredSongCount > 0 && <p className={`rounded-md border p-3 text-xs ${darkMode ? "border-zinc-700 bg-zinc-950 text-zinc-300" : "border-zinc-300 bg-white text-zinc-700"}`}>Luma recovered {recoveredSongCount} song{recoveredSongCount === 1 ? "" : "s"} with a second catalog search. Recovered tracks are placed after the initial matches because the source did not provide their original playlist positions.</p>}
              {retryableCount > 0 && <div className="flex flex-wrap items-center justify-between gap-3 rounded-md border border-current/15 p-3">
                <p className={`min-w-0 flex-1 text-xs ${subdued}`}>{retryBusy ? `Searching catalog · ${retryProgress.completed} of ${retryProgress.total}` : `${retryableCount} not-found tracks can be searched again in Luma's catalog.`}</p>
                <Button type="button" variant="outline" size="sm" onClick={() => void retryMissingMatches()} disabled={retryBusy || busy || likesBusy}><Search size={15} />{retryBusy ? "Searching…" : "Search missing tracks"}</Button>
              </div>}
              {retryError && <p className={`rounded-md border p-3 text-xs ${darkMode ? "border-zinc-700 bg-zinc-950 text-zinc-300" : "border-zinc-300 bg-white text-zinc-700"}`} role="status">{retryError}</p>}
              {result.unprocessedTrackCount > 0 && <p className="rounded-md border border-amber-800/60 bg-amber-950/25 p-3 text-xs text-amber-200">
                {result.unprocessedTrackCount} source tracks were not returned by the provider, so Luma could not inspect or import them. They are not being counted as “not found.”
              </p>}
              {result.accountingGapCount > 0 && <p className="rounded-md border border-red-900/60 bg-red-950/30 p-3 text-xs text-red-300">
                The provider returned {result.checkedTrackCount} entries, but {result.accountingGapCount} could not be classified. Nothing was silently marked as imported.
              </p>}
              {result.truncated && <p className={`text-xs ${subdued}`}>{result.checkedTrackCount >= 2000
                ? `Luma’s import limit is 2,000 tracks per playlist. Checked ${result.checkedTrackCount} of ${result.sourceTrackCount} source tracks.`
                : `The source returned ${result.checkedTrackCount} of ${result.sourceTrackCount} tracks. This import is incomplete; try again later or split the playlist.`}</p>}
              {([
                { title: "Not found", count: result.unmatchedCount, items: result.unmatched },
                { title: "Unavailable from source", count: result.unavailableCount, items: result.unavailable },
                { title: "Not supported", count: result.unsupportedCount, items: result.unsupported },
                { title: "Already in this playlist", count: result.duplicateCount, items: result.duplicates },
              ] as const).filter((section) => section.count > 0).map((section) => <details key={section.title} className={`group rounded-md border p-3 ${darkMode ? "border-zinc-800" : "border-zinc-200"}`}>
                <summary className="cursor-pointer list-none text-xs font-semibold marker:hidden">{section.count} {section.title.toLowerCase()} <span className={`font-normal ${subdued}`}>(show details)</span></summary>
                <ul className={`mt-3 grid max-h-36 gap-2 overflow-y-auto text-xs ${subdued}`}>
                  {section.items.map((track, index) => <li className="flex min-w-0 gap-2" key={`${track.title}-${track.artist}-${index}`}><X className="mt-0.5 shrink-0" size={13} /><span className="min-w-0"><strong className={darkMode ? "text-zinc-200" : "text-zinc-800"}>{track.title || "Track name unavailable"}</strong>{track.artist && ` · ${track.artist}`}{track.reason && <span className="block opacity-75">{track.reason}</span>}</span></li>)}
                  {section.count > section.items.length && <li className="opacity-75">The provider returned details for {section.items.length} of {section.count} items.</li>}
                  {section.items.length === 0 && <li>Details were not provided for these tracks.</li>}
                </ul>
              </details>)}
              {result.tracks.length === 0 && <p className={`text-xs ${subdued}`}>No Luma playlist was created because none of these tracks has a playable match in Luma’s catalog yet.</p>}
            </section>}
          </div>

          <div className={`flex flex-col-reverse gap-2 border-t p-4 sm:flex-row sm:justify-end sm:p-5 ${darkMode ? "border-zinc-800" : "border-zinc-200"}`}>
              <Button type="button" variant="outline" onClick={() => handleOpenChange(false)} disabled={busy || likesBusy || retryBusy}>Cancel</Button>
            {!result ? <Button type="button" onClick={() => void submit()} disabled={busy || likesBusy || retryBusy || !url.trim()}><UploadCloud size={16} />{busy ? "Importing…" : "Find songs"}</Button> : <Button type="button" onClick={() => onSave(result)} disabled={busy || likesBusy || retryBusy || !result.tracks.length}><Check size={16} />Save playlist</Button>}
          </div>
        </div>
      </DialogContent>
    </Dialog>
  );
}
