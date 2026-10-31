# Luma Flutter adaptation

The Android app is a native Flutter client of the existing Luma backend. It should match the website's user capabilities and adapt its navigation/layout to window width; it must not use a WebView as a substitute for the native app.

## Delivery phases

1. **Shared transport and identity** — stable device identity, API session handling, Google Sign-In, listener profiles, cloud library reads/writes, and a durable retry queue for offline mutations. Merge local likes/history/playlists with the selected server profile instead of replacing either side.
2. **Search and catalog parity** — debounced mixed-result suggestions while typing, recent searches, keyboard navigation, full result paging, album/artist detail, dynamic mood genres, and the website's ranking/recommendation inputs.
3. **Music experience** — persistent queue and listening sequence, deduplicated refill, history/back/forward, DJ transition behavior, player state/lyrics, and Android background/media-session playback.
4. **Library and community** — local playlist editing, cover/description, publish/unpublish, browse/play community playlists, profile customization, and ticket submission to the existing report inbox. Preserve drafts/actions offline and retry them safely.
5. **Device integrations and polish** — Android MediaStore audio, adaptive phone/tablet navigation, reduced-motion-aware transitions, and emulator/device verification. TV and casting are out of scope for the current pass.

## Acceptance checks

- Google identity and listener profiles restore the same cloud library on a second device; offline writes survive restart and sync without losing newer remote data.
- Search suggestions appear before submission and can open songs, artists, and albums; the final results retain the site's ranking and load-more behavior.
- Queue actions preserve current/previous/next indexes, do not duplicate tracks, and replenish recommendations without blocking the active song.
- Public playlists and reports use the existing backend endpoints and are visible on the website after syncing.
- Downloaded/device audio continues with the app backgrounded and system media controls remain in sync.
- The UI passes compact, medium, and expanded window checks. TV and casting are deferred.

## Current status — in progress

### 2026-10-28 parity pass

- The Android Browse feed now requests recommendations from up to five artists weighted from synced listening history, likes, playlists, and the active song. Search results remain separate from the personalized feed.
- Browse exposes Shuffle play and the artist rail is based on listening taste. The full player and track action menu both expose a direct Add to playlist flow.
- The listening sequence keeps seven recommended tracks ahead automatically; this is a forward buffer, not an eight-song lifetime cap. It refills without the previous eight-second delay, and the queue has an explicit Add 7 action for more songs. Drag handles reorder upcoming tracks; the first row is what plays next.
- Android Back now unwinds playlist navigation predictably: from a selected playlist it returns to the playlist collection, and from Library it returns to Browse before the app can exit. This prevents the root route from being popped while the playlist detail state is active.
- More → Send a report submits tickets to the existing website inbox and retries queued reports when online. Screenshot attachment is still unavailable in the Android report form.
- Fixed the two attached website tickets: playlist-detail cover sizing no longer gets its 164 px cap overridden by a later CSS rule, and Share song now copies a Luma Songs search link instead of a YouTube Music URL. Ticket statuses were not changed. The local Docker website was rebuilt and is healthy; this is not a Git push or a public production deployment.
- This pass is verified below. Cross-device conflict behavior and an airplane-mode retry round trip still need a real second-device/offline run; Android report screenshot attachment is not implemented.

- **Shared transport and identity:** Google Sign-In/session, listener profiles, server library read/write, per-profile local storage, profile photo/color editing, and retry queues for profile snapshots, reports, and playlist publication are implemented. Like/unlike events merge by timestamp across web and Flutter so an old offline copy cannot restore a removed like. Google sign-in and a cloud library pull have worked on the connected emulator; cross-device conflict behavior still needs a real run with two signed-in devices.
- **Search and catalog:** Mixed song/artist/album suggestions, a 320 ms debounce, cache, full search, and audio warmup are implemented. On the Android emulator, typing `shawn mendez` opened eight live suggestions including Shawn Mendes tracks and the artist. A query without a catalog match correctly offers full search instead of fabricating suggestions. Album/artist detail parity and search ranking parity still need a focused pass. Earlier profiling measured the first `/prepare` at 3.9 s and the warmed `/stream` at 249 ms.
- **Music experience:** The listening sequence persists its active index, supports “Play next”, removal, clearing, reorder, previous/next without wrapping, and asynchronously replenishes seven future songs. DJ Mix now preloads the next item and crossfades over six seconds, then hands off playback metadata and position. On the emulator, the queue advanced through multiple Skrillex tracks; pausing shortly after a DJ handoff produced Android `PAUSED` state, and resuming continued the incoming song from the same point. A real audio loopback test and repeated transitions on a physical phone remain outstanding. Background media controls are wired; verify a locked-screen/background session on hardware. Cold first play can still take around 2–4 s on tested tracks unless prewarmed.
- **Library and community:** Local playlist editing, cover/description, publish/unpublish, community playlist browsing/playback, profile customization, and report submission to the existing backend are wired. Flutter tests now cover offline snapshot restoration, merging another device's likes, report retries without duplicate concurrent sends, and preservation of enqueues made during a flush. The live website's public playlist index and detail endpoints returned valid data over LAN and Tailscale. Backend report and playlist authorization tests pass against temporary stores. A real airplane-mode round trip with the app and a real report submission remain unverified; no test report was added to the live inbox.
- **Device integrations and layout:** Android MediaStore reads downloaded audio, including files not tagged as music, and offline playback is present. Compact phone navigation and width-based rail/drawer layouts are implemented; a 2400×1350 emulator pass confirmed expanded navigation and a persistent player without overflow. TV and casting are intentionally deferred for this pass.

## Latest verification

- 2026-10-28 parity build: `flutter analyze --no-pub` — clean; `flutter build apk --debug` — succeeded as version `0.6.7` / code `19`; installed and launched on `emulator-5554`. Browse rendered personalized recommendations after loading, with a visible Shuffle play action. The player showed seven upcoming songs, and the queue displayed Add 7 plus reorder handles. This was a UI check; Add 7 and drag reorder were not exercised end-to-end.
- 2026-10-28 playlist-back fix: `flutter analyze --no-pub` — clean; `flutter build apk --debug` — succeeded as version `0.6.8` / code `20`; installed over the existing emulator app without clearing its data. Selected a saved playlist and pressed Android Back: it returned to the collection, then returned to Browse on the next press. No Flutter assertion appeared in the captured device log. The create-and-back path was verified through the same selected-playlist navigation state, without adding test data to the user library.
- Local website deployment: `docker compose up -d --build web` completed; web and backend containers report healthy and PostgreSQL remained healthy. The playlist-cover and share-link fixes are in the local container.

- `flutter analyze --no-pub` — clean.
- `flutter test` — 3 profile-sync/outbox tests passed, including simulated offline relaunch and concurrent report enqueue/flush.
- `python -m unittest discover -s local-backend/tests -v` — 44 backend tests passed using temporary test data.
- Live read-only playlist check — 2 public playlists listed from both `http://127.0.0.1:8787` and the Tailscale website; both detail responses had playable track data.
- `flutter build apk --debug --build-name=0.6.3 --build-number=14` — succeeded; installed on `emulator-5554`, opened Browse, and confirmed package version 0.6.3.
- `flutter build apk --debug --build-name=0.6.2 --build-number=13` — succeeded; installed on the Android emulator and opened to Browse.
- APK manifest inspection confirmed the optional Leanback feature, `LEANBACK_LAUNCHER` intent, touchscreen-optional flag, and TV banner resource.
- Emulator manual checks: `shawn mendez` shows eight song/artist suggestions; DJ Mix advanced several queued tracks; a pause during a handoff left Android media state paused and resume continued the incoming song from its current position.
- Background check: after returning to Android Home, the media session remained `PLAYING` with the current title; returning to Luma and pausing changed it to `PAUSED`. Playback was left paused in the emulator.

The APK work is not complete. Continue against the acceptance checks above, and mark each item complete only after verifying it on Android and against the website/backend where applicable.

## Offline queue and playback review — 2026-10-31

### Findings and changes in this pass

- The listening queue, current track, and active queue index are stored in local preferences per listener profile. Queue writes are serialized so a slower earlier save cannot overwrite a newer queue. The app saves again when Android backgrounds it, and offline queue entries are rebound to the currently installed Luma download on restore; missing downloads are discarded safely.
- Cloud snapshots no longer publish an empty online queue while a local/offline session is active, and applying a cloud snapshot does not replace a local playback queue. This addressed the local-vs-cloud queue erasure path.
- Offline queue refill now runs with DJ Mix either on or off, keeps at least seven future tracks when the local library has enough tracks, deduplicates entries, preserves the current and previous position, and only selects from the active source (`offline` downloads or `device` audio). Moving to an online track removes local-only entries from its playback sequence.
- Track completion is guarded against duplicate advancement. The audio service can notify listeners while stopping its standby player even though the old primary track is still complete; without the guard, that notification could advance twice or leave the queue out of step.
- The queue restore behavior and cloud-snapshot protection have automated tests. The APK was installed on the connected phone, but a live local-track → next-track → relaunch test was not run because the phone was in WhatsApp and remote interaction was not available. These changes are therefore code- and unit-validated, not yet confirmed by real playback on that phone.
- Playback stages now emit timing logs for source resolution, backend response, upstream response/first audio chunk, player buffer readiness, standby readiness, handoff, and first position progress. Historical measurements from 2026-10-28 were 3.9 s for a cold `/prepare` and 249 ms for a warmed `/stream`; no comparable before/after measurement was captured in this pass, so online transition speed is not claimed as fixed.

### Current mobile navigation and recommended organization

```text
Current phone navigation                 Recommended information architecture
Browse ─ personalized rows               Browse ─ Suggestions, Recent, Artists,
Search ─ mixed suggestions/results                  Albums, Moods
Library ─ playlists, likes, downloads,    Search ─ mixed suggestions, then typed
          device audio, recent                       Songs / Albums / Artists
More ─ account, profile, reports,         Library ─ Playlists, Liked, Recent,
       settings                                     Downloads, On this device
Now Playing ─ global player/queue         Profile ─ listener switcher, Google,
                                                      preferences, reports
                                          Now Playing ─ persistent player, lyrics,
                                                         queue and DJ Mix
```

Keep Browse and Search separate: tapping a genre should open a curated genre feed instead of changing the search query. Catalog detail pages should remain reachable from search and artist/album rows. Library collections need a filter and compact list/grid so community playlists do not become an endless unstructured scroll. Preserve a persistent mini-player and place secondary actions in the full player or contextual menus.

### Feature status and remaining verification

| Area | Current state | Remaining check or dependency |
| --- | --- | --- |
| Search, artist and album details | Mixed suggestions and catalog detail views exist in Flutter. | Compare query ranking and pagination with the website on several real queries. |
| Google account and listener profiles | Google session, profile switching, profile fields, and backend profile sync are wired. | Verify the same profile on two physical devices and resolve any server-side stale-write conflict. |
| Likes, history, playlists | Per-profile local state, timestamped like merge, sync outbox, and retry path exist. | Airplane-mode mutation → force close → reconnect → website check on two devices. |
| Local/Luma offline queue | Per-profile persistence, source isolation, refill, and queue index restoration are implemented and unit-tested. | Exercise real offline downloads through restart and completion on the phone. Confirm the next track is still local. |
| Device audio | MediaStore plus document picker, content URI playback, tag/artwork read, and known voice-note/notification folder exclusions exist. Ambiguous files outside Music require full-length metadata or manual selection. | Confirm WhatsApp voice notes are excluded on the user's Android version, and test external URI playback, seek, previous/next on hardware. |
| DJ Mix and online transitions | Standby preparation/handoff and lifecycle instrumentation exist. | Measure cold and warm tracks on the user's network and repeat online/offline transition tests; no speed improvement is claimed yet. |
| Lyrics | Timed lyrics are cached beside Luma downloads; `.lrc` and supported MP3 ID3 lyrics are read; only timed lines seek. | Verify saved lyric timing and seeking for representative downloaded files. Untimed lyrics remain readable but are not seekable. |
| Reports and community playlists | Flutter submits reports and uses shared backend playlist/profile APIs. | Submit a real report and publish/play a playlist, then confirm both in the website inbox/community view. |
| Responsive layout and states | Phone and width-aware layouts, plus loading/error/empty/offline messaging, exist. | Run a current-version device matrix; older emulator screenshots are not evidence for this release. |
| TV/casting | Not in scope. | None. |

### Current build verification — 2026-10-31

- `flutter analyze --no-pub`: clean.
- `flutter test`: all 11 Flutter tests passed, including queue restore and cloud/local queue protection.
- `python -m unittest discover -s local-backend/tests -v`: all 44 backend tests passed.
- `python -m py_compile local-backend/server.py`: passed.
- Release APK `0.6.21` / Android version code `33` built and installed on the connected physical phone. The app package reports the expected version. No Luma UI interaction or audio transition was performed on the phone in this pass because WhatsApp was foregrounded; the install check is not a playback test.
- TV/casting remains excluded. A fresh playback latency comparison and physical-device queue completion test remain open.
