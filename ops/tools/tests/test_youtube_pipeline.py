"""Offline regression tests for the isolated Al-Morabbi YouTube pipeline and scorecard."""
from __future__ import annotations

from datetime import datetime, timezone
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

from ops.youtube import almorabbi_yt_publish as pub
from ops.youtube import catalog
from ops.youtube import scorecard


class CatalogValidationTests(unittest.TestCase):
    def test_full_catalog_passes_metadata_and_unique_clip_groups(self):
        all_items = catalog.build_video_catalog(include_held=True)
        self.assertGreaterEqual(len(all_items), 23)
        for item in all_items:
            errs = catalog.validate_metadata(item)
            self.assertEqual(errs, [], f"{item.slug} failed metadata checks: {errs}")
        shorts_all = [i for i in all_items if i.content_type == "short"]
        self.assertEqual(catalog.check_unique_clip_groups(shorts_all), [])

        active = catalog.build_video_catalog()
        self.assertEqual(catalog.HELD_VIDEO_REFS, frozenset())
        self.assertEqual(len(active), 23)
        self.assertEqual([i.video_ref for i in active[:7]], [f"VD{n}" for n in range(17, 24)])
        self.assertEqual(sum(1 for i in active if i.content_type == "short"), 21)
        self.assertEqual(sum(1 for i in active if i.content_type == "vod"), 2)
        self.assertEqual({i.video_ref for i in active if i.kg_disclaimer}, {"VD35", "VD36", "VD37", "VD38", "VD41", "VD42"})

    def test_rejects_angle_brackets_play_url_and_deprecated_paths(self):
        bad = catalog.VideoAsset(
            slug="bad_item",
            content_type="short",
            category="cat3_flow",
            lang="ar",
            rel_path="videos/noor-campaign/v1_remember_vo.mp4",
            clip_group="dup",
            video_ref="VD01",
            desc_ref="SV02",
            title="عنوان فيه <قوس>",
            hook="h",
            summary="Play: https://play.google.com/store/apps/details?id=com.alsaba.almorabbi",
            question="سؤال؟",
            tags=("a", "b"),
            priority=1,
            contains_synthetic_media=False,
        )
        errs = catalog.validate_metadata(bad)
        joined = "\n".join(errs)
        self.assertIn("deprecated/forbidden token 'noor-campaign'", joined)
        self.assertIn("angle brackets", joined)
        self.assertIn("play.google.com", joined)
        self.assertIn("contains_synthetic_media must be True", joined)


class IsolationAndSchedulingTests(unittest.TestCase):
    def test_secrets_paths_are_strictly_isolated_under_repo(self):
        with patch_env({"ALMORABBI_YT_CLIENT_SECRETS": "", "ALMORABBI_YT_TOKEN": ""}):
            paths = pub.resolve_paths()
        self.assertEqual(paths["client_secrets"], ROOT / ".secrets" / "almorabbi_client_secrets.json")
        self.assertEqual(paths["token_path"], ROOT / ".secrets" / "almorabbi_yt_token.pickle")
        with tempfile.TemporaryDirectory() as tmp:
            missing = Path(tmp) / "missing_secrets.json"
            with self.assertRaises(FileNotFoundError):
                pub.run_oauth_flow(client_secrets=missing, token_path=Path(tmp) / "tok.pickle")

    def test_channel_identity_guard_fails_closed(self):
        yt = MagicMock()
        yt.channels.return_value.list.return_value.execute.return_value = {
            "items": [{"id": "UC_WRONG", "snippet": {"title": "Other Channel"}}]
        }
        with self.assertRaises(PermissionError):
            pub.assert_right_channel(yt, "UC_WRONG", require_expected=True)

        yt.channels.return_value.list.return_value.execute.return_value = {
            "items": [{"id": "UC_ALMO_OK", "snippet": {"title": "المربّي الذكي | Al-Morabbi"}}]
        }
        with self.assertRaises(PermissionError):
            pub.assert_right_channel(yt, "UC_DIFFERENT", require_expected=True)
        with self.assertRaises(PermissionError):
            pub.assert_right_channel(yt, None, require_expected=True)

        cid, title = pub.assert_right_channel(yt, "UC_ALMO_OK", require_expected=True)
        self.assertEqual(cid, "UC_ALMO_OK")
        self.assertIn("المربّي", title)

    def test_short_slots_strictly_one_per_utc_day_in_cairo_window(self):
        now = datetime(2026, 12, 1, 10, 0, tzinfo=timezone.utc)  # 12:00 Africa/Cairo
        taken: set[str] = set()
        slots = [pub.next_short_slot(now, taken) for _ in range(5)]
        utc_days = [s.date().isoformat() for s in slots]
        self.assertEqual(len(utc_days), len(set(utc_days)))
        for s in slots:
            cairo = s.astimezone(pub.CAIRO_TZ)
            minutes = cairo.hour * 60 + cairo.minute
            self.assertGreaterEqual(minutes, 12 * 60 + 30)
            self.assertLessEqual(minutes, 14 * 60 + 30)


class UploadLifecycleAndScorecardTests(unittest.TestCase):
    def test_insert_payload_and_comment_lifecycle(self):
        item = catalog.build_video_catalog()[0]
        pub_at = datetime(2026, 12, 2, 11, 0, tzinfo=timezone.utc)
        body = pub.build_insert_body(item, publish_at_utc=pub_at)
        self.assertTrue(body["status"]["containsSyntheticMedia"])
        self.assertEqual(body["status"]["privacyStatus"], "private")
        self.assertEqual(body["status"]["publishAt"], "2026-12-02T11:00:00Z")

        yt = MagicMock()
        yt.videos.return_value.list.return_value.execute.side_effect = [
            {"items": [{"status": {"privacyStatus": "private"}}]},
            {"items": [{"status": {"privacyStatus": "public"}}]},
        ]
        yt.commentThreads.return_value.insert.return_value.execute.return_value = {"id": "c_123"}

        with tempfile.TemporaryDirectory() as tmp:
            lp = Path(tmp) / "yt_ledger.json"
            ledger = {
                "channel_id": "UC_ALMO",
                "uploads": {
                    item.slug: {
                        "video_id": "v_abc",
                        "content_type": "short",
                        "comment_posted": False,
                    }
                },
            }
            pub.save_ledger(lp, ledger)
            # First pass while private -> skips comment.
            self.assertEqual(pub.run_sync_comments(yt, ledger, lp, items_by_slug={item.slug: item}), 0)
            # Second pass when public -> posts SV02 comment & persists ledger.
            self.assertEqual(pub.run_sync_comments(yt, ledger, lp, items_by_slug={item.slug: item}), 1)
            reloaded = pub.load_ledger(lp)
            self.assertTrue(reloaded["uploads"][item.slug]["comment_posted"])
            self.assertEqual(reloaded["uploads"][item.slug]["comment_id"], "c_123")
            comment_body = yt.commentThreads.return_value.insert.call_args.kwargs["body"]
            self.assertIn("ref=SV02", comment_body["snippet"]["topLevelComment"]["snippet"]["textOriginal"])

    def test_scorecard_separates_cohorts_and_never_fabricates_zeros(self):
        now = datetime(2026, 12, 5, 12, 0, tzinfo=timezone.utc)
        rows = [
            {
                "slug": "pp_01_prayer_joy",
                "video_id": "vid_short_1",
                "content_type": "short",
                "privacy_status": "public",
                "publish_at": "2026-12-01T11:00:00Z",  # >48h
                "views": 1000,
                "engaged_views": 420,
                "avd_sec": 18.4,
                "day1_views": 650,
                "subs_gained": 7,
                "comments": 4,
            },
            {
                "slug": "kg_parent_podcast_ar_vod",
                "video_id": "vid_vod_1",
                "content_type": "vod",
                "privacy_status": "public",
                "publish_at": "2026-12-05T00:00:00Z",  # <48h immature
                "views": None,
                "engaged_views": None,
                "avd_sec": None,
                "day1_views": None,
                "subs_gained": None,
                "comments": None,
            },
        ]
        kpis = [scorecard.compute_video_kpis(r, now_utc=now) for r in rows]
        self.assertTrue(kpis[0]["mature"])
        self.assertEqual(kpis[0]["engaged_ratio"], 0.42)
        self.assertEqual(kpis[0]["subs_per_1k"], 7.0)
        self.assertFalse(kpis[1]["mature"])
        self.assertIsNone(kpis[1]["engaged_ratio"])

        md = scorecard.render_scorecard_markdown(kpis, go_clicks={"SV02": 14, "VD17": 3}, now_utc=now)
        self.assertIn("creatorContentType==shorts", md)
        self.assertIn("creatorContentType==videoOnDemand", md)
        self.assertIn("42.0%", md)
        self.assertIn("not measured", md)
        self.assertIn("`SV02`: 14 clicks", md)

    def test_fetch_analytics_rows_uses_camelcase_creator_content_type_filters(self):
        seen_filters = []
        yt = MagicMock()
        yt.videos.return_value.list.return_value.execute.return_value = {
            "items": [{
                "id": "vid_short_1",
                "snippet": {"publishedAt": "2026-12-01T11:00:00Z"},
                "status": {"privacyStatus": "private", "publishAt": "2026-12-02T11:00:00Z"},
                "statistics": {},
            }]
        }

        class FakeReports:
            def query(self, **kwargs):
                seen_filters.append(kwargs.get("filters"))
                if kwargs.get("filters") in ("creatorContentType==SHORTS", "creatorContentType==VIDEO_ON_DEMAND"):
                    raise ValueError(f"invalid uppercase filter {kwargs.get('filters')}")
                req = MagicMock()
                req.execute.return_value = {"columnHeaders": [], "rows": []}
                return req

        yta = MagicMock()
        yta.reports.return_value = FakeReports()

        ledger = {
            "uploads": {
                "pp_01_prayer_joy": {
                    "video_id": "vid_short_1",
                    "content_type": "short",
                    "video_ref": "VD17",
                    "desc_ref": "SV02",
                    "publish_at": "2026-12-02T11:00:00Z",
                }
            }
        }
        rows = scorecard.fetch_analytics_rows(yt, yta, ledger, now_utc=datetime(2026, 12, 1, 14, 0, tzinfo=timezone.utc))
        self.assertEqual(seen_filters, ["creatorContentType==shorts", "creatorContentType==videoOnDemand"])
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["video_id"], "vid_short_1")

    def test_cmd_run_quota_stop_preserves_partial_ledger_and_returns_zero(self):
        with tempfile.TemporaryDirectory() as tmp:
            media_root = Path(tmp) / "scratch"
            items = catalog.build_video_catalog()[:2]
            for it in items:
                p = it.resolve_path(media_root)
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_bytes(b"fake_mp4")
            lp = Path(tmp) / "yt_ledger.json"
            tok = Path(tmp) / "tok.pickle"
            tok.write_bytes(b"tok")

            fake_yt = MagicMock()
            fake_yt.channels.return_value.list.return_value.execute.return_value = {
                "items": [{"id": "UC_ALMO", "snippet": {"title": "المربّي"}}]
            }
            fake_yt.videos.return_value.list.return_value.execute.return_value = {
                "items": [{"status": {"uploadStatus": "processed", "privacyStatus": "private", "publishAt": "2026-12-02T11:00:00Z"}, "contentDetails": {"duration": "PT20S"}}]
            }

            class FakeQuotaErr(Exception):
                content = b'{"error": {"errors": [{"reason": "quotaExceeded"}]}}'

            call_idx = {"n": 0}

            def fake_upload(yt, item, **_kw):
                call_idx["n"] += 1
                if call_idx["n"] == 1:
                    return "vid_one"
                raise FakeQuotaErr("quota")

            fake_specs = {
                "duration": 22.0,
                "size": 100_000,
                "width": 1080,
                "height": 1920,
                "video_codec": "h264",
                "pix_fmt": "yuv420p",
                "has_audio": True,
                "audio_codec": "aac",
                "sha256": "abc",
            }
            with unittest.mock.patch.object(catalog, "validate_video_file", return_value=([], fake_specs)), \
                 unittest.mock.patch.object(pub, "load_credentials", return_value=object()), \
                 unittest.mock.patch.object(pub, "build_youtube_services", return_value=(fake_yt, MagicMock())), \
                 unittest.mock.patch.object(pub, "upload_video", side_effect=fake_upload):
                rc = pub.main([
                    "--token-path", str(tok),
                    "--ledger-path", str(lp),
                    "--media-root", str(media_root),
                    "--expected-channel-id", "UC_ALMO",
                    "run", "--max-uploads", "2", "--allow-quota-stop",
                ])
            self.assertEqual(rc, 0)
            saved = pub.load_ledger(lp)
            self.assertIn(items[0].slug, saved["uploads"])
            self.assertNotIn(items[1].slug, saved["uploads"])

    def test_upload_video_does_not_pass_num_retries_to_insert(self):
        item = catalog.build_video_catalog()[0]

        class StrictRequest:
            def __init__(self):
                self.next_chunk_calls = []

            def next_chunk(self, num_retries=0):
                self.next_chunk_calls.append(num_retries)
                return None, {"id": "vid_fixed_123"}

        req = StrictRequest()

        class StrictVideosResource:
            def insert(self, *, part, body, media_body):
                self.seen = (part, body, media_body)
                return req

        videos_res = StrictVideosResource()

        class StrictYT:
            def videos(self):
                return videos_res

        fake_googleapiclient_http = MagicMock()
        with tempfile.TemporaryDirectory() as tmp:
            media = Path(tmp) / "clip.mp4"
            media.write_bytes(b"mp4bytes")
            with unittest.mock.patch.dict(sys.modules, {"googleapiclient.http": fake_googleapiclient_http}):
                vid = pub.upload_video(
                    StrictYT(),
                    item,
                    media_path=media,
                    publish_at_utc=datetime(2026, 12, 2, 11, 0, tzinfo=timezone.utc),
                    num_retries=4,
                )
        self.assertEqual(vid, "vid_fixed_123")
        self.assertEqual(req.next_chunk_calls, [4])

    def test_kg_home_items_unheld_and_explicit_holds_still_blocked_from_upload(self):
        all_by_slug = {i.slug: i for i in catalog.build_video_catalog(include_held=True)}
        kg_short = all_by_slug["kg_reel_01_ar_concept"]
        kg_vod = all_by_slug["kg_parent_podcast_ar_vod"]

        with tempfile.TemporaryDirectory() as tmp:
            media_root = Path(tmp) / "scratch"
            for item in all_by_slug.values():
                p = item.resolve_path(media_root)
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_bytes(b"x" * 60_000)

            fake_specs = {
                "duration": 22.0,
                "size": 60_000,
                "width": 1080,
                "height": 1920,
                "video_codec": "h264",
                "pix_fmt": "yuv420p",
                "has_audio": True,
                "audio_codec": "aac",
                "sha256": "abc",
            }
            with unittest.mock.patch.object(catalog, "validate_video_file", return_value=([], fake_specs)):
                planned, errors = pub.validate_catalog_and_plan(
                    media_root=media_root,
                    ledger={"uploads": {}},
                    require_all_files=True,
                )
            self.assertEqual(errors, [])
            planned_refs = {p["item"].video_ref for p in planned}
            self.assertTrue({"VD35", "VD36", "VD37", "VD38", "VD41", "VD42"}.issubset(planned_refs))
            self.assertEqual(len(planned), 23)
            self.assertFalse(catalog.is_item_held(kg_short))
            self.assertFalse(catalog.is_item_held(kg_vod))

            manual_held_item = catalog.VideoAsset(
                slug="synthetic_manual_hold",
                content_type="short",
                category="cat3_flow",
                lang="ar",
                rel_path="launch/kg_home_ultra_pack/reels/kg_reel_01_ar_concept.mp4",
                clip_group="grp_manual_hold",
                video_ref="VD98",
                desc_ref="SV02",
                title="عنوان اختباري",
                hook="h",
                summary="ملخص",
                question="سؤال؟",
                tags=("المربّي",),
                priority=99,
                hold_reason="manual_hold",
            )
            self.assertTrue(catalog.is_item_held(manual_held_item))
            with self.assertRaises(PermissionError):
                pub.upload_video(
                    MagicMock(),
                    manual_held_item,
                    media_path=kg_short.resolve_path(media_root),
                    publish_at_utc=datetime(2026, 12, 2, 11, 0, tzinfo=timezone.utc),
                )

            with unittest.mock.patch.object(catalog, "HELD_VIDEO_REFS", frozenset({"VD99"})):
                ref_held_item = catalog.VideoAsset(
                    slug="synthetic_vd99",
                    content_type="short",
                    category="cat3_flow",
                    lang="ar",
                    rel_path="launch/kg_home_ultra_pack/reels/kg_reel_01_ar_concept.mp4",
                    clip_group="grp_vd99",
                    video_ref="VD99",
                    desc_ref="SV02",
                    title="عنوان اختباري",
                    hook="h",
                    summary="ملخص",
                    question="سؤال؟",
                    tags=("المربّي",),
                    priority=99,
                    hold_reason=None,
                )
                self.assertTrue(catalog.is_item_held(ref_held_item))
                with self.assertRaises(PermissionError):
                    pub.upload_video(
                        MagicMock(),
                        ref_held_item,
                        media_path=kg_short.resolve_path(media_root),
                        publish_at_utc=datetime(2026, 12, 2, 11, 0, tzinfo=timezone.utc),
                    )


class patch_env:
    def __init__(self, updates: dict[str, str]):
        self.updates = updates
        self.prev: dict[str, str | None] = {}

    def __enter__(self):
        for k, v in self.updates.items():
            self.prev[k] = os.environ.get(k)
            if v == "":
                os.environ.pop(k, None)
            else:
                os.environ[k] = v

    def __exit__(self, *_args):
        for k, v in self.prev.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v


if __name__ == "__main__":
    unittest.main()
