"""«روضة البيت» — optional audio, word cards, and letter video.

Reuses the exact same serving mechanism as lesson media (`lesson-assets` +
`/docs` StaticFiles mount in `backend/app/main.py` + `curriculum_loader.media_exists`):

- A single tracked manifest lives at `docs/kg_home/manifest.json` (mirroring
  `docs/lesson_index.json`).
- Binary media files under `docs/kg_home/{audio,words,videos}/` are gitignored
  and reach production by rsync into `./docs/kg_home/` (mounted `:ro` at
  `/app/docs`).
- Missing, unverified, or disk-absent assets are **omitted completely** from
  every API payload: zero dead URLs, zero `null` placeholders.
- Audio provenance is fail-closed (Rule 3): every letter/word audio file must
  declare `source` as either `"human"` (with a neutral recorder code such as
  `reciter-01`, never a personal name) or `"tts"` (with `model`, `voice`,
  `"ear_approved": true`, `approval_card_id`, and `approved_on` YYYY-MM-DD).
  Any TTS clip without explicit ear approval is refused in both the service
  and the guard. Qur'an recitation NEVER uses TTS — Qur'an segments hold
  references only and play real human reciters via the existing reader.
- Letter video provenance & approval are fail-closed (Rule 4): every video must
  carry explicit `kg_vid` approval bound to its exact `sha256` (`video_approved:
  true`, `approval_card_id` prefixed `kg_vid:`, `approved_on` YYYY-MM-DD, and
  `approved_sha256 == sha256` — any rebuild yields a new `sha256` and requires a
  new `kg_vid` review), AND must either have 0 audio streams (`audio_sources: []`,
  verified on disk with `ffprobe` or MP4 box inspection) or declare
  `audio_sources` exclusively referencing approved audio entries registered in
  the same manifest.

This module has zero FastAPI/SQLite dependencies so `ops/tools/kg_home/` can
load it directly via `paths.load_media()` (the same pattern as `kg_sheets.py`).
"""
from __future__ import annotations

import copy
import datetime
import hashlib
import json
import logging
import re
import shutil
import struct
import subprocess
from functools import lru_cache
from pathlib import Path
from typing import Any, Callable, Optional

logger = logging.getLogger(__name__)

REPO_ROOT = Path(__file__).resolve().parents[3]
MANIFEST_SCHEMA = "kg_home.media_manifest/1"
MANIFEST_REL = "docs/kg_home/manifest.json"
MEDIA_PREFIX = "docs/kg_home/"

AUDIO_KINDS = frozenset({"letter_sound", "letter_name", "word_audio"})
IMAGE_KINDS = frozenset({"word_image", "letter_video_poster"})
VIDEO_KINDS = frozenset({"letter_video"})
VALID_KINDS = AUDIO_KINDS | IMAGE_KINDS | VIDEO_KINDS

HUMAN_AUDIO_SOURCES = frozenset({"human"})
TTS_AUDIO_SOURCES = frozenset({"tts"})
VALID_AUDIO_SOURCES = HUMAN_AUDIO_SOURCES | TTS_AUDIO_SOURCES

AUDIO_EXTS = frozenset({".m4a", ".mp3", ".wav", ".ogg", ".opus", ".aac", ".flac"})
IMAGE_EXTS = frozenset({".webp", ".png", ".jpg", ".jpeg"})
VIDEO_EXTS = frozenset({".mp4", ".webm", ".mov", ".m4v"})

KIND_EXTS: dict[str, frozenset[str]] = {
    "letter_sound": AUDIO_EXTS,
    "letter_name": AUDIO_EXTS,
    "word_audio": AUDIO_EXTS,
    "word_image": IMAGE_EXTS,
    "letter_video_poster": IMAGE_EXTS,
    "letter_video": VIDEO_EXTS,
}

# Neutral recorder code only (e.g. "reciter-01"): the manifest lives in a public
# repo, so real personal names are strictly forbidden.
RECORDER_CODE_RE = re.compile(r"^reciter-[0-9]{2,3}$")
TTS_MODEL_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{1,80}$")
TTS_VOICE_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{1,64}$")
APPROVAL_CARD_RE = re.compile(r"^(?:[0-9]{1,20}|[A-Za-z0-9][A-Za-z0-9._:-]{1,80})$")
VIDEO_APPROVAL_CARD_RE = re.compile(r"^kg_vid:[A-Za-z0-9][A-Za-z0-9._:-]{1,73}$")
ISO_DATE_RE = re.compile(r"^[0-9]{4}-[0-9]{2}-[0-9]{2}$")

SHA256_RE = re.compile(r"^[0-9a-f]{64}$")
ARABIC_VOWELS = frozenset({"َ", "ُ", "ِ", "ْ"})
MAX_VIDEO_DURATION_S = 120
OPTIONAL_ARABIC_FIELDS = ("letter_sound_audio", "letter_name_audio", "word_cards", "letter_video")


def is_safe_media_path(rel: Any) -> bool:
    """True only for clean repo-relative paths strictly under `docs/kg_home/`."""
    if not isinstance(rel, str) or not rel.startswith(MEDIA_PREFIX):
        return False
    if len(rel) <= len(MEDIA_PREFIX) or "\\" in rel or "//" in rel:
        return False
    if any(ord(ch) < 32 for ch in rel):
        return False
    parts = rel.split("/")
    if any(p in ("", ".", "..") for p in parts):
        return False
    return True


def is_valid_human_recorder(recorder: Any) -> bool:
    """True only for a neutral recorder code (`reciter-01`, never a real name)."""
    return isinstance(recorder, str) and bool(RECORDER_CODE_RE.match(recorder))


def is_valid_tts_model(model: Any) -> bool:
    return isinstance(model, str) and bool(TTS_MODEL_RE.match(model))


def is_valid_tts_voice(voice: Any) -> bool:
    return isinstance(voice, str) and bool(TTS_VOICE_RE.match(voice))


def is_valid_approval_card_id(card_id: Any) -> bool:
    return isinstance(card_id, str) and bool(APPROVAL_CARD_RE.match(card_id))


def is_valid_video_approval_card_id(card_id: Any) -> bool:
    return isinstance(card_id, str) and bool(VIDEO_APPROVAL_CARD_RE.match(card_id))


def is_valid_iso_date(val: Any) -> bool:
    if not isinstance(val, str) or not ISO_DATE_RE.match(val):
        return False
    try:
        datetime.date.fromisoformat(val)
    except ValueError:
        return False
    return True


def video_approval_errors(entry: dict, where: str = "video") -> list[str]:
    """Fail-closed Rule 4 video approval check bound strictly to exact `sha256`.

    A reviewer's `kg_vid` approval applies ONLY to the exact `sha256` of that
    build. Any rebuild yields a new `sha256` and requires a new `kg_vid` review.
    """
    errs: list[str] = []
    if entry.get("video_approved") is not True:
        errs.append(f"{where}: فيديو الحرف بلا موافقة صريحة (video_approved: true)")
    if not is_valid_video_approval_card_id(entry.get("approval_card_id")):
        errs.append(
            f"{where}: فيديو الحرف بلا معرّف موافقة kg_vid صالح "
            f"(approval_card_id={entry.get('approval_card_id')!r})"
        )
    if not is_valid_iso_date(entry.get("approved_on")):
        errs.append(
            f"{where}: فيديو الحرف بلا تاريخ موافقة صالح بصيغة YYYY-MM-DD "
            f"(approved_on={entry.get('approved_on')!r})"
        )
    approved_sha = entry.get("approved_sha256")
    entry_sha = entry.get("sha256")
    if not isinstance(approved_sha, str) or not SHA256_RE.match(approved_sha):
        errs.append(f"{where}: فيديو الحرف بلا بصمة موافقة صالحة (approved_sha256={approved_sha!r})")
    elif isinstance(entry_sha, str) and SHA256_RE.match(entry_sha) and approved_sha != entry_sha:
        errs.append(
            f"{where}: بصمة الموافقة approved_sha256 لا تطابق بصمة الفيديو الحالية sha256 "
            f"(أي إعادة بناء تتطلب مراجعة kg_vid جديدة)"
        )
    return errs


def audio_provenance_errors(entry: dict, where: str = "audio") -> list[str]:
    """Fail-closed Rule 3 check shared by runtime service and manifest guard."""
    errs: list[str] = []
    src = entry.get("source")
    if src in HUMAN_AUDIO_SOURCES:
        rec = entry.get("recorder")
        if not is_valid_human_recorder(rec):
            errs.append(f"{where}: ملف صوت بشري بلا كود مسجِّل محايد صالح مثل reciter-01 ({rec!r})")
    elif src in TTS_AUDIO_SOURCES:
        if not is_valid_tts_model(entry.get("model")):
            errs.append(f"{where}: ملف صوت TTS بلا اسم موديل صالح (model={entry.get('model')!r})")
        if not is_valid_tts_voice(entry.get("voice")):
            errs.append(f"{where}: ملف صوت TTS بلا اسم صوت صالح (voice={entry.get('voice')!r})")
        if entry.get("ear_approved") is not True:
            errs.append(f"{where}: ملف صوت TTS بلا موافقة أذن صريحة (ear_approved: true)")
        if not is_valid_approval_card_id(entry.get("approval_card_id")):
            errs.append(f"{where}: ملف صوت TTS بلا رقم بطاقة موافقة صالح (approval_card_id={entry.get('approval_card_id')!r})")
        if not is_valid_iso_date(entry.get("approved_on")):
            errs.append(f"{where}: ملف صوت TTS بلا تاريخ موافقة صالح بصيغة YYYY-MM-DD (approved_on={entry.get('approved_on')!r})")
    else:
        errs.append(f"{where}: مصدر الصوت غير مسموح به ({src!r} — المسموح: human أو tts فقط)")
    return errs


# ── Strict Telegram reply/callback parser & matcher (Rule 3 evidence binding) ──

def parse_ear_reply_text(text: Any) -> tuple[str, str]:
    """Parse a reviewer's Arabic reply strictly without guessing.

    - Exact «تمام» (ignoring outer whitespace/punctuation) -> ("approve", "")
    - «لا» or «لا + السبب» -> ("reject", reason)
    - Anything else -> ("unclear", raw) — NEVER interpreted, stays pending.
    """
    if not isinstance(text, str):
        return ("unclear", "")
    raw = text.strip()
    if not raw:
        return ("unclear", "")
    cleaned = raw.strip(" \t\r\n.،,!؟✅👍✔️")
    if cleaned == "تمام":
        return ("approve", "")
    lead = raw.lstrip(" \t\r\n.،,!؟❌")
    if lead == "لا":
        return ("reject", "")
    if lead.startswith("لا") and len(lead) > 2 and lead[2] in " \t\r\n:؛،,-—–.!؟/(":
        reason = lead[2:].lstrip(" \t\r\n:؛،,-—–.")
        return ("reject", reason)
    return ("unclear", raw)


def _event_iso_date(ev: dict) -> Optional[str]:
    for key in ("date_iso", "approved_on"):
        val = ev.get(key)
        if is_valid_iso_date(val):
            return val
    ts = ev.get("date")
    if isinstance(ts, (int, float)) and not isinstance(ts, bool) and ts > 0:
        return datetime.datetime.fromtimestamp(ts, tz=datetime.timezone.utc).date().isoformat()
    return None


def match_telegram_decisions(
    collector_events: list[dict],
    sent_clips: list[dict],
    *,
    reviewer_chat_id: str,
) -> dict[str, Any]:
    """Bind Telegram collector replies/callbacks strictly to sent clip messages.

    Only events originating from `reviewer_chat_id` (both chat_id and from_id)
    and explicitly targeting a clip's `message_id` from `sent_clips` are trusted.
    Unclear replies are NEVER interpreted — they stay pending and are returned
    in `clarification_needed`.
    """
    reviewer = str(reviewer_chat_id or "").strip()
    by_msg_id: dict[int, dict] = {}
    by_clip_id: dict[str, dict] = {}
    for clip in sent_clips or ():
        if not isinstance(clip, dict):
            continue
        cid = clip.get("clip_id")
        mid = clip.get("message_id")
        if isinstance(cid, str) and cid and isinstance(mid, int) and not isinstance(mid, bool) and mid > 0:
            by_msg_id[mid] = clip
            by_clip_id[cid] = clip

    decisions_by_clip: dict[str, dict] = {}
    decisions_by_kind_key: dict[tuple[str, str], dict] = {}
    history_by_clip: dict[str, list[dict]] = {}
    clarification_needed: list[dict] = []
    ignored_events = 0

    if not reviewer:
        return {
            "decisions_by_clip": decisions_by_clip,
            "decisions_by_kind_key": decisions_by_kind_key,
            "history_by_clip": history_by_clip,
            "clarification_needed": clarification_needed,
            "ignored_events": len(collector_events or ()),
        }

    for ev in collector_events or ():
        if not isinstance(ev, dict):
            ignored_events += 1
            continue
        ev_chat = str(ev.get("chat_id") or "").strip()
        ev_from = str(ev.get("from_id") or "").strip()
        if ev_chat != reviewer or ev_from != reviewer:
            ignored_events += 1
            continue

        date_iso = _event_iso_date(ev)
        if not date_iso:
            ignored_events += 1
            continue

        ev_type = ev.get("event_type")
        if ev_type == "callback" or (ev_type is None and isinstance(ev.get("data"), str) and str(ev.get("data")).startswith("kg_aud:")):
            data = str(ev.get("data") or "")
            parts = data.split(":", 2)
            cb_mid = ev.get("message_id")
            if len(parts) != 3 or parts[0] != "kg_aud" or parts[1] not in ("approve", "reject"):
                ignored_events += 1
                continue
            _, action, clip_id = parts
            clip = by_clip_id.get(clip_id)
            if clip is None or not isinstance(cb_mid, int) or isinstance(cb_mid, bool) or cb_mid != clip["message_id"]:
                ignored_events += 1
                continue
            cb_qid = str(ev.get("callback_query_id") or "").strip()
            upd = ev.get("update_id")
            card_id = f"cb:{cb_qid}" if cb_qid else (f"cb:{upd}" if upd is not None else str(cb_mid))
            if not is_valid_approval_card_id(card_id):
                ignored_events += 1
                continue
            rec = {
                "decision": action,
                "reason": str(ev.get("reason") or ""),
                "approval_card_id": card_id,
                "approved_on": date_iso,
                "clip_id": clip["clip_id"],
                "kind": clip.get("kind"),
                "key": clip.get("key"),
                "clip_message_id": clip["message_id"],
                "evidence_type": "callback",
                "evidence_id": f"cb:{upd if upd is not None else card_id}",
            }
            history_by_clip.setdefault(clip["clip_id"], []).append(rec)
            decisions_by_clip[clip["clip_id"]] = rec
            if isinstance(clip.get("kind"), str) and isinstance(clip.get("key"), str):
                decisions_by_kind_key[(clip["kind"], clip["key"])] = rec
            continue

        # Text reply bound via reply_to_message_id
        rep_to = ev.get("reply_to_message_id")
        msg_id = ev.get("message_id")
        if (
            not isinstance(rep_to, int)
            or isinstance(rep_to, bool)
            or rep_to not in by_msg_id
            or not isinstance(msg_id, int)
            or isinstance(msg_id, bool)
            or msg_id <= 0
        ):
            ignored_events += 1
            continue

        clip = by_msg_id[rep_to]
        verdict, detail = parse_ear_reply_text(ev.get("text"))
        if verdict == "unclear":
            clarification_needed.append({
                "clip_id": clip["clip_id"],
                "kind": clip.get("kind"),
                "key": clip.get("key"),
                "clip_message_id": clip["message_id"],
                "reply_message_id": msg_id,
                "date_iso": date_iso,
                "text": detail,
            })
            continue

        rec = {
            "decision": verdict,
            "reason": detail if verdict == "reject" else "",
            "approval_card_id": str(msg_id),
            "approved_on": date_iso,
            "clip_id": clip["clip_id"],
            "kind": clip.get("kind"),
            "key": clip.get("key"),
            "clip_message_id": clip["message_id"],
            "reply_message_id": msg_id,
            "evidence_type": "reply",
            "evidence_id": f"reply:{msg_id}",
        }
        history_by_clip.setdefault(clip["clip_id"], []).append(rec)
        decisions_by_clip[clip["clip_id"]] = rec
        if isinstance(clip.get("kind"), str) and isinstance(clip.get("key"), str):
            decisions_by_kind_key[(clip["kind"], clip["key"])] = rec

    # Remove from clarification_needed any clip that received a subsequent clear decision.
    pending_clarifications = [
        item for item in clarification_needed if item["clip_id"] not in decisions_by_clip
    ]
    return {
        "decisions_by_clip": decisions_by_clip,
        "decisions_by_kind_key": decisions_by_kind_key,
        "history_by_clip": history_by_clip,
        "clarification_needed": pending_clarifications,
        "ignored_events": ignored_events,
    }


def match_telegram_video_decisions(
    video_events: list[dict],
    sent_videos: list[dict],
    *,
    reviewer_chat_id: str,
) -> dict[str, Any]:
    """Bind Telegram `kg_vid` inline-button callbacks strictly to exact sent video `sha256`.

    Only `kg_vid:approve:<slug>` / `kg_vid:reject:<slug>` callbacks originating
    from `reviewer_chat_id` (both `chat_id` and `from_id`) and targeting the
    exact `message_id` in `sent_videos` (with matching `slug` and valid 64-hex
    `sha256`) are trusted. Decisions are keyed by `(letter, sha256)` so a
    rebuilt video with a new `sha256` NEVER inherits an earlier approval.
    """
    reviewer = str(reviewer_chat_id or "").strip()
    by_msg_id: dict[int, dict] = {}
    ambiguous_msg_ids: set[int] = set()
    for vid in sent_videos or ():
        if not isinstance(vid, dict):
            continue
        slug = vid.get("slug")
        letter = vid.get("letter")
        mid = vid.get("message_id")
        sha_val = vid.get("sha256")
        if (
            isinstance(slug, str)
            and slug
            and isinstance(letter, str)
            and letter
            and isinstance(mid, int)
            and not isinstance(mid, bool)
            and mid > 0
            and isinstance(sha_val, str)
            and SHA256_RE.match(sha_val)
        ):
            if mid in ambiguous_msg_ids:
                continue
            prev = by_msg_id.get(mid)
            if prev is not None and (
                prev.get("slug") != slug
                or prev.get("letter") != letter
                or prev.get("sha256") != sha_val
            ):
                by_msg_id.pop(mid, None)
                ambiguous_msg_ids.add(mid)
                continue
            by_msg_id[mid] = vid

    decisions_by_letter_sha: dict[tuple[str, str], dict] = {}
    decisions_by_sha: dict[str, dict] = {}
    history_by_sha: dict[str, list[dict]] = {}
    ignored_events = 0

    if not reviewer:
        return {
            "decisions_by_letter_sha": decisions_by_letter_sha,
            "decisions_by_sha": decisions_by_sha,
            "history_by_sha": history_by_sha,
            "ignored_events": len(video_events or ()),
        }

    for ev in video_events or ():
        if not isinstance(ev, dict):
            ignored_events += 1
            continue
        ev_chat = str(ev.get("chat_id") or "").strip()
        ev_from = str(ev.get("from_id") or "").strip()
        if ev_chat != reviewer or ev_from != reviewer:
            ignored_events += 1
            continue

        date_iso = _event_iso_date(ev)
        if not date_iso:
            ignored_events += 1
            continue

        ev_type = ev.get("event_type")
        if ev_type not in ("callback", None):
            ignored_events += 1
            continue

        data = str(ev.get("data") or "")
        parts = data.split(":", 2)
        cb_mid = ev.get("message_id")
        if len(parts) != 3 or parts[0] != "kg_vid" or parts[1] not in ("approve", "reject"):
            ignored_events += 1
            continue
        _, action, slug = parts
        if not isinstance(cb_mid, int) or isinstance(cb_mid, bool) or cb_mid not in by_msg_id:
            ignored_events += 1
            continue
        sent = by_msg_id[cb_mid]
        if sent["slug"] != slug:
            ignored_events += 1
            continue

        cb_qid = str(ev.get("callback_query_id") or "").strip()
        upd = ev.get("update_id")
        card_id = (
            f"kg_vid:cb:{cb_qid}"
            if cb_qid
            else (f"kg_vid:cb:{upd}" if upd is not None else f"kg_vid:msg:{cb_mid}")
        )
        if not is_valid_video_approval_card_id(card_id):
            ignored_events += 1
            continue

        rec = {
            "decision": action,
            "approval_card_id": card_id,
            "approved_on": date_iso,
            "approved_sha256": sent["sha256"],
            "sha256": sent["sha256"],
            "slug": sent["slug"],
            "letter": sent["letter"],
            "video_message_id": sent["message_id"],
            "evidence_type": "callback",
            "evidence_id": f"kg_vid:cb:{upd if upd is not None else cb_qid or cb_mid}",
        }
        history_by_sha.setdefault(sent["sha256"], []).append(rec)
        decisions_by_sha[sent["sha256"]] = rec
        decisions_by_letter_sha[(sent["letter"], sent["sha256"])] = rec

    return {
        "decisions_by_letter_sha": decisions_by_letter_sha,
        "decisions_by_sha": decisions_by_sha,
        "history_by_sha": history_by_sha,
        "ignored_events": ignored_events,
    }


def is_valid_duration(val: Any) -> bool:
    return (
        isinstance(val, (int, float))
        and not isinstance(val, bool)
        and 0 < val <= MAX_VIDEO_DURATION_S
    )


@lru_cache(maxsize=2048)
def _cached_file_sha256(path_str: str, mtime_ns: int, size: int) -> str:  # noqa: ARG001
    h = hashlib.sha256()
    with open(path_str, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def file_sha256(path: Path) -> str:
    st = path.stat()
    return _cached_file_sha256(str(path), st.st_mtime_ns, st.st_size)


def _mp4_audio_streams_fallback(path: Path) -> Optional[int]:
    """Pure-Python ISO BMFF box walker counting `soun` track handlers.

    Used only when `ffprobe` is unavailable in a minimal container. Returns
    None if the file is not a recognizable ISO BMFF / MP4 container.
    """
    try:
        data = path.read_bytes()
    except OSError:
        return None
    if len(data) < 12 or data[4:8] != b"ftyp":
        return None

    container_boxes = {b"moov", b"trak", b"mdia"}
    saw_moov = False
    audio_tracks = 0

    def walk(start: int, end: int) -> None:
        nonlocal saw_moov, audio_tracks
        pos = start
        while pos + 8 <= end:
            size, btype = struct.unpack(">I4s", data[pos : pos + 8])
            hdr = 8
            if size == 1:
                if pos + 16 > end:
                    break
                size = struct.unpack(">Q", data[pos + 8 : pos + 16])[0]
                hdr = 16
            elif size == 0:
                size = end - pos
            if size < hdr or pos + size > end:
                break
            body_start = pos + hdr
            body_end = pos + size
            if btype == b"moov":
                saw_moov = True
            if btype in container_boxes:
                walk(body_start, body_end)
            elif btype == b"hdlr" and body_start + 12 <= body_end:
                handler_type = data[body_start + 8 : body_start + 12]
                if handler_type == b"soun":
                    audio_tracks += 1
            pos = body_end

    walk(0, len(data))
    return audio_tracks if saw_moov else None


@lru_cache(maxsize=256)
def _cached_video_audio_streams(path_str: str, mtime_ns: int, size: int) -> Optional[int]:  # noqa: ARG001
    path = Path(path_str)
    ffprobe = shutil.which("ffprobe")
    if ffprobe:
        try:
            res = subprocess.run(
                [
                    ffprobe,
                    "-v",
                    "error",
                    "-select_streams",
                    "a",
                    "-show_entries",
                    "stream=index",
                    "-of",
                    "csv=p=0",
                    path_str,
                ],
                capture_output=True,
                text=True,
                timeout=15,
            )
            if res.returncode != 0:
                return None
            lines = [ln.strip() for ln in res.stdout.splitlines() if ln.strip()]
            return len(lines)
        except (OSError, subprocess.SubprocessError):
            return None
    return _mp4_audio_streams_fallback(path)


def video_audio_streams(path: Path) -> Optional[int]:
    """Return count of audio streams in a video file, or None if unreadable."""
    try:
        st = path.stat()
    except OSError:
        return None
    return _cached_video_audio_streams(str(path), st.st_mtime_ns, st.st_size)


@lru_cache(maxsize=32)
def _parse_manifest_cached(path_str: str, mtime_ns: int, size: int) -> dict:  # noqa: ARG001
    return json.loads(Path(path_str).read_text(encoding="utf-8"))


def load_manifest(manifest_path: Optional[Path] = None) -> dict:
    """Load `docs/kg_home/manifest.json` (mtime+size-cached). Empty manifest on miss."""
    path = manifest_path or (REPO_ROOT / MANIFEST_REL)
    if not path.is_file():
        return {"schema": MANIFEST_SCHEMA, "assets": []}
    try:
        st = path.stat()
        data = _parse_manifest_cached(str(path), st.st_mtime_ns, st.st_size)
    except (OSError, ValueError) as exc:
        logger.warning("kg_home media manifest unreadable: %s (%s)", path, exc)
        return {"schema": MANIFEST_SCHEMA, "assets": []}
    if not isinstance(data, dict) or data.get("schema") != MANIFEST_SCHEMA or not isinstance(data.get("assets"), list):
        logger.warning("kg_home media manifest has invalid structure: %s", path)
        return {"schema": MANIFEST_SCHEMA, "assets": []}
    return data


def _audio_entry_valid(entry: dict) -> bool:
    if entry.get("kind") not in AUDIO_KINDS:
        return False
    if audio_provenance_errors(entry):
        return False
    rel = entry.get("file")
    if not is_safe_media_path(rel) or Path(rel).suffix.lower() not in AUDIO_EXTS:
        return False
    if not isinstance(entry.get("sha256"), str) or not SHA256_RE.match(entry["sha256"]):
        return False
    return True


def _default_media_exists(rel: str, root: Path) -> bool:
    if not is_safe_media_path(rel):
        return False
    if root == REPO_ROOT:
        try:
            from app import curriculum_loader as cl

            return cl.media_exists(rel)
        except ImportError:
            pass
    return (root / rel).is_file()


def _usable_file(
    entry: dict,
    *,
    root: Path,
    media_exists_fn: Callable[[str], bool],
) -> Optional[str]:
    """Return `entry["file"]` iff safe, valid hash, present on disk, and hash matches."""
    rel = entry.get("file")
    expected_sha = entry.get("sha256")
    if not is_safe_media_path(rel):
        return None
    if not isinstance(expected_sha, str) or not SHA256_RE.match(expected_sha):
        return None
    if not media_exists_fn(rel):
        logger.warning("kg_home media: manifest references missing file %s", rel)
        return None
    disk_path = root / rel
    if not disk_path.is_file():
        logger.warning("kg_home media: file absent at expected path %s (refusing to serve)", disk_path)
        return None
    actual = file_sha256(disk_path)
    if actual != expected_sha:
        logger.warning("kg_home media: sha256 mismatch for %s (refusing to serve)", rel)
        return None
    return rel


def enrich_week(
    week: dict,
    *,
    root: Optional[Path] = None,
    manifest_path: Optional[Path] = None,
    media_exists_fn: Optional[Callable[[str], bool]] = None,
) -> dict:
    """Return a copy of `week` enriched ONLY with verified, disk-present media.

    Any missing, unregistered, tampered, or policy-violating asset is omitted
    completely — never `null`, never a placeholder, never a dead URL.
    """
    base_root = root or REPO_ROOT
    mpath = manifest_path or (base_root / MANIFEST_REL)
    exists = media_exists_fn or (lambda rel: _default_media_exists(rel, base_root))

    out = copy.deepcopy(week)
    focus = out.get("focus")
    arabic = focus.get("arabic") if isinstance(focus, dict) else None
    if not isinstance(arabic, dict):
        return out

    # Strip any pre-existing optional media keys so only verified disk-present
    # assets from the manifest are ever exposed.
    for key in OPTIONAL_ARABIC_FIELDS:
        arabic.pop(key, None)

    manifest = load_manifest(mpath)
    assets = manifest.get("assets") or []
    raw_ptb = manifest.get("point_to_body") or []
    point_to_body: set[str] = {
        w for w in raw_ptb if isinstance(w, str) and w
    } if isinstance(raw_ptb, list) else set()
    if not assets and not point_to_body:
        return out

    by_kind_key: dict[tuple[str, str], dict] = {}
    by_file: dict[str, dict] = {}
    for entry in assets:
        if not isinstance(entry, dict):
            continue
        kind = entry.get("kind")
        key = entry.get("key")
        rel = entry.get("file")
        if kind in VALID_KINDS and isinstance(key, str) and is_safe_media_path(rel):
            by_kind_key.setdefault((kind, key), entry)
            by_file.setdefault(rel, entry)

    stage = arabic.get("stage")
    if stage == "letter":
        sound = arabic.get("sound")
        letter = arabic.get("letter")

        if isinstance(sound, str):
            ent = by_kind_key.get(("letter_sound", sound))
            if ent and _audio_entry_valid(ent):
                rel = _usable_file(ent, root=base_root, media_exists_fn=exists)
                if rel:
                    arabic["letter_sound_audio"] = rel

        if isinstance(letter, str):
            ent = by_kind_key.get(("letter_name", letter))
            if ent and _audio_entry_valid(ent):
                rel = _usable_file(ent, root=base_root, media_exists_fn=exists)
                if rel:
                    arabic["letter_name_audio"] = rel

            vent = by_kind_key.get(("letter_video", letter))
            if (
                vent
                and Path(vent["file"]).suffix.lower() in VIDEO_EXTS
                and not video_approval_errors(vent)
                and is_valid_duration(vent.get("duration_s"))
            ):
                audio_srcs = vent.get("audio_sources")
                def _audio_src_ok(sf: Any) -> bool:
                    if not isinstance(sf, str) or sf not in by_file:
                        return False
                    sent = by_file[sf]
                    if not _audio_entry_valid(sent):
                        return False
                    if not exists(sf):
                        return False
                    spath = base_root / sf
                    if not spath.is_file():
                        logger.warning("kg_home media: video audio source absent at %s (refusing)", spath)
                        return False
                    if file_sha256(spath) != sent["sha256"]:
                        return False
                    return True
                srcs_ok = isinstance(audio_srcs, list) and all(_audio_src_ok(sf) for sf in audio_srcs)
                if srcs_ok:
                    vrel = _usable_file(vent, root=base_root, media_exists_fn=exists)
                    if vrel:
                        vpath = base_root / vrel
                        if not vpath.is_file():
                            logger.warning("kg_home media: video file absent at %s (refusing)", vpath)
                            streams_ok = False
                        else:
                            streams_ok = True
                            n_audio = video_audio_streams(vpath)
                            if n_audio is None:
                                streams_ok = False
                            elif len(audio_srcs) == 0 and n_audio > 0:
                                logger.warning("kg_home media: silent video %s has %d audio stream(s)", vrel, n_audio)
                                streams_ok = False
                            elif len(audio_srcs) > 0 and n_audio == 0:
                                logger.warning("kg_home media: video %s declares audio_sources but has 0 streams", vrel)
                                streams_ok = False
                        if streams_ok:
                            video_obj: dict[str, Any] = {
                                "file": vrel,
                                "duration_s": vent["duration_s"],
                            }
                            poster_ent = None
                            if isinstance(vent.get("poster"), str):
                                cand = by_file.get(vent["poster"])
                                if cand and cand.get("kind") == "letter_video_poster" and cand.get("key") == letter:
                                    poster_ent = cand
                            else:
                                poster_ent = by_kind_key.get(("letter_video_poster", letter))
                            if poster_ent and Path(poster_ent["file"]).suffix.lower() in IMAGE_EXTS:
                                prel = _usable_file(poster_ent, root=base_root, media_exists_fn=exists)
                                if prel:
                                    video_obj["poster"] = prel
                            arabic["letter_video"] = video_obj

    words = arabic.get("words")
    if stage in ("letter", "reading") and isinstance(words, list) and words:
        cards: list[dict[str, Any]] = []
        any_media = False
        for word in words:
            if not isinstance(word, str) or not word:
                continue
            card: dict[str, Any] = {"word": word}
            if word in point_to_body:
                # Body-part words NEVER show a picture; mobile renders «أشِرْ إلى … في جِسْمِك».
                card["point_to_body"] = True
                any_media = True
            else:
                img_ent = by_kind_key.get(("word_image", word))
                if img_ent and Path(img_ent["file"]).suffix.lower() in IMAGE_EXTS:
                    irel = _usable_file(img_ent, root=base_root, media_exists_fn=exists)
                    if irel:
                        card["image"] = irel
                        any_media = True
            aud_ent = by_kind_key.get(("word_audio", word))
            if aud_ent and _audio_entry_valid(aud_ent):
                arel = _usable_file(aud_ent, root=base_root, media_exists_fn=exists)
                if arel:
                    card["audio"] = arel
                    any_media = True
            cards.append(card)
        if any_media:
            arabic["word_cards"] = cards

    return out


# ── Validator rules (used by ops/tools/kg_home/check_kg_home.py) ─────────────

def validate_manifest(
    manifest: Any,
    *,
    app_root: Path,
    l1_words: dict[str, list[str]],
    l2_reading: dict[str, dict],
    letters: list[str],
    require_files: bool = False,
    collector_events: Optional[list[dict]] = None,
    sent_clips: Optional[list[dict]] = None,
    video_events: Optional[list[dict]] = None,
    sent_videos: Optional[list[dict]] = None,
    reviewer_chat_id: Optional[str] = None,
) -> list[str]:
    """Validate `docs/kg_home/manifest.json` against all media, point_to_body, and Telegram-approval rules."""
    errors: list[str] = []
    if not isinstance(manifest, dict):
        return ["manifest: الملف ليس كائن JSON"]
    if manifest.get("schema") != MANIFEST_SCHEMA:
        errors.append(f"manifest: schema غير صالح (المتوقَّع {MANIFEST_SCHEMA})")
    assets = manifest.get("assets")
    if not isinstance(assets, list):
        errors.append("manifest: حقل assets يجب أن يكون قائمة")
        return errors

    letter_set = set(letters)
    all_bank_words: set[str] = set()
    for ws in l1_words.values():
        all_bank_words.update(ws)
    for wk in l2_reading.values():
        all_bank_words.update(wk.get("words", []))

    point_to_body_set: set[str] = set()
    if "point_to_body" in manifest:
        raw_ptb = manifest.get("point_to_body")
        if not isinstance(raw_ptb, list):
            errors.append("manifest: حقل point_to_body يجب أن يكون قائمة نصوص")
        else:
            for w in raw_ptb:
                if not isinstance(w, str) or not w:
                    errors.append(f"manifest/point_to_body: قيمة غير صالحة ({w!r})")
                    continue
                if w in point_to_body_set:
                    errors.append(f"manifest/point_to_body: كلمة مكرَّرة («{w}»)")
                    continue
                if w not in all_bank_words:
                    errors.append(f"manifest/point_to_body: كلمة «{w}» لا تطابق البنك حرفيًا بالتشكيل")
                    continue
                point_to_body_set.add(w)

    check_tg_evidence = collector_events is not None or sent_clips is not None
    tg_verified: dict[tuple[str, str], dict] = {}
    if check_tg_evidence:
        if collector_events is None or sent_clips is None or not str(reviewer_chat_id or "").strip():
            errors.append("manifest: التحقق من سجل جامع تليجرام يتطلب collector_events و sent_clips و reviewer_chat_id")
        else:
            matched = match_telegram_decisions(
                collector_events, sent_clips, reviewer_chat_id=str(reviewer_chat_id)
            )
            tg_verified = matched["decisions_by_kind_key"]

    check_tg_video_evidence = video_events is not None or sent_videos is not None
    tg_vid_verified: dict[tuple[str, str], dict] = {}
    if check_tg_video_evidence:
        if video_events is None or sent_videos is None or not str(reviewer_chat_id or "").strip():
            errors.append("manifest: التحقق من موافقة فيديوهات تليجرام يتطلب video_events و sent_videos و reviewer_chat_id")
        else:
            vmatched = match_telegram_video_decisions(
                video_events, sent_videos, reviewer_chat_id=str(reviewer_chat_id)
            )
            tg_vid_verified = vmatched["decisions_by_letter_sha"]

    seen_files: set[str] = set()
    seen_kind_key: set[tuple[str, str]] = set()
    by_file: dict[str, dict] = {}
    valid_approved_audio_files: set[str] = set()

    # Pass 1: per-entry structural, hash, word-bank, and audio provenance checks.
    for idx, entry in enumerate(assets):
        where = f"manifest[{idx}]"
        if not isinstance(entry, dict):
            errors.append(f"{where}: مدخل غير صالح")
            continue
        kind = entry.get("kind")
        key = entry.get("key")
        rel = entry.get("file")
        sha_val = entry.get("sha256")

        if kind not in VALID_KINDS:
            errors.append(f"{where}: نوع أصل غير معرَّف ({kind!r})")
        if not isinstance(key, str) or not key:
            errors.append(f"{where}: مفتاح الأصل (key) مفقود")
        if not is_safe_media_path(rel):
            errors.append(f"{where}: مسار ملف غير صالح (يجب أن يكون تحت {MEDIA_PREFIX}): {rel!r}")
        else:
            where = f"manifest[{rel}]"
            if rel in seen_files:
                errors.append(f"{where}: ملف مكرَّر في الـmanifest")
            seen_files.add(rel)
            by_file[rel] = entry

            ext = Path(rel).suffix.lower()
            # Never allow an audio binary to hide under a non-audio kind.
            if ext in AUDIO_EXTS and kind not in AUDIO_KINDS:
                errors.append(f"{where}: ملف صوتي مسجَّل تحت نوع غير صوتي ({kind!r})")
            if kind in KIND_EXTS and ext not in KIND_EXTS[kind]:
                errors.append(f"{where}: امتداد الملف {ext!r} لا يطابق النوع {kind!r}")

        if kind in VALID_KINDS and isinstance(key, str) and key:
            kk = (kind, key)
            if kk in seen_kind_key:
                errors.append(f"{where}: مدخل مكرَّر للنوع والمفتاح {kk}")
            seen_kind_key.add(kk)

        # Every manifest entry must declare a non-empty source string.
        src = entry.get("source")
        if not isinstance(src, str) or not src.strip():
            errors.append(f"{where}: حقل المصدر (source) مفقود أو فارغ")

        # Rule 1: sha256 validity + disk verification when present (or required).
        hash_ok = False
        if not isinstance(sha_val, str) or not SHA256_RE.match(sha_val):
            errors.append(f"{where}: بصمة sha256 غير صالحة أو مفقودة")
        elif is_safe_media_path(rel):
            disk_path = app_root / rel
            if disk_path.is_file():
                actual = file_sha256(disk_path)
                if actual != sha_val:
                    errors.append(f"{where}: بصمة sha256 لا تطابق الملف على القرص")
                else:
                    hash_ok = True
            elif require_files:
                errors.append(f"{where}: ملف مسجَّل في الـmanifest غير موجود على القرص")
            else:
                hash_ok = True

        # Rule 2: key matches bank verbatim with exact diacritics.
        if kind in ("word_image", "word_audio") and isinstance(key, str) and key:
            if key not in all_bank_words:
                errors.append(f"{where}: كلمة «{key}» لا تطابق البنك حرفيًا بالتشكيل")
            if kind == "word_image" and key in point_to_body_set:
                errors.append(f"{where}: كلمة «{key}» مصنَّفة point_to_body ويُمنع إرفاق صورة word_image لها")
        elif kind == "letter_sound" and isinstance(key, str) and key:
            if len(key) != 2 or key[0] not in letter_set or key[1] not in ARABIC_VOWELS:
                errors.append(f"{where}: مفتاح صوت الحرف «{key}» غير صالح (المطلوب حرف + حركة)")
        elif kind in ("letter_name", "letter_video", "letter_video_poster") and isinstance(key, str) and key:
            if key not in letter_set:
                errors.append(f"{where}: حرف غير معرَّف في التتابع «{key}»")

        # Rule 3: every audio file must be either "human" (with neutral recorder
        # code) or "tts" (with model, voice, ear_approved: true, approval_card_id,
        # and approved_on). Unapproved TTS is always refused fail-closed.
        is_audio = kind in AUDIO_KINDS or (is_safe_media_path(rel) and Path(rel).suffix.lower() in AUDIO_EXTS)
        if is_audio:
            prov_errs = audio_provenance_errors(entry, where=where)
            if check_tg_evidence and entry.get("source") in TTS_AUDIO_SOURCES and not prov_errs:
                tg_rec = tg_verified.get((str(kind), str(key)))
                if (
                    tg_rec is None
                    or tg_rec.get("decision") != "approve"
                    or tg_rec.get("approval_card_id") != entry.get("approval_card_id")
                    or tg_rec.get("approved_on") != entry.get("approved_on")
                ):
                    prov_errs.append(
                        f"{where}: موافقة TTS بلا رد مطابق من المراجع في سجل جامع تليجرام "
                        f"(approval_card_id={entry.get('approval_card_id')!r}, approved_on={entry.get('approved_on')!r})"
                    )
            errors.extend(prov_errs)
            if not prov_errs and hash_ok and kind in AUDIO_KINDS and is_safe_media_path(rel):
                valid_approved_audio_files.add(rel)

    # Pass 2: Rule 4 — letter video sha256-bound kg_vid approval, audio channel & poster references.
    for idx, entry in enumerate(assets):
        if not isinstance(entry, dict) or entry.get("kind") != "letter_video":
            continue
        rel = entry.get("file")
        where = f"manifest[{rel or idx}]"

        vprov_errs = video_approval_errors(entry, where=where)
        if check_tg_video_evidence and not vprov_errs:
            tg_vrec = tg_vid_verified.get((str(entry.get("key")), str(entry.get("sha256"))))
            if (
                tg_vrec is None
                or tg_vrec.get("decision") != "approve"
                or tg_vrec.get("sha256") != entry.get("sha256")
                or tg_vrec.get("approved_sha256") != entry.get("approved_sha256")
                or tg_vrec.get("approval_card_id") != entry.get("approval_card_id")
                or tg_vrec.get("approved_on") != entry.get("approved_on")
            ):
                vprov_errs.append(
                    f"{where}: موافقة فيديو الحرف بلا ضغطة kg_vid مطابقة من المراجع على نفس بصمة sha256 في سجل جامع تليجرام "
                    f"(sha256={entry.get('sha256')!r}, approval_card_id={entry.get('approval_card_id')!r}, "
                    f"approved_on={entry.get('approved_on')!r})"
                )
        errors.extend(vprov_errs)

        if not is_valid_duration(entry.get("duration_s")):
            errors.append(f"{where}: مدة فيديو الحرف (duration_s) مفقودة أو خارج النطاق (1–{MAX_VIDEO_DURATION_S}ث)")

        poster = entry.get("poster")
        if poster is not None:
            if not isinstance(poster, str) or poster not in by_file:
                errors.append(f"{where}: صورة غلاف فيديو الحرف غير مسجَّلة في الـmanifest ({poster!r})")
            else:
                pent = by_file[poster]
                if pent.get("kind") != "letter_video_poster" or pent.get("key") != entry.get("key"):
                    errors.append(f"{where}: صورة الغلاف {poster} لا تطابق نوع أو حرف الفيديو")

        audio_srcs = entry.get("audio_sources")
        if not isinstance(audio_srcs, list) or not all(isinstance(x, str) and x for x in audio_srcs):
            errors.append(f"{where}: فيديو الحرف يجب أن يصرّح بحقل audio_sources (قائمة فارغة للصامت أو مقاطع صوتية معتمدة)")
            continue

        for src_file in audio_srcs:
            if src_file not in valid_approved_audio_files:
                errors.append(
                    f"{where}: قناة صوت فيديو الحرف ({src_file}) ليست مقطعًا صوتيًا معتمدًا ومسجَّلًا في الـmanifest"
                )

        if is_safe_media_path(rel):
            disk_path = app_root / rel
            if disk_path.is_file():
                n_audio = video_audio_streams(disk_path)
                if n_audio is None:
                    errors.append(f"{where}: تعذّر فحص قنوات الصوت في فيديو الحرف")
                elif len(audio_srcs) == 0 and n_audio > 0:
                    errors.append(f"{where}: فيديو الحرف يحتوي على قناة صوت غير مصرَّح بها ({n_audio} قناة)")
                elif len(audio_srcs) > 0 and n_audio == 0:
                    errors.append(f"{where}: فيديو الحرف يذكر audio_sources لكن الملف بلا قناة صوت")

    return errors


def validate_week_media(
    wid: str,
    week: dict,
    manifest: dict,
    *,
    app_root: Path,
    l1_words: dict[str, list[str]],
    l2_reading: dict[str, dict],
) -> list[str]:
    """Validate optional media fields embedded in a week JSON against the manifest and banks."""
    errors: list[str] = []
    by_file: dict[str, dict] = {}
    for entry in (manifest.get("assets") or []) if isinstance(manifest, dict) else []:
        if isinstance(entry, dict) and isinstance(entry.get("file"), str):
            by_file[entry["file"]] = entry
    raw_ptb = (manifest.get("point_to_body") or []) if isinstance(manifest, dict) else []
    point_to_body_set: set[str] = {
        w for w in raw_ptb if isinstance(w, str) and w
    } if isinstance(raw_ptb, list) else set()

    def check_ref(where: str, rel: Any, expected_kind: str, expected_key: Optional[str]) -> Optional[dict]:
        if not isinstance(rel, str) or not rel:
            errors.append(f"{where}: حقل وسائط فارغ أو null (الأصل غير المتاح يجب حذف حقله تمامًا)")
            return None
        ent = by_file.get(rel)
        if ent is None:
            errors.append(f"{where}: ملف وسائط غير مسجَّل في الـmanifest ({rel})")
            return None
        if ent.get("kind") != expected_kind:
            errors.append(f"{where}: نوع الملف في الـmanifest ({ent.get('kind')}) لا يطابق {expected_kind}")
        if expected_key is not None and ent.get("key") != expected_key:
            errors.append(f"{where}: مفتاح الملف في الـmanifest («{ent.get('key')}») لا يطابق «{expected_key}»")
        if is_safe_media_path(rel):
            disk_path = app_root / rel
            if disk_path.is_file() and isinstance(ent.get("sha256"), str):
                if file_sha256(disk_path) != ent["sha256"]:
                    errors.append(f"{where}: بصمة sha256 لا تطابق الملف على القرص ({rel})")
        if expected_kind in AUDIO_KINDS:
            errors.extend(audio_provenance_errors(ent, where=where))
        elif expected_kind in VIDEO_KINDS:
            errors.extend(video_approval_errors(ent, where=where))
        return ent

    # Never allow letter_video on days 2..5 segments.
    for day in week.get("days", []):
        if not isinstance(day, dict):
            continue
        for seg in day.get("segments", []):
            if not isinstance(seg, dict):
                continue
            if "letter_video" in seg and day.get("day") != 1:
                errors.append(f"{wid}/d{day.get('day')}: فيديو الحرف مسموح في اليوم الأول فقط")

    focus = week.get("focus")
    arabic = focus.get("arabic") if isinstance(focus, dict) else None
    if not isinstance(arabic, dict):
        return errors

    stage = arabic.get("stage")
    letter = arabic.get("letter")
    sound = arabic.get("sound")

    if "letter_sound_audio" in arabic:
        if stage != "letter":
            errors.append(f"{wid}: letter_sound_audio مسموح في أسابيع الحروف فقط")
        else:
            check_ref(f"{wid}/letter_sound_audio", arabic["letter_sound_audio"], "letter_sound", sound)

    if "letter_name_audio" in arabic:
        if stage != "letter":
            errors.append(f"{wid}: letter_name_audio مسموح في أسابيع الحروف فقط")
        else:
            check_ref(f"{wid}/letter_name_audio", arabic["letter_name_audio"], "letter_name", letter)

    if "word_cards" in arabic:
        cards = arabic["word_cards"]
        if stage not in ("letter", "reading"):
            errors.append(f"{wid}: word_cards مسموح في أسابيع الحروف والقراءة فقط")
        elif not isinstance(cards, list) or not cards:
            errors.append(f"{wid}: word_cards فارغ أو غير صالح (يُحذف الحقل عند غياب الوسائط)")
        else:
            if stage == "letter":
                bank_words = set(l1_words.get(letter or "", []))
            else:
                bank_words = set((l2_reading.get(wid) or {}).get("words", []))
            seen_words: set[str] = set()
            for i, card in enumerate(cards):
                cwhere = f"{wid}/word_cards[{i}]"
                if not isinstance(card, dict):
                    errors.append(f"{cwhere}: بطاقة كلمة غير صالحة")
                    continue
                word = card.get("word")
                if not isinstance(word, str) or word not in bank_words:
                    errors.append(f"{cwhere}: نص الكلمة «{word}» لا تطابق البنك حرفيًا بالتشكيل")
                else:
                    if word in seen_words:
                        errors.append(f"{cwhere}: كلمة مكرَّرة في word_cards («{word}»)")
                    seen_words.add(word)
                if "image" in card:
                    if card.get("point_to_body") is True or word in point_to_body_set:
                        errors.append(f"{cwhere}: كلمة «{word}» مصنَّفة point_to_body ولا يجوز إرفاق صورة لها")
                    check_ref(f"{cwhere}.image", card["image"], "word_image", word if isinstance(word, str) else None)
                if "point_to_body" in card:
                    if card["point_to_body"] is not True or word not in point_to_body_set:
                        errors.append(f"{cwhere}: علامة point_to_body غير مطابقة للـmanifest لكلمة «{word}»")
                if "audio" in card:
                    check_ref(f"{cwhere}.audio", card["audio"], "word_audio", word if isinstance(word, str) else None)
            if not any(
                isinstance(c, dict) and ("image" in c or "audio" in c or c.get("point_to_body") is True)
                for c in cards
            ):
                errors.append(f"{wid}: word_cards بلا أي صورة أو صوت أو point_to_body (يجب حذف الحقل عند غياب الوسائط)")

    if "letter_video" in arabic:
        vid = arabic["letter_video"]
        if stage != "letter":
            errors.append(f"{wid}: letter_video مسموح في أسابيع الحروف فقط")
        elif not isinstance(vid, dict):
            errors.append(f"{wid}: letter_video يجب أن يكون كائنًا")
        else:
            vent = check_ref(f"{wid}/letter_video.file", vid.get("file"), "letter_video", letter)
            if not is_valid_duration(vid.get("duration_s")):
                errors.append(f"{wid}/letter_video: مدة الفيديو (duration_s) غير صالحة")
            elif vent is not None and vent.get("duration_s") != vid.get("duration_s"):
                errors.append(f"{wid}/letter_video: duration_s لا يطابق الـmanifest")
            if "poster" in vid:
                check_ref(f"{wid}/letter_video.poster", vid["poster"], "letter_video_poster", letter)

    return errors
