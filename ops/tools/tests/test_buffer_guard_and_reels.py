"""Regression tests for Buffer allowlist, brand guard, /go attribution, and clean captions."""
from __future__ import annotations

import contextlib
import importlib.util
import io
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[3]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from ops.tools import buffer_guard

POSTER_SPEC = importlib.util.spec_from_file_location(
    "social_media_autoposter", ROOT / "ops" / "tools" / "social_media_autoposter.py"
)
poster = importlib.util.module_from_spec(POSTER_SPEC)
POSTER_SPEC.loader.exec_module(poster)

REELS_SPEC = importlib.util.spec_from_file_location(
    "publish_reels_to_buffer", ROOT / "scripts" / "publish_reels_to_buffer.py"
)
reels_pub = importlib.util.module_from_spec(REELS_SPEC)
REELS_SPEC.loader.exec_module(reels_pub)

FB_CH = {"id": "6ae821d7e29c69a17133afb0", "service": "facebook", "name": "المربّي الذكي"}
IG_CH = {"id": "6ae82196e29c69a17133ab9a", "service": "instagram", "name": "almorabbi"}
FOREIGN_CH = {"id": "6a0000000000000000000000", "service": "tiktok", "name": "personal.handle"}


class BufferGuardTests(unittest.TestCase):
    def test_allowlist_contains_only_almorabbi_fb_and_ig(self):
        self.assertEqual(
            buffer_guard.ALLOWED_BUFFER_CHANNEL_IDS,
            frozenset({"6ae821d7e29c69a17133afb0", "6ae82196e29c69a17133ab9a"}),
        )

    def test_filter_skips_foreign_channel_and_keeps_fb_ig(self):
        safe, skipped = buffer_guard.filter_safe_buffer_channels([FB_CH, IG_CH, FOREIGN_CH])
        self.assertEqual([c["id"] for c in safe], [FB_CH["id"], IG_CH["id"]])
        self.assertEqual([c["id"] for c in skipped], [FOREIGN_CH["id"]])

    def test_drifted_allowlisted_channel_fails_closed(self):
        drifted = {"id": FB_CH["id"], "service": "facebook", "name": "Unrelated Channel"}
        with self.assertRaises(PermissionError):
            buffer_guard.validate_buffer_channel(drifted)

        wrong_service = {"id": IG_CH["id"], "service": "tiktok", "name": "almorabbi"}
        with self.assertRaises(ValueError):
            buffer_guard.validate_buffer_channel(wrong_service)

        with self.assertRaises(PermissionError):
            buffer_guard.validate_buffer_channel(FOREIGN_CH)

    def test_build_go_url_never_allows_invalid_code_or_utm_campaign(self):
        url = buffer_guard.build_go_url("https://tg-api.alsaba.cloud/", "sv03", utm_content="tip_0-3_001")
        self.assertEqual(url, "https://tg-api.alsaba.cloud/go?ref=SV03&utm_content=tip_0-3_001")
        self.assertNotIn("utm_campaign", url)
        with self.assertRaises(ValueError):
            buffer_guard.build_go_url("https://tg-api.alsaba.cloud", "INVALID")


class AutoposterIsolationTests(unittest.TestCase):
    def test_format_post_text_uses_ot01_not_raw_play_url(self):
        text = poster.format_post_text({"id": "tip_4-6_001", "category": "العبادة", "text": "نصيحة مفيدة"})
        self.assertIn("https://tg-api.alsaba.cloud/go?ref=OT01&utm_content=tip_4-6_001", text)
        self.assertNotIn("play.google.com", text)
        self.assertIn("<b>", text)

    def test_get_buffer_profiles_filters_out_foreign_channel(self):
        org_resp = Mock()
        org_resp.json.return_value = {"data": {"account": {"organizations": [{"id": "org1"}]}}}
        ch_resp = Mock()
        ch_resp.json.return_value = {"data": {"channels": [FB_CH, IG_CH, FOREIGN_CH]}}
        with patch.object(poster, "BUFFER_TOKEN", "tok"), patch.object(
            poster.requests, "post", side_effect=[org_resp, ch_resp]
        ):
            channels = poster.get_buffer_profiles()
        self.assertEqual([c["id"] for c in channels], [FB_CH["id"], IG_CH["id"]])

    def test_post_to_buffer_strips_html_and_rewrites_per_channel_links(self):
        payloads = []

        def fake_post(url, headers=None, json=None, timeout=15):
            payloads.append(json["variables"]["input"])
            r = Mock()
            r.json.return_value = {"data": {"createPost": {"post": {"id": f"post_{len(payloads)}"}}}}
            return r

        tg_text = poster.format_post_text({"id": "tip_7-9_002", "category": "الصلاة", "text": "خطوة <هادئة>"})
        with patch.object(poster, "BUFFER_TOKEN", "tok"), patch.object(poster.requests, "post", side_effect=fake_post):
            ok = poster.post_to_buffer([FB_CH, IG_CH], tg_text, "https://tg-api.alsaba.cloud/img.webp", False, tip_id="tip_7-9_002")

        self.assertTrue(ok)
        self.assertEqual(len(payloads), 2)
        fb_text, ig_text = payloads[0]["text"], payloads[1]["text"]
        self.assertNotIn("<b>", fb_text)
        self.assertNotIn("</b>", ig_text)
        self.assertNotIn("play.google.com", fb_text)
        self.assertIn("ref=SV04&utm_content=tip_7-9_002", fb_text)
        self.assertIn("ref=SV03&utm_content=tip_7-9_002", ig_text)
        self.assertIn("<هادئة>", fb_text)

    def test_post_to_buffer_refuses_foreign_channel_and_empty_post_id(self):
        with patch.object(poster, "BUFFER_TOKEN", "tok"):
            with self.assertRaises(PermissionError):
                poster.post_to_buffer([FOREIGN_CH], "text", "", False)

        empty_id_resp = Mock()
        empty_id_resp.json.return_value = {"data": {"createPost": {}}}
        with patch.object(poster, "BUFFER_TOKEN", "tok"), patch.object(
            poster.requests, "post", return_value=empty_id_resp
        ):
            self.assertFalse(poster.post_to_buffer([FB_CH], "text", "", False))

    def test_telegram_only_flag_and_env_skip_buffer_completely(self):
        fake_tips = [{"id": "tip_0-3_001", "category": "رضّع (0-3)", "text": "نصيحة اختبارية", "image": None}]
        for mode in ("cli", "env"):
            with tempfile.TemporaryDirectory() as tmp:
                state_path = Path(tmp) / "autoposter_state.json"
                state_path.write_text(json.dumps({"last_posted_id": 14, "history": []}), encoding="utf-8")
                argv = ["social_media_autoposter.py", "--post-next"]
                env_updates = {"AUTOPOSTER_STATE_FILE": str(state_path)}
                if mode == "cli":
                    argv.append("--telegram-only")
                    env_updates["AUTOPOSTER_DISABLE_BUFFER"] = ""
                else:
                    env_updates["AUTOPOSTER_DISABLE_BUFFER"] = "1"

                with patch.dict(os.environ, env_updates), \
                     patch.object(poster, "STATE_FILE", state_path), \
                     patch.object(poster, "BUFFER_TOKEN", "active_tok"), \
                     patch.object(poster, "parse_tips", return_value=fake_tips), \
                     patch.object(poster, "post_to_telegram", return_value=True) as mock_tg, \
                     patch.object(poster, "get_buffer_profiles", side_effect=AssertionError("must not query Buffer")) as mock_prof, \
                     patch.object(poster, "post_to_buffer", side_effect=AssertionError("must not post to Buffer")) as mock_buf, \
                     patch.object(sys, "argv", argv):
                    poster.main()

                mock_tg.assert_called_once()
                mock_prof.assert_not_called()
                mock_buf.assert_not_called()
                saved = json.loads(state_path.read_text(encoding="utf-8"))
                self.assertEqual(saved["curated_last_posted_id"], "tip_0-3_001")
                self.assertTrue(saved["history"][-1]["telegram"])
                self.assertFalse(saved["history"][-1]["buffer"])

    def test_telegram_only_dry_run_omits_buffer_previews(self):
        fake_tips = [{"id": "tip_0-3_001", "category": "رضّع (0-3)", "text": "نصيحة اختبارية", "image": None}]
        buf = io.StringIO()
        with patch.object(poster, "parse_tips", return_value=fake_tips), \
             patch.object(poster, "load_state", return_value={"last_posted_id": 14, "history": []}), \
             patch.object(sys, "argv", ["social_media_autoposter.py", "--telegram-only", "--dry-run"]), \
             contextlib.redirect_stdout(buf):
            poster.main()
        out = buf.getvalue()
        self.assertIn("Telegram", out)
        self.assertIn("--telegram-only", out)
        self.assertNotIn("--- Buffer facebook", out)
        self.assertNotIn("--- Buffer instagram", out)

    def test_telegram_only_list_profiles_and_direct_buffer_calls_fail_closed(self):
        with patch.dict(os.environ, {"AUTOPOSTER_DISABLE_BUFFER": "1"}), \
             patch.object(poster, "BUFFER_TOKEN", "tok"), \
             patch.object(poster.requests, "post", side_effect=AssertionError("network must not be called")), \
             patch.object(sys, "argv", ["social_media_autoposter.py", "--telegram-only", "--list-profiles"]):
            poster.main()

        with patch.dict(os.environ, {"AUTOPOSTER_DISABLE_BUFFER": "1"}), \
             patch.object(poster, "BUFFER_TOKEN", "tok"), \
             patch.object(poster.requests, "post", side_effect=AssertionError("network must not be called")):
            self.assertEqual(poster.get_buffer_profiles(), [])
            with self.assertRaises(PermissionError):
                poster.post_to_buffer([FB_CH], "text", "", False)

    def test_load_dotenv_does_not_overwrite_exported_disable_buffer(self):
        with tempfile.TemporaryDirectory() as tmp:
            env_path = Path(tmp) / ".env"
            env_path.write_text("AUTOPOSTER_DISABLE_BUFFER=0\nAPI_BASE_URL=https://tg-api.alsaba.cloud\n", encoding="utf-8")
            with patch.dict(os.environ, {"AUTOPOSTER_DISABLE_BUFFER": "1"}):
                poster.load_dotenv(env_path)
                self.assertEqual(os.environ.get("AUTOPOSTER_DISABLE_BUFFER"), "1")
                self.assertTrue(poster._is_buffer_disabled(False))


class ReelsPublisherTests(unittest.TestCase):
    def test_build_caption_uses_tracked_go_url(self):
        cap = reels_pub.build_caption({"hook": "هوك", "caption": "نص", "hashtags": "#المربّي"}, ref_code="SV03", utm_content="kg_reel_01")
        self.assertIn("https://tg-api.alsaba.cloud/go?ref=SV03&utm_content=kg_reel_01", cap)
        self.assertNotIn("play.google.com", cap)

    def test_publish_to_buffer_enforces_allowlist_and_per_channel_attribution(self):
        with self.assertRaises(PermissionError):
            reels_pub.publish_to_buffer("https://x/v.mp4", "caption", [FOREIGN_CH], dry_run=True)

        sent_inputs = []

        def fake_post(url, headers=None, json=None, timeout=30):
            sent_inputs.append(json["variables"]["input"])
            r = Mock()
            r.json.return_value = {"data": {"createPost": {"post": {"id": f"p_{len(sent_inputs)}", "status": "scheduled"}}}}
            return r

        raw_caption = "💡 <b>عنوان</b>\n\n👉 https://play.google.com/store/apps/details?id=com.alsaba.almorabbi"
        with patch.object(reels_pub, "BUFFER_TOKEN", "tok"), patch.object(reels_pub.requests, "post", side_effect=fake_post):
            res = reels_pub.publish_to_buffer(
                "https://tg-api.alsaba.cloud/v.mp4",
                raw_caption,
                [FB_CH, IG_CH],
                dry_run=False,
                slug="kg_reel_04_en_overview",
                lang="en",
            )

        self.assertEqual(res[FB_CH["id"]], "p_1")
        self.assertEqual(res[IG_CH["id"]], "p_2")
        self.assertIn("ref=SV04&lang=en&utm_content=kg_reel_04_en_overview", sent_inputs[0]["text"])
        self.assertIn("ref=SV03&lang=en&utm_content=kg_reel_04_en_overview", sent_inputs[1]["text"])
        self.assertNotIn("<b>", sent_inputs[0]["text"])
        self.assertNotIn("play.google.com", sent_inputs[1]["text"])

    def test_use_dir_supports_external_worktree_scratch_paths(self):
        external = Path("/tmp/other-checkout/scratch/launch/kg_home_ultra_pack/reels")
        reels_pub.use_dir(external)
        self.assertEqual(reels_pub.REMOTE_REL, "scratch/launch/kg_home_ultra_pack/reels")
        self.assertEqual(
            reels_pub.REMOTE_DIR,
            "/root/tutor-guardian/scratch/launch/kg_home_ultra_pack/reels",
        )


if __name__ == "__main__":
    unittest.main()
