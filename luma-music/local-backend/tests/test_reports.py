from __future__ import annotations

import base64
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
from types import SimpleNamespace
from unittest.mock import patch

BACKEND_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND_ROOT))

import server  # noqa: E402
from reporting import ReportAlreadyClaimedError, UserReportStore, normalize_submission  # noqa: E402


def payload(**overrides):
    value = {
        "category": "bug",
        "title": "Album cover is stretched",
        "description": "Opening this album makes the cover fill the whole page.",
        "pagePath": "/?view=albums&token=private",
    }
    value.update(overrides)
    return value


def tiny_jpeg(width=1, height=1):
    frame = b"\xff\xc0\x00\x11\x08" + height.to_bytes(2, "big") + width.to_bytes(2, "big") + b"\x03\x01\x11\x00\x02\x11\x00\x03\x11\x00"
    return b"\xff\xd8" + frame + b"\xff\xd9"


class ReportValidationTests(unittest.TestCase):
    def test_normalizes_category_and_keeps_only_same_site_path(self):
        result = normalize_submission(payload(category="Suggestion", pagePath="/albums/abc?token=secret#cover"))
        self.assertEqual(result["category"], "suggestion")
        self.assertEqual(result["pagePath"], "/albums/abc")

    def test_rejects_short_or_unknown_report_data(self):
        with self.assertRaisesRegex(ValueError, "short title"):
            normalize_submission(payload(title="broken"))
        with self.assertRaisesRegex(ValueError, "Describe what happened"):
            normalize_submission(payload(description="No funciona"))
        with self.assertRaisesRegex(ValueError, "Choose whether"):
            normalize_submission(payload(category="unrelated"))

    def test_rejects_honeypot_and_external_page_urls(self):
        with self.assertRaisesRegex(ValueError, "could not be submitted"):
            normalize_submission(payload(contact="spam link"))
        self.assertEqual(normalize_submission(payload(pagePath="https://other.example/"))["pagePath"], "/")

    def test_screenshot_type_signature_and_size_are_checked(self):
        valid_jpeg = tiny_jpeg()
        data_url = "data:image/jpeg;base64," + base64.b64encode(valid_jpeg).decode("ascii")
        self.assertEqual(normalize_submission(payload(screenshot=data_url))["screenshotBytes"], valid_jpeg)

        mislabeled = "data:image/jpeg;base64," + base64.b64encode(b"<svg></svg>").decode("ascii")
        with self.assertRaisesRegex(ValueError, "does not match"):
            normalize_submission(payload(screenshot=mislabeled))

        oversized = tiny_jpeg() + b"x" * (280 * 1024)
        oversized_url = "data:image/jpeg;base64," + base64.b64encode(oversized).decode("ascii")
        with self.assertRaisesRegex(ValueError, "smaller than 280 KB"):
            normalize_submission(payload(screenshot=oversized_url))

        huge_dimensions = tiny_jpeg(width=9000, height=9000)
        huge_url = "data:image/jpeg;base64," + base64.b64encode(huge_dimensions).decode("ascii")
        with self.assertRaisesRegex(ValueError, "excessive image dimensions"):
            normalize_submission(payload(screenshot=huge_url))


class ReportStoreTests(unittest.TestCase):
    def test_local_store_submit_detail_review_and_list_without_attachment_data(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            store = UserReportStore(Path(temp_dir) / "reports.json")
            normalized = normalize_submission(payload())
            report = store.create(normalized, "", "Listener", "", lambda: None)
            self.assertEqual(report["status"], "new")
            self.assertFalse(report["hasScreenshot"])

            listed = store.list(100, "new", "", lambda: None)
            self.assertEqual(len(listed), 1)
            self.assertNotIn("screenshot", listed[0])

            claimed = store.claim(report["id"], "owner@example.test", "", lambda: None)
            self.assertEqual(claimed["status"], "reviewing")
            self.assertEqual(claimed["claimedBy"], "owner@example.test")
            reviewed = store.update(report["id"], "duplicate", "Same report", "owner@example.test", "", lambda: None)
            self.assertEqual(reviewed["status"], "duplicate")
            self.assertEqual(reviewed["adminNote"], "Same report")
            self.assertEqual(store.list(100, "new", "", lambda: None), [])
            self.assertEqual(store.get(report["id"], "", lambda: None)["status"], "duplicate")

    def test_claim_is_exclusive_and_only_reviewer_can_release_or_update(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            store = UserReportStore(Path(temp_dir) / "reports.json")
            report = store.create(normalize_submission(payload()), "", "Listener", "", lambda: None)
            owned = store.claim(report["id"], "first@example.test", "", lambda: None)
            self.assertEqual(owned["claimedBy"], "first@example.test")
            with self.assertRaisesRegex(ReportAlreadyClaimedError, "already being handled"):
                store.claim(report["id"], "second@example.test", "", lambda: None)
            with self.assertRaisesRegex(ReportAlreadyClaimedError, "assigned to"):
                store.release(report["id"], "second@example.test", "", lambda: None)
            with self.assertRaisesRegex(ReportAlreadyClaimedError, "assigned to"):
                store.update(report["id"], "accepted", "", "second@example.test", "", lambda: None)

            released = store.release(report["id"], "first@example.test", "", lambda: None)
            self.assertEqual(released["claimedBy"], "")
            claimed_by_second = store.claim(report["id"], "second@example.test", "", lambda: None)
            self.assertEqual(claimed_by_second["claimedBy"], "second@example.test")

    def test_admin_inbox_requires_google_session_and_allowlisted_email(self):
        with patch.dict("os.environ", {"LUMA_REPORT_ADMIN_EMAILS": "owner@example.test"}), \
             patch.object(server, "google_session_sub", return_value="google-sub"), \
             patch.object(server, "google_identity_for_sub", return_value={"email": "OWNER@example.test"}):
            self.assertEqual(server.report_admin_email("luma-session=token"), "owner@example.test")

        with patch.dict("os.environ", {"LUMA_REPORT_ADMIN_EMAILS": ""}), \
             patch.object(server, "google_session_sub", return_value="google-sub"), \
             patch.object(server, "google_identity_for_sub", return_value=None):
            self.assertEqual(server.report_admin_email("luma-session=token"), "")

    def test_submission_rate_limit_is_per_device_key(self):
        limiter = server.RequestRateLimiter(window_seconds=3600, max_buckets=1024)
        with patch.object(server, "_report_rate", limiter):
            for _ in range(5):
                self.assertTrue(server.report_submission_allowed("device:one"))
            self.assertFalse(server.report_submission_allowed("device:one"))
            self.assertTrue(server.report_submission_allowed("device:two"))

    def test_request_rate_limit_checks_device_and_shared_ip_atomically(self):
        limiter = server.RequestRateLimiter(window_seconds=60, max_buckets=32)
        for device in ("device:one", "device:two", "device:three", "device:four"):
            self.assertTrue(limiter.allow_many([(device, 2), ("ip:shared", 4)], "GET:/search"))

        self.assertFalse(limiter.allow_many([("device:five", 2), ("ip:shared", 4)], "GET:/search"))
        # A rejected request must not consume the device bucket before the
        # shared IP bucket is checked.
        self.assertTrue(limiter.allow_many([("device:five", 2), ("ip:other", 4)], "GET:/search"))

    def test_client_request_limits_include_shared_ip_even_with_device_ids(self):
        shared_ip = "198.51.100.24"
        first = SimpleNamespace(
            headers={"X-Luma-Client-IP": shared_ip, "X-Luma-Device-ID": "11111111-1111-4111-8111-111111111111", "X-Luma-Proxy-Secret": "test-proxy-secret"},
            client_address=("127.0.0.1", 1),
        )
        second = SimpleNamespace(
            headers={"X-Luma-Client-IP": shared_ip, "X-Luma-Device-ID": "22222222-2222-4222-8222-222222222222", "X-Luma-Proxy-Secret": "test-proxy-secret"},
            client_address=("127.0.0.1", 2),
        )
        first.trusted_client_ip = lambda: server.LumaHandler.trusted_client_ip(first)
        second.trusted_client_ip = lambda: server.LumaHandler.trusted_client_ip(second)

        with patch.object(server, "BACKEND_PROXY_SECRET", "test-proxy-secret"):
            first_limits = server.LumaHandler.client_rate_limits(first, 100)
            second_limits = server.LumaHandler.client_rate_limits(second, 100)

        self.assertNotEqual(first_limits[0][0], second_limits[0][0])
        self.assertEqual(first_limits[1], (f"ip:{shared_ip}", 400))
        self.assertEqual(second_limits[1], (f"ip:{shared_ip}", 400))


class ReportApiRouteTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        root = Path(self.temp_dir.name)
        self.patches = [
            patch.object(server, "DATABASE_URL", ""),
            patch.object(server, "PROFILE_PATH", root / "profile.json"),
            patch.object(server, "_report_store", UserReportStore(root / "reports.json")),
            patch.object(server, "_request_rate", server.RequestRateLimiter(window_seconds=60, max_buckets=4096)),
            patch.object(server, "_report_rate", server.RequestRateLimiter(window_seconds=3600, max_buckets=1024)),
            patch.dict("os.environ", {"LUMA_REPORT_ADMIN_EMAILS": "maintainer@example.test,reviewer@example.test"}),
        ]
        for item in self.patches:
            item.start()
        self.httpd = ThreadingHTTPServer(("127.0.0.1", 0), server.LumaHandler)
        self.thread = threading.Thread(target=self.httpd.serve_forever, daemon=True)
        self.thread.start()
        host, port = self.httpd.server_address
        self.origin = f"http://{host}:{port}"
        self.device_id = str(uuid.uuid4())

    def tearDown(self):
        self.httpd.shutdown()
        self.httpd.server_close()
        self.thread.join(timeout=2)
        for item in reversed(self.patches):
            item.stop()
        self.temp_dir.cleanup()

    def request(self, path: str, method: str = "GET", payload=None, cookie: str = ""):
        headers = {"Origin": "http://localhost:8787", "X-Luma-Device-ID": self.device_id}
        if cookie:
            headers["Cookie"] = cookie
        data = None
        if payload is not None:
            data = json.dumps(payload).encode("utf-8")
            headers["Content-Type"] = "application/json"
        request = urllib.request.Request(self.origin + path, data=data, headers=headers, method=method)
        with urllib.request.urlopen(request, timeout=3) as response:
            return response.status, json.loads(response.read().decode("utf-8"))

    def test_submission_is_public_but_inbox_and_status_changes_require_admin(self):
        status, created = self.request("/reports", method="POST", payload=payload())
        report_id = created["report"]["id"]
        self.assertEqual(status, 201)

        status, access = self.request("/reports?mode=access")
        self.assertEqual(status, 200)
        self.assertFalse(access["isAdmin"])
        with self.assertRaises(urllib.error.HTTPError) as denied:
            self.request("/reports")
        self.assertEqual(denied.exception.code, 403)

        server.save_google_account(
            {"sub": "report-maintainer", "email": "maintainer@example.test", "name": "Maintainer", "picture": ""},
            "192.0.2.10",
        )
        session = server.create_google_session("report-maintainer")
        cookie = f"{server.GOOGLE_SESSION_COOKIE}={session}"
        status, session_state = self.request("/google-session", cookie=cookie)
        self.assertTrue(session_state["authenticated"])
        self.assertEqual(session_state["email"], "maintainer@example.test")
        status, access = self.request("/reports?mode=access", cookie=cookie)
        self.assertTrue(access["isAdmin"])
        status, inbox = self.request("/reports", cookie=cookie)
        self.assertEqual(inbox["reports"][0]["id"], report_id)

        status, detail = self.request(f"/reports/{report_id}", cookie=cookie)
        self.assertEqual(detail["report"]["title"], "Album cover is stretched")
        status, claimed = self.request("/reports/admin", method="POST", cookie=cookie, payload={
            "action": "claim", "id": report_id,
        })
        self.assertEqual(claimed["report"]["status"], "reviewing")
        self.assertEqual(claimed["report"]["claimedBy"], "maintainer@example.test")

        server.save_google_account(
            {"sub": "report-reviewer", "email": "reviewer@example.test", "name": "Reviewer", "picture": ""},
            "192.0.2.11",
        )
        reviewer_session = server.create_google_session("report-reviewer")
        reviewer_cookie = f"{server.GOOGLE_SESSION_COOKIE}={reviewer_session}"
        with self.assertRaises(urllib.error.HTTPError) as conflict:
            self.request("/reports/admin", method="POST", cookie=reviewer_cookie, payload={
                "action": "claim", "id": report_id,
            })
        self.assertEqual(conflict.exception.code, 409)
        conflict_payload = json.loads(conflict.exception.read().decode("utf-8"))
        self.assertEqual(conflict_payload["code"], "report_claim_conflict")

        status, updated = self.request("/reports/admin", method="POST", cookie=cookie, payload={
            "action": "update", "id": report_id, "status": "accepted", "adminNote": "Reproduced on Luma.",
        })
        self.assertEqual(updated["report"]["status"], "accepted")
        self.assertEqual(updated["report"]["adminNote"], "Reproduced on Luma.")
        status, released = self.request("/reports/admin", method="POST", cookie=cookie, payload={
            "action": "release", "id": report_id,
        })
        self.assertEqual(released["report"]["claimedBy"], "")
        status, reassigned = self.request("/reports/admin", method="POST", cookie=reviewer_cookie, payload={
            "action": "claim", "id": report_id,
        })
        self.assertEqual(reassigned["report"]["claimedBy"], "reviewer@example.test")


if __name__ == "__main__":
    unittest.main()
