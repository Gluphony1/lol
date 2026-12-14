from __future__ import annotations

import sys
import threading
import time
import unittest
from concurrent.futures import Future
from pathlib import Path
from unittest.mock import patch


BACKEND_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND_ROOT))

import server  # noqa: E402


class BackendResourceBoundTests(unittest.TestCase):
    def test_search_audio_prewarm_queue_is_bounded_and_releases_slots(self) -> None:
        class DeferredExecutor:
            def __init__(self) -> None:
                self.jobs: list[object] = []

            def submit(self, function: object) -> Future[None]:
                self.jobs.append(function)
                return Future()

        executor = DeferredExecutor()
        inflight: dict[str, Future[dict[str, object] | None]] = {}
        with (
            patch.object(server, "_search_audio_fallback_inflight", inflight),
            patch.object(server, "_cache_lock", threading.Lock()),
            patch.object(server, "_audio_fallback_executor", executor),
            patch.object(server, "MAX_AUDIO_FALLBACK_INFLIGHT", 16),
            patch.object(server, "warm_search_album_audio_fallback", return_value=None),
        ):
            for index in range(20):
                video_id = f"bound{index:06d}"
                self.assertEqual(len(video_id), 11)
                accepted = server.schedule_search_audio_fallback(video_id)
                self.assertEqual(accepted, index < 16)

            self.assertEqual(len(inflight), 16)
            self.assertEqual(len(executor.jobs), 16)
            self.assertTrue(server.schedule_search_audio_fallback("bound000000"))
            self.assertEqual(len(executor.jobs), 16)

            for job in executor.jobs:
                job()  # type: ignore[operator]

            self.assertEqual(inflight, {})

    def test_bounded_cache_evicts_oldest_timestamp(self) -> None:
        cache: dict[str, tuple[float, object]] = {
            "older": (1.0, object()),
            "newer": (2.0, object()),
        }

        server.store_bounded_cache_entry(cache, "latest", (3.0, object()), 2)

        self.assertEqual(set(cache), {"newer", "latest"})

    def test_per_video_resolution_locks_are_removed_after_use(self) -> None:
        keys = [f"resource-bound-{index}" for index in range(100)]
        for key in keys:
            with server.resolve_lock(key):
                pass

        self.assertTrue(all(key not in server._resolve_locks for key in keys))

    def test_concurrent_same_track_resolution_stays_serialized_and_cleans_up(self) -> None:
        key = "concurrent-resource-bound-track"
        worker_count = 6
        start = threading.Barrier(worker_count)
        state_lock = threading.Lock()
        active_workers = 0
        peak_workers = 0
        failures: list[BaseException] = []

        def worker() -> None:
            nonlocal active_workers, peak_workers
            try:
                start.wait(timeout=3)
                with server.resolve_lock(key):
                    with state_lock:
                        active_workers += 1
                        peak_workers = max(peak_workers, active_workers)
                    time.sleep(0.01)
                    with state_lock:
                        active_workers -= 1
            except BaseException as error:
                failures.append(error)

        threads = [threading.Thread(target=worker) for _ in range(worker_count)]
        for thread in threads:
            thread.start()
        for thread in threads:
            thread.join(timeout=4)

        self.assertFalse(any(thread.is_alive() for thread in threads))
        self.assertEqual(failures, [])
        self.assertEqual(peak_workers, 1)
        self.assertNotIn(key, server._resolve_locks)


if __name__ == "__main__":
    unittest.main()
