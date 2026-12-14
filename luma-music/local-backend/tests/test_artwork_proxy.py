from __future__ import annotations

import sys
import unittest
import urllib.request
from pathlib import Path


BACKEND_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND_ROOT))

import server  # noqa: E402


class ArtworkProxyTests(unittest.TestCase):
    def test_artwork_url_requires_https_known_host_and_default_port(self) -> None:
        accepted = (
            "https://yt3.googleusercontent.com/avatar=w320-h320-l90-rj",
            "https://lh3.googleusercontent.com/album-cover",
            "https://i.ytimg.com:443/vi/example/hqdefault.jpg",
        )
        rejected = (
            "http://i.ytimg.com/vi/example/hqdefault.jpg",
            "https://127.0.0.1/latest/meta-data",
            "https://attacker.example/image.jpg",
            "https://lh3.googleusercontent.com.attacker.example/image.jpg",
            "https://user:pass@lh3.googleusercontent.com/image.jpg",
            "https://lh3.googleusercontent.com:8443/image.jpg",
            "https://lh3.googleusercontent.com:invalid/image.jpg",
        )

        for value in accepted:
            with self.subTest(value=value):
                self.assertTrue(server.is_allowed_artwork_url(value))
        for value in rejected:
            with self.subTest(value=value):
                self.assertFalse(server.is_allowed_artwork_url(value))

    def test_redirect_handler_rejects_untrusted_destination_before_following(self) -> None:
        handler = server.SafeArtworkRedirectHandler()
        request = urllib.request.Request("https://i.ytimg.com/vi/example/hqdefault.jpg")

        redirected = handler.redirect_request(
            request,
            None,
            302,
            "Found",
            {},
            "http://127.0.0.1:8765/admin",
        )

        self.assertIsNone(redirected)

    def test_redirect_handler_allows_https_redirects_between_catalog_image_hosts(self) -> None:
        handler = server.SafeArtworkRedirectHandler()
        request = urllib.request.Request("https://i.ytimg.com/vi/example/hqdefault.jpg")

        redirected = handler.redirect_request(
            request,
            None,
            302,
            "Found",
            {},
            "https://lh3.googleusercontent.com/album-cover",
        )

        self.assertIsNotNone(redirected)
        assert redirected is not None
        self.assertEqual(redirected.full_url, "https://lh3.googleusercontent.com/album-cover")


if __name__ == "__main__":
    unittest.main()
