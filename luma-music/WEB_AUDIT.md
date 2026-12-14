# Luma Web audit

Updated: 2026-12-12

This log tracks verified findings for the Luma Web stabilization goal. A passing unit suite or container health check is not treated as proof of a complete browser flow.

## Verified findings and changes

### P1 — Temporary audio-provider errors could be sent as playable audio

- Reproduction: mock the upstream audio request with HTTP 429 and an HTML response body.
- Before the fix: the `/stream` proxy treated the `HTTPError` object as an audio response, so a provider error page could reach the browser's media element as if it were track data.
- Change: `/stream` now responds with a controlled JSON `source_rate_limited` error and bounded `Retry-After`; upstream 5xx errors return `source_temporarily_unavailable`. The `/refresh` probe preserves temporary network/rate-limit errors instead of reporting the recording as unavailable.
- Evidence: backend audio tests pass (6); full backend suite passes (68); local Compose backend is healthy; the local web-to-backend proxy returned `206 audio/webm` for a 1 KiB range request for the reference track `Into You` (`_tUOs5PAGqs`). This reference request does not establish the cause for a different user-reported track.
- Scope note: the exact track that produced “Stream unavailable” has not been identified in local backend logs yet.

## Queue audit status

- Code path review: Browse and Search call the default discovery path; Quick Picks use the Browse selection callback; Liked, Downloads, Recently Played, and selected playlists route through collection playback and retain the remaining collection tail.
- Pure queue helper tests pass (11), including collection continuation, history boundaries, duplicate recordings, manual ordering, and shuffle stability.
- Not verified: actual browser interactions for next/previous, clearing, remove/reorder, rapid clicks, track end, offline transitions, and queue restoration. The helper tests do not exercise those React event/state flows.

## Playback error feedback

- Code-path finding: `/refresh` distinguishes `source_unavailable`, `source_rate_limited`, and `source_temporarily_unavailable`, but the player showed the same generic Luma-service error for the latter two.
- Change: the player now tells the listener whether the selected source lacks the track, the provider is rate-limiting, or the provider is temporarily unavailable; unknown failures retain the generic message. This improves diagnosis and retry guidance but does not establish or fix the cause of the specific production playback failure.
- Verification: `npm run test:web-playback-errors` passes 3/3 cases, `npm run build` completes, and targeted ESLint reports 0 errors (the large existing `app/page.tsx` still emits unused-import/variable warnings). A real-browser playback retry after this message change remains pending because Edge could not be activated safely in this pass.
- The specific production “Stream unavailable” incident remains undiagnosed: local Compose logs from this pass show successful `206` stream responses, but they cannot establish what the production provider returned for the user’s failing track.

### Interactive playback and queue follow-up — 2026-12-11

- Reproduced against the local Compose build in Edge using normal UI clicks, not script-triggered playback. Starting `I Wanna Be Yours` from Browse began audio playback; pressing Next advanced to `Do I Wanna Know?`, kept playback active, and advanced the autoplay sequence.
- Opened Play queue: it showed `Up next 0 songs` separately from seven autoplay suggestions. Adding `End of Beginning` showed `Added to queue` and changed Up next to one song. Its actions menu exposed Play next and Remove from queue; removing it showed `Removed from queue`, returned Up next to zero, and left the current song unchanged. Autoplay suggestions remained visible.
- Backend logs for the interactive run contain successful `GET /stream` responses with HTTP `206` and successful `GET /prepare` responses for the tested tracks. Their observed response times varied from about 150 ms to 3 seconds for stream requests, with some prepare requests around 1.5–5 seconds. These local observations show that the tested recordings played; they do not explain a different production track failing.
- The same local logs contain occasional HTTP `503` responses on `POST /profile`. Those concern profile persistence, not `/stream`, so they are not evidence for the playback failure.
- Still pending for the user’s report: the title/video ID and matching production `/stream` or `/refresh` response are not available, so the exact cause cannot yet be assigned to a missing recording, provider throttling, provider outage, or another source error. The error-message mapping improves feedback when the backend returns a recognized code; it does not make an unavailable upstream recording playable.

## Access-control spot check

- Device-conflict recovery previously cloned Google linkage flags and account emails into the new device-only listener. The fork now clears `familySynced`, `googleLinked`, and copied Google/profile email fields while retaining the local library and listener presentation. Regression test: `npm run test:web-google-profile-state` passes (3 tests).
- With no session cookie against the local Compose web proxy: `/profiles` returned an empty list (`200`), a fabricated `/profile` ID returned `404`, and `/admin/entitlements` plus `/reports` returned `403`.
- Request-guard tests pass (14); the full backend suite also passes account-isolation and admin-access tests.
- Scope note: this is an anonymous local check with a fabricated profile ID. It does not replace tests across two real signed-in browser sessions, which remain pending.

## Build and lint baseline

### Earlier dependency security spot-check — superseded by the 2026-12-12 audit below

- `npm audit --omit=dev` reports 0 vulnerabilities in production dependencies.
- The full dependency tree reports 27 advisories (1 low, 18 moderate, 8 high). Four direct development tools are affected: `@cloudflare/vite-plugin`, `drizzle-kit`, `vinext`, and `vite`. npm offers non-major fixes for three; the suggested `drizzle-kit` fix is a major-version change.
- No dependency updates were mixed into the playback-feedback change. Review and update the development toolchain as a separate tested step.

- Latest `npm run build`: passed after the playback error feedback fix.
- Latest focused tests: profile state 3/3, queue sequence 11/11, request guards 14/14, playback error feedback 3/3; targeted ESLint had 0 errors, with existing unused-import/variable warnings in `app/page.tsx`.
- Local Compose was rebuilt with the web change. `http://127.0.0.1:8787/` returned 200 and `/api/luma/health` returned `{"ok":true,"service":"luma-yt-dlp"}`. The production dependency audit (`npm audit --omit=dev`) reported 0 vulnerabilities; npm install reported 27 across the full dependency tree, so development-only advisories remain outside this playback fix.
- `npm run lint`: passed with 0 errors and 57 warnings, mostly unused imports/variables in `app/page.tsx`; this is maintainability debt and was not changed during the no-visual-access pass.
- The backend Docker image was rebuilt locally after the stream handling change. No production deployment was performed.

## Browser baseline — 2026-12-11

- Local Compose web/backend were healthy while this pass ran. Edge screenshots cover Browse at 1440×900 in dark mode, 390×844 in dark mode, and 390×844 in light mode. No horizontal overflow was visible at those sizes.
- Browse visual finding: the `I Wanna Be Yours` suggestion rendered the generic waveform cover while other nearby suggestions loaded artwork. Both `/search` and `/catalog` return this same recording with its square AM cover URL; the local artwork proxy also returned `200 image/jpeg` for that URL. This points away from missing catalog metadata or a dead artwork host, but the exact Browse state/image path still needs a real browser trace.
- Search flow: submitting `Pop rap` produced 27 total results (24 songs, 3 albums, 0 artists) with actual matching entries. The old bogus zero-song “Radio • Pop rap” album was not reproduced in this build. Screenshot: `artifacts/web-audit/search-pop-rap.png`.
- Queue view after starting a Browse track displayed “Up next 0 songs” and a separate “Autoplay suggestions” section with 7 tracks. The UI distinguishes the two lists, but the player badge of 7 beside the zero queued count may still be ambiguous. Screenshot: `artifacts/web-audit/queue-after-browse-play.png`.
- Playback attempt in the earlier headless Edge pass used a page-script click, so its browser “Couldn’t play this song” state is inconclusive under autoplay gesture policy. Separately, the local proxy returned HTTP `206 audio/mp4` with a valid byte range for the same `I Wanna Be Yours` recording; this proves the tested source endpoint can stream bytes, not that the player UI completes playback. Recent local backend logs also show recommendation requests returning in about 0.6–4.1 seconds, search in about 1 second, and catalog in about 1.8 seconds for that pass.
- The user’s interactive Edge window was on the hosted site with an existing audio session. Computer Use could capture it, but window activation failed twice (`failed to activate captured window`); I stopped without touching the live session. A trusted-click playback check against local Compose is pending.
- The isolated test listener created during the earlier browser pass was removed by an exact ID + device-ID match after confirming it was not linked to Google. No other profile rows were changed.

## Browser verification still pending

- Verify pause, next/previous boundaries, natural track end, queue clear/reorder/Play next, shuffle, repeated tracks, rapid taps, and Back after an empty queue. Browse playback, Next, add-to-queue, and remove-from-queue now have interactive local evidence above.
- Reproduce the Browse cover discrepancy and inspect recommendation JSON plus the actual image response to distinguish missing metadata from failed image loading.
- Verify Search keyboard/touch behavior, playlist creation/editing, Community, and screen Back behavior in a real browser session.
- Test both themes at desktop and mobile, keyboard focus, long names, offline transitions, and network recovery. Connection-loss handling has not been exercised in a browser.
- Recheck listener disconnect/reconnect and profile isolation with two test sessions; the anonymous fabricated-ID guard checks do not replace that test.
- A trusted-click local Compose run is now verified. The hosted production tab remains untouched; reproduce the reported production failure only after obtaining the specific track and using a safe read-only request trace.

### Stream-unavailable follow-up — 2026-12-11

- In Edge, played a track from a public Community playlist on local Compose. `KLOuFRENS` progressed from 0:39 to 0:45, then paused on request. The player retained 11 following tracks, each labeled `From collection`.
- The last 30 minutes of local backend logs contained 14 `/stream` responses with HTTP `206` and one with HTTP `200`; no failed `/stream` response appeared in that sample. The tested Community track resolved in about 1.7 seconds and delivered its first audio chunk in about 1.8 seconds.
- This shows the local audio path works for the tested items; it does not explain a report on the hosted site or a different track. The sample has no matching failed video ID or production response.
- There are separate `/profile` HTTP `503` responses and slow profile/health calls in the same local logs. They are not `/stream` errors and do not prove why playback failed.
- Code path: the player first refreshes an audio source, then requests `/stream`. The backend resolves a YouTube video to a signed media URL; it retries an expired `403`/`410` URL and tries up to three same-album alternatives. Upstream `429` and `5xx` are classified separately; other failures may still reach the browser as a generic audio-service failure. The user-facing “Stream unavailable” message alone does not identify which branch occurred.
- To identify the reported incident, capture the failed song/video ID and the matching `/refresh` or `/stream` HTTP status/code from the same attempt. Until then, upstream rejection/expiry, source mismatch, provider throttling/outage, network interruption, and hosted-service capacity remain possibilities rather than a confirmed cause.

Continue only after reproducing each issue, applying a scoped fix, and verifying the resulting flow. Preserve the existing uncommitted work in the repository.

### Interactive queue and Search follow-up — 2026-12-11

- Local Compose, desktop Edge, dark theme, normal network: Quick Picks started `EoO` with seven autoplay suggestions. Next advanced to `Peli De Terror` while the suggestion list remained intact.
- Clearing upcoming kept the current song playing, set the queue to zero, turned autoplay off, and disabled Next in the main player, bottom bar, and queue panel. The empty state offered `Turn on autoplay`; using it restored seven suggestions and Next advanced to `Hagalo`. This verifies the recovery flow and shows no empty-queue back-navigation loop in this path.
- Search `The Neighbourhood` returned 28 results (24 songs, one artist, three albums) and exactly one artist entry. Several catalog rows showed `Single / 0:00` for recordings whose duration is unknown.
- Search `A Little Death` returned seven song matches, including an exact `The Neighbourhood` recording and a user-upload-style result whose artist field contains `(but i added a little to it)`. The exact-artist result also displayed `Single / 0:00`; playing it from Search started audio, the player resolved its duration to 3:29, and Search playback generated seven discovery suggestions. This is a catalog metadata / ranking quality issue; the playback and discovery-queue paths worked for the selected recording.
- Scoped UI change: Search/catalog rows now display `—` with an accessible “Duration unavailable” label when duration metadata is absent/zero, instead of presenting `0:00` as if it were a real runtime. The web build and targeted ESLint passed; after rebuilding local Compose, Edge showed `—` for unknown durations and retained actual values where provided.
- Lyrics were visible for the selected recording, but this pass did not verify their accuracy against a trusted recording source. The user-reported `Into You` lyrics mismatch remains unverified in the current local browser build and is not marked resolved.

### Album loading feedback follow-up — 2026-12-11

- Reproduction: opened an uncached album from The Neighbourhood’s discography on the local Compose build. The first accessibility snapshot showed `0 songs` and a disabled `Play album` before the request settled; the album later loaded 21 tracks. A direct local `/album` response for `I Love You.` returned 11 tracks. The initial zero was a transient loading state, not a missing catalog release; the earlier interpretation of it as a failed album was premature.
- Scoped UI change: the album header now announces `Loading songs…` while fetching and the action reads `Loading album…` while remaining disabled. After an actual failure it announces `Album unavailable`; a successful response with no playable tracks gets a specific empty state. The existing six-row skeleton remains visible while loading.
- Verification: `npm run build` passed; targeted ESLint reported 0 errors and the same two pre-existing unused-import warnings (`Disc3`, `UserRound`). Rebuilt local Compose; Edge at a compact 768 px window showed `Loading songs…` / disabled `Loading album…` on a cold album load, then displayed all 21 tracks for `Hard To Imagine The Neighbourhood Ever Changing`. `Play album` started `Dust`, and the queue badge showed 20 remaining album tracks.
- Scope: this confirms one compact-width dark-theme album flow with a normal network. Light theme, wide desktop, offline/error recovery, and the other album’s visual load remain pending. Album API returned 11 tracks for `I Love You.`, but its full UI load was not rechecked after the fix.

### Exact lyrics and stream diagnosis follow-up — 2026-12-11

- Fixed the `Into You` metadata collision: lyrics now try the exact YouTube Music video first and only accept a lyrics playlist tied to that video; LRCLIB remains a fallback. The focused regression tests passed in the backend container, the backend compiled, and `git diff --check` found no whitespace errors (only Git's LF-to-CRLF notice).
- The local Compose lyrics endpoint returned 49 timed lines for `_tUOs5PAGqs`, with the expected opening and without the unrelated LRCLIB text. In Edge on local Compose, playback highlighted the active line and advanced to the next line as time moved. This is verified locally; the hosted site will need its normal deployment to receive the fix.
- For stream failures, the local 24-hour backend sample mostly returned `206 Partial Content`; one `502` was followed by a retry that returned `206`. That demonstrates a transient source/backend failure can recover, but does not prove it was the same incident the user saw on production. No exact failed production track or matching production request log was available.
- `Stream unavailable` is currently a generic player outcome. Likely causes include an expired/rejected upstream audio URL, provider throttling, or a transient network/provider failure. Keep root cause unconfirmed until the failed track ID and its corresponding refresh/stream status are captured. Do not mark stream-unavailable as fixed based only on local successful playback.

### Queue count clarity follow-up — 2026-12-11

- The player’s queue button now names both quantities in its accessible label (queued tracks and autoplay suggestions). The Listening Sequence heading likewise presents `N in queue · M autoplay suggestions`; the total count remains available with an explicit “total tracks” label. This clarifies that autoplay recommendations do not count as manually queued tracks.
- Verification: `npm run build` passed; focused ESLint on `components/luma/now-playing-view.tsx` passed; rebuilt the local web container and loaded it in Edge. With the local `Test` listener, the queue displayed `0 in queue · 7 autoplay suggestions`; adding `miau` with Play next showed `1 in queue · 7 autoplay suggestions` and eight total tracks. No production profile data was touched.
- Cleared the temporary `miau` queue entry in the same local test profile. Edge reported `Upcoming queue cleared. Autoplay is off.`, showed `No songs queued`, and disabled Next; the current track remained selected and was paused afterward. Final local state: zero queued tracks and zero autoplay suggestions.
- Theme spot check: opened the Play queue dialog in light mode. It clearly showed the current track, `0 songs`, the cleared-upcoming notice, the empty-state instruction, and `Turn on autoplay`. The dark theme was restored afterward; no preference was left changed.
- Responsive spot check: Edge device emulation at iPhone 15 dimensions (393 × 852 CSS px) rendered the player as a single column with mobile navigation and the queue breakdown. No horizontal overflow was visible in the captured player view. The queue dialog itself could not be operated reliably in the emulated viewport during this pass; mobile queue interactions remain unverified.
- The local playback test track was paused at the end. The test listener remains on the local page; no production account or library was changed.

### Verification continuation — 2026-12-11

- Re-ran the focused browser-app suites: queue sequence 11/11, API request guards 14/14, and Google listener identity 3/3 passed. `git diff --check` also passed; Git emitted only line-ending conversion notices for existing modified files.
- The prior local Edge queue round trip remains limited to one history path: `Friends` → Previous → `Daddy Issues` → Next → `Friends`. This does not cover natural track end, rapid controls, shuffle, repeat, drag reorder, or every empty-queue boundary.
- The project Python environment’s backend suite passed 69/69 in the preceding continuation. A separate attempt inside the backend container could not discover the test suite because the container’s `/app` image does not include the repository `tests` directory; this was a test-location issue, not a failing product test.
- The local code review found same-origin and bounded-body guards on web writes and ownership checks on listener/profile operations. Automated guard/profile tests pass, but two independently authenticated browser sessions and real Google reconnect remain unverified.
- Overall goal remains open. The “Browser verification still pending” list above is still applicable; no claim is made here that all queue, playlist, account-security, responsive, theme, or offline flows have passed.

### Queue dialog interaction — 2026-12-11

- In the local `Test` listener, the queue dialog initially showed the current track separately from `0 songs` queued and seven autoplay suggestions.
- Adding the first suggestion (`Dracula`) displayed `Added to queue: Dracula`, changed the manual count to one, and moved it out of the autoplay suggestion list. Its actions menu exposed `Play next`, disabled move controls for the only queued item, and `Remove from queue`.
- Removing that temporary item displayed `Removed from queue: Dracula`, returned the manual queue to zero, showed `No songs queued`, and left autoplay suggestions available. The current track remained unchanged during the add/remove actions.
- Between later Edge observations, the track and queue state changed to `A Little Death` and three queued items without a corresponding action from this audit step. I stopped interacting rather than overwrite that state; its origin is unconfirmed and is not recorded as a reproduced product defect.
- This covers add/remove feedback in one local desktop session. Play next execution, moving multiple queued items, duplicate handling in the live UI, rapid controls, natural track end, and mobile queue operation remain pending.

### Build and lint verification — 2026-12-11

- `npm run build` completed successfully across client-reference, server-reference, RSC, client, and SSR stages. Vinext notes some routes as `Unknown` because its static analysis cannot infer dynamic API usage; the build still completed.
- `npm run lint` exited successfully with 0 errors and 57 warnings, primarily unused imports/variables in the existing large `app/page.tsx`. While running, its Node process reached roughly 2.9 GB working set and took several minutes; this is tooling-time memory, not a measurement of the deployed website’s runtime.
- The active queue tests (11), API guard tests (14), Google listener identity tests (3), backend tests (69), and `git diff --check` passed in this continuation.
- No production files were deployed. Local Edge testing was stopped after the listener’s track and queue state changed between observations; full account reconnect and multi-user authorization flows remain unverified.

### Runtime check — 2026-12-11

- `docker compose ps` reports the local web container healthy on port `8787`, the backend healthy, and Postgres healthy. The host binding was later clarified from the Compose output as `0.0.0.0:8787` and `[::]:8787` (see the security review below); no production deployment was made.
- The normal Edge window is on local Compose with a `Test` listener and active playback. The visible queue breakdown was `0 in queue · 7 autoplay suggestions`; I did not change that queue or playback.
- An InPrivate Edge window appeared but closed before Luma loaded. A separate browser provider for Edge is unavailable in this environment, so no additional isolated live queue or second-account interaction was performed in this pass.

### Community playlist and ownership review — 2026-12-11

- Source review found the public-playlist write endpoint requires a Google session and verifies that the requested listener profile belongs to that Google account before publishing, updating, or unpublishing. Public reads are intentional; edits/deletes are constrained by profile ownership.
- Server validation limits playlist names/descriptions, requires 1–300 playable tracks, drops duplicate video IDs, limits supported cover sources, and rejects playlist-ID conflicts across owners. The client filters local-only tracks before publishing and shows success/error feedback for publish, unpublish, and delete.
- The Community view distinguishes offline, loading, stale-cache, empty, removed (404), and retryable error states. No reproducible Community UI or authorization defect was found in this source pass; the live publish/update/unpublish flow and two-account authorization remain unverified in the browser.
- Verification: `.venv\Scripts\python.exe local-backend\tests\test_google_accounts.py` passed 7/7, including API isolation and public-playlist ownership coverage. The first attempt with system Python could not import `yt_dlp`; rerunning with the repository virtual environment resolved that tooling issue. `docker compose ps` shows web, backend, and Postgres healthy; no product code changed and the existing local Docker images were not rebuilt in this pass.

### Queue/security test continuation — 2026-12-11

- Re-ran the queue sequence suite: 11/11 passed, covering manual/history/collection ordering, duplicate recordings, reordering semantics, collection continuation, discovery-mode selection, shuffle stability, and history bounds.
- Re-ran API request guards: 14/14 passed, covering same-origin enforcement, trusted proxy IP handling, JSON writes, request-body limits, and slow-body cancellation.
- Tried to open a separate hidden IAB tab for local browser verification. Browser security policy denied network access to `http://localhost:8787`; I did not retry through another surface or alter the already-open Edge session. Live UI checks for playlist publishing and remaining interactive queue cases are still pending.
- No product code changed in this pass. The running local Docker stack remains healthy from `docker compose ps`; no rebuild or production deployment was made.
- Compose currently publishes the web port on `0.0.0.0:8787` and `[::]:8787` because the port mapping has no explicit host bind address. This makes it reachable through host network interfaces subject to the OS firewall and network routing; it does not by itself prove public internet exposure. Whether this is intended for phone/Tailscale testing is not confirmed, so the bind policy remains a security review item. The backend has no host-published port in the current Compose output.
- Reviewed the automatic track-end path in `app/page.tsx`: it advances playable queued/history items before requesting discovery replacements, and checks playback/queue generation tokens around asynchronous recommendation requests. No code-level defect was confirmed in this review; natural-end behavior under the browser runtime is still unverified.
- Re-ran the complete backend suite with the repository virtual environment: 69/69 passed. The artist-detail fallback log in this run came from a test double intentionally lacking `get_artist`, not evidence of a production provider failure.

### Docker web bind hardening — 2026-12-11

- Changed the default Compose web port binding from all interfaces to `127.0.0.1`. The `docker-up` launcher now scopes remote access to the host's Tailscale IPv4 when MagicDNS is detected; manual/LAN binds remain opt-in via `LUMA_BIND_ADDRESS`. The backend still has no published host port, and pgAdmin remains an optional profile bound to localhost.
- Corrected Docker instructions: normal startup has three services; pgAdmin requires `--profile admin`. Added `LUMA_BIND_ADDRESS` guidance to `docker.env.example` and `README.md`.
- Verification: `docker compose config --quiet` passed; resolved mappings were checked for loopback, Tailscale-style IPv4, and explicit `0.0.0.0`. Default services are web/backend/db; the admin profile adds pgAdmin. The launcher passes `node --check`; the bind resolver suite passed 5/5.
- Recreated only the web container using the local image; it is healthy with `127.0.0.1:8787->8787/tcp`, and `http://127.0.0.1:8787/api/luma/health` returned HTTP 200. Backend and database were not restarted. Tailscale is not active in this environment, so live access from a remote tailnet client remains unverified; no browser interaction was performed because isolated `localhost` navigation is policy-blocked.

### Interrupted-stream recovery — 2026-12-11

- Confirmed a stream framing defect in `proxy_audio`: after sending HTTP audio headers, an upstream read exception could escape to the request handler, which then attempted to send a JSON error on the same response. A short upstream body could also leave an HTTP/1.1 keep-alive connection open despite a forwarded `Content-Length`; upstream chunk framing is stripped, so responses without a valid length also needed close-delimited framing.
- Fix: mid-stream read failures now log the track ID, bytes sent, and exception type, then close the connection so the browser reports a truncated media response and the existing player recovery path can run. Short bodies close the connection; unknown-length streams explicitly use `Connection: close`. Downstream disconnects are handled separately and do not trigger a second response.
- Verification: `local-backend/tests/test_audio_download.py` passed 10/10, including an HTTP-client integration case proving a mid-stream reset returns only the partial audio response and closes the connection (no second JSON response), plus short-body and chunked/no-length cases. Full backend suite passed 73/73. Rebuilt and recreated only the backend; Docker reports web, backend, and Postgres healthy. The health endpoint returned 200, and a 1 KiB range request for `_tUOs5PAGqs` returned `206 audio/webm` with exactly 1,024 bytes.
- Limitation: this verifies a known reference recording and synthetic interruption cases. It does not prove the cause of the user’s specific hosted “Stream unavailable” incident, because its failing track ID and matching production logs are still missing. Browser playback retry remains unverified under the local-origin access restriction.

### Verification checkpoint — 2026-12-11

- The current web source builds successfully with `npm run build`.
- `npm run lint` exits successfully with 0 errors and 57 warnings, predominantly unused imports/variables in the existing `app/page.tsx`; one unnecessary `duration` dependency in `frequency-visualizer.tsx`; one unused profile value; and two unused studio icons. These warnings remain maintainability cleanup, not build blockers.
- Web logic suites passed: queue sequence 11/11, playback recovery messages 3/3, API request guards 14/14, and Google/listener identity state 3/3. Backend suite passed 73/73, including 10/10 audio proxy cases.
- Current local Compose state: web, backend, and Postgres are healthy; web binds to `127.0.0.1:8787`. The web health proxy returned HTTP 200 (`{"ok": true, "service": "luma-yt-dlp"}`).
- No UI flow was visually rechecked in this checkpoint. Browser navigation to the isolated local origin remains blocked by the browser security policy; queue, theme, offline recovery, playlist/community, account-isolation, and keyboard/touch flows listed above remain incomplete where their audit entries say so.

### Profile image crop follow-up — 2026-12-11

- Source review confirmed the profile picker forced uploaded photos into `object-fit: cover`, which crops non-square images. Changed that picker to `object-fit: contain` and centered the image so the full photo remains visible inside its accent-colored avatar surface.
- `npm run build` passed after the CSS change. Rebuilt and recreated only the local web container; web, backend, and Postgres are healthy, and `/api/luma/health` returned HTTP 200.
- Visual confirmation of a real portrait/landscape upload remains pending because the browser cannot navigate to the isolated localhost origin in this environment. Terms and Privacy have a source-level body-scroll override (`body:has(.luma-legal-page)`), but their reported scroll behavior also remains unverified in the rendered UI.

### Presence counting semantics — 2026-12-11

- Added HTTP integration coverage for active-visitor reporting. Two distinct authenticated Google subjects produce two Google accounts; two tab IDs under one Google subject produce one account and two browser sessions. The endpoint denies presence details without a configured admin session.
- `local-backend/tests/test_presence.py` passed 4/4, including a device-owned local listener versus an anonymous tab; complete backend suite passed 77/77.
- This proves the backend's aggregation and access guard, not that a background browser tab successfully sends each heartbeat. The client still relies on interval, visibility, and media `timeupdate` signals; actual background-tab delivery and the reported second-computer case remain unverified in a browser.

### Founder Access authorization — 2026-12-12

- Added HTTP integration tests for `/admin/entitlements`. Anonymous sessions, ordinary listeners, and report admins are denied; only the configured owner can list grants, grant access, or revoke it. Invalid email/action payloads are rejected before storage, and the actor is taken from the authenticated session rather than the request body.
- Updated `google_session_email_from_cookie()` to use the shared Google identity lookup, preserving the same session identity while supporting both PostgreSQL and the existing local account store.
- `local-backend/tests/test_founder_access.py` passed 3/3; full backend suite passed 80/80. Rebuilt and recreated only the backend container. Docker reports web, backend, and Postgres healthy; `/api/luma/health` returned 200 and unauthenticated `/api/luma/admin/entitlements` returned 403 through the web proxy.
- The authorization behavior is covered with synthetic accounts. The Founder Access panel has not been visually exercised in a signed-in browser, and no live grant was created or revoked.

### Admin role boundaries — 2026-12-12

- Added HTTP integration coverage for owner-only ticket-team role changes and maintenance permissions. An owner can assign a ticket manager; a normal listener and an admin cannot alter team access. Ticket managers can manage tickets but cannot change access or maintenance settings. Owner/admin can change maintenance state; the public status route exposes the maintenance indicator for clients.
- `local-backend/tests/test_admin_access.py` passed 2/2; full backend suite passed 82/82. This is API-level coverage with synthetic accounts; the ticket desk and maintenance controls have not been visually exercised in a signed-in browser.
- Current local Compose configuration has no explicit `LUMA_OWNER_EMAILS` value and falls back to the single configured legacy report admin as owner. That is the documented compatibility behavior today; set `LUMA_OWNER_EMAILS` explicitly before adding additional report admins so the owner privilege is stable and intentional.

### Public playlist and profile privacy — 2026-12-12

- Added an HTTP integration test with two synthetic Google accounts. Anonymous publication is rejected (401), a different Google account cannot publish or unpublish another account’s profile (403), and the owner can publish/unpublish their own playlist. Public reads succeed while published and return 404 after it is removed.
- Verified that the public profile can expose the published playlist while its listening-stats toggle is off, and does not include the owner’s private liked-track ID. The test exercises backend routes rather than only the playlist storage helper.
- `local-backend/tests/test_public_playlist_access.py` passed 1/1; full backend suite passed 83/83. This verifies the backend account boundary with fake accounts and local storage. PostgreSQL-specific execution and the signed-in browser sharing flow remain unverified.

### Build dependency audit and web container rebuild — 2026-12-12

- The initial full `npm audit` reported 27 advisories (8 high); `npm audit --omit=dev` reported zero. Updated the build toolchain to patched versions of Vite, vinext, the Cloudflare Vite plugin, React, and the RSC plugin/server package. Applied non-forced transitive updates and narrow overrides for the vulnerable nested esbuild and fflate copies.
- Full `npm audit` now reports zero advisories, including production dependencies. No `--force` downgrade was used for Drizzle Kit or vinext.
- The first Docker build caught a real package-lock/npm-version mismatch (`npm ci` under Node 22's npm 10 rejected a missing optional Cloudflare types peer). Regenerated `package-lock.json` with npm 10.9.9, matching the image's npm, then rebuilt successfully. Docker's `npm ci` reported zero vulnerabilities.
- Verification after the final dependency graph: `npm run build` passed; `npm run lint` exited 0 with 57 existing warnings and no errors; queue, playback error, API guard, and listener identity tests passed 31/31; `git diff --check` passed. Recreated only the web service; web, backend, and Postgres are healthy, and `/api/luma/health` returned HTTP 200.
- Vite reports existing config-loader and sourcemap/chunk-size warnings during build. This dependency pass does not visually verify any page or interaction. Browser queue, responsive, theme, playback, and signed-in privacy flows remain pending where listed above.

### Search category-result follow-up and backend container rebuild — 2026-12-12

- Reproduced a live catalog inconsistency through local Compose: a mixed search and typeahead for `Pop rap` surfaced an exact `Pop rap` artist channel, while the dedicated artist search returned no artist. This was separate from the explicit `Radio • Pop rap` entity seen in the earlier screenshot.
- Search now verifies an exact, uncredited artist candidate against the provider's artist index before showing it. Verification is only requested for that ambiguous case; credited artist results keep the single mixed-search request path. Generated radio entities are filtered by their explicit title even when the provider gives them an album-shaped `MPRE` ID; legitimate album results remain eligible.
- Regression coverage includes MPRE-shaped radio results, dash punctuation, suppression of an unverified mixed-search artist, and retention of a legitimate exact-title album. Search tests passed 43/43; full backend tests passed 84/84.
- Rebuilt and recreated only the local backend container after these source changes. The live `/suggest?q=Pop%20rap` and `/search?q=Pop%20rap` responses now return zero artist results; scoped album search still returns the catalog's current `Pop Rap` release, whose `/album` response contains four tracks. Web, backend, and Postgres report healthy.
- This verifies the local API and containers, not the visual page in Edge or production. The production site has not been changed; browser rendering and remaining search/queue/product flows are still pending as listed above.

### Search suggestion relevance follow-up — 2026-12-12

- Reproduced another typeahead false positive through local Compose: `Jazz` returned sports analysis clips whose only attribution was the generic `YouTube Music` channel and which had no credited artist. These were being accepted as song rows because the mixed catalog response labeled them as songs and their titles contained “Jazz”.
- `music_catalog_track()` now rejects an uncredited entry when its only channel/author is the generic YouTube Music source. Tracks with an actual artist credit remain eligible, including when their source channel is YouTube Music.
- Regression test covers both cases. Search tests passed 44/44 and the full backend suite passed 85/85. After rebuilding the local backend image, the live `Jazz` suggestion response no longer contained the two basketball clips; `Pop rap` still returned zero pseudo-artist results and the backend health route returned success.
- This is API evidence only. Visual typeahead behavior and the full desktop/mobile Search flow remain unverified under the local-browser restriction.

### Audio provider error response follow-up — 2026-12-12

- Source review found that the stream proxy handled provider rate limits, server failures, and expired signed URLs, but passed other `HTTPError` responses through as if their bodies were audio. A provider 404, for example, could send its HTML error page to the media element and surface as a generic playback failure.
- The stream now converts non-range provider errors into a safe `502 source_unavailable` response. A provider `416 Range Not Satisfiable` keeps its status and optional `Content-Range`, but returns no provider body. Expired-URL refresh and same-recording fallback remain in place for `403` and `410`.
- Added regression cases proving a 404 HTML page is not returned as audio and a 416 response is empty and preserves range metadata. Audio proxy tests passed 12/12; full backend tests passed 87/87.
- Rebuilt and recreated only the local backend container. Backend, web, and PostgreSQL are healthy; the web health proxy returned `{"ok": true, "service": "luma-yt-dlp"}`. The first health request happened during container startup and briefly returned unavailable; a repeat after Docker marked the backend healthy returned 200.
- Current backend logs contain no `/stream` requests, so this confirms and fixes a general proxy defect but does not prove it caused the user's specific hosted playback failure. The failing track and production logs are still needed for that diagnosis; visual playback recheck remains pending because the local browser origin is inaccessible in this session.

### Queue context source review — 2026-12-12

- Traced the current playback callbacks: Browse Quick Picks and Search result selections use the default discovery context; Browse dashboard mixes explicitly keep their mix continuation and then allow online discovery. Liked, Downloads, Recently Played, and selected playlists pass the remaining collection as the queue context. Album and Community playlist playback also retain their own remaining tracks.
- No queue-mode mismatch was confirmed in these source paths. The existing 11 queue helper tests cover discovery-vs-collection defaults, but they do not mount the React views or prove every click path in a live browser. Desktop and mobile interaction checks remain pending with the other queue items above.

### Queue suggestion failure feedback — 2026-12-12

- Source review found that recommendation request failures were swallowed in the player detail effect. The player and queue then showed the same “no songs” copy used for a successful empty result, so the user could not tell a real empty queue from a failed request or recover without leaving the view.
- Separated loading, offline, service-unavailable, successful-empty, and request-error states. Queue and player now expose an inline retry for failed discovery suggestions, including when some suggestions are already present. Selecting a track no longer marks suggestions as loading unless the detail view starts a request.
- Verification: TypeScript passed; queue sequence regression tests passed 11/11; targeted ESLint completed with 0 errors and 53 existing unused-code warnings in `app/page.tsx`; `npm run build` passed with existing Vite sourcemap/config and chunk-size warnings. Rebuilt and recreated only the web container; web, backend, and PostgreSQL are healthy.
- Browser interaction could not be rechecked because local-origin navigation is blocked in this session. The retry behavior still needs direct desktop/mobile, theme, offline/reconnect and signed-in browser verification. The website remains local-only; no production deployment was made.

### Background queue refill recovery — 2026-12-12

- A follow-up trace found a second swallowed-error path: `refillAutoplayBuffer()` ran while the player detail view was closed and silently discarded a rejected recommendation request. In that state the queue dialog could show “No suggestions available” without the retry state, even though the new inline recovery worked when the player was open.
- Background refill failures now mark discovery suggestions as failed only when the same playback chain is still active and the browser is online. A successful refill clears the error; maintenance mode now stops the refill request entirely. The queue now tracks active background refill requests as loading, so it does not announce an empty result while waiting. Offline and unavailable-service messages take precedence over the retryable network error. The existing queue retry callback can recover the modal without changing the selected queue context.
- The natural-track-end emergency recommender now enters the same loading state and records a retryable error only if that playback request and queue generation are still current. This keeps a delayed or stale response from putting an error on a newer track.
- Verification after these changes: queue-order tests passed 11/11; playback error wording tests passed 3/3; `npx tsc --noEmit` passed; focused ESLint passed with 0 errors and the same 53 pre-existing unused-code warnings; the Docker build ran `npm run build` successfully with existing Vite sourcemap/config and bundle-size warnings. Rebuilt and recreated only `web`; web, backend and PostgreSQL report healthy, and web logs show `/api/luma/health` returning 200.
- The React click flow still needs browser reproduction because local-origin browser navigation remains blocked in this session. This change is local only; no hosted deployment was made.

### Trusted proxy IP forwarding — 2026-12-12

- Security review found that the backend accepted `X-Luma-Client-IP` without proving the request came through the web proxy. If the backend is directly reachable, a caller could forge that header to evade per-IP rate limits or misattribute registration metadata. CORS and `Origin` checks are not authentication for direct HTTP clients.
- The web API routes now attach a server-only `X-Luma-Proxy-Secret`; the backend trusts the forwarded client IP only when the shared secret matches using constant-time comparison. Direct backend/API clients continue to work, but their rate limits and IP attribution use the socket peer address. The browser cannot provide this header through the proxy because it is not copied from incoming requests.
- Added backend regression cases for absent/mismatched/matching proxy secrets and web configuration validation. Verification: web API guard tests passed 16/16, trusted-proxy cases passed 3/3, and the full backend unittest suite passed 90/90. `npx tsc --noEmit`, targeted ESLint (0 errors), `git diff --check`, and `docker compose config --quiet` passed. An existing report rate-limit fixture was updated to model the authenticated proxy header; the first full-suite run caught that compatibility gap and the rerun passed.
- Rebuilt and recreated local Compose `web` and `backend`. The web container's own `/api/luma/health` check returned 200; Docker reports web, backend, and Postgres healthy. The build retains existing Vite sourcemap/config and bundle-size warnings.
- Local Compose uses a development fallback secret. Before hosted rollout, set a random matching `LUMA_BACKEND_PROXY_SECRET` in the Cloudflare Worker and backend service, then restart/redeploy both. If omitted, the backend intentionally ignores forwarded IPs; hosted web requests then share the Worker egress IP for rate limiting. This session did not change hosted secrets or deploy production. Signed-in browser and remote-deployment checks remain pending.

### Queue flow recheck — 2026-12-12

- Re-read the current selection callbacks and automatic track-end handler. Browse suggested tracks and Search selections start discovery mode; Browse mixes keep their remaining mix tracks before online recommendations; Songs collections, Favorites, Downloads, Recently Played, albums, and playlists pass their remaining collection tracks. I did not find a source-level path that redirects Browse/Search selections to the Downloads queue.
- Re-ran `npm run test:web-queue`: 11/11 passed. These tests exercise the pure ordering/identity helpers, including manual entries, forward history, collection tails, duplicate recordings, shuffle, and queue mode. They do not execute React handlers, HTML media `ended`, or device/browser playback.
- Local Compose currently reports web, backend, and PostgreSQL healthy; `http://127.0.0.1:8787/api/luma/health` returned HTTP 200. The web/backend images were built before this recheck; no queue source was changed or rebuilt in this pass.
- Remaining evidence gap: browser policy still prevents inspecting the running site’s UI in this session, so natural track-end, queue-empty recovery, rapid next/previous, reorder feedback, restored state, and mobile interaction remain unverified. No defect was confirmed by this source pass; do not treat that as proof the live queue is correct.

### Browser back-navigation source review — 2026-12-12

- Traced the URL router and history handlers after the earlier report that Back from Profile did not return to Browse. Internal navigation writes a new `?view=...` history entry; `popstate` parses that entry and restores the active view, search query, playlist, album, artist, and player state as applicable. Player entry also records a source route and restores its scroll/search context on Back.
- This source path appears consistent for navigation performed inside the running app. It does not prove the reported Edge “This page couldn’t load” screen or a directly opened `?view=profile` URL; the exact failing browser sequence remains unverified and no navigation fix is claimed.
- No product code changed during this source review; Docker was not rebuilt for it.

### Artwork proxy redirect validation — 2026-12-12

- Security review found that `/artwork` checked the final redirect host only after `urllib` had already followed the redirect. The incoming artwork URL was host-allowlisted, but an unexpected redirect could still make the backend contact an unapproved destination before rejecting its response.
- The proxy now accepts only HTTPS URLs from the three catalog image hosts on the default HTTPS port, without URL credentials. A redirect handler validates each resolved redirect target before urllib opens it; same-host and cross-catalog-host HTTPS redirects remain allowed.
- Added three regression tests for initial URL validation, rejection of a redirect to a private HTTP destination, and acceptance of a redirect between approved image hosts. The full local backend suite passed 93/93; `git diff --check` passed.
- Rebuilt and recreated only the local backend container. Backend, web, and Postgres are healthy; the web health proxy returned `{"ok": true, "service": "luma-yt-dlp"}`. This is local Compose verification only. Browser-rendered cover loading, production behavior, and whether this security gap was involved in a specific missing-cover report remain unverified.

### Exact-track local stream probe — 2026-12-12

- Probed the previously supplied `Into You` video ID (`_tUOs5PAGqs`) through local Compose. `/refresh` returned HTTP 200 with `ready: true`; a bounded range request to `/stream` returned HTTP 206, `audio/webm`, and a 65,536-byte range from a 4,215,561-byte response. The client read only the first ~4 KB and closed the response.
- Backend timing for this cached probe: refresh took 1,640 ms; stream response headers arrived in 52 ms and the first audio chunk in 55 ms. This confirms that this recording and the local stream path were available at the time of the probe, but does not establish the cause of a different or earlier hosted `Stream unavailable` event.
- Docker reports web, backend, and Postgres healthy. Production and browser playback remain unverified; a failing track ID plus its production `/refresh` or `/stream` response is still needed to diagnose the reported incident.

### Backend cache and lock bounds — 2026-12-12

- Memory review found that per-track resolution locks accumulated indefinitely, while lyrics and artist caches had expiry times but no item-count ceiling. This can cause retained Python objects to grow with unique requests even after work completes.
- Resolution locks now use reference counts and are removed after their callers finish, while preserving serialization for simultaneous requests for the same track. Lyrics and artist cache insertions now evict the oldest entries above 256 and 64 items respectively.
- Added resource-bound regression tests for oldest-entry eviction, cleanup of unique resolution locks, and same-track concurrency. Full backend suite passed 96/96; `git diff --check` passed.
- These bounds address specific unbounded in-process structures; they do not establish that these structures caused the reported Render memory use or guarantee a particular RAM ceiling under load. Production profiling and concurrent-load measurements remain necessary. This change is local Compose only; no production deployment was made.

### Audio-source failure classification — 2026-12-12

- Source review found that resolver failures occurring before the signed audio URL was opened could lose their upstream status. `/refresh` could collapse a resolver rate limit or network outage into “recording unavailable”; `/stream` could return a generic error. That prevented the player from explaining the difference.
- The backend now maps resolver and transport failures to stable codes for rate limits, temporary outages, unavailable recordings, and YouTube verification challenges. `/refresh` preserves temporary failures as retryable responses. The backend logs the path, video ID, exception class, and status for these routes without logging resolver exception text that may contain signed URLs. The player has a specific verification message.
- Verification: full backend suite passed 98/98; audio endpoint tests passed 14/14; playback error message tests passed 4/4; queue sequence tests passed 11/11; TypeScript and `git diff --check` passed. `npm run build` and `docker compose build backend web` passed with existing Vite/vinext source map, dynamic import, and configuration warnings. Recreated local web and backend containers; both are healthy and `/api/luma/health` returned HTTP 200.
- A bounded local proxy probe for `_tUOs5PAGqs` returned `206 audio/webm`, range `bytes 0-4095/4215561`; `/refresh` returned `ready: true`. This verifies the local path for this recording only. It does not identify the cause of any prior production “Stream unavailable” event; production behavior and browser playback remain unverified.

### Pop rap search API recheck — 2026-12-12

- Requeried `GET /api/luma/search?q=Pop%20rap` through the current local web container: HTTP 200, one song, zero artists, and three real album entries. No generated `Radio • Pop rap` entity was present. Opening the first returned MPRE album through `/api/luma/album` returned two tracks, rather than a zero-song radio shell.
- This confirms the current local API path for this query. The historical screenshot’s exact click path and rendered album page were not replayed in a browser, so the UI-level report is not marked fully closed on this evidence alone.

### Backend request and search-worker bounds — 2026-12-12

- Resource review found that `ThreadingHTTPServer` created a thread for every incoming request, and Search created a fresh thread pool for each query that needed YouTube fallback. The per-query pools could multiply active threads as concurrent searches grew, even though caches were bounded.
- `LumaServer` now admits at most 64 simultaneous requests by default (configurable with `LUMA_MAX_CONCURRENT_REQUESTS`, clamped to 8–128). Further requests get a bounded, retryable HTTP 503 `service_busy` response with `Retry-After: 2`; only four small rejection handlers can run at once. Search fallbacks share one process-wide 8-worker pool instead of allocating up to two threads per search. Playback displays an actionable busy message.
- Added an HTTP integration regression that holds the only request slot, submits a POST, and verifies a valid retryable 503 response; it passed. Full backend tests passed 99/99; playback error tests 5/5; queue tests 11/11; TypeScript and `git diff --check` passed. `npm run build` and `docker compose build backend web` passed with the repository’s existing Vite/vinext warnings.
- Recreated local web and backend services; both are healthy, and `/api/luma/health` returns HTTP 200. With the cap active, `/refresh` for `_tUOs5PAGqs` returned `ready: true` and a bounded `/stream` request returned `206 audio/webm`, 4,096 bytes. A post-restart `docker stats` snapshot showed backend 147.5 MiB, web 388.2 MiB, and Postgres 83.6 MiB; this was an idle/local snapshot, not a load test or a Render memory measurement.
- The concurrency cap bounds local per-process work and sheds load rather than queueing indefinitely. It does not prove a 64-request workload fits every host or that the prior Render RAM report is solved; concurrent-load profiling and production telemetry remain necessary. No hosted deployment was made.

### Search audio prewarm queue bound — 2026-12-12

- Follow-up review found that album-audio prewarming still submitted unique search results to `ThreadPoolExecutor` without limiting its pending work. The cache was bounded, but the executor queue and its in-flight future map could continue growing during bursts of searches.
- Search prewarming now reserves at most 16 in-flight jobs, including tasks waiting for one of the four workers. Once full, it skips only speculative prewarming; playback can still resolve that track on demand. Reservations are released after success or failure, and invalid video IDs are not scheduled.
- Verification: resource-bound regression proves the 16-job ceiling, duplicate coalescing, and slot cleanup; all 100 backend tests passed in the backend container. Playback error tests passed 5/5, queue sequence tests 11/11, TypeScript and `git diff --check` passed. Docker backend and web builds passed, and both local services were recreated; web/backend health checks returned healthy and `/api/luma/health` returned HTTP 200.
- Current idle local snapshot: backend 150.5 MiB, web 339.8 MiB, PostgreSQL 82.79 MiB. This is a single-machine, low-traffic snapshot, not a concurrency benchmark or production measurement. No Render deployment was made.

### Website activity metric clarity — 2026-12-12

- The admin activity panel reported unique Google accounts and total browser sessions, but omitted how many sessions were actually signed in. That made two active devices look like one user whenever the UI focused on the deduplicated account count.
- The backend now returns `googleBrowserSessions` separately. The panel distinguishes unique Google accounts, signed-in browser sessions, local listeners, anonymous sessions, and all sessions, and explains that several tabs/devices under one Google identity count as one account but multiple sessions. Older backend responses default the new field to zero so web/backend rollouts remain compatible.
- Verification: presence integration tests passed 4/4, including two separate Google accounts and two tabs under one account; TypeScript passed; API guard tests passed 16/16; `git diff --check` passed. Rebuilt/recreated local backend and web; both are healthy and `/api/luma/health` returned HTTP 200.
- The code-level and synthetic-account cases verify the counting rules. Real sessions on two separately signed-in devices could not be observed in this browser pass, so that live scenario remains pending; a second browser without a Luma Google session will correctly appear as an unidentified session instead of a signed-in Google session.

### Google-family listener deletion access check — 2026-12-12

- The listener manager allows deleting a synced household profile, while the backend permits deletion only to the Google identity that owns the household link (or the owning device for an unsynced local profile). This is the correct boundary; the visible failure can occur when the current browser session belongs to a different Google account, for which the client explicitly asks to reconnect the owner account.
- Added an HTTP integration regression: a different Google account receives 404 for the synced household profile; the owning account can delete it even from a different device ID, and the profile disappears from that account's restored household list.
- Full backend suite passed 101/101 using the repository virtual environment. Existing UI reconnect flow and actual user account were not exercised; no stored family profile was modified.

### Stream-unavailable follow-up checkpoint — 2026-12-12

- Rechecked the current local Compose state: `web`, `backend`, and `db` are running and healthy. No Edge window was open, so no live browser playback was observed in this pass.
- The backend currently retains 242 log lines; none contains a `/stream` or `/refresh` request or a source-resolution timing entry. There is no playback attempt to correlate with the user's error, so this is not evidence that the reported track now works.
- Re-ran audio proxy regressions (14/14), player recovery-message tests (5/5), and queue sequence tests (11/11); all passed. These cover mocked upstream failures and queue helpers, not the React media-element flow or the hosted provider response for the user's failing recording.
- A fresh broader verification also passed: all 101 backend tests, all 16 web API guard tests, all 3 Google profile-state tests, and `npx tsc --noEmit`.
- Rechecked the current lockfile against npm advisories: both `npm audit` and `npm audit --omit=dev` report zero vulnerabilities. This is dependency-advisory evidence only; it does not replace the app's authorization and runtime checks above.
- Exact cause remains unconfirmed. Next useful evidence is a live failed title/video ID and corresponding `/refresh` or `/stream` response from the same environment; the player message alone cannot distinguish an unavailable recording from a provider challenge, rate limit, timeout, or dropped stream.


### Offline download progress render throttling — 2026-12-12

- Source review found that every downloaded network chunk triggered a React state update for visible transfer text, while a second progress state was never rendered. Removed the dead state and rate-limited visible progress updates to once per 250 ms; starting/finishing/failing and switching tracks still update immediately.
- Verification: the focused helper tests pass 3/3. TypeScript, focused ESLint (0 errors; 52 existing unused-code warnings in the large `app/page.tsx`), and the production Docker build passed. Recreated only the local `web` container; `web`, `backend`, and `db` report healthy.
- Browser verification remains pending. Edge opened to a blank tab, but the desktop helper failed twice to activate its window; no visual or real download-flow claim is made from this check. The specific production `Stream unavailable` report also remains undiagnosed because no failing track ID/response was captured. No production deployment was made.



### Audio-provider verification challenge classification — 2026-12-12

- Source review found that the `/refresh` probe treated every upstream 403 as a missing recording. When the provider’s response body says it requires bot verification, Luma previously discarded that distinction and could report the track as unavailable.
- The probe and direct stream path now inspect only the first 4 KB of a 403 body in memory. A recognized verification challenge maps to `source_authentication_required`; the body is closed and neither logged nor returned. Ordinary 403/410 expiry handling and same-recording fallback remain unchanged.
- Verification: focused audio tests pass 16/16; the full backend suite passes 103/103. Python syntax compilation passed. Rebuilt and recreated only the local backend; web, backend, and PostgreSQL report healthy.
- This makes challenge failures more accurately diagnosable; it does not bypass provider verification or prove that this was the user’s particular incident. Edge’s blank window could not be activated after the documented recovery retry, and no track ID or matching failed response was captured. Hosted playback remains unverified; no production deployment was made.



- Follow-up after the recovery-copy update: rebuilt and recreated local `web`; `web`, `backend`, and `db` are all healthy. `git diff --check` passes for the touched files. Edge still failed its one permitted activation retry, so no screenshot or real browser playback assertion was added.



### Refreshing rejected signed audio URLs before fallback — 2026-12-12

- Code-path review found that the player asks `/refresh` before `/stream`. The refresh probe reported a cached signed-URL 403/410 as unavailable and moved straight to album alternatives, so the stream handler’s same-recording refresh recovery could never run for that playback attempt.
- The probe now distinguishes expired/rejected signed URLs, invalidates cached entries for the requested, source, and canonical recording IDs, resolves the same recording again, and probes the new URL before trying up to three same-album alternatives. Provider verification challenges and temporary rate limits remain distinct.
- Verification: the audio proxy suite passes 18/18; the full backend suite passes 105/105; Python syntax compilation passed. The backend Docker image was rebuilt and recreated, and `web`, `backend`, and PostgreSQL are healthy.
- This closes a confirmed stale-URL retry defect in the local code path. It is a strong candidate for one class of “Stream unavailable” failures, but the user’s exact production track/error is still unknown and hosted playback has not been verified because Edge activation remains unavailable. No hosted deployment was made.


### Playback and queue recheck — 2026-12-12

- Rechecked the currently running local containers: `luma-music-web-1`, `luma-music-backend-1`, and `luma-music-db-1` are healthy. This confirms local Docker state only; there was no production deployment.
- Re-ran the relevant current-source checks: queue sequence 11/11, playback recovery messages 5/5, audio proxy 18/18. All passed. Source review confirms Browse mixes explicitly use discovery mode while collection playback keeps its selected collection tail. No new queue regression was proven, so no queue code was changed in this pass.
- Backend logs since the current backend start contain health checks and maintenance-status reads, but no `/refresh` or `/stream` attempt. They therefore provide no evidence about the user’s latest failing track. The previously fixed stale signed-URL path remains a plausible failure class, not a confirmed cause of this incident.
- Edge/browser playback is still not visually verified. The exact failing track and its matching `/refresh` or `/stream` response remain necessary to identify the reported failure; no claim is made that local API tests prove end-to-end browser playback.


### Luma API proxy method allowlist — 2026-12-12

- The web proxy now rejects unknown endpoint paths and HTTP methods before forwarding requests to the backend, returning `404` or `405` with an `Allow` header. The allowlist follows the routes implemented by the web client/backend, including listener profiles, report actions, imports, admin entitlements, and listening-room actions. A follow-up tightened report updates to the exact supported route.
- Verification: API guard tests pass 19/19; `npx tsc --noEmit` and `git diff --check` pass. Rebuilt/recreated only the local `web` container. It reports healthy; `GET /api/luma/health` returns 200 and `POST /api/luma/health` returns 405 with `Allow: GET`. Backend and database containers remain healthy.
- This is local Docker only; no hosted deployment was made. Edge visual verification remains pending because the available Edge window could not be activated, and this proxy check does not diagnose the user’s specific `Stream unavailable` track.
- A follow-up tightened `OPTIONS` responses to advertise only methods for known paths and return 404 for unknown routes. Cross-checking the client’s API calls then found `/public-profiles` was used by the web UI but missing from the new allowlist; added it as read-only and covered it in the route test before rebuilding. API guard tests pass 20/20; TypeScript and `git diff --check` pass. Rebuilt/recreated only the local web container again; Docker reports web, backend, and database healthy. The browser origin gate denied opening `http://localhost:8787`, so the live UI and playback flow remain unverified.

### Community playlist unpublish feedback — 2026-12-12

- The backend returned `published: false` even when the requested public playlist ID did not exist for that profile. The client would therefore show a successful “private again” message despite no deletion.
- Unpublish now returns 404 when the profile has no matching public copy, preserving the client’s existing playlist state on failure. The integration test covers anonymous publish rejection, wrong-account publish/unpublish rejection, missing-ID unpublish, successful owner unpublish, and the public link disappearing afterward.
- Verification: focused integration test passed; full backend suite passed 105/105. Rebuilt/recreated only the local backend; Docker reports web, backend, and database healthy. Browser UI confirmation remains pending because the browser permission gate still denies localhost access; no production deployment was made.

### Queue source recheck — 2026-12-12

- Reviewed the current web handlers for clear queue, back/next, and natural end. Clearing leaves the current track playing, switches to manual/autoplay-off, and retains valid backward history; boundary actions return a user-facing message instead of trying to advance an empty list. No source-level regression was proven in this pass, so queue behavior still needs end-to-end browser verification.

### Next-button loading state — 2026-12-12

- Source review found that the player enabled Next while recommendations were still loading, although `stepTrack` only advances using tracks already present in the playback sequence. A tap in that interval could do nothing except report that suggestions were not ready.
- The Next control now enables for queued tracks or already available discovery tracks. While the discovery request is pending, the desktop player and full player label the disabled control “Finding songs”; the queue helper test covers loading-without-results, ready suggestions, collection items, manual mode, and maintenance mode.
- Verification: queue helper tests pass 12/12, `npx tsc --noEmit` passes, focused ESLint reports 0 errors (52 existing unused-code warnings in `app/page.tsx`), and `npm run build` passes with existing Vite/Vinext sourcemap and large-chunk warnings. Rebuilt local `web`; `docker compose ps` reports web, backend, and database healthy. `git diff --check` passes.
- Browser-rendered confirmation remains pending because the saved browser policy denied access to the local origin. This change is in local Compose only; no hosted deployment was made.

### Rebuild local Docker from current workspace — 2026-12-14

- User pointed out that the local workspace changes were not visible in Docker. Inspection confirmed the web container was still using an image created about 39 hours earlier; the backend container was also using an older image.
- Rebuilt both `web` and `backend` from the current workspace and explicitly recreated both services after noticing Compose had built a new backend image but left the old container running. The database and its persistent volume were not recreated.
- Verification: web and backend container image IDs now match their current local image tags; web, backend, and PostgreSQL report healthy; `GET http://127.0.0.1:8787/api/luma/health` returns `{"ok":true,"service":"luma-yt-dlp"}`. The Docker production build completed; existing Vinext/Vite sourcemap/configuration and large-chunk warnings remain.
- Source recheck: Browse recommendations/Quick Picks and query-based Search track selection call `selectTrack(track)` and resolve to discovery mode; dashboard mixes explicitly override to discovery. The Songs view retains the selected Songs collection tail only when a collection tab is active. Playlist playback passes its remaining playlist tracks. Queue helper tests pass 12/12 and TypeScript passes. These checks do not exercise every React click path.
- Edge was already at the local player route. It reported user activity during an attempted queue interaction, so I stopped sending actions until a fresh state was captured. A later screenshot showed the queue sheet with `Secrets` in progress, one upcoming playback-history item (`i'm yours`), and a distinct autoplay-suggestions section. This snapshot is consistent with forward history plus recommendations but does not prove which user action produced the state. The tab was not hard-refreshed after the Docker rebuild, so the screenshot is not visual proof of the newly loaded bundle; refresh and desktop/mobile flow checks remain pending.

### Docker web image mismatch correction — 2026-12-14

- The user correctly pointed out that `http://127.0.0.1:8787/` still showed the old web build. Rechecking the running container revealed that its recorded image ID (`sha256:cb6fb...`) did not match the current `luma-web:local` tag (`sha256:ec9c...`). The earlier check had compared the tag to itself and therefore gave a false confirmation.
- Recreated only the web service with `docker compose up -d --no-deps --force-recreate web`. The new container now records the same image ID as `luma-web:local`; it reaches healthy status and the health endpoint returns HTTP 200. The backend and database were left running.
- The newly created web container starts the current built bundle. Edge may still hold the previous page or service-worker cache; reload the tab to fetch the new assets. No production deployment was made.

### Search negative-cache recovery and current Docker build — 2026-12-14

- The report from the second computer was reproducible: search requests returned an empty payload even for common queries. The backend held empty catalog responses for 15 minutes, and the frontend also cached successful-but-empty payloads in memory; retrying could therefore repeat the same empty result.
- Backend cache policy now keeps positive catalog results for 15 minutes but expires empty results after 15 seconds for mixed search, typeahead, and category searches. The frontend stores only positive search results, and “Try again” removes the current query from its local cache before requesting it again.
- Verification: focused backend search tests pass 46/46; `npx tsc --noEmit` passes; `docker compose build web backend` completes. Recreated only `web` and `backend`; both containers match their image tags and report healthy, while PostgreSQL and its volume were left untouched. `sky` returns five tracks through both `127.0.0.1:8787` and the Tailscale hostname, with the same first result. The Tailscale URL serves the freshly built HTML and asset names.
- The other computer may still have the previous app JavaScript open. Close and reopen its Luma tab/PWA while online, or hard-refresh the browser, to load the current design and clear its in-memory search results. Local Docker/Tailscale only; no hosted production deployment was made.

### Browser spot checks on the corrected Docker web image — 2026-12-14

- Opened a fresh Edge tab at `http://127.0.0.1:8787/` after recreating the container. Browse loaded its suggestions and mood mixes after the initial loading state; artwork appeared in the rendered cards.
- Searched `Pop rap`: the all-results page showed 9 songs, 0 artists, and 3 albums. Opening `2010s RAP HITS : 2014-2020 Era` loaded its own cover, album metadata, and 2 tracks. The previous incorrect synthetic `Pop rap` artist / empty `Radio · Pop rap` album did not reproduce in this pass.
- Visually checked the album detail in dark and light themes, then restored dark. The album cover, track rows, sidebar, and player remained legible in both desktop screenshots.
- Queue check: adding `Ransom (Remix)` from the track menu displayed “Added to queue” and incremented Up next to 1. The queue separately labeled the current track, manual Up next, and autoplay suggestions. Clearing it displayed “Upcoming queue cleared. Autoplay is off.”, and autoplay was restored. Adding autoplay suggestions then displayed “Added 7 songs to the queue”; the current track stayed `eyes don't lie` during that observation.
- Edge detected new user input while I was cleaning up that second temporary queue operation, so I stopped UI automation and reobserved without acting. The subsequent live state showed Studio, `Love Me Not` playing, and one item queued. Its cause is unknown; I did not change that state. Queue cleanup is therefore unverified after the user resumed browser interaction.
- Still unverified: narrow/mobile viewport, queue reorder/removal/Play next/duplicate/boundary behavior, signed-in cross-account isolation, and the full light/dark flows outside the album detail. The Edge session became user-active during cleanup, so continue only after a fresh browser observation.


### Fullscreen visualizer artwork sizing — 2026-12-14

- The Standard visualizer passed a 520×520 intrinsic size into a thumbnail wrapper, allowing the cover to grow large enough to push the lyrics block out of view.
- The cover now renders inside an explicit square frame capped at 256 px on normal-height screens and 208 px on shorter screens, with a full-size child image using `object-fit: cover`. Its source can still request the higher-resolution asset without controlling the layout size.
- Verification: `npx tsc --noEmit` and `docker compose build web` passed; only the web container was recreated. In a separate local browser tab at 728×638, the Standard visualizer rendered the cover at roughly 200×200 px with clear space below for track details/lyrics. That local test track had no lyrics, so lyric timing/content was not tested. The web, backend, and database containers reported healthy; no user session or database state was changed.
