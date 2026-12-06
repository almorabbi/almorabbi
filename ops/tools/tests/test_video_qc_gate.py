"""Tests for Al-Morabbi 20-question `gemini-decision-1` Multimodal Video QC Gate."""
from __future__ import annotations

import json
import sys
from pathlib import Path
from unittest.mock import patch

import pytest

REPO_ROOT = Path(__file__).resolve().parents[3]
YT_DIR = REPO_ROOT / "ops" / "youtube"
for p in (str(REPO_ROOT), str(YT_DIR)):
    if p not in sys.path:
        sys.path.insert(0, p)

import almorabbi_yt_publish as pub  # noqa: E402
import catalog  # noqa: E402
import video_qc_gate as gate  # noqa: E402


def _fake_answers(overrides: dict[str, float] | None = None) -> dict[str, dict]:
    ovr = overrides or {}
    return {
        q: {"type": "noul", "noul": float(ovr.get(q, 0.04)), "confidence": 0.96}
        for q in gate.build_video_qc_questions()
    }


def test_questions_and_almorabbi_blocking_rules():
    qs = gate.build_video_qc_questions()
    assert len(qs) == 20
    assert "has_artificial_camera_shake_or_jitter" in qs
    blocking = gate.blocking_questions_for_channel("almorabbi")
    assert "missing_cta_chip" in blocking
    assert "has_personal_name" in blocking
    assert "has_artificial_camera_shake_or_jitter" in blocking
    assert "missing_book_citation_in_ahsan" not in blocking


def test_evaluate_video_qc_flags_blocking_and_writes_cache(tmp_path: Path, monkeypatch):
    monkeypatch.setenv("GEMINI_API_KEY", "dummy-key")
    mp4 = tmp_path / "clip.mp4"
    mp4.write_bytes(b"MP4DATA")

    calls: list[dict] = []

    class _FakeResp:
        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

        def read(self):
            return json.dumps(
                {
                    "answers": _fake_answers({"has_artificial_camera_shake_or_jitter": 0.84, "missing_cta_chip": 0.75}),
                    "usage": {"total_input_tokens": 1900, "total_output_tokens": 0},
                }
            ).encode("utf-8")

    def fake_urlopen(req, timeout=180):
        calls.append(json.loads(req.data.decode("utf-8")))
        return _FakeResp()

    with patch("urllib.request.urlopen", side_effect=fake_urlopen):
        res1 = gate.evaluate_video_qc(mp4, channel="almorabbi", use_cache=True)
        res2 = gate.evaluate_video_qc(mp4, channel="almorabbi", use_cache=True)

    assert len(calls) == 1
    assert res1.passed is False
    assert set(res1.failed_blocking) == {"has_artificial_camera_shake_or_jitter", "missing_cta_chip"}
    assert res1.usage["total_output_tokens"] == 0
    assert res2.cached is True
    assert res2.failed_blocking == res1.failed_blocking


def test_evaluate_video_qc_files_api_path_over_20mb(tmp_path: Path, monkeypatch):
    monkeypatch.setenv("GEMINI_API_KEY", "dummy-key")
    monkeypatch.setattr(gate, "INLINE_MAX_BYTES", 32)
    mp4 = tmp_path / "vod.mp4"
    mp4.write_bytes(b"V" * 64)
    deleted: list[str] = []

    class _Resp:
        def __init__(self, body=None, headers=None):
            self._body = body or {}
            self.headers = headers or {}

        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

        def read(self):
            return json.dumps(self._body).encode("utf-8")

    def fake_urlopen(req, timeout=180):
        if req.full_url == gate.FILES_UPLOAD_URL:
            return _Resp(headers={"X-Goog-Upload-URL": "https://upload.example.invalid/s1"})
        if req.full_url == "https://upload.example.invalid/s1":
            return _Resp({"file": {"name": "files/alm1", "uri": "https://files.example.invalid/alm1", "state": "ACTIVE"}})
        if req.full_url == gate.DECISIONS_URL:
            return _Resp({"answers": _fake_answers(), "usage": {"total_output_tokens": 0}})
        if req.get_method() == "DELETE":
            deleted.append(req.full_url)
            return _Resp({})
        raise AssertionError(f"Unexpected call {req.get_method()} {req.full_url}")

    with patch("urllib.request.urlopen", side_effect=fake_urlopen):
        res = gate.evaluate_video_qc(mp4, channel="almorabbi", use_cache=False)

    assert res.passed is True and res.transport == "files_api_uri"
    assert deleted == [f"{gate.FILES_API_BASE}/files/alm1"]


def test_upload_video_blocks_before_yt_insert_on_qc_fail(tmp_path: Path):
    mp4 = tmp_path / "short.mp4"
    mp4.write_bytes(b"MP4")
    item = catalog.VideoAsset(
        slug="pp_test",
        content_type="short",
        category="cat3_flow",
        lang="ar",
        rel_path="short.mp4",
        clip_group="test_group",
        video_ref="VD99",
        desc_ref="VD99",
        title="عنوان",
        hook="مقدمة",
        summary="ملخص",
        question="سؤال تفاعلي",
        tags=("تطبيق",),
        priority=1,
    )

    class _FakeYT:
        def __init__(self):
            self.called = False

        def videos(self):
            self.called = True
            raise AssertionError("videos().insert must not be reached when video QC fails")

    yt = _FakeYT()
    bad_res = gate.VideoQCResult(
        video_path=str(mp4),
        channel="almorabbi",
        model="gemini-decision-1",
        threshold=0.70,
        resolution="medium",
        sha256="abc",
        size_bytes=3,
        transport="inline_base64",
        passed=False,
        failed_blocking=["missing_cta_chip"],
        flagged_info_only=[],
        answers=_fake_answers({"missing_cta_chip": 0.93}),
        usage={"total_output_tokens": 0},
    )

    with patch("ops.youtube.video_qc_gate.evaluate_video_qc", return_value=bad_res):
        with pytest.raises(ValueError, match="missing_cta_chip=0.930"):
            pub.upload_video(
                yt,
                item,
                media_path=mp4,
                publish_at_utc=None,
                immediate_public=True,
                verify_video_qc=True,
            )
    assert yt.called is False
