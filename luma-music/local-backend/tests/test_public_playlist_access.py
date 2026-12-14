from __future__ import annotations

import json
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.parse
import urllib.request
import uuid
from http.server import ThreadingHTTPServer
from pathlib import Path
from unittest.mock import patch

BACKEND_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND_ROOT))

import server  # noqa: E402


class PublicPlaylistAccessApiTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        root = Path(self.temp_dir.name)
        self.patches = [
            patch.object(server, "DATABASE_URL", ""),
            patch.object(server, "PROFILE_PATH", root / "profile.json"),
            patch.object(server, "LISTENER_PROFILES_PATH", root / "listeners.json"),
            patch.object(server, "_request_rate", server.RequestRateLimiter(window_seconds=60, max_buckets=4096)),
        ]
        for item in self.patches:
            item.start()

        self.owner_profile_id = str(uuid.uuid4())
        self.other_profile_id = str(uuid.uuid4())
        owner_identity = {"sub": "playlist-owner-sub", "email": "owner@example.test", "name": "Playlist owner", "picture": ""}
        other_identity = {"sub": "playlist-other-sub", "email": "other@example.test", "name": "Other listener", "picture": ""}
        server.write_listener_profile(self.owner_profile_id, "Playlist owner", "", "192.0.2.20", owner_identity, str(uuid.uuid4()))
        server.write_listener_profile(self.other_profile_id, "Other listener", "", "192.0.2.21", other_identity, str(uuid.uuid4()))
        server.write_profile({"liked": ["private-song-id"], "publicProfileEnabled": False}, self.owner_profile_id)
        self.owner_cookie = self._create_session(owner_identity["sub"])
        self.other_cookie = self._create_session(other_identity["sub"])

        self.httpd = ThreadingHTTPServer(("127.0.0.1", 0), server.LumaHandler)
        self.thread = threading.Thread(target=self.httpd.serve_forever, daemon=True)
        self.thread.start()
        host, port = self.httpd.server_address
        self.origin = f"http://{host}:{port}"

    def tearDown(self):
        self.httpd.shutdown()
        self.httpd.server_close()
        self.thread.join(timeout=2)
        for item in reversed(self.patches):
            item.stop()
        self.temp_dir.cleanup()

    def _create_session(self, sub: str) -> str:
        token = server.create_google_session(sub)
        return f"{server.GOOGLE_SESSION_COOKIE}={token}"

    def request(self, path: str, method: str = "GET", cookie: str = "", payload=None):
        headers = {"Origin": "http://localhost:8787"}
        if cookie:
            headers["Cookie"] = cookie
        data = None
        if payload is not None:
            data = json.dumps(payload).encode("utf-8")
            headers["Content-Type"] = "application/json"
        request = urllib.request.Request(
            f"{self.origin}{path}",
            data=data,
            headers=headers,
            method=method,
        )
        with urllib.request.urlopen(request, timeout=3) as response:
            return response.status, json.loads(response.read().decode("utf-8"))

    def test_public_playlist_sharing_does_not_expose_or_allow_mutating_private_library(self):
        playlist_id = str(uuid.uuid4())
        playlist_payload = {
            "id": playlist_id,
            "name": "Public set",
            "description": "A shared playlist",
            "coverUrl": "",
            "tracks": [{"videoId": "dQw4w9WgXcQ", "title": "Shared track", "artist": "Artist"}],
        }
        query = f"?profile={urllib.parse.quote(self.owner_profile_id)}"

        with self.assertRaises(urllib.error.HTTPError) as anonymous_publish:
            self.request(f"/public-playlists{query}", "POST", payload={"playlist": playlist_payload})
        self.assertEqual(anonymous_publish.exception.code, 401)

        with self.assertRaises(urllib.error.HTTPError) as wrong_account_publish:
            self.request(f"/public-playlists{query}", "POST", self.other_cookie, {"playlist": playlist_payload})
        self.assertEqual(wrong_account_publish.exception.code, 403)

        status, published = self.request(f"/public-playlists{query}", "POST", self.owner_cookie, {"playlist": playlist_payload})
        self.assertEqual(status, 200)
        self.assertTrue(published["published"])

        status, public_playlist = self.request(f"/public-playlists?id={playlist_id}")
        self.assertEqual(status, 200)
        self.assertEqual(public_playlist["playlist"]["tracks"][0]["videoId"], "dQw4w9WgXcQ")
        self.assertNotIn("liked", public_playlist["playlist"])

        status, public_profile = self.request(f"/public-profiles?id={self.owner_profile_id}")
        self.assertEqual(status, 200)
        self.assertFalse(public_profile["profile"]["sharesListeningStats"])
        self.assertNotIn("private-song-id", json.dumps(public_profile["profile"]))
        self.assertEqual(public_profile["profile"]["publicPlaylists"][0]["id"], playlist_id)

        with self.assertRaises(urllib.error.HTTPError) as wrong_account_unpublish:
            self.request(f"/public-playlists{query}", "POST", self.other_cookie, {
                "action": "unpublish",
                "playlistId": playlist_id,
            })
        self.assertEqual(wrong_account_unpublish.exception.code, 403)

        with self.assertRaises(urllib.error.HTTPError) as missing_playlist_unpublish:
            self.request(f"/public-playlists{query}", "POST", self.owner_cookie, {
                "action": "unpublish",
                "playlistId": str(uuid.uuid4()),
            })
        self.assertEqual(missing_playlist_unpublish.exception.code, 404)

        status, unpublished = self.request(f"/public-playlists{query}", "POST", self.owner_cookie, {
            "action": "unpublish",
            "playlistId": playlist_id,
        })
        self.assertEqual(status, 200)
        self.assertFalse(unpublished["published"])
        with self.assertRaises(urllib.error.HTTPError) as removed:
            self.request(f"/public-playlists?id={playlist_id}")
        self.assertEqual(removed.exception.code, 404)


if __name__ == "__main__":
    unittest.main()
