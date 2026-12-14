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


class AdminAccessApiTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        root = Path(self.temp_dir.name)
        self.patches = [
            patch.object(server, "DATABASE_URL", ""),
            patch.object(server, "PROFILE_PATH", root / "profile.json"),
            patch.object(server, "LISTENER_PROFILES_PATH", root / "listeners.json"),
            patch.object(server, "MAINTENANCE_PATH", root / "maintenance.json"),
            patch.object(server, "_request_rate", server.RequestRateLimiter(window_seconds=60, max_buckets=4096)),
            patch.dict("os.environ", {
                "LUMA_OWNER_EMAILS": "owner@example.test",
                "LUMA_REPORT_ADMIN_EMAILS": "admin@example.test",
            }),
        ]
        for item in self.patches:
            item.start()

        self.owner_cookie = self._create_session("access-owner", "owner@example.test")
        self.admin_cookie = self._create_session("access-admin", "admin@example.test")
        self.listener_cookie = self._create_session("access-listener", "listener@example.test")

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
            "192.0.2.13",
        )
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

    def assert_denied(self, path: str, method: str, cookie: str = "", payload=None):
        with self.assertRaises(urllib.error.HTTPError) as denied:
            self.request(path, method, cookie, payload)
        self.assertEqual(denied.exception.code, 403)

    def test_only_owner_can_change_team_roles(self):
        set_ticket_manager = {
            "action": "access_set",
            "email": "manager@example.test",
            "role": "ticket_manager",
        }
        self.assert_denied("/reports/admin", "POST", self.listener_cookie, {"action": "access_list"})
        self.assert_denied("/reports/admin", "POST", self.admin_cookie, {"action": "access_list"})
        self.assert_denied("/reports/admin", "POST", self.admin_cookie, set_ticket_manager)

        status, result = self.request("/reports/admin", "POST", self.owner_cookie, set_ticket_manager)
        self.assertEqual(status, 200)
        manager = next(item for item in result["members"] if item["email"] == "manager@example.test")
        self.assertEqual(manager["role"], "ticket_manager")

        manager_cookie = self._create_session("access-manager", "manager@example.test")
        status, access = self.request("/reports?mode=access", cookie=manager_cookie)
        self.assertEqual(status, 200)
        self.assertEqual(access["role"], "ticket_manager")
        self.assertTrue(access["canManageReports"])
        self.assertFalse(access["canManageMaintenance"])
        self.assert_denied("/reports/admin", "POST", manager_cookie, {"action": "access_list"})

        status, result = self.request("/reports/admin", "POST", self.owner_cookie, {"action": "access_list"})
        self.assertEqual(status, 200)
        self.assertIn("manager@example.test", {item["email"] for item in result["members"]})

    def test_maintenance_mutation_is_limited_to_owner_and_admin(self):
        maintenance_payload = {"enabled": True, "message": "Scheduled maintenance"}
        self.assert_denied("/system/maintenance", "POST", payload=maintenance_payload)
        self.assert_denied("/system/maintenance", "POST", self.listener_cookie, maintenance_payload)

        server.write_report_access_state({"roles": {"manager@example.test": "ticket_manager"}})
        manager_cookie = self._create_session("access-manager", "manager@example.test")
        self.assert_denied("/system/maintenance", "POST", manager_cookie, maintenance_payload)

        status, result = self.request("/system/maintenance", "POST", self.admin_cookie, maintenance_payload)
        self.assertEqual(status, 200)
        self.assertTrue(result["maintenance"]["enabled"])
        status, status_result = self.request("/system/status")
        self.assertEqual(status, 200)
        self.assertTrue(status_result["maintenance"]["enabled"])

        status, result = self.request("/system/maintenance", "POST", self.owner_cookie, {"enabled": False})
        self.assertEqual(status, 200)
        self.assertFalse(result["maintenance"]["enabled"])


if __name__ == "__main__":
    unittest.main()
