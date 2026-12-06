"""Unit checks for Gemini 3.8 TTS model migration in painpoint shorts builder."""
from __future__ import annotations

import base64
import io
import json
import struct
import sys
import urllib.error
import wave
from pathlib import Path
from unittest.mock import patch

REPO_ROOT = Path(__file__).resolve().parents[3]
YT_DIR = REPO_ROOT / "ops" / "youtube"
if str(YT_DIR) not in sys.path:
    sys.path.insert(0, str(YT_DIR))

import build_painpoint_shorts as bps  # noqa: E402


def _make_wav_bytes(samples: int = 4000, rate: int = 24000) -> bytes:
    pcm = struct.pack(f"<{samples}h", *([1500, -1500] * (samples // 2)))
    buf = io.BytesIO()
    with wave.open(buf, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(pcm)
    return buf.getvalue()


def test_build_painpoint_shorts_has_no_preview_tts():
    src = (YT_DIR / "build_painpoint_shorts.py").read_text(encoding="utf-8")
    assert "preview-tts" not in src
    assert "gemini-3.8-flash-tts" in src
    assert "gemini-3.8-flash-lite-tts" in src
    assert "Say only the line" not in src


def test_synth_tts_falls_back_from_38_flash_to_38_flash_lite(tmp_path: Path):
    captured: list[tuple[str, dict]] = []
    b64_wav = base64.b64encode(_make_wav_bytes()).decode("ascii")

    class _FakeResp:
        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

        def read(self):
            return json.dumps({"steps": [{"type": "model_output", "content": [{"type": "audio", "data": b64_wav}]}]}).encode("utf-8")

    def fake_urlopen(req, timeout=120):
        body = json.loads(req.data.decode("utf-8"))
        captured.append((req.full_url, body))
        if body.get("model") == "gemini-3.8-flash-tts":
            raise urllib.error.HTTPError(req.full_url, 429, "quota", {}, io.BytesIO(b"quota"))
        return _FakeResp()

    out_wav = tmp_path / "painpoint.wav"
    with patch("urllib.request.urlopen", side_effect=fake_urlopen):
        used = bps.synth_tts("اختبار الصوت", out_wav, api_key="dummy-key")

    assert used == "gemini-3.8-flash-lite-tts"
    assert [u for u, _ in captured] == [bps.INTERACTIONS_URL, bps.INTERACTIONS_URL]
    assert [b["model"] for _, b in captured] == ["gemini-3.8-flash-tts", "gemini-3.8-flash-lite-tts"]

    item = captured[0][1]["input"][0]["content"][0]
    assert item["text"] == "اختبار الصوت"
    assert item["annotations"][0]["type"] == "speech_metadata"
    assert item["annotations"][0]["style"] == bps.VOICE_STYLE

    raw = out_wav.read_bytes()
    assert raw[:4] == b"RIFF"
    assert raw.count(b"RIFF") == 1
    with wave.open(str(out_wav)) as w:
        assert (w.getnchannels(), w.getsampwidth(), w.getframerate()) == (1, 2, 24000)


def test_pcm_to_wav_handles_both_riff_and_raw_pcm(tmp_path: Path):
    wav_in = _make_wav_bytes(samples=2400)
    out_from_riff = tmp_path / "from_riff.wav"
    bps._pcm_to_wav(wav_in, out_from_riff)
    riff_bytes = out_from_riff.read_bytes()
    assert riff_bytes[:4] == b"RIFF"
    assert riff_bytes.count(b"RIFF") == 1
    with wave.open(str(out_from_riff)) as w:
        assert (w.getnchannels(), w.getsampwidth(), w.getframerate()) == (1, 2, 24000)

    raw_pcm = b"\x10\x00" * 2400
    out_from_pcm = tmp_path / "from_pcm.wav"
    bps._pcm_to_wav(raw_pcm, out_from_pcm)
    pcm_bytes = out_from_pcm.read_bytes()
    assert pcm_bytes[:4] == b"RIFF"
    assert pcm_bytes.count(b"RIFF") == 1
    with wave.open(str(out_from_pcm)) as w:
        assert (w.getnchannels(), w.getsampwidth(), w.getframerate()) == (1, 2, 24000)
