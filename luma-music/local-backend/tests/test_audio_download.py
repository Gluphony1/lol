from __future__ import annotations

import sys
import tempfile
import unittest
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
