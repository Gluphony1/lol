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

### Offline APK follow-up — 2026-11-30

- Selecting Downloads now checks connectivity before starting downloaded-artwork backfill. If Android reports no network, the optional remote artwork recovery exits immediately, so opening the offline library does not launch doomed requests or wait on them. Connectivity-plugin errors also leave the library usable.
- Added an offline-library test that starts with a legacy download record whose cover is remote, fetches a JPEG through the artwork client, persists it locally, and confirms the local cover survives reload.
- `flutter test --no-pub`: all 20 Flutter tests passed. `flutter analyze --no-pub`: no issues found. `flutter build apk --release --no-pub`: succeeded; APK is version `0.6.80`, code `101`.
- Installed that release over the existing app with `adb install -r` and preserved its app data. With Wi-Fi and mobile data disabled, Browse opened and showed 403 downloads; Library showed 780 liked songs; Downloads opened and scrolled through rows with cached artwork without an error.
- Offline playback and next-track advancement had been confirmed earlier in this device session: downloaded tracks remained in the downloaded source. After installing this rebuild, the player was left paused on “Después de la Playa”; the queue was not cleared or reordered.
- Known limitation: “Un Coco” had no cached cover during the earlier offline playback check. This change prevents unnecessary offline retries; it cannot fetch a missing image without a network. Reconnect once to allow the backfill to cache it. Queue-empty Back behavior and a full queue relaunch cycle remain unverified on this build.

### Artwork presentation and offline recovery — 2026-11-30

- `Track.usesVideoThumbnailArtwork` identifies YouTube video frames, including imported likes whose cover was cached to a local path. Those frames keep `BoxFit.contain`; the app no longer crops them or spreads their colors behind the full player. Their unused square area and loading fallback blend into the canvas instead of a grey frame.
- Downloaded artwork with a recoverable YouTube ID is backfilled from the network when available, including after connectivity returns. While offline, remote requests are skipped and missing artwork uses the explicit offline placeholder. Audio playback remains independent of artwork recovery.
- Verification: all 25 Flutter tests pass; `flutter analyze --no-pub` is clean. Release APK `0.6.80` / code `103` built and installed over the existing app with data preserved. The app launched and the player was inspected on the phone; the video thumbnail now sits on a black canvas with no blurred color bleed. The screenshot confirms that First of the Year is still a 16:9 official music-video thumbnail, not square album art; obtaining real release art requires an online catalog match and caching it for offline use.
- Offline artwork fallback/recovery is resolved for this scope. A missing cover with no embedded art and no cached remote image cannot be downloaded while the device has no connection. The phone was online during this final visual check, so the latest APK did not receive another airplane-mode UI pass; earlier offline playback/library checks were recorded above.

### Offline audit closure pass — 2026-12-01

APK `0.6.80+110` was built and installed over the existing app with `adb install -r`; app data was preserved. Wi-Fi was restored to its original enabled state and mobile data remained disabled. The current track was paused and Luma was left open in Browse.

| Audit finding | Status | Evidence / reason |
| --- | --- | --- |
| Offline playback fails when network is unavailable | **Resolved and hardware-verified** | Disabled Wi-Fi on the USB-connected phone and played the saved “Thinkin Bout U” track. Android media session reported `PLAYING`; it was paused before restoring Wi-Fi. |
| Clearing the listening sequence gets silently undone by local auto-refill | **Resolved in code; persistence tested** | Clearing now sets the manual-clear marker even while the current track stays in the sequence. Local refill and DJ Mix respect that marker. The save operation captures both queue flags with the queue snapshot. A store test covers a cleared upcoming queue, reload, and a later explicit new selection. |
| Queue-empty Back/previous behavior enters an app loop | **No loop found in code; hardware edge remains unverified** | The Home `PopScope` handles route navigation independently of queue contents, and advancing a manually cleared queue stops with a message. I did not clear the real phone queue, so the exact empty-queue interaction was not reproduced on hardware. |
| Cached artwork appears cropped, smeared, or replaced by video frames in offline library surfaces | **Resolved for cached/embedded artwork** | The current resolver no longer uses video frames as album-art fallback, offline covers use their stored image, and missing images use an offline placeholder. Existing tests cover these cases; prior phone checks confirmed full artwork for representative Downloads and on-device tracks. |
| Quick Picks show broken remote images while offline | **Resolved** | Missing offline artwork renders a local placeholder instead of attempting a remote image request. Previously verified offline on the phone; the latest full test run includes the placeholder test. |
| “Offline (404)” looks like an HTTP error | **Not a defect** | It is the count of 404 downloaded songs shown by the Browse shortcut, not a 404 response. |
| Artwork absent from both the download cache and embedded audio | **Unresolved by design while offline** | The correct release cover cannot be fetched without connectivity. The app leaves a placeholder and backfills after connectivity returns; the older First of the Year source may still be a video frame until a catalog match is cached. |
| Audio service remains alive after dismissing Luma from Recents | **Resolved and hardware-verified on the preceding APK pass** | `stopWithTask`, the task-removal handler, and bounded stop cleanup were tested: after removing the Luma card from Recents, its process/service/media session were gone. APK 110 retains that implementation. |
| App memory / sustained 120 fps while scrolling with music | **Not established** | APK 110 reported about 284 MB PSS in one idle/paused snapshot and no matching Flutter playback errors in the recent log window. One memory reading does not prove a leak or its absence, and no profile trace while scrolling with audio was captured; therefore 120 fps is not claimed. |
| Offline like/history/outbox changes reconcile with the website or a second phone | **Automated coverage only; real round trip pending** | Existing tests cover offline snapshot restoration, queue preservation, and retry/outbox behavior. A two-device mutation → reconnect → website comparison was not run in this pass. |
| Device-audio URI permissions, seeking, and WhatsApp voice-note exclusion | **Pending physical verification** | Repository tests cover MediaStore/picker deduplication and ambiguous files, but this pass did not grant/revoke document permissions or scan WhatsApp folders on the user’s device. |
| Offline timed-lyrics seek and queue completion across process restart | **Pending focused verification** | Unit tests cover lyric timing/parsing and queue persistence, but timed seek from a downloaded lyric file and restart through the end of a real local track were not exercised on hardware. |

Verification for APK 110: `flutter test --no-pub` — all 35 tests passed; `flutter analyze --no-pub` — no issues found; release build succeeded; installed package reports version code `110` and version name `0.6.80`. A single-device offline playback check succeeded. Items marked pending are not represented as fixed.

### Offline audit follow-up — 2026-12-01 (APK 0.6.80+111)

- The downloaded-artwork recovery no longer stops after revisiting the same first 24 entries. It walks the full list of downloaded video-backed tracks, with at most three workers active, and exits if the listener leaves Downloads. The existing `TrackCover` resolves a visible image from that per-track cache; audio playback does not wait for artwork.
- The native file picker now rejects a selection when a document provider grants only temporary access. It explains that the chosen files must remain readable for offline playback, instead of saving rows that break after the temporary grant expires.
- Timed lyric sidecars now have a persistence/reload test that checks the line timestamps used for seeking.
- Verification: all 35 Flutter tests pass; `flutter analyze --no-pub` reports no issues; release APK built in 215 seconds and installed with `adb install -r` as version code `111`. Luma launched in the foreground, its process remained alive, and the sampled logcat contained no Flutter exception. App data was preserved.

| Remaining offline audit item | Status | Why it remains open |
| --- | --- | --- |
| Backfill every downloaded track's correct release artwork | **Code fix installed; online visual pass pending** | The batch no longer starves later downloads. A device pass that scrolls to older entries and confirms catalog matches is still needed; unavailable or unmatched releases cannot produce album art offline. |
| Temporary document-provider access becoming a broken local-file row | **Prevented in code; picker edge not hardware-tested** | The native handler now refuses non-persistable grants. I did not select or import personal audio from the phone. |
| Offline timed lyric seeking and completing a real local track after relaunch | **Sidecar persistence tested; player lifecycle still pending** | JSON lyrics survive reload with their timestamps, but no real track was sought to its end or restarted because that would change the phone's current listening state. |
| Empty-queue Back/previous edge on hardware | **No loop found in code; device reproduction pending** | Back navigation is independent of queue contents and manual clear prevents auto-refill. I left the phone queue intact rather than deleting it to force this state. |
| Offline library changes syncing to the website/another device | **Automated coverage only** | Confirming this requires a real mutation, reconnect, and comparison on a second signed-in client; that round trip was not run. |
| Sustained 120 FPS during playback and scrolling | **Deferred at the user's request** | FPS work is intentionally excluded until online performance can be measured too. |

The offline findings that have code fixes and passing coverage are closed for this pass; the device/backend checks above remain explicitly open and are not claimed as resolved.

### Online audit follow-up — 2026-12-01 (APK 0.6.80+112)

- Suggested Mix no longer starts as a fixed, finite list. It enters the online discovery queue so the existing recommendation buffer can append more online tracks. Quick Picks already filters out local tracks and uses that same online queue path when tapped from Browse.
- Verification: `flutter test --no-pub` passed all 36 tests. `flutter analyze --no-pub` reported no errors and one existing informational `use_null_aware_elements` lint in `profile_sync_repository.dart:451`. Release APK built successfully, installed with `adb install -r` as version code `112`, and Luma opened in the foreground. The phone's library data and queue were preserved; no playback was started to avoid changing the listener's queue/history.

| Online audit item | Status | Remaining verification |
| --- | --- | --- |
| Suggested Mix becomes a bounded fixed queue | **Code fix installed; runtime queue refill not manually exercised** | The path now uses the online discovery queue. Confirm refill by playing a suggested mix and observing the next recommendations on device. |
| Quick Picks or a Search selection accidentally plays from Downloads | **Source selection reviewed; real playback path pending** | Quick Picks excludes local tracks, and online queue construction drops local entries. Playback was not started on the user's account during this pass. |
| Spotify / YouTube Music imports, including liked-song filtering and accurate matching | **Pending online device verification** | Test authorized account, music-only filtering, duplicates, partial import, and catalog matches. YouTube Data API must be enabled in the Google Cloud project used for the import. |
| Lyrics match and follow playback timing | **Pending online device verification** | Compare representative songs against their exact artist/version and check timed line changes/seeking while playing. |
| Search, paging, and artist/album detail | **Pending online device verification** | Check a range of song, artist, and album queries against the intended online catalog and confirm result selection opens the correct detail. |
| Studio preview and settings applied across app sections | **Pending online device verification** | Change a preset and individual controls, then confirm Browse, Search, Library, More, and Player all reflect the selected target. |
| Playlist editing/publication and community sync | **Automated outbox coverage; real online round trip pending** | Create/edit/publish and play a playlist, then confirm it appears on the website and after a second-client sync. |
| Online layout and scrolling performance | **Pending device review; FPS target deferred** | Review phone/tablet layouts and scrolling with playback. 120 FPS remains deferred until online performance is measured, per the user's request. |

This is a partial online audit continuation, not closure of the remaining rows.

### APK stability follow-up — 2026-12-02

- Direct track selections now pass through a latest-request-wins serial executor. Audio source changes cannot overlap; queued older taps are skipped, and an in-flight older request will not start playback after a newer selection. Home ignores stale completion callbacks and suppresses the old source's `completed` notification while replacing a track, preventing an automatic Next from racing the selected song. A direct song choice also cancels any delayed manual Next so the queued skip cannot override the tap.
- Most-played/history counts are recorded after the selected source has loaded successfully, so a failed or superseded selection does not count as a play. The queue snapshot is still saved before audio loading so playback state remains recoverable if the app backgrounds during buffering.
- YouTube Music liked-song import now rejects creator clips tagged `#fyp`, `#shorts`, `#viral`, or `#tiktok` even if YouTube incorrectly assigns category 10 (Music). A regression test covers the “¿Quién es Deadmau5?” short-style title.
- Verification: `flutter test --no-pub` — all 45 tests passed. `flutter analyze --no-pub` — no errors; one pre-existing informational `use_null_aware_elements` lint remains in `profile_sync_repository.dart:451`. `flutter build apk --release --no-pub` succeeded; APK size 114,151,736 bytes; SHA-256 `670DDCBAB503B6C9C2148EE0CE201426196B85D933A31686941F9C9457E7421F`. It was built but not installed because the phone is disconnected.

| Finding | Status | Remaining verification |
| --- | --- | --- |
| Two rapid song selections overlap and the older source can win or error | **Serialized and unit-tested** | On USB, rapidly tap different songs and use next/previous while buffering; confirm the final selection plays and the queue cursor stays aligned. |
| A delayed manual Next overrides a newly tapped song | **Canceled on direct selection; build-verified** | Confirm on-device by tapping a song immediately after pressing Next. |
| Fast or failed selections inflate Most played | **Count is deferred until source load succeeds; build-verified** | Confirm that failed playback attempts do not increment history and rapid choices count only the final track on-device. |
| A completed old player event can race a manual song selection and auto-advance | **Guarded in code; build-verified** | Confirm the boundary case on-device by selecting a song as the previous one ends. |
| A social creator clip can enter Liked songs despite YouTube classifying it as Music | **Filtered and regression-tested** | Compare a real import preview with the account; no OAuth/API import was run in this pass. |
| Empty-queue Back behavior, local queue exhaustion/relaunch, live likes sync, artwork recovery, online lyrics/search/Studio/playlist flows | **Still requires physical or live-service checks** | These need the phone, real library/account state, or online playback. Do not consider them closed from this build alone. |
| Sustained 120 FPS with online playback | **Deferred** | Measure online and offline in profile mode on the device before setting an FPS conclusion. |

### Queue skip follow-up — 2026-12-02 (APK 0.6.82+114)

- Extracted the coalesced manual-skip cursor into `ManualSkipState`. It retains the active destination for rapid Next/Previous presses and the latest pending destination replaces older ones. The delayed request stores only its target, not a frozen queue: when playback starts it resolves against the current queue order, and cancels if that song has been removed. This prevents a queue edit during the debounce window from restoring an old order or resurrecting a removed item. Direct song selection clears pending and active skip state.
- Added unit coverage for retaining the active cursor, replacing rapid requests, resolving a skip after queue reorder, cancelling when its destination was removed, and clearing state after direct selection.
- Verification: all 50 Flutter tests pass (`flutter test --no-pub`); `flutter analyze --no-pub` reports no errors and one existing informational `use_null_aware_elements` lint at `profile_sync_repository.dart:451`; `git diff --check` passes (Git printed only line-ending normalization warnings). Release APK `0.6.82+114` built successfully, size 114,217,272 bytes; SHA-256 `B2D82E1F16ADBCD073EEA123B05E620A8B61A9D3BA868F50F4E7C31B29AF3B27`. APK was not installed because the phone is disconnected.

| Check | Status | Remaining |
| --- | --- | --- |
| Manual rapid Next/Previous queue cursor and concurrent queue edits | **State extraction and regression tests complete** | Reproduce rapid skips and taps on the phone, including while audio is buffering and while editing the queue; verify the final song and visible queue index. |
| Empty queue Back/Previous and local queue exhaustion | **Still open** | Exercise Back/Previous at the first item, clear all upcoming tracks, exhaust an offline queue, then relaunch. |
| Online source selection and queue refill | **Code reviewed; runtime pending** | Confirm Quick Picks, Suggested Mix, and Search stay in the online discovery queue and refill after playback. |
| 120 FPS | **Deferred** | Measure online and offline profile traces on the device before changing FPS work. |

### Lyrics match and playback observer follow-up — 2026-12-02 (APK 0.6.83+115)

- Local/offline lyric lookup now requires an exact normalized title and exact primary-artist match. The former substring fallback could accept a secondary artist on a same-title song and show the wrong lyrics. A strict miss now leaves lyrics unavailable rather than selecting a weak match.
- Replaced the first-position `Future.timeout` observer with a cancellable stream subscription. A timed-out future did not cancel its underlying `positionStream.firstWhere` subscription; observers are now removed on first progress, timeout, stream error, replacement, stop, and service disposal.
- Added tests for exact lyric identity, rejecting a same-title secondary-artist match, wrong versions, player observer timeout/error cleanup, first-position cleanup, and replacing the observed player.
- Verification: all 58 Flutter tests pass (`flutter test --no-pub`); `flutter analyze --no-pub` reports no errors and the same pre-existing informational `use_null_aware_elements` lint at `profile_sync_repository.dart:451`; `git diff --check` passes (Git printed only line-ending normalization warnings). Release APK `0.6.83+115` built successfully, size 114,217,272 bytes; SHA-256 `15E59721CF42130D803662A4D7DA673DD33DE3B98BAD71022C30F43E925B2BE7`. It was not installed because the phone is disconnected.

| Finding | Status | Remaining verification |
| --- | --- | --- |
| Wrong lyrics selected for a same-title song with a partial/secondary artist match | **Loose match removed and unit-tested** | Compare several real online and downloaded songs; confirm a strict mismatch shows “unavailable” rather than unrelated lyrics. |
| Position observers can remain subscribed after playback fails or times out | **Cancellable lifecycle implemented and unit-tested** | Check for stale observer logs/resource growth during repeated failed source changes on the phone. |
| All online/offline transition and device resource issues | **Still open for hardware checks** | Install this APK, exercise playback and app dismissal, and inspect Android process/service state. |

### Flutter search and queue policy follow-up — 2026-12-02 (APK 0.6.84+116)

- Extracted offline library search into `OfflineTrackSearch`: all query tokens must match title/artist/album, remote tracks are excluded, duplicate local references are removed without merging distinct files, and results are capped. Four regression tests cover these behaviors.
- Extracted selection queue construction into `PlaybackQueuePolicy`: Liked playback preserves collection order, a device/offline selection stays within its provided local source, and an ordinary online selection builds a deduplicated discovery queue with local tracks excluded. Four regression tests cover those source rules and limits.
- Verification: all 66 Flutter tests pass (`flutter test --no-pub`); `flutter analyze --no-pub` reports no errors and one existing informational `use_null_aware_elements` lint at `profile_sync_repository.dart:451`; `git diff --check` passes with only Git line-ending normalization warnings. Release APK `0.6.84+116` built successfully, size 114,217,268 bytes; SHA-256 `1AE8CAF5FD72561D67698AED7EE9AFA0B7595FE839D8FC046AC2F69B3DC2C6D0`. The phone is disconnected, so this APK was not installed or hardware-verified.

| Finding | Status | Remaining verification |
| --- | --- | --- |
| Offline library search can mix remote candidates, duplicate local files, or scan irrelevant entries | **Extracted and regression-tested** | Search within Downloads, Liked, and On this device on the phone, including accented text and large libraries; inspect scroll responsiveness. |
| Online picks can inherit an unrelated local queue | **Selection policy now excludes local candidates and is unit-tested** | With network enabled, play Quick Picks, suggested mixes, and Search results, then inspect the queue and next-track refill. |
| Liked queue order and local-source isolation | **Policy covered by unit tests** | Confirm on-device that selecting a liked song retains liked order and local/device tracks advance only within their own source. |
| Empty queue Back, local exhaustion/relaunch, import, lyrics, artwork, service lifecycle, and sustained performance | **Still pending device/live-service checks** | Reconnect USB and exercise actual account data and playback; the 120 FPS target remains deferred pending online/offline profile traces. |

### Local library merge performance follow-up — 2026-12-02 (APK 0.6.85+117)

- Replaced the quadratic full-list duplicate scan in `LocalAudioRepository.merge` with an accepted-ID set and title/duration buckets. Provider-copy detection still normalizes titles, allows up to three seconds of duration drift, and verifies known artist/album compatibility before merging. The queue refill path uses this merge, so large local libraries no longer require a pairwise scan every time the future buffer is rebuilt.
- Added a 1,500-track regression case while retaining the existing same-recording/provider-copy and different-artist checks. All 67 Flutter tests pass. `flutter analyze --no-pub` reports no code errors and one existing informational lint at `profile_sync_repository.dart:451`; `git diff --check` passes with Git line-ending warnings only.
- Release APK `0.6.85+117` built successfully, size 114,217,272 bytes; SHA-256 `94BFA6F551AB75E596E592AB706AF9BEB14B7D82607A64E8B8401D80D7238EBA`. Phone remains disconnected; this build was not installed or hardware-verified.

| Finding | Status | Remaining verification |
| --- | --- | --- |
| Pairwise duplicate scanning during local queue refill can grow with library size | **Indexed and regression-tested with 1,500 tracks** | Measure actual load/refill time and scrolling on the phone with the user's device library. |
| Offline queue transitions and online discovery queue refill | **Pure selection rules tested** | Verify first/last/back, cleared queue, buffering, and online refill on-device. |
| Timed lyrics, imported artwork, account sync and sustained FPS | **Still open for real account/device checks** | Test representative songs, album covers, reconnect behavior, and online/offline profile traces over USB. 120 FPS remains deferred until both modes can be measured. |

### Queue cursor and discovery refill follow-up — 2026-12-02 (APK 0.6.86+118)

- Suggested and genre mixes now enter the discovery queue instead of becoming fixed one-page playlists. Genre playback retains the selected genre's online tracks as its first candidates, then can append related results.
- Queue construction now deduplicates with a set rather than comparing every candidate against the full queue. When a very long playlist is capped, the active track is retained in a bounded window with upcoming tracks after it, so the saved cursor cannot silently point at a different song.
- Verification: all 69 Flutter tests pass; all 54 backend tests pass in a temporary container with the backend folder mounted read-only and networking disabled; `flutter analyze --no-pub` reports no issues; `git diff --check` passes (Git printed only line-ending normalization warnings). Release APK `0.6.86+118` built successfully at 114,233,648 bytes; SHA-256 `4523107D22741554FF7192FF0AE959B1BF0C83022FB291CD01887731C1E4F757`. It was not installed because the phone is disconnected. Device playback, real-network refill and FPS measurement remain pending.

| Finding | Status | Remaining verification |
| --- | --- | --- |
| Suggested mix ends as a fixed first-page queue | **Refill enabled; selection policy regression-tested** | Play through the last few suggestions online and confirm the next related tracks append. |
| Genre selection can lose its genre rows when queue policy builds the online mix | **Genre candidates retained; analyzer and suite pass** | Play a genre station and confirm refill stays related to that genre on-device. |
| A selected track beyond the queue cap can be absent while the cursor clamps to a different track | **Bounded selection window added and regression-tested** | Select a late track in a playlist larger than 150 online or 1,000 liked items and verify next/previous on-device. |
| UI/raster frame pacing, real lyrics timing and artwork on device | **Still open for hardware checks** | Reconnect USB for profile traces and representative track verification; 120 FPS remains deferred until both online and offline traces are available. |

### Lyrics sync and paint-cost follow-up — 2026-12-02 (APK 0.6.87+119)

- Central timed lyrics now receive a separate 50 ms position stream only while the lyrics view is listening. The stream follows whichever audio player is active across DJ handoffs, and just_audio pauses its periodic updates when playback pauses or stalls; the normal seekbar/miniplayer stream remains unchanged.
- Replaced the lyrics list's per-update `ShaderMask`/`BlendMode.dstIn` layer with pointer-transparent top and bottom gradient overlays. Added a widget regression test proving that the active line follows position updates on the dedicated stream.
- Verification: all 70 Flutter tests pass; `flutter analyze --no-pub` reports no issues; `git diff --check` passes (Git only reports line-ending normalization warnings). Release APK `0.6.87+119` built successfully, size 114,233,648 bytes; SHA-256 `35984EE13827A917B80CC297E4BFBDD1EE0DE9D890636116BFD5BE0C991CE3C7`. It was not installed because the phone is disconnected. Physical lyric timing and raster-thread measurements still require the phone.

### Search recovery follow-up — 2026-12-02 (APK 0.6.90+122)

- Search typeahead now falls back from a missing `/suggest` route (HTTP 404) to a bounded `/search` request for backend rollout compatibility.
- When the network or Luma API is unavailable, the search dropdown now searches downloaded and device-local tracks. Temporary offline suggestions are not cached, so reconnecting allows the same query to fetch current online results.
- Verification: all 71 Flutter tests pass, including a new `/suggest` 404 fallback test; `flutter analyze --no-pub` reports no issues; `git diff --check` passes with only Git line-ending normalization warnings. Release APK `0.6.90+122` built successfully, size 114,233,652 bytes; SHA-256 `116B09528835E9FD133D8EB53B37F3C98E7EA06CEBD9020AC08AE452982ED2E8`. It was not installed because the phone is disconnected. Search behavior against the user's phone and live backend still needs USB verification.

| Finding | Status | Remaining verification |
| --- | --- | --- |
| Search dropdown fails when deployed backend lacks `/suggest` | **Fallback implemented and regression-tested** | Verify on USB against the current backend/container, including artist, song, and album searches. |
| Search suggestions disappear offline despite available downloads/local files | **Local fallback implemented** | Turn off network on-device, search a downloaded song and a device file, then reconnect and repeat to confirm online results replace fallback results. |
| Queue boundary/clear/relaunch behavior, real artwork matching, imports, and account sync | **Code fixes and automated coverage exist; hardware verification remains open** | Exercise with the user's library and account after USB is reconnected. |
| Sustained frame pacing with online playback | **Deferred by user request** | Measure only after online runtime checks; no 120 FPS claim is made from offline-only or automated results. |

### Album artwork provenance follow-up — 2026-12-02 (APK 0.6.91+123)

- Legacy `.album.cover.*` files inside `luma-downloads` are no longer treated as verified release artwork. They are eligible for the catalog resolver; if no release image was cached, offline views use embedded art or the neutral placeholder instead of reusing an unverified video still.
- Google-hosted thumbnails on YouTube-backed tracks without an album ID are treated as unverified and sent through the artwork resolver. The backend now prefers the square image returned by the matched YouTube Music album entry, while preserving the playable video ID and exact title/artist matching.
- Added Flutter regression coverage for legacy cached thumbnails and unverified Google-hosted images, and strengthened the backend fixture to ensure album-release art wins over the song result thumbnail.
- Verification: all 73 Flutter tests pass; `flutter analyze --no-pub` reports no issues; all 54 backend tests pass in the backend container; `git diff --check` passes with only Git line-ending warnings. The backend container was rebuilt, restarted, and reached healthy status. Release APK `0.6.91+123` built successfully at 114,233,660 bytes; SHA-256 `AFF82C778AE302B57897195FF758E3C35D359B5C3EF31FCAF54D8C6E1521E674`. The phone was disconnected, so it was not installed or visually verified.

| Finding | Status | Remaining verification |
| --- | --- | --- |
| Old download-cache thumbnails may be mislabeled as album art | **Now treated as unverified; resolver/backfill can replace them** | Reconnect the phone, go online, and check the affected albums (including First of the Year); turn offline and confirm the corrected image remains cached. |
| Google-hosted YouTube thumbnails can be video stills without album metadata | **Resolver now required; backend prefers release artwork** | Confirm matching against the actual affected songs and confirm fallback behavior when YouTube Music has no album result. |

### Queue clear/refill and offline cursor follow-up — 2026-12-02 (APK 0.6.93+125)

- A recommendation or genre refill that began before the user cleared the upcoming queue could return later, put tracks back, or trigger an automatic advance. Queue clears now increment a revision; a response can mutate playback only if its revision is still current. Explicit “Queue suggestions” requests started after a clear can still create a new queue.
- Clearing the queue also cancels a pending debounced manual skip and clears its destination so it cannot start playback after the user removed the upcoming tracks.
- When local queue refill compacts a long queue around the active song, Next now resolves the song's new index before choosing the next target. The old index could point past the compacted queue or skip tracks.
- Added five regression tests across the refill policy and queue cursor: stale refill, explicit refill after clear, later clear invalidating an explicit request, ordinary refill respecting the cleared state, and cursor re-resolution after local compaction.
- Verification: all 78 Flutter tests pass; `flutter analyze --no-pub` reports no issues; `git diff --check` passes (Git only reports line-ending normalization). Release APK `0.6.93+125` built successfully at 114,250,044 bytes; SHA-256 `F8F617E9A0301F5A4FCB56AAE536F95C7E327E3A85286EFD94940D15ADA59D70`. The phone is disconnected, so this build was not installed.

| Finding | Status | Remaining verification |
| --- | --- | --- |
| A delayed online refill can undo “clear upcoming” or advance unexpectedly | **Guarded by queue revision; covered by unit tests** | On USB, clear the queue while recommendations are loading; confirm no tracks reappear or start. Then request Queue suggestions and confirm a fresh queue is created. |
| Debounced Next/Previous can outlive a queue clear | **Pending manual skip cancelled on clear** | Rapidly tap Next/Previous, clear upcoming before the debounce fires, and confirm playback remains on the current track. |
| Local Next uses the old cursor after a refill compacts the queue | **Cursor re-resolved and regression-tested** | On a long offline library, reach the refill boundary and confirm Next advances exactly one song without jumping or false end-of-queue. |
| Queue boundaries, source choice, artwork, imports, live sync, and online player behavior | **Code changes and automated tests exist; device/live checks remain open** | Reconnect USB and test with the actual library, account, and backend. |
| Sustained 120 FPS | **Deferred by user request** | Measure online and offline profile traces on the phone before taking up FPS optimization. |

### Explicit queue suggestions during an active refill — 2026-12-02 (APK 0.6.94+126)

- If an automatic or genre refill was already in progress, tapping “Add songs” returned immediately with an empty result; the active request could then be rejected by the queue-clear revision, leaving the explicit tap lost. Explicit requests now wait for the active refill to finish, then run with the revision captured at the tap. A later clear invalidates that deferred request; repeated taps share one pending result and keep the newest revision.
- Pending explicit requests are completed with an empty result if the Home view is disposed while they wait, avoiding a stranded queue-sheet future.
- Added three tests for sharing a deferred request/latest revision, taking and starting a later request independently, and cancellation on disposal.
- Verification: all 81 Flutter tests pass; `flutter analyze --no-pub` reports no issues; `git diff --check` passes (Git only reports line-ending normalization). Release APK `0.6.94+126` built successfully at 114,250,040 bytes; SHA-256 `41188C41400B6EEAEB31D8CDAF84973407B0E5529B8B99D10984406C1C38A893`. The phone is disconnected, so this build was not installed.

| Finding | Status | Remaining verification |
| --- | --- | --- |
| “Add songs” can be lost while an automatic refill is running, especially after clearing upcoming | **Explicit request deferred and regression-tested** | On USB, start a refill, clear upcoming, press Add songs before the old request ends, and verify the explicit request fills the queue; clear again while it waits and confirm the stale request does not repopulate it. |

### Queue intent invalidation on selection — 2026-12-02 (APK 0.6.95+127)

- A deferred queue-suggestions action could otherwise outlive a new song selection and attach recommendations for the previous context to the new queue. Queue revision now advances when the listener starts a new selection or manually skips; pending suggestion requests resolve empty and stale in-flight results fail the revision check. Automatic queue advancement preserves the active revision.
- Consolidated invalidation in `_invalidateQueueRefills`, shared by clear, direct selection, Queue-sheet selection, and coalesced manual Next/Previous.
- Added a regression test that a queue replacement invalidates an older explicit refill even when the manual-clear marker is false.
- Verification: all 82 Flutter tests pass; `flutter analyze --no-pub` reports no issues; `git diff --check` passes with only Git line-ending normalization. Release APK `0.6.95+127` built successfully at 114,250,044 bytes; SHA-256 `F5BDACF5ACE6B58444B9E09E3AB4D16225B83CEE5EAF3D8774B274B02A7FC743`. The phone is disconnected, so this build was not installed.

| Finding | Status | Remaining verification |
| --- | --- | --- |
| Deferred suggestions may append to a different song's queue after a selection change | **Selection/skip invalidates pending and in-flight refills; policy-tested** | While Add songs waits, select another song and confirm old suggestions do not attach to the new queue. |

### Queue window and artwork identity follow-up — 2026-12-02 (APK 0.6.96+128)

- Selecting a song beyond the 1,000-track local/Liked queue cap previously truncated the source list from its beginning before locating the selected song. The player could start the chosen song after appending it, but the queue lost its proper following tracks. Queue construction now keeps a bounded window centered on the selected track, retaining original order and the available next songs.
- The artwork cache previously keyed results only by title, artist, and duration. Two editions with the same metadata could reuse each other's album cover. The Flutter cache now includes album identity (or recording ID), sends the album ID to the embedded backend, and the backend ranks that exact release before other same-title matches.
- Added 1,200-track regression cases for both Liked and On this device; they verify the selected track remains in the queue, Next points to the immediate next source track, the tail is retained, and local playback excludes online tracks. Artwork tests verify different editions with matching song metadata resolve and cache separate covers, and the backend prefers the requested album ID.
- Verification: all 85 Flutter tests pass; all 55 backend tests pass in a temporary container using the local backend source read-only; `flutter analyze --no-pub` reports no issues; `git diff --check` passes. Release APK built at 114,250,040 bytes; SHA-256 `779264545C8B949CE3D40CA76D9941150FD33EE6F85B9C9D2AC5C9743C8ABC01`. It was not installed because the phone is disconnected; `adb` is not in the current PATH.

| Finding | Status | Remaining verification |
| --- | --- | --- |
| Deep selection in a Liked/local source can lose its next tracks at the queue cap | **Selection window now preserves the chosen track, order, and following tracks; covered with 1,200-track tests** | On USB, choose a track past item 1,000 in a large library and verify Next/Previous and the queue display. |
| Queue boundaries, source choice, artwork, imports, lyrics, live sync, and online player behavior | **Code changes and automated tests exist; device/live checks remain open** | Reconnect USB and test with the actual library, account, and backend. |
| Sustained 120 FPS | **Deferred by user request** | Measure online and offline profile traces on the phone before taking up FPS optimization. |

### Search fallback, connectivity recovery, and long-library navigation — 2026-12-03 (APK 0.6.100+142)

- If full search fails while a typeahead request is still pending, the screen now waits no more than 900 ms for that response before showing local fallback results. A later result can still merge into the same search if the query remains current. This avoids making an already-failed full search wait for the entire suggestion timeout.
- Connectivity changes now distinguish transport changes such as Wi-Fi to mobile data. An active downloaded/device track is re-opened from its local source at the last position after a connectivity interruption; selecting a download does not implicitly switch to streaming just because data becomes available.
- Long library collections now expose a lazy, searchable picker that can jump directly to a matching song without requiring the A–Z scrubber. Search results preserve typeahead ranking, and Android Back can reopen the suggestion list once before leaving Search.
- Verification: all 116 Flutter tests pass; `flutter analyze --no-pub` reports no issues; `git diff --check` passes with only Git line-ending normalization warnings. Release APK `0.6.100+142` built successfully at 114,560,424 bytes; SHA-256 `D3FEE009CFAD3F8F85D40E1DD87C5BD76EE6991DD39C63CCFC14121D4367560D`.
- USB sees the Xiaomi device as authorized, but `adb install -r` returned `INSTALL_FAILED_USER_RESTRICTED: Install canceled by user`. The APK therefore has not been launched for physical verification. Queue transitions, real search timing, and playback recovery remain unverified on the phone; 120 FPS measurement remains deferred until online/offline runtime checks are possible.

| Finding | Status | Remaining verification |
| --- | --- | --- |
| Full search can wait behind slow suggestions after the catalog request fails | **Fallback wait bounded to 900 ms; 5 policy tests and full suite pass** | Simulate an API search timeout on the phone and confirm local results appear while delayed suggestions can still update them. |
| Connectivity changes can interrupt a selected local track | **Local source recovery and explicit online-switch policy implemented and covered by unit tests** | On phone, play a download, toggle Wi-Fi/mobile data during playback, and confirm audio resumes at the same position without an online stream replacing it. |
| Finding a track in a very long collection without A–Z is cumbersome | **Lazy searchable picker added** | On phone, open Downloads/Liked/On this device, search a late item, select it, and confirm it becomes the active song. |
| Android rejects the release APK installation | **Not resolved: device returns `INSTALL_FAILED_USER_RESTRICTED`** | Enable the phone's USB installation permission and accept Android's install prompt, then retry the same APK. |

### Queue entry identity follow-up — 2026-12-03 (APK 0.6.100+143)

- Queue rows now use a shared identity made from source, media ID, and local URI. The queue sheet uses that identity for row keys, selection, refill deduplication, current-index lookup, played-earlier filtering, and playlist saving. Two device files with a shared MediaStore ID therefore remain distinct through add, select, and reorder operations.
- Added a widget regression test that adds and selects the second of two local files sharing the same ID, plus identity tests for distinct paths and stable identity.
- Verification: all 119 Flutter tests pass; `flutter analyze --no-pub` reports no issues; `git diff --check` passes with only Git line-ending normalization warnings. Release APK `0.6.100+143` built successfully at 114,560,424 bytes; SHA-256 `A233E6AC52455028084A4D783C308DA88A02372978DF226C41B47A14C085B845`.
- Install attempt could not start because ADB currently lists no connected devices (`no devices/emulators found`). The previous `0.6.100+142` attempt was blocked by Android with `INSTALL_FAILED_USER_RESTRICTED`; this new build has not been installed or physically tested.

| Finding | Status | Remaining verification |
| --- | --- | --- |
| Queue-sheet identity collision for local files with the same provider ID | **Shared source+ID+URI identity now used across queue operations; widget and unit tests pass** | On the phone, add two local copies with the same media ID, select/reorder them, and confirm the right file stays active. |
| Install and physical playback verification | **Pending: current ADB has no connected device** | Reconnect USB; enable USB installation if needed, then install `0.6.100+143` and run the queue, connectivity recovery, and search checks. |

### Local queue refill and play-history identity — 2026-12-03 (APK 0.6.100+144)

- Extended the source+ID+URI identity through local suggestion filtering, queue refill, manual enqueue deduplication, and active-index resolution. A second device file with the same MediaStore ID is no longer mistaken for the current or already-queued file.
- Device-file listening history now keeps separate entries for distinct paths and preserves per-file play counts. Downloaded copies still share history identity with their online catalog song. Local played markers are namespaced and removed from online recommendation exclusions.
- Added identity tests for same-ID device files and the online/download history relationship; retained the widget test for adding and selecting duplicate-ID local files.
- Verification: all 122 Flutter tests pass; `flutter analyze --no-pub` reports no issues; `git diff --check` passes with Git line-ending normalization warnings only. Release APK built at 114,560,428 bytes; SHA-256 `D16390C9F3C706A5D8DBE1ED21BD90BD0EAEFD8CA8AA388E74841AC9B3843FFE`. Manifest reports package `com.lumamusic.app`, version `0.6.100+144`.
- Rechecked ADB after the build; no authorized device is listed, so installation and physical playback checks are still pending.

| Finding | Status | Remaining verification |
| --- | --- | --- |
| Local queue paths with the same media ID were skipped or selected inconsistently during refill/enqueue/history | **Identity handling corrected and covered by unit/widget tests** | On USB, play one local copy, add another copy with the same ID, refill, and verify it remains separately selectable and plays the right file. |
| Install and physical playback verification | **Pending: ADB lists no authorized device** | Reconnect and authorize the phone, then install `0.6.100+144` and continue the offline/online runtime checks. |
