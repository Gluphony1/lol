from __future__ import annotations

import json
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer
from pathlib import Path
from unittest.mock import patch

BACKEND_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND_ROOT))

import server  # noqa: E402


class FounderAccessApiTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        root = Path(self.temp_dir.name)
        self.patches = [
            patch.object(server, "DATABASE_URL", ""),
            patch.object(server, "PROFILE_PATH", root / "profile.json"),
            patch.object(server, "LISTENER_PROFILES_PATH", root / "listeners.json"),
            patch.object(server, "_request_rate", server.RequestRateLimiter(window_seconds=60, max_buckets=4096)),
            patch.dict("os.environ", {
                "LUMA_OWNER_EMAILS": "owner@example.test",
                "LUMA_REPORT_ADMIN_EMAILS": "admin@example.test",
            }),
        ]
        for item in self.patches:
            item.start()

        self.owner_cookie = self._create_session("founder-owner", "OWNER@example.test")
        self.admin_cookie = self._create_session("founder-admin", "admin@example.test")
        self.listener_cookie = self._create_session("founder-listener", "listener@example.test")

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

    def _create_session(self, sub: str, email: str) -> str:
        server.save_google_account(
            {"sub": sub, "email": email, "name": "Test account", "picture": ""},
            "192.0.2.12",
        )
        token = server.create_google_session(sub)
        return f"{server.GOOGLE_SESSION_COOKIE}={token}"

    def request(self, method: str, cookie: str = "", payload=None):
        headers = {"Origin": "http://localhost:8787"}
        if cookie:
            headers["Cookie"] = cookie
        data = None
        if payload is not None:
            data = json.dumps(payload).encode("utf-8")
            headers["Content-Type"] = "application/json"
        request = urllib.request.Request(
            f"{self.origin}/admin/entitlements",
            data=data,
            headers=headers,
            method=method,
        )
        with urllib.request.urlopen(request, timeout=3) as response:
            return response.status, json.loads(response.read().decode("utf-8"))

    def assert_denied(self, method: str, cookie: str = "", payload=None):
        with self.assertRaises(urllib.error.HTTPError) as denied:
            self.request(method, cookie, payload)
        self.assertEqual(denied.exception.code, 403)

    def test_grant_list_requires_the_configured_owner_session(self):
        self.assert_denied("GET")
        self.assert_denied("GET", self.admin_cookie)
        self.assert_denied("GET", self.listener_cookie)

        with patch.object(server, "list_founder_grants", return_value=["friend@example.test"]):
            status, payload = self.request("GET", self.owner_cookie)

        self.assertEqual(status, 200)
        self.assertEqual(payload, {"emails": ["friend@example.test"]})

    def test_only_owner_can_grant_or_revoke_and_actor_comes_from_session(self):
        request_payload = {
            "email": " Friend@Example.test ",
            "active": True,
            "grantedBy": "attacker@example.test",
        }
        self.assert_denied("POST", self.admin_cookie, request_payload)
        self.assert_denied("POST", self.listener_cookie, request_payload)

        with patch.object(
            server,
            "write_founder_entitlement",
            side_effect=lambda email, active, granted_by: {
                "email": email.strip().lower(),
                "founder": active,
                "grantedBy": granted_by,
            },
        ) as write_grant:
            status, granted = self.request("POST", self.owner_cookie, request_payload)
            self.assertEqual(status, 200)
            self.assertEqual(granted, {
                "email": "friend@example.test",
                "founder": True,
                "grantedBy": "owner@example.test",
            })
            self.request("POST", self.owner_cookie, {"email": "friend@example.test", "active": False})

        self.assertEqual(write_grant.call_count, 2)
        self.assertEqual(write_grant.call_args_list[0].kwargs["granted_by"], "owner@example.test")
        self.assertFalse(write_grant.call_args_list[1].kwargs["active"])

    def test_invalid_grant_payloads_are_rejected_before_database_write(self):
        invalid_payloads = [
            {"email": "not-an-email", "active": True},
            {"email": "friend@example.test", "active": "true"},
            {"email": "friend@example.test"},
            {"email": "owner@example.test", "active": False},
        ]
        with patch.object(server, "write_founder_entitlement") as write_grant:
            expected_statuses = [400, 400, 400, 409]
            for payload, expected_status in zip(invalid_payloads, expected_statuses):
                with self.assertRaises(urllib.error.HTTPError) as rejected:
                    self.request("POST", self.owner_cookie, payload)
                self.assertEqual(rejected.exception.code, expected_status)

        write_grant.assert_not_called()


if __name__ == "__main__":
    unittest.main()
