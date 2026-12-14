from __future__ import annotations

import uuid
import unittest
from email.message import Message
from pathlib import Path
import sys
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import server


class TrustedProxyTests(unittest.TestCase):
    def handler(self, headers: dict[str, str] | None = None):
        instance = object.__new__(server.LumaHandler)
        instance.headers = Message()
        for name, value in (headers or {}).items():
            instance.headers[name] = value
        instance.client_address = ("198.51.100.17", 45678)
        return instance

    def test_untrusted_forwarded_ip_is_ignored(self):
        device_id = str(uuid.uuid4())
        request = self.handler({
            "X-Luma-Client-IP": "203.0.113.99",
            "X-Luma-Device-ID": device_id,
            "X-Luma-Proxy-Secret": "attacker-controlled",
        })

        with patch.object(server, "BACKEND_PROXY_SECRET", "trusted-secret-value-with-enough-entropy"):
            self.assertEqual(request.trusted_client_ip(), "198.51.100.17")
            self.assertEqual(
                request.client_rate_limits(10),
                [(f"device:{device_id}", 10), ("ip:198.51.100.17", 40)],
            )

    def test_authenticated_web_proxy_may_forward_client_ip(self):
        request = self.handler({
            "X-Luma-Client-IP": "203.0.113.99",
            "X-Luma-Proxy-Secret": "trusted-secret-value-with-enough-entropy",
        })

        with patch.object(server, "BACKEND_PROXY_SECRET", "trusted-secret-value-with-enough-entropy"):
            self.assertEqual(request.trusted_client_ip(), "203.0.113.99")
            self.assertEqual(request.client_rate_limits(10), [("ip:203.0.113.99", 10)])

    def test_forwarded_ip_is_ignored_when_proxy_secret_is_not_configured(self):
        request = self.handler({
            "X-Luma-Client-IP": "203.0.113.99",
            "X-Luma-Proxy-Secret": "trusted-secret-value-with-enough-entropy",
        })

        with patch.object(server, "BACKEND_PROXY_SECRET", ""):
            self.assertEqual(request.trusted_client_ip(), "198.51.100.17")


if __name__ == "__main__":
    unittest.main()
