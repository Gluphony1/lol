from __future__ import annotations

import sys
import threading
import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from unittest.mock import patch


BACKEND_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND_ROOT))

import server  # noqa: E402


def track(
    video_id: str,
    title: str,
    artist: str,
    *,
    artists: list[str] | None = None,
    views: str | None = None,
) -> dict[str, object]:
    entry: dict[str, object] = {
        "resultType": "song",
        "videoId": video_id,
        "title": title,
        "artists": [{"name": name} for name in (artists or [artist])],
        "duration_seconds": 190,
    }
    if views is not None:
        entry["views"] = views
    return entry


class FakeMusicCatalog:
    def __init__(self) -> None:
        self.search_calls: list[tuple[str, str | None, int]] = []
        self.artist_calls: list[str] = []
        self.mixed_results = [
            track("pnd00000001", "Panda Eyes", "Alex Fay"),
            track("pnd00000002", "Panda Eyes", "Melatonin Owls"),
            track("pnd00000003", "Panda Eyes", "The Kroisos"),
            track("pnd00000004", "panda eyes", "dreaming of cali"),
            track("pnd00000005", "Despair", "Panda Eyes"),
            track("pnd00000006", "Euphoria", "Panda Eyes"),
            track("pnd00000007", "Highscore", "Panda Eyes"),
        ]

    def search(self, query: str, filter: str | None = None, limit: int = 20, **_: object) -> list[dict[str, object]]:
        self.search_calls.append((query, filter, limit))
        if filter == "songs":
            return [
                track(f"pnd{index:08d}", f"Panda track {index}", "Panda Eyes")
                for index in range(5, 30)
            ]
        if filter == "artists":
            return []
        return list(self.mixed_results)

    def get_artist(self, artist_id: str) -> dict[str, object]:
        self.artist_calls.append(artist_id)
        return {
            "name": "Example Artist",
            "albums": {"results": []},
            "songs": {"results": [track("exm00000001", "Example Hit", "Example Artist")]},
        }


class FakeSkrillexCatalog:
    def __init__(self) -> None:
        self.search_calls: list[tuple[str, str | None, int]] = []
        self.mixed_results: list[dict[str, object]] = [
            {
                "resultType": "artist",
                "title": "Skrillex",
                "browseId": "UCskrillexartist",
            },
            *[
                track(
                    f"srk{index:08d}",
                    f"Skrillex Remix {index:02d}",
                    "Skrillex",
                    views="1M",
                )
                for index in range(1, 25)
            ],
            track(
                "srk99999999",
                "Where Are Ü Now",
                "",
                artists=["Jack Ü", "Skrillex"],
                views="1.4B",
            ),
        ]

    def search(self, query: str, filter: str | None = None, limit: int = 20, **_: object) -> list[dict[str, object]]:
        self.search_calls.append((query, filter, limit))
        return list(self.mixed_results)

    def get_artist(self, artist_id: str) -> dict[str, object]:
        raise AssertionError(f"Unexpected artist shelf request: {artist_id}")


class FakeSparseArtistCatalog:
    def __init__(self) -> None:
        self.search_calls: list[tuple[str, str | None, int]] = []

    def search(self, query: str, filter: str | None = None, limit: int = 20, **_: object) -> list[dict[str, object]]:
        self.search_calls.append((query, filter, limit))
        return [
            {"resultType": "artist", "title": "Example Artist", "browseId": "UCexampleartist"},
            track("exm00000001", "Known Song", "Example Artist"),
        ]

    def get_artist(self, artist_id: str) -> dict[str, object]:
        raise AssertionError("Search should defer the full artist shelf until the artist page opens")


class FakeBrokenMoodCatalog:
    def __init__(self) -> None:
        self.search_calls: list[tuple[str, str | None, int]] = []

    def get_mood_playlists(self, params: str) -> list[dict[str, object]]:
        raise KeyError("navigationEndpoint")

    def get_mood_categories(self) -> dict[str, list[dict[str, str]]]:
        return {"Genres": [{"title": "Pop", "params": "pop-category-id"}]}

    def search(self, query: str, filter: str | None = None, limit: int = 20, **_: object) -> list[dict[str, object]]:
        self.search_calls.append((query, filter, limit))
        return [track("pop00000001", "Pop hit", "Pop Artist")]


class SearchOptimizationTests(unittest.TestCase):
    def setUp(self) -> None:
        self.catalog = FakeMusicCatalog()
        self.music_patch = patch.object(server, "_ytmusic", self.catalog)
        self.music_patch.start()
        server._search_cache.clear()
        server._artist_search_cache.clear()
        server._search_inflight.clear()
        server._mood_categories_cache = None
        server._mood_playlists_cache.clear()

    def tearDown(self) -> None:
        self.music_patch.stop()
        server._search_cache.clear()
        server._artist_search_cache.clear()
        server._search_inflight.clear()
        server._mood_categories_cache = None
        server._mood_playlists_cache.clear()

    def test_artist_name_in_credits_creates_clickable_result_and_ranks_artist_tracks_first(self) -> None:
        payload = server._search_bundle_uncached("Panda Eyes", track_limit=24, entity_limit=12)

        self.assertEqual(payload["artists"][0]["title"], "Panda Eyes")
        self.assertEqual(payload["artists"][0]["id"], "")
        self.assertEqual(payload["tracks"][0]["artist"], "Panda Eyes")
        self.assertEqual(
            [item["title"] for item in payload["tracks"]],
            ["Despair", "Euphoria", "Highscore"],
        )
        self.assertTrue(payload["hasMore"]["tracks"])
        self.assertFalse(any(call[1] == "artists" for call in self.catalog.search_calls))
        self.assertFalse(any(key.startswith("_") for item in payload["tracks"] for key in item))

    def test_deeper_artist_page_expands_credited_song_coverage(self) -> None:
        payload = server._search_bundle_uncached("Panda Eyes", track_limit=48, entity_limit=24)

        self.assertGreaterEqual(len(payload["tracks"]), 20)
        self.assertTrue(all(item["artist"] == "Panda Eyes" for item in payload["tracks"]))
        self.assertIn(("Panda Eyes", "songs", 96), self.catalog.search_calls)

    def test_unrequested_remix_ranks_below_the_requested_original(self) -> None:
        original = {"videoId": "org00000001", "title": "Ultimate", "artist": "Denzel Curry"}
        remix = {"videoId": "rmx00000001", "title": "Ultimate (Remix)", "artist": "Denzel Curry"}

        self.assertLess(
            server.rank_catalog_track(original, "Ultimate Denzel Curry", 1),
            server.rank_catalog_track(remix, "Ultimate Denzel Curry", 0),
        )
        self.assertLess(
            server.rank_catalog_track(remix, "Ultimate Remix Denzel Curry", 0),
            server.rank_catalog_track(original, "Ultimate Remix Denzel Curry", 1),
        )

    def test_exact_requested_remix_skips_redundant_youtube_fallback(self) -> None:
        query = "bye ariana grande altare remix"
        catalog_result = track("aBcDeFgHiJ0", "bye [Altare Remix]", "Ariana Grande")
        with patch.object(server, "search_youtube_fallback") as fallback:
            results = server.search_music(query, catalog_results={query: [catalog_result]})

        self.assertEqual([item["title"] for item in results], ["bye [Altare Remix]"])
        fallback.assert_not_called()

    def test_artist_name_in_a_cover_title_does_not_beat_tracks_credited_to_that_artist(self) -> None:
        official = {"videoId": "shw00000001", "title": "Treat You Better", "artist": "Shawn Mendes", "isOfficial": True}
        piano_cover = {"videoId": "shw00000002", "title": "Shawn Mendes Medley (Piano Version)", "artist": "Donald Phan"}

        self.assertLess(
            server.rank_catalog_track(official, "Shawn Mendes", 1),
            server.rank_catalog_track(piano_cover, "Shawn Mendes", 0),
        )

    def test_artist_search_defers_slow_discography_lookup_until_the_artist_page(self) -> None:
        catalog = FakeSparseArtistCatalog()
        with patch.object(server, "_ytmusic", catalog):
            payload = server._search_bundle_uncached("Example Artist", track_limit=24, entity_limit=12)

        self.assertEqual(payload["artists"][0]["title"], "Example Artist")
        self.assertEqual(catalog.search_calls, [("Example Artist", None, 36)])

    def test_mood_playlist_parser_error_falls_back_to_the_selected_category(self) -> None:
        catalog = FakeBrokenMoodCatalog()
        with patch.object(server, "_ytmusic", catalog):
            payload = server.mood_playlist_tracks("pop-category-id")

        self.assertEqual([item["title"] for item in payload["tracks"]], ["Pop hit"])
        self.assertEqual(payload["tracks"][0]["reason"], "Pop mix")
        self.assertEqual(catalog.search_calls, [("Pop music", "songs", 32)])

    def test_artist_results_use_views_and_allow_a_more_popular_collaboration_first(self) -> None:
        raw_tracks = [
            track("srk00000001", "HUMBLE. (SKRILLEX REMIX)", "", artists=["Skrillex", "Kendrick Lamar"], views="105M"),
            track("srk00000002", "Bangarang", "Skrillex", views="1.2B"),
            track("srk00000003", "Where Are Ü Now", "", artists=["Jack Ü", "Skrillex"], views="1.4B"),
            track("srk00000004", "Smoke", "Skrillex", views="1.9M"),
        ]
        ranked = server.artist_catalog_tracks("Skrillex", raw_tracks, 4, include_search=False)

        self.assertEqual(
            [item["title"] for item in ranked],
            ["Where Are Ü Now", "Bangarang", "HUMBLE. (SKRILLEX REMIX)", "Smoke"],
        )

    def test_solo_artist_tracks_win_when_catalog_has_no_popularity_signal(self) -> None:
        raw_tracks = [
            track("srk00000001", "Collaboration", "", artists=["Skrillex", "Guest Artist"]),
            track("srk00000002", "Solo release", "Skrillex"),
        ]
        ranked = server.artist_catalog_tracks("Skrillex", raw_tracks, 2, include_search=False)

        self.assertEqual([item["title"] for item in ranked], ["Solo release", "Collaboration"])

    def test_original_solo_tracks_precede_collaborations_and_remixes_without_view_data(self) -> None:
        raw_tracks = [
            track("srk00000001", "HUMBLE. (Skrillex Remix)", "Skrillex"),
            track("srk00000002", "Collaboration", "", artists=["Skrillex", "Guest Artist"]),
            track("srk00000003", "Rumble", "Skrillex"),
        ]

        ranked = server.artist_catalog_tracks("Skrillex", raw_tracks, 3, include_search=False)

        self.assertEqual(
            [item["title"] for item in ranked],
            ["Rumble", "Collaboration", "HUMBLE. (Skrillex Remix)"],
        )

    def test_kda_query_uses_canonical_spelling_and_prefers_the_group(self) -> None:
        canonical = {"videoId": "kan00000001", "title": "POP/STARS", "artist": "K/DA"}
        ambiguous = {"videoId": "kan00000002", "title": "Another Song", "artist": "K-Da"}

        self.assertEqual(server.search_query_variants("KDA"), ["K/DA"])
        self.assertLess(
            server.rank_catalog_track(canonical, "KDA", 1),
            server.rank_catalog_track(ambiguous, "KDA", 0),
        )
        self.assertGreater(server.artist_query_match("KDA", "K/DA"), server.artist_query_match("KDA", "K-Da"))

    def test_artist_query_ranks_popular_catalog_matches_missing_from_the_first_track_page(self) -> None:
        catalog = FakeSkrillexCatalog()
        with patch.object(server, "_ytmusic", catalog):
            payload = server._search_bundle_uncached("Skrillex", track_limit=24, entity_limit=12)

        self.assertEqual(payload["tracks"][0]["title"], "Where Are Ü Now")
        self.assertEqual(payload["tracks"][0]["artist"], "Jack Ü, Skrillex")
        self.assertEqual(len(payload["tracks"]), 24)
        self.assertEqual(len(catalog.search_calls), 1)

    def test_catalog_view_count_parses_abbreviated_counts(self) -> None:
        self.assertEqual(server.catalog_view_count("1.4B"), 1_400_000_000)
        self.assertEqual(server.catalog_view_count("963M"), 963_000_000)
        self.assertEqual(server.catalog_view_count("1,234 views"), 1_234)

    def test_artist_search_snapshot_is_cached_separately_from_full_discography(self) -> None:
        first = server.artist_search_snapshot("artist-id", "Example Artist")
        second = server.artist_search_snapshot("artist-id", "Example Artist")

        self.assertIs(first, second)
        self.assertEqual(self.catalog.artist_calls, ["artist-id"])
        self.assertIn("artist-id", server._artist_search_cache)
        self.assertNotIn("artist-id", server._artist_cache)

    def test_concurrent_identical_searches_share_one_catalog_lookup(self) -> None:
        started = threading.Event()
        release = threading.Event()
        result = {"tracks": [], "artists": [], "albums": [], "hasMore": {}}
        with patch.object(server, "_search_bundle_uncached", side_effect=lambda *_args, **_kwargs: (started.set(), release.wait(2), result)[2]) as search:
            with ThreadPoolExecutor(max_workers=2) as executor:
                first = executor.submit(server.search_bundle, "shared query", 24, 12)
                self.assertTrue(started.wait(1))
                second = executor.submit(server.search_bundle, "shared query", 24, 12)
                time.sleep(0.03)
                release.set()
                self.assertIs(first.result(timeout=2), result)
                self.assertIs(second.result(timeout=2), result)

        search.assert_called_once_with("shared query", 24, 12)


if __name__ == "__main__":
    unittest.main()
