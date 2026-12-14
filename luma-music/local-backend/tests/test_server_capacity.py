from __future__ import annotations

import json
import sys
import threading
import unittest
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler
from pathlib import Path


BACKEND_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND_ROOT))

import server  # noqa: E402


class ServerCapacityTests(unittest.TestCase):
    def test_requests_over_capacity_receive_retryable_503(self) -> None:
        started = threading.Event()
        release = threading.Event()

        class BlockingHandler(BaseHTTPRequestHandler):
            def do_GET(self) -> None:
                started.set()
                release.wait(3)
                body = b"ok"
                self.send_response(200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *_: object) -> None:
                return

        httpd = server.LumaServer(
            ("127.0.0.1", 0),
            BlockingHandler,
            max_concurrent_requests=1,
        )
        server_thread = threading.Thread(target=httpd.serve_forever, daemon=True)
        server_thread.start()
        base_url = f"http://127.0.0.1:{httpd.server_address[1]}"
        first_result: list[bytes] = []

        def request_first_slot() -> None:
            with urllib.request.urlopen(f"{base_url}/first", timeout=4) as response:
                first_result.append(response.read())

        first_request = threading.Thread(target=request_first_slot, daemon=True)
        first_request.start()
        try:
            self.assertTrue(started.wait(1), "the first request did not occupy the only slot")
            busy_request = urllib.request.Request(
                f"{base_url}/second",
                data=b"{}",
                method="POST",
            )
            with self.assertRaises(urllib.error.HTTPError) as raised:
                urllib.request.urlopen(busy_request, timeout=2)

            response = raised.exception
            payload = json.loads(response.read().decode("utf-8"))
            self.assertEqual(response.code, 503)
            self.assertEqual(response.headers.get("Retry-After"), "2")
            self.assertEqual(payload["code"], "service_busy")
        finally:
            release.set()
            first_request.join(timeout=4)
            httpd.shutdown()
            httpd.server_close()
            server_thread.join(timeout=2)

        self.assertFalse(first_request.is_alive())
        self.assertEqual(first_result, [b"ok"])


if __name__ == "__main__":
    unittest.main()
