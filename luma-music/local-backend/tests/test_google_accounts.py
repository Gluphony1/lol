import json
import sys
import tempfile
import unittest
import uuid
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


if __name__ == "__main__":
    unittest.main()
