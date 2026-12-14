from __future__ import annotations

import io
import http.client
import sys
import tempfile
import threading
import unittest
import urllib.error
from pathlib import Path
from unittest.mock import patch


BACKEND_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND_ROOT))

import server  # noqa: E402


class FakeYoutubeDL:
    options: dict[str, object] = {}
    urls: list[str] = []

    def __init__(self, options: dict[str, object]) -> None:
        type(self).options = options

    def __enter__(self) -> FakeYoutubeDL:
        return self

    def __exit__(self, *_: object) -> None:
        return None

    def download(self, urls: list[str]) -> int:
        type(self).urls = urls
        template = str(type(self).options["outtmpl"])
        destination = Path(template.replace("%(ext)s", "webm"))
        destination.write_bytes(b"audio")
        return 0


class AudioDownloadTests(unittest.TestCase):
    def test_uses_range_aware_downloader_for_selected_audio_url(self) -> None:
        progress_hook = lambda _status: None
        resolved = {
            "url": "https://audio.example.test/signed-stream",
            "headers": {"User-Agent": "Luma test"},
        }

        with tempfile.TemporaryDirectory() as directory:
            with patch.object(server.yt_dlp, "YoutubeDL", FakeYoutubeDL):
                audio_file = server.download_audio_to_file(
                    resolved, Path(directory), progress_hook
                )

            self.assertEqual(audio_file.read_bytes(), b"audio")
            self.assertEqual(FakeYoutubeDL.urls, [resolved["url"]])
            self.assertEqual(
                FakeYoutubeDL.options["http_chunk_size"],
                server.DOWNLOAD_HTTP_CHUNK_SIZE,
            )
            self.assertEqual(FakeYoutubeDL.options["http_headers"], resolved["headers"])
            self.assertIs(FakeYoutubeDL.options["progress_hooks"][0], progress_hook)
            self.assertFalse(FakeYoutubeDL.options["skip_download"])

    def test_proxy_refreshes_expired_signed_url_before_catalog_fallback(self) -> None:
        video_id = "expired001"
        stale = {
            "url": "https://audio.example.test/expired",
            "headers": {},
            "contentType": "audio/webm",
            "_sourceVideoId": video_id,
        }
        refreshed = {
            "url": "https://audio.example.test/refreshed",
            "headers": {},
            "contentType": "audio/webm",
            "_sourceVideoId": video_id,
        }

        class FakeResponse:
            status = 206
            headers = {"Content-Type": "audio/webm", "Content-Length": "5"}

            def __init__(self) -> None:
                self.chunks = [b"audio", b""]

            def getcode(self) -> int:
                return self.status

            def read1(self, _size: int) -> bytes:
                return self.chunks.pop(0)

            def read(self, _size: int = -1) -> bytes:
                return self.read1(_size)

            def close(self) -> None:
                return None

        handler = object.__new__(server.LumaHandler)
        handler.headers = {"Range": "bytes=0-4"}
        handler.wfile = io.BytesIO()
        handler.send_response = unittest.mock.Mock()
        handler.send_header = unittest.mock.Mock()
        handler.end_headers = unittest.mock.Mock()
        handler.cors_headers = unittest.mock.Mock()

        expired = urllib.error.HTTPError(stale["url"], 403, "expired", {}, None)
        with (
            patch.object(server, "resolve_audio", side_effect=[stale, refreshed]) as resolve,
            patch.object(server.urllib.request, "urlopen", side_effect=[expired, FakeResponse()]) as open_url,
            patch.object(server, "album_track_audio_fallback_candidates", return_value=[]) as fallbacks,
        ):
            handler.proxy_audio(video_id)

        self.assertEqual(resolve.call_count, 2)
        self.assertEqual(open_url.call_count, 2)
        self.assertEqual(open_url.call_args_list[1].args[0].full_url, refreshed["url"])
        fallbacks.assert_not_called()
        handler.send_response.assert_called_once_with(206)
        self.assertEqual(handler.wfile.getvalue(), b"audio")

    def test_stream_returns_retryable_json_when_upstream_is_rate_limited(self) -> None:
        video_id = "limited001"
        resolved = {
            "url": "https://audio.example.test/rate-limited",
            "headers": {},
            "contentType": "audio/webm",
        }
        upstream_error = urllib.error.HTTPError(
            resolved["url"],
            429,
            "Too Many Requests",
            {"Content-Type": "text/html", "Retry-After": "30"},
            io.BytesIO(b"upstream error page"),
        )
        handler = object.__new__(server.LumaHandler)
        handler.headers = {"Range": "bytes=0-1023"}
        handler.wfile = io.BytesIO()
        handler.send_response = unittest.mock.Mock()
        handler.send_header = unittest.mock.Mock()
        handler.end_headers = unittest.mock.Mock()
        handler.cors_headers = unittest.mock.Mock()
        handler.send_json = unittest.mock.Mock()

        with (
            patch.object(server, "resolve_audio", return_value=resolved),
            patch.object(server.urllib.request, "urlopen", side_effect=upstream_error),
        ):
            handler.proxy_audio(video_id)

        handler.send_json.assert_called_once()
        status, payload = handler.send_json.call_args.args[:2]
        self.assertEqual(status, 429)
        self.assertEqual(payload["code"], "source_rate_limited")
        self.assertEqual(handler.wfile.getvalue(), b"")

    def test_stream_never_forwards_provider_404_page_as_audio(self) -> None:
        video_id = "missing001"
        resolved = {
            "url": "https://audio.example.test/missing",
            "headers": {},
            "contentType": "audio/webm",
        }
        upstream_error = urllib.error.HTTPError(
            resolved["url"],
            404,
            "Not Found",
            {"Content-Type": "text/html"},
            io.BytesIO(b"provider error page"),
        )
        handler = object.__new__(server.LumaHandler)
        handler.headers = {"Range": "bytes=0-1023"}
        handler.wfile = io.BytesIO()
        handler.send_response = unittest.mock.Mock()
        handler.send_header = unittest.mock.Mock()
        handler.end_headers = unittest.mock.Mock()
        handler.cors_headers = unittest.mock.Mock()
        handler.send_json = unittest.mock.Mock()

        with (
            patch.object(server, "resolve_audio", return_value=resolved),
            patch.object(server.urllib.request, "urlopen", side_effect=upstream_error),
        ):
            handler.proxy_audio(video_id)

        handler.send_json.assert_called_once()
        status, payload = handler.send_json.call_args.args[:2]
        self.assertEqual(status, 502)
        self.assertEqual(payload["code"], "source_unavailable")
        self.assertEqual(handler.wfile.getvalue(), b"")

    def test_stream_preserves_empty_range_not_satisfiable_response(self) -> None:
        video_id = "rangefail001"
        resolved = {
            "url": "https://audio.example.test/range",
            "headers": {},
            "contentType": "audio/webm",
        }
        upstream_error = urllib.error.HTTPError(
            resolved["url"],
            416,
            "Range Not Satisfiable",
            {"Content-Type": "text/html", "Content-Range": "bytes */2048"},
            io.BytesIO(b"provider error page"),
        )
        handler = object.__new__(server.LumaHandler)
        handler.headers = {"Range": "bytes=4096-"}
        handler.wfile = io.BytesIO()
        handler.send_response = unittest.mock.Mock()
        handler.send_header = unittest.mock.Mock()
        handler.end_headers = unittest.mock.Mock()
        handler.cors_headers = unittest.mock.Mock()

        with (
            patch.object(server, "resolve_audio", return_value=resolved),
            patch.object(server.urllib.request, "urlopen", side_effect=upstream_error),
        ):
            handler.proxy_audio(video_id)

        handler.send_response.assert_called_once_with(416)
        handler.send_header.assert_any_call("Content-Range", "bytes */2048")
        handler.send_header.assert_any_call("Content-Length", "0")
        self.assertEqual(handler.wfile.getvalue(), b"")

    def test_midstream_upstream_failure_closes_partial_audio_without_appending_json(self) -> None:
        video_id = "streamcut001"
        resolved = {
            "url": "https://audio.example.test/interrupted",
            "headers": {},
            "contentType": "audio/webm",
        }

        class InterruptedResponse:
            status = 200
            headers = {"Content-Type": "audio/webm", "Content-Length": "12"}

            def __init__(self) -> None:
                self.chunks = [b"partial"]

            def getcode(self) -> int:
                return self.status

            def read1(self, _size: int) -> bytes:
                if self.chunks:
                    return self.chunks.pop(0)
                raise urllib.error.URLError("upstream connection reset")

            def read(self, _size: int = -1) -> bytes:
                return self.read1(_size)

            def close(self) -> None:
                return None

        handler = object.__new__(server.LumaHandler)
        handler.headers = {}
        handler.wfile = io.BytesIO()
        handler.send_response = unittest.mock.Mock()
        handler.send_header = unittest.mock.Mock()
        handler.end_headers = unittest.mock.Mock()
        handler.cors_headers = unittest.mock.Mock()
        handler.send_json = unittest.mock.Mock()

        with (
            patch.object(server, "resolve_audio", return_value=resolved),
            patch.object(server.urllib.request, "urlopen", return_value=InterruptedResponse()),
        ):
            handler.proxy_audio(video_id)

        handler.send_response.assert_called_once_with(200)
        handler.send_json.assert_not_called()
        self.assertEqual(handler.wfile.getvalue(), b"partial")
        self.assertTrue(handler.close_connection)

    def test_http_stream_cut_returns_truncated_audio_and_no_second_response(self) -> None:
        video_id = "streamcut01"

        class InterruptedResponse:
            status = 200
            headers = {"Content-Type": "audio/webm", "Content-Length": "12"}

            def __init__(self) -> None:
                self.chunks = [b"partial"]

            def getcode(self) -> int:
                return self.status

            def read1(self, _size: int) -> bytes:
                if self.chunks:
                    return self.chunks.pop(0)
                raise urllib.error.URLError("upstream connection reset")

            def read(self, _size: int = -1) -> bytes:
                return self.read1(_size)

            def close(self) -> None:
                return None

        httpd = server.LumaServer(("127.0.0.1", 0), server.LumaHandler)
        thread = threading.Thread(target=httpd.serve_forever, daemon=True)
        thread.start()
        connection = http.client.HTTPConnection("127.0.0.1", httpd.server_address[1], timeout=3)
        try:
            with (
                patch.object(server, "resolve_audio", return_value={"url": "https://audio.example.test/interrupted", "headers": {}, "contentType": "audio/webm"}),
                patch.object(server.urllib.request, "urlopen", return_value=InterruptedResponse()),
                patch.object(server, "register_playback_audio_fallback_context"),
            ):
                connection.request("GET", f"/stream?id={video_id}")
                response = connection.getresponse()
                self.assertEqual(response.status, 200)
                with self.assertRaises(http.client.IncompleteRead) as raised:
                    response.read()
                self.assertEqual(raised.exception.partial, b"partial")
        finally:
            connection.close()
            httpd.shutdown()
            httpd.server_close()
            thread.join(timeout=3)

    def test_short_upstream_body_closes_keepalive_connection(self) -> None:
        video_id = "shortbody001"

        class ShortResponse:
            status = 200
            headers = {"Content-Type": "audio/webm", "Content-Length": "12"}

            def __init__(self) -> None:
                self.chunks = [b"partial", b""]

            def getcode(self) -> int:
                return self.status

            def read1(self, _size: int) -> bytes:
                return self.chunks.pop(0)

            def read(self, _size: int = -1) -> bytes:
                return self.read1(_size)

            def close(self) -> None:
                return None

        handler = object.__new__(server.LumaHandler)
        handler.headers = {}
        handler.wfile = io.BytesIO()
        handler.send_response = unittest.mock.Mock()
        handler.send_header = unittest.mock.Mock()
        handler.end_headers = unittest.mock.Mock()
        handler.cors_headers = unittest.mock.Mock()

        with (
            patch.object(server, "resolve_audio", return_value={"url": "https://audio.example.test/short", "headers": {}, "contentType": "audio/webm"}),
            patch.object(server.urllib.request, "urlopen", return_value=ShortResponse()),
        ):
            handler.proxy_audio(video_id)

        self.assertEqual(handler.wfile.getvalue(), b"partial")
        self.assertTrue(handler.close_connection)

    def test_stream_without_content_length_uses_connection_close_framing(self) -> None:
        class ChunkedResponse:
            status = 200
            headers = {"Content-Type": "audio/webm", "Transfer-Encoding": "chunked"}

            def __init__(self) -> None:
                self.chunks = [b"audio", b""]

            def getcode(self) -> int:
                return self.status

            def read1(self, _size: int) -> bytes:
                return self.chunks.pop(0)

            def read(self, _size: int = -1) -> bytes:
                return self.read1(_size)

            def close(self) -> None:
                return None

        handler = object.__new__(server.LumaHandler)
        handler.headers = {}
        handler.wfile = io.BytesIO()
        handler.send_response = unittest.mock.Mock()
        handler.send_header = unittest.mock.Mock()
        handler.end_headers = unittest.mock.Mock()
        handler.cors_headers = unittest.mock.Mock()

        with (
            patch.object(server, "resolve_audio", return_value={"url": "https://audio.example.test/chunked", "headers": {}, "contentType": "audio/webm"}),
            patch.object(server.urllib.request, "urlopen", return_value=ChunkedResponse()),
        ):
            handler.proxy_audio("chunked001")

        handler.send_header.assert_any_call("Connection", "close")
        self.assertTrue(handler.close_connection)
        self.assertEqual(handler.wfile.getvalue(), b"audio")

    def test_refresh_probe_keeps_rate_limit_distinct_from_missing_audio(self) -> None:
        resolved = {
            "url": "https://audio.example.test/rate-limited",
            "headers": {},
            "contentType": "audio/webm",
        }
        upstream_error = urllib.error.HTTPError(
            resolved["url"],
            429,
            "Too Many Requests",
            {"Retry-After": "45"},
            io.BytesIO(),
        )

        with (
            patch.object(server.urllib.request, "urlopen", side_effect=upstream_error),
            self.assertRaises(server.AudioSourceTemporaryError) as raised,
        ):
            server.probe_audio_source(resolved)

        self.assertEqual(raised.exception.status, 429)
        self.assertEqual(raised.exception.retry_after, "45")

    def test_refresh_probe_classifies_provider_verification_challenge(self) -> None:
        resolved = {
            "url": "https://audio.example.test/challenge",
            "headers": {},
            "contentType": "audio/webm",
        }
        upstream_error = urllib.error.HTTPError(
            resolved["url"],
            403,
            "Forbidden",
            {"Content-Type": "text/html"},
            io.BytesIO(b"Sign in to confirm you're not a bot"),
        )

        with (
            patch.object(server.urllib.request, "urlopen", side_effect=upstream_error),
            self.assertRaises(server.AudioSourceAuthenticationRequired) as raised,
        ):
            server.probe_audio_source(resolved)

        failure = server.audio_source_failure_response(raised.exception)
        self.assertIsNotNone(failure)
        self.assertEqual(failure[1]["code"], "source_authentication_required")
        self.assertNotIn("not a bot", failure[1]["error"])

    def test_refresh_probe_marks_expired_signed_url_for_same_track_retry(self) -> None:
        resolved = {
            "url": "https://audio.example.test/expired",
            "headers": {},
            "contentType": "audio/webm",
        }
        upstream_error = urllib.error.HTTPError(
            resolved["url"],
            410,
            "Gone",
            {"Content-Type": "text/html"},
            io.BytesIO(b"expired signed URL"),
        )

        with (
            patch.object(server.urllib.request, "urlopen", side_effect=upstream_error),
            self.assertRaises(server.AudioSourceExpiredUrl) as raised,
        ):
            server.probe_audio_source(resolved)

        self.assertEqual(raised.exception.status, 410)

    def test_refresh_re_resolves_the_same_track_before_album_fallback(self) -> None:
        video_id = "refresh001"
        stale = {
            "url": "https://audio.example.test/stale",
            "headers": {},
            "contentType": "audio/webm",
            "_sourceVideoId": video_id,
        }
        refreshed = {
            "url": "https://audio.example.test/refreshed",
            "headers": {},
            "contentType": "audio/webm",
            "_sourceVideoId": video_id,
        }

        with (
            patch.object(server, "resolve_audio", side_effect=[stale, refreshed]) as resolve,
            patch.object(
                server,
                "probe_audio_source",
                side_effect=[server.AudioSourceExpiredUrl(403), True],
            ) as probe,
            patch.object(server, "album_track_audio_fallback_candidates") as fallbacks,
        ):
            self.assertTrue(server.audio_source_is_playable(video_id))

        self.assertEqual(resolve.call_count, 2)
        self.assertEqual(probe.call_count, 2)
        fallbacks.assert_not_called()

    def test_stream_classifies_provider_verification_challenge(self) -> None:
        video_id = "challenge01"
        resolved = {
            "url": "https://audio.example.test/challenge",
            "headers": {},
            "contentType": "audio/webm",
        }
        upstream_error = urllib.error.HTTPError(
            resolved["url"],
            403,
            "Forbidden",
            {"Content-Type": "text/html"},
            io.BytesIO(b"Sign in to confirm you're not a bot"),
        )
        handler = object.__new__(server.LumaHandler)
        handler.headers = {"Range": "bytes=0-1023"}
        handler.wfile = io.BytesIO()
        handler.send_response = unittest.mock.Mock()
        handler.send_header = unittest.mock.Mock()
        handler.end_headers = unittest.mock.Mock()
        handler.cors_headers = unittest.mock.Mock()
        handler.send_json = unittest.mock.Mock()

        with (
            patch.object(server, "resolve_audio", return_value=resolved),
            patch.object(server.urllib.request, "urlopen", side_effect=upstream_error),
            patch.object(server, "album_track_audio_fallback_candidates") as fallbacks,
        ):
            handler.proxy_audio(video_id)

        status, payload = handler.send_json.call_args.args[:2]
        self.assertEqual(status, 502)
        self.assertEqual(payload["code"], "source_authentication_required")
        self.assertNotIn("not a bot", payload["error"])
        fallbacks.assert_not_called()
        self.assertEqual(handler.wfile.getvalue(), b"")

    def test_refresh_preserves_rate_limit_from_audio_resolution(self) -> None:
        error = urllib.error.HTTPError(
            "https://youtube.example.test/watch",
            429,
            "Too Many Requests",
            {"Retry-After": "35"},
            io.BytesIO(),
        )
        with (
            patch.object(server, "resolve_audio", side_effect=error),
            self.assertRaises(server.AudioSourceTemporaryError) as raised,
        ):
            server.audio_source_is_playable("limited002")

        self.assertEqual(raised.exception.status, 429)
        self.assertEqual(raised.exception.retry_after, "35")

    def test_audio_source_failure_mapping_distinguishes_provider_conditions(self) -> None:
        limited = urllib.error.HTTPError(
            "https://audio.example.test/limited",
            429,
            "Too Many Requests",
            {"Retry-After": "40"},
            io.BytesIO(),
        )
        self.assertEqual(
            server.audio_source_failure_response(limited),
            (429, {
                "error": "The audio source is temporarily rate-limited. Try again shortly.",
                "code": "source_rate_limited",
            }, {"Retry-After": "40"}),
        )

        outage = urllib.error.HTTPError(
            "https://audio.example.test/outage",
            503,
            "Service Unavailable",
            {},
            io.BytesIO(),
        )
        self.assertEqual(
            server.audio_source_failure_response(outage)[1]["code"],
            "source_temporarily_unavailable",
        )
        self.assertEqual(
            server.audio_source_failure_response(urllib.error.URLError("DNS failure"))[1]["code"],
            "source_temporarily_unavailable",
        )
        self.assertEqual(
            server.audio_source_failure_response(RuntimeError("Sign in to confirm you're not a bot"))[1]["code"],
            "source_authentication_required",
        )

    def test_audio_resolver_tries_catalog_fallback_after_provider_failures(self) -> None:
        video_id = "fallback001"

        class BrokenYoutubeDL:
            def __init__(self, _options: dict[str, object]) -> None:
                pass

            def __enter__(self) -> BrokenYoutubeDL:
                return self

            def __exit__(self, *_: object) -> None:
                return None

            def extract_info(self, *_: object, **__: object) -> dict[str, object]:
                raise RuntimeError("YouTube extraction failed")

        fallback = {
            "url": "https://audio.example.test/catalog-fallback",
            "headers": {},
            "contentType": "audio/mp4",
        }
        server._cache.pop(video_id, None)
        try:
            with (
                patch.object(server.yt_dlp, "YoutubeDL", BrokenYoutubeDL),
                patch.object(server.urllib.request, "urlopen", side_effect=server.urllib.error.URLError("Piped unavailable")),
                patch.object(server, "resolve_search_album_audio_fallback", return_value=fallback) as search_fallback,
                patch.object(server, "resolve_album_track_audio_fallback", return_value=None) as album_fallback,
            ):
                resolved = server.resolve_audio(video_id)

            self.assertEqual(resolved, fallback)
            search_fallback.assert_called_once()
            album_fallback.assert_not_called()
        finally:
            server._cache.pop(video_id, None)

    def test_rejects_empty_downloader_output(self) -> None:
        class EmptyYoutubeDL(FakeYoutubeDL):
            def download(self, urls: list[str]) -> int:
                type(self).urls = urls
                return 0

        with tempfile.TemporaryDirectory() as directory:
            with patch.object(server.yt_dlp, "YoutubeDL", EmptyYoutubeDL):
                with self.assertRaisesRegex(RuntimeError, "empty download"):
                    server.download_audio_to_file(
                        {"url": "https://audio.example.test/song", "headers": {}},
                        Path(directory),
                        lambda _status: None,
                    )


if __name__ == "__main__":
    unittest.main()
