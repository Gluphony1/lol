from __future__ import annotations

import sys
import json
import threading
import time
import unittest
from io import BytesIO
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


class FakeAlbumCatalog:
    def __init__(self, audio_tracks: list[dict[str, object]]) -> None:
        self.audio_tracks = audio_tracks
        self.search_calls: list[tuple[str, str | None, int]] = []

    def get_album(self, album_id: str) -> dict[str, object]:
        return {
            "title": "Scarlet",
            "audioPlaylistId": "playlist00001",
            "artists": [{"name": "Doja Cat"}],
            "tracks": [
                {
                    "videoId": "vid00000001",
                    "videoType": "MUSIC_VIDEO_TYPE_OMV",
                    "title": "Agora Hills",
                    "duration_seconds": 266,
                    "artists": [{"name": "Doja Cat"}],
                    "album": {"name": "Scarlet", "id": album_id},
                },
            ],
        }

    def get_playlist(self, playlist_id: str, limit: int | None = 100) -> dict[str, object]:
        return {"id": playlist_id, "tracks": self.audio_tracks}

    def search(self, query: str, filter: str | None = None, limit: int = 20, **_: object) -> list[dict[str, object]]:
        self.search_calls.append((query, filter, limit))
        return self.audio_tracks


class FakeYoutubeDL:
    def __init__(self, entries: list[dict[str, object]]) -> None:
        self.entries = entries

    def __enter__(self) -> FakeYoutubeDL:
        return self

    def __exit__(self, *_: object) -> None:
        return None

    def extract_info(self, *_: object, **__: object) -> dict[str, object]:
        return {"entries": self.entries}


class FakeAudioPreferenceCatalog:
    def __init__(self, video_track: dict[str, object], audio_track: dict[str, object]) -> None:
        self.video_track = video_track
        self.audio_track = audio_track
        self.search_calls: list[tuple[str, str | None, int]] = []

    def search(self, query: str, filter: str | None = None, limit: int = 20, **_: object) -> list[dict[str, object]]:
        self.search_calls.append((query, filter, limit))
        if filter == "songs":
            return [self.audio_track]
        if filter == "artists":
            return []
        return [self.video_track]

    def get_mood_playlists(self, params: str) -> list[dict[str, object]]:
        return [{"playlistId": "playlist00001", "title": "Pop Mix"}]

    def get_playlist(self, playlist_id: str, limit: int | None = 100) -> dict[str, object]:
        return {"tracks": [self.video_track, self.audio_track]}

    def get_watch_playlist(
        self,
        videoId: str | None = None,
        playlistId: str | None = None,
        limit: int = 18,
    ) -> dict[str, object]:
        return {"tracks": [self.video_track, self.audio_track]}


class SearchOptimizationTests(unittest.TestCase):
    def setUp(self) -> None:
        self.catalog = FakeMusicCatalog()
        self.music_patch = patch.object(server, "_ytmusic", self.catalog)
        self.music_patch.start()
        server._recommendation_cache.clear()
        server._recommendation_locks.clear()
        server._search_cache.clear()
        server._suggestion_cache.clear()
        server._artist_search_cache.clear()
        server._album_audio_cache.clear()
        server._album_audio_inflight.clear()
        server._artist_audio_cache.clear()
        server._artist_audio_inflight.clear()
        server._fallback_audio_cache.clear()
        server._search_inflight.clear()
        server._suggestion_inflight.clear()
        server._album_artwork_resolution_cache.clear()
        server._mood_categories_cache = None
        server._mood_playlists_cache.clear()

    def tearDown(self) -> None:
        self.music_patch.stop()
        server._recommendation_cache.clear()
        server._recommendation_locks.clear()
        server._search_cache.clear()
        server._suggestion_cache.clear()
        server._artist_search_cache.clear()
        server._album_audio_cache.clear()
        server._album_audio_inflight.clear()
        server._artist_audio_cache.clear()
        server._artist_audio_inflight.clear()
        server._fallback_audio_cache.clear()
        server._search_inflight.clear()
        server._suggestion_inflight.clear()
        server._album_artwork_resolution_cache.clear()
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

    def test_typeahead_uses_one_mixed_catalog_request_and_caches_the_result(self) -> None:
        class SuggestionCatalog:
            def __init__(self) -> None:
                self.search_calls: list[tuple[str, str | None, int]] = []

            def search(self, query: str, filter: str | None = None, limit: int = 20, **_: object) -> list[dict[str, object]]:
                self.search_calls.append((query, filter, limit))
                return [
                    {"resultType": "artist", "title": "Shawn Mendes", "channelId": "UC-shawn"},
                    {
                        **track("shw00000001", "Stitches", "Shawn Mendes"),
                        "videoType": "MUSIC_VIDEO_TYPE_ATV",
                    },
                    {
                        "resultType": "album",
                        "title": "Illuminate",
                        "browseId": "MPRE-shawn",
                        "artists": [{"name": "Shawn Mendes"}],
                    },
                ]

        catalog = SuggestionCatalog()
        with patch.object(server, "_ytmusic", catalog):
            first = server.search_suggestions("Shawn Mendez")
            second = server.search_suggestions("Shawn Mendez")

        self.assertEqual(len(catalog.search_calls), 1)
        self.assertEqual(catalog.search_calls[0][1:], (None, 24))
        self.assertEqual(first, second)
        self.assertEqual(first["tracks"][0]["title"], "Stitches")
        self.assertEqual(first["artists"][0]["title"], "Shawn Mendes")
        self.assertEqual(first["albums"][0]["title"], "Illuminate")

    def test_empty_search_result_expires_quickly_instead_of_staying_cached(self) -> None:
        empty_payload = {"tracks": [], "artists": [], "albums": [], "hasMore": {}}
        clock = [100.0]
        with patch.object(server, "_search_bundle_uncached", return_value=empty_payload) as search, patch.object(
            server.time, "time", side_effect=lambda: clock[0]
        ):
            server.search_bundle("sky")
            clock[0] += server.EMPTY_SEARCH_CACHE_SECONDS + 1
            server.search_bundle("sky")

        self.assertEqual(search.call_count, 2)

    def test_successful_search_result_keeps_the_normal_cache_ttl(self) -> None:
        result_payload = {"tracks": [track("sky00000001", "Sky", "Example")], "artists": [], "albums": [], "hasMore": {}}
        clock = [100.0]
        with patch.object(server, "_search_bundle_uncached", return_value=result_payload) as search, patch.object(
            server.time, "time", side_effect=lambda: clock[0]
        ):
            server.search_bundle("sky")
            clock[0] += server.EMPTY_SEARCH_CACHE_SECONDS + 1
            server.search_bundle("sky")

        self.assertEqual(search.call_count, 1)

    def test_typeahead_hides_songs_unrelated_to_non_genre_query(self) -> None:
        class Catalog:
            def search(self, query: str, filter: str | None = None, limit: int = 20, **_: object) -> list[dict[str, object]]:
                return [
                    track("hrl00000001", "Heartless", "Kanye West"),
                    track("mck00000001", "Mockingbird", "Eminem"),
                    track("ppr00000001", "Pop Rap", "BANDO KEV"),
                    {
                        "resultType": "album",
                        "title": "Pop Rap",
                        "browseId": "MPRE-pop-rap",
                        "artists": [{"name": "Group ED"}],
                    },
                ]

        with patch.object(server, "_ytmusic", Catalog()):
            payload = server.search_suggestions("Pop rap")

        self.assertEqual([item["title"] for item in payload["tracks"]], ["Pop Rap"])
        self.assertEqual([item["title"] for item in payload["albums"]], ["Pop Rap"])

    def test_genre_typeahead_uses_song_scope_and_hides_radio_as_artist(self) -> None:
        class GenreCatalog:
            def search(self, query: str, filter: str | None = None, limit: int = 20, **_: object) -> list[dict[str, object]]:
                if filter == "songs":
                    return [
                        track("msk00000001", "Mask Off", "Future"),
                        track("wkp00000001", "Work Hard, Play Hard", "Wiz Khalifa"),
                    ]
                return [
                    {
                        "resultType": "album",
                        "title": "Radio • Pop rap",
                        "browseId": "MPRE-pop-radio",
                    },
                    {"resultType": "artist", "title": "Rap Pop", "channelId": "artist-rap-pop"},
                    track("hrl00000001", "Heartless", "Kanye West"),
                    track("mck00000001", "Mockingbird", "Eminem"),
                ]

        with patch.object(server, "_ytmusic", GenreCatalog()):
            payload = server.search_suggestions("Pop rap")

        self.assertEqual(
            [item["title"] for item in payload["tracks"]],
            ["Mask Off", "Work Hard, Play Hard"],
        )
        self.assertEqual(payload["artists"], [])
        self.assertEqual(payload["albums"], [])

    def test_genre_radio_probe_hides_exact_artist_channel_missing_from_mixed_results(self) -> None:
        class GenreProbeCatalog:
            def search(self, query: str, filter: str | None = None, limit: int = 20, **_: object) -> list[dict[str, object]]:
                if filter == "albums":
                    return [{
                        "resultType": "album",
                        "title": "Radio • Pop rap",
                        "browseId": "MPRE-pop-radio",
                    }]
                if filter == "songs":
                    return [track("msk00000001", "Mask Off", "Future")]
                return [
                    {"resultType": "artist", "title": "Pop rap", "channelId": "artist-pop-rap"},
                    track("hrl00000001", "Heartless", "Kanye West"),
                ]

        with patch.object(server, "_ytmusic", GenreProbeCatalog()):
            suggestions = server.search_suggestions("Pop rap")
            results = server._search_bundle_uncached("Pop rap")

        self.assertEqual(suggestions["artists"], [])
        self.assertEqual([item["title"] for item in suggestions["tracks"]], ["Mask Off"])
        self.assertEqual(results["artists"], [])
        self.assertEqual([item["title"] for item in results["tracks"]], ["Mask Off"])

    def test_mixed_search_drops_exact_artist_not_confirmed_by_artist_index(self) -> None:
        class GenericCategoryCatalog:
            def search(self, query: str, filter: str | None = None, limit: int = 20, **_: object) -> list[dict[str, object]]:
                if filter == "artists":
                    return []
                if filter == "albums":
                    return [{
                        "resultType": "album",
                        "title": "Pop Rap",
                        "browseId": "MPRE-pop-rap",
                        "artists": [{"name": "Group ED"}],
                    }]
                if filter == "songs":
                    return [track("hrl00000001", "Heartless", "Kanye West")]
                return [
                    {"resultType": "artist", "title": "Pop rap", "channelId": "fake-pop-rap-channel"},
                    track("hrl00000001", "Heartless", "Kanye West"),
                ]

        with patch.object(server, "_ytmusic", GenericCategoryCatalog()):
            suggestions = server.search_suggestions("Pop rap")
            results = server._search_bundle_uncached("Pop rap")

        self.assertEqual(suggestions["artists"], [])
        self.assertEqual(results["artists"], [])

    def test_category_search_excludes_generated_genre_radio_from_artist_and_album_results(self) -> None:
        class GenreCategoryCatalog:
            def search(self, query: str, filter: str | None = None, limit: int = 20, **_: object) -> list[dict[str, object]]:
                if filter == "artists":
                    return [{"resultType": "artist", "title": "Pop rap", "channelId": "artist-pop-rap"}]
                if filter == "albums":
                    return [
                        {"resultType": "album", "title": "Radio — Pop rap", "browseId": "MPRE-pop-radio"},
                        {
                            "resultType": "album",
                            "title": "Pop Rap",
                            "browseId": "MPRE-pop-rap",
                            "artists": [{"name": "Group ED"}],
                        },
                    ]
                return [{"resultType": "album", "title": "Radio • Pop rap", "browseId": "MPRE-pop-radio"}]

        with patch.object(server, "_ytmusic", GenreCategoryCatalog()):
            artists = server.search_entity_scope("Pop rap", "artists")
            albums = server.search_entity_scope("Pop rap", "albums")

        self.assertEqual(artists["artists"], [])
        self.assertEqual([item["title"] for item in albums["albums"]], ["Pop Rap"])
        self.assertFalse(any(item["title"].casefold().startswith("radio") for item in albums["albums"]))

    def test_artist_typeahead_uses_the_site_solo_collaboration_remix_order(self) -> None:
        catalog = FakeSkrillexCatalog()
        with patch.object(server, "_ytmusic", catalog):
            payload = server.search_suggestions("Skrillex")

        self.assertEqual(payload["tracks"][0]["title"], "Where Are Ü Now")
        self.assertEqual(payload["artists"][0]["title"], "Skrillex")
        self.assertEqual(len(catalog.search_calls), 1)

    def test_album_music_video_is_replaced_with_matching_catalog_audio_track(self) -> None:
        audio_track = {
            "resultType": "song",
            "videoId": "aud00000001",
            "videoType": "MUSIC_VIDEO_TYPE_ATV",
            "title": "Agora Hills",
            "duration_seconds": 266,
            "artists": [{"name": "Doja Cat"}],
            "album": {"name": "Scarlet", "id": "album000001"},
        }
        other_album = {
            **audio_track,
            "videoId": "aud00000002",
            "album": {"name": "Greatest Hits", "id": "album000002"},
        }
        wrong_duration = {
            **audio_track,
            "videoId": "aud00000004",
            "duration_seconds": 200,
        }
        catalog = FakeAlbumCatalog([other_album, wrong_duration, audio_track])
        with patch.object(server, "_ytmusic", catalog):
            release = server.album_release("album000001")

        self.assertEqual(release["tracks"][0]["videoId"], "aud00000001")
        self.assertEqual(release["tracks"][0]["album"], "Scarlet")
        self.assertEqual(catalog.search_calls, [])

    def test_search_skips_music_video_and_retries_the_songs_catalog(self) -> None:
        video_track = {
            **track("vid00000001", "Agora Hills", "Doja Cat"),
            "videoType": "MUSIC_VIDEO_TYPE_OMV",
        }
        audio_track = {
            **track("aud00000001", "Agora Hills", "Doja Cat"),
            "videoType": "MUSIC_VIDEO_TYPE_ATV",
            "album": {"name": "Scarlet", "id": "album000001"},
        }
        catalog = FakeAudioPreferenceCatalog(video_track, audio_track)

        with patch.object(server, "_ytmusic", catalog), patch.object(server, "search_youtube_fallback", return_value=[]):
            results = server.search_music(
                "Agora Hills Doja Cat",
                catalog_results={"Agora Hills Doja Cat": [video_track]},
            )

        self.assertEqual([item["videoId"] for item in results], ["aud00000001"])
        self.assertIn(("Agora Hills Doja Cat", "songs", 36), catalog.search_calls)

    def test_youtube_fallback_resolves_to_matching_catalog_audio(self) -> None:
        video = {
            "id": "vid00000001",
            "title": "Agora Hills (Official Music Video)",
            "channel": "Doja Cat",
            "duration": 266,
            "thumbnail": "https://example.test/video.jpg",
        }
        audio = {
            **track("aud00000001", "Agora Hills", "Doja Cat"),
            "videoType": "MUSIC_VIDEO_TYPE_ATV",
            "duration_seconds": 266,
        }
        catalog = FakeAudioPreferenceCatalog(video, audio)

        with patch.object(server, "_ytmusic", catalog), patch.object(
            server.yt_dlp,
            "YoutubeDL",
            return_value=FakeYoutubeDL([video]),
        ):
            results = server.search_youtube_fallback("Agora Hills Doja Cat")

        self.assertEqual([item["videoId"] for item in results], ["aud00000001"])

    def test_youtube_fallback_hides_unmatched_video_for_ordinary_search(self) -> None:
        video = {
            "id": "vid00000001",
            "title": "Agora Hills (Official Music Video)",
            "channel": "Doja Cat",
            "duration": 266,
        }
        unrelated_audio = {
            **track("aud00000002", "Paint the Town Red", "Doja Cat"),
            "videoType": "MUSIC_VIDEO_TYPE_ATV",
            "duration_seconds": 231,
        }
        catalog = FakeAudioPreferenceCatalog(video, unrelated_audio)

        with patch.object(server, "_ytmusic", catalog), patch.object(
            server.yt_dlp,
            "YoutubeDL",
            return_value=FakeYoutubeDL([video]),
        ):
            results = server.search_youtube_fallback("Agora Hills Doja Cat")

        self.assertEqual(results, [])

    def test_youtube_fallback_keeps_explicit_unindexed_remix(self) -> None:
        video = {
            "id": "vid00000001",
            "title": "Agora Hills (Altare Remix)",
            "channel": "Altare",
            "duration": 266,
        }
        unrelated_audio = {
            **track("aud00000002", "Paint the Town Red", "Doja Cat"),
            "videoType": "MUSIC_VIDEO_TYPE_ATV",
            "duration_seconds": 231,
        }
        catalog = FakeAudioPreferenceCatalog(video, unrelated_audio)

        with patch.object(server, "_ytmusic", catalog), patch.object(
            server.yt_dlp,
            "YoutubeDL",
            return_value=FakeYoutubeDL([video]),
        ):
            results = server.search_youtube_fallback("Agora Hills Altare Remix")

        self.assertEqual([item["videoId"] for item in results], ["vid00000001"])

    def test_catalog_track_rejects_official_music_videos_outside_album_matching(self) -> None:
        video_track = {
            **track("vid00000001", "Agora Hills", "Doja Cat"),
            "videoType": "MUSIC_VIDEO_TYPE_OMV",
        }

        self.assertIsNone(server.music_catalog_track(video_track))
        self.assertEqual(
            server.music_catalog_track(video_track, allow_music_video=True)["videoId"],
            "vid00000001",
        )

    def test_catalog_track_rejects_user_generated_video_entries(self) -> None:
        user_video = {
            **track("vid00000001", "Agora Hills", "Doja Cat"),
            "videoType": "MUSIC_VIDEO_TYPE_UGC",
        }

        self.assertIsNone(server.music_catalog_track(user_video))

    def test_catalog_track_rejects_generic_youtube_music_video_without_artist_credit(self) -> None:
        editorial_video = {
            "resultType": "song",
            "videoId": "vid00000001",
            "title": "Keyonte George Stuns Lakers and Utah Jazz Trade Candidates",
            "channel": "YouTube Music",
            "artists": [],
            "duration_seconds": 0,
        }
        credited_track = {
            **track("vid00000002", "Jazz in Motion", "Utah Jazz"),
            "channel": "YouTube Music",
        }

        self.assertIsNone(server.music_catalog_track(editorial_video))
        self.assertEqual(server.music_catalog_track(credited_track)["artist"], "Utah Jazz")

    def test_catalog_track_rejects_editorial_videos_misclassified_as_songs(self) -> None:
        editorial_titles = [
            "2022 Full Biography + Secrets + Best Songs",
            "Ranking The Weeknd's Discography",
        ]

        for title in editorial_titles:
            with self.subTest(title=title):
                self.assertIsNone(
                    server.music_catalog_track(
                        track("vid00000001", title, "The Weeknd")
                    )
                )

    def test_artist_top_tracks_replaces_official_music_video_with_audio_track(self) -> None:
        video_track = {
            **track("vid00000001", "Agora Hills", "Doja Cat"),
            "videoType": "MUSIC_VIDEO_TYPE_OMV",
            "album": {"name": "Scarlet", "id": "album000001"},
        }
        audio_track = {
            **track("aud00000001", "Agora Hills", "Doja Cat"),
            "videoType": "MUSIC_VIDEO_TYPE_ATV",
            "album": {"name": "Scarlet", "id": "album000001"},
        }
        catalog = FakeAudioPreferenceCatalog(video_track, audio_track)

        with patch.object(server, "_ytmusic", catalog):
            results = server.artist_top_tracks(
                {"songs": {"results": [video_track]}},
                "Doja Cat",
            )

        self.assertEqual([item["videoId"] for item in results], ["aud00000001"])
        self.assertEqual(catalog.search_calls, [("Doja Cat", "songs", 100)])

    def test_mood_playlist_drops_official_music_video_when_audio_catalog_has_it(self) -> None:
        video_track = {
            **track("vid00000001", "Agora Hills", "Doja Cat"),
            "videoType": "MUSIC_VIDEO_TYPE_OMV",
        }
        audio_track = {
            **track("aud00000001", "Agora Hills", "Doja Cat"),
            "videoType": "MUSIC_VIDEO_TYPE_ATV",
        }
        catalog = FakeAudioPreferenceCatalog(video_track, audio_track)

        with patch.object(server, "_ytmusic", catalog):
            result = server.mood_playlist_tracks("pop-category-id")

        self.assertEqual([item["videoId"] for item in result["tracks"]], ["aud00000001"])

    def test_catalog_mix_and_autoplay_recommendations_keep_audio_tracks_only(self) -> None:
        video_track = {
            **track("vid00000001", "Agora Hills", "Doja Cat"),
            "videoType": "MUSIC_VIDEO_TYPE_OMV",
        }
        audio_track = {
            **track("aud00000001", "Agora Hills", "Doja Cat"),
            "videoType": "MUSIC_VIDEO_TYPE_ATV",
        }
        catalog = FakeAudioPreferenceCatalog(video_track, audio_track)

        with patch.object(server, "_ytmusic", catalog):
            mix = server.catalog_mix("Agora Hills", "Doja Cat")
            recommendations = server.recommend_music(
                [("seed0000001", "Agora Hills")],
                [],
                set(),
            )

        self.assertEqual([item["videoId"] for item in mix], ["aud00000001"])
        self.assertEqual([item["videoId"] for item in recommendations], ["aud00000001"])

    def test_recommendation_pages_reuse_one_cached_mix_and_exclude_seen_tracks(self) -> None:
        class RecommendationCatalog:
            def __init__(self) -> None:
                self.watch_calls: list[tuple[str | None, int]] = []

            def get_watch_playlist(
                self,
                videoId: str | None = None,
                playlistId: str | None = None,
                limit: int = 18,
            ) -> dict[str, object]:
                self.watch_calls.append((videoId, limit))
                entries = []
                for index in range(30):
                    item = track(f"rcm{index:08d}", f"Recommended track {index}", f"Artist {index // 3}")
                    item["videoType"] = "MUSIC_VIDEO_TYPE_ATV"
                    entries.append(item)
                return {"tracks": entries}

        catalog = RecommendationCatalog()
        with patch.object(server, "_ytmusic", catalog):
            first_page = server.recommend_music([("seed0000001", "Seed artist")], [], set())
            second_page = server.recommend_music(
                [("seed0000001", "Seed artist")],
                [],
                {item["videoId"] for item in first_page},
            )

        self.assertEqual(len(first_page), 18)
        self.assertEqual(len(second_page), 12)
        self.assertFalse({item["videoId"] for item in first_page} & {item["videoId"] for item in second_page})
        self.assertEqual(catalog.watch_calls, [("seed0000001", server.RECOMMENDATION_MIX_LIMIT)])

    def test_lrclib_lyrics_hide_inline_translation_and_keep_original(self) -> None:
        payload = [{
            "trackName": "NUEVAYoL",
            "artistName": "Bad Bunny",
            "duration": 184,
            "syncedLyrics": (
                "[00:00.12] ¡NUEVAYoL!^NEW YORK!\n"
                "[00:20.75] Si te quieres divertir^If you want to have fun\n"
                "[00:25.25] Con encanto y con primor^With charm and grace\n"
                "[00:30.00] ¿Qué fue?"
            ),
        }]
        with patch.object(
            server.urllib.request,
            "urlopen",
            return_value=BytesIO(json.dumps(payload).encode("utf-8")),
        ):
            result = server.fetch_lrclib_lyrics("NUEVAYoL", "Bad Bunny", 184)

        self.assertIsNotNone(result)
        assert result is not None
        self.assertEqual(
            [line["text"] for line in result["lines"]],
            ["¡NUEVAYoL!", "Si te quieres divertir", "Con encanto y con primor", "¿Qué fue?"],
        )

    def test_lrclib_prefers_the_exact_album_over_a_nearby_single_release(self) -> None:
        payload = [
            {
                "trackName": "Into You",
                "artistName": "Altare.alt, Eclipse",
                "albumName": "Into You - Single",
                "duration": 249,
                "syncedLyrics": "[00:00.00] Single release",
            },
            {
                "trackName": "Into You",
                "artistName": "Altare.alt, Eclipse",
                "albumName": "Into You",
                "duration": 250,
                "syncedLyrics": "[00:00.00] Album release",
            },
        ]
        with patch.object(
            server.urllib.request,
            "urlopen",
            return_value=BytesIO(json.dumps(payload).encode("utf-8")),
        ):
            result = server.fetch_lrclib_lyrics(
                "Into You",
                "Altare.alt, Eclipse",
                249,
                "Into You",
            )

        self.assertIsNotNone(result)
        assert result is not None
        self.assertEqual(result["lines"][0]["text"], "Album release")

    def test_into_you_uses_exact_artist_and_album_lyrics_instead_of_a_legacy_override(self) -> None:
        expected = {
            "lines": [{"start": 27.62, "duration": 0, "text": "Exact catalog match"}],
            "language": "",
            "source": "lrclib",
        }
        server._lyrics_cache.clear()
        self.addCleanup(server._lyrics_cache.clear)

        with (
            patch.object(server, "fetch_ytmusic_lyrics", return_value=None),
            patch.object(server, "fetch_lrclib_lyrics", return_value=expected) as lookup,
        ):
            result = server.fetch_lyrics(
                "_tUOs5PAGqs",
                "Into You",
                "Altare.alt, Eclipse",
                249,
                "Into You",
            )

        self.assertEqual(result, expected)
        lookup.assert_called_once_with("Into You", "Altare.alt, Eclipse", 249, "Into You")

    def test_exact_youtube_music_lyrics_are_preferred_and_timestamps_are_seconds(self) -> None:
        class ExactLyricsCatalog:
            def get_watch_playlist(self, *, videoId: str, limit: int) -> dict[str, object]:
                self.video_id = videoId
                self.limit = limit
                return {"tracks": [{"videoId": videoId}], "lyrics": "MPLYt_exact"}

            def get_lyrics(self, browseId: str, *, timestamps: bool) -> dict[str, object]:
                self.browse_id = browseId
                self.timestamps = timestamps
                return {
                    "language": "en",
                    "lyrics": [
                        {"text": "First line", "start_time": 1200, "end_time": 2450},
                        {"text": "Second line", "start_time": 2450, "end_time": 4100},
                    ],
                }

        server._lyrics_cache.clear()
        self.addCleanup(server._lyrics_cache.clear)
        catalog = ExactLyricsCatalog()

        with (
            patch.object(server, "_ytmusic", catalog),
            patch.object(server, "fetch_lrclib_lyrics") as lrclib,
        ):
            result = server.fetch_lyrics("into0000001", "Into You", "Altare.alt, Eclipse", 249, "Into You")

        self.assertEqual(result["source"], "youtube-music")
        self.assertEqual(result["language"], "en")
        self.assertEqual(result["lines"][0], {"start": 1.2, "duration": 1.25, "text": "First line"})
        self.assertEqual(result["lines"][1]["start"], 2.45)
        self.assertTrue(catalog.timestamps)
        lrclib.assert_not_called()

    def test_album_omits_music_video_when_no_safe_audio_match_exists(self) -> None:
        unrelated_track = {
            "resultType": "song",
            "videoId": "aud00000003",
            "videoType": "MUSIC_VIDEO_TYPE_ATV",
            "title": "Agora Hills (Remix)",
            "duration_seconds": 266,
            "artists": [{"name": "Doja Cat"}],
            "album": {"name": "Scarlet", "id": "album000001"},
        }
        with patch.object(server, "_ytmusic", FakeAlbumCatalog([unrelated_track])):
            release = server.album_release("album000001")

        self.assertEqual(release["tracks"], [])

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
        self.assertEqual(catalog.search_calls, [("Pop music", "songs", 48)])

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

    def test_album_artwork_resolution_uses_exact_catalog_release_and_keeps_video_id(self) -> None:
        video_id = "vid00000001"
        catalog_entry = {
            "resultType": "song",
            "videoType": "MUSIC_VIDEO_TYPE_ATV",
            "videoId": "aud00000001",
            "title": "First Of The Year (Equinox)",
            "artists": [{"name": "Skrillex"}],
            "album": {"name": "Scary Monsters and Nice Sprites", "id": "album000001"},
            # Music video and catalog audio can have noticeably different
            # lengths even when they are the same recording.
            "duration_seconds": 262,
            "thumbnails": [
                {"url": "https://lh3.googleusercontent.com/album-art=w120-h120"},
            ],
        }
        release_cover = "https://lh3.googleusercontent.com/release-cover=w320-h320-l90-rj"

        class ArtworkCatalog:
            def search(self, *_args: object, **_kwargs: object) -> list[dict[str, object]]:
                return [catalog_entry]

            def get_album(self, _album_id: str) -> dict[str, object]:
                return {
                    "title": "Scary Monsters and Nice Sprites",
                    "thumbnails": [{"url": release_cover}],
                }

        with patch.object(server, "_ytmusic", ArtworkCatalog()):
            result = server.resolve_album_artwork({
                "videoId": video_id,
                "title": "Skrillex - First Of The Year (Equinox) [Official Music Video]",
                "artist": "Skrillex",
                "durationSeconds": 201,
            })

        self.assertIsNotNone(result)
        assert result is not None
        self.assertEqual(result["videoId"], video_id)
        self.assertEqual(result["album"], "Scary Monsters and Nice Sprites")
        self.assertEqual(result["albumId"], "album000001")
        self.assertEqual(result["cover"], release_cover)

    def test_album_artwork_resolution_rejects_wrong_title_or_video_frame(self) -> None:
        unrelated_entry = {
            "resultType": "song",
            "videoType": "MUSIC_VIDEO_TYPE_ATV",
            "videoId": "aud00000002",
            "title": "A Different Song",
            "artists": [{"name": "Skrillex"}],
            "album": {"name": "An Album", "id": "album000002"},
            "duration_seconds": 203,
            "thumbnails": [{"url": "https://lh3.googleusercontent.com/album-art=w120-h120"}],
        }

        class ArtworkCatalog:
            def search(self, *_args: object, **_kwargs: object) -> list[dict[str, object]]:
                return [unrelated_entry]

        with patch.object(server, "_ytmusic", ArtworkCatalog()):
            result = server.resolve_album_artwork({
                "videoId": "vid00000002",
                "title": "First Of The Year (Equinox)",
                "artist": "Skrillex",
                "durationSeconds": 201,
            })

        self.assertIsNone(result)

    def test_album_artwork_resolution_prefers_requested_release_and_separates_cache(self) -> None:
        entries = [
            {
                "resultType": "song",
                "videoType": "MUSIC_VIDEO_TYPE_ATV",
                "videoId": f"audio00000{suffix}",
                "title": "Same Recording",
                "artists": [{"name": "Same Artist"}],
                "album": {"name": f"Edition {suffix}", "id": f"album00000{suffix}"},
                "duration_seconds": 180,
                "thumbnails": [{"url": f"https://lh3.googleusercontent.com/song-{suffix}=w120-h120"}],
            }
            for suffix in ("1", "2")
        ]

        class ArtworkCatalog:
            def search(self, *_args: object, **_kwargs: object) -> list[dict[str, object]]:
                return entries

            def get_album(self, album_id: str) -> dict[str, object]:
                return {
                    "title": album_id,
                    "thumbnails": [{"url": f"https://lh3.googleusercontent.com/{album_id}=w320-h320"}],
                }

        with patch.object(server, "_ytmusic", ArtworkCatalog()):
            first = server.resolve_album_artwork({
                "videoId": "video000001",
                "title": "Same Recording",
                "artist": "Same Artist",
                "albumId": "album000001",
                "durationSeconds": 180,
            })
            second = server.resolve_album_artwork({
                "videoId": "video000002",
                "title": "Same Recording",
                "artist": "Same Artist",
                "albumId": "album000002",
                "durationSeconds": 180,
            })

        self.assertIsNotNone(first)
        self.assertIsNotNone(second)
        assert first is not None and second is not None
        self.assertEqual(first["albumId"], "album000001")
        self.assertEqual(second["albumId"], "album000002")
        self.assertEqual(first["cover"], "https://lh3.googleusercontent.com/album000001=w320-h320-l90-rj")
        self.assertEqual(second["cover"], "https://lh3.googleusercontent.com/album000002=w320-h320-l90-rj")

    def test_album_artwork_batch_ignores_invalid_ids_and_limits_batch_size(self) -> None:
        result = server.resolve_album_artwork_batch([
            {"videoId": "not-a-video-id", "title": "Bad", "artist": "Artist"},
            {"videoId": "vid00000003", "title": "Song", "artist": "Artist"},
        ])

        self.assertEqual(result, {"artworks": []})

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
