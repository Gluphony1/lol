"""Public Spotify artist and release metadata for the catalog view.

This module is deliberately separate from playlist_import.py: artist browsing
does not change the existing playlist import contract or matching behavior.
"""

from __future__ import annotations

import asyncio
import re
from typing import Any


SPOTIFY_ID = re.compile(r"^[A-Za-z0-9]{22}$")


class SpotifyCatalogError(Exception):
    def __init__(self, status: int, code: str, message: str):
        super().__init__(message)
        self.status = status
        self.code = code


def _image(images: Any) -> str:
    choices = [image for image in (images or ()) if getattr(image, "url", "")]
    if not choices:
        return ""
    largest = max(
        choices,
        key=lambda image: (getattr(image, "width", 0) or 0)
        * (getattr(image, "height", 0) or 0),
    )
    return str(largest.url)


def _artists(items: Any) -> list[str]:
    return [
        str(getattr(item, "name", "") or "").strip()
        for item in (items or ())
        if str(getattr(item, "name", "") or "").strip()
    ]


def _track(track: Any, *, cover: str = "", album: str = "") -> dict[str, Any]:
    track_id = str(getattr(track, "id", "") or "")
    artists = _artists(getattr(track, "artists", ()))
    name = str(getattr(track, "name", "") or "").strip()
    duration_ms = getattr(track, "duration_ms", 0)
    try:
        duration_seconds = max(0, round(int(duration_ms) / 1000))
    except (TypeError, ValueError):
        duration_seconds = 0
    return {
        "id": track_id,
        "title": name,
        "artist": ", ".join(artists),
        "artists": artists,
        "album": album,
        "cover": cover or _image(getattr(track, "images", ())),
        "durationSeconds": duration_seconds,
        "spotifyUrl": str(getattr(track, "url", "") or ""),
    }


def _release(release: Any, release_type: str) -> dict[str, str]:
    release_id = str(getattr(release, "id", "") or "")
    return {
        "id": release_id,
        "title": str(getattr(release, "name", "") or "Untitled release").strip(),
        "type": release_type,
        "cover": _image(getattr(release, "images", ())),
        "spotifyUrl": str(
            getattr(release, "url", "")
            or (f"https://open.spotify.com/album/{release_id}" if release_id else "")
        ),
    }


async def _fetch(method: str, item_id: str) -> Any:
    try:
        from spotify_scraper import AsyncSpotifyClient
        from spotify_scraper.errors import NotFoundError, RateLimitedError
    except ImportError as error:
        raise SpotifyCatalogError(
            503,
            "spotify_catalog_unavailable",
            "Spotify artist browsing is unavailable on this server.",
        ) from error

    try:
        async with AsyncSpotifyClient(timeout=20.0, max_concurrency=1) as client:
            return await getattr(client, method)(item_id)
    except RateLimitedError as error:
        raise SpotifyCatalogError(
            429,
            "spotify_rate_limited",
            "Spotify is temporarily limiting catalog requests. Try again shortly.",
        ) from error
    except NotFoundError as error:
        raise SpotifyCatalogError(
            404,
            "spotify_item_not_found",
            "That Spotify artist or release is private, unavailable, or no longer exists.",
        ) from error
    except SpotifyCatalogError:
        raise
    except Exception as error:
        raise SpotifyCatalogError(
            502,
            "spotify_catalog_error",
            "Spotify could not return this catalog page right now.",
        ) from error


def artist(artist_id: str) -> dict[str, Any]:
    if not SPOTIFY_ID.fullmatch(artist_id):
        raise SpotifyCatalogError(400, "invalid_spotify_artist", "Invalid Spotify artist link.")
    value = asyncio.run(_fetch("get_artist", artist_id))
    name = str(getattr(value, "name", "") or "Artist").strip()
    releases = [
        _release(item, "album")
        for item in (getattr(value, "albums", ()) or ())
    ] + [
        _release(item, "single")
        for item in (getattr(value, "singles", ()) or ())
    ]
    bio = getattr(value, "biography", "")
    if not isinstance(bio, str):
        bio = str(getattr(bio, "text", "") or "")
    top_tracks = [
        _track(item)
        for item in (getattr(value, "top_tracks", ()) or ())[:12]
        if getattr(item, "id", "") and getattr(item, "name", "")
    ]
    try:
        followers = max(0, int(getattr(value, "followers", 0) or 0))
    except (TypeError, ValueError):
        followers = 0
    try:
        monthly_listeners = max(0, int(getattr(value, "monthly_listeners", 0) or 0))
    except (TypeError, ValueError):
        monthly_listeners = 0
    return {
        "artist": {
            "id": artist_id,
            "name": name,
            "cover": _image(getattr(value, "images", ())),
            "bio": bio.strip(),
            "followers": followers,
            "monthlyListeners": monthly_listeners,
            "spotifyUrl": str(
                getattr(value, "url", "")
                or f"https://open.spotify.com/artist/{artist_id}"
            ),
        },
        "releases": releases,
        "topTracks": top_tracks,
    }


def album(album_id: str) -> dict[str, Any]:
    if not SPOTIFY_ID.fullmatch(album_id):
        raise SpotifyCatalogError(400, "invalid_spotify_album", "Invalid Spotify release link.")
    value = asyncio.run(_fetch("get_album", album_id))
    release_name = str(getattr(value, "name", "") or "Release").strip()
    artist_names = _artists(getattr(value, "artists", ()))
    release_date = getattr(value, "release_date", None)
    return {
        "id": album_id,
        "title": release_name,
        "artist": ", ".join(artist_names),
        "cover": _image(getattr(value, "images", ())),
        "year": str(getattr(release_date, "year", "") or ""),
        "spotifyUrl": str(
            getattr(value, "url", "") or f"https://open.spotify.com/album/{album_id}"
        ),
        "tracks": [
            _track(item, cover=_image(getattr(value, "images", ())), album=release_name)
            for item in (getattr(value, "tracks", ()) or ())[:300]
            if getattr(item, "id", "") and getattr(item, "name", "")
        ],
    }


def track(track_id: str) -> dict[str, Any]:
    if not SPOTIFY_ID.fullmatch(track_id):
        raise SpotifyCatalogError(400, "invalid_spotify_track", "Invalid Spotify track link.")
    value = asyncio.run(_fetch("get_track", track_id))
    album_value = getattr(value, "album", None)
    album_name = str(getattr(album_value, "name", "") or "")
    cover = _image(getattr(value, "images", ())) or _image(
        getattr(album_value, "images", ())
    )
    return _track(value, cover=cover, album=album_name)
