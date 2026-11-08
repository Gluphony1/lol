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
_MAX_TRACKS = 100


def _source(source_url: str) -> tuple[str, str]:
    value = source_url.strip()
    if value.startswith("spotify:playlist:"):
        playlist_id = value.rsplit(":", 1)[-1]
        if _SPOTIFY_ID.fullmatch(playlist_id):
            return "spotify", playlist_id
        raise PlaylistImportError(400, "invalid_playlist_url", "That Spotify playlist link is invalid.")

    parsed = urllib.parse.urlparse(value)
    host = (parsed.hostname or "").lower()
    if host == "open.spotify.com":
        parts = [part for part in parsed.path.split("/") if part]
        playlist_id = parts[1] if len(parts) >= 2 and parts[0] == "playlist" else ""
        if _SPOTIFY_ID.fullmatch(playlist_id):
            return "spotify", playlist_id
        raise PlaylistImportError(400, "invalid_playlist_url", "That Spotify playlist link is invalid.")

    if host in {"music.youtube.com", "youtube.com", "www.youtube.com", "m.youtube.com"}:
        playlist_id = (urllib.parse.parse_qs(parsed.query).get("list") or [""])[0]
        if _PLAYLIST_ID.fullmatch(playlist_id):
            return "youtube_music", playlist_id
        raise PlaylistImportError(400, "invalid_playlist_url", "That YouTube Music playlist link is invalid.")

    raise PlaylistImportError(
        400,
        "unsupported_playlist_url",
        "Paste a public YouTube Music playlist link or a Spotify playlist link.",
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
    seen: set[str] = set()
    for entry in source_entries[:_MAX_TRACKS]:
        if not isinstance(entry, dict):
            continue
        candidate: dict[str, Any] | None = None
        if provider == "youtube_music":
            candidate = catalog_track(entry)
            if candidate is None and str(entry.get("title") or "").strip():
                artists = entry.get("artists") or []
                artist = ", ".join(
                    str(value.get("name") or "").strip()
                    for value in artists
                    if isinstance(value, dict) and value.get("name")
                ) or str(entry.get("author") or "")
                unmatched.append({
                    "title": str(entry.get("title") or "")[:160],
                    "artist": artist[:160],
                })
        else:
            item = entry.get("item") or entry.get("track") or entry
            if not isinstance(item, dict) or item.get("type") not in {None, "track"}:
                continue
            title = str(item.get("name") or "").strip()
            artist = ", ".join(
                str(value.get("name") or "").strip()
                for value in item.get("artists") or []
                if isinstance(value, dict) and value.get("name")
            )
            if title and artist and not item.get("is_local") and spotify_match:
                candidate = spotify_match(title, artist)
            if candidate is None and title:
                unmatched.append({"title": title[:160], "artist": artist[:160]})
        if candidate is None:
            continue
        video_id = str(candidate.get("videoId") or candidate.get("id") or "")
        if not video_id or video_id in seen:
            continue
        seen.add(video_id)
        tracks.append(candidate)

    actual_source_count = source_track_count if source_track_count is not None else len(source_entries)
    if actual_source_count > _MAX_TRACKS or len(source_entries) > _MAX_TRACKS:
        truncated = True
    return {
        "provider": provider,
        "name": name[:100] or "Imported playlist",
        "sourceUrl": source_url,
        "sourceTrackCount": actual_source_count,
        "importedCount": len(tracks),
        "unmatchedCount": len(unmatched),
        "unmatched": unmatched[:100],
        "truncated": truncated,
        "tracks": tracks,
    }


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


def _spotify_scraper_entries(playlist: Any) -> tuple[list[dict[str, Any]], int]:
    entries: list[dict[str, Any]] = []
    for playlist_track in getattr(playlist, "tracks", ()):
        track = getattr(playlist_track, "track", None)
        if track is None:
            continue
        title = str(getattr(track, "name", "") or "").strip()
        artists = [
            {"name": str(getattr(artist, "name", "") or "").strip()}
            for artist in getattr(track, "artists", ())
            if str(getattr(artist, "name", "") or "").strip()
        ]
        if title:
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
            playlist = ytmusic.get_playlist(playlist_id, limit=_MAX_TRACKS + 1)
        except Exception as error:
            raise PlaylistImportError(502, "provider_unavailable", "YouTube Music could not load this playlist right now.") from error
        entries = playlist.get("tracks") or []
        return _finish(
            provider=provider,
            name=str(playlist.get("title") or "YouTube Music playlist"),
            source_url=source_url,
            source_entries=entries,
            catalog_track=catalog_track,
            truncated=len(entries) > _MAX_TRACKS,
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
