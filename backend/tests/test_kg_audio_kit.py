"""Tests for ops/tools/kg_home/kg_audio_kit.py using synthetic silence/tone files ONLY (zero generated voice)."""
from __future__ import annotations

import json
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parents[2]
TOOLS_DIR = REPO_ROOT / "ops/tools/kg_home"
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import kg_audio_kit as kit  # noqa: E402


def _make_padded_tone_wav(path: Path, *, lead_s: float = 0.6, tone_s: float = 0.8, trail_s: float = 0.6) -> None:
    ffmpeg = shutil.which("ffmpeg")
    assert ffmpeg, "ffmpeg required for audio processing smoke tests"
    # Concatenate silence + 440 Hz tone + silence into a mono 24 kHz WAV
    fc = (
        f"anullsrc=r=24000:cl=mono:d={lead_s}[s1];"
        f"sine=frequency=440:sample_rate=24000:duration={tone_s},volume=0.25[t];"
        f"anullsrc=r=24000:cl=mono:d={trail_s}[s2];"
        f"[s1][t][s2]concat=n=3:v=0:a=1[out]"
    )
    subprocess.run(
        [ffmpeg, "-y", "-hide_banner", "-loglevel", "error", "-filter_complex", fc, "-map", "[out]", str(path)],
        check=True, timeout=30,
    )


def test_inventory_full_and_pilot_counts_and_uniqueness():
    pilot = kit.build_inventory(pilot_only=True)
    # 3 letters (ب، م، ع) × (4 vowels + 1 name) + 2 words each = 21 clips
    assert len(pilot) == 21
    assert len({x["clip_id"] for x in pilot}) == 21
    assert len({x["rel_path"] for x in pilot}) == 21

    l1_inv = kit.build_inventory(include_l2=False)
    # 28 letters × 5 = 140 letter clips + 112 L1 final-bank words = 252 clips
    assert sum(1 for x in l1_inv if x["kind"] == "letter_sound") == 112
    assert sum(1 for x in l1_inv if x["kind"] == "letter_name") == 28
    assert sum(1 for x in l1_inv if x["kind"] == "word_audio") == 112
    assert len(l1_inv) == 252
    assert len({x["rel_path"] for x in l1_inv}) == 252

    full_inv = kit.build_inventory(include_l2=True)
    assert len(full_inv) == 140 + 341
    assert len({x["rel_path"] for x in full_inv}) == len(full_inv)

    # Default narrator voice matches story narrator in mobile/tool/gen_story_narration.py
    assert kit.DEFAULT_TTS_MODEL == "gemini-3.8-flash-tts"
    assert kit.DEFAULT_TTS_VOICE == "Algieba"


def test_quran_guard_refuses_ayah_brackets():
    with pytest.raises(kit.QuranRefusedError):
        kit.assert_not_quran("﴿ٱلْحَمْدُ لِلَّهِ رَبِّ ٱلْعَـٰلَمِينَ﴾")
    kit.assert_not_quran("بَابْ")


def test_process_audio_trims_silence_and_normalizes_lufs_and_peak(tmp_path):
    raw_wav = tmp_path / "tone_padded.wav"
    out_m4a = tmp_path / "out.m4a"
    _make_padded_tone_wav(raw_wav, lead_s=0.8, tone_s=0.9, trail_s=0.8)

    metrics = kit.process_audio_file(raw_wav, out_m4a)
    assert out_m4a.is_file() and metrics["bytes"] > 0
    assert len(metrics["sha256"]) == 64
    # Input was 2.5s (0.8 + 0.9 + 0.8); silence trimming + 280ms breathing pad reduces duration near ~1.2s
    assert 0.9 <= metrics["duration_s"] <= 1.55, metrics
    # Loudness normalized near -16 LUFS and true peak <= -1.8 dBFS (target -2.0 dBFS)
    assert metrics["integrated_lufs"] is not None and -19.5 <= metrics["integrated_lufs"] <= -13.5, metrics
    assert metrics["true_peak_dbfs"] <= -1.8, metrics


def test_retry_cap_moves_clip_to_text_only_and_register_blocks_unapproved(tmp_path):
    # Prepare synthetic tone audio and review state
    raw_wav = tmp_path / "tone.wav"
    _make_padded_tone_wav(raw_wav, lead_s=0.3, tone_s=0.7, trail_s=0.3)
    proc_m4a = tmp_path / "ba_fatha.m4a"
    m = kit.process_audio_file(raw_wav, proc_m4a)

    state_p = tmp_path / "state.json"
    state = kit.load_state(state_p)
    state["clips"]["l_ba_fatha"] = {
        "clip_id": "l_ba_fatha",
        "kind": "letter_sound",
        "key": "بَ",
        "rel_path": "docs/kg_home/audio/letters/ba_fatha.m4a",
        "source": "tts",
        "model": kit.DEFAULT_TTS_MODEL,
        "voice": kit.DEFAULT_TTS_VOICE,
        "ear_approved": False,
        "status": "pending_ear_review",
        "attempt": 1,
        "rejections": 0,
        "local_file": str(proc_m4a),
        "sha256": m["sha256"],
    }
    state["clips"]["l_mim_fatha"] = {
        "clip_id": "l_mim_fatha",
        "kind": "letter_sound",
        "key": "مَ",
        "rel_path": "docs/kg_home/audio/letters/mim_fatha.m4a",
        "source": "tts",
        "model": kit.DEFAULT_TTS_MODEL,
        "voice": kit.DEFAULT_TTS_VOICE,
        "ear_approved": False,
        "status": "pending_ear_review",
        "attempt": 1,
        "rejections": 0,
        "local_file": str(proc_m4a),
        "sha256": m["sha256"],
    }

    # Unapproved clips must NOT enter manifest.json
    manifest_p = tmp_path / "docs/kg_home/manifest.json"
    res0 = kit.register_approved_into_manifest(
        state, manifest_path=manifest_p, app_root=tmp_path, source_root=tmp_path, copy_files=True,
    )
    assert res0["added"] == [] and res0["total_assets"] == 0

    # Standalone CLI/API approve without Telegram collector evidence MUST be refused
    with pytest.raises(ValueError):
        kit.record_ear_decision(state, "l_ba_fatha", decision="approve")
    kit.save_state(state_p, state)
    cli_proc = subprocess.run(
        [sys.executable, str(TOOLS_DIR / "kg_audio_kit.py"), "record-decision",
         "--state", str(state_p), "--clip-id", "l_ba_fatha", "--decision", "approve"],
        capture_output=True, text=True,
    )
    assert cli_proc.returncode != 0
    assert json.loads(state_p.read_text(encoding="utf-8"))["clips"]["l_ba_fatha"]["status"] == "pending_ear_review"

    # Rejecting l_mim_fatha 3 times via Telegram "لا + السبب" moves it permanently to text_only
    reviewer = "reviewer-chat-42"
    sent_clips = [
        {"clip_id": "l_ba_fatha", "kind": "letter_sound", "key": "بَ", "message_id": 181},
        {"clip_id": "l_mim_fatha", "kind": "letter_sound", "key": "مَ", "message_id": 186},
    ]
    reject_events = [
        {"event_type": "reply", "update_id": 10, "message_id": 210, "reply_to_message_id": 186,
         "chat_id": reviewer, "from_id": reviewer, "date_iso": "2026-11-29", "text": "لا الحركة ممدودة"},
        {"event_type": "reply", "update_id": 11, "message_id": 211, "reply_to_message_id": 186,
         "chat_id": reviewer, "from_id": reviewer, "date_iso": "2026-11-29", "text": "لا ما زالت طويلة"},
        {"event_type": "reply", "update_id": 12, "message_id": 212, "reply_to_message_id": 186,
         "chat_id": reviewer, "from_id": reviewer, "date_iso": "2026-11-29", "text": "لا غير واضح"},
    ]
    sync_rej = kit.sync_decisions_from_telegram(
        state, collector_events=reject_events, sent_clips=sent_clips, reviewer_chat_id=reviewer
    )
    assert len(sync_rej["rejected_now"]) == 3
    r_mim = state["clips"]["l_mim_fatha"]
    assert r_mim["status"] == "text_only"
    assert r_mim["rejection_reasons"] == ["الحركة ممدودة", "ما زالت طويلة", "غير واضح"]
    assert kit.can_generate_attempt(r_mim)[0] is False
    kit.save_state(state_p, state)
    assert json.loads(state_p.read_text(encoding="utf-8"))["text_only_list"] == ["l_mim_fatha"]

    # Unclear / wrong-chat / wrong-reply-target messages MUST leave l_ba_fatha pending
    noisy_events = [
        {"event_type": "reply", "update_id": 20, "message_id": 220, "reply_to_message_id": 181,
         "chat_id": "stranger-99", "from_id": "stranger-99", "date_iso": "2026-11-29", "text": "تمام"},
        {"event_type": "reply", "update_id": 21, "message_id": 221, "reply_to_message_id": 999,
         "chat_id": reviewer, "from_id": reviewer, "date_iso": "2026-11-29", "text": "تمام"},
        {"event_type": "reply", "update_id": 22, "message_id": 222, "reply_to_message_id": 181,
         "chat_id": reviewer, "from_id": reviewer, "date_iso": "2026-11-29", "text": "ممكن نعيده لاحقًا"},
    ]
    sync_noisy = kit.sync_decisions_from_telegram(
        state, collector_events=noisy_events, sent_clips=sent_clips, reviewer_chat_id=reviewer
    )
    assert sync_noisy["approved_now"] == []
    assert state["clips"]["l_ba_fatha"]["status"] == "pending_ear_review"
    assert len(sync_noisy["clarification_needed"]) == 1
    assert sync_noisy["clarification_needed"][0]["reply_message_id"] == 222

    # Forged state approval without a matching collector reply MUST be refused at registration time
    forged_state = json.loads(json.dumps(state))
    forged_state["clips"]["l_ba_fatha"].update({
        "status": "approved", "ear_approved": True,
        "approval_card_id": "299", "approved_on": "2026-11-29",
    })
    with pytest.raises(ValueError, match="سجل جامع تليجرام"):
        kit.register_approved_into_manifest(
            forged_state, manifest_path=manifest_p, app_root=tmp_path, source_root=tmp_path,
            collector_events=noisy_events, sent_clips=sent_clips, reviewer_chat_id=reviewer, copy_files=True,
        )

    # Genuine reviewer reply «تمام» to clip message 181 -> approval_card_id=251, approved_on=2026-11-29
    good_events = reject_events + noisy_events + [
        {"event_type": "reply", "update_id": 25, "message_id": 251, "reply_to_message_id": 181,
         "chat_id": reviewer, "from_id": reviewer, "date_iso": "2026-11-29", "text": "تمام"},
    ]
    sync_ok = kit.sync_decisions_from_telegram(
        state, collector_events=good_events, sent_clips=sent_clips, reviewer_chat_id=reviewer
    )
    assert sync_ok["approved_now"] == ["l_ba_fatha"]
    assert state["clips"]["l_ba_fatha"]["approval_card_id"] == "251"
    assert state["clips"]["l_ba_fatha"]["approved_on"] == "2026-11-29"
    assert sync_ok["clarification_needed"] == []

    res1 = kit.register_approved_into_manifest(
        state, manifest_path=manifest_p, app_root=tmp_path, source_root=tmp_path,
        collector_events=good_events, sent_clips=sent_clips, reviewer_chat_id=reviewer, copy_files=True,
    )
    assert res1["added"] == ["l_ba_fatha"] and res1["total_assets"] == 1

    # Verify passes with matching collector log, and FAILS if collector log lacks the reply!
    errs_ok = kit.verify_registered_audio(
        manifest_path=manifest_p, app_root=tmp_path,
        collector_events=good_events, sent_clips=sent_clips, reviewer_chat_id=reviewer, check_loudness=True,
    )
    assert errs_ok == [], errs_ok

    errs_missing = kit.verify_registered_audio(
        manifest_path=manifest_p, app_root=tmp_path,
        collector_events=noisy_events, sent_clips=sent_clips, reviewer_chat_id=reviewer, check_loudness=False,
    )
    assert any("بلا رد مطابق" in e for e in errs_missing), errs_missing


def test_inline_keyboard_callback_binds_to_clip_message_and_markup():
    markup = kit.build_review_inline_markup("l_ba_fatha")
    row = markup["inline_keyboard"][0]
    assert row[0]["callback_data"] == "kg_aud:approve:l_ba_fatha"
    assert row[1]["callback_data"] == "kg_aud:reject:l_ba_fatha"

    reviewer = "reviewer-chat-77"
    sent_clips = [{"clip_id": "l_ba_fatha", "kind": "letter_sound", "key": "بَ", "message_id": 310}]
    state = {
        "schema": "kg_home.audio_review_state/1",
        "clips": {
            "l_ba_fatha": {
                "clip_id": "l_ba_fatha", "kind": "letter_sound", "key": "بَ",
                "status": "pending_ear_review", "ear_approved": False, "attempt": 1, "rejections": 0,
            }
        },
        "text_only_list": [],
    }
    # Callback with mismatched message_id MUST be ignored
    bad_cb = [{"event_type": "callback", "update_id": 1, "callback_query_id": "q1",
               "message_id": 999, "chat_id": reviewer, "from_id": reviewer,
               "date_iso": "2026-11-29", "data": "kg_aud:approve:l_ba_fatha"}]
    res_bad = kit.sync_decisions_from_telegram(
        state, collector_events=bad_cb, sent_clips=sent_clips, reviewer_chat_id=reviewer
    )
    assert res_bad["approved_now"] == []
    assert state["clips"]["l_ba_fatha"]["status"] == "pending_ear_review"

    # Callback with exact clip message_id approves cleanly
    good_cb = [{"event_type": "callback", "update_id": 2, "callback_query_id": "q2",
                "message_id": 310, "chat_id": reviewer, "from_id": reviewer,
                "date_iso": "2026-11-29", "data": "kg_aud:approve:l_ba_fatha"}]
    res_good = kit.sync_decisions_from_telegram(
        state, collector_events=good_cb, sent_clips=sent_clips, reviewer_chat_id=reviewer
    )
    assert res_good["approved_now"] == ["l_ba_fatha"]
    assert state["clips"]["l_ba_fatha"]["approval_card_id"] == "cb:q2"
    assert state["clips"]["l_ba_fatha"]["approved_on"] == "2026-11-29"
    assert state["clips"]["l_ba_fatha"]["evidence_type"] == "callback"


def test_send_review_batch_persists_per_clip_retries_429_and_skips_duplicates(tmp_path, monkeypatch):
    """Telegram batch delivery saves sent_map per clip, retries HTTP 429, and never double-sends."""
    import io
    import urllib.error

    f1 = tmp_path / "c1.m4a"
    f2 = tmp_path / "c2.m4a"
    f1.write_bytes(b"\x00" * 32)
    f2.write_bytes(b"\x01" * 32)
    sent_map = tmp_path / "telegram_sent.json"
    state = {
        "schema": "kg_home.audio_review_state/1",
        "model": kit.DEFAULT_TTS_MODEL,
        "voice": kit.DEFAULT_TTS_VOICE,
        "clips": {
            "c1": {
                "clip_id": "c1", "kind": "letter_sound", "key": "بَ",
                "status": "pending_ear_review", "attempt": 1,
                "local_file": str(f1), "sha256": "a" * 64,
            },
            "c2": {
                "clip_id": "c2", "kind": "letter_sound", "key": "بُ",
                "status": "pending_ear_review", "attempt": 1,
                "local_file": str(f2), "sha256": "b" * 64,
            },
        },
        "text_only_list": [],
    }

    calls = {"n": 0}
    sleeps: list[float] = []
    monkeypatch.setattr(kit.time, "sleep", lambda s: sleeps.append(s))

    class _FakeResp:
        def __init__(self, payload: dict):
            self._payload = payload
        def read(self) -> bytes:
            return json.dumps(self._payload).encode("utf-8")
        def __enter__(self):
            return self
        def __exit__(self, *_a):
            return False

    def _fake_urlopen(req, timeout=60):  # noqa: ARG001
        calls["n"] += 1
        if calls["n"] == 1:
            return _FakeResp({"ok": True, "result": {"message_id": 501}})
        if calls["n"] == 2:
            # First try on c2 hits Telegram 429 with retry_after=2; c1 MUST already be saved on disk!
            saved = json.loads(sent_map.read_text(encoding="utf-8"))
            assert [c["clip_id"] for c in saved["clips"]] == ["c1"]
            raise urllib.error.HTTPError(
                req.full_url, 429, "Too Many Requests", {},
                io.BytesIO(json.dumps({"ok": False, "parameters": {"retry_after": 2}}).encode("utf-8")),
            )
        return _FakeResp({"ok": True, "result": {"message_id": 502}})

    monkeypatch.setattr(kit.urllib.request, "urlopen", _fake_urlopen)

    r1 = kit.send_review_batch_telegram(
        state, sent_map_path=sent_map, bot_token="tok", chat_id="chat-1", sleep_s=0.0,
    )
    assert r1["sent_count"] == 2 and r1["skipped_already_sent"] == 0
    assert 3 in sleeps  # retry_after=2 -> sleep(3)
    saved = json.loads(sent_map.read_text(encoding="utf-8"))
    assert [(c["clip_id"], c["message_id"]) for c in saved["clips"]] == [("c1", 501), ("c2", 502)]

    # Re-running with the same clips skips both without making any Telegram API call.
    r2 = kit.send_review_batch_telegram(
        state, sent_map_path=sent_map, bot_token="tok", chat_id="chat-1", sleep_s=0.0,
    )
    assert r2["sent_count"] == 0 and r2["skipped_already_sent"] == 2
    assert calls["n"] == 3

