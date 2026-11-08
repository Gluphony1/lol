from __future__ import annotations

import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import AsyncMock, patch

BACKEND_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND_ROOT))

import playlist_import  # noqa: E402


class FakeYouTubeMusic:
    def __init__(self, playlist: dict[str, object]) -> None:
        self.playlist = playlist
        self.requested_id = ""

    def get_playlist(self, playlist_id: str, limit: int) -> dict[str, object]:
        self.requested_id = playlist_id
        return self.playlist


def as_luma_track(entry: dict[str, object]) -> dict[str, object] | None:
    video_id = str(entry.get("videoId") or "")
    if not video_id:
        return None
    return {"videoId": video_id, "title": str(entry.get("title") or "Song")}


class PlaylistImportTests(unittest.TestCase):
    def test_imports_public_youtube_music_playlist_as_luma_tracks(self) -> None:
        youtube = FakeYouTubeMusic({
            "title": "Road trip",
            "tracks": [
                {"videoId": "abcdefghijk", "title": "Track A"},
                {"videoId": "abcdefghijk", "title": "Duplicate"},
                {"title": "Unavailable"},
            ],
        })
        result = playlist_import.import_playlist(
            source_url="https://music.youtube.com/playlist?list=PL1234567890",
            access_token="",
            ytmusic=youtube,
            catalog_track=as_luma_track,
            spotify_match=lambda _title, _artist: None,
        )
        self.assertEqual(youtube.requested_id, "PL1234567890")
        self.assertEqual(result["name"], "Road trip")
        self.assertEqual(result["importedCount"], 1)
        self.assertEqual(result["unmatchedCount"], 1)
        self.assertEqual(result["tracks"][0]["videoId"], "abcdefghijk")

    def test_rejects_non_playlist_urls(self) -> None:
        with self.assertRaises(playlist_import.PlaylistImportError) as error:
            playlist_import.import_playlist(
                source_url="https://example.com/playlist/123",
                access_token="",
                ytmusic=FakeYouTubeMusic({}),
                catalog_track=as_luma_track,
                spotify_match=lambda _title, _artist: None,
            )
        self.assertEqual(error.exception.code, "unsupported_playlist_url")

    def test_imports_public_spotify_metadata_without_authorization(self) -> None:
        playlist = SimpleNamespace(
            name="Mix",
            total_tracks=2,
            tracks=(
                SimpleNamespace(
                    track=SimpleNamespace(
                        name="Found",
                        artists=(SimpleNamespace(name="Singer"),),
                    ),
                ),
                SimpleNamespace(
                    track=SimpleNamespace(
                        name="Missing",
                        artists=(SimpleNamespace(name="Other"),),
                    ),
                ),
            ),
        )
        with patch.object(
            playlist_import,
            "_scrape_spotify_playlist",
            new=AsyncMock(return_value=playlist),
        ) as scrape_playlist:
            result = playlist_import.import_playlist(
                source_url="https://open.spotify.com/playlist/0123456789012345678901",
                access_token="",
                ytmusic=FakeYouTubeMusic({}),
                catalog_track=as_luma_track,
                spotify_match=lambda title, _artist: (
                    {"videoId": "abcdefghijk", "title": title}
                    if title == "Found"
                    else None
                ),
            )
        scrape_playlist.assert_awaited_once_with("0123456789012345678901")
        self.assertEqual(result["provider"], "spotify")
        self.assertEqual(result["name"], "Mix")
        self.assertEqual(result["sourceTrackCount"], 2)
        self.assertEqual(result["importedCount"], 1)
        self.assertEqual(result["unmatchedCount"], 1)
        self.assertEqual(result["unmatched"][0]["title"], "Missing")


if __name__ == "__main__":
    unittest.main()
