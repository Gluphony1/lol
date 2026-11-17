"""Import playlist metadata into Luma's own playable catalog."""

from __future__ import annotations

import asyncio
import json
import re
import urllib.error
import urllib.parse
import urllib.request
from typing import Any, Callable


class PlaylistImportError(Exception):
    def __init__(self, status: int, code: str, message: str) -> None:
        super().__init__(message)
        self.status = status
        self.code = code


_PLAYLIST_ID = re.compile(r"^[A-Za-z0-9_-]{10,100}$")
_SPOTIFY_ID = re.compile(r"^[A-Za-z0-9]{10,40}$")
_VIDEO_ID = re.compile(r"^[A-Za-z0-9_-]{11}$")
# Keep imports bounded while allowing large liked-song lists and long playlists.
_MAX_TRACKS = 2000
_MAX_DIAGNOSTIC_EXAMPLES = _MAX_TRACKS
_MAX_PLAYLIST_CONTINUATIONS = 100


def _track_details(entry: dict[str, Any], *, provider: str) -> tuple[str, str]:
    if provider in {"youtube_music", "youtube_music_track"}:
        title = str(entry.get("title") or "").strip()
        artists = entry.get("artists") or []
        artist = ", ".join(
            str(value.get("name") or "").strip()
            for value in artists
            if isinstance(value, dict) and value.get("name")
        ) or str(entry.get("author") or "").strip()
        return title, artist

    title = str(entry.get("name") or "").strip()
    artists = entry.get("artists") or []
    artist = ", ".join(
        str(value.get("name") or "").strip()
        for value in artists
        if isinstance(value, dict) and value.get("name")
    )
    return title, artist


def _diagnostic(title: str, artist: str, reason: str) -> dict[str, str]:
    return {"title": title[:160], "artist": artist[:160], "reason": reason}


def _source(source_url: str) -> tuple[str, str]:
    value = source_url.strip()
    if value.startswith(("spotify:playlist:", "spotify:track:")):
        resource_type = value.split(":", 2)[1]
        playlist_id = value.rsplit(":", 1)[-1]
        if _SPOTIFY_ID.fullmatch(playlist_id):
            return ("spotify_track" if resource_type == "track" else "spotify"), playlist_id
        raise PlaylistImportError(400, "invalid_playlist_url", "That Spotify track or playlist link is invalid.")

    parsed = urllib.parse.urlparse(value)
    host = (parsed.hostname or "").lower()
    if host in {"open.spotify.com", "www.open.spotify.com"}:
        parts = [part for part in parsed.path.split("/") if part]
        # Spotify may prefix shared links with a locale segment, e.g. /intl-es/track/{id}.
        if parts and re.fullmatch(r"intl-[a-z]{2}(?:-[a-z]{2})?", parts[0], re.IGNORECASE):
            parts = parts[1:]
        if len(parts) >= 2 and parts[0] in {"playlist", "track"}:
            resource_type, resource_id = parts[0], parts[1]
            if _SPOTIFY_ID.fullmatch(resource_id):
                return ("spotify_track" if resource_type == "track" else "spotify"), resource_id
        raise PlaylistImportError(400, "invalid_playlist_url", "That Spotify track or playlist link is invalid.")

    if host in {"music.youtube.com", "youtube.com", "www.youtube.com", "m.youtube.com"}:
        query = urllib.parse.parse_qs(parsed.query)
        playlist_id = (query.get("list") or [""])[0]
        if _PLAYLIST_ID.fullmatch(playlist_id):
            return "youtube_music", playlist_id
        video_id = (query.get("v") or [""])[0]
        if parsed.path.rstrip("/") == "/watch" and _VIDEO_ID.fullmatch(video_id):
            return "youtube_music_track", video_id
        raise PlaylistImportError(400, "invalid_playlist_url", "That YouTube Music track or playlist link is invalid.")

    raise PlaylistImportError(
        400,
        "unsupported_playlist_url",
        "Paste a Spotify track or playlist link, or a YouTube Music track or playlist link.",
    )


def _request_json(url: str, access_token: str | None = None) -> dict[str, Any]:
    headers = {"Accept": "application/json", "User-Agent": "Luma-Music-Playlist-Importer/1.0"}
    if access_token:
        headers["Authorization"] = f"Bearer {access_token}"
    request = urllib.request.Request(url, headers=headers)
    try:
        with urllib.request.urlopen(request, timeout=18) as response:
            payload = json.loads(response.read().decode("utf-8"))
            if not isinstance(payload, dict):
                raise ValueError("Invalid response")
            return payload
    except urllib.error.HTTPError as error:
        if error.code == 401:
            raise PlaylistImportError(401, "spotify_authorization_expired", "Reconnect your Spotify account and try again.") from error
        if error.code == 403:
            raise PlaylistImportError(403, "spotify_playlist_access_denied", "Spotify only allows importing playlists you own or collaborate on.") from error
        if error.code == 429:
            raise PlaylistImportError(429, "provider_rate_limited", "Spotify is rate limiting requests. Wait a moment and try again.") from error
        if error.code == 404:
            raise PlaylistImportError(404, "playlist_not_found", "That playlist could not be found or is not available to this account.") from error
        raise PlaylistImportError(502, "provider_unavailable", "The playlist provider could not return this playlist.") from error
    except (TimeoutError, urllib.error.URLError, OSError, ValueError, json.JSONDecodeError) as error:
        raise PlaylistImportError(502, "provider_unavailable", "The playlist provider is temporarily unavailable.") from error


def _finish(
    *,
    provider: str,
    name: str,
    source_url: str,
    source_entries: list[Any],
    catalog_track: Callable[[dict[str, Any]], dict[str, Any] | None],
    spotify_match: Callable[[str, str], dict[str, Any] | None] | None = None,
    truncated: bool = False,
    source_track_count: int | None = None,
) -> dict[str, Any]:
    tracks: list[dict[str, Any]] = []
    unmatched: list[dict[str, str]] = []
    duplicates: list[dict[str, str]] = []
    unavailable: list[dict[str, str]] = []
    unsupported: list[dict[str, str]] = []
    seen: set[str] = set()
    checked_entries = source_entries[:_MAX_TRACKS]
    match_cache: dict[tuple[str, str], dict[str, Any] | None] = {}

    def find_catalog_match(title: str, artist: str) -> dict[str, Any] | None:
        if spotify_match is None or not title or not artist:
            return None
        key = (" ".join(title.casefold().split()), " ".join(artist.casefold().split()))
        if key not in match_cache:
            match_cache[key] = spotify_match(title, artist)
        return match_cache[key]

    for entry in checked_entries:
        if not isinstance(entry, dict):
            unavailable.append(_diagnostic("", "", "The source returned an unreadable track entry."))
            continue
        candidate: dict[str, Any] | None = None
        if provider in {"youtube_music", "youtube_music_track"}:
            candidate = catalog_track(entry)
            title, artist = _track_details(entry, provider=provider)
            if candidate is None:
                # Source IDs may be videos, unavailable recordings, or an older
                # catalog ID. Resolve by title + credited artist, preserving
                # meaningful version labels such as remix/slowed/instrumental.
                candidate = find_catalog_match(title, artist)
        else:
            item = entry.get("item") or entry.get("track") or entry
            if not isinstance(item, dict):
                unavailable.append(_diagnostic("", "", "Spotify returned an unreadable track entry."))
                continue
            title, artist = _track_details(item, provider="spotify")
            if item.get("type") not in {None, "track"} or item.get("is_local"):
                unsupported.append(_diagnostic(title, artist, "This source item is not an importable song."))
                continue
            candidate = find_catalog_match(title, artist)
        if candidate is None:
            if not title:
                unavailable.append(_diagnostic("", artist, "The source did not provide a song title."))
            elif provider in {"youtube_music", "youtube_music_track"} and entry.get("isAvailable") is False:
                unavailable.append(_diagnostic(title, artist, "The source marks this song as unavailable."))
            else:
                unmatched.append(_diagnostic(title, artist, "No confident playable match was found in Luma."))
            continue
        video_id = str(candidate.get("videoId") or candidate.get("id") or "")
        if not video_id:
            unavailable.append(_diagnostic(title, artist, "Luma found a result without a playable track ID."))
            continue
        if video_id in seen:
            duplicates.append(_diagnostic(title, artist, "This Luma recording was already added from the source playlist."))
            continue
        seen.add(video_id)
        tracks.append(candidate)

    actual_source_count = (
        max(source_track_count, len(source_entries))
        if source_track_count is not None
        else len(source_entries)
    )
    checked_track_count = len(checked_entries)
    unprocessed_track_count = max(0, actual_source_count - checked_track_count)
    accounted_track_count = len(tracks) + len(unmatched) + len(duplicates) + len(unavailable) + len(unsupported)
    accounting_gap_count = max(0, checked_track_count - accounted_track_count)
    if unprocessed_track_count > 0 or len(source_entries) > _MAX_TRACKS:
        truncated = True
    return {
        "provider": (
            "spotify" if provider == "spotify_track"
            else "youtube_music" if provider == "youtube_music_track"
            else provider
        ),
        "name": name[:100] or "Imported playlist",
        "sourceType": "track" if provider in {"spotify_track", "youtube_music_track"} else "playlist",
        "sourceUrl": source_url,
        "sourceTrackCount": actual_source_count,
        "importedCount": len(tracks),
        "unmatchedCount": len(unmatched),
        "unmatched": unmatched,
        "duplicateCount": len(duplicates),
        "duplicates": duplicates[:_MAX_DIAGNOSTIC_EXAMPLES],
        "unavailableCount": len(unavailable),
        "unavailable": unavailable[:_MAX_DIAGNOSTIC_EXAMPLES],
        "unsupportedCount": len(unsupported),
        "unsupported": unsupported[:_MAX_DIAGNOSTIC_EXAMPLES],
        "checkedTrackCount": checked_track_count,
        "unprocessedTrackCount": unprocessed_track_count,
        "accountedTrackCount": accounted_track_count,
        "accountingGapCount": accounting_gap_count,
        "truncated": truncated,
        "tracks": tracks,
    }


def _parse_track_count(value: Any) -> int | None:
    if isinstance(value, int) and not isinstance(value, bool):
        return max(0, value)
    if not isinstance(value, str):
        return None
    raw = value.strip().casefold().replace("\u00a0", " ")
    match = re.search(r"(\d[\d., ]*)(?:\s*)(k|m|mil|mill(?:ion)?s?)?\b", raw)
    if not match:
        return None
    number, suffix = match.groups()
    compact = number.replace(" ", "")
    if suffix:
        normalized = compact.replace(",", ".")
        try:
            multiplier = 1_000_000 if suffix in {"m", "million", "millions"} else 1_000
            return max(0, round(float(normalized) * multiplier))
        except ValueError:
            return None
    # Provider strings commonly format thousands with commas or periods.
    return int(re.sub(r"\D", "", compact)) if re.search(r"\d", compact) else None


def _recover_youtube_music_playlist_pages(ytmusic: Any, playlist_id: str) -> list[dict[str, Any]] | None:
    """Retry playlist pagination without dropping empty/unparseable pages.

    ytmusicapi's public helper stops at the first continuation page that parses
    to zero songs. Some playlists contain removed/private entries on such a
    page while still providing a continuation token. Continue past those pages
    so later playable songs are not silently omitted.
    """
    try:
        from ytmusicapi.continuations import CONTINUATION_ITEMS, get_continuation_token
        from ytmusicapi.navigation import CONTENT, SECTION, TWO_COLUMN_RENDERER, nav
        from ytmusicapi.parsers.playlists import parse_playlist_items

        browse_id = playlist_id if playlist_id.startswith("VL") else f"VL{playlist_id}"
        response = ytmusic._send_request("browse", {"browseId": browse_id}, "")
        section_list = nav(response, [*TWO_COLUMN_RENDERER, "secondaryContents", *SECTION], True)
        shelf = nav(section_list or {}, [*CONTENT, "musicPlaylistShelfRenderer"], True)
        if not isinstance(shelf, dict):
            return None

        first_page = shelf.get("contents") or []
        if not isinstance(first_page, list):
            return None
        entries = parse_playlist_items(first_page)
        continuation_token = get_continuation_token(first_page) if first_page else None
        seen_tokens: set[str] = set()
        page_count = 0

        while (
            continuation_token
            and continuation_token not in seen_tokens
            and page_count < _MAX_PLAYLIST_CONTINUATIONS
            and len(entries) < _MAX_TRACKS + 1
        ):
            seen_tokens.add(continuation_token)
            page_count += 1
            page = ytmusic._send_request("browse", {"continuation": continuation_token})
            continuation_items = nav(page, CONTINUATION_ITEMS, True)
            if not isinstance(continuation_items, list) or not continuation_items:
                break

            # Empty parsed pages can contain only unavailable source entries;
            # keep following their token rather than truncating the playlist.
            entries.extend(parse_playlist_items(continuation_items))
            continuation_token = get_continuation_token(continuation_items)

        return entries
    except Exception as error:
        # The standard ytmusicapi result is still useful if its private
        # continuation shape changes; the response will report any gap.
        print(f"[luma-audio] YouTube Music playlist pagination recovery failed: {error}")
        return None


async def _scrape_spotify_playlist(playlist_id: str) -> Any:
    try:
        from spotify_scraper import AsyncSpotifyClient
        from spotify_scraper.errors import NotFoundError, RateLimitedError
    except ImportError as error:
        raise PlaylistImportError(
            503,
            "spotify_import_unavailable",
            "Public Spotify playlist import is unavailable on this server.",
        ) from error

    try:
        async with AsyncSpotifyClient(timeout=20.0, max_concurrency=1) as client:
            return await client.get_playlist(playlist_id, max_tracks=_MAX_TRACKS + 1)
    except RateLimitedError as error:
        raise PlaylistImportError(
            429,
            "provider_rate_limited",
            "Spotify is temporarily limiting playlist imports. Try again later.",
        ) from error
    except NotFoundError as error:
        raise PlaylistImportError(
            404,
            "playlist_not_found",
            "That Spotify playlist is private, unavailable, or no longer exists.",
        ) from error
    except Exception as error:
        raise PlaylistImportError(
            502,
            "provider_unavailable",
            "Spotify could not return this playlist right now.",
        ) from error


async def _scrape_spotify_track(track_id: str) -> Any:
    try:
        from spotify_scraper import AsyncSpotifyClient
        from spotify_scraper.errors import NotFoundError, RateLimitedError
    except ImportError as error:
        raise PlaylistImportError(
            503,
            "spotify_import_unavailable",
            "Public Spotify track import is unavailable on this server.",
        ) from error

    try:
        async with AsyncSpotifyClient(timeout=20.0, max_concurrency=1) as client:
            return await client.get_track(track_id)
    except RateLimitedError as error:
        raise PlaylistImportError(
            429,
            "provider_rate_limited",
            "Spotify is temporarily limiting imports. Try again later.",
        ) from error
    except NotFoundError as error:
        raise PlaylistImportError(
            404,
            "track_not_found",
            "That Spotify track is private, unavailable, or no longer exists.",
        ) from error
    except Exception as error:
        raise PlaylistImportError(
            502,
            "provider_unavailable",
            "Spotify could not return this track right now.",
        ) from error

def _spotify_scraper_entries(playlist: Any) -> tuple[list[dict[str, Any]], int]:
    entries: list[dict[str, Any]] = []
    for playlist_track in getattr(playlist, "tracks", ()):
        track = getattr(playlist_track, "track", None)
        if track is None:
            # Keep tombstones in the checked count instead of silently losing
            # their place in the source playlist.
            entries.append({"type": "track", "name": "", "artists": [], "is_local": False})
            continue
        title = str(getattr(track, "name", "") or "").strip()
        artists = [
            {"name": str(getattr(artist, "name", "") or "").strip()}
            for artist in getattr(track, "artists", ())
            if str(getattr(artist, "name", "") or "").strip()
        ]
        entries.append({"type": "track", "name": title, "artists": artists, "is_local": False})
    total = getattr(playlist, "total_tracks", None)
    return entries, int(total) if isinstance(total, int) and total >= 0 else len(entries)


def _import_spotify_with_api(
    *,
    playlist_id: str,
    source_url: str,
    access_token: str,
    catalog_track: Callable[[dict[str, Any]], dict[str, Any] | None],
    spotify_match: Callable[[str, str], dict[str, Any] | None],
) -> dict[str, Any]:
    escaped_id = urllib.parse.quote(playlist_id, safe="")
    playlist = _request_json(f"https://api.spotify.com/v1/playlists/{escaped_id}", access_token)
    entries: list[Any] = []
    offset = 0
    total = 0
    while offset < _MAX_TRACKS:
        page = _request_json(
            f"https://api.spotify.com/v1/playlists/{escaped_id}/items?limit=50&offset={offset}",
            access_token,
        )
        page_items = page.get("items") or []
        if not isinstance(page_items, list) or not page_items:
            break
        entries.extend(page_items)
        offset += len(page_items)
        total = int(page.get("total") or offset)
        if offset >= total:
            break
    return _finish(
        provider="spotify",
        name=str(playlist.get("name") or "Spotify playlist"),
        source_url=source_url,
        source_entries=entries,
        catalog_track=catalog_track,
        spotify_match=spotify_match,
        truncated=total > _MAX_TRACKS,
        source_track_count=total or len(entries),
    )


def import_playlist(
    *,
    source_url: str,
    access_token: str,
    ytmusic: Any,
    catalog_track: Callable[[dict[str, Any]], dict[str, Any] | None],
    spotify_match: Callable[[str, str], dict[str, Any] | None],
) -> dict[str, Any]:
    provider, playlist_id = _source(source_url)
    if provider == "youtube_music":
        try:
            # None follows playlist continuations until the provider stops
            # returning pages. The import layer then applies its own explicit
            # 2,000-track cap and reports anything left unprocessed.
            playlist = ytmusic.get_playlist(playlist_id, limit=None)
        except Exception as error:
            raise PlaylistImportError(502, "provider_unavailable", "YouTube Music could not load this playlist right now.") from error
        entries = playlist.get("tracks") or []
        if not isinstance(entries, list):
            entries = []
        reported_count = _parse_track_count(playlist.get("trackCount"))
        if reported_count is not None and len(entries) < min(reported_count, _MAX_TRACKS):
            recovered_entries = _recover_youtube_music_playlist_pages(ytmusic, playlist_id)
            if recovered_entries is not None and len(recovered_entries) > len(entries):
                entries = recovered_entries
        return _finish(
            provider=provider,
            name=str(playlist.get("title") or "YouTube Music playlist"),
            source_url=source_url,
            source_entries=entries,
            catalog_track=catalog_track,
            source_track_count=reported_count,
            truncated=len(entries) > _MAX_TRACKS,
        )

    if provider == "youtube_music_track":
        try:
            response = ytmusic.get_song(playlist_id)
        except Exception as error:
            raise PlaylistImportError(502, "provider_unavailable", "YouTube Music could not load this track right now.") from error
        details = response.get("videoDetails") if isinstance(response, dict) else None
        if not isinstance(details, dict):
            raise PlaylistImportError(404, "track_not_found", "That YouTube Music track could not be found or is unavailable.")
        title = str(details.get("title") or "").strip()
        artist = str(details.get("author") or "").strip()
        if not title or not artist or details.get("isPrivate") is True:
            raise PlaylistImportError(404, "track_not_found", "That YouTube Music track could not be found or is unavailable.")
        thumbnail = details.get("thumbnail")
        thumbnails = thumbnail.get("thumbnails") if isinstance(thumbnail, dict) else []
        entry = {
            "videoId": playlist_id,
            "title": title,
            "author": artist,
            "artists": [{"name": artist}],
            "duration_seconds": details.get("lengthSeconds"),
            "thumbnails": thumbnails if isinstance(thumbnails, list) else [],
            "isAvailable": True,
        }
        # The listener pasted this exact track, so keep its selected recording
        # when it has no confident equivalent in Luma's catalog.
        return _finish(
            provider=provider,
            name=f"{title} — {artist}",
            source_url=source_url,
            source_entries=[entry],
            catalog_track=catalog_track,
            spotify_match=spotify_match,
            source_track_count=1,
        )

    if provider == "spotify_track":
        track = asyncio.run(_scrape_spotify_track(playlist_id))
        title = str(getattr(track, "name", "") or "").strip()
        artists = [
            {"name": str(getattr(artist, "name", "") or "").strip()}
            for artist in getattr(track, "artists", ())
            if str(getattr(artist, "name", "") or "").strip()
        ]
        artist_names = ", ".join(item["name"] for item in artists)
        entry = {
            "type": "track",
            "name": title,
            "artists": artists,
            "is_local": False,
        }
        return _finish(
            provider=provider,
            name=f"{title} — {artist_names}" if title and artist_names else title,
            source_url=source_url,
            source_entries=[entry],
            catalog_track=catalog_track,
            spotify_match=spotify_match,
            source_track_count=1,
        )

    try:
        playlist = asyncio.run(_scrape_spotify_playlist(playlist_id))
    except PlaylistImportError as error:
        # If the playlist is private, try the already-authorized API path when
        # this client has a token. Public playlists never require a Spotify ID.
        if not access_token.strip() or error.status == 429:
            raise
        return _import_spotify_with_api(
            playlist_id=playlist_id,
            source_url=source_url,
            access_token=access_token,
            catalog_track=catalog_track,
            spotify_match=spotify_match,
        )

    entries, total = _spotify_scraper_entries(playlist)
    return _finish(
        provider=provider,
        name=str(getattr(playlist, "name", "") or "Spotify playlist"),
        source_url=source_url,
        source_entries=entries,
        catalog_track=catalog_track,
        spotify_match=spotify_match,
        truncated=total > _MAX_TRACKS,
        source_track_count=total,
    )
