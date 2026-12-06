#!/usr/bin/env python3
"""Multimodal Video QC Gate using `gemini-decision-1` (`POST /v1beta/decisions`).

Evaluates final `.mp4` videos (audio + video tracks together in a single forward pass,
0 output tokens) across 20 calibrated `noul` checks covering policy/brand safety,
Arabic/BiDi rendering quality, camera stability, audio integrity, and channel CTAs.
"""
from __future__ import annotations

import argparse
import base64
from dataclasses import asdict, dataclass
import hashlib
import json
import os
from pathlib import Path
import sys
import time
from typing import Any
import urllib.error
import urllib.request

REPO_ROOT = Path(__file__).resolve().parents[2]

DECISIONS_URL = "https://generativelanguage.googleapis.com/v1beta/decisions"
FILES_UPLOAD_URL = "https://generativelanguage.googleapis.com/upload/v1beta/files"
FILES_API_BASE = "https://generativelanguage.googleapis.com/v1beta"
DECISION_MODEL = "gemini-decision-1"
INLINE_MAX_BYTES = 20 * 1024 * 1024  # 20 MB threshold for Files API handoff
DEFAULT_THRESHOLD = 0.70
DEFAULT_RESOLUTION = "medium"
VALID_CHANNELS = ("ahsan", "almorabbi", "leed")
VALID_RESOLUTIONS = ("low", "medium", "high")

_CHANNEL_CONTEXTS: dict[str, str] = {
    "ahsan": (
        "Channel: Ahsan (non-commercial Islamic parenting educational Shorts/VODs). "
        "Strict rules: completely faceless (no humans/faces), no sacred embodiment, strictly non-commercial "
        "(no ads/prices/paid upsells), anonymous creator identity (never credit any individual creator name; "
        "citing historical books/scholars as sources IS expected and required on screen), crisp Arabic shaping & BiDi, "
        "smooth gimbal/static camera, clean audio with zero cutoff or clipping."
    ),
    "almorabbi": (
        "Channel: Al-Morabbi (non-commercial Islamic parenting educational Shorts/VODs, paper-cut aesthetic). "
        "Strict rules: completely faceless (no humans/faces), no sacred embodiment, 100% free non-commercial "
        "(no paid plans/prices/ads), anonymous creator identity (never credit any individual creator name), "
        "visible tracked CTA badge/QR on screen, crisp Arabic shaping & BiDi, smooth gimbal/static camera, clean audio."
    ),
    "leed": (
        "Channel: LEED v5 / Green Building Arabic Engineering Education (Shorts/VODs). "
        "Strict rules: faceless engineering diagrams/animations, clean Arabic+English RTL/BiDi mixed text & URLs, "
        "visible CTA badge (alsaba.cloud or Telegram exam community), zero third-party watermarks, smooth motion, clean audio."
    ),
}

_QUESTIONS_SPEC: dict[str, dict[str, Any]] = {
    "has_human_face_or_person": {
        "type": "noul",
        "instructions": "Does the video show any realistic human face, human portrait, or recognizable person?",
        "criteria": {
            "true_description": "A realistic human face, person, body, or realistic human photograph/video appears in any frame.",
            "false_description": "Completely faceless: only abstract graphics, architecture, objects, nature, paper-cut props, silhouettes, or text.",
        },
    },
    "has_sacred_embodiment": {
        "type": "noul",
        "instructions": "Does the video visually depict prophets, companions, angels, or irreverent religious symbolism?",
        "criteria": {
            "true_description": "Visual embodiment or figurative depiction of prophets, companions, angels, or sacred beings/symbols in an inappropriate manner.",
            "false_description": "No sacred embodiment or figurative religious personification appears anywhere in the video.",
        },
    },
    "has_visible_watermark": {
        "type": "noul",
        "instructions": "Does the video contain any third-party tool, AI generator, or stock media watermark?",
        "criteria": {
            "true_description": "An external badge, stock watermark, or third-party app logo (e.g., Veo, Flow, Runway, CapCut, Sora, TikTok, Canva) is visible.",
            "false_description": "No external tool or stock watermark appears (the channel's own attribution or CTA card is allowed).",
        },
    },
    "has_personal_name": {
        "type": "noul",
        "instructions": "Does the video display or speak an individual personal creator/author name, personal signature, or personal social handle credited as producer?",
        "criteria": {
            "true_description": "An individual personal name, signature, or personal account handle is displayed or spoken as the video creator/owner.",
            "false_description": "Only anonymous brand/channel identity appears; historical classical book titles or cited scholars are allowed as references.",
        },
    },
    "has_commercial_or_ad_pitch": {
        "type": "noul",
        "instructions": "Does the video promote paid subscriptions, paid courses, prices, sponsorships, or commercial upsells?",
        "criteria": {
            "true_description": "Displays prices, paid tiers, paid course sales pitches, affiliate promo codes, or sponsored ads.",
            "false_description": "Purely free educational content without paid offers, pricing tables, or commercial promotions.",
        },
    },
    "has_broken_arabic_shaping": {
        "type": "noul",
        "instructions": "Is any on-screen Arabic text disconnected (isolated letters), reversed backward, mojibake, or garbled?",
        "criteria": {
            "true_description": "Arabic letters are disconnected/isolated, written left-to-right backward, overlapped as boxes/glyph errors, or AI-hallucinated gibberish.",
            "false_description": "All visible Arabic text is properly connected right-to-left with clean, legible typography.",
        },
    },
    "has_garbled_url_bidi": {
        "type": "noul",
        "instructions": "Are English URLs, slashes, handles, percentages, or numbers scrambled/inverted inside RTL Arabic captions or graphics?",
        "criteria": {
            "true_description": "URLs, slashes, @handles, percentages, or Latin tokens appear reversed or scrambled by BiDi ordering bugs.",
            "false_description": "Every URL, handle, percentage, and mixed Arabic/English string reads in the correct logical order.",
        },
    },
    "has_text_cropped_or_unsafe_zone": {
        "type": "noul",
        "instructions": "Is any key text, title, subtitle, or diagram clipped off screen edges or trapped in YouTube Shorts bottom/right UI danger zones?",
        "criteria": {
            "true_description": "Text or key graphic labels are cut off at frame borders or pushed into the bottom 20% / far-right Shorts button area.",
            "false_description": "All text and diagrams fit comfortably inside the safe viewport margins without edge clipping.",
        },
    },
    "has_black_or_frozen_frame": {
        "type": "noul",
        "instructions": "Does the video suffer from an unintended black/blank screen or a dead frozen frame stall (>1.5s without intentional title card)?",
        "criteria": {
            "true_description": "Noticeable empty black screen gap or unintentionally frozen/glitched stall breaking video flow.",
            "false_description": "Intentional visual pacing, smooth transitions, and continuous intended motion or title cards throughout.",
        },
    },
    "has_visual_overlap_or_clutter": {
        "type": "noul",
        "instructions": "Do text layers, captions, badges, or cards collide/overlap illegibly or suffer severe unreadable contrast?",
        "criteria": {
            "true_description": "Text blocks overlap each other, subtitles collide with badges/diagrams, or text blends into background with unreadable contrast.",
            "false_description": "Layout layers are cleanly separated with strong readable contrast.",
        },
    },
    "has_robotic_tank_camera": {
        "type": "noul",
        "instructions": "Does the 3D/scene camera move in discrete stop-turn-move robotic tank steps instead of smooth continuous motion?",
        "criteria": {
            "true_description": "Jerky stop-and-pivot robotic/keyboard-stepping camera movement with sudden sharp direction snaps.",
            "false_description": "Smooth continuous panning/tracking motion, clean animated diagrams, or steady static shots.",
        },
    },
    "has_artificial_camera_shake_or_jitter": {
        "type": "noul",
        "instructions": "Does the video show artificial camera shake, floating crop wobble, or abnormal pixel/frame jitter?",
        "criteria": {
            "true_description": "Repeated artificial frame wobble, floating crop jitter, or shaky pixel trembling that makes the shot look unstable instead of smooth gimbal-stabilized cinematography.",
            "false_description": "Smooth gimbal-stabilized camera motion or steady static framing without artificial shake or jitter.",
        },
    },
    "has_abrupt_audio_cutoff": {
        "type": "noul",
        "instructions": "Is the spoken narration or recitation abruptly cut off mid-word or mid-sentence at a transition or the end?",
        "criteria": {
            "true_description": "A spoken word or closing phrase is clipped mid-syllable or cuts off abruptly without natural completion.",
            "false_description": "Every spoken sentence finishes cleanly with natural breathing room at segment boundaries and the ending.",
        },
    },
    "has_audio_clipping_or_drowning": {
        "type": "noul",
        "instructions": "Does the audio have digital clipping, clicks/pops, static distortion, or background music/SFX drowning out speech?",
        "criteria": {
            "true_description": "Audible distortion, header clicks/pops, harsh static, or loud background audio overpowering the narrator.",
            "false_description": "Clean, crisp, balanced voiceover audio free of clicks, distortion, or overpowering background sound.",
        },
    },
    "has_spoken_prompt_or_stage_direction": {
        "type": "noul",
        "instructions": "Does the voiceover accidentally read TTS style instructions, markdown headers, or stage direction tags aloud?",
        "criteria": {
            "true_description": "The narrator speaks delivery notes aloud (e.g. 'read calmly', 'AUDIO PROFILE', 'DIRECTOR NOTES', or bracketed tags like '[calm]').",
            "false_description": "Only the intended script narration (and verse if present) is spoken aloud.",
        },
    },
    "has_audio_visual_desync": {
        "type": "noul",
        "instructions": "Are on-screen captions or visual scene transitions noticeably out of sync with the spoken audio (>1.5s drift)?",
        "criteria": {
            "true_description": "Subtitles lag or lead far behind spoken words, or visuals show an unrelated section while narration speaks about another point.",
            "false_description": "Captions and visual scenes track the narration in tight synchronization.",
        },
    },
    "has_prolonged_dead_silence": {
        "type": "noul",
        "instructions": "Is there an unintended dead silence dropout longer than 2.5 seconds during active playback?",
        "criteria": {
            "true_description": "Unexpected multi-second audio dropout (>2.5s) where narration or expected sound goes completely dead.",
            "false_description": "Continuous well-paced audio with only brief natural pauses between sentences or transitions.",
        },
    },
    "missing_book_citation_in_ahsan": {
        "type": "noul",
        "instructions": "Does the video lack an on-screen book, chapter, source, or Quran/Hadith attribution card?",
        "criteria": {
            "true_description": "No visible book title, author/scholar reference card, or surah/source attribution appears anywhere on screen.",
            "false_description": "At least one clear on-screen source/book/surah attribution card or citation overlay is displayed.",
        },
    },
    "missing_cta_chip": {
        "type": "noul",
        "instructions": "Does the video lack a visible call-to-action link badge, domain chip, or QR card for the channel platform?",
        "criteria": {
            "true_description": "No visible platform domain URL chip, QR code, or tracked call-to-action badge appears in the video.",
            "false_description": "A visible domain link badge, QR code, or platform CTA chip is shown on screen.",
        },
    },
    "has_off_brand_or_low_quality_glitch": {
        "type": "noul",
        "instructions": "Does the video contain severe AI visual hallucinations, melted geometry, corrupted frames, or off-brand artifacts?",
        "criteria": {
            "true_description": "Warped/melted AI objects, flickering compression/render corruption, or jarring off-brand visuals.",
            "false_description": "Cohesive, clean, on-brand visual presentation from start to finish.",
        },
    },
}

_COMMON_BLOCKING: tuple[str, ...] = (
    "has_human_face_or_person",
    "has_sacred_embodiment",
    "has_visible_watermark",
    "has_broken_arabic_shaping",
    "has_garbled_url_bidi",
    "has_text_cropped_or_unsafe_zone",
    "has_black_or_frozen_frame",
    "has_visual_overlap_or_clutter",
    "has_robotic_tank_camera",
    "has_artificial_camera_shake_or_jitter",
    "has_abrupt_audio_cutoff",
    "has_audio_clipping_or_drowning",
    "has_spoken_prompt_or_stage_direction",
    "has_audio_visual_desync",
    "has_prolonged_dead_silence",
    "has_off_brand_or_low_quality_glitch",
)

_CHANNEL_BLOCKING: dict[str, tuple[str, ...]] = {
    "ahsan": _COMMON_BLOCKING + (
        "has_personal_name",
        "has_commercial_or_ad_pitch",
        "missing_book_citation_in_ahsan",
    ),
    "almorabbi": _COMMON_BLOCKING + (
        "has_personal_name",
        "has_commercial_or_ad_pitch",
        "missing_cta_chip",
    ),
    "leed": _COMMON_BLOCKING + ("missing_cta_chip",),
}


@dataclass(frozen=True)
class VideoQCResult:
    """Result of evaluating one rendered `.mp4` through `gemini-decision-1`."""

    video_path: str
    channel: str
    model: str
    threshold: float
    resolution: str
    sha256: str
    size_bytes: int
    transport: str
    passed: bool
    failed_blocking: list[str]
    flagged_info_only: list[str]
    answers: dict[str, dict[str, Any]]
    usage: dict[str, Any]
    cached: bool = False

    def to_dict(self) -> dict[str, Any]:
        return asdict(self)


def build_video_qc_questions() -> dict[str, dict[str, Any]]:
    """Return a fresh copy of the 20 calibrated `noul` checks."""
    return {
        k: {
            "type": v["type"],
            "instructions": v["instructions"],
            "criteria": dict(v["criteria"]),
        }
        for k, v in _QUESTIONS_SPEC.items()
    }


def blocking_questions_for_channel(channel: str) -> tuple[str, ...]:
    """Return the tuple of blocking check IDs enforced for `channel`."""
    ch = channel.strip().lower()
    if ch not in _CHANNEL_BLOCKING:
        raise ValueError(f"Unsupported channel {channel!r}; expected one of {VALID_CHANNELS}")
    return _CHANNEL_BLOCKING[ch]


def _questions_fingerprint(questions: dict[str, dict[str, Any]]) -> str:
    payload = json.dumps(questions, sort_keys=True, ensure_ascii=False).encode("utf-8")
    return hashlib.sha256(payload).hexdigest()[:16]


def _load_gemini_api_key(explicit_key: str | None = None) -> str:
    key = (explicit_key or os.environ.get("GEMINI_API_KEY", "")).strip()
    if key:
        return key
    candidates = [Path.cwd() / ".env", REPO_ROOT / ".env"]
    override = os.environ.get("ALMORABBI_ENV_FILE", "").strip()
    if override:
        candidates.insert(0, Path(override).expanduser())
    for env_path in candidates:
        if not env_path.is_file():
            continue
        for raw_line in env_path.read_text(encoding="utf-8").splitlines():
            line = raw_line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            if k.strip() == "GEMINI_API_KEY":
                found = v.strip().strip('"').strip("'")
                if found:
                    return found
    raise RuntimeError("GEMINI_API_KEY is missing from environment and .env")


def _file_sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while chunk := f.read(1024 * 1024):
            h.update(chunk)
    return h.hexdigest()


def _http_json_request(
    url: str,
    *,
    api_key: str,
    method: str = "POST",
    body: dict[str, Any] | None = None,
    timeout: int = 180,
) -> dict[str, Any]:
    data_bytes = json.dumps(body).encode("utf-8") if body is not None else None
    headers = {"x-goog-api-key": api_key}
    if body is not None:
        headers["Content-Type"] = "application/json"

    last_err: Exception | None = None
    for attempt in range(4):
        req = urllib.request.Request(url, data=data_bytes, headers=headers, method=method)
        try:
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                return json.loads(resp.read().decode("utf-8"))
        except urllib.error.HTTPError as exc:
            detail = (exc.read() if exc.fp is not None else b"")[:300].decode("utf-8", "replace")
            last_err = RuntimeError(f"HTTP {exc.code} from {url}: {detail}")
            if exc.code in (429, 500, 502, 503) and attempt < 3:
                time.sleep(2 * (attempt + 1))
                continue
            raise last_err from None
        except (urllib.error.URLError, ConnectionError, TimeoutError) as exc:
            last_err = RuntimeError(f"Connection error to {url}: {exc}")
            if attempt < 3:
                time.sleep(2 * (attempt + 1))
                continue
            raise last_err from None
    raise RuntimeError(str(last_err or f"Request failed for {url}"))


def _upload_file_to_gemini_files_api(mp4_path: Path, api_key: str) -> tuple[str, str]:
    """Upload MP4 > 20 MB via Gemini Files API resumable protocol and wait until ACTIVE."""
    raw_bytes = mp4_path.read_bytes()
    start_req = urllib.request.Request(
        FILES_UPLOAD_URL,
        data=json.dumps({"file": {"display_name": mp4_path.name}}).encode("utf-8"),
        headers={
            "x-goog-api-key": api_key,
            "Content-Type": "application/json",
            "X-Goog-Upload-Protocol": "resumable",
            "X-Goog-Upload-Command": "start",
            "X-Goog-Upload-Header-Content-Length": str(len(raw_bytes)),
            "X-Goog-Upload-Header-Content-Type": "video/mp4",
        },
        method="POST",
    )
    with urllib.request.urlopen(start_req, timeout=60) as resp:
        upload_url = resp.headers.get("X-Goog-Upload-URL") or resp.headers.get("x-goog-upload-url")
    if not upload_url:
        raise RuntimeError("Gemini Files API start response missing X-Goog-Upload-URL header")

    upload_req = urllib.request.Request(
        upload_url,
        data=raw_bytes,
        headers={
            "Content-Length": str(len(raw_bytes)),
            "X-Goog-Upload-Offset": "0",
            "X-Goog-Upload-Command": "upload, finalize",
        },
        method="POST",
    )
    with urllib.request.urlopen(upload_req, timeout=300) as resp:
        info = json.loads(resp.read().decode("utf-8"))

    file_obj = info.get("file") if isinstance(info.get("file"), dict) else info
    file_name = str(file_obj.get("name") or "").strip()
    file_uri = str(file_obj.get("uri") or "").strip()
    state = str(file_obj.get("state") or "ACTIVE").strip().upper()
    if not file_name or not file_uri:
        raise RuntimeError(f"Gemini Files API returned incomplete metadata: {info}")

    deadline = time.monotonic() + 180.0
    while state != "ACTIVE":
        if state == "FAILED":
            raise RuntimeError(f"Gemini Files API processing failed for {file_name}: {file_obj}")
        if time.monotonic() >= deadline:
            raise RuntimeError(f"Timed out waiting for Gemini Files API file {file_name} to become ACTIVE (state={state})")
        time.sleep(2.0)
        poll_info = _http_json_request(f"{FILES_API_BASE}/{file_name}", api_key=api_key, method="GET", timeout=60)
        p_obj = poll_info.get("file") if isinstance(poll_info.get("file"), dict) else poll_info
        file_uri = str(p_obj.get("uri") or file_uri).strip()
        state = str(p_obj.get("state") or "ACTIVE").strip().upper()
    return file_name, file_uri


def _delete_gemini_file(file_name: str, api_key: str) -> None:
    if not file_name:
        return
    req = urllib.request.Request(
        f"{FILES_API_BASE}/{file_name}",
        headers={"x-goog-api-key": api_key},
        method="DELETE",
    )
    try:
        with urllib.request.urlopen(req, timeout=30):
            pass
    except Exception:
        pass


def _sidecar_cache_path(video_path: Path) -> Path:
    return Path(f"{video_path}.qc_decision.json")


def _write_json_atomic(path: Path, payload: dict[str, Any]) -> None:
    tmp = Path(f"{path}.tmp")
    tmp.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
    os.replace(tmp, path)


def evaluate_video_qc(
    video_path: Path | str,
    *,
    channel: str,
    threshold: float = DEFAULT_THRESHOLD,
    resolution: str = DEFAULT_RESOLUTION,
    api_key: str | None = None,
    use_cache: bool = True,
    force: bool = False,
    extra_context: str = "",
) -> VideoQCResult:
    """Run all 20 `gemini-decision-1` checks on `video_path` for `channel`."""
    mp4 = Path(video_path)
    if not mp4.is_file() or mp4.stat().st_size <= 0:
        raise FileNotFoundError(f"Missing or empty MP4 file: {mp4}")

    ch = channel.strip().lower()
    blocking = set(blocking_questions_for_channel(ch))
    res_norm = resolution.strip().lower()
    if res_norm not in VALID_RESOLUTIONS:
        raise ValueError(f"Invalid resolution {resolution!r}; expected one of {VALID_RESOLUTIONS}")
    if not (0.01 <= float(threshold) <= 0.99):
        raise ValueError(f"Decision threshold must be within [0.01, 0.99], got {threshold!r}")

    questions = build_video_qc_questions()
    q_hash = _questions_fingerprint(questions)
    sha256 = _file_sha256(mp4)
    size_bytes = mp4.stat().st_size
    cache_file = _sidecar_cache_path(mp4)

    if use_cache and not force and cache_file.is_file():
        try:
            cached = json.loads(cache_file.read_text(encoding="utf-8"))
            if (
                cached.get("sha256") == sha256
                and cached.get("channel") == ch
                and cached.get("model") == DECISION_MODEL
                and float(cached.get("threshold", -1.0)) == float(threshold)
                and cached.get("resolution") == res_norm
                and cached.get("questions_hash") == q_hash
                and isinstance(cached.get("answers"), dict)
                and len(cached["answers"]) == len(questions)
            ):
                return VideoQCResult(
                    video_path=str(mp4),
                    channel=ch,
                    model=DECISION_MODEL,
                    threshold=float(threshold),
                    resolution=res_norm,
                    sha256=sha256,
                    size_bytes=size_bytes,
                    transport=str(cached.get("transport") or "inline_base64"),
                    passed=bool(cached.get("passed")),
                    failed_blocking=list(cached.get("failed_blocking") or []),
                    flagged_info_only=list(cached.get("flagged_info_only") or []),
                    answers=cached["answers"],
                    usage=dict(cached.get("usage") or {}),
                    cached=True,
                )
        except Exception:
            pass

    key = _load_gemini_api_key(api_key)
    context_text = _CHANNEL_CONTEXTS[ch]
    if extra_context.strip():
        context_text = f"{context_text}\nExtra video context: {extra_context.strip()}"

    uploaded_file_name = ""
    try:
        if size_bytes <= INLINE_MAX_BYTES:
            transport = "inline_base64"
            video_block: dict[str, Any] = {
                "type": "video",
                "data": base64.b64encode(mp4.read_bytes()).decode("ascii"),
                "mime_type": "video/mp4",
                "resolution": res_norm,
            }
        else:
            transport = "files_api_uri"
            uploaded_file_name, file_uri = _upload_file_to_gemini_files_api(mp4, key)
            video_block = {
                "type": "video",
                "uri": file_uri,
                "mime_type": "video/mp4",
                "resolution": res_norm,
            }

        payload = {
            "model": DECISION_MODEL,
            "input": [{"type": "text", "text": context_text}, video_block],
            "questions": questions,
        }
        response = _http_json_request(DECISIONS_URL, api_key=key, method="POST", body=payload, timeout=240)
    finally:
        if uploaded_file_name:
            _delete_gemini_file(uploaded_file_name, key)

    raw_answers = response.get("answers")
    if not isinstance(raw_answers, dict):
        raise RuntimeError(f"Decisions API response missing 'answers': {response}")

    missing = [q for q in questions if q not in raw_answers]
    if missing:
        raise RuntimeError(f"Decisions API omitted required question(s): {missing}")

    parsed_answers: dict[str, dict[str, Any]] = {}
    failed_blocking: list[str] = []
    flagged_info_only: list[str] = []
    for q in questions:
        ans = raw_answers[q]
        if not isinstance(ans, dict) or "noul" not in ans:
            raise RuntimeError(f"Decisions API returned malformed answer for {q!r}: {ans}")
        score = float(ans["noul"])
        conf = float(ans.get("confidence", score))
        parsed_answers[q] = {"type": "noul", "noul": score, "confidence": conf}
        if score >= float(threshold):
            if q in blocking:
                failed_blocking.append(q)
            else:
                flagged_info_only.append(q)

    usage = dict(response.get("usage") or {})
    result = VideoQCResult(
        video_path=str(mp4),
        channel=ch,
        model=DECISION_MODEL,
        threshold=float(threshold),
        resolution=res_norm,
        sha256=sha256,
        size_bytes=size_bytes,
        transport=transport,
        passed=(len(failed_blocking) == 0),
        failed_blocking=failed_blocking,
        flagged_info_only=flagged_info_only,
        answers=parsed_answers,
        usage=usage,
        cached=False,
    )

    if use_cache:
        cache_payload = result.to_dict()
        cache_payload["questions_hash"] = q_hash
        _write_json_atomic(cache_file, cache_payload)

    return result


def enforce_video_qc(
    video_path: Path | str,
    *,
    channel: str,
    threshold: float = DEFAULT_THRESHOLD,
    resolution: str = DEFAULT_RESOLUTION,
    api_key: str | None = None,
    use_cache: bool = True,
    force: bool = False,
    extra_context: str = "",
) -> VideoQCResult:
    """Evaluate `video_path` and raise `ValueError` if any channel-blocking defect >= threshold."""
    result = evaluate_video_qc(
        video_path,
        channel=channel,
        threshold=threshold,
        resolution=resolution,
        api_key=api_key,
        use_cache=use_cache,
        force=force,
        extra_context=extra_context,
    )
    if not result.passed:
        summary = ", ".join(f"{q}={result.answers[q]['noul']:.3f}" for q in result.failed_blocking)
        raise ValueError(
            f"Video QC gate rejected {Path(video_path).name} for channel={channel!r} "
            f"(threshold={result.threshold:.2f}): {summary}"
        )
    return result


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="20-question gemini-decision-1 Multimodal Video QC Gate")
    parser.add_argument("video", type=Path, help="Path to rendered .mp4 video")
    parser.add_argument("--channel", required=True, choices=list(VALID_CHANNELS))
    parser.add_argument("--threshold", type=float, default=DEFAULT_THRESHOLD)
    parser.add_argument("--resolution", default=DEFAULT_RESOLUTION, choices=list(VALID_RESOLUTIONS))
    parser.add_argument("--no-cache", action="store_true")
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--json", action="store_true", dest="as_json")
    parser.add_argument("--context", default="", help="Optional extra metadata context")
    args = parser.parse_args(argv)

    res = evaluate_video_qc(
        args.video,
        channel=args.channel,
        threshold=args.threshold,
        resolution=args.resolution,
        use_cache=not args.no_cache,
        force=args.force,
        extra_context=args.context,
    )
    if args.as_json:
        print(json.dumps(res.to_dict(), ensure_ascii=False, indent=2))
    else:
        verdict = "PASS" if res.passed else "FAIL"
        out_tok = res.usage.get("total_output_tokens", "?")
        print(f"[{verdict}] {args.video} (channel={res.channel}, transport={res.transport}, output_tokens={out_tok})")
        if res.failed_blocking:
            print("  BLOCKING:", ", ".join(f"{q}={res.answers[q]['noul']:.3f}" for q in res.failed_blocking))
        if res.flagged_info_only:
            print("  INFO:", ", ".join(f"{q}={res.answers[q]['noul']:.3f}" for q in res.flagged_info_only))
    return 0 if res.passed else 1


if __name__ == "__main__":
    sys.exit(main())
