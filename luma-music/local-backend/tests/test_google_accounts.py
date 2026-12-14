import json
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
import uuid
from http.server import ThreadingHTTPServer
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).parents[1]))
import server  # noqa: E402


class GoogleAccountPersistenceTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.root = Path(self.temp_dir.name)
        self.profile_path = self.root / "profile.json"
        self.listener_path = self.root / "listeners.json"
        self.database_patch = patch.object(server, "DATABASE_URL", "")
        self.profile_patch = patch.object(server, "PROFILE_PATH", self.profile_path)
        self.listener_patch = patch.object(server, "LISTENER_PROFILES_PATH", self.listener_path)
        self.database_patch.start()
        self.profile_patch.start()
        self.listener_patch.start()

    def tearDown(self):
        self.listener_patch.stop()
        self.profile_patch.stop()
        self.database_patch.stop()
        self.temp_dir.cleanup()

    def identity(self, sub="google-sub-a", email="listener@example.test"):
        return {"sub": sub, "email": email, "name": "Listener", "picture": "https://lh3.googleusercontent.com/avatar"}

    def test_google_session_is_opaque_and_survives_profile_restore(self):
        identity = self.identity()
        profile_id = str(uuid.uuid4())
        server.write_listener_profile(profile_id, "Listener", "", "192.0.2.5", identity, str(uuid.uuid4()))

        token = server.create_google_session(identity["sub"])
        self.assertEqual(server.google_session_sub(f"other=x; {server.GOOGLE_SESSION_COOKIE}={token}"), identity["sub"])
        self.assertEqual(server.google_session_sub(f"{server.GOOGLE_SESSION_COOKIE}=invalid"), "")

        sessions = json.loads(self.profile_path.with_name("google-sessions.local.json").read_text(encoding="utf-8"))
        self.assertNotIn(token, json.dumps(sessions))
        restored = server.read_listener_profiles("198.51.100.9", str(uuid.uuid4()), identity["sub"])
        self.assertEqual([profile["id"] for profile in restored], [profile_id])
        self.assertTrue(server.listener_profile_owned_by_google(profile_id, identity["sub"]))

    def test_existing_google_profile_cannot_be_replaced_by_a_new_listener(self):
        identity = self.identity()
        original_id = str(uuid.uuid4())
        other_id = str(uuid.uuid4())
        server.write_listener_profile(original_id, "Listener", "", "192.0.2.5", identity, str(uuid.uuid4()))

        with self.assertRaises(server.GoogleAccountProfileConflict) as error:
            server.write_listener_profile(other_id, "Another listener", "", "192.0.2.6", identity, str(uuid.uuid4()))
        self.assertEqual(error.exception.profile_id, original_id)
        self.assertEqual(server.google_account_profile_id(identity["sub"]), original_id)

    def test_a_listener_cannot_be_shared_between_google_accounts(self):
        profile_id = str(uuid.uuid4())
        server.write_listener_profile(profile_id, "Listener", "", "192.0.2.5", self.identity(), str(uuid.uuid4()))

        with self.assertRaises(server.GoogleIdentityVerificationError) as error:
            server.write_listener_profile(profile_id, "Listener", "", "192.0.2.5", self.identity("google-sub-b", "other@example.test"), str(uuid.uuid4()))
        self.assertEqual(error.exception.status, 409)

    def test_google_profile_is_not_visible_to_another_account_on_another_device(self):
        owner = self.identity()
        profile_id = str(uuid.uuid4())
        server.write_listener_profile(profile_id, "Owner listener", "", "192.0.2.5", owner, str(uuid.uuid4()))

        other_account_profiles = server.read_listener_profiles(
            "198.51.100.9",
            str(uuid.uuid4()),
            "google-sub-b",
        )
        owner_profiles = server.read_listener_profiles(
            "198.51.100.9",
            str(uuid.uuid4()),
            owner["sub"],
        )

        self.assertEqual(other_account_profiles, [])
        self.assertEqual([profile["id"] for profile in owner_profiles], [profile_id])

    def test_google_family_keeps_each_profile_library_separate_and_restorable(self):
        identity = self.identity()
        device_id = str(uuid.uuid4())
        first_id = str(uuid.uuid4())
        second_id = str(uuid.uuid4())
        server.write_listener_profile(first_id, "First listener", "", "192.0.2.5", identity, device_id)
        server.write_listener_profile(second_id, "Second listener", "", "192.0.2.5", None, device_id)
        server.write_listener_profile(second_id, "Second listener", "", "192.0.2.5", identity, device_id, join_google_group=True)

        server.write_profile({"liked": ["first-track"]}, first_id)
        server.write_profile({"liked": ["second-track"]}, second_id)

        restored = server.read_listener_profiles("198.51.100.9", str(uuid.uuid4()), identity["sub"])
        self.assertEqual({profile["id"] for profile in restored}, {first_id, second_id})
        self.assertTrue(all(profile["familySynced"] for profile in restored))
        self.assertEqual(server.read_profile(first_id)["liked"], ["first-track"])
        self.assertEqual(server.read_profile(second_id)["liked"], ["second-track"])

        # A linked household profile must keep syncing after the initial join,
        # even when later saves do not repeat the explicit join flag.
        server.write_listener_profile(second_id, "Second listener renamed", "", "192.0.2.5", identity, device_id)
        self.assertEqual(server.read_profile(second_id)["liked"], ["second-track"])
        self.assertEqual(server.google_account_profile_ids(identity["sub"]), {first_id, second_id})

    def test_public_playlist_can_be_read_by_everyone_and_unpublished_by_its_owner(self):
        owner_id = str(uuid.uuid4())
        other_id = str(uuid.uuid4())
        playlist_id = str(uuid.uuid4())
        server.write_listener_profile(owner_id, "Public listener", "", "192.0.2.5", None, str(uuid.uuid4()))
        server.write_listener_profile(other_id, "Other listener", "", "192.0.2.6", None, str(uuid.uuid4()))

        published = server.write_public_playlist(owner_id, {
            "id": playlist_id,
            "name": "Night drive",
            "description": "Late night electronic music.",
            "coverUrl": "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg",
            "tracks": [{"videoId": "dQw4w9WgXcQ", "title": "Track", "artist": "Artist", "cover": "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg"}],
        }, "Public listener")

        self.assertEqual(published["trackCount"], 1)
        self.assertEqual(server.read_public_playlists()[0]["ownerName"], "Public listener")
        self.assertEqual(server.read_public_playlists(playlist_id)["tracks"][0]["videoId"], "dQw4w9WgXcQ")
        self.assertFalse(server.delete_public_playlist(other_id, playlist_id))
        self.assertTrue(server.delete_public_playlist(owner_id, playlist_id))
        self.assertEqual(server.read_public_playlists(), [])


class GoogleProfileApiIsolationTests(unittest.TestCase):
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

    def get_profile(self, profile_id: str, device_id: str, session_cookie: str = ""):
        headers = {"X-Luma-Device-ID": device_id}
        if session_cookie:
            headers["Cookie"] = session_cookie
        request = urllib.request.Request(
            f"{self.origin}/profile?profile={profile_id}",
            headers=headers,
        )
        with urllib.request.urlopen(request, timeout=3) as response:
            return response.status, json.loads(response.read().decode("utf-8"))

    def delete_profile(self, profile_id: str, device_id: str, session_cookie: str = ""):
        headers = {
            "Origin": "http://localhost:8787",
            "X-Luma-Device-ID": device_id,
        }
        if session_cookie:
            headers["Cookie"] = session_cookie
        request = urllib.request.Request(
            f"{self.origin}/profiles?id={profile_id}",
            headers=headers,
            method="DELETE",
        )
        with urllib.request.urlopen(request, timeout=3) as response:
            return response.status, json.loads(response.read().decode("utf-8"))

    def test_other_google_account_cannot_read_synced_library(self):
        owner_sub = "owner-google-sub"
        profile_id = str(uuid.uuid4())
        owner_device = str(uuid.uuid4())
        other_device = str(uuid.uuid4())
        server.write_listener_profile(
            profile_id,
            "Owner listener",
            "",
            "192.0.2.5",
            {"sub": owner_sub, "email": "owner@example.test", "name": "Owner", "picture": ""},
            owner_device,
        )
        server.write_profile({"liked": ["private-track"]}, profile_id)
        other_session = server.create_google_session("other-google-sub")
        owner_session = server.create_google_session(owner_sub)

        with self.assertRaises(urllib.error.HTTPError) as denied:
            self.get_profile(profile_id, other_device, f"{server.GOOGLE_SESSION_COOKIE}={other_session}")
        self.assertEqual(denied.exception.code, 404)

        status, body = self.get_profile(profile_id, str(uuid.uuid4()), f"{server.GOOGLE_SESSION_COOKIE}={owner_session}")
        self.assertEqual(status, 200)
        self.assertEqual(body["profile"]["liked"], ["private-track"])

    def test_google_account_owner_can_delete_household_profile_but_other_account_cannot(self):
        owner_sub = "owner-google-sub"
        device_id = str(uuid.uuid4())
        owner_profile_id = str(uuid.uuid4())
        family_profile_id = str(uuid.uuid4())
        owner_identity = {"sub": owner_sub, "email": "owner@example.test", "name": "Owner", "picture": ""}
        server.write_listener_profile(owner_profile_id, "Owner", "", "192.0.2.5", owner_identity, device_id)
        server.write_listener_profile(family_profile_id, "Family member", "", "192.0.2.5", None, device_id)
        server.write_listener_profile(family_profile_id, "Family member", "", "192.0.2.5", owner_identity, device_id, join_google_group=True)
        owner_session = f"{server.GOOGLE_SESSION_COOKIE}={server.create_google_session(owner_sub)}"
        other_session = f"{server.GOOGLE_SESSION_COOKIE}={server.create_google_session('other-google-sub')}"

        with self.assertRaises(urllib.error.HTTPError) as denied:
            self.delete_profile(family_profile_id, str(uuid.uuid4()), other_session)
        self.assertEqual(denied.exception.code, 404)

        status, result = self.delete_profile(family_profile_id, str(uuid.uuid4()), owner_session)
        self.assertEqual(status, 200)
        self.assertTrue(result["ok"])
        restored = server.read_listener_profiles("198.51.100.9", str(uuid.uuid4()), owner_sub)
        self.assertEqual({profile["id"] for profile in restored}, {owner_profile_id})


if __name__ == "__main__":
    unittest.main()
