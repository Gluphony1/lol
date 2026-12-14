from __future__ import annotations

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

BACKEND_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND_ROOT))

import server  # noqa: E402


class PresenceApiTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        root = Path(self.temp_dir.name)
        self.patches = [
            patch.object(server, "DATABASE_URL", ""),
            patch.object(server, "PROFILE_PATH", root / "profile.json"),
            patch.object(server, "LISTENER_PROFILES_PATH", root / "listeners.json"),
            patch.object(server, "_presence", {}),
            patch.object(server, "_request_rate", server.RequestRateLimiter(window_seconds=60, max_buckets=4096)),
            patch.dict("os.environ", {"LUMA_REPORT_ADMIN_EMAILS": "owner@example.test"}),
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

    def save_account(self, sub: str, email: str, name: str):
        server.save_google_account(
            {"sub": sub, "email": email, "name": name, "picture": ""},
            "192.0.2.8",
        )
        return server.create_google_session(sub)

    def send_presence(self, visitor_id: str, cookie: str = "", profile_id: str = "", device_id: str = ""):
        headers = {
            "Origin": "http://localhost:8787",
            "Content-Type": "application/json",
        }
        if device_id:
            headers["X-Luma-Device-ID"] = device_id
        if cookie:
            headers["Cookie"] = f"{server.GOOGLE_SESSION_COOKIE}={cookie}"
        request = urllib.request.Request(
            f"{self.origin}/presence",
            data=json.dumps({"id": visitor_id, "profileId": profile_id}).encode("utf-8"),
            headers=headers,
            method="POST",
        )
        with urllib.request.urlopen(request, timeout=3) as response:
            return response.status, json.loads(response.read().decode("utf-8"))

    def read_presence(self, cookie: str = ""):
        headers = {}
        if cookie:
            headers["Cookie"] = f"{server.GOOGLE_SESSION_COOKIE}={cookie}"
        request = urllib.request.Request(f"{self.origin}/presence", headers=headers)
        with urllib.request.urlopen(request, timeout=3) as response:
            return response.status, json.loads(response.read().decode("utf-8"))

    def owner_session(self):
        session = self.save_account("presence-owner", "owner@example.test", "Owner")
        return session

    def test_two_google_accounts_are_counted_separately_from_tab_sessions(self):
        first = self.save_account("presence-google-a", "a@example.test", "Listener A")
        second = self.save_account("presence-google-b", "b@example.test", "Listener B")

        for visitor_id in ("a" * 32, "b" * 32):
            self.send_presence(visitor_id, first)
        self.send_presence("c" * 32, second)

        status, snapshot = self.read_presence(self.owner_session())
        self.assertEqual(status, 200)
        self.assertEqual(snapshot["googleAccounts"], 2)
        self.assertEqual(snapshot["googleBrowserSessions"], 3)
        self.assertEqual(snapshot["browserSessions"], 3)
        self.assertEqual(snapshot["anonymousBrowsers"], 0)
        self.assertEqual({user["name"] for user in snapshot["users"]}, {"Listener A", "Listener B"})

    def test_multiple_tabs_for_one_google_account_count_as_one_account(self):
        account = self.save_account("presence-google-a", "a@example.test", "Listener A")
        self.send_presence("a" * 32, account)
        self.send_presence("b" * 32, account)

        _, snapshot = self.read_presence(self.owner_session())
        self.assertEqual(snapshot["googleAccounts"], 1)
        self.assertEqual(snapshot["googleBrowserSessions"], 2)
        self.assertEqual(snapshot["browserSessions"], 2)
        self.assertEqual(snapshot["anonymousBrowsers"], 0)

    def test_presence_details_require_an_admin_session(self):
        with self.assertRaises(urllib.error.HTTPError) as denied:
            self.read_presence()
        self.assertEqual(denied.exception.code, 403)

    def test_device_profile_and_anonymous_tab_have_separate_counts(self):
        device_id = str(uuid.uuid4())
        profile_id = str(uuid.uuid4())
        server.write_listener_profile(profile_id, "Local listener", "", "192.0.2.9", None, device_id)
        self.send_presence("a" * 32, profile_id=profile_id, device_id=device_id)
        self.send_presence("b" * 32)

        _, snapshot = self.read_presence(self.owner_session())
        self.assertEqual(snapshot["googleAccounts"], 0)
        self.assertEqual(snapshot["googleBrowserSessions"], 0)
        self.assertEqual(snapshot["localListeners"], 1)
        self.assertEqual(snapshot["anonymousBrowsers"], 1)
        self.assertEqual(snapshot["browserSessions"], 2)


if __name__ == "__main__":
    unittest.main()
