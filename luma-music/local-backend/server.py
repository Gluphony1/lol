from __future__ import annotations

import json
import ipaddress
import difflib
import hashlib
import os
import re
import secrets
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from concurrent.futures import Future, ThreadPoolExecutor
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any

import yt_dlp
from ytmusicapi import YTMusic


HOST = os.environ.get("LUMA_HOST", "127.0.0.1")
PORT = int(os.environ.get("LUMA_PORT", "8765"))
PROFILE_PATH = Path(os.environ.get("LUMA_PROFILE_PATH") or Path(__file__).with_name("luma-profile.local.json"))
LISTENER_PROFILES_PATH = PROFILE_PATH.with_name("listening-profiles.local.json")
DATABASE_URL = os.environ.get("LUMA_DATABASE_URL", "").strip()
PROFILE_ID = os.environ.get("LUMA_PROFILE_ID", "default").strip() or "default"
PROFILE_ID_PATTERN = re.compile(r"^[A-Za-z0-9_-]{8,80}$")
POSTGRES_SCHEMA_PATH = Path(__file__).with_name("postgres-schema.sql")
PROFILE_KEYS = {
    "liked", "likedTracks", "current", "volume", "listeningHistory",
    "playbackHistory", "historyCursor", "playlists", "profileName",
    "profileEmail", "profileAvatar", "googleEmail", "googleName",
    "profileAccent", "notificationsRead", "upNext", "darkMode",
}
PROFILE_MAX_BYTES = 1024 * 1024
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
MAX_CACHE_ITEMS = 256
MAX_REQUESTS_PER_MINUTE = 180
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
_lyrics_cache: dict[str, tuple[float, dict[str, Any]]] = {}
_catalog_cache: dict[str, tuple[float, dict[str, Any]]] = {}
_artist_cache: dict[str, tuple[float, dict[str, Any]]] = {}
_artist_search_cache: dict[str, tuple[float, dict[str, Any]]] = {}
_search_inflight: dict[str, Future[dict[str, Any]]] = {}
_mood_categories_cache: tuple[float, list[dict[str, str]]] | None = None
_mood_playlists_cache: dict[str, tuple[float, dict[str, Any]]] = {}
_rate_hits: dict[str, list[float]] = {}
_cache_lock = threading.Lock()
_rate_lock = threading.Lock()
_resolve_locks: dict[str, threading.Lock] = {}
_profile_lock = threading.RLock()
_database_lock = threading.Lock()
_database_ready = False
_ytmusic = YTMusic()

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
            return {key: value for key, value in payload.items() if key in PROFILE_KEYS}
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
            return {key: value for key, value in payload.items() if key in PROFILE_KEYS}
        except (OSError, json.JSONDecodeError):
            return {}


def write_profile(payload: dict[str, Any], profile_id: str = PROFILE_ID) -> None:
    clean = {key: value for key, value in payload.items() if key in PROFILE_KEYS}
    encoded = json.dumps(clean, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    if len(encoded) > PROFILE_MAX_BYTES:
        raise ValueError("Profile is too large")
    if DATABASE_URL:
        try:
            ensure_database_profile_store()
            import psycopg

            with psycopg.connect(DATABASE_URL, connect_timeout=5) as connection:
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


def public_listener_profile(row: Any) -> dict[str, Any]:
    return {
        "id": str(row[0]),
        "name": str(row[1]),
        "avatarDataUrl": str(row[2] or ""),
        "createdAt": int(row[3] or 0),
        "familySynced": bool(row[4]) if len(row) > 4 else False,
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
                    SELECT p.id::text, p.display_name, p.avatar_id,
                        (extract(epoch FROM p.created_at) * 1000)::bigint,
                        EXISTS (SELECT 1 FROM luma_google_household_members h WHERE h.profile_id = p.id AND h.google_sub = %s)
                    FROM listening_profiles p
                    WHERE p.registration_device_id = %s
                       OR p.id IN (SELECT profile_id FROM luma_google_household_members WHERE google_sub = %s)
                    ORDER BY p.created_at, p.display_name
                    """,
                    (linked_google_sub, device_id, linked_google_sub),
                ).fetchall()
            else:
                rows = connection.execute(
                    """
                    SELECT p.id::text, p.display_name, p.avatar_id,
                        (extract(epoch FROM p.created_at) * 1000)::bigint,
                        EXISTS (SELECT 1 FROM luma_google_household_members h WHERE h.profile_id = p.id AND h.google_sub = %s)
                    FROM listening_profiles p
                    WHERE (p.registration_ip = %s AND p.registration_device_id = '')
                       OR p.id IN (SELECT profile_id FROM luma_google_household_members WHERE google_sub = %s)
                    ORDER BY p.created_at, p.display_name
                    """,
                    (linked_google_sub, ip_value, linked_google_sub),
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
            return [
                {"id": str(item["id"]), "name": str(item["name"]), "avatarDataUrl": str(item.get("avatarDataUrl") or ""), "createdAt": int(item.get("createdAt") or 0), "familySynced": str(item["id"]) in family_profile_ids}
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


def write_listener_profile(profile_id: Any, display_name: Any, avatar_id: Any, registration_ip: Any, google_identity_value: Any = None, registration_device_id: Any = "", join_google_group: bool = False) -> dict[str, Any]:
    canonical_id = canonical_listener_id(profile_id)
    name = re.sub(r"\s+", " ", str(display_name or "")).strip()[:60]
    if not name:
        raise ValueError("A listener name is required")
    avatar = str(avatar_id or "")
    if len(avatar) > 180_000:
        raise ValueError("Listener photo is too large")
    if avatar and not avatar.startswith("https://") and not re.fullmatch(r"data:image/(?:jpeg|png|webp);base64,[A-Za-z0-9+/=]+", avatar):
        raise ValueError("Invalid listener photo")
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
            if linked_google_profile and linked_google_profile != canonical_id and not join_google_group:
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
            current_membership = connection.execute(
                "SELECT google_sub FROM luma_google_household_members WHERE profile_id = %s::uuid",
                (canonical_id,),
            ).fetchone()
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
            identity_values: dict[str, Any] = {"profileName": name, "profileAvatar": avatar}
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
        if linked_google_profile and linked_google_profile != canonical_id and not join_google_group:
            raise GoogleAccountProfileConflict(linked_google_profile)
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
            group_ids = set((current_account or {}).get("profileIds") or [])
            if current_account and current_account.get("profileId"):
                group_ids.add(str(current_account["profileId"]))
            if join_google_group and canonical_id not in group_ids and len(group_ids) >= MAX_LISTENER_PROFILES:
                raise ListenerProfileLimitError("This Google family already has 7 profiles.")
        google_owns_profile = linked_google_profile == canonical_id or bool(google_identity and canonical_id in set((current_account or {}).get("profileIds") or []))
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
            "createdAt": int((existing_record or {}).get("createdAt") or int(time.time() * 1000)),
            "registrationIp": (existing_record or {}).get("registrationIp") if google_owns_profile else ip_value,
            "registrationDeviceId": (existing_record or {}).get("registrationDeviceId") if google_owns_profile else device_id,
        }
        saved_payload = read_profile(canonical_id)
        saved_payload["profileName"] = name
        saved_payload["profileAvatar"] = avatar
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
    result = {
        "id": str(row[0]),
        "name": str(row[1]),
        "description": str(row[2] or ""),
        "coverUrl": str(row[3] or ""),
        "ownerName": str(row[4] or "Luma listener"),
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
                    SELECT playlist_id, name, description, cover_url, owner_name,
                        jsonb_array_length(tracks), (extract(epoch FROM published_at) * 1000)::bigint, tracks
                    FROM luma_public_playlists WHERE playlist_id = %s
                    """,
                    (canonical_id,),
                ).fetchone()
                return public_playlist_view(row, True) if row else None
            rows = connection.execute(
                """
                SELECT playlist_id, name, description, cover_url, owner_name,
                    jsonb_array_length(tracks), (extract(epoch FROM published_at) * 1000)::bigint
                FROM luma_public_playlists ORDER BY published_at DESC LIMIT 80
                """
            ).fetchall()
        return [public_playlist_view(row) for row in rows]

    path = PROFILE_PATH.with_name("public-playlists.local.json")
    try:
        records = json.loads(path.read_text(encoding="utf-8")) if path.exists() else []
        if not isinstance(records, list):
            records = []
        if canonical_id:
            return next((item for item in records if isinstance(item, dict) and item.get("id") == canonical_id), None)
        return sorted(records, key=lambda item: int(item.get("publishedAt") or 0), reverse=True)[:80]
    except (OSError, json.JSONDecodeError, TypeError):
        return [] if not canonical_id else None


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
                    jsonb_array_length(tracks), (extract(epoch FROM published_at) * 1000)::bigint, tracks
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
        return {key: value for key, value in item.items() if key != "profileId"}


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

    liked_values = payload.get("liked") if isinstance(payload.get("liked"), list) else []
    liked_ids = [ensure_track_reference(connection, value) for value in liked_values if isinstance(value, str)]
    liked_ids = [track_id for track_id in liked_ids if track_id]
    if not liked_ids:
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
                    "INSERT INTO luma_playlist_tracks (playlist_id, video_id, position) VALUES (%s, %s, %s)",
                    (playlist_id, track_id, position),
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
                (profile_id, track_id, max(0, as_database_integer(item.get("plays"))), as_database_integer(item.get("lastPlayed"))),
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
            profile_id, display_name, accent, volume, dark_mode, notifications_read, current_track_id, history_cursor, updated_at
        ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, now())
        ON CONFLICT (profile_id) DO UPDATE SET
            display_name = EXCLUDED.display_name,
            accent = EXCLUDED.accent,
            volume = EXCLUDED.volume,
            dark_mode = EXCLUDED.dark_mode,
            notifications_read = EXCLUDED.notifications_read,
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
            current_id,
            max(0, as_database_integer(payload.get("historyCursor"))),
        ),
    )


def music_catalog_track(
    entry: dict[str, Any],
    reason: str | None = None,
    album_only: bool = False,
    include_ranking_metadata: bool = False,
) -> dict[str, Any] | None:
    video_id = str(entry.get("videoId") or entry.get("id") or "")
    raw_text = f"{entry.get('title') or ''} {entry.get('author') or ''}".casefold()
    if (
        not VIDEO_ID.fullmatch(video_id)
        or entry.get("isAvailable") is False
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

    tracks: list[dict[str, Any]] = []
    seen_ids: set[str] = set()
    for position, entry in enumerate(songs):
        if not isinstance(entry, dict):
            continue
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
    for entry in songs:
        if not isinstance(entry, dict):
            continue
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


def search_youtube_fallback(
    query: str,
    limit: int = SEARCH_LIMIT,
    excluded: set[str] | None = None,
    reason: str | None = None,
    result_limit: int | None = None,
) -> list[dict[str, Any]]:
    excluded = excluded or set()
    result_limit = max(8, min(80, result_limit if result_limit is not None else max(40, limit * 2)))
    with yt_dlp.YoutubeDL(
        ydl_options(extract_flat="in_playlist", playlistend=result_limit)
    ) as ydl:
        # Keep the user's exact wording intact. Appending "song official audio"
        # can push remixes and fan-published versions below unrelated matches.
        result = ydl.extract_info(f"ytsearch{result_limit}:{query}", download=False)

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
    for _, _, entry in candidates:
        video_id = str(entry.get("id") or "")
        duration = entry.get("duration")
        title, artist = track_identity(
            str(entry.get("title") or "Untitled"),
            str(entry.get("channel") or entry.get("uploader") or "YouTube Music"),
        )
        channel = str(entry.get("channel") or entry.get("uploader") or "")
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
                    compact_text(str(entry.get("title") or "")) == compact_text(query)
                    for entry in raw_results
                )
                query_words = set(normalized_text(query).split())
                has_song_and_artist_match = any(
                    (title_words := set(normalized_text(str(entry.get("title") or "")).split()))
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

    albums.sort(key=lambda item: (
        query_key not in normalized_text(item.get("artist") or ""),
        normalized_text(item["title"]) != query_key,
        query_key not in normalized_text(item["title"]),
    ))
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


def mood_playlist_tracks(params: str) -> dict[str, Any]:
    if not params or len(params) > 512 or not re.fullmatch(r"[A-Za-z0-9_=-]+", params):
        raise ValueError("Choose a valid mood or genre.")
    now = time.time()
    with _cache_lock:
        cached = _mood_playlists_cache.get(params)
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
    for playlist_ref in playlist_refs[:4] if isinstance(playlist_refs, list) else []:
        if not isinstance(playlist_ref, dict):
            continue
        playlist_id = str(playlist_ref.get("playlistId") or "").strip()
        if not playlist_id or len(playlist_id) > 160 or not re.fullmatch(r"[A-Za-z0-9_-]+", playlist_id):
            continue
        playlist_title = clean_display_text(str(playlist_ref.get("title") or "Mood playlist"))
        try:
            playlist_data = _ytmusic.get_playlist(playlist_id, limit=10)
            entries = playlist_data.get("tracks") or []
        except Exception:
            try:
                playlist_data = _ytmusic.get_watch_playlist(playlistId=playlist_id, limit=10)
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
            if len(tracks) >= 32:
                break
        if playlist_track_count:
            playable_playlists += 1
        if len(tracks) >= 32:
            break

    if not tracks:
        try:
            selected_category = next(
                (item for item in mood_categories()["categories"] if item["id"] == params),
                None,
            )
            if selected_category:
                fallback_query = f"{selected_category['title']} music"
                fallback_entries = _ytmusic.search(fallback_query, filter="songs", limit=32)
                for entry in fallback_entries if isinstance(fallback_entries, list) else []:
                    if not isinstance(entry, dict):
                        continue
                    track = music_catalog_track(entry, reason=f"{selected_category['title']} mix")
                    if not track or track["videoId"] in seen:
                        continue
                    seen.add(track["videoId"])
                    tracks.append(track)
                    if len(tracks) >= 32:
                        break
        except Exception as error:
            print(f"[luma-audio] mood category fallback unavailable: {error}")

    payload = {"tracks": tracks, "playlists": playable_playlists}
    with _cache_lock:
        _mood_playlists_cache[params] = (time.time(), payload)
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
    tracks = []
    for entry in album.get("tracks") or []:
        # get_album already gives us the canonical release tracklist. Some
        # entries omit videoType even though they are proper album audio, so
        # applying the recommendation-only ATV guard here would hide them.
        track = music_catalog_track(entry)
        if not track:
            continue
        track["album"] = album_title
        track["albumId"] = browse_id
        track["cover"] = album_cover
        if album_artist and track["artist"] == "YouTube Music":
            track["artist"] = album_artist
        tracks.append(track)
    return {
        "id": browse_id,
        "title": album_title,
        "artist": album_artist,
        "cover": album_cover,
        "year": str(album.get("year") or ""),
        "tracks": tracks,
    }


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
            # YouTube Music paginates an artist's Albums shelf. Fetch its
            # continuation so the page isn't limited to the first shelf row.
            entries = _ytmusic.get_artist_albums(section_id, params, limit=None) or entries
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
    buckets: list[list[dict[str, Any]]] = []
    seen_ids = set(excluded)
    for seed_id, seed_name in seed_tracks[:5]:
        reason = f"Because you played {clean_display_text(seed_name)[:80]}"
        bucket: list[dict[str, Any]] = []
        try:
            mix = _ytmusic.get_watch_playlist(videoId=seed_id, limit=18)
            for entry in mix.get("tracks") or []:
                track = music_catalog_track(entry, reason, album_only=True)
                if not track or track["videoId"] in seen_ids:
                    continue
                seen_ids.add(track["videoId"])
                bucket.append(track)
        except Exception as error:
            print(f"[luma-audio] recommendation mix unavailable: {error}")
        if bucket:
            buckets.append(bucket)

    if not buckets:
        for seed in fallback_seeds[:5]:
            clean_seed = clean_display_text(seed)[:80]
            tracks_for_seed = search_music(
                f"{clean_seed} songs",
                limit=8,
                excluded=seen_ids,
                reason=f"Because you listen to {clean_seed}",
            )
            for track in tracks_for_seed:
                seen_ids.add(track["videoId"])
            if tracks_for_seed:
                buckets.append(tracks_for_seed)

    recommendations: list[dict[str, Any]] = []
    artist_counts: dict[str, int] = {}
    while buckets and len(recommendations) < SEARCH_LIMIT:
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
            if len(recommendations) >= SEARCH_LIMIT:
                break
        buckets = next_round
    return recommendations[:SEARCH_LIMIT]


def resolve_audio(video_id: str) -> dict[str, Any]:
    now = time.time()
    with _cache_lock:
        cached = _cache.get(video_id)
        if cached and now - cached[0] < RESOLVE_TTL_SECONDS:
            return cached[1]

    with resolve_lock(video_id):
        with _cache_lock:
            cached = _cache.get(video_id)
            if cached and now - cached[0] < RESOLVE_TTL_SECONDS:
                return cached[1]

        watch_url = f"https://www.youtube.com/watch?v={video_id}"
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
        resolved_url = urllib.parse.urlparse(str(resolved["url"]))
        if resolved_url.scheme not in {"http", "https"} or not resolved_url.hostname:
            raise RuntimeError("The audio source returned an invalid URL")
        with _cache_lock:
            _cache[video_id] = (time.time(), resolved)
            if len(_cache) > MAX_CACHE_ITEMS:
                oldest = min(_cache, key=lambda key: _cache[key][0])
                _cache.pop(oldest, None)
        return resolved


def audio_source_is_playable(video_id: str) -> bool:
    """Resolve and read a tiny byte range before retrying the selected recording."""
    try:
        resolved = resolve_audio(video_id)
        headers = {
            str(key): str(value)
            for key, value in resolved["headers"].items()
            if key.lower() not in {"host", "content-length", "connection", "range"}
        }
        headers["Range"] = "bytes=0-1023"
        request = urllib.request.Request(resolved["url"], headers=headers)
        with urllib.request.urlopen(request, timeout=15) as response:
            status = response.getcode()
            chunk = response.read(1024)
            return status in {200, 206} and bool(chunk)
    except (OSError, RuntimeError, urllib.error.URLError, urllib.error.HTTPError):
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
        if not match or not match.group(3).strip():
            continue
        lines.append({
            "start": round(int(match.group(1)) * 60 + float(match.group(2)), 2),
            "duration": 0,
            "text": match.group(3).strip(),
        })
    if not lines:
        plain = str(best.get("plainLyrics") or "")
        lines = [
            {"start": None, "duration": 0, "text": line.strip()}
            for line in plain.splitlines()
            if line.strip()
        ]
    if not lines:
        return None
    return {"lines": lines[:400], "language": "", "source": "lrclib"}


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
        if content_length <= 0 or content_length > PROFILE_MAX_BYTES:
            self.close_connection = True
            self.send_json(413, {"error": "Invalid profile size."})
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
        if parsed.path not in {"/auth/google", "/profile", "/profiles", "/public-playlists"}:
            self.send_json(404, {"error": "Not found."})
            return
        query = urllib.parse.parse_qs(parsed.query)
        profile_id = (query.get("profile") or [PROFILE_ID])[0]
        rate_scope = f"POST:{parsed.path}"
        rate_limit = (
            PROFILE_MAX_REQUESTS_PER_MINUTE if parsed.path == "/profile"
            else GOOGLE_AUTH_MAX_REQUESTS_PER_MINUTE if parsed.path == "/auth/google"
            else MAX_REQUESTS_PER_MINUTE
        )
        if not request_allowed(self.client_rate_key(), rate_scope, rate_limit):
            self.send_json(429, {"error": "Too many requests. Try again shortly."})
            return
        try:
            payload = json.loads(body.decode("utf-8"))
            if not isinstance(payload, dict):
                raise ValueError("Profile must be an object")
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
                )
                self.send_json(201, {"ok": True, "profile": saved})
                return
            if parsed.path == "/public-playlists":
                google_sub = google_session_sub(self.headers.get("Cookie"))
                requested_profile_id = canonical_listener_id(profile_id)
                if not listener_profile_owned_by_device(
                    requested_profile_id,
                    self.headers.get("X-Luma-Client-IP") or self.client_address[0],
                    self.headers.get("X-Luma-Device-ID") or "",
                ) and not listener_profile_owned_by_google(requested_profile_id, google_sub):
                    self.send_json(404, {"error": "Listener profile not found."})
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
                limit = ARTWORK_MAX_REQUESTS_PER_MINUTE if parsed.path == "/artwork" else MAX_REQUESTS_PER_MINUTE
            if not request_allowed(self.client_rate_key(), rate_scope, limit):
                self.send_json(429, {"error": "Too many requests. Try again shortly."})
                return
        try:
            if parsed.path == "/health":
                self.send_json(200, {"ok": True, "service": "luma-yt-dlp"})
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
                    self.send_json(200, mood_playlist_tracks(params))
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
                resolve_audio(video_id)
                self.send_json(200, {"ready": True, "videoId": video_id})
                return
            if parsed.path == "/refresh":
                video_id = (query.get("id") or [""])[0]
                if not VIDEO_ID.fullmatch(video_id):
                    self.send_json(400, {"error": "Invalid video id."})
                    return
                with _cache_lock:
                    _cache.pop(video_id, None)
                playable = False
                for attempt in range(3):
                    if audio_source_is_playable(video_id):
                        playable = True
                        break
                    if attempt < 2:
                        time.sleep(0.35 * (attempt + 1))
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
                self.proxy_audio(video_id)
                return
            if parsed.path == "/download":
                video_id = (query.get("id") or [""])[0]
                if not VIDEO_ID.fullmatch(video_id):
                    self.send_json(400, {"error": "Invalid video id."})
                    return
                self.proxy_audio(video_id, for_download=True)
                return
            self.send_json(404, {"error": "Not found."})
        except Exception as error:
            print(f"[luma-audio] request failed: {type(error).__name__}: {error}")
            self.send_json(502, {"error": "The music service could not complete this request."})

    def proxy_audio(self, video_id: str, for_download: bool = False) -> None:
        resolved = resolve_audio(video_id)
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
            upstream = open_upstream(resolved)
        except urllib.error.HTTPError as error:
            if error.code not in {403, 410}:
                upstream = error
            else:
                with _cache_lock:
                    _cache.pop(video_id, None)
                resolved = resolve_audio(video_id)
                upstream = open_upstream(resolved)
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

        while True:
            chunk = upstream.read(128 * 1024)
            if not chunk:
                break
            try:
                self.wfile.write(chunk)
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
    global _embedded_server, _embedded_thread
    with _embedded_lock:
        if _embedded_server is not None:
            return int(_embedded_server.server_address[1])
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
