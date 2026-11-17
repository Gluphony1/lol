"use client";

import { useEffect, useState } from "react";
import { Check, LoaderCircle, Music2, UploadCloud, X } from "lucide-react";

import { Button } from "@/components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import { importPlaylistFromUrl, type ImportedPlaylist } from "@/features/music/data/playlist-import";

type PlaylistImportDialogProps = {
  open: boolean;
  darkMode: boolean;
  onOpenChange: (open: boolean) => void;
  onSave: (playlist: ImportedPlaylist) => void;
};

const fieldStyle = (darkMode: boolean) => darkMode
  ? "border-zinc-700 bg-zinc-900 text-zinc-100 placeholder:text-zinc-500 focus:border-zinc-500"
  : "border-zinc-300 bg-white text-zinc-900 placeholder:text-zinc-400 focus:border-zinc-500";

export function PlaylistImportDialog({ open, darkMode, onOpenChange, onSave }: PlaylistImportDialogProps) {
  const [url, setUrl] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [result, setResult] = useState<ImportedPlaylist | null>(null);

  useEffect(() => {
    if (!open) {
      setUrl("");
      setError("");
      setResult(null);
      setBusy(false);
    }
  }, [open]);

  const submit = async () => {
    if (!url.trim()) {
      setError("Paste a Spotify track or playlist link, or a YouTube Music track or playlist link.");
      return;
    }
    setBusy(true);
    setError("");
    setResult(null);
    try {
      setResult(await importPlaylistFromUrl(url));
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "Luma could not read that playlist.");
    } finally {
      setBusy(false);
    }
  };

  const surface = darkMode ? "border-zinc-800 bg-zinc-950 text-zinc-100" : "border-zinc-200 bg-white text-zinc-900";
  const subdued = darkMode ? "text-zinc-400" : "text-zinc-600";

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className={`w-[calc(100%-1rem)] max-w-xl rounded-lg border p-0 shadow-2xl ${surface}`}>
        <div className="grid max-h-[min(88dvh,720px)] grid-rows-[auto_1fr_auto]">
          <DialogHeader className={`border-b p-5 text-left sm:p-6 ${darkMode ? "border-zinc-800" : "border-zinc-200"}`}>
            <div className="mb-3 grid size-10 place-items-center rounded-md border border-lime-400/25 bg-lime-300/10 text-lime-300"><UploadCloud size={19} /></div>
            <DialogTitle className="text-xl tracking-tight">Bring music to Luma</DialogTitle>
            <DialogDescription className={subdued}>
              Paste a Spotify track or playlist, or a YouTube Music track or playlist. Luma matches playable songs and saves them in your library.
            </DialogDescription>
          </DialogHeader>

          <div className="grid content-start gap-4 overflow-y-auto p-5 sm:p-6">
            <label className="grid gap-2 text-xs font-semibold">
              <span>Music link</span>
              <input
                type="url"
                value={url}
                onChange={(event) => { setUrl(event.target.value); setError(""); setResult(null); }}
                onKeyDown={(event) => { if (event.key === "Enter" && !busy) void submit(); }}
                disabled={busy}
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
                <span className="grid size-9 shrink-0 place-items-center rounded-md bg-lime-300/10 text-lime-300"><Music2 size={18} /></span>
                <div className="min-w-0 flex-1"><h3 className="truncate text-sm font-semibold">{result.name}</h3><p className={`mt-1 text-xs ${subdued}`}>{result.tracks.length} of {result.sourceTrackCount} {result.sourceTrackCount === 1 ? "track" : "tracks"} matched · {result.provider === "spotify" ? "Spotify" : "YouTube Music"}{result.sourceType === "track" ? " single" : " playlist"}</p></div>
                {result.tracks.length > 0 && <Check className="mt-1 shrink-0 text-lime-300" size={17} />}
              </div>
              <p className={`text-xs leading-relaxed ${subdued}`}>
                Checked {result.checkedTrackCount}: {result.tracks.length} imported · {result.unmatchedCount} not found · {result.duplicateCount} duplicates · {result.unavailableCount} unavailable · {result.unsupportedCount} unsupported.
              </p>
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
            <Button type="button" variant="outline" onClick={() => onOpenChange(false)} disabled={busy}>Cancel</Button>
            {!result ? <Button type="button" onClick={() => void submit()} disabled={busy || !url.trim()}><UploadCloud size={16} />{busy ? "Importing…" : "Find songs"}</Button> : <Button type="button" onClick={() => onSave(result)} disabled={!result.tracks.length}><Check size={16} />Save playlist</Button>}
          </div>
        </div>
      </DialogContent>
    </Dialog>
  );
}
