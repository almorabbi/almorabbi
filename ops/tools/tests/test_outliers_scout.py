"""Offline regression tests for Al-Morabbi YouTube Recent Outliers Scout."""
from __future__ import annotations

from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import MagicMock

ROOT = Path(__file__).resolve().parents[3]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from ops.youtube import outliers_scout as scout


class WatchlistValidationTests(unittest.TestCase):
    def test_committed_watchlist_covers_all_three_niches_cleanly(self):
        channels = scout.load_watchlist(scout.DEFAULT_WATCHLIST_PATH)
        self.assertGreaterEqual(len(channels), 12)
        niches = {c["niche"] for c in channels}
        self.assertEqual(
            niches,
            {"values_parenting", "kg_homeschooling", "family_stories_activities"},
        )
        for ch in channels:
            self.assertTrue(ch["channel_id"].startswith("UC"), ch["channel_id"])
            self.assertTrue(ch["uploads_playlist_id"].startswith("UU"), ch["uploads_playlist_id"])
            self.assertIn(ch["lang"], {"ar", "en"})

    def test_load_watchlist_rejects_duplicates(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / "wl.json"
            p.write_text(
                json.dumps({
                    "channels": [
                        {"channel_id": "UC1", "title": "A", "niche": "values_parenting"},
                        {"channel_id": "UC1", "title": "B", "niche": "kg_homeschooling"},
                    ]
                }),
                encoding="utf-8",
            )
            with self.assertRaises(ValueError):
                scout.load_watchlist(p)


class DurationAndCohortTests(unittest.TestCase):
    def test_parse_iso8601_duration(self):
        self.assertEqual(scout.parse_iso8601_duration("PT45S"), 45)
        self.assertEqual(scout.parse_iso8601_duration("PT1M15S"), 75)
        self.assertEqual(scout.parse_iso8601_duration("PT1H2M3S"), 3723)
        self.assertEqual(scout.parse_iso8601_duration("P1DT10S"), 86410)
        self.assertIsNone(scout.parse_iso8601_duration("P0D"))
        self.assertIsNone(scout.parse_iso8601_duration(""))

    def test_classify_short_vs_vod(self):
        self.assertEqual(scout.classify_content_type(59), "short")
        self.assertEqual(scout.classify_content_type(60), "short")
        self.assertEqual(scout.classify_content_type(61), "vod")
        self.assertEqual(scout.classify_content_type(120, title="نصيحة سريعة #shorts"), "short")
        self.assertEqual(scout.classify_content_type(181, title="درس طويل #shorts"), "vod")


class OutlierDetectionTests(unittest.TestCase):
    def setUp(self):
        self.now = datetime(2026, 12, 5, 9, 0, tzinfo=timezone.utc)
        self.channel = {
            "channel_id": "UCtest",
            "title": "قناة تجربة",
            "handle": "@test",
            "uploads_playlist_id": "UUtest",
            "niche": "values_parenting",
            "lang": "ar",
        }

    def _vid(self, vid: str, views: int | None, days_ago: float, ctype: str = "short") -> dict:
        pub = (self.now - timedelta(days=days_ago)).isoformat().replace("+00:00", "Z")
        return {
            "video_id": vid,
            "title": "ليه طفلك بيعاند؟ 3 خطوات" if views and views >= 4000 else "حلقة عادية",
            "description": "وصف عن التربية",
            "tags": [],
            "published_at": pub,
            "duration_sec": 45 if ctype == "short" else 600,
            "content_type": ctype,
            "views": views,
            "likes": 100,
            "comments": 10,
            "url": f"https://www.youtube.com/watch?v={vid}",
        }

    def test_excludes_historical_popular_immature_and_detects_exact_4x(self):
        # Sorted mature views (7 items): [900, 950, 1000, 1000, 1050, 3990, 4000] -> median = 1000!
        videos = [
            self._vid("v_old_hit", 9_000_000, days_ago=120),
            self._vid("v_immature", 500_000, days_ago=1),
            self._vid("v_none", None, days_ago=5),
            self._vid("v1", 900, days_ago=10),
            self._vid("v2", 950, days_ago=12),
            self._vid("v3", 1000, days_ago=14),
            self._vid("v4", 1000, days_ago=16),
            self._vid("v5", 1050, days_ago=18),
            self._vid("v_below", 3990, days_ago=20),
            self._vid("v_exact", 4000, days_ago=22),
        ]
        # Sorted mature views (7 items): [900, 950, 1000, 1000, 1050, 3990, 4000] -> median = 1000!
        res = scout.analyze_channel_outliers(
            self.channel,
            videos,
            now_utc=self.now,
            window_days=90,
            min_age_hours=48.0,
            min_channel_videos=5,
            min_multiplier=4.0,
            min_views=1000,
        )
        self.assertEqual(res["status"], "ok")
        self.assertEqual(res["mature_videos_in_window"], 7)
        self.assertEqual(res["immature_excluded"], 1)
        self.assertEqual(res["missing_views_excluded"], 1)
        self.assertEqual(res["recent_median_views"], 1000.0)
        self.assertEqual([o["video_id"] for o in res["outliers"]], ["v_exact"])
        self.assertEqual(res["outliers"][0]["multiplier"], 4.0)
        self.assertEqual(res["outliers"][0]["hook_analysis"]["hook_window"], "0-3s")
        self.assertIn("question_hook", res["outliers"][0]["hook_analysis"]["patterns"])

    def test_insufficient_sample_returns_none_median(self):
        videos = [self._vid(f"v{i}", 2000, days_ago=5 + i) for i in range(4)]
        res = scout.analyze_channel_outliers(self.channel, videos, now_utc=self.now, min_channel_videos=5)
        self.assertEqual(res["status"], "insufficient_sample")
        self.assertIsNone(res["recent_median_views"])
        self.assertEqual(res["outliers_count"], 0)


class ComplianceAndMockApiTests(unittest.TestCase):
    def test_validate_brief_compliance_enforces_redlines(self):
        outliers = [
            {
                "video_id": "abc123",
                "niche": "values_parenting",
                "content_type": "short",
                "multiplier": 6.5,
                "hook_analysis": {"primary_pattern": "question_hook"},
            }
        ]
        briefs = scout.build_compliant_briefs(outliers)
        self.assertEqual(len(briefs), 1)
        self.assertEqual(scout.validate_brief_compliance(briefs[0]), [])
        self.assertIn("https://tg-api.alsaba.cloud/go?ref=SV02", briefs[0]["tracked_url"])

        bad = dict(briefs[0], visual_direction="Close-up human face smiling", no_faces=False)
        errs = scout.validate_brief_compliance(bad)
        self.assertTrue(any("no_faces" in e for e in errs))
        self.assertTrue(any("forbidden face" in e for e in errs))

        bad_url = dict(briefs[0], tracked_url="https://play.google.com/store/apps/details?id=com.alsaba.almorabbi")
        errs_url = scout.validate_brief_compliance(bad_url)
        self.assertTrue(any("play.google.com" in e or "/go?ref=" in e for e in errs_url))

    def test_blocked_names_env_rejects_personal_name_leak(self):
        brief = scout.build_compliant_briefs(
            [
                {
                    "video_id": "abc",
                    "niche": "kg_homeschooling",
                    "content_type": "vod",
                    "multiplier": 5.0,
                    "hook_analysis": {"primary_pattern": "age_or_kg_home_framing"},
                }
            ]
        )[0]
        old = os.environ.get("ALMORABBI_BLOCKED_NAMES")
        os.environ["ALMORABBI_BLOCKED_NAMES"] = "sample_owner_token"
        try:
            leaked = dict(brief, title="Title with sample_owner_token inside")
            errs = scout.validate_brief_compliance(leaked)
            self.assertTrue(any("blocked personal term" in e for e in errs))
        finally:
            if old is None:
                os.environ.pop("ALMORABBI_BLOCKED_NAMES", None)
            else:
                os.environ["ALMORABBI_BLOCKED_NAMES"] = old

    def test_mocked_youtube_scan_stops_pagination_at_window_and_uses_num_retries(self):
        now = datetime(2026, 12, 5, 9, 0, tzinfo=timezone.utc)
        with tempfile.TemporaryDirectory() as tmp:
            wl = Path(tmp) / "wl.json"
            wl.write_text(
                json.dumps({
                    "channels": [
                        {
                            "channel_id": "UCm1",
                            "title": "Mock Channel",
                            "handle": "@mock",
                            "uploads_playlist_id": "UUm1",
                            "niche": "kg_homeschooling",
                            "lang": "en",
                        }
                    ]
                }),
                encoding="utf-8",
            )

            yt = MagicMock()
            yt.channels().list().execute.return_value = {
                "items": [
                    {
                        "id": "UCm1",
                        "snippet": {"title": "Mock Channel"},
                        "contentDetails": {"relatedPlaylists": {"uploads": "UUm1"}},
                        "statistics": {"subscriberCount": "15000"},
                    }
                ]
            }
            # Page 1 has 6 recent items; Page 2 has only old (>90d) items so Page 3 must NOT run.
            pl_page1 = [
                {
                    "contentDetails": {
                        "videoId": f"v{i}",
                        "videoPublishedAt": (now - timedelta(days=4 + i * 3)).isoformat().replace("+00:00", "Z"),
                    }
                }
                for i in range(6)
            ]
            pl_page2 = [
                {
                    "contentDetails": {
                        "videoId": "v_old",
                        "videoPublishedAt": (now - timedelta(days=120)).isoformat().replace("+00:00", "Z"),
                    }
                }
            ]
            yt.playlistItems().list().execute.side_effect = [
                {"items": pl_page1, "nextPageToken": "p2"},
                {"items": pl_page2, "nextPageToken": "SHOULD_NOT_BE_FETCHED"},
            ]
            yt.videos().list().execute.return_value = {
                "items": [
                    {
                        "id": f"v{i}",
                        "snippet": {
                            "title": "How to start KG at home without screens?" if i == 5 else f"Daily lesson {i}",
                            "description": "Homeschool tip",
                            "publishedAt": (now - timedelta(days=4 + i * 3)).isoformat().replace("+00:00", "Z"),
                        },
                        "contentDetails": {"duration": "PT40S"},
                        "statistics": {"viewCount": str(25000 if i == 5 else 2000), "likeCount": "100", "commentCount": "5"},
                    }
                    for i in range(6)
                ]
            }

            rep = scout.run_scan(watchlist_path=wl, yt_client=yt, now_utc=now, window_days=90, max_pages=10)
            self.assertEqual(rep["outliers_found"], 1)
            self.assertEqual(rep["outliers"][0]["video_id"], "v5")
            self.assertEqual(rep["outliers"][0]["multiplier"], 12.5)
            self.assertEqual(rep["api_calls"], 4)  # channels + 2 playlistItems pages + 1 videos batch
            self.assertEqual(yt.playlistItems().list().execute.call_count, 2)
            for call in yt.playlistItems().list().execute.call_args_list:
                self.assertEqual(call.kwargs.get("num_retries"), 4)
            md = scout.render_markdown_report(rep)
            self.assertIn("Mock Channel", md)
            self.assertIn("12.5x", md)

    def test_mixed_cohort_channel_computes_separate_short_and_vod_medians(self):
        now = datetime(2026, 12, 5, 9, 0, tzinfo=timezone.utc)
        ch = {
            "channel_id": "UCmix",
            "title": "أطفال | مختلطة",
            "handle": "@mix",
            "uploads_playlist_id": "UUmix",
            "niche": "kg_homeschooling",
            "lang": "ar",
        }
        shorts = [
            {
                "video_id": f"s{i}",
                "title": "العناد والغضب" if i == 4 else f"شورت {i}",
                "description": "",
                "tags": [],
                "published_at": (now - timedelta(days=5 + i)).isoformat().replace("+00:00", "Z"),
                "duration_sec": 35,
                "content_type": "short",
                "views": 6000 if i == 4 else 1000,
                "url": f"https://www.youtube.com/watch?v=s{i}",
            }
            for i in range(5)
        ]
        vods = [
            {
                "video_id": f"v{i}",
                "title": "حلقة روضة البيت" if i == 4 else f"فيديو طويل {i}",
                "description": "",
                "tags": [],
                "published_at": (now - timedelta(days=15 + i)).isoformat().replace("+00:00", "Z"),
                "duration_sec": 700,
                "content_type": "vod",
                "views": 50000 if i == 4 else 10000,
                "url": f"https://www.youtube.com/watch?v=v{i}",
            }
            for i in range(5)
        ]
        res = scout.analyze_channel_outliers(ch, shorts + vods, now_utc=now)
        self.assertEqual(res["shorts_median_views"], 1000.0)
        self.assertEqual(res["vod_median_views"], 10000.0)
        by_id = {o["video_id"]: o for o in res["outliers"]}
        self.assertEqual(set(by_id.keys()), {"s4", "v4"})
        self.assertEqual(by_id["s4"]["baseline_scope"], "cohort_short")
        self.assertEqual(by_id["s4"]["multiplier"], 6.0)
        self.assertIn("pain_point_behavior", by_id["s4"]["hook_analysis"]["patterns"])
        self.assertEqual(by_id["v4"]["baseline_scope"], "cohort_vod")
        self.assertEqual(by_id["v4"]["multiplier"], 5.0)

        # Ensure pipe in channel title is escaped in BOTH Markdown tables!
        rep = scout.run_scan(
            watchlist_path=self._write_wl([ch]),
            fixture_data={"videos_by_channel": {"UCmix": shorts + vods}},
            now_utc=now,
        )
        md = scout.render_markdown_report(rep)
        self.assertIn(r"أطفال \| مختلطة", md)
        for line in md.splitlines():
            if line.startswith("| ") and "أطفال" in line:
                # Escaped pipes must not inflate table columns
                self.assertEqual(line.replace(r"\|", "X").count("|"), 11 if "full (" in line else 10)

    def _write_wl(self, channels: list[dict]) -> Path:
        td = Path(tempfile.mkdtemp())
        self.addCleanup(lambda: td.exists() and __import__("shutil").rmtree(td))
        p = td / "wl.json"
        p.write_text(json.dumps({"channels": channels}), encoding="utf-8")
        return p

    def test_handles_404_playlist_quota_json_error_truncation_and_window_bounds(self):
        class _Resp:
            def __init__(self, status: int):
                self.status = status

        class _FakeHttpErr(Exception):
            def __init__(self, status: int, reason: str):
                super().__init__(f"HTTP {status}")
                self.resp = _Resp(status)
                self.content = json.dumps({"error": {"errors": [{"reason": reason}]}}).encode()

        self.assertTrue(scout._is_quota_error(_FakeHttpErr(403, "quotaExceeded")))
        self.assertFalse(scout._is_quota_error(_FakeHttpErr(403, "forbidden")))
        self.assertTrue(scout._is_not_found_error(_FakeHttpErr(404, "playlistNotFound")))

        now = datetime(2026, 12, 5, 9, 0, tzinfo=timezone.utc)
        with self.assertRaises(ValueError):
            scout.run_scan(watchlist_path=self._write_wl([]), window_days=91, now_utc=now)
        with self.assertRaises(ValueError):
            scout.run_scan(watchlist_path=self._write_wl([]), window_days=0, now_utc=now)

        # 404 playlistNotFound must record channel error without crashing
        wl_404 = self._write_wl([{
            "channel_id": "UC404", "title": "Empty", "handle": "@empty",
            "uploads_playlist_id": "UU404", "niche": "values_parenting", "lang": "ar",
        }])
        yt404 = MagicMock()
        yt404.channels().list().execute.return_value = {"items": []}
        yt404.playlistItems().list().execute.side_effect = _FakeHttpErr(404, "playlistNotFound")
        rep404 = scout.run_scan(watchlist_path=wl_404, yt_client=yt404, now_utc=now)
        self.assertEqual(rep404["channels"][0]["status"], "playlist_not_found")

        # Quota error raises when allow_quota_stop=False, stops gracefully when True
        ytq = MagicMock()
        ytq.channels().list().execute.side_effect = _FakeHttpErr(403, "quotaExceeded")
        with self.assertRaises(_FakeHttpErr):
            scout.run_scan(watchlist_path=wl_404, yt_client=ytq, now_utc=now, allow_quota_stop=False)
        repq = scout.run_scan(watchlist_path=wl_404, yt_client=ytq, now_utc=now, allow_quota_stop=True)
        self.assertTrue(repq["quota_stopped"])

        # Truncation at max_pages=1 when nextPageToken remains non-empty
        yt_trunc = MagicMock()
        yt_trunc.channels().list().execute.return_value = {"items": []}
        yt_trunc.playlistItems().list().execute.return_value = {
            "items": [{
                "contentDetails": {
                    "videoId": f"t{i}",
                    "videoPublishedAt": (now - timedelta(days=5 + i)).isoformat().replace("+00:00", "Z"),
                }
            } for i in range(5)],
            "nextPageToken": "MORE_PAGES",
        }
        yt_trunc.videos().list().execute.return_value = {
            "items": [{
                "id": f"t{i}",
                "snippet": {"title": f"T{i}", "description": "", "publishedAt": (now - timedelta(days=5 + i)).isoformat().replace("+00:00", "Z")},
                "contentDetails": {"duration": "PT30S"},
                "statistics": {"viewCount": "2000"},
            } for i in range(5)]
        }
        reptr = scout.run_scan(watchlist_path=wl_404, yt_client=yt_trunc, now_utc=now, max_pages=1)
        self.assertEqual(reptr["channels_truncated"], 1)
        self.assertTrue(reptr["channels"][0]["truncated"])
        self.assertIn("partial (>=", scout.render_markdown_report(reptr))

    def test_validate_brief_compliance_checks_all_5_palette_colors_and_cta_url(self):
        brief = scout.build_compliant_briefs([{
            "video_id": "x1", "niche": "values_parenting", "content_type": "short",
            "multiplier": 5.0, "hook_analysis": {"primary_pattern": "question_hook"},
        }])[0]
        bad_pal = json.loads(json.dumps(brief))
        bad_pal["palette"]["deep_teal"] = "#000000"
        self.assertTrue(any("deep_teal" in e for e in scout.validate_brief_compliance(bad_pal)))

        bad_cta = dict(brief, cta="تطبيق المربّي مجاني بدون رابط التتبع")
        self.assertTrue(any("exact tracked_url" in e for e in scout.validate_brief_compliance(bad_cta)))
