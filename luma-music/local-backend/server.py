from __future__ import annotations

import json
import ipaddress
import difflib
import hashlib
import select
import os
import re
import secrets
import socket
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from datetime import datetime, timezone
from concurrent.futures import Future, ThreadPoolExecutor
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any

import yt_dlp
from ytmusicapi import YTMusic
from reporting import ReportAlreadyClaimedError, UserReportStore, normalize_submission
from playlist_import import PlaylistImportError, import_playlist as import_external_playlist


HOST = os.environ.get("LUMA_HOST", "127.0.0.1")
PORT = int(os.environ.get("LUMA_PORT", "8765"))
PROFILE_PATH = Path(os.environ.get("LUMA_PROFILE_PATH") or Path(__file__).with_name("luma-profile.local.json"))
LISTENER_PROFILES_PATH = PROFILE_PATH.with_name("listening-profiles.local.json")
REPORTS_PATH = PROFILE_PATH.with_name("luma-reports.local.json")
MAINTENANCE_PATH = PROFILE_PATH.with_name("luma-maintenance.local.json")
DATABASE_URL = os.environ.get("LUMA_DATABASE_URL", "").strip()
PROFILE_ID = os.environ.get("LUMA_PROFILE_ID", "default").strip() or "default"
PROFILE_ID_PATTERN = re.compile(r"^[A-Za-z0-9_-]{8,80}$")
POSTGRES_SCHEMA_PATH = Path(__file__).with_name("postgres-schema.sql")
PROFILE_KEYS = {
    "liked", "likedTracks", "removedLikedIds", "likedChanges", "current", "volume", "listeningHistory",
    "playbackHistory", "historyCursor", "playlists", "removedPlaylistIds", "profileName",
    "profileEmail", "profileAvatar", "googleEmail", "googleName",
    "profileAccent", "notificationsRead", "upNext", "darkMode", "publicProfileEnabled",
}
PROFILE_MAX_BYTES = 1024 * 1024
MAX_LISTENING_PLAY_COUNT = 10_000
CORRUPTED_PLAY_COUNT_THRESHOLD = 10_000
REPORT_MAX_REQUEST_BYTES = 512 * 1024
GOOGLE_SESSION_TTL_SECONDS = 30 * 24 * 60 * 60
GOOGLE_SESSION_COOKIE = "luma-session"
VIDEO_ID = re.compile(r"^[A-Za-z0-9_-]{11}$")
ALLOWED_ORIGINS = {
    "http://localhost:5173",
    "http://127.0.0.1:5173",
    "http://localhost:8787",
    "http://127.0.0.1:8787",
    *filter(None, os.environ.get("LUMA_ALLOWED_ORIGINS", "").split(",")),
}


def origin_allowed(origin: str | None) -> bool:
    if not origin:
        return True
    if origin in ALLOWED_ORIGINS:
        return True
    try:
        parsed = urllib.parse.urlparse(origin)
        hostname = parsed.hostname or ""
        if parsed.scheme == "https" and hostname.endswith(".ts.net"):
            return True
        # The web UI is published on these ports (localhost, LAN, Tailscale HTTP).
        return parsed.scheme in {"http", "https"} and parsed.port in {5173, 8787, 8788}
    except ValueError:
        return False
RESOLVE_TTL_SECONDS = 20 * 60
SEARCH_LIMIT = 18
SEARCH_CACHE_SECONDS = 15 * 60
RECOMMENDATION_POOL_LIMIT = 120
RECOMMENDATION_MIX_LIMIT = 30
RECOMMENDATION_CACHE_SECONDS = 15 * 60
MAX_CACHE_ITEMS = 256
DOWNLOAD_HTTP_CHUNK_SIZE = 10 * 1024 * 1024
MAX_REQUESTS_PER_MINUTE = 180
PLAYLIST_IMPORT_MAX_REQUESTS_PER_MINUTE = 8
ARTWORK_MAX_REQUESTS_PER_MINUTE = 600
PROFILE_MAX_REQUESTS_PER_MINUTE = 600
GOOGLE_AUTH_MAX_REQUESTS_PER_MINUTE = 30

NON_MUSIC_TERMS = {
    "interview",
    "reaction",
    "reacts",
    "review",
    "trailer",
    "teaser",
    "gameplay",
    "walkthrough",
    "tutorial",
    "podcast",
    "episode",
    "documentary",
    "behind the scenes",
    "making of",
    "fan lyric",
    "news",
    "vlog",
    "shorts",
    "challenge",
    "prank",
}
MUSIC_TERMS = {
    "official audio",
    "official music video",
    "music video",
    "lyric video",
    "lyrics",
    "visualizer",
    "audio",
    "live session",
    "acoustic",
    "remix",
}
NOISY_LABELS = re.compile(
    r"\s*[\[(](?:official\s*)?(?:music\s*)?(?:video|audio|lyrics?|lyric\s+video|visuali[sz]er|mv|hd|4k|subtitulado(?:\s+al\s+espa[nñ]ol)?|espa[nñ]ol|english)[^\])]*[\])]",
    re.IGNORECASE,
)

_cache: dict[str, tuple[float, dict[str, Any]]] = {}
_search_cache: dict[str, tuple[float, dict[str, Any]]] = {}
_suggestion_cache: dict[str, tuple[float, dict[str, Any]]] = {}
_recommendation_cache: dict[str, tuple[float, list[dict[str, Any]]]] = {}
_recommendation_locks: dict[str, threading.Lock] = {}
_lyrics_cache: dict[str, tuple[float, dict[str, Any]]] = {}
_catalog_cache: dict[str, tuple[float, dict[str, Any]]] = {}
_artist_cache: dict[str, tuple[float, dict[str, Any]]] = {}
_artist_search_cache: dict[str, tuple[float, dict[str, Any]]] = {}
_album_audio_cache: dict[str, tuple[float, list[dict[str, Any]]]] = {}
_album_audio_inflight: dict[str, Future[list[dict[str, Any]]]] = {}
_artist_audio_cache: dict[str, tuple[float, list[dict[str, Any]]]] = {}
_artist_audio_inflight: dict[str, Future[list[dict[str, Any]]]] = {}
_fallback_audio_cache: dict[str, tuple[float, list[dict[str, Any]]]] = {}
_search_audio_fallbacks: dict[str, tuple[float, dict[str, Any], list[str]]] = {}
_search_audio_fallback_inflight: dict[str, Future[dict[str, Any] | None]] = {}
_album_track_audio_fallbacks: dict[str, tuple[float, dict[str, Any]]] = {}
_canonical_audio_aliases: dict[str, tuple[float, str]] = {}
_search_inflight: dict[str, Future[dict[str, Any]]] = {}
_suggestion_inflight: dict[str, Future[dict[str, Any]]] = {}
_mood_categories_cache: tuple[float, list[dict[str, str]]] | None = None
_mood_playlists_cache: dict[str, tuple[float, dict[str, Any]]] = {}
_rate_hits: dict[str, list[float]] = {}
_cache_lock = threading.Lock()
_download_staging_directory: Path | None = None
_rate_lock = threading.Lock()
_resolve_locks: dict[str, threading.Lock] = {}
_profile_lock = threading.RLock()
_maintenance_lock = threading.RLock()
_database_lock = threading.Lock()
_report_rate_hits: dict[str, list[float]] = {}
_database_ready = False
_report_store = UserReportStore(REPORTS_PATH)
_ytmusic = YTMusic()
_audio_fallback_executor = ThreadPoolExecutor(max_workers=4)

CATALOG_ROWS = (
    ("rock", "Rock essentials", "Guitars, anthems and alternative classics", "Smells Like Teen Spirit", "Nirvana"),
    ("pop", "Pop right now", "Big hooks and current pop favorites", "Levitating", "Dua Lipa"),
    ("latin", "Latin & trap", "Reggaetón, Latin trap and urbano", "MONACO", "Bad Bunny"),
    ("indie", "Indie & alternative", "Fresh finds beyond the obvious", "Do I Wanna Know?", "Arctic Monkeys"),
    ("electronic", "Electronic pulse", "Dance, house and electronic energy", "Levels", "Avicii"),
)

MOOD_TITLE_TRANSLATIONS = {
    "hip-hop en español": "Spanish-language hip-hop",
    "música mexicana": "Mexican music",
    "rock en español": "Spanish-language rock",
    "urbano": "Latin urban",
}


def resolve_lock(video_id: str) -> threading.Lock:
    with _cache_lock:
        return _resolve_locks.setdefault(video_id, threading.Lock())


def ydl_options(**overrides: Any) -> dict[str, Any]:
    options: dict[str, Any] = {
        "quiet": True,
        "no_warnings": True,
        "skip_download": True,
        "noplaylist": True,
        "socket_timeout": 20,
        "retries": 2,
    }
    options.update(overrides)
    return options


def youtube_http_error_status(error: BaseException) -> int | None:
    """Extract an upstream HTTP status from yt-dlp's wrapped error text."""
    pending: list[BaseException] = [error]
    seen: set[int] = set()
    while pending:
        current = pending.pop()
        if id(current) in seen:
            continue
        seen.add(id(current))
        status = getattr(current, "status", None) or getattr(current, "code", None)
        if status in {403, 429}:
            return int(status)
        match = re.search(
            r"(?:HTTP\s+Error\s*|HTTP\s+|status(?:\s+code)?\s*[:=]?\s*)(403|429)\b",
            str(current),
            re.IGNORECASE,
        )
        if match:
            return int(match.group(1))
        for chained in (current.__cause__, current.__context__):
            if isinstance(chained, BaseException):
                pending.append(chained)
    return None


def download_audio_to_file(
    resolved: dict[str, Any],
    directory: Path,
    progress_hook: Any,
) -> Path:
    """Download the already-selected audio URL using yt-dlp's range-aware HTTP FD."""
    output_template = str(directory / "audio.%(ext)s")
    options = ydl_options(
        skip_download=False,
        noprogress=True,
        http_chunk_size=DOWNLOAD_HTTP_CHUNK_SIZE,
        http_headers=resolved.get("headers") or {},
        outtmpl=output_template,
        progress_hooks=[progress_hook],
        socket_timeout=12,
        retries=1,
        noplaylist=True,
    )
    with yt_dlp.YoutubeDL(options) as ydl:
        result = ydl.download([str(resolved["url"])])
    if result not in (None, 0):
        raise RuntimeError("The audio service could not download this track.")
    audio_files = [
        path
        for path in directory.glob("audio.*")
        if path.is_file() and not path.name.endswith(".part")
    ]
    if len(audio_files) != 1 or audio_files[0].stat().st_size == 0:
        raise RuntimeError("The audio service returned an empty download.")
    return audio_files[0]


def clean_display_text(value: str) -> str:
    value = re.sub(r"\s+", " ", value).strip(" -–—|•")
    return value or "Unknown"


def clean_artist(channel: str, title_artist: str | None = None) -> str:
    if title_artist:
        return clean_display_text(title_artist)
    artist = re.sub(r"\s*-\s*Topic$", "", channel, flags=re.IGNORECASE)
    artist = re.sub(r"^Official\s+", "", artist, flags=re.IGNORECASE)
    artist = re.sub(r"\s+Official$", "", artist, flags=re.IGNORECASE)
    artist = re.sub(r"VEVO$", "", artist, flags=re.IGNORECASE)
    return clean_display_text(artist)


def clean_title(raw_title: str) -> tuple[str, str | None]:
    title = raw_title.split("|")[0].strip()
    previous = None
    while previous != title:
        previous = title
        title = NOISY_LABELS.sub("", title)
    title = re.sub(
        r"\s*[-–—]\s*(?:official\s*)?(?:(?:music|lyric)\s*)?(?:video|audio|lyrics?|visuali[sz]er)\s*$",
        "",
        title,
        flags=re.IGNORECASE,
    )
    title = re.sub(
        r"\s+[-–—]\s+(?:part|track)\s+\d+\s+of\s+\d+\s*$",
        "",
        title,
        flags=re.IGNORECASE,
    )
    parts = re.split(r"\s+[-–—]\s+", title, maxsplit=1)
    if len(parts) == 2 and 1 < len(parts[0]) <= 80 and parts[1].strip():
        return clean_display_text(parts[1]), clean_display_text(parts[0])
    return clean_display_text(title), None


def track_identity(raw_title: str, channel: str) -> tuple[str, str]:
    title, title_artist = clean_title(raw_title)
    channel_artist = clean_artist(channel)
    if title_artist:
        normalized_title = re.sub(r"\W+", "", title).casefold()
        normalized_channel = re.sub(r"\W+", "", channel_artist).casefold()
        # Only treat the channel as the title's artist when the cleaned song
        # title is a full artist-name match. Substring matching misclassified
        # producer credits such as "bye [Altare Remix]" as the artist Altare.
        same_named_artist = normalized_title == normalized_channel or (
            min(len(normalized_title), len(normalized_channel)) >= 9
            and (normalized_title in normalized_channel or normalized_channel in normalized_title)
        )
        if normalized_title and normalized_channel and same_named_artist:
            return clean_display_text(title_artist), channel_artist
    return title, clean_artist(channel, title_artist)


def normalized_text(value: str) -> str:
    return re.sub(r"[^\wáéíóúüñ]+", " ", value.casefold()).strip()


def compact_text(value: str) -> str:
    return "".join(character for character in normalized_text(value) if character.isalnum())


def track_recording_key(track: dict[str, Any]) -> str:
    """Identify an online recording independently of provider-specific video IDs."""
    title = str(track.get("title") or "").split("|", 1)[0].strip()
    delivery_label = r"(?:official\s+)?(?:music\s+)?(?:video|audio|lyrics?(?:\s+video)?|visuali[sz]er|mv|4k|hd)"
    while True:
        without_label = re.sub(rf"\s*(?:\(|\[)\s*{delivery_label}\s*(?:\)|\])\s*$", "", title, flags=re.IGNORECASE)
        without_label = re.sub(rf"\s*[-–—]\s*{delivery_label}\s*$", "", without_label, flags=re.IGNORECASE)
        if without_label == title:
            break
        title = without_label.strip()
    title = compact_text(title)
    artists = sorted(
        compact_text(name)
        for name in re.split(r",|\s+&\s+|\s+feat(?:uring)?\.?\s+|\s+with\s+", str(track.get("artist") or ""), flags=re.IGNORECASE)
        if compact_text(name)
    )
    return f"{title}|{'|'.join(artists)}" if title and artists else f"id:{track.get('videoId') or ''}"


def search_query_variants(query: str) -> list[str]:
    """Normalize the K/DA acronym without doubling the upstream search calls."""
    if compact_text(query) == "kda":
        return ["K/DA"]
    return [query.strip()] if query.strip() else []


def _word_similarity(left: str, right: str) -> float:
    left_key = compact_text(left)
    right_key = compact_text(right)
    if not left_key or not right_key:
        return 0.0
    if left_key == right_key:
        return 1.0
    if min(len(left_key), len(right_key)) < 4 or abs(len(left_key) - len(right_key)) > 2:
        return 0.0
    similarity = difflib.SequenceMatcher(None, left_key, right_key).ratio()
    return similarity if similarity >= 0.78 else 0.0


def token_coverage(query: str, candidate: str) -> float:
    """Measure how much of a query is present, allowing minor spelling and punctuation differences."""
    query_words = [word for word in normalized_text(query).split() if len(word) > 1]
    candidate_words = [word for word in normalized_text(candidate).split() if len(word) > 1]
    if not query_words:
        return 0.0
    if compact_text(query) == compact_text(candidate):
        return 1.0
    if not candidate_words:
        return 0.0
    return sum(max((_word_similarity(word, item) for item in candidate_words), default=0.0) for word in query_words) / len(query_words)


def artist_query_match(query: str, artist: str) -> float:
    """Match a full artist name inside a longer query, including acronyms such as K/DA and small typos."""
    query_compact = compact_text(query)
    artist_compact = compact_text(artist)
    if not query_compact or not artist_compact:
        return 0.0
    if query_compact == artist_compact:
        if query_compact == "kda" and not re.search(r"\bk\s*/\s*da\b", artist, re.IGNORECASE):
            return 0.74
        return 1.0

    # Credits commonly contain several performers. Compare each credited name
    # separately so punctuation in names such as K/DA survives normalization.
    artist_names = [
        name.strip()
        for name in re.split(r",|\s+&\s+|\s+feat(?:uring)?\.?\s+", artist, flags=re.IGNORECASE)
        if compact_text(name)
    ]
    if any(query_compact == compact_text(name) for name in artist_names):
        return 1.0

    query_words = [word for word in normalized_text(query).split() if len(word) > 1]
    artist_words = [word for name in artist_names for word in normalized_text(name).split() if len(word) > 1]
    if not artist_words:
        return 0.0
    matches = [max((_word_similarity(word, candidate) for candidate in query_words), default=0.0) for word in artist_words]
    return sum(matches) / len(matches)


def is_artist_name_query(query: str, artist_name: str) -> bool:
    """Return true when the query is just an artist name, allowing small typos."""
    query_words = [word for word in normalized_text(query).split() if len(word) > 1]
    artist_words = [word for word in normalized_text(artist_name).split() if len(word) > 1]
    if not query_words or not artist_words:
        return False
    if compact_text(query) == compact_text(artist_name):
        return True

    # Let people ask for an artist's music without turning song + artist
    # searches into artist-only results.
    modifiers = {"song", "songs", "track", "tracks", "music", "artist", "artists", "album", "albums", "top", "popular", "discography"}
    while query_words and query_words[-1] in modifiers:
        query_words.pop()
    if len(query_words) != len(artist_words):
        return False

    # Match tokens one-to-one so repeated words or extra query terms cannot
    # accidentally make an unrelated song look like an artist search.
    remaining = list(artist_words)
    for word in query_words:
        if not remaining:
            return False
        candidate = max(remaining, key=lambda item: _word_similarity(word, item))
        if _word_similarity(word, candidate) < 0.78:
            return False
        remaining.remove(candidate)
    return not remaining


def artist_credit_matches(artist_name: str, credits: str) -> bool:
    """Match the requested artist against any individual credited performer."""
    credited_names = [
        name.strip()
        for name in re.split(r",|\s+&\s+|\s+feat(?:uring)?\.?\s+|\s+with\s+", credits, flags=re.IGNORECASE)
        if name.strip()
    ]
    return any(artist_query_match(artist_name, name) >= 0.9 for name in credited_names)


def has_clean_artist_song_match(query: str, artist_name: str, tracks: list[dict[str, Any]]) -> bool:
    query_words = [word for word in normalized_text(query).split() if len(word) > 1]
    remaining = list(query_words)
    for artist_word in [word for word in normalized_text(artist_name).split() if len(word) > 1]:
        if not remaining:
            break
        candidate = max(remaining, key=lambda word: _word_similarity(artist_word, word))
        if _word_similarity(artist_word, candidate) >= 0.78:
            remaining.remove(candidate)

    ignored_words = {"by", "with", "from", "the", "song", "songs", "track", "tracks", "music", "official"}
    song_query = " ".join(word for word in remaining if word not in ignored_words)
    if not song_query:
        return True

    unrequested_versions = {
        "instrumental", "karaoke", "piano", "cover", "slowed", "slow", "sped",
        "acoustic", "live", "extended", "lyrics", "lyric", "loop", "reverb", "mashup",
    }
    for track in tracks:
        if not artist_credit_matches(artist_name, str(track.get("artist") or "")):
            continue
        title_words = set(normalized_text(str(track.get("title") or "")).split())
        if title_words & unrequested_versions:
            continue
        if token_coverage(song_query, str(track.get("title") or "")) >= 0.9:
            return True
    return False


def duration_seconds(value: Any) -> int:
    if isinstance(value, (int, float)):
        return max(0, int(value))
    parts = str(value or "").split(":")
    if not parts or any(not part.isdigit() for part in parts):
        return 0
    total = 0
    for part in parts:
        total = total * 60 + int(part)
    return total


def catalog_view_count(value: Any) -> int:
    """Convert YouTube Music's abbreviated view count to a sortable integer."""
    if isinstance(value, (int, float)):
        return max(0, int(value))
    match = re.match(r"^\s*([\d,.]+)\s*([KMBT])?", str(value or "").upper())
    if not match:
        return 0
    number_text, suffix = match.groups()
    if "," in number_text and "." in number_text:
        number_text = number_text.replace(",", "")
    elif "," in number_text:
        decimal_part = number_text.rsplit(",", 1)[-1]
        number_text = number_text.replace(",", ".") if suffix and len(decimal_part) <= 2 else number_text.replace(",", "")
    try:
        number = float(number_text)
    except ValueError:
        return 0
    multiplier = {"K": 1_000, "M": 1_000_000, "B": 1_000_000_000, "T": 1_000_000_000_000}.get(suffix or "", 1)
    return max(0, int(number * multiplier))


def high_resolution_artwork_url(url: str, requested_size: int = 320) -> str:
    try:
        hostname = urllib.parse.urlparse(url).hostname or ""
    except ValueError:
        return url
    if hostname in {"yt3.googleusercontent.com", "lh3.googleusercontent.com"}:
        size = 320 if requested_size <= 320 else 480 if requested_size <= 480 else 720
        if re.search(r"=w\d+-h\d+[^?]*$", url):
            return re.sub(r"=w\d+-h\d+[^?]*$", f"=w{size}-h{size}-l90-rj", url)
        return f"{url}=w{size}-h{size}-l90-rj"
    if hostname == "i.ytimg.com":
        # maxresdefault is often a generic placeholder for tracks without a
        # maximum-resolution upload. Keep the video-matched hq thumbnail.
        return re.sub(r"/(?:default|mqdefault|sddefault|maxresdefault)\.jpg$", "/hqdefault.jpg", url)
    return url


def best_thumbnail(entry: dict[str, Any]) -> str:
    thumbnails = entry.get("thumbnails") or entry.get("thumbnail") or []
    if isinstance(thumbnails, list):
        for image in reversed(thumbnails):
            if isinstance(image, dict) and image.get("url"):
                return high_resolution_artwork_url(str(image["url"]))
    video_id = str(entry.get("videoId") or entry.get("id") or "")
    return f"https://i.ytimg.com/vi/{video_id}/maxresdefault.jpg"


def remove_inherited_google_avatar(profile_id: Any, payload: dict[str, Any]) -> dict[str, Any]:
    """Keep a Google account photo from masquerading as every family member's photo.

    Older clients sometimes copied the active listener's avatar onto the
    Google-owned profile while merging libraries. If a secondary listener has
    that exact same stored image, treat it as inherited and leave the listener
    photo empty so their own initials/photo are shown instead.
    """
    profile_key = str(profile_id or "").strip()
    avatar = payload.get("profileAvatar")
    if not profile_key or not isinstance(avatar, str) or not avatar:
        return payload

    primary_id = ""
    primary_avatar = ""
    google_avatar = ""
    if DATABASE_URL:
        try:
            ensure_database_profile_store()
            import psycopg

            with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
                row = connection.execute(
                    """
                    SELECT a.profile_id::text, a.avatar_url, COALESCE(p.avatar_id, '')
                    FROM luma_google_accounts a
                    LEFT JOIN luma_google_household_members h ON h.google_sub = a.google_sub
                    LEFT JOIN listening_profiles p ON p.id = a.profile_id
                    WHERE h.profile_id::text = %s OR a.profile_id::text = %s
                    LIMIT 1
                    """,
                    (profile_key, profile_key),
                ).fetchone()
            if row:
                primary_id, google_avatar, primary_avatar = (str(value or "") for value in row)
        except Exception as error:
            print(f"[luma-audio] Could not check listener avatar ownership: {error}")
            return payload
    else:
        accounts_path = PROFILE_PATH.with_name("google-accounts.local.json")
        try:
            accounts = json.loads(accounts_path.read_text(encoding="utf-8")) if accounts_path.exists() else []
            account = next((item for item in accounts if isinstance(item, dict) and (
                str(item.get("profileId") or "") == profile_key
                or profile_key in [str(value) for value in item.get("profileIds", [])]
            )), None)
            if account:
                primary_id = str(account.get("profileId") or "")
                google_avatar = str(account.get("picture") or "")
                records = json.loads(LISTENER_PROFILES_PATH.read_text(encoding="utf-8")) if LISTENER_PROFILES_PATH.exists() else []
                primary = next((item for item in records if isinstance(item, dict) and str(item.get("id") or "") == primary_id), None)
                primary_avatar = str((primary or {}).get("avatarDataUrl") or "")
        except (OSError, json.JSONDecodeError, TypeError):
            return payload

    if primary_id and profile_key != primary_id and avatar in {value for value in (primary_avatar, google_avatar) if value}:
        return {**payload, "profileAvatar": ""}
    return payload


def read_profile(profile_id: str = PROFILE_ID) -> dict[str, Any]:
    if DATABASE_URL:
        try:
            ensure_database_profile_store()
            import psycopg

            with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
                row = connection.execute(
                    "SELECT payload::text FROM luma_profiles WHERE profile_id = %s",
                    (profile_id,),
                ).fetchone()
            if not row:
                return {}
            payload = json.loads(str(row[0]))
            normalized = normalize_saved_profile_payload({key: value for key, value in payload.items() if key in PROFILE_KEYS})
            return remove_inherited_google_avatar(profile_id, normalized)
        except Exception as error:
            print(f"[luma-audio] Could not read PostgreSQL profile: {error}")
            return {}
    with _profile_lock:
        try:
            profile_path = PROFILE_PATH if profile_id == PROFILE_ID else PROFILE_PATH.with_name(f"{PROFILE_PATH.stem}.{profile_id}{PROFILE_PATH.suffix}")
            if not profile_path.exists() or profile_path.stat().st_size > PROFILE_MAX_BYTES:
                return {}
            payload = json.loads(profile_path.read_text(encoding="utf-8"))
            if not isinstance(payload, dict):
                return {}
            normalized = normalize_saved_profile_payload({key: value for key, value in payload.items() if key in PROFILE_KEYS})
            return remove_inherited_google_avatar(profile_id, normalized)
        except (OSError, json.JSONDecodeError):
            return {}


def merge_profile_likes(existing: dict[str, Any], incoming: dict[str, Any]) -> dict[str, Any]:
    """Merge favorite-song edits from devices without dropping concurrent likes."""
    merged = {**existing, **incoming}
    changes: dict[str, dict[str, Any]] = {}
    for source in (existing.get("likedChanges"), incoming.get("likedChanges")):
        if not isinstance(source, dict):
            continue
        for track_id, change in source.items():
            if not isinstance(track_id, str) or not track_id or not isinstance(change, dict):
                continue
            if not isinstance(change.get("liked"), bool):
                continue
            try:
                updated_at = int(change.get("updatedAt") or 0)
            except (TypeError, ValueError):
                continue
            previous = changes.get(track_id)
            if previous is None or updated_at >= int(previous["updatedAt"]):
                changes[track_id] = {"liked": change["liked"], "updatedAt": updated_at}

    removed_ids: list[str] = []
    for source in (existing.get("removedLikedIds"), incoming.get("removedLikedIds")):
        if isinstance(source, list):
            removed_ids.extend(item for item in source if isinstance(item, str) and item)
    removed_ids = list(dict.fromkeys(item for item in removed_ids if changes.get(item, {}).get("liked") is not True))
    removed = set(removed_ids)

    tracks_by_id: dict[str, dict[str, Any]] = {}
    for source in (incoming.get("likedTracks"), existing.get("likedTracks")):
        if not isinstance(source, list):
            continue
        for track in source:
            track_id = profile_track_id(track)
            if track_id and isinstance(track, dict) and not track.get("localUrl"):
                tracks_by_id.setdefault(track_id, track)

    liked_ids: list[str] = []
    for source in (incoming.get("liked"), existing.get("liked")):
        if isinstance(source, list):
            liked_ids.extend(item for item in source if isinstance(item, str) and item)
    liked_ids.extend(tracks_by_id)
    liked_ids.extend(track_id for track_id, change in changes.items() if change["liked"])
    liked_ids = list(dict.fromkeys(
        track_id for track_id in liked_ids
        if track_id not in removed and changes.get(track_id, {}).get("liked") is not False
    ))
    liked_set = set(liked_ids)
    merged_tracks = [track for track_id, track in tracks_by_id.items() if track_id in liked_set]

    merged["liked"] = liked_ids
    merged["likedTracks"] = merged_tracks
    merged["likedChanges"] = changes
    merged["removedLikedIds"] = removed_ids
    removed_playlist_ids = list(dict.fromkeys(
        item
        for source in (existing.get("removedPlaylistIds"), incoming.get("removedPlaylistIds"))
        if isinstance(source, list)
        for item in source
        if isinstance(item, str) and item
    ))[-1000:]
    removed_playlists = set(removed_playlist_ids)
    merged["removedPlaylistIds"] = removed_playlist_ids
    if isinstance(merged.get("playlists"), list):
        merged["playlists"] = [
            playlist for playlist in merged["playlists"]
            if isinstance(playlist, dict) and str(playlist.get("id") or "") not in removed_playlists
        ]
    return merged


def write_profile(payload: dict[str, Any], profile_id: str = PROFILE_ID) -> None:
    clean = {key: value for key, value in payload.items() if key in PROFILE_KEYS}
    clean = normalize_saved_profile_payload(clean)
    clean = remove_inherited_google_avatar(profile_id, clean)
    if DATABASE_URL:
        try:
            ensure_database_profile_store()
            import psycopg

            with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
                # Serialize read/merge/write per listener. Otherwise two devices
                # can both read an old likes list and the later POST wins.
                connection.execute(
                    "SELECT pg_advisory_xact_lock(hashtextextended(%s, 0))",
                    (f"luma-library:{profile_id}",),
                )
                row = connection.execute(
                    "SELECT payload::text FROM luma_profiles WHERE profile_id = %s",
                    (profile_id,),
                ).fetchone()
                existing = json.loads(str(row[0])) if row else {}
                clean = merge_profile_likes(existing if isinstance(existing, dict) else {}, clean)
                clean = normalize_saved_profile_payload(clean)
                encoded = json.dumps(clean, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
                if len(encoded) > PROFILE_MAX_BYTES:
                    raise ValueError("Profile is too large")
                connection.execute(
                    """
                    INSERT INTO luma_profiles (profile_id, payload, updated_at)
                    VALUES (%s, %s::jsonb, now())
                    ON CONFLICT (profile_id) DO UPDATE
                    SET payload = EXCLUDED.payload, updated_at = EXCLUDED.updated_at
                    """,
                    (profile_id, encoded.decode("utf-8")),
                )
                synchronize_profile_tables(connection, profile_id, clean)
                try:
                    canonical_id = str(uuid.UUID(profile_id))
                except (ValueError, AttributeError):
                    canonical_id = ""
                if canonical_id:
                    display_name = str(clean.get("profileName") or "Luma listener").strip()[:60] or "Luma listener"
                    avatar_id = str(clean.get("profileAvatar") or "")[:180_000]
                    connection.execute(
                        "UPDATE listening_profiles SET display_name = %s, avatar_id = %s WHERE id = %s::uuid",
                        (display_name, avatar_id, canonical_id),
                    )
                connection.commit()
            return
        except Exception as error:
            raise OSError("Could not save PostgreSQL profile") from error
    profile_path = PROFILE_PATH if profile_id == PROFILE_ID else PROFILE_PATH.with_name(f"{PROFILE_PATH.stem}.{profile_id}{PROFILE_PATH.suffix}")
    temp_path = profile_path.with_suffix(profile_path.suffix + ".tmp")
    with _profile_lock:
        profile_path.parent.mkdir(parents=True, exist_ok=True)
        existing: dict[str, Any] = {}
        try:
            if profile_path.exists() and profile_path.stat().st_size <= PROFILE_MAX_BYTES:
                loaded = json.loads(profile_path.read_text(encoding="utf-8"))
                if isinstance(loaded, dict):
                    existing = loaded
        except (OSError, json.JSONDecodeError):
            pass
        clean = merge_profile_likes(existing, clean)
        clean = normalize_saved_profile_payload(clean)
        encoded = json.dumps(clean, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        if len(encoded) > PROFILE_MAX_BYTES:
            raise ValueError("Profile is too large")
        temp_path.write_bytes(encoded)
        temp_path.replace(profile_path)


def canonical_listener_id(value: Any) -> str:
    try:
        return str(uuid.UUID(str(value)))
    except (ValueError, AttributeError, TypeError):
        raise ValueError("Invalid listener id") from None


MAX_LISTENER_PROFILES = 7


class ListenerProfileLimitError(ValueError):
    """A device reached its listener profile allowance."""


class ListenerProfileDeviceConflict(ValueError):
    """A profile id belongs to a different browser installation."""


class GoogleAccountProfileConflict(ValueError):
    def __init__(self, profile_id: str):
        super().__init__("This Google account already has a listening profile. Continue with that profile to keep its library separate.")
        self.profile_id = profile_id


class GoogleIdentityVerificationError(Exception):
    def __init__(self, status: int, message: str):
        super().__init__(message)
        self.status = status


def canonical_registration_ip(value: Any) -> str:
    raw = str(value or "").strip().split(",", 1)[0].strip()
    if not raw or raw.casefold() == "unknown":
        return ""
    try:
        address = ipaddress.ip_address(raw)
    except ValueError:
        raise ValueError("The registered network address is invalid.") from None
    if isinstance(address, ipaddress.IPv6Address) and address.ipv4_mapped:
        return str(address.ipv4_mapped)
    return str(address)


def canonical_registration_device_id(value: Any) -> str:
    raw = str(value or "").strip()
    if not raw:
        return ""
    try:
        return str(uuid.UUID(raw))
    except (ValueError, AttributeError, TypeError):
        raise ValueError("The registered device identifier is invalid.") from None


def normalized_google_identity(value: Any) -> dict[str, str] | None:
    if not isinstance(value, dict):
        return None
    google_sub = str(value.get("sub") or "").strip()[:255]
    email = str(value.get("email") or "").strip().lower()[:120]
    if not google_sub or not email or "@" not in email:
        return None
    return {
        "sub": google_sub,
        "email": email,
        "name": re.sub(r"\s+", " ", str(value.get("name") or "")).strip()[:60],
        "picture": str(value.get("picture") or "")[:2000],
    }


def verify_google_access_token(value: Any) -> dict[str, str] | None:
    """Verify a short-lived Google token server-side; never persist the token."""
    if value is None or value == "":
        return None
    if not isinstance(value, str) or len(value) > 4096 or any(character.isspace() for character in value):
        raise GoogleIdentityVerificationError(400, "Google authorization token is invalid.")
    request = urllib.request.Request(
        "https://www.googleapis.com/oauth2/v3/userinfo",
        headers={"Authorization": f"Bearer {value}", "Accept": "application/json"},
    )
    try:
        with urllib.request.urlopen(request, timeout=5) as response:
            if response.status != 200:
                raise GoogleIdentityVerificationError(401, "Google authorization expired. Reconnect the Google account and try again.")
            raw_profile = response.read(64 * 1024 + 1)
    except urllib.error.HTTPError as error:
        if error.code in {400, 401, 403}:
            raise GoogleIdentityVerificationError(401, "Google authorization expired. Reconnect the Google account and try again.") from None
        raise GoogleIdentityVerificationError(503, "Google could not verify this account right now.") from None
    except (urllib.error.URLError, TimeoutError, OSError):
        raise GoogleIdentityVerificationError(503, "Google could not verify this account right now.") from None
    if len(raw_profile) > 64 * 1024:
        raise GoogleIdentityVerificationError(401, "Google returned an invalid account profile.")
    try:
        profile = json.loads(raw_profile.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError):
        raise GoogleIdentityVerificationError(401, "Google returned an invalid account profile.") from None
    if not isinstance(profile, dict) or (
        profile.get("email_verified") is not True and profile.get("verified_email") is not True
    ):
        raise GoogleIdentityVerificationError(401, "Connect a verified Google account to add more listener profiles.")
    identity = normalized_google_identity(profile)
    if not identity:
        raise GoogleIdentityVerificationError(401, "Google did not provide a verified account profile.")
    return identity


def save_google_account(identity: dict[str, str], registration_ip: Any, profile_id: Any = None, add_profile: bool = False) -> None:
    """Persist a verified Google identity and its first-seen registration IP."""
    ip_value = canonical_registration_ip(registration_ip)
    if not ip_value:
        raise GoogleIdentityVerificationError(400, "The registration IP could not be determined.")
    normalized = normalized_google_identity(identity)
    if not normalized:
        raise GoogleIdentityVerificationError(401, "Google did not provide a verified account profile.")
    canonical_profile_id = canonical_listener_id(profile_id) if profile_id else None

    if DATABASE_URL:
        try:
            ensure_database_profile_store()
            import psycopg

            with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
                connection.execute(
                    """
                    INSERT INTO luma_google_accounts (
                        google_sub, email, display_name, avatar_url, registration_ip, profile_id
                    ) VALUES (%s, %s, %s, %s, %s, %s::uuid)
                    ON CONFLICT (google_sub) DO UPDATE SET
                        email = EXCLUDED.email,
                        display_name = EXCLUDED.display_name,
                        avatar_url = EXCLUDED.avatar_url,
                        profile_id = COALESCE(luma_google_accounts.profile_id, EXCLUDED.profile_id),
                        updated_at = now()
                    """,
                    (
                        normalized["sub"], normalized["email"], normalized["name"],
                        normalized["picture"], ip_value, canonical_profile_id,
                    ),
                )
                connection.commit()
        except Exception as error:
            raise OSError("Could not save the Google account") from error
        return

    accounts_path = PROFILE_PATH.with_name("google-accounts.local.json")
    with _profile_lock:
        try:
            existing = json.loads(accounts_path.read_text(encoding="utf-8")) if accounts_path.exists() else []
        except (OSError, json.JSONDecodeError):
            existing = []
        if not isinstance(existing, list):
            existing = []
        previous = next((item for item in existing if isinstance(item, dict) and item.get("sub") == normalized["sub"]), None)
        existing_profile_id = (previous or {}).get("profileId")
        profile_ids = set((previous or {}).get("profileIds") or [])
        if existing_profile_id:
            profile_ids.add(str(existing_profile_id))
        if canonical_profile_id and (not existing_profile_id or add_profile or str(canonical_profile_id) == str(existing_profile_id)):
            profile_ids.add(str(canonical_profile_id))
        account = {
            **normalized,
            "registrationIp": str((previous or {}).get("registrationIp") or ip_value),
            "profileId": existing_profile_id or canonical_profile_id,
            "profileIds": sorted(profile_ids),
            "createdAt": int((previous or {}).get("createdAt") or time.time() * 1000),
            "updatedAt": int(time.time() * 1000),
        }
        accounts = [item for item in existing if not (isinstance(item, dict) and item.get("sub") == normalized["sub"])]
        accounts.append(account)
        temp_path = accounts_path.with_suffix(accounts_path.suffix + ".tmp")
        temp_path.write_text(json.dumps(accounts, ensure_ascii=False), encoding="utf-8")
        temp_path.replace(accounts_path)


def create_google_session(google_sub: str) -> str:
    """Create a revocable opaque session; only its hash is stored server-side."""
    token = secrets.token_urlsafe(32)
    token_hash = hashlib.sha256(token.encode("ascii")).hexdigest()
    expires_at = int(time.time()) + GOOGLE_SESSION_TTL_SECONDS
    if DATABASE_URL:
        ensure_database_profile_store()
        import psycopg

        with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
            connection.execute("DELETE FROM luma_google_sessions WHERE expires_at <= now()")
            connection.execute(
                "INSERT INTO luma_google_sessions (token_hash, google_sub, expires_at) VALUES (%s, %s, to_timestamp(%s))",
                (token_hash, google_sub, expires_at),
            )
            connection.commit()
        return token

    sessions_path = PROFILE_PATH.with_name("google-sessions.local.json")
    with _profile_lock:
        try:
            sessions = json.loads(sessions_path.read_text(encoding="utf-8")) if sessions_path.exists() else []
        except (OSError, json.JSONDecodeError):
            sessions = []
        sessions = [item for item in sessions if isinstance(item, dict) and int(item.get("expiresAt") or 0) > int(time.time())]
        sessions.append({"tokenHash": token_hash, "googleSub": google_sub, "expiresAt": expires_at})
        temp_path = sessions_path.with_suffix(sessions_path.suffix + ".tmp")
        temp_path.write_text(json.dumps(sessions), encoding="utf-8")
        temp_path.replace(sessions_path)
    return token


def google_session_sub(cookie_header: Any) -> str:
    token = ""
    for part in str(cookie_header or "").split(";"):
        name, separator, value = part.strip().partition("=")
        if separator and name == GOOGLE_SESSION_COOKIE:
            token = value.strip()
            break
    if not re.fullmatch(r"[A-Za-z0-9_-]{40,64}", token):
        return ""
    token_hash = hashlib.sha256(token.encode("ascii")).hexdigest()
    if DATABASE_URL:
        ensure_database_profile_store()
        import psycopg

        with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
            row = connection.execute(
                "SELECT google_sub FROM luma_google_sessions WHERE token_hash = %s AND expires_at > now()",
                (token_hash,),
            ).fetchone()
        return str(row[0]) if row else ""

    sessions_path = PROFILE_PATH.with_name("google-sessions.local.json")
    try:
        sessions = json.loads(sessions_path.read_text(encoding="utf-8")) if sessions_path.exists() else []
        match = next((item for item in sessions if isinstance(item, dict) and item.get("tokenHash") == token_hash and int(item.get("expiresAt") or 0) > int(time.time())), None)
        return str(match.get("googleSub") or "") if match else ""
    except (OSError, json.JSONDecodeError, TypeError, ValueError):
        return ""


def google_account_profile_id(google_sub: Any) -> str:
    sub = str(google_sub or "").strip()
    if not sub:
        return ""
    if DATABASE_URL:
        ensure_database_profile_store()
        import psycopg

        with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
            row = connection.execute("SELECT profile_id::text FROM luma_google_accounts WHERE google_sub = %s AND profile_id IS NOT NULL", (sub,)).fetchone()
        return str(row[0]) if row else ""
    accounts_path = PROFILE_PATH.with_name("google-accounts.local.json")
    try:
        accounts = json.loads(accounts_path.read_text(encoding="utf-8")) if accounts_path.exists() else []
        account = next((item for item in accounts if isinstance(item, dict) and item.get("sub") == sub), None)
        return str((account or {}).get("profileId") or "")
    except (OSError, json.JSONDecodeError, TypeError):
        return ""


def google_account_profile_ids(google_sub: Any) -> set[str]:
    sub = str(google_sub or "").strip()
    if not sub:
        return set()
    if DATABASE_URL:
        ensure_database_profile_store()
        import psycopg

        with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
            rows = connection.execute(
                "SELECT profile_id::text FROM luma_google_household_members WHERE google_sub = %s",
                (sub,),
            ).fetchall()
        return {str(row[0]) for row in rows}
    accounts_path = PROFILE_PATH.with_name("google-accounts.local.json")
    try:
        accounts = json.loads(accounts_path.read_text(encoding="utf-8")) if accounts_path.exists() else []
        account = next((item for item in accounts if isinstance(item, dict) and item.get("sub") == sub), None)
        if not account:
            return set()
        profile_ids = {str(value) for value in account.get("profileIds", []) if isinstance(value, str)}
        if account.get("profileId"):
            profile_ids.add(str(account["profileId"]))
        return profile_ids
    except (OSError, json.JSONDecodeError, TypeError):
        return set()


def google_identity_for_sub(google_sub: Any) -> dict[str, str] | None:
    sub = str(google_sub or "").strip()
    if not sub:
        return None
    if DATABASE_URL:
        ensure_database_profile_store()
        import psycopg

        with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
            row = connection.execute("SELECT google_sub, email, display_name, avatar_url FROM luma_google_accounts WHERE google_sub = %s", (sub,)).fetchone()
        return {"sub": str(row[0]), "email": str(row[1]), "name": str(row[2] or ""), "picture": str(row[3] or "")} if row else None
    accounts_path = PROFILE_PATH.with_name("google-accounts.local.json")
    try:
        accounts = json.loads(accounts_path.read_text(encoding="utf-8")) if accounts_path.exists() else []
        account = next((item for item in accounts if isinstance(item, dict) and item.get("sub") == sub), None)
        return normalized_google_identity(account) if account else None
    except (OSError, json.JSONDecodeError, TypeError):
        return None


def public_google_identity(identity: dict[str, str]) -> dict[str, str]:
    return {
        "sub": identity["sub"],
        "email": identity["email"],
        "name": identity["name"],
        "picture": identity["picture"],
    }


def safe_profile_accent(value: Any) -> str:
    accent = str(value or "").strip()
    return accent if re.fullmatch(r"#[0-9A-Fa-f]{6}", accent) else "#606B78"


def public_listener_profile(row: Any) -> dict[str, Any]:
    return {
        "id": str(row[0]),
        "name": str(row[1]),
        "avatarDataUrl": str(row[2] or ""),
        "createdAt": int(row[3] or 0),
        "familySynced": bool(row[4]) if len(row) > 4 else False,
        "profileAccent": safe_profile_accent(row[5]) if len(row) > 5 else "#606B78",
    }


def read_listener_profiles(registration_ip: Any = "", registration_device_id: Any = "", google_sub: Any = "") -> list[dict[str, Any]]:
    ip_value = canonical_registration_ip(registration_ip)
    device_id = canonical_registration_device_id(registration_device_id)
    linked_google_sub = str(google_sub or "").strip()
    if DATABASE_URL:
        ensure_database_profile_store()
        import psycopg

        with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
            connection.execute(
                "SELECT pg_advisory_xact_lock(hashtextextended(%s, 0))",
                (f"luma-listener-profiles:{device_id or ip_value}",),
            )
            if ip_value and not device_id:
                # Keep the old IP-scoped behavior available for clients that
                # have not upgraded to installation ids.
                connection.execute(
                    "SELECT pg_advisory_xact_lock(hashtextextended(%s, 0))",
                    ("luma-legacy-listener-profiles",),
                )
                connection.execute(
                    "UPDATE listening_profiles SET registration_ip = %s WHERE registration_ip = ''",
                    (ip_value,),
                )
            if device_id:
                rows = connection.execute(
                    """
                    SELECT p.id::text, p.display_name,
                        CASE WHEN p.id::text <> a.profile_id::text
                                  AND p.avatar_id <> ''
                                  AND (p.avatar_id = primary_profile.avatar_id OR p.avatar_id = a.avatar_url)
                             THEN '' ELSE p.avatar_id END,
                        (extract(epoch FROM p.created_at) * 1000)::bigint,
                        EXISTS (SELECT 1 FROM luma_google_household_members h WHERE h.profile_id = p.id AND h.google_sub = %s),
                        COALESCE(lp.payload->>'profileAccent', '#606B78')
                    FROM listening_profiles p
                    LEFT JOIN luma_profiles lp ON lp.profile_id = p.id
                    LEFT JOIN luma_google_household_members family ON family.profile_id = p.id AND family.google_sub = %s
                    LEFT JOIN luma_google_accounts a ON a.google_sub = family.google_sub
                    LEFT JOIN listening_profiles primary_profile ON primary_profile.id = a.profile_id
                    WHERE p.registration_device_id = %s
                       OR p.id IN (SELECT profile_id FROM luma_google_household_members WHERE google_sub = %s)
                    ORDER BY p.created_at, p.display_name
                    """,
                    (linked_google_sub, linked_google_sub, device_id, linked_google_sub),
                ).fetchall()
            else:
                rows = connection.execute(
                    """
                    SELECT p.id::text, p.display_name,
                        CASE WHEN p.id::text <> a.profile_id::text
                                  AND p.avatar_id <> ''
                                  AND (p.avatar_id = primary_profile.avatar_id OR p.avatar_id = a.avatar_url)
                             THEN '' ELSE p.avatar_id END,
                        (extract(epoch FROM p.created_at) * 1000)::bigint,
                        EXISTS (SELECT 1 FROM luma_google_household_members h WHERE h.profile_id = p.id AND h.google_sub = %s),
                        COALESCE(lp.payload->>'profileAccent', '#606B78')
                    FROM listening_profiles p
                    LEFT JOIN luma_profiles lp ON lp.profile_id = p.id
                    LEFT JOIN luma_google_household_members family ON family.profile_id = p.id AND family.google_sub = %s
                    LEFT JOIN luma_google_accounts a ON a.google_sub = family.google_sub
                    LEFT JOIN listening_profiles primary_profile ON primary_profile.id = a.profile_id
                    WHERE (p.registration_ip = %s AND p.registration_device_id = '')
                       OR p.id IN (SELECT profile_id FROM luma_google_household_members WHERE google_sub = %s)
                    ORDER BY p.created_at, p.display_name
                    """,
                    (linked_google_sub, linked_google_sub, ip_value, linked_google_sub),
                ).fetchall()
        return [public_listener_profile(row) for row in rows]

    with _profile_lock:
        try:
            if not LISTENER_PROFILES_PATH.exists() or LISTENER_PROFILES_PATH.stat().st_size > PROFILE_MAX_BYTES:
                return []
            records = json.loads(LISTENER_PROFILES_PATH.read_text(encoding="utf-8"))
            if not isinstance(records, list):
                return []
            if ip_value and not device_id:
                changed = False
                for item in records:
                    if isinstance(item, dict) and not str(item.get("registrationIp") or "").strip():
                        item["registrationIp"] = ip_value
                        changed = True
                if changed:
                    temp_path = LISTENER_PROFILES_PATH.with_suffix(LISTENER_PROFILES_PATH.suffix + ".tmp")
                    temp_path.write_text(json.dumps(records, ensure_ascii=False), encoding="utf-8")
                    temp_path.replace(LISTENER_PROFILES_PATH)
            family_profile_ids = google_account_profile_ids(linked_google_sub)
            primary_profile_id = ""
            primary_avatar = ""
            google_avatar = ""
            accounts_path = PROFILE_PATH.with_name("google-accounts.local.json")
            try:
                accounts = json.loads(accounts_path.read_text(encoding="utf-8")) if accounts_path.exists() else []
                account = next((item for item in accounts if isinstance(item, dict) and item.get("sub") == linked_google_sub), None)
                if account:
                    primary_profile_id = str(account.get("profileId") or "")
                    google_avatar = str(account.get("picture") or "")
                    primary = next((item for item in records if isinstance(item, dict) and str(item.get("id") or "") == primary_profile_id), None)
                    primary_avatar = str((primary or {}).get("avatarDataUrl") or "")
            except (OSError, json.JSONDecodeError, TypeError):
                pass
            return [
                {"id": str(item["id"]), "name": str(item["name"]), "avatarDataUrl": "" if str(item["id"]) != primary_profile_id and str(item.get("avatarDataUrl") or "") in {value for value in (primary_avatar, google_avatar) if value} else str(item.get("avatarDataUrl") or ""), "createdAt": int(item.get("createdAt") or 0), "familySynced": str(item["id"]) in family_profile_ids, "profileAccent": safe_profile_accent(read_profile(str(item["id"])).get("profileAccent"))}
                for item in records
                if isinstance(item, dict) and item.get("id") and item.get("name")
                and (
                    (canonical_registration_device_id(item.get("registrationDeviceId")) == device_id if device_id else canonical_registration_ip(item.get("registrationIp")) == ip_value and not item.get("registrationDeviceId"))
                    or str(item.get("id")) in family_profile_ids
                )
            ]
        except (OSError, json.JSONDecodeError, TypeError, ValueError, KeyError):
            return []


def listener_profile_owned_by_google(profile_id: Any, google_sub: Any) -> bool:
    canonical_id = canonical_listener_id(profile_id)
    sub = str(google_sub or "").strip()
    if not sub:
        return False
    if DATABASE_URL:
        ensure_database_profile_store()
        import psycopg

        with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
            row = connection.execute(
                "SELECT 1 FROM luma_google_household_members WHERE profile_id = %s::uuid AND google_sub = %s",
                (canonical_id, sub),
            ).fetchone()
        return bool(row)
    accounts_path = PROFILE_PATH.with_name("google-accounts.local.json")
    try:
        accounts = json.loads(accounts_path.read_text(encoding="utf-8")) if accounts_path.exists() else []
        account = next((item for item in accounts if isinstance(item, dict) and item.get("sub") == sub), None)
        return bool(account and (canonical_id == str(account.get("profileId") or "") or canonical_id in (account.get("profileIds") or [])))
    except (OSError, json.JSONDecodeError, TypeError):
        return False


def write_listener_profile(profile_id: Any, display_name: Any, avatar_id: Any, registration_ip: Any, google_identity_value: Any = None, registration_device_id: Any = "", join_google_group: bool = False, profile_accent_value: Any = "") -> dict[str, Any]:
    canonical_id = canonical_listener_id(profile_id)
    name = re.sub(r"\s+", " ", str(display_name or "")).strip()[:60]
    if not name:
        raise ValueError("A listener name is required")
    avatar = str(avatar_id or "")
    if len(avatar) > 180_000:
        raise ValueError("Listener photo is too large")
    if avatar and not avatar.startswith("https://") and not re.fullmatch(r"data:image/(?:jpeg|png|webp);base64,[A-Za-z0-9+/=]+", avatar) and not re.fullmatch(r"luma-avatar:(?:initials|fox|bear|panda|frog|cat|rabbit|penguin)", avatar):
        raise ValueError("Invalid listener photo")
    requested_accent = str(profile_accent_value or "").strip()
    existing_accent = str(read_profile(canonical_id).get("profileAccent") or "").strip()
    profile_accent = (
        requested_accent
        if re.fullmatch(r"#[0-9A-Fa-f]{6}", requested_accent)
        else existing_accent
        if re.fullmatch(r"#[0-9A-Fa-f]{6}", existing_accent)
        else "#606B78"
    )
    ip_value = canonical_registration_ip(registration_ip)
    device_id = canonical_registration_device_id(registration_device_id)
    google_identity = normalized_google_identity(google_identity_value)
    scope_value = device_id or ip_value

    if DATABASE_URL:
        ensure_database_profile_store()
        import psycopg

        with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
            connection.execute(
                "SELECT pg_advisory_xact_lock(hashtextextended(%s, 0))",
                (f"luma-listener-profiles:{scope_value}",),
            )
            existing = connection.execute(
                "SELECT registration_ip, registration_device_id FROM listening_profiles WHERE id = %s::uuid",
                (canonical_id,),
            ).fetchone()
            linked_account = connection.execute(
                "SELECT profile_id::text FROM luma_google_accounts WHERE google_sub = %s AND profile_id IS NOT NULL",
                (google_identity["sub"],),
            ).fetchone() if google_identity else None
            linked_google_profile = str(linked_account[0]) if linked_account else ""
            current_membership = connection.execute(
                "SELECT google_sub FROM luma_google_household_members WHERE profile_id = %s::uuid",
                (canonical_id,),
            ).fetchone()
            already_in_google_group = bool(
                google_identity
                and current_membership
                and str(current_membership[0]) == google_identity["sub"]
            )
            if linked_google_profile and linked_google_profile != canonical_id and not join_google_group and not already_in_google_group:
                raise GoogleAccountProfileConflict(linked_google_profile)
            other_account = connection.execute(
                """
                SELECT a.email FROM luma_google_accounts a
                WHERE a.profile_id = %s::uuid AND a.google_sub <> %s
                UNION ALL
                SELECT a.email FROM luma_google_household_members h
                JOIN luma_google_accounts a ON a.google_sub = h.google_sub
                WHERE h.profile_id = %s::uuid AND h.google_sub <> %s
                LIMIT 1
                """,
                (canonical_id, google_identity["sub"], canonical_id, google_identity["sub"]),
            ).fetchone() if google_identity else None
            if other_account:
                raise GoogleIdentityVerificationError(409, "This listener is already linked to a different Google account. Keep each account on its own listener profile.")
            if google_identity and current_membership and str(current_membership[0]) != google_identity["sub"]:
                raise GoogleIdentityVerificationError(409, "This listener belongs to a different Google family.")
            google_owns_profile = linked_google_profile == canonical_id or bool(current_membership and str(current_membership[0]) == (google_identity or {}).get("sub"))
            if google_identity and join_google_group:
                group_count = connection.execute(
                    "SELECT count(*) FROM luma_google_household_members WHERE google_sub = %s",
                    (google_identity["sub"],),
                ).fetchone()
                already_in_group = bool(current_membership and str(current_membership[0]) == google_identity["sub"])
                if not already_in_group and group_count and int(group_count[0]) >= MAX_LISTENER_PROFILES:
                    raise ListenerProfileLimitError("This Google family already has 7 profiles.")
            if existing and device_id and canonical_registration_device_id(existing[1]) != device_id and not google_owns_profile:
                raise ListenerProfileDeviceConflict("This profile belongs to another device. A separate profile was created for this device.")
            if existing and not device_id and canonical_registration_device_id(existing[1]) and not google_owns_profile:
                raise ListenerProfileDeviceConflict("This profile belongs to another device.")

            if device_id:
                count = connection.execute(
                    "SELECT count(*) FROM listening_profiles WHERE registration_device_id = %s",
                    (device_id,),
                ).fetchone()
            else:
                count = connection.execute(
                    "SELECT count(*) FROM listening_profiles WHERE registration_ip = %s AND registration_device_id = ''",
                    (ip_value,),
                ).fetchone()
            existing_is_in_scope = google_owns_profile or bool(existing and (canonical_registration_device_id(existing[1]) == device_id if device_id else canonical_registration_ip(existing[0]) == ip_value and not canonical_registration_device_id(existing[1])))
            if (not existing_is_in_scope) and count and int(count[0]) >= MAX_LISTENER_PROFILES and not google_identity:
                if device_id:
                    raise ListenerProfileLimitError("This device already has 7 listener profiles. Connect a verified Google account to add more.")
                raise ListenerProfileLimitError("This network already has 7 listener profiles. Connect a verified Google account to add more.")
            connection.execute(
                """
                INSERT INTO listening_profiles (id, display_name, avatar_id, registration_ip, registration_device_id)
                VALUES (%s::uuid, %s, %s, %s, %s)
                ON CONFLICT (id) DO UPDATE SET
                    display_name = EXCLUDED.display_name,
                    avatar_id = EXCLUDED.avatar_id
                """,
                (canonical_id, name, avatar, ip_value, device_id),
            )
            identity_values: dict[str, Any] = {"profileName": name, "profileAvatar": avatar, "profileAccent": profile_accent}
            if google_identity:
                identity_values["googleEmail"] = google_identity["email"]
                identity_values["googleName"] = google_identity["name"]
            identity_payload = json.dumps(identity_values, ensure_ascii=False)
            connection.execute(
                """
                INSERT INTO luma_profiles (profile_id, payload, updated_at)
                VALUES (%s, %s::jsonb, now())
                ON CONFLICT (profile_id) DO UPDATE SET
                    payload = luma_profiles.payload || EXCLUDED.payload,
                    updated_at = now()
                """,
                (canonical_id, identity_payload),
            )
            if google_identity:
                if not ip_value:
                    raise GoogleIdentityVerificationError(400, "The registration IP could not be determined.")
                connection.execute(
                    """
                    INSERT INTO luma_google_accounts (
                        google_sub, email, display_name, avatar_url, registration_ip, profile_id
                    ) VALUES (%s, %s, %s, %s, %s, %s::uuid)
                    ON CONFLICT (google_sub) DO UPDATE SET
                        email = EXCLUDED.email,
                        display_name = EXCLUDED.display_name,
                        avatar_url = EXCLUDED.avatar_url,
                        profile_id = COALESCE(luma_google_accounts.profile_id, EXCLUDED.profile_id),
                        updated_at = now()
                    """,
                    (
                        google_identity["sub"], google_identity["email"], google_identity["name"],
                        google_identity["picture"], ip_value, canonical_id,
                    ),
                )
                connection.execute(
                    "INSERT INTO luma_google_household_members (profile_id, google_sub) VALUES (%s::uuid, %s) ON CONFLICT (profile_id) DO NOTHING",
                    (canonical_id, google_identity["sub"]),
                )
            connection.commit()
            row = connection.execute(
                """
                SELECT id::text, display_name, avatar_id,
                    (extract(epoch FROM created_at) * 1000)::bigint
                FROM listening_profiles WHERE id = %s::uuid
                """,
                (canonical_id,),
            ).fetchone()
        if not row:
            raise OSError("Listener profile could not be read after saving")
        result = public_listener_profile(row)
        result["familySynced"] = bool(google_identity)
        result["profileAccent"] = profile_accent
        return result

    with _profile_lock:
        try:
            records = json.loads(LISTENER_PROFILES_PATH.read_text(encoding="utf-8")) if LISTENER_PROFILES_PATH.exists() else []
        except (OSError, json.JSONDecodeError):
            records = []
        if not isinstance(records, list):
            records = []
        existing_record = next((item for item in records if isinstance(item, dict) and item.get("id") == canonical_id), None)
        existing_device_id = canonical_registration_device_id((existing_record or {}).get("registrationDeviceId"))
        linked_google_profile = google_account_profile_id(google_identity["sub"]) if google_identity else ""
        current_account: dict[str, Any] | None = None
        if google_identity:
            accounts_path = PROFILE_PATH.with_name("google-accounts.local.json")
            try:
                accounts = json.loads(accounts_path.read_text(encoding="utf-8")) if accounts_path.exists() else []
            except (OSError, json.JSONDecodeError):
                accounts = []
            if any(isinstance(item, dict) and (item.get("profileId") == canonical_id or canonical_id in (item.get("profileIds") or [])) and item.get("sub") != google_identity["sub"] for item in accounts):
                raise GoogleIdentityVerificationError(409, "This listener is already linked to a different Google account. Keep each account on its own listener profile.")
            current_account = next((item for item in accounts if isinstance(item, dict) and item.get("sub") == google_identity["sub"]), None)
        google_profile_ids = set((current_account or {}).get("profileIds") or [])
        if current_account and current_account.get("profileId"):
            google_profile_ids.add(str(current_account["profileId"]))
        if linked_google_profile and linked_google_profile != canonical_id and not join_google_group and canonical_id not in google_profile_ids:
            raise GoogleAccountProfileConflict(linked_google_profile)
        if google_identity:
            group_ids = google_profile_ids
            if join_google_group and canonical_id not in group_ids and len(group_ids) >= MAX_LISTENER_PROFILES:
                raise ListenerProfileLimitError("This Google family already has 7 profiles.")
        google_owns_profile = linked_google_profile == canonical_id or bool(google_identity and canonical_id in google_profile_ids)
        if existing_record and device_id and existing_device_id != device_id and not google_owns_profile:
            raise ListenerProfileDeviceConflict("This profile belongs to another device. A separate profile was created for this device.")
        if existing_record and not device_id and existing_device_id and not google_owns_profile:
            raise ListenerProfileDeviceConflict("This profile belongs to another device.")
        same_scope_count = sum(1 for item in records if isinstance(item, dict) and (
            canonical_registration_device_id(item.get("registrationDeviceId")) == device_id
            if device_id else canonical_registration_ip(item.get("registrationIp")) == ip_value and not item.get("registrationDeviceId")
        ))
        existing_is_in_scope = google_owns_profile or bool(existing_record and (existing_device_id == device_id if device_id else canonical_registration_ip(existing_record.get("registrationIp")) == ip_value and not existing_device_id))
        if not existing_is_in_scope and same_scope_count >= MAX_LISTENER_PROFILES and not google_identity:
            scope_message = "device" if device_id else "network"
            raise ListenerProfileLimitError(f"This {scope_message} already has 7 listener profiles. Connect a verified Google account to add more.")
        saved = {
            "id": canonical_id,
            "name": name,
            "avatarDataUrl": avatar,
            "profileAccent": profile_accent,
            "createdAt": int((existing_record or {}).get("createdAt") or int(time.time() * 1000)),
            "registrationIp": (existing_record or {}).get("registrationIp") if google_owns_profile else ip_value,
            "registrationDeviceId": (existing_record or {}).get("registrationDeviceId") if google_owns_profile else device_id,
        }
        saved_payload = read_profile(canonical_id)
        saved_payload["profileName"] = name
        saved_payload["profileAvatar"] = avatar
        saved_payload["profileAccent"] = profile_accent
        if google_identity:
            saved_payload["googleEmail"] = google_identity["email"]
            saved_payload["googleName"] = google_identity["name"]
        write_profile(saved_payload, canonical_id)
        records = [item for item in records if not (isinstance(item, dict) and item.get("id") == canonical_id)]
        records.append(saved)
        LISTENER_PROFILES_PATH.parent.mkdir(parents=True, exist_ok=True)
        temp_path = LISTENER_PROFILES_PATH.with_suffix(LISTENER_PROFILES_PATH.suffix + ".tmp")
        temp_path.write_text(json.dumps(records, ensure_ascii=False), encoding="utf-8")
        temp_path.replace(LISTENER_PROFILES_PATH)
        if google_identity:
            save_google_account(google_identity, ip_value, canonical_id, add_profile=join_google_group)
        saved["familySynced"] = bool(google_identity)
        return saved


def clean_public_image(value: Any) -> str:
    image = str(value or "").strip()
    if len(image) > 180_000:
        raise ValueError("Playlist cover is too large. Choose a smaller image.")
    if not image:
        return ""
    if re.fullmatch(r"luma-avatar:(?:initials|fox|bear|panda|frog|cat|rabbit|penguin)", image):
        return image
    if image.startswith("data:image/"):
        if not re.fullmatch(r"data:image/(?:jpeg|png|webp);base64,[A-Za-z0-9+/=]+", image):
            raise ValueError("Playlist cover must be a compressed JPEG, PNG, or WebP image.")
        return image
    parts = urllib.parse.urlparse(image)
    if parts.scheme != "https" or parts.hostname not in {"i.ytimg.com", "yt3.googleusercontent.com", "lh3.googleusercontent.com"}:
        raise ValueError("Playlist cover URL is not supported.")
    return image


def clean_public_track(value: Any) -> dict[str, Any] | None:
    if not isinstance(value, dict):
        return None
    video_id = str(value.get("videoId") or value.get("id") or "").strip()
    if not VIDEO_ID.fullmatch(video_id):
        return None
    raw_cover = str(value.get("cover") or "").strip()
    cover = clean_public_image(raw_cover) if raw_cover.startswith("https://") else ""
    return {
        "id": video_id,
        "videoId": video_id,
        "title": re.sub(r"\s+", " ", str(value.get("title") or "Unknown track")).strip()[:180] or "Unknown track",
        "artist": re.sub(r"\s+", " ", str(value.get("artist") or "")).strip()[:180],
        "album": re.sub(r"\s+", " ", str(value.get("album") or "")).strip()[:180],
        "albumId": str(value.get("albumId") or "")[:180],
        "cover": cover,
        "color": str(value.get("color") or "")[:24],
        "duration": str(value.get("duration") or "")[:16],
    }


def public_playlist_view(row: Any, include_tracks: bool = False) -> dict[str, Any]:
    try:
        owner_avatar = clean_public_image(row[8] or "") if len(row) > 8 else ""
    except ValueError:
        owner_avatar = ""
    result = {
        "id": str(row[0]),
        "name": str(row[1]),
        "description": str(row[2] or ""),
        "coverUrl": str(row[3] or ""),
        "ownerName": str(row[4] or "Luma listener"),
        "ownerAvatarUrl": owner_avatar,
        "ownerProfileId": str(row[9] or "") if len(row) > 9 else "",
        "trackCount": int(row[5] or 0),
        "publishedAt": int(row[6] or 0),
    }
    if include_tracks:
        try:
            tracks = row[7] if isinstance(row[7], list) else json.loads(str(row[7] or "[]"))
        except (json.JSONDecodeError, TypeError):
            tracks = []
        result["tracks"] = tracks if isinstance(tracks, list) else []
    return result


def read_public_playlists(playlist_id: Any = "") -> list[dict[str, Any]] | dict[str, Any] | None:
    canonical_id = str(playlist_id or "").strip()[:80]
    if DATABASE_URL:
        ensure_database_profile_store()
        import psycopg

        with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
            if canonical_id:
                row = connection.execute(
                    """
                    SELECT pp.playlist_id, pp.name, pp.description, pp.cover_url,
                        COALESCE(NULLIF(lp.display_name, ''), pp.owner_name),
                        jsonb_array_length(pp.tracks), (extract(epoch FROM pp.published_at) * 1000)::bigint,
                        pp.tracks, COALESCE(NULLIF(lp.avatar_id, ''), google_avatar.avatar_url, ''), pp.profile_id::text
                    FROM luma_public_playlists pp
                    LEFT JOIN listening_profiles lp ON lp.id::text = pp.profile_id
                    LEFT JOIN LATERAL (
                        SELECT ga.avatar_url FROM luma_google_household_members gh
                        JOIN luma_google_accounts ga ON ga.google_sub = gh.google_sub
                        WHERE gh.profile_id::text = pp.profile_id ORDER BY gh.created_at LIMIT 1
                    ) google_avatar ON TRUE
                    WHERE pp.playlist_id = %s
                    """,
                    (canonical_id,),
                ).fetchone()
                return public_playlist_view(row, True) if row else None
            rows = connection.execute(
                """
                SELECT pp.playlist_id, pp.name, pp.description, pp.cover_url,
                    COALESCE(NULLIF(lp.display_name, ''), pp.owner_name),
                    jsonb_array_length(pp.tracks), (extract(epoch FROM pp.published_at) * 1000)::bigint,
                    NULL::jsonb, COALESCE(NULLIF(lp.avatar_id, ''), google_avatar.avatar_url, ''), pp.profile_id::text
                FROM luma_public_playlists pp
                LEFT JOIN listening_profiles lp ON lp.id::text = pp.profile_id
                LEFT JOIN LATERAL (
                    SELECT ga.avatar_url FROM luma_google_household_members gh
                    JOIN luma_google_accounts ga ON ga.google_sub = gh.google_sub
                    WHERE gh.profile_id::text = pp.profile_id ORDER BY gh.created_at LIMIT 1
                ) google_avatar ON TRUE
                ORDER BY pp.published_at DESC LIMIT 80
                """
            ).fetchall()
        return [public_playlist_view(row) for row in rows]

    path = PROFILE_PATH.with_name("public-playlists.local.json")
    try:
        records = json.loads(path.read_text(encoding="utf-8")) if path.exists() else []
        if not isinstance(records, list):
            records = []
        def local_view(item: dict[str, Any]) -> dict[str, Any]:
            profile_id = str(item.get("profileId") or "")
            profile = read_profile(profile_id) if profile_id else {}
            try:
                avatar = clean_public_image(profile.get("profileAvatar") or "")
            except ValueError:
                avatar = ""
            return {
                "id": str(item.get("id") or ""),
                "name": str(item.get("name") or ""),
                "description": str(item.get("description") or ""),
                "coverUrl": str(item.get("coverUrl") or ""),
                "ownerName": str(profile.get("profileName") or item.get("ownerName") or "Luma listener"),
                "ownerAvatarUrl": avatar,
                "ownerProfileId": profile_id,
                "trackCount": int(item.get("trackCount") or len(item.get("tracks") or [])),
                "publishedAt": int(item.get("publishedAt") or 0),
                **({"tracks": item.get("tracks", [])} if isinstance(item.get("tracks"), list) else {}),
            }
        if canonical_id:
            item = next((item for item in records if isinstance(item, dict) and item.get("id") == canonical_id), None)
            return local_view(item) if item else None
        return [local_view(item) for item in sorted(records, key=lambda item: int(item.get("publishedAt") or 0), reverse=True)[:80] if isinstance(item, dict)]
    except (OSError, json.JSONDecodeError, TypeError):
        return [] if not canonical_id else None


def public_profile_stats(payload: dict[str, Any]) -> dict[str, list[dict[str, Any]]]:
    history = payload.get("listeningHistory") if isinstance(payload.get("listeningHistory"), list) else []
    songs: dict[str, dict[str, Any]] = {}
    artists: dict[str, dict[str, Any]] = {}
    albums: dict[str, dict[str, Any]] = {}
    for record in history:
        if not isinstance(record, dict) or not isinstance(record.get("track"), dict):
            continue
        try:
            track = clean_public_track(record["track"])
        except ValueError:
            continue
        if not track:
            continue
        try:
            plays = max(0, min(1_000_000, int(record.get("plays") or 0)))
        except (TypeError, ValueError):
            plays = 0
        if not plays:
            continue
        video_id = track["videoId"]
        song = songs.setdefault(video_id, {**track, "plays": 0})
        song["plays"] += plays
        artist_name = track["artist"].strip()
        if artist_name:
            artist_key = artist_name.casefold()
            artist = artists.setdefault(artist_key, {"name": artist_name, "cover": track["cover"], "plays": 0})
            artist["plays"] += plays
        album_name = track["album"].strip()
        if album_name and album_name.casefold() != "single":
            album_key = f"{album_name.casefold()}|{track['artist'].casefold()}"
            album = albums.setdefault(album_key, {"name": album_name, "artist": track["artist"], "cover": track["cover"], "plays": 0})
            album["plays"] += plays
    sort_by_plays = lambda item: (-item["plays"], item.get("title", item.get("name", "")).casefold())
    return {
        "topSongs": sorted(songs.values(), key=sort_by_plays)[:5],
        "topArtists": sorted(artists.values(), key=sort_by_plays)[:5],
        "topAlbums": sorted(albums.values(), key=sort_by_plays)[:5],
    }


def read_public_listener_profile(profile_id: Any) -> dict[str, Any] | None:
    try:
        canonical_id = canonical_listener_id(profile_id)
    except ValueError:
        return None
    payload = read_profile(canonical_id)
    if not payload:
        return None
    try:
        avatar = clean_public_image(payload.get("profileAvatar") or "")
    except ValueError:
        avatar = ""
    shares_stats = payload.get("publicProfileEnabled") is True
    public_items = read_public_playlists()
    owned_playlists = [item for item in public_items if item.get("ownerProfileId") == canonical_id] if isinstance(public_items, list) else []
    if not shares_stats and not owned_playlists:
        return None
    profile = {
        "id": canonical_id,
        "displayName": str(payload.get("profileName") or "Luma listener")[:60],
        "avatarUrl": avatar,
        "profileAccent": safe_profile_accent(payload.get("profileAccent")),
        "sharesListeningStats": shares_stats,
        "publicPlaylists": owned_playlists,
        "topSongs": [],
        "topArtists": [],
        "topAlbums": [],
    }
    if shares_stats:
        profile.update(public_profile_stats(payload))
    return profile


def write_public_playlist(profile_id: Any, payload: Any, owner_name: Any) -> dict[str, Any]:
    canonical_id = canonical_listener_id(profile_id)
    if not isinstance(payload, dict):
        raise ValueError("Playlist data is required.")
    playlist_id = str(payload.get("id") or "").strip()
    if not re.fullmatch(r"[A-Za-z0-9_-]{8,80}", playlist_id):
        raise ValueError("Invalid playlist.")
    name = re.sub(r"\s+", " ", str(payload.get("name") or "")).strip()[:60]
    if not name:
        raise ValueError("Give this playlist a name before publishing it.")
    description = re.sub(r"\s+", " ", str(payload.get("description") or "")).strip()[:180]
    cover_url = clean_public_image(payload.get("coverUrl"))
    raw_tracks = payload.get("tracks") if isinstance(payload.get("tracks"), list) else []
    if not raw_tracks or len(raw_tracks) > 300:
        raise ValueError("A public playlist needs 1 to 300 songs.")
    tracks: list[dict[str, Any]] = []
    seen: set[str] = set()
    for raw_track in raw_tracks:
        track = clean_public_track(raw_track)
        if track and track["videoId"] not in seen:
            tracks.append(track)
            seen.add(track["videoId"])
    if not tracks:
        raise ValueError("No playable songs were found in this playlist.")
    safe_owner = re.sub(r"\s+", " ", str(owner_name or "Luma listener")).strip()[:60] or "Luma listener"
    if DATABASE_URL:
        ensure_database_profile_store()
        import psycopg

        with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
            row = connection.execute(
                """
                INSERT INTO luma_public_playlists (playlist_id, profile_id, owner_name, name, description, cover_url, tracks)
                VALUES (%s, %s, %s, %s, %s, %s, %s::jsonb)
                ON CONFLICT (playlist_id) DO UPDATE SET
                    profile_id = EXCLUDED.profile_id,
                    owner_name = EXCLUDED.owner_name,
                    name = EXCLUDED.name,
                    description = EXCLUDED.description,
                    cover_url = EXCLUDED.cover_url,
                    tracks = EXCLUDED.tracks,
                    updated_at = now()
                WHERE luma_public_playlists.profile_id = EXCLUDED.profile_id
                RETURNING playlist_id, name, description, cover_url, owner_name,
                    jsonb_array_length(tracks), (extract(epoch FROM published_at) * 1000)::bigint,
                    tracks, ''::text, profile_id::text
                """,
                (playlist_id, canonical_id, safe_owner, name, description, cover_url, json.dumps(tracks, ensure_ascii=False)),
            ).fetchone()
        if not row:
            raise ValueError("This playlist ID is already published by another listener.")
        return public_playlist_view(row, True)

    with _profile_lock:
        path = PROFILE_PATH.with_name("public-playlists.local.json")
        try:
            records = json.loads(path.read_text(encoding="utf-8")) if path.exists() else []
        except (OSError, json.JSONDecodeError):
            records = []
        if not isinstance(records, list):
            records = []
        existing = next((item for item in records if isinstance(item, dict) and item.get("id") == playlist_id), None)
        if existing and existing.get("profileId") != canonical_id:
            raise ValueError("This playlist ID belongs to another listener.")
        item = {"id": playlist_id, "profileId": canonical_id, "name": name, "description": description, "coverUrl": cover_url, "ownerName": safe_owner, "trackCount": len(tracks), "tracks": tracks, "publishedAt": int((existing or {}).get("publishedAt") or time.time() * 1000)}
        records = [record for record in records if not (isinstance(record, dict) and record.get("id") == playlist_id)]
        records.append(item)
        temp_path = path.with_suffix(path.suffix + ".tmp")
        temp_path.write_text(json.dumps(records, ensure_ascii=False), encoding="utf-8")
        temp_path.replace(path)
        profile = read_profile(canonical_id)
        try:
            owner_avatar = clean_public_image(profile.get("profileAvatar") or "")
        except ValueError:
            owner_avatar = ""
        return {
            **{key: value for key, value in item.items() if key != "profileId"},
            "ownerName": str(profile.get("profileName") or safe_owner),
            "ownerAvatarUrl": owner_avatar,
            "ownerProfileId": canonical_id,
        }


def delete_public_playlist(profile_id: Any, playlist_id: Any) -> bool:
    canonical_id = canonical_listener_id(profile_id)
    target_id = str(playlist_id or "").strip()[:80]
    if not target_id:
        raise ValueError("A playlist is required.")
    if DATABASE_URL:
        ensure_database_profile_store()
        import psycopg

        with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
            deleted = connection.execute(
                "DELETE FROM luma_public_playlists WHERE playlist_id = %s AND profile_id = %s RETURNING playlist_id",
                (target_id, canonical_id),
            ).fetchone()
        return bool(deleted)
    with _profile_lock:
        path = PROFILE_PATH.with_name("public-playlists.local.json")
        try:
            records = json.loads(path.read_text(encoding="utf-8")) if path.exists() else []
        except (OSError, json.JSONDecodeError):
            records = []
        if not isinstance(records, list):
            return False
        matches = [item for item in records if isinstance(item, dict) and item.get("id") == target_id and item.get("profileId") == canonical_id]
        if not matches:
            return False
        remaining = [item for item in records if item not in matches]
        temp_path = path.with_suffix(path.suffix + ".tmp")
        temp_path.write_text(json.dumps(remaining, ensure_ascii=False), encoding="utf-8")
        temp_path.replace(path)
        return True


def listener_profile_owned_by_device(profile_id: Any, registration_ip: Any = "", registration_device_id: Any = "") -> bool:
    canonical_id = canonical_listener_id(profile_id)
    ip_value = canonical_registration_ip(registration_ip)
    device_id = canonical_registration_device_id(registration_device_id)
    if DATABASE_URL:
        ensure_database_profile_store()
        import psycopg

        with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
            row = connection.execute(
                "SELECT registration_ip, registration_device_id FROM listening_profiles WHERE id = %s::uuid",
                (canonical_id,),
            ).fetchone()
        if not row:
            return False
        stored_device_id = canonical_registration_device_id(row[1])
        return stored_device_id == device_id if device_id else not stored_device_id and canonical_registration_ip(row[0]) == ip_value

    with _profile_lock:
        try:
            if not LISTENER_PROFILES_PATH.exists() or LISTENER_PROFILES_PATH.stat().st_size > PROFILE_MAX_BYTES:
                return False
            records = json.loads(LISTENER_PROFILES_PATH.read_text(encoding="utf-8"))
            if not isinstance(records, list):
                return False
            row = next((item for item in records if isinstance(item, dict) and str(item.get("id")) == canonical_id), None)
            if not row:
                return False
            stored_device_id = canonical_registration_device_id(row.get("registrationDeviceId"))
            return stored_device_id == device_id if device_id else not stored_device_id and canonical_registration_ip(row.get("registrationIp")) == ip_value
        except (OSError, json.JSONDecodeError, TypeError, ValueError):
            return False


def delete_listener_profile(profile_id: Any, registration_ip: Any = "", registration_device_id: Any = "", google_sub: Any = "") -> bool:
    """Delete one listener and all profile-owned library data."""
    canonical_id = canonical_listener_id(profile_id)
    ip_value = canonical_registration_ip(registration_ip)
    device_id = canonical_registration_device_id(registration_device_id)
    google_owns_profile = listener_profile_owned_by_google(canonical_id, google_sub)
    if DATABASE_URL:
        ensure_database_profile_store()
        import psycopg

        try:
            with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
                connection.execute(
                    "SELECT pg_advisory_xact_lock(hashtextextended(%s, 0))",
                    (f"luma-listener-profiles:{device_id or ip_value}",),
                )
                existing = connection.execute(
                    "SELECT registration_ip, registration_device_id FROM listening_profiles WHERE id = %s::uuid",
                    (canonical_id,),
                ).fetchone()
                if not existing:
                    return False
                stored_device_id = canonical_registration_device_id(existing[1])
                if device_id and stored_device_id != device_id and not google_owns_profile:
                    return False
                if not device_id and (stored_device_id or canonical_registration_ip(existing[0]) != ip_value) and not google_owns_profile:
                    return False
                if device_id:
                    count = connection.execute(
                        "SELECT count(*) FROM listening_profiles WHERE registration_device_id = %s",
                        (device_id,),
                    ).fetchone()
                else:
                    count = connection.execute(
                        "SELECT count(*) FROM listening_profiles WHERE registration_ip = %s AND registration_device_id = ''",
                        (ip_value,),
                    ).fetchone()
                if count and int(count[0]) <= 1 and not google_owns_profile:
                    raise ValueError("Keep at least one listener profile in Luma.")
                # luma_profiles owns the relational rows through ON DELETE CASCADE.
                connection.execute("DELETE FROM luma_profiles WHERE profile_id = %s", (canonical_id,))
                connection.execute("DELETE FROM listening_profiles WHERE id = %s::uuid", (canonical_id,))
            return True
        except ValueError:
            raise
        except Exception as error:
            raise OSError("Could not delete PostgreSQL listener profile") from error

    with _profile_lock:
        try:
            if not LISTENER_PROFILES_PATH.exists() or LISTENER_PROFILES_PATH.stat().st_size > PROFILE_MAX_BYTES:
                return False
            records = json.loads(LISTENER_PROFILES_PATH.read_text(encoding="utf-8"))
            if not isinstance(records, list):
                return False
            existing = [item for item in records if isinstance(item, dict) and str(item.get("id")) == canonical_id and (google_owns_profile or (
                canonical_registration_device_id(item.get("registrationDeviceId")) == device_id
                if device_id else not item.get("registrationDeviceId") and canonical_registration_ip(item.get("registrationIp")) == ip_value
            ))]
            if not existing:
                return False
            profiles = [item for item in records if not (isinstance(item, dict) and str(item.get("id")) == canonical_id)]
            remaining_in_scope = [item for item in profiles if isinstance(item, dict) and (
                canonical_registration_device_id(item.get("registrationDeviceId")) == device_id
                if device_id else not item.get("registrationDeviceId") and canonical_registration_ip(item.get("registrationIp")) == ip_value
            )]
            if not remaining_in_scope and not google_owns_profile:
                raise ValueError("Keep at least one listener profile on this device.")
            temp_path = LISTENER_PROFILES_PATH.with_suffix(LISTENER_PROFILES_PATH.suffix + ".tmp")
            temp_path.write_text(json.dumps(profiles, ensure_ascii=False), encoding="utf-8")
            temp_path.replace(LISTENER_PROFILES_PATH)
            profile_path = PROFILE_PATH.with_name(f"{PROFILE_PATH.stem}.{canonical_id}{PROFILE_PATH.suffix}")
            profile_path.unlink(missing_ok=True)
            return True
        except (OSError, json.JSONDecodeError):
            raise OSError("Could not delete local listener profile") from None


def ensure_database_profile_store() -> None:
    """Create and backfill the relational PostgreSQL library once."""
    global _database_ready
    if not DATABASE_URL or _database_ready:
        return
    with _database_lock:
        if _database_ready:
            return
        import psycopg

        with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
            connection.execute(POSTGRES_SCHEMA_PATH.read_text(encoding="utf-8"))
            connection.execute(
                """
                INSERT INTO listening_profiles (id, display_name, avatar_id)
                SELECT profile_id::uuid,
                    COALESCE(NULLIF(LEFT(BTRIM(payload->>'profileName'), 60), ''), 'Luma listener'),
                    LEFT(COALESCE(payload->>'profileAvatar', ''), 180000)
                FROM luma_profiles
                WHERE profile_id ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                ON CONFLICT (id) DO NOTHING
                """
            )
            row = connection.execute(
                "SELECT payload::text FROM luma_profiles WHERE profile_id = %s",
                (PROFILE_ID,),
            ).fetchone()
            if row:
                saved = json.loads(str(row[0]))
                if isinstance(saved, dict):
                    synchronize_profile_tables(connection, PROFILE_ID, saved)
            connection.commit()
        _database_ready = True


def profile_track_id(track: Any) -> str | None:
    if not isinstance(track, dict):
        return None
    value = str(track.get("videoId") or track.get("id") or "").strip()
    return value[:128] if value else None


def as_database_integer(value: Any, default: int = 0) -> int:
    try:
        return int(value)
    except (TypeError, ValueError):
        return default


def normalize_saved_profile_payload(payload: dict[str, Any]) -> dict[str, Any]:
    """Bound and deduplicate data before it reaches JSONB or relational tables."""
    clean = dict(payload)
    removed_playlist_ids = clean.get("removedPlaylistIds")
    if isinstance(removed_playlist_ids, list):
        clean["removedPlaylistIds"] = list(dict.fromkeys(
            item.strip()[:120]
            for item in removed_playlist_ids
            if isinstance(item, str) and item.strip()
        ))[-1000:]
        removed_playlists = set(clean["removedPlaylistIds"])
        if isinstance(clean.get("playlists"), list):
            clean["playlists"] = [
                playlist for playlist in clean["playlists"]
                if isinstance(playlist, dict) and str(playlist.get("id") or "") not in removed_playlists
            ]
    else:
        clean["removedPlaylistIds"] = []
    playback_counts: dict[str, int] = {}
    playback = clean.get("playbackHistory")
    if isinstance(playback, list):
        for track in playback:
            track_id = profile_track_id(track)
            if track_id:
                playback_counts[track_id] = playback_counts.get(track_id, 0) + 1
    history = clean.get("listeningHistory")
    if isinstance(history, list):
        normalized_history: dict[str, dict[str, Any]] = {}
        for item in history:
            if not isinstance(item, dict) or not isinstance(item.get("track"), dict):
                continue
            track_id = profile_track_id(item["track"])
            if not track_id:
                continue
            plays = max(0, as_database_integer(item.get("plays")))
            if plays > CORRUPTED_PLAY_COUNT_THRESHOLD:
                plays = max(1, min(50, playback_counts.get(track_id, 0) or 1))
            else:
                plays = min(MAX_LISTENING_PLAY_COUNT, plays)
            last_played = max(0, as_database_integer(item.get("lastPlayed")))
            current = normalized_history.get(track_id)
            if current:
                current["plays"] = max(current["plays"], plays)
                current["lastPlayed"] = max(current["lastPlayed"], last_played)
                if len(json.dumps(item.get("track", {}), ensure_ascii=False)) > len(json.dumps(current.get("track", {}), ensure_ascii=False)):
                    current["track"] = item["track"]
            else:
                normalized_history[track_id] = {**item, "plays": plays, "lastPlayed": last_played}
        clean["listeningHistory"] = sorted(
            normalized_history.values(), key=lambda item: item["lastPlayed"], reverse=True
        )[:60]

    playlists = clean.get("playlists")
    if isinstance(playlists, list):
        normalized_playlists: list[dict[str, Any]] = []
        seen_playlist_ids: set[str] = set()
        for playlist in playlists:
            if not isinstance(playlist, dict):
                continue
            playlist_id = str(playlist.get("id") or "").strip()[:128]
            name = str(playlist.get("name") or "").strip()[:120]
            if not playlist_id or not name or playlist_id in seen_playlist_ids:
                continue
            seen_playlist_ids.add(playlist_id)
            tracks = playlist.get("tracks") if isinstance(playlist.get("tracks"), list) else []
            unique_tracks: list[dict[str, Any]] = []
            seen_track_ids: set[str] = set()
            for track in tracks:
                track_id = profile_track_id(track)
                if track_id and track_id not in seen_track_ids:
                    seen_track_ids.add(track_id)
                    unique_tracks.append(track)
            normalized_playlists.append({**playlist, "id": playlist_id, "name": name, "tracks": unique_tracks})
        clean["playlists"] = normalized_playlists
    return clean


def upsert_profile_track(connection: Any, track: dict[str, Any]) -> str | None:
    video_id = profile_track_id(track)
    if not video_id:
        return None
    connection.execute(
        """
        INSERT INTO luma_tracks (
            video_id, title, artist, album, album_id, cover_url, color, duration_label, reason, updated_at
        ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, now())
        ON CONFLICT (video_id) DO UPDATE SET
            title = CASE WHEN EXCLUDED.title = '' THEN luma_tracks.title ELSE EXCLUDED.title END,
            artist = CASE WHEN EXCLUDED.artist = '' THEN luma_tracks.artist ELSE EXCLUDED.artist END,
            album = CASE WHEN EXCLUDED.album = '' THEN luma_tracks.album ELSE EXCLUDED.album END,
            album_id = CASE WHEN EXCLUDED.album_id = '' THEN luma_tracks.album_id ELSE EXCLUDED.album_id END,
            cover_url = CASE WHEN EXCLUDED.cover_url = '' THEN luma_tracks.cover_url ELSE EXCLUDED.cover_url END,
            color = CASE WHEN EXCLUDED.color = '' THEN luma_tracks.color ELSE EXCLUDED.color END,
            duration_label = CASE WHEN EXCLUDED.duration_label = '' THEN luma_tracks.duration_label ELSE EXCLUDED.duration_label END,
            reason = CASE WHEN EXCLUDED.reason = '' THEN luma_tracks.reason ELSE EXCLUDED.reason END,
            updated_at = now()
        """,
        (
            video_id,
            str(track.get("title") or "Unknown track")[:300],
            str(track.get("artist") or "")[:300],
            str(track.get("album") or "")[:300],
            str(track.get("albumId") or "")[:300],
            str(track.get("cover") or "")[:2000],
            str(track.get("color") or "")[:32],
            str(track.get("duration") or "")[:32],
            str(track.get("reason") or "")[:300],
        ),
    )
    return video_id


def ensure_track_reference(connection: Any, value: Any) -> str | None:
    video_id = str(value or "").strip()[:128]
    if not video_id:
        return None
    upsert_profile_track(connection, {"videoId": video_id})
    return video_id


def synchronize_profile_tables(connection: Any, profile_id: str, payload: dict[str, Any]) -> None:
    """Mirror Luma's current profile document into queryable library tables."""
    payload = normalize_saved_profile_payload(payload)
    tracks_by_id: dict[str, dict[str, Any]] = {}

    def collect(track: Any) -> str | None:
        track_id = profile_track_id(track)
        if track_id and isinstance(track, dict):
            tracks_by_id[track_id] = track
        return track_id

    current_id = collect(payload.get("current"))
    liked_tracks = payload.get("likedTracks") if isinstance(payload.get("likedTracks"), list) else []
    for track in liked_tracks:
        collect(track)
    listening = payload.get("listeningHistory") if isinstance(payload.get("listeningHistory"), list) else []
    for item in listening:
        if isinstance(item, dict):
            collect(item.get("track"))
    playback = payload.get("playbackHistory") if isinstance(payload.get("playbackHistory"), list) else []
    for track in playback:
        collect(track)
    queue = payload.get("upNext") if isinstance(payload.get("upNext"), list) else []
    for track in queue:
        collect(track)
    playlists = payload.get("playlists") if isinstance(payload.get("playlists"), list) else []
    for playlist in playlists:
        if isinstance(playlist, dict) and isinstance(playlist.get("tracks"), list):
            for track in playlist["tracks"]:
                collect(track)

    for track in tracks_by_id.values():
        upsert_profile_track(connection, track)

    liked_values = payload.get("liked")
    if isinstance(liked_values, list):
        # An explicitly empty list means the listener removed every like. Do
        # not repopulate it from likedTracks, which is only a legacy fallback.
        liked_ids = [ensure_track_reference(connection, value) for value in liked_values if isinstance(value, str)]
        liked_ids = [track_id for track_id in liked_ids if track_id]
    else:
        liked_ids = [profile_track_id(track) for track in liked_tracks]
        liked_ids = [track_id for track_id in liked_ids if track_id]

    connection.execute("DELETE FROM luma_likes WHERE profile_id = %s", (profile_id,))
    for position, track_id in enumerate(dict.fromkeys(liked_ids)):
        connection.execute(
            "INSERT INTO luma_likes (profile_id, video_id, position) VALUES (%s, %s, %s)",
            (profile_id, track_id, position),
        )

    connection.execute("DELETE FROM luma_playlists WHERE profile_id = %s", (profile_id,))
    for playlist in playlists:
        if not isinstance(playlist, dict):
            continue
        playlist_id = str(playlist.get("id") or "").strip()[:128]
        name = str(playlist.get("name") or "").strip()[:120]
        if not playlist_id or not name:
            continue
        connection.execute(
            """
            INSERT INTO luma_playlists (playlist_id, profile_id, name, created_at_ms, updated_at)
            VALUES (%s, %s, %s, %s, now())
            """,
            (playlist_id, profile_id, name, as_database_integer(playlist.get("createdAt"))),
        )
        tracks = playlist.get("tracks") if isinstance(playlist.get("tracks"), list) else []
        for position, track in enumerate(tracks):
            track_id = profile_track_id(track)
            if track_id:
                connection.execute(
                    "INSERT INTO luma_playlist_tracks (profile_id, playlist_id, video_id, position) VALUES (%s, %s, %s, %s)",
                    (profile_id, playlist_id, track_id, position),
                )

    connection.execute("DELETE FROM luma_listening_history WHERE profile_id = %s", (profile_id,))
    for item in listening:
        if not isinstance(item, dict):
            continue
        track_id = profile_track_id(item.get("track"))
        if track_id:
            connection.execute(
                """
                INSERT INTO luma_listening_history (profile_id, video_id, play_count, last_played_ms)
                VALUES (%s, %s, %s, %s)
                """,
                (profile_id, track_id, min(MAX_LISTENING_PLAY_COUNT, max(0, as_database_integer(item.get("plays")))), as_database_integer(item.get("lastPlayed"))),
            )

    connection.execute("DELETE FROM luma_playback_history WHERE profile_id = %s", (profile_id,))
    for position, track in enumerate(playback):
        track_id = profile_track_id(track)
        if track_id:
            connection.execute(
                "INSERT INTO luma_playback_history (profile_id, position, video_id) VALUES (%s, %s, %s)",
                (profile_id, position, track_id),
            )

    connection.execute("DELETE FROM luma_queue WHERE profile_id = %s", (profile_id,))
    for position, track in enumerate(queue):
        track_id = profile_track_id(track)
        if track_id:
            connection.execute(
                "INSERT INTO luma_queue (profile_id, position, video_id) VALUES (%s, %s, %s)",
                (profile_id, position, track_id),
            )

    connection.execute(
        """
        INSERT INTO luma_profile_settings (
            profile_id, display_name, accent, volume, dark_mode, notifications_read,
            public_profile_enabled, current_track_id, history_cursor, updated_at
        ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, now())
        ON CONFLICT (profile_id) DO UPDATE SET
            display_name = EXCLUDED.display_name,
            accent = EXCLUDED.accent,
            volume = EXCLUDED.volume,
            dark_mode = EXCLUDED.dark_mode,
            notifications_read = EXCLUDED.notifications_read,
            public_profile_enabled = EXCLUDED.public_profile_enabled,
            current_track_id = EXCLUDED.current_track_id,
            history_cursor = EXCLUDED.history_cursor,
            updated_at = now()
        """,
        (
            profile_id,
            str(payload.get("profileName") or "Luma listener")[:120],
            str(payload.get("profileAccent") or "")[:32],
            min(100, max(0, as_database_integer(payload.get("volume"), 68))),
            bool(payload.get("darkMode", True)),
            bool(payload.get("notificationsRead", False)),
            bool(payload.get("publicProfileEnabled", False)),
            current_id,
            max(0, as_database_integer(payload.get("historyCursor"))),
        ),
    )


def music_catalog_track(
    entry: dict[str, Any],
    reason: str | None = None,
    album_only: bool = False,
    include_ranking_metadata: bool = False,
    allow_music_video: bool = False,
) -> dict[str, Any] | None:
    video_id = str(entry.get("videoId") or entry.get("id") or "")
    raw_text = f"{entry.get('title') or ''} {entry.get('author') or ''}".casefold()
    is_music_video = entry.get("videoType") in {
        "MUSIC_VIDEO_TYPE_OMV",
        "MUSIC_VIDEO_TYPE_UGC",
    }
    if (
        not VIDEO_ID.fullmatch(video_id)
        or entry.get("isAvailable") is False
        or (is_music_video and not allow_music_video)
        or (album_only and entry.get("videoType") != "MUSIC_VIDEO_TYPE_ATV")
        or any(term in raw_text for term in NON_MUSIC_TERMS)
    ):
        return None
    artists = entry.get("artists") or []
    artist = ", ".join(
        clean_display_text(str(item.get("name") or ""))
        for item in artists
        if isinstance(item, dict) and item.get("name")
    ) or clean_artist(str(entry.get("author") or entry.get("channel") or "YouTube Music"))
    album_data = entry.get("album")
    album = str(album_data.get("name") or "Single") if isinstance(album_data, dict) else "Single"
    album_id = str(album_data.get("id") or album_data.get("browseId") or "") if isinstance(album_data, dict) else ""
    title, _ = clean_title(str(entry.get("title") or "Untitled"))
    track = {
        "videoId": video_id,
        "title": title,
        "artist": artist,
        "album": clean_display_text(album),
        "albumId": album_id,
        "cover": best_thumbnail(entry),
        "durationSeconds": duration_seconds(entry.get("duration_seconds") or entry.get("length") or entry.get("duration")),
        "reason": reason,
    }
    if include_ranking_metadata:
        track["_catalog_views"] = catalog_view_count(entry.get("views"))
        track["_artist_credit_count"] = max(1, len([item for item in artists if isinstance(item, dict) and item.get("name")]))
    return track


def entity_result(entry: dict[str, Any]) -> dict[str, Any] | None:
    result_type = str(entry.get("resultType") or "")
    if result_type not in {"artist", "album", "single"}:
        return None
    artists = entry.get("artists") or []
    artist = ", ".join(
        clean_display_text(str(item.get("name") or ""))
        for item in artists
        if isinstance(item, dict) and item.get("name")
    )
    entity_title = str(entry.get("title") or entry.get("artist") or artist or "").strip()
    if not entity_title:
        return None
    credited_artist_id = next(
        (str(item.get("id") or "") for item in artists if isinstance(item, dict) and item.get("id")),
        "",
    )
    return {
        "type": "album" if result_type in {"album", "single"} else "artist",
        "id": str(entry.get("browseId") or entry.get("channelId") or (credited_artist_id if result_type == "artist" else "") or entry.get("title") or ""),
        "title": clean_display_text(entity_title),
        "artist": artist,
        "cover": best_thumbnail(entry),
    }


def artist_catalog_tracks(
    artist_name: str,
    initial_tracks: list[dict[str, Any]],
    limit: int,
    include_search: bool = True,
) -> list[dict[str, Any]]:
    """Build artist-search results from the artist shelf and credited catalog tracks."""
    songs: list[dict[str, Any]] = list(initial_tracks)
    if include_search:
        try:
            songs = [*songs, *_ytmusic.search(artist_name, filter="songs", limit=min(100, max(40, limit * 2)))]
        except Exception as error:
            print(f"[luma-audio] artist song search unavailable: {error}")

    has_music_videos = any(
        isinstance(entry, dict) and entry.get("videoType") == "MUSIC_VIDEO_TYPE_OMV"
        for entry in songs
    )
    audio_versions = artist_audio_tracks(artist_name) if has_music_videos else []
    tracks: list[dict[str, Any]] = []
    seen_ids: set[str] = set()
    for position, entry in enumerate(songs):
        if not isinstance(entry, dict):
            continue
        if entry.get("videoType") == "MUSIC_VIDEO_TYPE_OMV":
            audio_version = matching_album_audio_track(
                entry,
                audio_versions,
                album_artist=artist_name,
                album_id=str((entry.get("album") or {}).get("id") or "") if isinstance(entry.get("album"), dict) else "",
                album_title=str((entry.get("album") or {}).get("name") or "") if isinstance(entry.get("album"), dict) else "",
            )
            if not audio_version:
                continue
            entry = audio_version
        is_prepared_track = bool(entry.get("videoId") and entry.get("artist") and ("durationSeconds" in entry or "_artist_credit_count" in entry))
        track = entry if is_prepared_track else music_catalog_track(entry, include_ranking_metadata=True)
        if not track or track["videoId"] in seen_ids or not artist_credit_matches(artist_name, track["artist"]):
            continue
        track.setdefault("_catalog_rank", position)
        seen_ids.add(track["videoId"])
        tracks.append(track)
    return rank_artist_tracks(artist_name, tracks)[:limit]


def rank_artist_tracks(artist_name: str, tracks: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Order artist results by actual views, then favor solo credits when views are absent."""
    has_view_data = any(int(track.get("_catalog_views") or 0) > 0 for track in tracks)

    def credit_count(track: dict[str, Any]) -> int:
        raw_count = track.get("_artist_credit_count")
        if isinstance(raw_count, int) and raw_count > 0:
            return raw_count
        credits = [
            name.strip()
            for name in re.split(r",|\s+&\s+|\s+feat(?:uring)?\.?\s+|\s+with\s+", str(track.get("artist") or ""), flags=re.IGNORECASE)
            if name.strip()
        ]
        return max(1, len(credits))

    def key(track: dict[str, Any]) -> tuple[int, int, int, int, int]:
        views = max(0, int(track.get("_catalog_views") or 0))
        catalog_rank = max(0, int(track.get("_catalog_rank") or 0))
        is_collaboration = credit_count(track) > 1
        title = normalized_text(str(track.get("title") or ""))
        is_remix = bool(re.search(r"\b(remix|bootleg)\b", title))
        if has_view_data:
            # A hit collaboration can outrank solo songs, but only when its
            # catalog view count supports that placement. When popularity is
            # tied or missing, prefer original recordings over remixes and
            # solo credits over collaborations.
            return (0 if views else 1, -views, int(is_remix), int(is_collaboration), catalog_rank)
        # When the provider omits views, prefer an artist's own recordings;
        # collaborations follow originals and remixes come after both.
        return (int(is_collaboration or is_remix), int(is_remix), catalog_rank, 0, 0)

    return sorted(tracks, key=key)


def artist_top_tracks(
    artist_data: dict[str, Any],
    artist_name: str,
    include_ranking_metadata: bool = False,
) -> list[dict[str, Any]]:
    tracks: list[dict[str, Any]] = []
    seen_ids: set[str] = set()
    songs = (artist_data.get("songs") or {}).get("results") or []
    has_music_videos = any(
        isinstance(entry, dict) and entry.get("videoType") == "MUSIC_VIDEO_TYPE_OMV"
        for entry in songs
    )
    audio_versions = artist_audio_tracks(artist_name) if has_music_videos else []
    for entry in songs:
        if not isinstance(entry, dict):
            continue
        if entry.get("videoType") == "MUSIC_VIDEO_TYPE_OMV":
            audio_version = matching_album_audio_track(
                entry,
                audio_versions,
                album_artist=artist_name,
                album_id=str((entry.get("album") or {}).get("id") or "") if isinstance(entry.get("album"), dict) else "",
                album_title=str((entry.get("album") or {}).get("name") or "") if isinstance(entry.get("album"), dict) else "",
            )
            if not audio_version:
                continue
            entry = audio_version
        track = music_catalog_track(entry, include_ranking_metadata=include_ranking_metadata)
        if not track or track["videoId"] in seen_ids or not artist_credit_matches(artist_name, track["artist"]):
            continue
        seen_ids.add(track["videoId"])
        tracks.append(track)
    return tracks


def artist_search_snapshot(artist_id: str, artist_name: str) -> dict[str, Any]:
    """Return the artist's first song and album shelves for fast search results."""
    with _cache_lock:
        cached = _artist_search_cache.get(artist_id)
        if cached and time.time() - cached[0] < 30 * 60:
            return cached[1]

    artist_data = _ytmusic.get_artist(artist_id)
    canonical_name = clean_display_text(str(artist_data.get("name") or artist_name or "Artist"))
    album_section = artist_data.get("albums") or {}
    albums: list[dict[str, Any]] = []
    seen_albums: set[str] = set()
    for entry in album_section.get("results") or []:
        if not isinstance(entry, dict):
            continue
        album_id = str(entry.get("browseId") or entry.get("id") or "")
        album_title = clean_display_text(str(entry.get("title") or ""))
        if not album_title or not album_id or "playlist" in normalized_text(album_title).split():
            continue
        if album_id in seen_albums:
            continue
        seen_albums.add(album_id)
        albums.append({
            "type": "album",
            "id": album_id,
            "title": album_title,
            "artist": canonical_name,
            "cover": best_thumbnail(entry),
            "year": str(entry.get("year") or ""),
        })

    payload = {
        "artist": {
            "id": artist_id,
            "title": canonical_name,
            "cover": best_thumbnail(artist_data),
        },
        "albums": albums,
        "topTracks": artist_top_tracks(artist_data, canonical_name, include_ranking_metadata=True),
    }
    with _cache_lock:
        _artist_search_cache[artist_id] = (time.time(), payload)
        if len(_artist_search_cache) > MAX_CACHE_ITEMS:
            oldest = min(_artist_search_cache, key=lambda item: _artist_search_cache[item][0])
            _artist_search_cache.pop(oldest, None)
    return payload


def rank_catalog_track(track: dict[str, Any], query: str, position: int) -> tuple[float, int]:
    query_text = normalized_text(query)
    title = normalized_text(str(track.get("title") or ""))
    artist_name = str(track.get("artist") or "")
    artist = normalized_text(artist_name)
    query_words = {word for word in query_text.split() if len(word) > 1}
    title_words = set(title.split())
    combined_words = title_words | set(artist.split())
    title_coverage = token_coverage(query, str(track.get("title") or ""))
    combined_coverage = token_coverage(query, f"{track.get('title') or ''} {artist_name}")
    artist_coverage = token_coverage(query, artist_name)
    artist_match = artist_query_match(query, artist_name)
    score = 0.0
    # Specific queries often include performer and mix/version after the title
    # (e.g. "Bye - Arinna Grande (Altare Remix)"). Reward that complete match
    # above a popular instrumental that only shares the word "Bye".
    if title == query_text:
        score += 105
    elif title.startswith(query_text):
        score += 46
    if query_words:
        # Partial title matches and performer credits both matter. This makes
        # searches like "bye ariana grande" find a remix credited to Ariana
        # even when the artist name is absent from the uploaded title.
        score += 58 * title_coverage
        score += 36 * combined_coverage
        score += 48 * artist_match
        # Preserve acronym spelling as a strong disambiguator. "KDA" is also
        # used by unrelated artists, while the canonical band is credited as
        # "K/DA"; the punctuation form identifies that intended match.
        if compact_text(query) == "kda" and any(
            name.strip().casefold() == "k/da"
            for name in re.split(r",|\s+&\s+|\s+feat(?:uring)?\.?\s+", artist_name, flags=re.IGNORECASE)
        ):
            score += 220
        if query_words.issubset(title_words):
            score += 14
        elif query_words.issubset(combined_words):
            score += 12
        # Uploads that stuff the requested performer into their title should
        # not outrank a real performer credit.
        if len(query_words) >= 2 and title != query_text and title_coverage >= 0.85 and artist_match < 0.4:
            score -= 135
        # Some video metadata reverses title and performer ("Ariana Grande —
        # Bye"). In a song+artist query, prefer the arrangement where the
        # short song title and longer performer credit match their roles.
        elif len(query_words) >= 3 and title_coverage >= artist_coverage + 0.2:
            score -= 75
    if track.get("isOfficial"):
        score += 24
    version_terms = {"remix", "slowed", "sped", "live", "acoustic", "instrumental", "cover", "edit", "mix"}
    requested_versions = query_words & version_terms
    if requested_versions:
        score += 24 * len(requested_versions & title_words)
        score -= 20 * len(requested_versions - title_words)
    unrequested_variants = {"remix", "slowed", "sped", "speed", "instrumental", "extended", "acoustic", "live", "cover", "edit", "mashup", "lyrics", "lyric", "reverb", "loop", "bass", "boosted", "remastered", "piano", "karaoke", "medley"} - query_words
    score -= 18 * len(title_words & unrequested_variants)
    # Prefer the requested recording over mashups, loops, lyric edits and
    # other uploads that append unrelated words while matching every token.
    score -= min(52, 13 * len(title_words - query_words))
    # YouTube Music's own ordering is a valuable popularity/relevance signal.
    # Keep it as the tie-breaker instead of boosting same-named cover singles.
    return (-score, position)


def music_score(entry: dict[str, Any], query: str) -> float:
    raw_title = str(entry.get("title") or "")
    channel = str(entry.get("channel") or entry.get("uploader") or "")
    haystack = f"{raw_title} {channel}".lower()
    duration = int(entry.get("duration") or 0)
    if duration and (duration < 45 or duration > 15 * 60):
        return -100
    if any(term in haystack for term in NON_MUSIC_TERMS):
        return -100

    score = 1.0
    if 90 <= duration <= 7 * 60:
        score += 3
    elif duration:
        score += 1
    if any(term in haystack for term in MUSIC_TERMS):
        score += 5
    if " - topic" in channel.lower() or channel.lower().endswith("topic"):
        score += 7
    if "vevo" in channel.lower():
        score += 6
    if "official" in channel.lower():
        score += 4
    if "music" in channel.lower():
        score += 2
    if re.search(r"\s[-–—]\s", raw_title):
        score += 2

    clean_title_text, title_artist = track_identity(raw_title, channel)
    track = {"title": clean_title_text, "artist": title_artist}
    relevance, _ = rank_catalog_track(track, query, 0)
    score -= relevance * 0.35
    return score


def fallback_audio_catalog_tracks(query: str) -> list[dict[str, Any]]:
    """Return cached, catalog-confirmed audio candidates for YouTube fallbacks."""
    cache_key = normalized_text(query)
    with _cache_lock:
        cached = _fallback_audio_cache.get(cache_key)
        if cached and time.time() - cached[0] < SEARCH_CACHE_SECONDS:
            return cached[1]
    try:
        entries = _ytmusic.search(query, filter="songs", limit=100)
    except Exception as error:
        print(f"[luma-audio] fallback audio catalog unavailable for {query!r}: {error}")
        return []

    tracks = [
        track
        for entry in entries
        if isinstance(entry, dict)
        and entry.get("videoType") == "MUSIC_VIDEO_TYPE_ATV"
        and (track := music_catalog_track(entry))
    ]
    with _cache_lock:
        _fallback_audio_cache[cache_key] = (time.time(), tracks)
        if len(_fallback_audio_cache) > MAX_CACHE_ITEMS:
            oldest = min(_fallback_audio_cache, key=lambda item: _fallback_audio_cache[item][0])
            _fallback_audio_cache.pop(oldest, None)
    return tracks


def matching_fallback_audio_track(
    entry: dict[str, Any],
    candidates: list[dict[str, Any]],
    reason: str | None,
) -> dict[str, Any] | None:
    """Replace a YouTube video result only when its audio catalog match is exact."""
    raw_title = str(entry.get("title") or "")
    channel = str(entry.get("channel") or entry.get("uploader") or "YouTube Music")
    title, artist = track_identity(raw_title, channel)
    duration = duration_seconds(entry.get("duration"))
    matching: list[tuple[int, int, dict[str, Any]]] = []
    for position, candidate in enumerate(candidates):
        if compact_text(title) != compact_text(candidate.get("title") or ""):
            continue
        if not artist_credit_matches(artist, str(candidate.get("artist") or "")):
            continue
        candidate_duration = duration_seconds(candidate.get("durationSeconds"))
        if not duration or not candidate_duration:
            continue
        duration_distance = abs(candidate_duration - duration)
        if duration_distance > 8:
            continue
        matching.append((duration_distance, position, candidate))
    if not matching:
        return None
    matching.sort(key=lambda item: (item[0], item[1]))
    audio_track = dict(matching[0][2])
    audio_track["reason"] = reason
    return audio_track


def youtube_fallback_requests_version(query: str) -> bool:
    version_terms = {
        "acoustic", "cover", "demo", "edit", "extended", "instrumental",
        "karaoke", "live", "loop", "mix", "remaster", "remastered",
        "remix", "reverb", "slowed", "sped", "version",
    }
    return bool(set(normalized_text(query).split()) & version_terms)


def search_youtube_fallback(
    query: str,
    limit: int = SEARCH_LIMIT,
    excluded: set[str] | None = None,
    reason: str | None = None,
    result_limit: int | None = None,
) -> list[dict[str, Any]]:
    excluded = excluded or set()
    result_limit = max(8, min(80, result_limit if result_limit is not None else max(40, limit * 2)))

    def search_youtube() -> dict[str, Any]:
        with yt_dlp.YoutubeDL(
            ydl_options(extract_flat="in_playlist", playlistend=result_limit)
        ) as ydl:
            # Keep the user's exact wording intact. Appending "song official audio"
            # can push remixes and fan-published versions below unrelated matches.
            return ydl.extract_info(f"ytsearch{result_limit}:{query}", download=False)

    # The catalog lookup validates fallback IDs without adding its latency after
    # the YouTube search. Both sources are independent, so fetch them together.
    with ThreadPoolExecutor(max_workers=2) as executor:
        youtube_future = executor.submit(search_youtube)
        audio_future = executor.submit(fallback_audio_catalog_tracks, query)
        result = youtube_future.result()
        audio_catalog = audio_future.result()

    candidates: list[tuple[float, int, dict[str, Any]]] = []
    for position, entry in enumerate(result.get("entries") or []):
        video_id = str(entry.get("id") or "")
        if not VIDEO_ID.fullmatch(video_id) or video_id in excluded:
            continue
        score = music_score(entry, query)
        if score < 2:
            continue
        candidates.append((score, position, entry))

    candidates.sort(key=lambda item: (-item[0], item[1]))
    tracks: list[dict[str, Any]] = []
    seen: dict[tuple[str, str], int] = {}
    allow_unmatched_version = youtube_fallback_requests_version(query)
    for _, _, entry in candidates:
        video_id = str(entry.get("id") or "")
        duration = entry.get("duration")
        title, artist = track_identity(
            str(entry.get("title") or "Untitled"),
            str(entry.get("channel") or entry.get("uploader") or "YouTube Music"),
        )
        channel = str(entry.get("channel") or entry.get("uploader") or "")
        audio_track = matching_fallback_audio_track(entry, audio_catalog, reason)
        if audio_track:
            tracks.append(audio_track)
            if len(tracks) >= limit:
                break
            continue
        # For ordinary searches, do not surface an unverified YouTube video as
        # a song. Keep a raw result only when the user explicitly asked for a
        # version that may not exist in the audio catalog.
        if not allow_unmatched_version:
            continue
        identity = (title.casefold(), artist.casefold())
        if identity in seen:
            existing_index = seen[identity]
            if entry.get("channel_is_verified") and not tracks[existing_index].get("isOfficial"):
                tracks[existing_index] = {
                    "videoId": video_id,
                    "title": title,
                    "artist": artist,
                    "album": "YouTube Music",
                    "cover": entry.get("thumbnail") or f"https://i.ytimg.com/vi/{video_id}/hqdefault.jpg",
                    "durationSeconds": int(duration) if duration else 0,
                    "isOfficial": True,
                    "reason": reason,
                }
            continue
        seen[identity] = len(tracks)
        tracks.append(
            {
                "videoId": video_id,
                "title": title,
                "artist": artist,
                "album": "YouTube Music",
                "cover": entry.get("thumbnail")
                or f"https://i.ytimg.com/vi/{video_id}/hqdefault.jpg",
                "durationSeconds": int(duration) if duration else 0,
                "isOfficial": bool(entry.get("channel_is_verified") or " - topic" in channel.lower() or channel.lower().endswith("vevo")),
                "reason": reason,
            }
        )
        if len(tracks) >= limit:
            break
    return tracks


def search_music(
    query: str,
    limit: int = SEARCH_LIMIT,
    excluded: set[str] | None = None,
    reason: str | None = None,
    catalog_results: dict[str, list[dict[str, Any]]] | None = None,
) -> list[dict[str, Any]]:
    excluded = excluded or set()
    try:
        ranked: list[tuple[tuple[float, int], dict[str, Any]]] = []
        seen_video_ids: set[str] = set()
        search_position = 0
        for variant in search_query_variants(query):
            if catalog_results is not None and variant in catalog_results:
                raw_results = [
                    entry for entry in catalog_results[variant]
                    if str(entry.get("resultType") or "").casefold() == "song"
                ]
                has_exact_song_title = any(
                    entry.get("videoType") != "MUSIC_VIDEO_TYPE_OMV"
                    and compact_text(str(entry.get("title") or "")) == compact_text(query)
                    for entry in raw_results
                )
                query_words = set(normalized_text(query).split())
                has_song_and_artist_match = any(
                    entry.get("videoType") != "MUSIC_VIDEO_TYPE_OMV"
                    and (title_words := set(normalized_text(str(entry.get("title") or "")).split()))
                    and title_words.issubset(query_words)
                    and artist_query_match(query, ", ".join(
                        str(item.get("name") or "")
                        for item in entry.get("artists") or []
                        if isinstance(item, dict)
                    )) >= 0.82
                    for entry in raw_results
                )
                has_artist_entity_match = any(
                    str(entry.get("resultType") or "").casefold() == "artist"
                    and artist_query_match(query, str(entry.get("title") or entry.get("artist") or "")) >= 0.82
                    for entry in catalog_results[variant]
                )
                # The unified result often knows the popular recording while
                # the songs-only index omits it. Ask the narrower index only
                # when the unified search did not already find the exact song
                # or identify a matching artist. Artist searches use that
                # artist's official top tracks below instead of doing this
                # redundant lookup first.
                if not has_exact_song_title and not has_song_and_artist_match and not has_artist_entity_match:
                    raw_results.extend(_ytmusic.search(variant, filter="songs", limit=min(100, max(25, limit * 2))))
            else:
                raw_results = _ytmusic.search(variant, filter="songs", limit=min(100, max(25, limit * 2)))
            for entry in raw_results:
                track = music_catalog_track(entry, reason, include_ranking_metadata=True)
                if not track or track["videoId"] in excluded or track["videoId"] in seen_video_ids:
                    continue
                track["_catalog_rank"] = search_position
                seen_video_ids.add(track["videoId"])
                ranked.append((rank_catalog_track(track, query, search_position), track))
                search_position += 1
        ranked.sort(key=lambda item: item[0])
        unique: list[dict[str, Any]] = []
        seen: set[tuple[str, str]] = set()
        for _, track in ranked:
            identity = (compact_text(track["title"]), compact_text(track["artist"]))
            if identity in seen:
                continue
            seen.add(identity)
            unique.append(track)
            if len(unique) >= limit:
                break
        query_words = normalized_text(query).split()
        requested_versions = {"remix", "slowed", "sped", "live", "acoustic", "instrumental", "cover", "edit", "mix"}
        query_word_set = {word for word in query_words if len(word) > 1}
        # A full "song + artist" query can hide community uploads in the
        # catalog's artist-heavy results. In that narrow case, search YouTube
        # too and keep only results credited to the requested artist.
        needs_artist_credit_fallback = not (set(query_words) & requested_versions) and len(query_word_set) >= 3 and any(
            (title_words := {word for word in normalized_text(track.get("title", "")).split() if len(word) > 1})
            and len(title_words) <= len(query_word_set) - 2
            and title_words & query_word_set
            and artist_query_match(query, str(track.get("artist") or "")) >= 0.82
            for track in unique
        )
        if needs_artist_credit_fallback:
            fallback = search_youtube_fallback(
                query,
                limit=limit,
                excluded=excluded | {item["videoId"] for item in unique},
                reason=reason,
            )
            seen_identities = {(compact_text(item["title"]), compact_text(item["artist"])) for item in unique}
            for candidate in fallback:
                if artist_query_match(query, str(candidate.get("artist") or "")) < 0.82:
                    continue
                identity = (compact_text(candidate["title"]), compact_text(candidate["artist"]))
                if identity in seen_identities:
                    continue
                seen_identities.add(identity)
                unique.append(candidate)
            unique.sort(key=lambda item: rank_catalog_track(item, query, 0))
            unique = unique[:limit]
        # YouTube Music's song catalog can omit community remixes. Keep the
        # exact-query YouTube fallback for versions, or when the catalog could
        # not find any track; broad searches with catalog matches skip the
        # extra video searches that made ordinary mobile searches feel stuck.
        requested_version_terms = set(query_words) & requested_versions
        catalog_has_requested_version = False
        if requested_version_terms:
            for track in unique:
                artist_words = set(normalized_text(str(track.get("artist") or "")).split())
                title_terms = [
                    word for word in query_words
                    if word not in requested_versions and word not in artist_words
                ]
                context_terms = [
                    word for word in query_words
                    if word not in requested_versions and word not in title_terms
                ]
                if len(title_terms) < 2 or token_coverage(" ".join(title_terms), str(track.get("title") or "")) < 0.9:
                    continue
                if context_terms and artist_query_match(query, str(track.get("artist") or "")) < 0.82:
                    continue
                catalog_has_requested_version = True
                break

        needs_version_fallback = bool(requested_version_terms) and not catalog_has_requested_version
        if needs_version_fallback or (len(query_words) >= 4 and not unique):
            # Broad queries often make YouTube Music classify the producer as
            # the artist and the performer as the title (for example, Altare's
            # "bye" remix). A compact title + version query gives YouTube a
            # second chance to return its canonical video metadata. Run that
            # fallback beside the full query so its latency is bounded by the
            # slower request instead of the sum of both requests.
            base_words = [word for word in query_words if word not in requested_versions]
            compact_query = " ".join([*base_words[:2], *[word for word in query_words if word in requested_versions]])
            fallback_queries = [(query, limit, excluded | {item["videoId"] for item in unique})]
            if needs_version_fallback and len(base_words) >= 1 and compact_query != normalized_text(query):
                fallback_queries.append((compact_query, min(18, max(10, limit)), excluded))
            with ThreadPoolExecutor(max_workers=len(fallback_queries)) as executor:
                fallback_futures = [
                    (fallback_query, executor.submit(
                        search_youtube_fallback,
                        fallback_query,
                        limit=fallback_limit,
                        excluded=fallback_excluded,
                        reason=reason,
                    ))
                    for fallback_query, fallback_limit, fallback_excluded in fallback_queries
                ]
                by_video_id = {track["videoId"]: track for track in unique}
                for fallback_query, future in fallback_futures:
                    try:
                        for candidate in future.result():
                            existing = by_video_id.get(candidate["videoId"])
                            if existing is None:
                                unique.append(candidate)
                                by_video_id[candidate["videoId"]] = candidate
                            elif rank_catalog_track(candidate, query, 0) < rank_catalog_track(existing, query, 0):
                                unique[unique.index(existing)] = candidate
                                by_video_id[candidate["videoId"]] = candidate
                    except Exception as error:
                        print(f"[luma-audio] version search fallback unavailable for {fallback_query!r}: {error}")
            unique.sort(key=lambda item: rank_catalog_track(item, query, 0))
            unique = unique[:limit]
        if unique:
            return unique
    except Exception as error:
        print(f"[luma-audio] music catalog search fallback: {error}")
    return search_youtube_fallback(query, limit, excluded, reason)


def match_spotify_catalog_track(title: str, artist: str) -> dict[str, Any] | None:
    """Map Spotify metadata to a confidently matching Luma/YouTube Music track."""
    if not title.strip() or not artist.strip():
        return None
    query = f"{title} {artist}"
    requested_title = normalized_text(title)
    try:
        entries = _ytmusic.search(query, filter="songs", limit=12)
    except Exception as error:
        print(f"[luma-audio] Spotify playlist catalog match unavailable: {error}")
        return None

    ranked: list[tuple[tuple[float, float, int], dict[str, Any]]] = []
    for position, entry in enumerate(entries if isinstance(entries, list) else []):
        if not isinstance(entry, dict):
            continue
        track = music_catalog_track(entry)
        if track is None:
            continue
        candidate_title = normalized_text(str(track.get("title") or ""))
        title_exact = bool(requested_title and requested_title == candidate_title)
        title_similarity = difflib.SequenceMatcher(None, requested_title, candidate_title).ratio()
        title_coverage = token_coverage(title, str(track.get("title") or ""))
        artist_similarity = artist_query_match(artist, str(track.get("artist") or ""))
        if (title_exact or title_similarity >= 0.84 or title_coverage >= 0.82) and (
            artist_similarity >= 0.52 or (title_exact and artist_similarity >= 0.35)
        ):
            ranked.append(((artist_similarity, title_similarity, -position), track))
    if not ranked:
        return None
    ranked.sort(key=lambda item: item[0], reverse=True)
    return ranked[0][1]


def _search_bundle_uncached(query: str, track_limit: int = 24, entity_limit: int = 12) -> dict[str, Any]:
    track_limit = max(1, min(72, track_limit))
    entity_limit = max(1, min(36, entity_limit))
    direct_id_match = re.search(r"(?:youtu\.be/|youtube\.com/(?:watch\?(?:[^#]*&)?v=|shorts/)|music\.youtube\.com/watch\?(?:[^#]*&)?v=)([A-Za-z0-9_-]{11})", query)
    direct_video_id = direct_id_match.group(1) if direct_id_match else (query.strip() if VIDEO_ID.fullmatch(query.strip()) else "")
    if direct_video_id:
        try:
            with yt_dlp.YoutubeDL(ydl_options()) as ydl:
                entry = ydl.extract_info(f"https://www.youtube.com/watch?v={direct_video_id}", download=False)
            raw_title = str(entry.get("title") or "Untitled")
            title, artist = track_identity(raw_title, str(entry.get("channel") or entry.get("uploader") or entry.get("artist") or "YouTube Music"))
            duration = int(entry.get("duration") or 0)
            track = {
                "videoId": direct_video_id,
                "title": title,
                "artist": artist,
                "album": "YouTube Music",
                "albumId": "",
                "cover": best_thumbnail(entry),
                "durationSeconds": duration,
                "reason": "Opened from your link",
            }
            return {"tracks": [track], "artists": [], "albums": [], "hasMore": {"tracks": False, "artists": False, "albums": False}}
        except Exception as error:
            print(f"[luma-audio] direct video lookup failed: {error}")

    catalog_results: dict[str, list[dict[str, Any]]] = {}
    for variant in search_query_variants(query):
        try:
            catalog_results[variant] = _ytmusic.search(variant, limit=min(72, max(30, entity_limit * 3)))
        except Exception as error:
            print(f"[luma-audio] unified catalog search unavailable for {variant!r}: {error}")

    tracks = search_music(query, limit=track_limit, catalog_results=catalog_results)
    artists: list[dict[str, Any]] = []
    albums: list[dict[str, Any]] = []
    try:
        seen: set[tuple[str, str]] = set()
        # Album-filtered results put an artist's actual discography ahead of
        # similarly named singles, covers and unrelated video results.
        entity_entries = [entry for results in catalog_results.values() for entry in results]
        for entry in entity_entries:
            entity = entity_result(entry)
            if not entity:
                continue
            identity = (entity["type"], compact_text(entity["title"]))
            if identity in seen:
                # Prefer a canonical browse id and real artwork over a generic
                # result that only contained a title.
                collection = artists if entity["type"] == "artist" else albums
                existing = next((item for item in collection if (item["type"], compact_text(item["title"])) == identity), None)
                if existing and (not existing["id"] or not existing["cover"]) and entity["id"]:
                    existing.update({key: value for key, value in entity.items() if value})
                continue
            seen.add(identity)
            (artists if entity["type"] == "artist" else albums).append(entity)
    except Exception as error:
        print(f"[luma-audio] entity search unavailable: {error}")
    query_key = normalized_text(query)
    artists = [
        item for item in artists
        if artist_query_match(query, item["title"]) >= 0.78
    ]
    # Artist search can be stricter than song search: a small typo may return
    # songs by the intended performer while the artist filter returns nothing.
    # Use those song credits as a narrow spelling fallback (one close match).
    if not artists and query_key:
        candidate_scores: dict[str, tuple[float, int, str]] = {}
        for track in tracks:
            for artist_name in re.split(r",\s*", str(track.get("artist") or "")):
                artist_name = clean_display_text(artist_name)
                artist_key = normalized_text(artist_name)
                if not artist_key:
                    continue
                similarity = artist_query_match(query, artist_name)
                if similarity < 0.82:
                    continue
                previous = candidate_scores.get(artist_key)
                candidate_scores[artist_key] = (similarity, (previous[1] + 1) if previous else 1, artist_name)
        if candidate_scores:
            similarity, candidate_frequency, candidate_name = max(candidate_scores.values(), key=lambda item: (item[0], item[1]))
            if similarity >= 0.82:
                source_track = next(
                    (track for track in tracks if artist_credit_matches(candidate_name, str(track.get("artist") or ""))),
                    None,
                )
                query_is_artist_name = is_artist_name_query(query, candidate_name)
                enough_artist_evidence = len(normalized_text(query).split()) > 1 or candidate_frequency >= 2
                if query_is_artist_name and enough_artist_evidence:
                    # An artist can be absent from the mixed search shelf even
                    # when its songs are present. Keep the result clickable by
                    # name; the artist endpoint resolves the canonical id when
                    # the listener opens the page.
                    artists.append({
                        "type": "artist",
                        "id": "",
                        "title": candidate_name,
                        "artist": "",
                        "cover": (source_track or {}).get("cover", ""),
                    })
                else:
                    canonical_artist: dict[str, Any] | None = None
                    try:
                        close_entries = _ytmusic.search(candidate_name, filter="artists", limit=4)
                        close_entities = [entity_result(entry) for entry in close_entries]
                        canonical_artist = next((
                            item for item in close_entities
                            if item and item["type"] == "artist"
                            and artist_query_match(candidate_name, item["title"]) >= 0.82
                        ), None)
                    except Exception as error:
                        print(f"[luma-audio] close artist lookup unavailable: {error}")
                    if canonical_artist:
                        artists.append(canonical_artist)
                    elif source_track:
                        artists.append({"type": "artist", "id": "", "title": candidate_name, "artist": "", "cover": source_track.get("cover", "")})
    # A title can be both an artist name and an album name ("DATA" is one
    # example). Keep an exact album-title hit before the artist-intent branch
    # narrows the album shelf to that artist's discography.
    exact_album_matches = [
        item for item in albums
        if compact_text(item.get("title") or "") == compact_text(query)
    ]
    exact_title_track = next(
        (track for track in tracks if compact_text(track.get("title") or "") == compact_text(query)),
        None,
    )
    if exact_title_track:
        conflicting_artist = any(
            is_artist_name_query(query, item["title"])
            and not artist_credit_matches(item["title"], exact_title_track["artist"])
            and not any(artist_credit_matches(item["title"], track.get("artist", "")) for track in tracks)
            for item in artists
        )
        if conflicting_artist:
            # A same-named artist must not hijack a popular song search. Use
            # the exact recording's credits and release metadata instead.
            artists = [
                item for item in artists
                if not is_artist_name_query(query, item["title"])
                or artist_credit_matches(item["title"], exact_title_track["artist"])
            ]
            albums = [
                item for item in albums
                if artist_credit_matches(exact_title_track["artist"], item.get("artist") or "")
            ]
            for results in catalog_results.values():
                for entry in results:
                    if compact_text(str(entry.get("title") or "")) != compact_text(query):
                        continue
                    for credit in entry.get("artists") or []:
                        if not isinstance(credit, dict):
                            continue
                        name = clean_display_text(str(credit.get("name") or ""))
                        if not name or not artist_credit_matches(name, exact_title_track["artist"]):
                            continue
                        if not any(compact_text(item["title"]) == compact_text(name) for item in artists):
                            artists.append({
                                "type": "artist",
                                "id": str(credit.get("id") or ""),
                                "title": name,
                                "artist": "",
                                "cover": best_thumbnail(entry),
                            })
                    album_data = entry.get("album")
                    if isinstance(album_data, dict):
                        album_title = clean_display_text(str(album_data.get("name") or ""))
                        album_id = str(album_data.get("id") or album_data.get("browseId") or "")
                        if album_title and album_id and not any(compact_text(item["title"]) == compact_text(album_title) for item in albums):
                            albums.append({
                                "type": "album",
                                "id": album_id,
                                "title": album_title,
                                "artist": exact_title_track["artist"],
                                "cover": exact_title_track.get("cover", ""),
                            })

    artists.sort(key=lambda item: (
        -artist_query_match(query, item["title"]),
        -len(normalized_text(item["title"]).split()),
        normalized_text(item["title"]) != query_key,
    ))

    # If the whole query is a (possibly misspelled) artist name, use that
    # artist's credited catalog as the source of truth. General search often
    # ranks piano covers and karaoke uploads first because they stuff the name
    # into their titles. Queries containing a song title still use normal search.
    artist_intent = next((item for item in artists if is_artist_name_query(query, item["title"])), None)
    artist_reference = next((item for item in artists if artist_query_match(query, item["title"]) >= 0.82), None)
    artist_has_more_tracks = False
    if artist_intent and artist_reference:
        artist_name = artist_reference["title"]
        catalog_artist_tracks = [
            entry
            for results in catalog_results.values()
            for entry in results
            if str(entry.get("resultType") or "").casefold() == "song"
        ]
        artist_tracks = artist_catalog_tracks(
            artist_name,
            [*catalog_artist_tracks, *tracks],
            track_limit,
            include_search=False,
        )
        snapshot: dict[str, Any] | None = None

        # Search shelves usually already contain enough credited tracks. Only
        # fetch the artist shelf when the mixed results are too sparse, keeping
        # the common first search to one catalog request.
        if artist_reference.get("id") and track_limit > 24 and len(artist_tracks) < min(12, track_limit):
            try:
                snapshot = artist_search_snapshot(artist_reference["id"], artist_name)
                curated_tracks = artist_catalog_tracks(
                    snapshot.get("artist", {}).get("title") or artist_name,
                    [*(snapshot.get("topTracks") or []), *tracks],
                    track_limit,
                    include_search=False,
                )
                if len(curated_tracks) > len(artist_tracks):
                    artist_tracks = curated_tracks
            except Exception as error:
                print(f"[luma-audio] artist-intent shelf unavailable: {error}")

        # Deeper pages deliberately expand the artist's song shelf. This keeps
        # the initial response quick while allowing up to 72 credited tracks
        # instead of repeatedly returning the first handful of mixed matches.
        if track_limit > 24 or (not artist_tracks and artist_reference.get("id")):
            expanded_tracks = artist_catalog_tracks(
                artist_name,
                [*artist_tracks, *tracks],
                track_limit,
                include_search=True,
            )
            if len(expanded_tracks) > len(artist_tracks):
                artist_tracks = expanded_tracks

        if artist_tracks:
            tracks = artist_tracks
        artist_has_more_tracks = bool(artist_tracks) and track_limit <= 24 and len(artist_tracks) < track_limit
        if snapshot and snapshot.get("albums"):
            albums = snapshot["albums"]
        else:
            albums = [item for item in albums if artist_credit_matches(artist_name, item.get("artist") or "")]
    elif artist_reference:
        albums = [
            item for item in albums
            if artist_credit_matches(artist_reference["title"], item.get("artist") or "")
        ]
        if not has_clean_artist_song_match(query, artist_reference["title"], tracks):
            try:
                fallback_tracks = search_youtube_fallback(
                    query,
                    limit=min(12, track_limit),
                    excluded={track["videoId"] for track in tracks},
                    result_limit=16,
                )
                merged_tracks = {track["videoId"]: track for track in tracks}
                merged_tracks.update({track["videoId"]: track for track in fallback_tracks})
                tracks = sorted(
                    merged_tracks.values(),
                    key=lambda track: rank_catalog_track(track, query, 0),
                )[:track_limit]
            except Exception as error:
                print(f"[luma-audio] focused song search unavailable: {error}")

    if exact_album_matches:
        exact_album_ids = {item.get("id") for item in exact_album_matches if item.get("id")}
        retained_albums = [
            item for item in albums
            if item.get("id") not in exact_album_ids
            and compact_text(item.get("title") or "") != compact_text(query)
        ]
        albums = [*exact_album_matches, *retained_albums]

    albums.sort(key=lambda item: (
        query_key not in normalized_text(item.get("artist") or ""),
        normalized_text(item["title"]) != query_key,
        query_key not in normalized_text(item["title"]),
    ))
    register_search_audio_fallbacks(tracks, albums, query)
    public_tracks = [
        {key: value for key, value in track.items() if not key.startswith("_")}
        for track in tracks
    ]
    return {
        "tracks": public_tracks,
        "artists": artists[:entity_limit],
        "albums": albums[:entity_limit],
        "hasMore": {
            "tracks": len(tracks) >= track_limit or artist_has_more_tracks,
            "artists": len(artists) >= entity_limit,
            "albums": len(albums) >= entity_limit,
        },
    }


def search_suggestions(query: str) -> dict[str, Any]:
    """Return a quick typeahead shelf from one mixed catalog request."""
    key = normalized_text(query)
    with _cache_lock:
        now = time.time()
        cached = _suggestion_cache.get(key)
        if cached and now - cached[0] < SEARCH_CACHE_SECONDS:
            return cached[1]
        inflight = _suggestion_inflight.get(key)
        owner = inflight is None
        if owner:
            inflight = Future()
            _suggestion_inflight[key] = inflight

    if not owner:
        return inflight.result(timeout=20)

    try:
        raw_entries: list[dict[str, Any]] = []
        for variant in search_query_variants(query):
            raw_entries.extend(_ytmusic.search(variant, limit=24))

        ranked_tracks: list[tuple[tuple[float, int], dict[str, Any]]] = []
        artists: list[dict[str, Any]] = []
        albums: list[dict[str, Any]] = []
        seen_track_ids: set[str] = set()
        seen_entities: set[tuple[str, str]] = set()
        for position, entry in enumerate(raw_entries):
            if not isinstance(entry, dict):
                continue
            track = music_catalog_track(entry, include_ranking_metadata=True)
            if track and track["videoId"] not in seen_track_ids:
                seen_track_ids.add(track["videoId"])
                ranked_tracks.append((rank_catalog_track(track, query, position), track))

            entity = entity_result(entry)
            if not entity:
                continue
            match = max(
                artist_query_match(query, entity["title"]),
                token_coverage(query, f'{entity["title"]} {entity["artist"]}'),
            )
            if match < 0.45:
                continue
            identity = (entity["type"], compact_text(entity["title"]))
            if identity in seen_entities:
                continue
            seen_entities.add(identity)
            (artists if entity["type"] == "artist" else albums).append(entity)

        ranked_tracks.sort(key=lambda item: item[0])
        artist_names: list[str] = []
        for artist in artists:
            if is_artist_name_query(query, artist["title"]):
                artist_names.append(artist["title"])
        if not artist_names:
            for entry in raw_entries:
                credits = entry.get("artists") or []
                for credit in credits:
                    if not isinstance(credit, dict):
                        continue
                    name = clean_display_text(str(credit.get("name") or ""))
                    if name and is_artist_name_query(query, name):
                        artist_names.append(name)
        requested_artist = next(iter(dict.fromkeys(artist_names)), "")
        artist_tracks = []
        if requested_artist:
            credited_entries = [
                entry for entry in raw_entries
                if isinstance(entry, dict)
                and str(entry.get("resultType") or "").casefold() == "song"
                and entry.get("videoType") not in {"MUSIC_VIDEO_TYPE_OMV", "MUSIC_VIDEO_TYPE_UGC"}
            ]
            # Reuse the mixed response and the same solo/collaboration/remix
            # ordering as full artist results. Typeahead never runs another
            # upstream request just to rank an artist query.
            artist_tracks = artist_catalog_tracks(
                requested_artist,
                credited_entries,
                6,
                include_search=False,
            )

        public_tracks: list[dict[str, Any]] = []
        seen_track_credits: set[tuple[str, str]] = set()
        selected_tracks = (
            artist_tracks
            if artist_tracks
            else [track for _, track in ranked_tracks]
        )
        for track in selected_tracks:
            identity = (compact_text(track["title"]), compact_text(track["artist"]))
            if identity in seen_track_credits:
                continue
            seen_track_credits.add(identity)
            public_tracks.append({key: value for key, value in track.items() if not key.startswith("_")})
            if len(public_tracks) >= 6:
                break

        if requested_artist and artist_tracks:
            matching_artist = next(
                (item for item in artists if compact_text(item["title"]) == compact_text(requested_artist)),
                None,
            )
            artists = [matching_artist] if matching_artist else [{
                "type": "artist",
                "id": "",
                "title": requested_artist,
                "artist": "",
                "cover": artist_tracks[0].get("cover", ""),
            }]
            albums = [
                album for album in albums
                if artist_credit_matches(requested_artist, album.get("artist", ""))
            ]

        def entity_rank(entity: dict[str, Any]) -> tuple[float, int]:
            return (
                -max(
                    artist_query_match(query, entity["title"]),
                    token_coverage(query, f'{entity["title"]} {entity["artist"]}'),
                ),
                next(
                    (index for index, item in enumerate(raw_entries) if item.get("browseId") == entity["id"] or item.get("channelId") == entity["id"]),
                    len(raw_entries),
                ),
            )

        artists.sort(key=entity_rank)
        albums.sort(key=entity_rank)
        payload = {
            "tracks": public_tracks,
            "artists": artists[:2],
            "albums": albums[:2],
            "hasMore": {
                "tracks": len(ranked_tracks) > len(public_tracks),
                "artists": len(artists) > 2,
                "albums": len(albums) > 2,
            },
        }
    except BaseException as error:
        with _cache_lock:
            _suggestion_inflight.pop(key, None)
            inflight.set_exception(error)
        raise

    with _cache_lock:
        _suggestion_cache[key] = (time.time(), payload)
        if len(_suggestion_cache) > 128:
            oldest = min(_suggestion_cache, key=lambda item: _suggestion_cache[item][0])
            _suggestion_cache.pop(oldest, None)
        _suggestion_inflight.pop(key, None)
        inflight.set_result(payload)
    return payload


def search_bundle(query: str, track_limit: int = 24, entity_limit: int = 12) -> dict[str, Any]:
    """Cache short-lived search responses so returning to results is immediate."""
    key = f"{normalized_text(query)}:{track_limit}:{entity_limit}"
    with _cache_lock:
        now = time.time()
        cached = _search_cache.get(key)
        if cached and now - cached[0] < SEARCH_CACHE_SECONDS:
            return cached[1]
        if cached:
            _search_cache.pop(key, None)
        inflight = _search_inflight.get(key)
        owner = inflight is None
        if owner:
            inflight = Future()
            _search_inflight[key] = inflight

    if not owner:
        return inflight.result(timeout=45)

    try:
        payload = _search_bundle_uncached(query, track_limit, entity_limit)
    except BaseException as error:
        with _cache_lock:
            _search_inflight.pop(key, None)
            inflight.set_exception(error)
        raise

    with _cache_lock:
        _search_cache[key] = (time.time(), payload)
        if len(_search_cache) > 96:
            oldest = min(_search_cache, key=lambda item: _search_cache[item][0])
            _search_cache.pop(oldest, None)
        _search_inflight.pop(key, None)
        inflight.set_result(payload)
    return payload


def catalog_mix(seed_title: str, seed_artist: str) -> list[dict[str, Any]]:
    seed_query = f"{seed_title} {seed_artist}"
    seeds: list[dict[str, Any]] = []
    try:
        candidates = [
            track
            for entry in _ytmusic.search(seed_query, filter="songs", limit=15)
            if (track := music_catalog_track(entry))
        ]
        title_key = normalized_text(seed_title)
        artist_key = normalized_text(seed_artist)
        candidates.sort(key=lambda track: (
            normalized_text(track["title"]) != title_key,
            artist_key not in normalized_text(track["artist"]),
        ))
        seeds = candidates[:1]
    except Exception as error:
        print(f"[luma-audio] catalog seed unavailable: {error}")
    if not seeds:
        return []
    seed = seeds[0]
    tracks: list[dict[str, Any]] = []
    seen: set[str] = set()
    artist_counts: dict[str, int] = {}
    try:
        mix = _ytmusic.get_watch_playlist(videoId=seed["videoId"], limit=18)
        for entry in mix.get("tracks") or []:
            track = music_catalog_track(entry, album_only=True)
            if not track or track["videoId"] in seen:
                continue
            artist_key = normalized_text(track["artist"])
            if artist_counts.get(artist_key, 0) >= 2:
                continue
            seen.add(track["videoId"])
            artist_counts[artist_key] = artist_counts.get(artist_key, 0) + 1
            tracks.append(track)
            if len(tracks) >= 8:
                break
    except Exception as error:
        print(f"[luma-audio] catalog mix unavailable: {error}")
    return tracks or search_music(seed_query, limit=8)


def catalog_sections() -> dict[str, Any]:
    cache_key = "default"
    with _cache_lock:
        cached = _catalog_cache.get(cache_key)
        if cached and time.time() - cached[0] < 30 * 60:
            return cached[1]
    sections = []
    for key, title, subtitle, seed_title, seed_artist in CATALOG_ROWS:
        sections.append({
            "id": key,
            "title": title,
            "subtitle": subtitle,
            "tracks": catalog_mix(seed_title, seed_artist),
        })
    payload = {"sections": sections}
    with _cache_lock:
        _catalog_cache[cache_key] = (time.time(), payload)
    return payload


def mood_categories() -> dict[str, Any]:
    global _mood_categories_cache
    now = time.time()
    with _cache_lock:
        if _mood_categories_cache and now - _mood_categories_cache[0] < 60 * 60:
            return {"categories": _mood_categories_cache[1]}

    response = _ytmusic.get_mood_categories()
    categories: list[dict[str, str]] = []
    if isinstance(response, dict):
        for group, entries in response.items():
            if not isinstance(entries, list):
                continue
            for entry in entries:
                if not isinstance(entry, dict):
                    continue
                params = str(entry.get("params") or "").strip()
                title = clean_display_text(str(entry.get("title") or ""))
                title = MOOD_TITLE_TRANSLATIONS.get(title.casefold(), title)
                if not params or len(params) > 512 or not re.fullmatch(r"[A-Za-z0-9_=-]+", params):
                    continue
                categories.append({"id": params, "title": title, "group": clean_display_text(str(group))})
    with _cache_lock:
        _mood_categories_cache = (time.time(), categories)
    return {"categories": categories}


def mood_playlist_tracks(params: str, page: int = 0) -> dict[str, Any]:
    if not params or len(params) > 512 or not re.fullmatch(r"[A-Za-z0-9_=-]+", params):
        raise ValueError("Choose a valid mood or genre.")
    if page < 0 or page > 64:
        raise ValueError("Choose a valid mood page.")
    now = time.time()
    cache_key = f"{params}:{page}"
    with _cache_lock:
        cached = _mood_playlists_cache.get(cache_key)
        if cached and now - cached[0] < 30 * 60:
            return cached[1]

    try:
        playlist_refs = _ytmusic.get_mood_playlists(params)
    except Exception as error:
        # The upstream parser can fail on a single malformed navigation item
        # and discard an otherwise valid mood page. Keep the selected category
        # and fall back to its own song search below.
        print(f"[luma-audio] mood playlist index unavailable: {error}")
        playlist_refs = []
    tracks: list[dict[str, Any]] = []
    seen: set[str] = set()
    playable_playlists = 0
    page_size = 4
    playlist_refs = playlist_refs if isinstance(playlist_refs, list) else []
    page_start = page * page_size
    page_refs = playlist_refs[page_start:page_start + page_size]
    for playlist_ref in page_refs:
        if not isinstance(playlist_ref, dict):
            continue
        playlist_id = str(playlist_ref.get("playlistId") or "").strip()
        if not playlist_id or len(playlist_id) > 160 or not re.fullmatch(r"[A-Za-z0-9_-]+", playlist_id):
            continue
        playlist_title = clean_display_text(str(playlist_ref.get("title") or "Mood playlist"))
        try:
            playlist_data = _ytmusic.get_playlist(playlist_id, limit=20)
            entries = playlist_data.get("tracks") or []
        except Exception:
            try:
                playlist_data = _ytmusic.get_watch_playlist(playlistId=playlist_id, limit=20)
                entries = playlist_data.get("tracks") or []
            except Exception as error:
                print(f"[luma-audio] mood playlist unavailable: {error}")
                continue
        if not isinstance(entries, list):
            continue
        playlist_track_count = 0
        for entry in entries:
            if not isinstance(entry, dict):
                continue
            track = music_catalog_track(entry, reason=playlist_title)
            if not track or track["videoId"] in seen:
                continue
            seen.add(track["videoId"])
            tracks.append(track)
            playlist_track_count += 1
            if len(tracks) >= 48:
                break
        if playlist_track_count:
            playable_playlists += 1
        if len(tracks) >= 48:
            break

    selected_category = next(
        (item for item in mood_categories()["categories"] if item["id"] == params),
        None,
    )
    playlist_page_count = (len(playlist_refs) + page_size - 1) // page_size
    fallback_queries = []
    if selected_category:
        fallback_title = selected_category["title"]
        fallback_queries = [
            f"{fallback_title} music",
            f"popular {fallback_title} songs",
            f"best {fallback_title} hits",
            f"new {fallback_title} music",
            f"{fallback_title} classics",
            f"{fallback_title} official audio",
        ]
    next_fallback_index = page + 1 - playlist_page_count
    has_more = page + 1 < playlist_page_count or (
        0 <= next_fallback_index < len(fallback_queries)
    )
    if not tracks:
        try:
            if selected_category:
                fallback_index = max(0, page - playlist_page_count)
                fallback_query = fallback_queries[
                    min(fallback_index, len(fallback_queries) - 1)
                ]
                fallback_entries = _ytmusic.search(fallback_query, filter="songs", limit=48)
                for entry in fallback_entries if isinstance(fallback_entries, list) else []:
                    if not isinstance(entry, dict):
                        continue
                    track = music_catalog_track(entry, reason=f"{selected_category['title']} mix")
                    if not track or track["videoId"] in seen:
                        continue
                    seen.add(track["videoId"])
                    tracks.append(track)
                    if len(tracks) >= 48:
                        break
        except Exception as error:
            print(f"[luma-audio] mood category fallback unavailable: {error}")

    payload = {
        "tracks": tracks,
        "playlists": playable_playlists,
        "page": page,
        "hasMore": has_more,
    }
    with _cache_lock:
        _mood_playlists_cache[cache_key] = (time.time(), payload)
        if len(_mood_playlists_cache) > 64:
            oldest = min(_mood_playlists_cache, key=lambda key: _mood_playlists_cache[key][0])
            _mood_playlists_cache.pop(oldest, None)
    return payload


def album_release(browse_id: str) -> dict[str, Any]:
    album = _ytmusic.get_album(browse_id)
    album_title = clean_display_text(str(album.get("title") or "Album"))
    artists = album.get("artists") or []
    album_artist = ", ".join(
        clean_display_text(str(item.get("name") or ""))
        for item in artists
        if isinstance(item, dict) and item.get("name")
    )
    album_cover = best_thumbnail(album)
    raw_tracks = [entry for entry in album.get("tracks") or [] if isinstance(entry, dict)]
    video_tracks = [entry for entry in raw_tracks if entry.get("videoType") == "MUSIC_VIDEO_TYPE_OMV"]
    audio_versions = album_audio_playlist_tracks(str(album.get("audioPlaylistId") or ""))
    unmatched_video_tracks = [
        entry for entry in video_tracks
        if not matching_album_audio_track(
            entry,
            audio_versions,
            album_artist=album_artist,
            album_id=browse_id,
            album_title=album_title,
        )
    ]
    if unmatched_video_tracks and album_artist:
        audio_versions.extend(artist_audio_tracks(album_artist))

    tracks = []
    seen_recordings: set[str] = set()
    for entry in raw_tracks:
        # Keep the album's metadata and order. Replace only entries the catalog
        # explicitly labels as music videos when an exact audio track exists.
        track = music_catalog_track(
            entry,
            allow_music_video=entry.get("videoType") == "MUSIC_VIDEO_TYPE_OMV",
        )
        if not track:
            continue
        if entry.get("videoType") == "MUSIC_VIDEO_TYPE_OMV":
            audio_version = matching_album_audio_track(
                entry,
                audio_versions,
                album_artist=album_artist,
                album_id=browse_id,
                album_title=album_title,
            )
            # Never fall back to an official music video for an album song:
            # its audio can differ from the recording used for lyrics/metadata.
            if not audio_version:
                continue
            original_video_id = str(track["videoId"])
            canonical_video_id = str(audio_version.get("videoId") or original_video_id)
            if canonical_video_id != original_video_id:
                with _cache_lock:
                    _canonical_audio_aliases[original_video_id] = (time.time(), canonical_video_id)
                    if len(_canonical_audio_aliases) > MAX_CACHE_ITEMS:
                        oldest = min(_canonical_audio_aliases, key=lambda key: _canonical_audio_aliases[key][0])
                        _canonical_audio_aliases.pop(oldest, None)
            track["videoId"] = canonical_video_id
        track["album"] = album_title
        track["albumId"] = browse_id
        track["cover"] = album_cover
        if album_artist and track["artist"] == "YouTube Music":
            track["artist"] = album_artist
        identity = track_recording_key(track)
        if identity in seen_recordings:
            continue
        seen_recordings.add(identity)
        register_album_track_audio_fallback(track)
        tracks.append(track)
    return {
        "id": browse_id,
        "title": album_title,
        "artist": album_artist,
        "cover": album_cover,
        "year": str(album.get("year") or ""),
        "tracks": tracks,
    }


def register_playback_audio_fallback_context(video_id: str, query: dict[str, list[str]]) -> None:
    """Resolve album identity for a blocked track even when playback began from search or autoplay."""
    title = (query.get("title") or [""])[0].strip()
    artist = (query.get("artist") or [""])[0].strip()
    album_id = (query.get("albumId") or [""])[0].strip()
    if not title or not artist or len(title) > 160 or len(artist) > 160:
        return
    if album_id and (len(album_id) > 160 or not re.fullmatch(r"[A-Za-z0-9_-]+", album_id)):
        album_id = ""

    with _cache_lock:
        alias = _canonical_audio_aliases.get(video_id)
        if alias and time.time() - alias[0] < 24 * 60 * 60:
            return
        if alias:
            _canonical_audio_aliases.pop(video_id, None)
        existing = _album_track_audio_fallbacks.get(video_id)
    if existing:
        metadata = existing[1]
        if (
            compact_text(str(metadata.get("title") or "")) == compact_text(title)
            and artist_credit_matches(artist, str(metadata.get("artist") or ""))
            and (not album_id or album_id == str(metadata.get("albumId") or ""))
        ):
            return

    if not album_id:
        try:
            entries = _ytmusic.search(f"{title} {artist}", filter="songs", limit=30)
        except Exception as error:
            print(f"[luma-audio] playback album lookup unavailable for {title!r}: {error}")
            return
        exact_matches: list[tuple[tuple[int, int, int], str]] = []
        for position, entry in enumerate(entries if isinstance(entries, list) else []):
            if not isinstance(entry, dict) or entry.get("videoType") != "MUSIC_VIDEO_TYPE_ATV":
                continue
            candidate = music_catalog_track(entry)
            if not candidate or compact_text(candidate["title"]) != compact_text(title):
                continue
            if not artist_credit_matches(artist, candidate["artist"]):
                continue
            candidate_album_id = str(candidate.get("albumId") or "")
            candidate_duration = duration_seconds(candidate.get("durationSeconds"))
            requested_duration = duration_seconds((query.get("duration") or [""])[0])
            if not candidate_album_id or (requested_duration and candidate_duration and requested_duration != candidate_duration):
                continue
            exact_matches.append((
                (0 if candidate["videoId"] == video_id else 1, abs(candidate_duration - requested_duration), position),
                candidate_album_id,
            ))
        exact_matches.sort(key=lambda item: item[0])
        album_id = exact_matches[0][1] if exact_matches else ""
    if not album_id:
        return
    try:
        album_release(album_id)
    except Exception as error:
        print(f"[luma-audio] playback album fallback unavailable for {album_id!r}: {error}")


def album_audio_playlist_tracks(playlist_id: str) -> list[dict[str, Any]]:
    """Read the album's audio playlist, which can differ from its video track IDs."""
    if not playlist_id:
        return []
    with _cache_lock:
        cached = _album_audio_cache.get(playlist_id)
        if cached and time.time() - cached[0] < SEARCH_CACHE_SECONDS:
            return cached[1]
        inflight = _album_audio_inflight.get(playlist_id)
        owner = inflight is None
        if owner:
            inflight = Future()
            _album_audio_inflight[playlist_id] = inflight
    if not owner:
        return inflight.result(timeout=45)

    cache_result = True
    try:
        playlist = _ytmusic.get_playlist(playlist_id, limit=None)
        audio_tracks = [
            entry for entry in playlist.get("tracks") or []
            if isinstance(entry, dict) and entry.get("videoType") == "MUSIC_VIDEO_TYPE_ATV"
        ]
    except Exception as error:
        print(f"[luma-audio] album audio playlist unavailable for {playlist_id!r}: {error}")
        audio_tracks = []
        cache_result = False

    with _cache_lock:
        if cache_result:
            _album_audio_cache[playlist_id] = (time.time(), audio_tracks)
            if len(_album_audio_cache) > MAX_CACHE_ITEMS:
                oldest = min(_album_audio_cache, key=lambda item: _album_audio_cache[item][0])
                _album_audio_cache.pop(oldest, None)
        _album_audio_inflight.pop(playlist_id, None)
        inflight.set_result(audio_tracks)
    return audio_tracks


def artist_audio_tracks(artist_name: str) -> list[dict[str, Any]]:
    """Fetch and cache audio-track catalog entries for matching album videos."""
    cache_key = normalized_text(artist_name)
    if not cache_key:
        return []
    with _cache_lock:
        cached = _artist_audio_cache.get(cache_key)
        if cached and time.time() - cached[0] < SEARCH_CACHE_SECONDS:
            return cached[1]
        inflight = _artist_audio_inflight.get(cache_key)
        owner = inflight is None
        if owner:
            inflight = Future()
            _artist_audio_inflight[cache_key] = inflight
    if not owner:
        return inflight.result(timeout=45)

    cache_result = True
    try:
        entries = _ytmusic.search(artist_name, filter="songs", limit=100)
        audio_tracks = [
            entry for entry in entries
            if isinstance(entry, dict) and entry.get("videoType") == "MUSIC_VIDEO_TYPE_ATV"
        ]
    except Exception as error:
        print(f"[luma-audio] album audio-version lookup unavailable for {artist_name!r}: {error}")
        audio_tracks = []
        cache_result = False

    with _cache_lock:
        if cache_result:
            _artist_audio_cache[cache_key] = (time.time(), audio_tracks)
            if len(_artist_audio_cache) > MAX_CACHE_ITEMS:
                oldest = min(_artist_audio_cache, key=lambda item: _artist_audio_cache[item][0])
                _artist_audio_cache.pop(oldest, None)
        _artist_audio_inflight.pop(cache_key, None)
        inflight.set_result(audio_tracks)
    return audio_tracks


def matching_album_audio_track(
    video_entry: dict[str, Any],
    candidates: list[dict[str, Any]],
    *,
    album_artist: str,
    album_id: str,
    album_title: str,
) -> dict[str, Any] | None:
    """Match an album music video to its audio recording without changing track identity."""
    video_track = music_catalog_track(video_entry, allow_music_video=True)
    if not video_track:
        return None
    video_title = compact_text(video_track["title"])
    video_duration = duration_seconds(video_entry.get("duration_seconds") or video_entry.get("duration"))
    matching: list[tuple[tuple[int, int, int], dict[str, Any]]] = []
    for position, candidate in enumerate(candidates):
        audio_track = music_catalog_track(candidate)
        if not audio_track or compact_text(audio_track["title"]) != video_title:
            continue
        if not artist_credit_matches(album_artist, audio_track["artist"]):
            continue
        candidate_album_id = str(audio_track.get("albumId") or "")
        same_album = bool(album_id and candidate_album_id == album_id)
        same_album_title = compact_text(audio_track.get("album") or "") == compact_text(album_title)
        candidate_duration = duration_seconds(candidate.get("duration_seconds") or candidate.get("duration"))
        duration_distance = abs(candidate_duration - video_duration) if candidate_duration and video_duration else 0
        # A music video can include an intro/outro that is absent from the
        # album recording. Exact title + credited artist + album identity is
        # authoritative, so duration must not prevent that audio replacement.
        if duration_distance > 5 and not (same_album or same_album_title):
            continue
        if not same_album and not same_album_title and (
            not video_duration or not candidate_duration or duration_distance > 3
        ):
            continue
        matching.append(((0 if same_album else 1 if same_album_title else 2, duration_distance, position), candidate))
    if not matching:
        return None
    matching.sort(key=lambda item: item[0])
    return matching[0][1]


def artist_discography(artist_id: str = "", artist_name: str = "") -> dict[str, Any]:
    cache_key = artist_id or normalized_text(artist_name)
    with _cache_lock:
        cached = _artist_cache.get(cache_key)
        if cached and time.time() - cached[0] < 30 * 60:
            return cached[1]

    canonical_id = artist_id
    if not canonical_id:
        matches = _ytmusic.search(artist_name, filter="artists", limit=8)
        requested = normalized_text(artist_name)
        match = next(
            (item for item in matches if normalized_text(str(item.get("artist") or item.get("title") or "")) == requested),
            matches[0] if matches else None,
        )
        if not match:
            raise ValueError("Artist not found.")
        canonical_id = str(match.get("browseId") or match.get("channelId") or "")
        artist_name = str(match.get("artist") or match.get("title") or artist_name)
    if not canonical_id:
        raise ValueError("Artist has no browse id.")

    artist = _ytmusic.get_artist(canonical_id)
    artist_name = clean_display_text(str(artist.get("name") or artist_name or "Artist"))
    releases: list[dict[str, Any]] = []
    seen: set[str] = set()
    section = artist.get("albums") or {}
    entries = list(section.get("results") or [])
    section_id = str(section.get("browseId") or "")
    params = str(section.get("params") or "")
    if section_id and params:
        try:
            # Keep artist pages responsive on mobile. Unlimited continuation
            # can walk an entire discography before the app can show even its
            # top tracks; a recent-release window gives the screen useful data
            # quickly while still covering a deep catalog.
            entries = _ytmusic.get_artist_albums(section_id, params, limit=36) or entries
        except Exception as error:
            print(f"[luma-audio] artist album continuation unavailable: {error}")

    for entry in entries:
        if not isinstance(entry, dict):
            continue
        browse_id = str(entry.get("browseId") or entry.get("id") or "")
        title = clean_display_text(str(entry.get("title") or ""))
        if not title or not browse_id:
            continue
        if "playlist" in normalized_text(title).split():
            continue
        identity = browse_id or normalized_text(title)
        if identity in seen:
            continue
        seen.add(identity)
        releases.append({
            "type": "album",
            "id": browse_id,
            "title": title,
            "artist": artist_name,
            "cover": best_thumbnail(entry),
            "year": str(entry.get("year") or ""),
        })

    payload = {
        "artist": {
            "id": canonical_id,
            "title": artist_name,
            "cover": best_thumbnail(artist),
        },
        "albums": releases,
        "topTracks": artist_top_tracks(artist, artist_name, include_ranking_metadata=True),
    }
    with _cache_lock:
        _artist_cache[cache_key] = (time.time(), payload)
        _artist_cache[canonical_id] = (time.time(), payload)
    return payload


def entry_to_track(entry: dict[str, Any], reason: str | None = None) -> dict[str, Any]:
    video_id = str(entry.get("id") or "")
    duration = entry.get("duration")
    title, artist = track_identity(
        str(entry.get("title") or "Untitled"),
        str(entry.get("channel") or entry.get("uploader") or "YouTube Music"),
    )
    return {
        "videoId": video_id,
        "title": title,
        "artist": artist,
        "album": "YouTube Music",
        "cover": entry.get("thumbnail")
        or f"https://i.ytimg.com/vi/{video_id}/hqdefault.jpg",
        "durationSeconds": int(duration) if duration else 0,
        "reason": reason,
    }


def recommend_music(
    seed_tracks: list[tuple[str, str]],
    fallback_seeds: list[str],
    excluded: set[str],
) -> list[dict[str, Any]]:
    seed_tracks = seed_tracks[:5]
    fallback_seeds = [clean_display_text(seed)[:80] for seed in fallback_seeds[:5] if clean_display_text(seed)]
    cache_identity = json.dumps(
        {
            "tracks": [(video_id, clean_display_text(name).casefold()) for video_id, name in seed_tracks],
            "seeds": [seed.casefold() for seed in fallback_seeds],
        },
        sort_keys=True,
        ensure_ascii=False,
    )
    cache_key = hashlib.sha256(cache_identity.encode("utf-8")).hexdigest()
    now = time.time()
    with _cache_lock:
        cached = _recommendation_cache.get(cache_key)
        if cached and now - cached[0] < RECOMMENDATION_CACHE_SECONDS:
            pool = cached[1]
            return [track for track in pool if track["videoId"] not in excluded][:SEARCH_LIMIT]
        pool_lock = _recommendation_locks.setdefault(cache_key, threading.Lock())

    # Several UI surfaces can ask for the same mix at once. Only the first
    # request should pay for YouTube Music calls; later requests reuse its pool
    # and page through it by passing their current exclusions.
    with pool_lock:
        with _cache_lock:
            cached = _recommendation_cache.get(cache_key)
            if cached and time.time() - cached[0] < RECOMMENDATION_CACHE_SECONDS:
                pool = cached[1]
                return [track for track in pool if track["videoId"] not in excluded][:SEARCH_LIMIT]

        pool = _build_recommendation_pool(seed_tracks, fallback_seeds)
        with _cache_lock:
            _recommendation_cache[cache_key] = (time.time(), pool)
            if len(_recommendation_cache) > 64:
                expired = sorted(_recommendation_cache.items(), key=lambda item: item[1][0])
                for stale_key, _ in expired[: len(_recommendation_cache) - 64]:
                    _recommendation_cache.pop(stale_key, None)
                    _recommendation_locks.pop(stale_key, None)
        return [track for track in pool if track["videoId"] not in excluded][:SEARCH_LIMIT]


def _build_recommendation_pool(
    seed_tracks: list[tuple[str, str]],
    fallback_seeds: list[str],
) -> list[dict[str, Any]]:
    buckets: list[list[dict[str, Any]]] = []
    seen_ids: set[str] = set()
    seen_recordings: set[str] = set()
    for seed_id, seed_name in seed_tracks:
        reason = f"Because you played {clean_display_text(seed_name)[:80]}"
        bucket: list[dict[str, Any]] = []
        try:
            mix = _ytmusic.get_watch_playlist(videoId=seed_id, limit=RECOMMENDATION_MIX_LIMIT)
            for entry in mix.get("tracks") or []:
                track = music_catalog_track(entry, reason, album_only=True)
                recording_key = track_recording_key(track) if track else ""
                if not track or track["videoId"] in seen_ids or recording_key in seen_recordings:
                    continue
                seen_ids.add(track["videoId"])
                seen_recordings.add(recording_key)
                bucket.append(track)
        except Exception as error:
            print(f"[luma-audio] recommendation mix unavailable: {error}")
        if bucket:
            buckets.append(bucket)

    if not buckets:
        for seed in fallback_seeds:
            clean_seed = clean_display_text(seed)[:80]
            tracks_for_seed = search_music(
                f"{clean_seed} songs",
                limit=8,
                excluded=set(),
                reason=f"Because you listen to {clean_seed}",
            )
            fresh_tracks = []
            for track in tracks_for_seed:
                recording_key = track_recording_key(track)
                if track["videoId"] in seen_ids or recording_key in seen_recordings:
                    continue
                seen_ids.add(track["videoId"])
                seen_recordings.add(recording_key)
                fresh_tracks.append(track)
            if fresh_tracks:
                buckets.append(fresh_tracks)

    recommendations: list[dict[str, Any]] = []
    artist_counts: dict[str, int] = {}
    while buckets and len(recommendations) < RECOMMENDATION_POOL_LIMIT:
        next_round: list[list[dict[str, Any]]] = []
        for bucket in buckets:
            while bucket:
                candidate = bucket.pop(0)
                artist_key = normalized_text(candidate["artist"])
                if artist_counts.get(artist_key, 0) >= 3:
                    continue
                recommendations.append(candidate)
                artist_counts[artist_key] = artist_counts.get(artist_key, 0) + 1
                break
            if bucket:
                next_round.append(bucket)
            if len(recommendations) >= RECOMMENDATION_POOL_LIMIT:
                break
        buckets = next_round
    return recommendations[:RECOMMENDATION_POOL_LIMIT]


def resolve_audio(video_id: str, fallback_attempted: frozenset[str] = frozenset()) -> dict[str, Any]:
    now = time.time()
    with _cache_lock:
        alias = _canonical_audio_aliases.get(video_id)
        if alias and now - alias[0] >= 24 * 60 * 60:
            _canonical_audio_aliases.pop(video_id, None)
            alias = None
        cached = _cache.get(video_id)
        fallback_future = _search_audio_fallback_inflight.get(video_id)

    canonical_id = alias[1] if alias else ""
    if canonical_id and canonical_id != video_id and canonical_id not in fallback_attempted:
        try:
            canonical_audio = resolve_audio(canonical_id, fallback_attempted | {video_id})
            aliased_audio = {
                **canonical_audio,
                "_sourceVideoId": str(canonical_audio.get("_sourceVideoId") or canonical_id),
                "_canonicalVideoId": canonical_id,
            }
            with _cache_lock:
                _cache[video_id] = (time.time(), aliased_audio)
            print(f"[luma-audio] canonical album audio {video_id} -> {canonical_id}")
            return aliased_audio
        except Exception as error:
            print(f"[luma-audio] canonical album audio unavailable for {video_id}: {error}")

    if cached and now - cached[0] < RESOLVE_TTL_SECONDS:
        return cached[1]

    if fallback_future:
        try:
            warmed_audio = fallback_future.result(timeout=25)
        except Exception:
            warmed_audio = None
        if warmed_audio:
            with _cache_lock:
                _cache[video_id] = (time.time(), warmed_audio)
            return warmed_audio

    with resolve_lock(video_id):
        with _cache_lock:
            cached = _cache.get(video_id)
            if cached and now - cached[0] < RESOLVE_TTL_SECONDS:
                return cached[1]

        watch_url = f"https://www.youtube.com/watch?v={video_id}"
        try:
            with yt_dlp.YoutubeDL(ydl_options(format="bestaudio/best")) as ydl:
                info = ydl.extract_info(watch_url, download=False)

            formats = [
                item
                for item in info.get("formats") or []
                if item.get("url")
                and item.get("acodec") not in (None, "none")
                and item.get("vcodec") in (None, "none")
            ]
            if not formats and info.get("url"):
                formats = [info]
            if not formats:
                raise RuntimeError("No playable audio format was found")

            selected = max(
                formats,
                key=lambda item: (
                    float(item.get("abr") or 0),
                    float(item.get("tbr") or 0),
                ),
            )
            resolved = {
                "url": selected["url"],
                "headers": selected.get("http_headers") or info.get("http_headers") or {},
                "contentType": selected.get("mime_type")
                or ("audio/mp4" if selected.get("ext") == "m4a" else "audio/webm"),
            }
        except Exception:
            resolved = resolve_search_album_audio_fallback(video_id, fallback_attempted | {video_id})
            if not resolved:
                resolved = resolve_album_track_audio_fallback(video_id, fallback_attempted | {video_id})
            if not resolved:
                raise

        resolved_url = urllib.parse.urlparse(str(resolved["url"]))
        if resolved_url.scheme not in {"http", "https"} or not resolved_url.hostname:
            raise RuntimeError("The audio source returned an invalid URL")
        with _cache_lock:
            _cache[video_id] = (time.time(), resolved)
            if len(_cache) > MAX_CACHE_ITEMS:
                oldest = min(_cache, key=lambda key: _cache[key][0])
                _cache.pop(oldest, None)
        return resolved


def register_search_audio_fallbacks(
    tracks: list[dict[str, Any]],
    albums: list[dict[str, Any]],
    query: str,
) -> None:
    """Remember exact album matches so a blocked search ID can use its catalog audio track."""
    query_key = compact_text(query)
    if not query_key:
        return

    now = time.time()
    for track in tracks:
        track_title = compact_text(str(track.get("title") or ""))
        track_artist = str(track.get("artist") or "")
        if not track_title or track_title not in query_key:
            continue

        album_ids: list[str] = []
        direct_album_id = str(track.get("albumId") or "")
        if direct_album_id:
            album_ids.append(direct_album_id)
        for album in albums:
            album_id = str(album.get("id") or "")
            if (
                album_id
                and compact_text(str(album.get("title") or "")) == track_title
                and artist_credit_matches(track_artist, str(album.get("artist") or ""))
                and album_id not in album_ids
            ):
                album_ids.append(album_id)

        if not album_ids:
            continue
        with _cache_lock:
            _search_audio_fallbacks[str(track.get("videoId") or "")] = (
                now,
                {
                    "title": str(track.get("title") or ""),
                    "artist": track_artist,
                    "durationSeconds": duration_seconds(track.get("durationSeconds")),
                },
                album_ids[:4],
            )
            video_id = str(track.get("videoId") or "")
            if video_id and video_id not in _search_audio_fallback_inflight:
                _search_audio_fallback_inflight[video_id] = _audio_fallback_executor.submit(
                    warm_search_album_audio_fallback,
                    video_id,
                )
            if len(_search_audio_fallbacks) > MAX_CACHE_ITEMS:
                oldest = min(_search_audio_fallbacks, key=lambda key: _search_audio_fallbacks[key][0])
                _search_audio_fallbacks.pop(oldest, None)


def register_album_track_audio_fallback(track: dict[str, Any]) -> None:
    video_id = str(track.get("videoId") or "")
    title = str(track.get("title") or "").strip()
    artist = str(track.get("artist") or "").strip()
    if not VIDEO_ID.fullmatch(video_id) or not title or not artist:
        return
    metadata = {
        "title": title,
        "artist": artist,
        "durationSeconds": duration_seconds(track.get("durationSeconds")),
        "albumId": str(track.get("albumId") or ""),
        "album": str(track.get("album") or ""),
    }
    with _cache_lock:
        _album_track_audio_fallbacks[video_id] = (time.time(), metadata)
        if len(_album_track_audio_fallbacks) > MAX_CACHE_ITEMS:
            oldest = min(_album_track_audio_fallbacks, key=lambda key: _album_track_audio_fallbacks[key][0])
            _album_track_audio_fallbacks.pop(oldest, None)


def album_track_audio_fallback_candidates(video_id: str, excluded: frozenset[str] = frozenset()) -> list[str]:
    with _cache_lock:
        fallback = _album_track_audio_fallbacks.get(video_id)
    if not fallback or time.time() - fallback[0] > SEARCH_CACHE_SECONDS:
        return []

    _, expected = fallback
    title = str(expected.get("title") or "")
    artist = str(expected.get("artist") or "")
    expected_title = compact_text(title)
    expected_album_id = str(expected.get("albumId") or "")
    expected_album = compact_text(str(expected.get("album") or ""))
    expected_duration = duration_seconds(expected.get("durationSeconds"))
    if not expected_title or not artist:
        return []

    try:
        entries = _ytmusic.search(f"{title} {artist}", filter="songs", limit=30)
    except Exception as error:
        print(f"[luma-audio] alternate recording lookup unavailable for {title!r}: {error}")
        return []

    matching: list[tuple[tuple[int, int, int, int], str]] = []
    for position, entry in enumerate(entries):
        if not isinstance(entry, dict) or entry.get("videoType") != "MUSIC_VIDEO_TYPE_ATV":
            continue
        candidate = music_catalog_track(entry)
        if not candidate or compact_text(candidate["title"]) != expected_title:
            continue
        if not artist_credit_matches(artist, candidate["artist"]):
            continue
        candidate_id = str(candidate.get("videoId") or "")
        if not VIDEO_ID.fullmatch(candidate_id) or candidate_id == video_id or candidate_id in excluded:
            continue
        candidate_duration = duration_seconds(candidate.get("durationSeconds"))
        distance = abs(candidate_duration - expected_duration) if candidate_duration and expected_duration else 0
        same_album_id = bool(expected_album_id and candidate.get("albumId") == expected_album_id)
        same_album_title = bool(expected_album and compact_text(candidate.get("album") or "") == expected_album)
        if expected_duration and candidate_duration and distance > 5:
            continue
        if not same_album_id and not same_album_title and (not expected_duration or not candidate_duration or distance > 3):
            continue
        matching.append((
            (0 if same_album_id else 1 if same_album_title else 2, distance, -catalog_view_count(entry.get("views")), position),
            candidate_id,
        ))

    matching.sort(key=lambda item: item[0])
    return [candidate_id for _, candidate_id in matching]


def resolve_album_track_audio_fallback(video_id: str, excluded: frozenset[str] = frozenset()) -> dict[str, Any] | None:
    attempted = excluded | {video_id}
    candidates = album_track_audio_fallback_candidates(video_id, attempted)[:3]
    for candidate_id in dict.fromkeys(candidates):
        try:
            resolved = resolve_audio(candidate_id, attempted)
            print(f"[luma-audio] using exact album fallback for {video_id} -> {candidate_id}")
            return {**resolved, "_sourceVideoId": str(resolved.get("_sourceVideoId") or candidate_id)}
        except Exception as error:
            print(f"[luma-audio] alternate album recording unavailable for {candidate_id}: {error}")
    return None


def resolve_search_album_audio_fallback(video_id: str, excluded: frozenset[str] = frozenset()) -> dict[str, Any] | None:
    """Resolve the matching album audio entry when YouTube blocks a search result ID."""
    with _cache_lock:
        fallback = _search_audio_fallbacks.get(video_id)
    if not fallback or time.time() - fallback[0] > SEARCH_CACHE_SECONDS:
        return None

    _, expected, album_ids = fallback
    expected_title = compact_text(str(expected.get("title") or ""))
    expected_artist = str(expected.get("artist") or "")
    expected_duration = duration_seconds(expected.get("durationSeconds"))
    for album_id in album_ids:
        try:
            album = album_release(album_id)
        except Exception as error:
            print(f"[luma-audio] album audio fallback unavailable for {album_id!r}: {error}")
            continue

        candidates = []
        for track in album.get("tracks") or []:
            if compact_text(str(track.get("title") or "")) != expected_title:
                continue
            if not artist_credit_matches(expected_artist, str(track.get("artist") or "")):
                continue
            candidate_id = str(track.get("videoId") or "")
            if not VIDEO_ID.fullmatch(candidate_id) or candidate_id == video_id or candidate_id in excluded:
                continue
            candidate_duration = duration_seconds(track.get("durationSeconds"))
            if expected_duration and candidate_duration and abs(expected_duration - candidate_duration) > 5:
                continue
            candidates.append(track)

        for candidate in candidates:
            candidate_id = str(candidate["videoId"])
            try:
                resolved = resolve_audio(candidate_id, excluded | {video_id})
            except Exception as error:
                print(f"[luma-audio] album audio candidate unavailable for {candidate_id}: {error}")
                continue
            print(f"[luma-audio] using album audio fallback for {video_id} -> {candidate_id}")
            return {**resolved, "_sourceVideoId": str(resolved.get("_sourceVideoId") or candidate_id)}
    return None


def warm_search_album_audio_fallback(video_id: str) -> dict[str, Any] | None:
    """Resolve exact album audio in the background while search results are shown."""
    try:
        resolved = resolve_search_album_audio_fallback(video_id)
        if resolved:
            with _cache_lock:
                _cache[video_id] = (time.time(), resolved)
        return resolved
    finally:
        with _cache_lock:
            _search_audio_fallback_inflight.pop(video_id, None)


def probe_audio_source(resolved: dict[str, Any]) -> bool:
    try:
        headers = {
            str(key): str(value)
            for key, value in resolved["headers"].items()
            if key.lower() not in {"host", "content-length", "connection", "range"}
        }
        headers["Range"] = "bytes=0-1023"
        request = urllib.request.Request(resolved["url"], headers=headers)
        with urllib.request.urlopen(request, timeout=8) as response:
            status = response.getcode()
            chunk = response.read(1024)
            return status in {200, 206} and bool(chunk)
    except (OSError, RuntimeError, urllib.error.URLError, urllib.error.HTTPError):
        return False


def audio_source_is_playable(video_id: str, fallback_attempted: frozenset[str] = frozenset()) -> bool:
    """Resolve and probe the selected track, trying an exact album audio match if blocked."""
    try:
        resolved = resolve_audio(video_id, fallback_attempted)
        if probe_audio_source(resolved):
            return True
        source_video_id = str(resolved.get("_sourceVideoId") or video_id)
        attempted = fallback_attempted | {video_id, source_video_id}
        with _cache_lock:
            _cache.pop(video_id, None)
        candidates = album_track_audio_fallback_candidates(video_id, attempted)[:3]
        for candidate_id in dict.fromkeys(candidates):
            try:
                candidate = resolve_audio(candidate_id, attempted)
            except Exception as error:
                print(f"[luma-audio] alternate recording could not be prepared for {candidate_id}: {error}")
                attempted = attempted | {candidate_id}
                continue
            if probe_audio_source(candidate):
                playable = {**candidate, "_sourceVideoId": str(candidate.get("_sourceVideoId") or candidate_id)}
                with _cache_lock:
                    _cache[video_id] = (time.time(), playable)
                print(f"[luma-audio] selected playable same-track fallback for {video_id} -> {candidate_id}")
                return True
            attempted = attempted | {candidate_id, str(candidate.get("_sourceVideoId") or candidate_id)}
            with _cache_lock:
                _cache.pop(candidate_id, None)
        return False
    except Exception:
        with _cache_lock:
            _cache.pop(video_id, None)
        return False


def fetch_lrclib_lyrics(title: str, artist: str, duration: int) -> dict[str, Any] | None:
    if not title or not artist:
        return None
    params = urllib.parse.urlencode({"track_name": title[:120], "artist_name": artist[:120]})
    request = urllib.request.Request(
        f"https://lrclib.net/api/search?{params}",
        headers={"User-Agent": "Luma/0.1 (local music player)"},
    )
    try:
        with urllib.request.urlopen(request, timeout=12) as response:
            records = json.loads(response.read().decode("utf-8"))
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError):
        return None
    if not isinstance(records, list) or not records:
        return None

    def record_score(record: dict[str, Any]) -> tuple[int, float]:
        exact = int(str(record.get("trackName") or "").casefold() == title.casefold())
        exact += int(str(record.get("artistName") or "").casefold() == artist.casefold())
        record_duration = float(record.get("duration") or 0)
        distance = abs(record_duration - duration) if duration and record_duration else 9999
        return exact, -distance

    best = max((record for record in records if isinstance(record, dict)), key=record_score, default=None)
    if not best:
        return None

    lines: list[dict[str, Any]] = []
    synced = str(best.get("syncedLyrics") or "")
    for raw_line in synced.splitlines():
        match = re.match(r"\[(\d{1,2}):(\d{2}(?:\.\d{1,3})?)\]\s*(.*)", raw_line)
        if not match:
            continue
        text = original_lyric_text(match.group(3))
        if not text:
            continue
        lines.append({
            "start": round(int(match.group(1)) * 60 + float(match.group(2)), 2),
            "duration": 0,
            "text": text,
        })
    if not lines:
        plain = str(best.get("plainLyrics") or "")
        lines = [
            {"start": None, "duration": 0, "text": original_lyric_text(line)}
            for line in plain.splitlines()
            if original_lyric_text(line)
        ]
    if not lines:
        return None
    return {"lines": lines[:400], "language": "", "source": "lrclib"}


def original_lyric_text(text: str) -> str:
    """Remove inline translated text used by some LRCLIB entries (original^translation)."""
    original, separator, translated = text.partition("^")
    if separator and original.strip() and translated.strip():
        return original.strip()
    return text.strip()


def fetch_lyrics(video_id: str, title: str = "", artist: str = "", duration: int = 0) -> dict[str, Any]:
    now = time.time()
    with _cache_lock:
        cached = _lyrics_cache.get(video_id)
        if cached and now - cached[0] < RESOLVE_TTL_SECONDS:
            return cached[1]

    lrclib_result = fetch_lrclib_lyrics(title, artist, duration)
    if lrclib_result:
        with _cache_lock:
            _lyrics_cache[video_id] = (time.time(), lrclib_result)
        return lrclib_result

    watch_url = f"https://www.youtube.com/watch?v={video_id}"
    with yt_dlp.YoutubeDL(ydl_options()) as ydl:
        info = ydl.extract_info(watch_url, download=False)

    captions = info.get("subtitles") or {}
    source = "official"
    if not captions:
        captions = info.get("automatic_captions") or {}
        source = "automatic"

    language = next(
        (code for code in ("es", "es-419", "en", "en-orig") if code in captions),
        next(iter(captions), ""),
    )
    formats = captions.get(language) or []
    subtitle = next((item for item in formats if item.get("ext") == "json3"), None)
    if not subtitle or not subtitle.get("url"):
        result = {"lines": [], "language": language, "source": source}
    else:
        request = urllib.request.Request(
            str(subtitle["url"]),
            headers={"User-Agent": "Mozilla/5.0"},
        )
        with urllib.request.urlopen(request, timeout=20) as response:
            payload = json.loads(response.read().decode("utf-8"))

        lines: list[dict[str, Any]] = []
        last_text = ""
        for event in payload.get("events") or []:
            text = "".join(str(segment.get("utf8") or "") for segment in event.get("segs") or [])
            text = re.sub(r"\s+", " ", text).strip()
            if not text or text == last_text or text.casefold() in {"[music]", "[música]", "♪"}:
                continue
            last_text = text
            lines.append({
                "start": round(float(event.get("tStartMs") or 0) / 1000, 2),
                "duration": round(float(event.get("dDurationMs") or 0) / 1000, 2),
                "text": text,
            })
        result = {"lines": lines[:400], "language": language, "source": source}

    with _cache_lock:
        _lyrics_cache[video_id] = (time.time(), result)
    return result


def request_allowed(client: str, scope: str = "default", limit: int = MAX_REQUESTS_PER_MINUTE) -> bool:
    now = time.time()
    bucket = f"{client}:{scope}"
    with _rate_lock:
        recent = [stamp for stamp in _rate_hits.get(bucket, []) if now - stamp < 60]
        if len(recent) >= limit:
            _rate_hits[bucket] = recent
            return False
        recent.append(now)
        _rate_hits[bucket] = recent
        return True


REPORT_ROLES = {"owner", "admin", "ticket_manager"}
REPORT_MANAGEMENT_ROLES = {"owner", "admin", "ticket_manager"}
MAINTENANCE_ROLES = {"owner", "admin"}


def configured_report_emails(variable: str) -> list[str]:
    emails: list[str] = []
    for item in os.environ.get(variable, "").split(","):
        email = item.strip().casefold()
        if re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+", email) and email not in emails:
            emails.append(email)
    return emails


def read_report_access_state() -> dict[str, Any]:
    value: Any = {}
    if DATABASE_URL:
        ensure_database_profile_store()
        import psycopg

        with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
            row = connection.execute(
                "SELECT setting_value FROM luma_system_settings WHERE setting_key = 'report_access'"
            ).fetchone()
        value = row[0] if row else {}
    else:
        try:
            value = json.loads(PROFILE_PATH.with_name("luma-report-access.local.json").read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            value = {}
    if not isinstance(value, dict) or not isinstance(value.get("roles", {}), dict):
        return {"roles": {}}
    roles: dict[str, str | None] = {}
    for email, role in value.get("roles", {}).items():
        normalized = str(email).strip().casefold()
        if re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+", normalized) and (role is None or role == "admin" or role == "ticket_manager"):
            roles[normalized] = role
    return {"roles": roles}


def write_report_access_state(state: dict[str, Any]) -> None:
    serialized = json.dumps({"roles": state.get("roles", {})}, ensure_ascii=False)
    with _maintenance_lock:
        if DATABASE_URL:
            ensure_database_profile_store()
            import psycopg

            with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
                connection.execute(
                    """INSERT INTO luma_system_settings (setting_key, setting_value, updated_at)
                       VALUES ('report_access', %s::jsonb, now())
                       ON CONFLICT (setting_key) DO UPDATE
                       SET setting_value = EXCLUDED.setting_value, updated_at = now()""",
                    (serialized,),
                )
                connection.commit()
        else:
            access_path = PROFILE_PATH.with_name("luma-report-access.local.json")
            access_path.parent.mkdir(parents=True, exist_ok=True)
            temp_path = access_path.with_suffix(access_path.suffix + ".tmp")
            temp_path.write_text(serialized, encoding="utf-8")
            temp_path.replace(access_path)


def configured_report_owners() -> list[str]:
    owners = configured_report_emails("LUMA_OWNER_EMAILS")
    # Keep existing installations manageable: the first legacy maintainer becomes
    # the bootstrap owner until LUMA_OWNER_EMAILS is configured explicitly.
    if not owners:
        owners = configured_report_emails("LUMA_REPORT_ADMIN_EMAILS")[:1]
    return owners


def report_role_for_email(email: Any) -> str:
    normalized = str(email or "").strip().casefold()
    if not normalized:
        return ""
    if normalized in configured_report_owners():
        return "owner"
    state = read_report_access_state()
    if normalized in state["roles"]:
        return str(state["roles"][normalized] or "")
    if normalized in configured_report_emails("LUMA_REPORT_ADMIN_EMAILS"):
        return "admin"
    return ""


def report_access_for_cookie(cookie_header: Any) -> tuple[str, str]:
    google_sub = google_session_sub(cookie_header)
    identity = google_identity_for_sub(google_sub) if google_sub else None
    email = str((identity or {}).get("email") or "").strip().casefold()
    return email, report_role_for_email(email)


def report_admin_email(cookie_header: Any) -> str:
    """Return the signed-in address when it has ticket inbox access."""
    email, role = report_access_for_cookie(cookie_header)
    return email if role in REPORT_MANAGEMENT_ROLES else ""


def report_access_entries() -> list[dict[str, str]]:
    state = read_report_access_state()
    entries: dict[str, dict[str, str]] = {}
    legacy = configured_report_emails("LUMA_REPORT_ADMIN_EMAILS")
    owners = set(configured_report_owners())
    for email in legacy:
        if email not in owners and email not in state["roles"]:
            entries[email] = {"email": email, "role": "admin", "source": "environment"}
    for email, role in state["roles"].items():
        if role:
            entries[email] = {"email": email, "role": role, "source": "database"}
        else:
            entries.pop(email, None)
    for email in owners:
        entries[email] = {"email": email, "role": "owner", "source": "environment"}
    priority = {"owner": 0, "admin": 1, "ticket_manager": 2}
    return sorted(entries.values(), key=lambda item: (priority.get(item["role"], 9), item["email"]))


def read_maintenance_state() -> dict[str, Any]:
    value: Any = {}
    if DATABASE_URL:
        ensure_database_profile_store()
        import psycopg

        with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
            row = connection.execute(
                "SELECT setting_value FROM luma_system_settings WHERE setting_key = 'maintenance'"
            ).fetchone()
        value = row[0] if row else {}
    else:
        try:
            value = json.loads(MAINTENANCE_PATH.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            value = {}
    if not isinstance(value, dict):
        value = {}
    raw_history = value.get("history")
    history = []
    if isinstance(raw_history, list):
        for entry in raw_history[-40:]:
            if not isinstance(entry, dict) or not str(entry.get("updatedAt") or ""):
                continue
            history.append({
                "id": str(entry.get("id") or f"{entry.get('updatedAt')}:{'active' if entry.get('enabled') is True else 'complete'}"),
                "enabled": entry.get("enabled") is True,
                "message": str(entry.get("message") or "Luma is being updated. Please wait before starting another online track.")[:180],
                "updatedAt": str(entry.get("updatedAt") or ""),
            })
    return {
        "enabled": value.get("enabled") is True,
        "message": str(value.get("message") or "Luma is being updated. Please wait before starting another online track.")[:180],
        "updatedAt": str(value.get("updatedAt") or ""),
        "history": history,
    }


def write_maintenance_state(enabled: bool, message: Any) -> dict[str, Any]:
    with _maintenance_lock:
        previous = read_maintenance_state()
        updated_at = datetime.now(timezone.utc).isoformat()
        state = {
            "enabled": bool(enabled),
            "message": str(message or "Luma is being updated. Please wait before starting another online track.").strip()[:180],
            "updatedAt": updated_at,
            "history": [
                *previous.get("history", []),
                {
                    "id": f"{updated_at}:{'active' if enabled else 'complete'}",
                    "enabled": bool(enabled),
                    "message": str(message or "Luma is being updated. Please wait before starting another online track.").strip()[:180],
                    "updatedAt": updated_at,
                },
            ][-40:],
        }
        if DATABASE_URL:
            ensure_database_profile_store()
            import psycopg

            with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
                connection.execute(
                    """INSERT INTO luma_system_settings (setting_key, setting_value, updated_at)
                       VALUES ('maintenance', %s::jsonb, now())
                       ON CONFLICT (setting_key) DO UPDATE
                       SET setting_value = EXCLUDED.setting_value, updated_at = now()""",
                    (json.dumps(state, ensure_ascii=False),),
                )
                connection.commit()
        else:
            MAINTENANCE_PATH.parent.mkdir(parents=True, exist_ok=True)
            temp_path = MAINTENANCE_PATH.with_suffix(MAINTENANCE_PATH.suffix + ".tmp")
            temp_path.write_text(json.dumps(state, ensure_ascii=False), encoding="utf-8")
            temp_path.replace(MAINTENANCE_PATH)
    return state


def report_submission_allowed(client_key: str, limit: int = 5) -> bool:
    now = time.time()
    with _rate_lock:
        recent = [stamp for stamp in _report_rate_hits.get(client_key, []) if now - stamp < 3600]
        if len(recent) >= limit:
            _report_rate_hits[client_key] = recent
            return False
        recent.append(now)
        _report_rate_hits[client_key] = recent
        return True


def verified_report_submitter(handler: Any, requested_profile_id: Any) -> tuple[str, str]:
    try:
        profile_id = canonical_listener_id(requested_profile_id)
    except ValueError:
        return "", "Listener"
    registration_ip = handler.headers.get("X-Luma-Client-IP") or handler.client_address[0]
    device_id = handler.headers.get("X-Luma-Device-ID") or ""
    google_sub = google_session_sub(handler.headers.get("Cookie"))
    if not (
        listener_profile_owned_by_device(profile_id, registration_ip, device_id)
        or listener_profile_owned_by_google(profile_id, google_sub)
    ):
        return "", "Listener"
    for profile in read_listener_profiles(registration_ip, device_id, google_sub):
        if profile.get("id") == profile_id:
            return profile_id, str(profile.get("name") or "Listener")[:60]
    return profile_id, "Listener"


def report_with_private_submitter_avatar(report: dict[str, Any]) -> dict[str, Any]:
    """Attach a reporter photo only to maintainer-authorized ticket responses."""
    profile_id = str(report.get("submitterProfileId") or "")
    profile = read_profile(profile_id) if profile_id else {}
    try:
        avatar = clean_public_image(profile.get("profileAvatar") or "")
    except ValueError:
        avatar = ""
    return {**report, "submitterAvatarUrl": avatar}


class LumaHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def handle_one_request(self) -> None:
        self.request_started = time.perf_counter()
        super().handle_one_request()

    def log_message(self, fmt: str, *args: Any) -> None:
        elapsed_ms = (time.perf_counter() - getattr(self, "request_started", time.perf_counter())) * 1000
        print(f"[luma-audio] {self.address_string()} {fmt % args} ({elapsed_ms:.0f}ms)", flush=True)

    def client_rate_key(self) -> str:
        device_id = self.headers.get("X-Luma-Device-ID")
        if device_id:
            try:
                return f"device:{canonical_registration_device_id(device_id)}"
            except ValueError:
                pass
        forwarded_ip = self.headers.get("X-Luma-Client-IP")
        if forwarded_ip:
            try:
                return canonical_registration_ip(forwarded_ip) or self.client_address[0]
            except ValueError:
                pass
        return self.client_address[0]

    def cors_headers(self) -> None:
        origin = self.headers.get("Origin")
        if origin and origin_allowed(origin):
            self.send_header("Access-Control-Allow-Origin", origin)
            self.send_header("Vary", "Origin")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, DELETE, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Range, Content-Type, X-Luma-Device-ID")
        self.send_header(
            "Access-Control-Expose-Headers",
            "Accept-Ranges, Content-Length, Content-Range, Content-Type",
        )
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")

    def send_json(self, status: int, payload: dict[str, Any], extra_headers: dict[str, str] | None = None) -> None:
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.cors_headers()
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        for name, value in (extra_headers or {}).items():
            self.send_header(name, value)
        if self.close_connection:
            self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)

    def do_OPTIONS(self) -> None:
        self.send_response(204)
        self.cors_headers()
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_POST(self) -> None:
        parsed = urllib.parse.urlparse(self.path)
        try:
            content_length = int(self.headers.get("Content-Length") or "0")
        except ValueError:
            content_length = 0
        max_request_bytes = (
            REPORT_MAX_REQUEST_BYTES
            if parsed.path in {"/reports", "/reports/admin", "/reports/updates/read"}
            else 16 * 1024 if parsed.path == "/playlists/import"
            else PROFILE_MAX_BYTES
        )
        if content_length <= 0 or content_length > max_request_bytes:
            self.close_connection = True
            self.send_json(413, {"error": "The request is too large."})
            return
        body = self.rfile.read(content_length)
        if len(body) != content_length:
            self.close_connection = True
            self.send_json(400, {"error": "Incomplete profile data."})
            return

        origin = self.headers.get("Origin")
        if not origin_allowed(origin):
            self.send_json(403, {"error": "Origin not allowed."})
            return
        if parsed.path not in {"/auth/google", "/profile", "/profiles", "/public-playlists", "/playlists/import", "/recommend", "/reports", "/reports/admin", "/reports/updates/read", "/system/maintenance"}:
            self.send_json(404, {"error": "Not found."})
            return
        query = urllib.parse.parse_qs(parsed.query)
        profile_id = (query.get("profile") or [PROFILE_ID])[0]
        rate_scope = f"POST:{parsed.path}"
        rate_limit = (
            PROFILE_MAX_REQUESTS_PER_MINUTE if parsed.path == "/profile"
            else GOOGLE_AUTH_MAX_REQUESTS_PER_MINUTE if parsed.path == "/auth/google"
            else PLAYLIST_IMPORT_MAX_REQUESTS_PER_MINUTE if parsed.path == "/playlists/import"
            else 30 if parsed.path == "/reports/admin"
            else MAX_REQUESTS_PER_MINUTE
        )
        if not request_allowed(self.client_rate_key(), rate_scope, rate_limit):
            self.send_json(429, {"error": "Too many requests. Try again shortly."})
            return
        if parsed.path == "/reports":
            forwarded_ip = self.headers.get("X-Luma-Client-IP") or self.client_address[0]
            try:
                ip_key = f"ip:{canonical_registration_ip(forwarded_ip) or self.client_address[0]}"
            except ValueError:
                ip_key = f"ip:{self.client_address[0]}"
            if not report_submission_allowed(self.client_rate_key(), 5) or not report_submission_allowed(ip_key, 20):
                self.send_json(429, {"error": "You have sent several reports recently. Try again later."})
                return
        try:
            payload = json.loads(body.decode("utf-8"))
            if not isinstance(payload, dict):
                raise ValueError("Profile must be an object")
            if parsed.path == "/playlists/import":
                source_url = str(payload.get("url") or "").strip()
                access_token = str(payload.get("spotifyAccessToken") or "").strip()
                if not source_url or len(source_url) > 2048 or len(access_token) > 8192:
                    self.send_json(400, {"error": "Enter a valid playlist link."})
                    return
                result = import_external_playlist(
                    source_url=source_url,
                    access_token=access_token,
                    ytmusic=_ytmusic,
                    catalog_track=lambda entry: music_catalog_track(entry),
                    spotify_match=match_spotify_catalog_track,
                )
                self.send_json(200, result)
                return
            if parsed.path == "/recommend":
                raw_artists = payload.get("seedArtists")
                seed_artists = [
                    clean_display_text(value)[:160]
                    for value in raw_artists
                    if isinstance(value, str) and clean_display_text(value)
                ][:5] if isinstance(raw_artists, list) else []
                raw_seed_ids = payload.get("seedIds")
                seed_ids = [
                    value for value in raw_seed_ids
                    if isinstance(value, str) and VIDEO_ID.fullmatch(value)
                ][:5] if isinstance(raw_seed_ids, list) else []
                seed_tracks = list(zip(seed_ids, seed_artists))
                if not seed_artists:
                    seed_artists = ["The Weeknd", "Dua Lipa", "Bad Bunny"]
                raw_excluded = payload.get("exclude")
                excluded = {
                    value for value in raw_excluded
                    if isinstance(value, str) and VIDEO_ID.fullmatch(value)
                } if isinstance(raw_excluded, list) else set()
                self.send_json(200, {"tracks": recommend_music(seed_tracks, seed_artists, excluded)})
                return
            if parsed.path == "/system/maintenance":
                actor_email, actor_role = report_access_for_cookie(self.headers.get("Cookie"))
                if actor_role not in MAINTENANCE_ROLES:
                    self.send_json(403, {"error": "Maintenance settings are restricted to Luma maintainers."})
                    return
                state = write_maintenance_state(payload.get("enabled") is True, payload.get("message"))
                self.send_json(200, {"ok": True, "maintenance": state})
                return
            if parsed.path == "/reports":
                submission = normalize_submission(payload)
                submitter_id, submitter_name = verified_report_submitter(self, payload.get("profileId"))
                report = _report_store.create(
                    submission,
                    submitter_id,
                    submitter_name,
                    DATABASE_URL,
                    ensure_database_profile_store,
                )
                self.send_json(201, {"ok": True, "report": report})
                return
            if parsed.path == "/reports/updates/read":
                submitter_id, _ = verified_report_submitter(self, payload.get("profileId"))
                if not submitter_id:
                    self.send_json(403, {"error": "This listener profile is not available on this device or Google account."})
                    return
                raw_event_ids = payload.get("eventIds")
                event_ids = [str(value) for value in raw_event_ids if isinstance(value, str)] if isinstance(raw_event_ids, list) else []
                _report_store.mark_updates_read(submitter_id, event_ids, DATABASE_URL, ensure_database_profile_store)
                self.send_json(200, {"ok": True})
                return
            if parsed.path == "/reports/admin":
                admin_email, actor_role = report_access_for_cookie(self.headers.get("Cookie"))
                if actor_role not in REPORT_MANAGEMENT_ROLES:
                    self.send_json(403, {"error": "Report inbox access is not enabled for this account."})
                    return
                action = str(payload.get("action") or "")
                report_id = str(payload.get("id") or "")
                if action == "assignee_list":
                    self.send_json(200, {"members": report_access_entries()})
                    return
                if action == "access_list":
                    if actor_role != "owner":
                        self.send_json(403, {"error": "Only a Luma owner can manage team access."})
                        return
                    self.send_json(200, {"members": report_access_entries()})
                    return
                if action in {"access_set", "access_remove"}:
                    if actor_role != "owner":
                        self.send_json(403, {"error": "Only a Luma owner can manage team access."})
                        return
                    target_email = str(payload.get("email") or "").strip().casefold()
                    if not re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+", target_email):
                        self.send_json(400, {"error": "Enter a valid Google account email."})
                        return
                    if target_email in configured_report_owners():
                        self.send_json(400, {"error": "The configured owner role cannot be changed here."})
                        return
                    state = read_report_access_state()
                    if action == "access_set":
                        role = str(payload.get("role") or "")
                        if role not in {"admin", "ticket_manager"}:
                            self.send_json(400, {"error": "Choose admin or ticket manager."})
                            return
                        state["roles"][target_email] = role
                    else:
                        # A null role overrides legacy env access so an owner can
                        # revoke a migrated maintainer without editing the .env.
                        if target_email in configured_report_emails("LUMA_REPORT_ADMIN_EMAILS"):
                            state["roles"][target_email] = None
                        else:
                            state["roles"].pop(target_email, None)
                    write_report_access_state(state)
                    self.send_json(200, {"ok": True, "members": report_access_entries()})
                    return
                if action == "assign":
                    if actor_role not in {"owner", "admin"}:
                        self.send_json(403, {"error": "Only an owner or admin can assign a ticket to another team member."})
                        return
                    target_email = str(payload.get("assignee") or "").strip().casefold()
                    if target_email and report_role_for_email(target_email) not in REPORT_MANAGEMENT_ROLES:
                        self.send_json(400, {"error": "Choose an active ticket manager or admin."})
                        return
                    report = _report_store.assign(report_id, target_email, admin_email, DATABASE_URL, ensure_database_profile_store)
                    if report:
                        self.send_json(200, {"ok": True, "report": report})
                    else:
                        self.send_json(404, {"error": "Ticket not found."})
                    return
                if action == "claim":
                    report = _report_store.claim(report_id, admin_email, DATABASE_URL, ensure_database_profile_store)
                elif action == "release":
                    report = _report_store.release(report_id, admin_email, DATABASE_URL, ensure_database_profile_store)
                elif action in {"update", "resolve"}:
                    report = _report_store.update(
                        report_id,
                        "resolved" if action == "resolve" else str(payload.get("status") or ""),
                        str(payload.get("adminNote") or ""),
                        admin_email,
                        DATABASE_URL,
                        ensure_database_profile_store,
                    )
                else:
                    self.send_json(400, {"error": "Invalid report action."})
                    return
                if not report:
                    self.send_json(404, {"error": "Report not found."})
                    return
                self.send_json(200, {"ok": True, "report": report_with_private_submitter_avatar(report)})
                return
            if parsed.path == "/auth/google":
                google_identity = verify_google_access_token(payload.get("accessToken"))
                if not google_identity:
                    raise GoogleIdentityVerificationError(401, "Google authorization is required.")
                registration_ip = self.headers.get("X-Luma-Client-IP")
                if not canonical_registration_ip(registration_ip):
                    raise GoogleIdentityVerificationError(400, "The registration IP could not be determined.")
                save_google_account(google_identity, registration_ip)
                session_token = create_google_session(google_identity["sub"])
                secure_cookie = "; Secure" if self.headers.get("X-Luma-Secure") == "1" else ""
                cookie = f"{GOOGLE_SESSION_COOKIE}={session_token}; Path=/; HttpOnly; SameSite=Lax; Max-Age={GOOGLE_SESSION_TTL_SECONDS}{secure_cookie}"
                self.send_json(200, {
                    "user": public_google_identity(google_identity),
                    "profileId": google_account_profile_id(google_identity["sub"]) or None,
                }, {"Set-Cookie": cookie})
                return
            if parsed.path == "/profiles":
                google_sub = google_session_sub(self.headers.get("Cookie"))
                google_identity = verify_google_access_token(payload.get("googleAccessToken"))
                requested_profile_id = canonical_listener_id(payload.get("id"))
                join_google_group = payload.get("joinGoogleGroup") is True
                if not google_identity and google_sub:
                    if join_google_group or listener_profile_owned_by_google(requested_profile_id, google_sub):
                        google_identity = google_identity_for_sub(google_sub)
                if join_google_group and not google_identity:
                    raise GoogleIdentityVerificationError(401, "Reconnect the Google account before adding this listener to its family.")
                saved = write_listener_profile(
                    payload.get("id"),
                    payload.get("displayName"),
                    payload.get("avatarId"),
                    self.headers.get("X-Luma-Client-IP") or self.client_address[0],
                    google_identity,
                    self.headers.get("X-Luma-Device-ID") or "",
                    join_google_group,
                    payload.get("profileAccent"),
                )
                self.send_json(201, {"ok": True, "profile": saved})
                return
            if parsed.path == "/public-playlists":
                google_sub = google_session_sub(self.headers.get("Cookie"))
                requested_profile_id = canonical_listener_id(profile_id)
                if not google_sub:
                    self.send_json(401, {"error": "Sign in with Google before publishing a community playlist.", "code": "google_sign_in_required"})
                    return
                if not listener_profile_owned_by_google(requested_profile_id, google_sub):
                    self.send_json(403, {"error": "Sync this listener profile with the signed-in Google account before publishing.", "code": "google_profile_sync_required"})
                    return
                action = str(payload.get("action") or "publish")
                if action == "unpublish":
                    if not delete_public_playlist(requested_profile_id, payload.get("playlistId")):
                        self.send_json(404, {"error": "Published playlist not found."})
                        return
                    self.send_json(200, {"ok": True, "published": False})
                    return
                if action != "publish":
                    self.send_json(400, {"error": "Invalid playlist action."})
                    return
                saved_profile = read_profile(requested_profile_id)
                published = write_public_playlist(requested_profile_id, payload.get("playlist"), saved_profile.get("profileName"))
                self.send_json(200, {"ok": True, "playlist": published, "published": True})
                return
            if profile_id != PROFILE_ID and not PROFILE_ID_PATTERN.fullmatch(profile_id):
                self.send_json(400, {"error": "Invalid listener profile."})
                return
            if profile_id != PROFILE_ID and not listener_profile_owned_by_device(
                profile_id,
                self.headers.get("X-Luma-Client-IP") or self.client_address[0],
                self.headers.get("X-Luma-Device-ID") or "",
            ) and not listener_profile_owned_by_google(profile_id, google_session_sub(self.headers.get("Cookie"))):
                self.send_json(404, {"error": "Listener profile not found on this device."})
                return
            write_profile(payload, profile_id)
            self.send_json(200, {"ok": True})
        except ListenerProfileDeviceConflict as error:
            self.send_json(409, {"error": str(error), "code": "profile_device_conflict"})
        except GoogleAccountProfileConflict as error:
            self.send_json(409, {"error": str(error), "code": "google_profile_exists", "profileId": error.profile_id})
        except ListenerProfileLimitError as error:
            self.send_json(409, {"error": str(error)})
        except GoogleIdentityVerificationError as error:
            self.send_json(error.status, {"error": str(error)})
        except ReportAlreadyClaimedError as error:
            self.send_json(409, {"error": str(error), "code": "report_claim_conflict"})
        except PlaylistImportError as error:
            self.send_json(error.status, {"error": str(error), "code": error.code})
        except (UnicodeDecodeError, json.JSONDecodeError, ValueError) as error:
            self.send_json(400, {"error": str(error) or "Invalid profile data."})
        except OSError:
            self.send_json(503, {"error": "The profile store is unavailable."})

    def do_DELETE(self) -> None:
        parsed = urllib.parse.urlparse(self.path)
        query = urllib.parse.parse_qs(parsed.query)
        profile_id = (query.get("id") or [""])[0]
        origin = self.headers.get("Origin")
        if not origin_allowed(origin):
            self.send_json(403, {"error": "Origin not allowed."})
            return
        if not request_allowed(self.client_rate_key(), "DELETE:/profiles"):
            self.send_json(429, {"error": "Too many requests. Try again shortly."})
            return
        if parsed.path != "/profiles":
            self.send_json(404, {"error": "Not found."})
            return
        try:
            if not profile_id:
                raise ValueError("A listener id is required.")
            deleted = delete_listener_profile(
                profile_id,
                self.headers.get("X-Luma-Client-IP") or self.client_address[0],
                self.headers.get("X-Luma-Device-ID") or "",
                google_session_sub(self.headers.get("Cookie")),
            )
            if not deleted:
                self.send_json(404, {"error": "Listener profile not found."})
                return
            self.send_json(200, {"ok": True})
        except ValueError as error:
            self.send_json(409, {"error": str(error)})
        except OSError:
            self.send_json(503, {"error": "The profile store is unavailable."})

    def do_GET(self) -> None:
        origin = self.headers.get("Origin")
        if not origin_allowed(origin):
            self.send_json(403, {"error": "Origin not allowed."})
            return
        if len(self.path) > 2048:
            self.send_json(414, {"error": "Request URL is too long."})
            return
        parsed = urllib.parse.urlparse(self.path)
        query = urllib.parse.parse_qs(parsed.query)
        if parsed.path != "/health":
            if parsed.path == "/profile":
                rate_scope = "GET:/profile"
                limit = PROFILE_MAX_REQUESTS_PER_MINUTE
            else:
                rate_scope = f"GET:{parsed.path}"
                limit = 60 if parsed.path == "/reports" or parsed.path.startswith("/reports/") else ARTWORK_MAX_REQUESTS_PER_MINUTE if parsed.path == "/artwork" else MAX_REQUESTS_PER_MINUTE
            if not request_allowed(self.client_rate_key(), rate_scope, limit):
                self.send_json(429, {"error": "Too many requests. Try again shortly."})
                return
        try:
            if parsed.path == "/health":
                self.send_json(200, {"ok": True, "service": "luma-yt-dlp"})
                return
            if parsed.path == "/system/status":
                self.send_json(200, {"maintenance": read_maintenance_state()})
                return
            if parsed.path == "/google-session":
                google_sub = google_session_sub(self.headers.get("Cookie"))
                identity = google_identity_for_sub(google_sub) if google_sub else None
                self.send_json(200, {
                    "authenticated": bool(identity),
                    "email": str((identity or {}).get("email") or "") or None,
                    "profileId": (google_account_profile_id(google_sub) or None) if identity else None,
                })
                return
            if parsed.path == "/reports/updates":
                submitter_id, _ = verified_report_submitter(self, (query.get("profile") or [""])[0])
                if not submitter_id:
                    self.send_json(403, {"error": "This listener profile is not available on this device or Google account."})
                    return
                try:
                    limit = int((query.get("limit") or ["20"])[0])
                except ValueError:
                    limit = 20
                self.send_json(200, _report_store.list_updates(submitter_id, limit, DATABASE_URL, ensure_database_profile_store))
                return
            if parsed.path == "/reports":
                admin, role = report_access_for_cookie(self.headers.get("Cookie"))
                if (query.get("mode") or [""])[0] == "access":
                    self.send_json(200, {
                        "isAdmin": role in REPORT_MANAGEMENT_ROLES,
                        "adminEmail": admin or None,
                        "role": role or None,
                        "canManageReports": role in REPORT_MANAGEMENT_ROLES,
                        "canManageMaintenance": role in MAINTENANCE_ROLES,
                        "canManageAccess": role == "owner",
                    })
                    return
                if role not in REPORT_MANAGEMENT_ROLES:
                    self.send_json(403, {"error": "Report inbox access is not enabled for this account."})
                    return
                report_id = (query.get("id") or [""])[0]
                if report_id:
                    report = _report_store.get(report_id, DATABASE_URL, ensure_database_profile_store)
                    if not report:
                        self.send_json(404, {"error": "Report not found."})
                        return
                    self.send_json(200, {"report": report_with_private_submitter_avatar(report)})
                    return
                try:
                    limit = int((query.get("limit") or ["50"])[0])
                except ValueError:
                    limit = 50
                status = (query.get("status") or [""])[0]
                self.send_json(200, {"reports": _report_store.list(limit, status, DATABASE_URL, ensure_database_profile_store)})
                return
            if parsed.path.startswith("/reports/"):
                _, role = report_access_for_cookie(self.headers.get("Cookie"))
                if role not in REPORT_MANAGEMENT_ROLES:
                    self.send_json(403, {"error": "Report inbox access is not enabled for this account."})
                    return
                report_id = parsed.path.removeprefix("/reports/")
                report = _report_store.get(report_id, DATABASE_URL, ensure_database_profile_store)
                if not report:
                    self.send_json(404, {"error": "Report not found."})
                    return
                self.send_json(200, {"report": report_with_private_submitter_avatar(report)})
                return
            if parsed.path == "/profiles":
                self.send_json(200, {"profiles": read_listener_profiles(
                    self.headers.get("X-Luma-Client-IP") or self.client_address[0],
                    self.headers.get("X-Luma-Device-ID") or "",
                    google_session_sub(self.headers.get("Cookie")),
                )})
                return
            if parsed.path == "/public-playlists":
                playlist_id = (query.get("id") or [""])[0]
                public_items = read_public_playlists(playlist_id)
                if playlist_id and not public_items:
                    self.send_json(404, {"error": "Public playlist not found."})
                    return
                self.send_json(200, {"playlists": public_items if isinstance(public_items, list) else [], "playlist": public_items if isinstance(public_items, dict) else None})
                return
            if parsed.path == "/public-profiles":
                profile_id = (query.get("id") or [""])[0]
                if not profile_id:
                    self.send_json(400, {"error": "Choose a listener profile."})
                    return
                public_profile = read_public_listener_profile(profile_id)
                if not public_profile:
                    self.send_json(404, {"error": "This listener profile is unavailable."})
                    return
                self.send_json(200, {"profile": public_profile})
                return
            if parsed.path == "/profile":
                profile_id = (query.get("profile") or [PROFILE_ID])[0]
                if profile_id != PROFILE_ID and not PROFILE_ID_PATTERN.fullmatch(profile_id):
                    self.send_json(400, {"error": "Invalid listener profile."})
                    return
                if profile_id != PROFILE_ID and not listener_profile_owned_by_device(
                    profile_id,
                    self.headers.get("X-Luma-Client-IP") or self.client_address[0],
                    self.headers.get("X-Luma-Device-ID") or "",
                ) and not listener_profile_owned_by_google(profile_id, google_session_sub(self.headers.get("Cookie"))):
                    self.send_json(404, {"error": "Listener profile not found on this device."})
                    return
                self.send_json(200, {"profile": read_profile(profile_id)})
                return
            if parsed.path == "/artwork":
                artwork_url = (query.get("url") or [""])[0].strip()
                artwork_parts = urllib.parse.urlparse(artwork_url)
                allowed_hosts = {"yt3.googleusercontent.com", "lh3.googleusercontent.com", "i.ytimg.com"}
                if artwork_parts.scheme != "https" or artwork_parts.hostname not in allowed_hosts:
                    self.send_json(400, {"error": "Invalid artwork URL."})
                    return
                try:
                    artwork_size = int((query.get("size") or ["320"])[0])
                except (TypeError, ValueError):
                    artwork_size = 320
                upgraded_url = high_resolution_artwork_url(artwork_url, artwork_size)
                candidates = [upgraded_url]
                if "/maxresdefault.jpg" in upgraded_url:
                    candidates.append(upgraded_url.replace("/maxresdefault.jpg", "/hqdefault.jpg"))
                last_error: Exception | None = None
                for candidate in dict.fromkeys(candidates):
                    try:
                        request = urllib.request.Request(
                            candidate,
                            headers={
                                "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/124 Safari/537.36",
                                "Referer": "https://music.youtube.com/",
                            },
                        )
                        with urllib.request.urlopen(request, timeout=15) as response:
                            final_host = urllib.parse.urlparse(response.geturl()).hostname
                            if final_host not in allowed_hosts:
                                raise ValueError("Unexpected artwork redirect")
                            body = response.read(8 * 1024 * 1024 + 1)
                            if len(body) > 8 * 1024 * 1024:
                                raise ValueError("Artwork is too large")
                            content_type = response.headers.get_content_type()
                            if not content_type.startswith("image/"):
                                raise ValueError("Artwork response is not an image")
                        break
                    except (urllib.error.HTTPError, urllib.error.URLError, ValueError) as error:
                        last_error = error
                else:
                    raise last_error or ValueError("Artwork unavailable")
                self.send_response(200)
                self.cors_headers()
                self.send_header("Content-Type", content_type)
                self.send_header("Content-Length", str(len(body)))
                self.send_header("Cache-Control", "public, max-age=86400, immutable")
                self.end_headers()
                self.wfile.write(body)
                return
            if parsed.path == "/suggest":
                term = (query.get("q") or [""])[0].strip()
                if len(term) < 2 or len(term) > 160:
                    self.send_json(400, {"error": "Enter at least two characters to search."})
                    return
                self.send_json(200, search_suggestions(term))
                return
            if parsed.path == "/search":
                term = (query.get("q") or [""])[0].strip()
                if not term or len(term) > 160:
                    self.send_json(400, {"error": "Enter a valid search query."})
                    return
                try:
                    track_limit = int((query.get("limit") or ["24"])[0])
                    entity_limit = int((query.get("entityLimit") or ["12"])[0])
                except (TypeError, ValueError):
                    self.send_json(400, {"error": "Search limits must be whole numbers."})
                    return
                self.send_json(200, search_bundle(term, track_limit=track_limit, entity_limit=entity_limit))
                return
            if parsed.path == "/catalog":
                self.send_json(200, catalog_sections())
                return
            if parsed.path == "/moods":
                self.send_json(200, mood_categories())
                return
            if parsed.path == "/mood-playlists":
                params = (query.get("params") or [""])[0].strip()
                try:
                    try:
                        page = int((query.get("page") or ["0"])[0])
                    except (TypeError, ValueError):
                        self.send_json(400, {"error": "Mood page must be a whole number."})
                        return
                    self.send_json(200, mood_playlist_tracks(params, page=page))
                except ValueError as error:
                    self.send_json(400, {"error": str(error)})
                return
            if parsed.path == "/album":
                browse_id = (query.get("id") or [""])[0].strip()
                if not browse_id or len(browse_id) > 160 or not re.fullmatch(r"[A-Za-z0-9_-]+", browse_id):
                    self.send_json(400, {"error": "Invalid album id."})
                    return
                self.send_json(200, album_release(browse_id))
                return
            if parsed.path == "/artist":
                artist_id = (query.get("id") or [""])[0].strip()
                artist_name = (query.get("name") or [""])[0].strip()
                if (not artist_id and not artist_name) or len(artist_id) > 160 or len(artist_name) > 160:
                    self.send_json(400, {"error": "Enter a valid artist."})
                    return
                if artist_id and not re.fullmatch(r"[A-Za-z0-9_-]+", artist_id):
                    self.send_json(400, {"error": "Invalid artist id."})
                    return
                self.send_json(200, artist_discography(artist_id, artist_name))
                return
            if parsed.path == "/recommend":
                raw_seeds = (query.get("seed") or [""])[0]
                seeds = [seed.strip() for seed in raw_seeds.split("|") if seed.strip()]
                if not seeds:
                    seeds = ["The Weeknd", "Dua Lipa", "Bad Bunny"]
                seed_ids = [
                    video_id
                    for video_id in (query.get("seedId") or [""])[0].split(",")
                    if VIDEO_ID.fullmatch(video_id)
                ]
                seed_tracks = list(zip(seed_ids, seeds))
                excluded = {
                    video_id
                    for video_id in (query.get("exclude") or [""])[0].split(",")
                    if VIDEO_ID.fullmatch(video_id)
                }
                self.send_json(200, {"tracks": recommend_music(seed_tracks, seeds, excluded)})
                return
            if parsed.path == "/prepare":
                video_id = (query.get("id") or [""])[0]
                if not VIDEO_ID.fullmatch(video_id):
                    self.send_json(400, {"error": "Invalid video id."})
                    return
                register_playback_audio_fallback_context(video_id, query)
                resolve_started = time.perf_counter()
                with _cache_lock:
                    cached = _cache.get(video_id)
                    cache_hit = bool(
                        cached
                        and time.time() - cached[0] < RESOLVE_TTL_SECONDS
                    )
                resolve_audio(video_id)
                resolve_ms = round((time.perf_counter() - resolve_started) * 1000)
                print(
                    f"[luma-perf] stage=source_resolution source=online "
                    f"track={video_id} cache_hit={str(cache_hit).lower()} "
                    f"ms={resolve_ms}"
                )
                response_started = time.perf_counter()
                self.send_json(200, {"ready": True, "videoId": video_id})
                print(
                    f"[luma-perf] stage=backend_prepare_response source=online "
                    f"track={video_id} "
                    f"ms={round((time.perf_counter() - response_started) * 1000)}"
                )
                return
            if parsed.path == "/refresh":
                video_id = (query.get("id") or [""])[0]
                if not VIDEO_ID.fullmatch(video_id):
                    self.send_json(400, {"error": "Invalid video id."})
                    return
                register_playback_audio_fallback_context(video_id, query)
                with _cache_lock:
                    _cache.pop(video_id, None)
                playable = False
                playable = audio_source_is_playable(video_id)
                if not playable:
                    self.send_json(502, {"error": "The selected recording is temporarily unavailable."})
                    return
                self.send_json(200, {"ready": True, "videoId": video_id})
                return
            if parsed.path == "/lyrics":
                video_id = (query.get("id") or [""])[0]
                if not VIDEO_ID.fullmatch(video_id):
                    self.send_json(400, {"error": "Invalid video id."})
                    return
                title = (query.get("title") or [""])[0].strip()
                artist = (query.get("artist") or [""])[0].strip()
                if len(title) > 160 or len(artist) > 160:
                    self.send_json(400, {"error": "Lyrics metadata is too long."})
                    return
                try:
                    duration = int((query.get("duration") or ["0"])[0])
                except ValueError:
                    duration = 0
                self.send_json(200, fetch_lyrics(video_id, title, artist, duration))
                return
            if parsed.path == "/stream":
                video_id = (query.get("id") or [""])[0]
                if not VIDEO_ID.fullmatch(video_id):
                    self.send_json(400, {"error": "Invalid video id."})
                    return
                register_playback_audio_fallback_context(video_id, query)
                self.proxy_audio(video_id)
                return
            if parsed.path == "/download":
                video_id = (query.get("id") or [""])[0]
                if not VIDEO_ID.fullmatch(video_id):
                    self.send_json(400, {"error": "Invalid video id."})
                    return
                register_playback_audio_fallback_context(video_id, query)
                self.download_audio(video_id)
                return
            self.send_json(404, {"error": "Not found."})
        except Exception as error:
            print(f"[luma-audio] request failed: {type(error).__name__}: {error}")
            lower_error = str(error).casefold()
            upstream_status = youtube_http_error_status(error)
            is_youtube_challenge = any(
                phrase in lower_error
                for phrase in (
                    "sign in to confirm you're not a bot",
                    "sign in to confirm you’re not a bot",
                    "confirm that you’re not a bot",
                    "confirm that you're not a bot",
                    "confirm you are not a bot",
                    "please sign in",
                )
            )
            if parsed.path == "/download" and upstream_status == 429:
                self.send_json(429, {
                    "error": "This source is temporarily rate-limited for offline download. You can try streaming it while connected.",
                    "code": "source_rate_limited",
                }, extra_headers={"Retry-After": "15"})
            elif parsed.path == "/download" and upstream_status == 403:
                self.send_json(503, {
                    "error": "This source is not available for offline download right now. You can try streaming it while connected.",
                    "code": "source_download_unavailable",
                })
            elif parsed.path == "/download" and is_youtube_challenge:
                self.send_json(503, {
                    "error": "YouTube requested verification for this download. Luma could not save the file; try streaming or retry later.",
                    "code": "source_authentication_required",
                })
            elif parsed.path == "/download":
                self.send_json(502, {
                    "error": "The audio provider could not supply this track right now.",
                    "code": "source_download_failed",
                })
            else:
                self.send_json(502, {"error": "The music service could not complete this request."})

    def _client_disconnected(self) -> bool:
        try:
            readable, _, _ = select.select([self.connection], [], [], 0)
            if not readable:
                return False
            return self.connection.recv(1, socket.MSG_PEEK) == b""
        except (OSError, ValueError):
            return True

    def download_audio(self, video_id: str) -> None:
        request_started = time.perf_counter()
        resolve_started = time.perf_counter()
        resolved = resolve_audio(video_id)
        resolve_ms = round((time.perf_counter() - resolve_started) * 1000)
        print(
            f"[luma-perf] stage=source_resolution source=online "
            f"track={video_id} ms={resolve_ms}"
        )

        staging_directory = _download_staging_directory
        temp_args = (
            {"dir": str(staging_directory)} if staging_directory is not None else {}
        )
        with tempfile.TemporaryDirectory(prefix="luma-download-", **temp_args) as temp:
            def stop_if_disconnected(_status: dict[str, Any]) -> None:
                if self._client_disconnected():
                    raise ConnectionAbortedError("The download client disconnected.")

            download_started = time.perf_counter()
            try:
                audio_file = download_audio_to_file(
                    resolved, Path(temp), stop_if_disconnected
                )
            except Exception:
                if self._client_disconnected():
                    print(
                        f"[luma-perf] stage=download_cancelled source=online "
                        f"track={video_id} "
                        f"download_ms={round((time.perf_counter() - download_started) * 1000)}"
                    )
                    return
                raise

            download_ms = round((time.perf_counter() - download_started) * 1000)
            size = audio_file.stat().st_size
            bytes_per_second = round(size / max(download_ms / 1000, 0.001))
            print(
                f"[luma-perf] stage=download_ready source=online "
                f"track={video_id} bytes={size} download_ms={download_ms} "
                f"bytes_per_second={bytes_per_second}"
            )

            self.send_response(200)
            self.cors_headers()
            self.send_header(
                "Content-Type",
                str(resolved.get("contentType") or "application/octet-stream"),
            )
            self.send_header("Content-Length", str(size))
            self.send_header("Cache-Control", "private, max-age=86400")
            self.send_header(
                "Content-Disposition",
                f'attachment; filename="{video_id}{audio_file.suffix}"',
            )
            self.end_headers()

            client_started = time.perf_counter()
            bytes_sent = 0
            try:
                with audio_file.open("rb") as source:
                    while True:
                        chunk = source.read(256 * 1024)
                        if not chunk:
                            break
                        self.wfile.write(chunk)
                        self.wfile.flush()
                        bytes_sent += len(chunk)
            except (BrokenPipeError, ConnectionResetError, OSError):
                print(
                    f"[luma-perf] stage=download_client_cancelled source=online "
                    f"track={video_id} sent_bytes={bytes_sent}"
                )
                return

            transfer_ms = round((time.perf_counter() - client_started) * 1000)
            total_ms = round((time.perf_counter() - request_started) * 1000)
            print(
                f"[luma-perf] stage=download_complete source=online "
                f"track={video_id} sent_bytes={bytes_sent} "
                f"transfer_ms={transfer_ms} total_ms={total_ms}"
            )

    def proxy_audio(self, video_id: str, for_download: bool = False) -> None:
        request_started = time.perf_counter()
        resolve_started = time.perf_counter()
        resolved = resolve_audio(video_id)
        resolve_ms = round((time.perf_counter() - resolve_started) * 1000)
        print(
            f"[luma-perf] stage=source_resolution source=online "
            f"track={video_id} ms={resolve_ms}"
        )
        range_header = None if for_download else self.headers.get("Range")

        def open_upstream(audio: dict[str, Any]) -> Any:
            headers = {
                str(key): str(value)
                for key, value in audio["headers"].items()
                if key.lower() not in {"host", "content-length", "connection", "range"}
            }
            if range_header and len(range_header) <= 100 and re.fullmatch(r"bytes=\d*-\d*", range_header):
                headers["Range"] = range_header
            request = urllib.request.Request(audio["url"], headers=headers)
            return urllib.request.urlopen(request, timeout=30)

        try:
            upstream_started = time.perf_counter()
            upstream = open_upstream(resolved)
            print(
                f"[luma-perf] stage=upstream_response source=online "
                f"track={video_id} "
                f"ms={round((time.perf_counter() - upstream_started) * 1000)}"
            )
        except urllib.error.HTTPError as error:
            if error.code not in {403, 410}:
                upstream = error
            else:
                upstream = None
                excluded = frozenset({video_id, str(resolved.get("_sourceVideoId") or video_id)})
                with _cache_lock:
                    _cache.pop(video_id, None)
                candidates = album_track_audio_fallback_candidates(video_id, excluded)[:3]
                for candidate_id in dict.fromkeys(candidates):
                    try:
                        candidate = resolve_audio(candidate_id, excluded)
                        candidate_stream = open_upstream(candidate)
                    except Exception as fallback_error:
                        print(f"[luma-audio] stream fallback failed for {candidate_id}: {fallback_error}")
                        continue
                    resolved = {**candidate, "_sourceVideoId": str(candidate.get("_sourceVideoId") or candidate_id)}
                    upstream = candidate_stream
                    with _cache_lock:
                        _cache[video_id] = (time.time(), resolved)
                    print(f"[luma-audio] streaming same-track fallback for {video_id} -> {candidate_id}")
                    break
                if upstream is None:
                    raise error
        except urllib.error.URLError:
            with _cache_lock:
                _cache.pop(video_id, None)
            resolved = resolve_audio(video_id)
            upstream = open_upstream(resolved)

        status = getattr(upstream, "status", None) or upstream.getcode()
        if for_download:
            status = 200
        self.send_response(status)
        self.cors_headers()
        for name in (
            "Content-Type",
            "Content-Length",
            "Content-Range",
            "Accept-Ranges",
        ):
            if for_download and name in {"Content-Range", "Accept-Ranges"}:
                continue
            value = upstream.headers.get(name)
            if value:
                self.send_header(name, value)
        if not upstream.headers.get("Content-Type"):
            self.send_header("Content-Type", resolved["contentType"])
        if for_download:
            self.send_header("Cache-Control", "private, max-age=86400")
            self.send_header("Content-Disposition", f'attachment; filename="{video_id}.audio"')
        else:
            self.send_header("Cache-Control", "no-store")
        self.end_headers()

        # Stream smaller, immediately available pieces to the player. A large
        # buffered read can delay the first audio packet on slower mobile links,
        # which also leaves DJ Mix's standby player less time to become ready.
        read_chunk = getattr(upstream, "read1", upstream.read)
        first_chunk = True
        while True:
            chunk = read_chunk(32 * 1024)
            if not chunk:
                break
            if first_chunk:
                first_chunk = False
                print(
                    f"[luma-perf] stage=first_audio_chunk source=online "
                    f"track={video_id} "
                    f"ms={round((time.perf_counter() - request_started) * 1000)} "
                    f"resolve_ms={resolve_ms}"
                )
            try:
                self.wfile.write(chunk)
                self.wfile.flush()
            except (BrokenPipeError, ConnectionResetError):
                break
        upstream.close()


class LumaServer(ThreadingHTTPServer):
    daemon_threads = True

    def handle_error(self, request: Any, client_address: Any) -> None:
        if isinstance(sys.exception(), (ConnectionResetError, BrokenPipeError)):
            return
        super().handle_error(request, client_address)


_embedded_server: LumaServer | None = None
_embedded_thread: threading.Thread | None = None
_embedded_lock = threading.Lock()


def start_embedded(_static_dir: str = "") -> int:
    """Start the bundled Android service on a private, available loopback port."""
    global _embedded_server, _embedded_thread, _download_staging_directory
    with _embedded_lock:
        if _embedded_server is not None:
            return int(_embedded_server.server_address[1])
        if _static_dir:
            staging_directory = Path(_static_dir) / "download-staging"
            staging_directory.mkdir(parents=True, exist_ok=True)
            _download_staging_directory = staging_directory
        server = LumaServer(("127.0.0.1", 0), LumaHandler)
        thread = threading.Thread(
            target=server.serve_forever,
            name="luma-embedded-audio",
            daemon=True,
        )
        thread.start()
        _embedded_server = server
        _embedded_thread = thread
        return int(server.server_address[1])


if __name__ == "__main__":
    if DATABASE_URL:
        try:
            ensure_database_profile_store()
            print("Luma profile storage ready in PostgreSQL")
        except Exception as error:
            print(f"Luma could not initialize PostgreSQL: {error}", file=sys.stderr)
            raise SystemExit(1)
    server = LumaServer((HOST, PORT), LumaHandler)
    print(f"Luma yt-dlp service ready on http://{HOST}:{PORT}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
