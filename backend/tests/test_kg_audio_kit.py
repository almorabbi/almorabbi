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

    # Rejecting l_mim_fatha 3 times (initial + 2 retries max) moves it permanently to text_only
    r1 = kit.record_ear_decision(state, "l_mim_fatha", decision="reject", reason="short vowel too long")
    assert r1["status"] == "needs_retry" and kit.can_generate_attempt(r1) == (True, 2, "ok")
    r2 = kit.record_ear_decision(state, "l_mim_fatha", decision="reject", reason="still stretched")
    assert r2["status"] == "needs_retry" and kit.can_generate_attempt(r2) == (True, 3, "ok")
    r3 = kit.record_ear_decision(state, "l_mim_fatha", decision="reject", reason="still off")
    assert r3["status"] == "text_only"
    assert kit.can_generate_attempt(r3)[0] is False
    kit.save_state(state_p, state)
    assert json.loads(state_p.read_text(encoding="utf-8"))["text_only_list"] == ["l_mim_fatha"]

    # Approving l_ba_fatha with card id + date promotes ONLY it and passes full verify()
    kit.record_ear_decision(
        state, "l_ba_fatha", decision="approve", approval_card_id="kg_tts_p01", approved_on="2026-11-29",
    )
    res1 = kit.register_approved_into_manifest(
        state, manifest_path=manifest_p, app_root=tmp_path, source_root=tmp_path, copy_files=True,
    )
    assert res1["added"] == ["l_ba_fatha"] and res1["total_assets"] == 1

    errs = kit.verify_registered_audio(manifest_path=manifest_p, app_root=tmp_path, check_loudness=True)
    assert errs == [], errs
