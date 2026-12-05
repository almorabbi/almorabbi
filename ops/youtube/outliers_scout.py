#!/usr/bin/env python3
"""Recent Outliers Scout for Al-Morabbi YouTube (Shorts & VOD).

Scans curated parenting, KG Home / homeschooling, and family activity benchmark
channels strictly within a recent window (default 90 days, never historical Popular),
computes honest cohort/channel medians (excluding <48h immature uploads and never
coercing missing stats to 0), detects >=4x outliers, extracts 0-3s / 0-30s hook
patterns, and emits Paper-Cut, face-free, ad-free briefs with tracked ?ref= URLs.
"""
from __future__ import annotations

import argparse
from collections import Counter
from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import re
import statistics
import sys
from typing import Any, Iterable

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from ops.tools import buffer_guard
from ops.youtube import almorabbi_yt_publish as pub
from ops.youtube import catalog

DEFAULT_WATCHLIST_PATH = ROOT / "ops" / "youtube" / "outliers_watchlist.json"
DEFAULT_OUT_JSON = ROOT / "ops" / "youtube" / "state" / "outliers_latest.json"
DEFAULT_OUT_MD = ROOT / "ops" / "youtube" / "state" / "OUTLIERS_REPORT.md"

DEFAULT_WINDOW_DAYS = 90
DEFAULT_MIN_MULTIPLIER = 4.0
DEFAULT_MIN_VIEWS = 1000
DEFAULT_MIN_AGE_HOURS = 48.0
DEFAULT_MIN_CHANNEL_VIDEOS = 5
DEFAULT_MAX_PAGES = 15
DEFAULT_REF_CODE = "SV02"

PAPER_CUT_PALETTE: dict[str, str] = {
    "primary_teal": "#0F6B5C",
    "deep_teal": "#094A40",
    "cream_paper": "#FBF1DE",
    "lantern_gold": "#F7C548",
    "coral_warmth": "#F4A492",
}

_ISO_DUR_RE = re.compile(
    r"^P(?:(?P<days>\d+)D)?(?:T(?:(?P<hours>\d+)H)?(?:(?P<minutes>\d+)M)?(?:(?P<seconds>\d+)S)?)?$"
)
_AR_PREFIX = r"(?:^|[\s،.!؟:;\-()\"'«»])(?:وال|بال|كال|فال|لل|ال|و|ف|ب)?"
_AR_SUFFIX = r"(?=$|[\s،.!؟:;\-()\"'«»])"
_NUMBERED_RE = re.compile(
    r"(?:^|\s)[0-9\u0660-\u0669]{1,2}(?:\s|$|[:\-–—\.])"
    r"|\b(?:steps?|ways?|habits?|mistakes?|rules?|tips?)\b"
    rf"|{_AR_PREFIX}(?:طرق|خطوات|أخطاء|عادات|أسرار|نصائح){_AR_SUFFIX}",
    re.IGNORECASE,
)
_QUESTION_RE = re.compile(
    r"[؟?]|^(?:why|how|what|when|are you|do you)\b"
    rf"|{_AR_PREFIX}(?:كيف|لماذا|ليه|هل|ماذا|إيه|أيهما|ازاي){_AR_SUFFIX}",
    re.IGNORECASE,
)
_PAIN_POINT_RE = re.compile(
    r"\b(?:tantrum|meltdown|screen|lying|scream|yell|bedtime|stubborn|homework|discipline|anger|calm)\b"
    rf"|{_AR_PREFIX}(?:عنيد|عناد|غضب|صراخ|كذب|بكاء|عصبية|موبايل|شاشات|إدمان|ضرب|تنمر|نوم|مذاكرة|خجل|غيرة){_AR_SUFFIX}",
    re.IGNORECASE,
)
_CONTRAST_RE = re.compile(
    r"\b(?:stop|never|don't|dont|mistake|worst|instead of|no yelling|zero)\b"
    rf"|{_AR_PREFIX}(?:إياك|احذر|لا تفعل|غلط|خطأ|ممنوع|بدلًا من|توقف عن|بلا|بدون|سر){_AR_SUFFIX}",
    re.IGNORECASE,
)
_KG_HOME_RE = re.compile(
    r"\b(?:kg|kindergarten|preschool|montessori|homeschool|toddlers?)\b"
    rf"|{_AR_PREFIX}(?:روضة|تأسيس|كي جي|منتسوري|تعليم منزلي|حروف|أرقام|قراءة|نشاط|أنشطة|مهارات|الطفل في البيت){_AR_SUFFIX}"
    r"|سن\s*[2-6]",
    re.IGNORECASE,
)
_STORY_RE = re.compile(
    r"\b(?:story|stories|tale|fable|mystery)\b"
    rf"|{_AR_PREFIX}(?:قصة|قصص|حكاية|حكايات|حدوتة|مغامرة|سر){_AR_SUFFIX}",
    re.IGNORECASE,
)
_FORBIDDEN_VISUAL_RE = re.compile(
    r"\b(?:human face|close-up face|portrait face|depict(?:ing)? prophets?|depict(?:ing)? companions?|"
    r"وجه بشري|ملامح وجه|تجسيد الأنبياء|تجسيد الصحابة|بصورة نبي|بصورة صحابي)\b",
    re.IGNORECASE,
)


def parse_iso8601_duration(duration: str | None) -> int | None:
    """Parse YouTube ISO-8601 duration (e.g. PT59S, PT1M15S, PT1H2M3S) into seconds."""
    raw = str(duration or "").strip().upper()
    if not raw or raw == "P0D":
        return None
    m = _ISO_DUR_RE.match(raw)
    if not m:
        return None
    if not any(m.group(k) for k in ("days", "hours", "minutes", "seconds")):
        return None
    days = int(m.group("days") or 0)
    hours = int(m.group("hours") or 0)
    minutes = int(m.group("minutes") or 0)
    seconds = int(m.group("seconds") or 0)
    return days * 86400 + hours * 3600 + minutes * 60 + seconds


def classify_content_type(
    duration_sec: int | None,
    *,
    title: str = "",
    description: str = "",
    tags: Iterable[str] = (),
) -> str:
    """Classify a video as 'short' or 'vod' based on YouTube Shorts duration/tags."""
    combined = " ".join([title, description, *tags]).lower()
    has_short_tag = "#short" in combined
    if duration_sec is not None:
        if duration_sec <= 60:
            return "short"
        if duration_sec <= 180 and has_short_tag:
            return "short"
    return "short" if (duration_sec is None and has_short_tag) else "vod"


def parse_published_dt(raw: str | None) -> datetime | None:
    if not raw:
        return None
    try:
        return datetime.fromisoformat(str(raw).replace("Z", "+00:00")).astimezone(timezone.utc)
    except ValueError:
        return None


def _safe_int(val: Any) -> int | None:
    if val is None or val == "":
        return None
    try:
        return int(val)
    except (TypeError, ValueError):
        return None


def _is_quota_error(exc: Exception) -> bool:
    reason = pub._extract_http_error_reason(exc)
    if reason in pub.QUOTA_REASONS:
        return True
    return any(r in str(exc) for r in pub.QUOTA_REASONS)


def _is_not_found_error(exc: Exception) -> bool:
    status = getattr(getattr(exc, "resp", None), "status", None)
    reason = pub._extract_http_error_reason(exc)
    return status == 404 or reason == "playlistNotFound" or "playlistNotFound" in str(exc)


def resolve_youtube_client(
    *,
    api_key: str | None = None,
    token_path: Path | None = None,
    env_file: Path | None = None,
) -> tuple[Any, str]:
    """Build a read-capable YouTube Data API v3 client without printing credentials."""
    from googleapiclient.discovery import build

    pub._load_dotenv_if_present(env_file)
    resolved_key = (
        api_key
        or os.environ.get("ALMORABBI_YT_API_KEY")
        or os.environ.get("YOUTUBE_API_KEY")
        or ""
    ).strip()
    if resolved_key:
        return build("youtube", "v3", developerKey=resolved_key, cache_discovery=False), "api_key"

    paths = pub.resolve_paths(token_path=token_path)
    creds = pub.load_credentials(token_path=paths["token_path"])
    return build("youtube", "v3", credentials=creds, cache_discovery=False), "oauth"


def load_watchlist(path: Path = DEFAULT_WATCHLIST_PATH) -> list[dict[str, str]]:
    """Load and validate the curated YouTube benchmark watchlist JSON."""
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict) or not isinstance(data.get("channels"), list):
        raise ValueError(f"Invalid watchlist structure in {path}")
    channels: list[dict[str, str]] = []
    seen_ids: set[str] = set()
    for row in data["channels"]:
        cid = str(row.get("channel_id") or "").strip()
        title = str(row.get("title") or "").strip()
        niche = str(row.get("niche") or "").strip()
        lang = str(row.get("lang") or "ar").strip().lower()
        if not cid or not title or not niche:
            raise ValueError(f"Watchlist channel missing required fields: {row!r}")
        if cid in seen_ids:
            raise ValueError(f"Duplicate channel_id {cid!r} in watchlist")
        seen_ids.add(cid)
        channels.append(
            {
                "channel_id": cid,
                "title": title,
                "handle": str(row.get("handle") or "").strip(),
                "uploads_playlist_id": str(row.get("uploads_playlist_id") or "").strip(),
                "niche": niche,
                "lang": lang,
            }
        )
    return channels


def fetch_channel_recent_videos(
    yt: Any,
    channels: list[dict[str, str]],
    *,
    now_utc: datetime | None = None,
    window_days: int = DEFAULT_WINDOW_DAYS,
    max_pages: int = DEFAULT_MAX_PAGES,
    allow_quota_stop: bool = False,
) -> tuple[dict[str, dict[str, Any]], dict[str, list[dict[str, Any]]], dict[str, Any]]:
    """Fetch only Latest uploads within window_days via low-quota playlistItems + videos.list."""
    now = now_utc or datetime.now(timezone.utc)
    cutoff = now - timedelta(days=window_days)
    api_calls = 0
    quota_stopped = False

    meta_by_id: dict[str, dict[str, Any]] = {}
    lookup_ids = [c["channel_id"] for c in channels]
    for start in range(0, len(lookup_ids), 50):
        batch = lookup_ids[start : start + 50]
        try:
            api_calls += 1
            resp = yt.channels().list(
                part="id,snippet,contentDetails,statistics",
                id=",".join(batch),
            ).execute(num_retries=4)
            for item in resp.get("items") or []:
                cid = str(item.get("id") or "")
                stats = item.get("statistics") or {}
                uploads_id = (
                    (item.get("contentDetails") or {})
                    .get("relatedPlaylists", {})
                    .get("uploads", "")
                )
                meta_by_id[cid] = {
                    "channel_id": cid,
                    "api_title": (item.get("snippet") or {}).get("title"),
                    "uploads_playlist_id": uploads_id,
                    "subscriber_count": _safe_int(stats.get("subscriberCount")),
                }
        except Exception as exc:
            if allow_quota_stop and _is_quota_error(exc):
                quota_stopped = True
                break
            raise

    videos_by_channel: dict[str, list[dict[str, Any]]] = {c["channel_id"]: [] for c in channels}
    channel_errors: dict[str, str] = {}
    channel_truncation: dict[str, bool] = {}
    video_ids_by_channel: dict[str, list[str]] = {}

    if not quota_stopped:
        for ch in channels:
            cid = ch["channel_id"]
            uploads_id = (
                meta_by_id.get(cid, {}).get("uploads_playlist_id")
                or ch.get("uploads_playlist_id")
                or ""
            )
            if not uploads_id:
                channel_errors[cid] = "missing_uploads_playlist"
                continue
            page_token: str | None = None
            collected_ids: list[str] = []
            hit_cutoff = False
            for _ in range(max_pages):
                try:
                    api_calls += 1
                    pl_resp = yt.playlistItems().list(
                        part="snippet,contentDetails",
                        playlistId=uploads_id,
                        maxResults=50,
                        pageToken=page_token,
                    ).execute(num_retries=4)
                except Exception as exc:
                    if allow_quota_stop and _is_quota_error(exc):
                        quota_stopped = True
                        channel_errors[cid] = "quota_exceeded"
                        break
                    if _is_not_found_error(exc):
                        channel_errors[cid] = "playlist_not_found"
                        break
                    raise

                items = pl_resp.get("items") or []
                if not items:
                    break
                all_older = True
                for pitem in items:
                    cd = pitem.get("contentDetails") or {}
                    sn = pitem.get("snippet") or {}
                    vid = str(cd.get("videoId") or (sn.get("resourceId") or {}).get("videoId") or "").strip()
                    pub_raw = cd.get("videoPublishedAt") or sn.get("publishedAt")
                    pub_dt = parse_published_dt(pub_raw)
                    if pub_dt is not None and pub_dt < cutoff:
                        continue
                    if pub_dt is not None:
                        all_older = False
                    if vid and pub_dt is not None:
                        collected_ids.append(vid)
                page_token = pl_resp.get("nextPageToken")
                if all_older or not page_token:
                    if all_older or not page_token:
                        hit_cutoff = True
                    break

            if quota_stopped:
                break
            if page_token and not hit_cutoff:
                channel_truncation[cid] = True
            if collected_ids:
                video_ids_by_channel[cid] = list(dict.fromkeys(collected_ids))

    all_vids = list(dict.fromkeys(vid for vids in video_ids_by_channel.values() for vid in vids))
    video_details: dict[str, dict[str, Any]] = {}
    if not quota_stopped and all_vids:
        for start in range(0, len(all_vids), 50):
            batch = all_vids[start : start + 50]
            try:
                api_calls += 1
                vresp = yt.videos().list(
                    part="snippet,contentDetails,statistics",
                    id=",".join(batch),
                ).execute(num_retries=4)
                for item in vresp.get("items") or []:
                    video_details[str(item["id"])] = item
            except Exception as exc:
                if allow_quota_stop and _is_quota_error(exc):
                    quota_stopped = True
                    break
                raise

    for cid, vids in video_ids_by_channel.items():
        parsed: list[dict[str, Any]] = []
        for vid in vids:
            raw = video_details.get(vid)
            if not raw:
                continue
            sn = raw.get("snippet") or {}
            cd = raw.get("contentDetails") or {}
            st = raw.get("statistics") or {}
            pub_raw = sn.get("publishedAt")
            pub_dt = parse_published_dt(pub_raw)
            if pub_dt is None or pub_dt < cutoff:
                continue
            dur_sec = parse_iso8601_duration(cd.get("duration"))
            title = str(sn.get("title") or "").strip()
            desc = str(sn.get("description") or "").strip()
            tags = tuple(str(t) for t in (sn.get("tags") or ()))
            parsed.append(
                {
                    "video_id": vid,
                    "title": title,
                    "description": desc,
                    "tags": list(tags),
                    "published_at": pub_dt.isoformat().replace("+00:00", "Z"),
                    "duration_sec": dur_sec,
                    "content_type": classify_content_type(
                        dur_sec, title=title, description=desc, tags=tags
                    ),
                    "views": _safe_int(st.get("viewCount")),
                    "likes": _safe_int(st.get("likeCount")),
                    "comments": _safe_int(st.get("commentCount")),
                    "url": f"https://www.youtube.com/watch?v={vid}",
                }
            )
        videos_by_channel[cid] = parsed

    return meta_by_id, videos_by_channel, {
        "api_calls": api_calls,
        "quota_stopped": quota_stopped,
        "channel_errors": channel_errors,
        "channel_truncation": channel_truncation,
    }


def analyze_title_and_hook(
    title: str,
    description: str = "",
    content_type: str = "short",
    lang: str = "ar",
) -> dict[str, Any]:
    """Classify title/opening-hook structure for 0-3s Shorts or 0-30s VOD."""
    text = f"{title} {description[:280]}".strip()
    patterns: list[str] = []
    if _QUESTION_RE.search(title):
        patterns.append("question_hook")
    if _NUMBERED_RE.search(title):
        patterns.append("numbered_list")
    if _PAIN_POINT_RE.search(text):
        patterns.append("pain_point_behavior")
    if _CONTRAST_RE.search(title):
        patterns.append("mistake_or_prohibition_contrast")
    if _KG_HOME_RE.search(text):
        patterns.append("age_or_kg_home_framing")
    if _STORY_RE.search(text):
        patterns.append("story_or_curiosity_gap")
    if not patterns:
        patterns.append("direct_value_statement")

    primary = patterns[0]
    if content_type == "short":
        hook_window = "0-3s"
        mechanics = (
            "Hot-open parental conflict or sharp behavior question in frame 1 with bold <=4-word visual cue."
            if lang == "en"
            else "بداية ساخنة بسؤال وجع بيتي أو مشهد موقف خاطئ في الثانية الأولى بلا مقدمة بطيئة."
        )
    else:
        hook_window = "0-30s"
        mechanics = (
            "Open with the parent's everyday dilemma + tangible outcome within the first 30 seconds."
            if lang == "en"
            else "طرح أزمة الأسرة اليومية والوعد بحل عملي قابل للتطبيق خلال أول 30 ثانية."
        )

    return {
        "primary_pattern": primary,
        "patterns": patterns,
        "hook_window": hook_window,
        "hook_mechanics": mechanics,
        "title_chars": len(title.strip()),
    }


def analyze_channel_outliers(
    channel: dict[str, str],
    videos: list[dict[str, Any]],
    *,
    channel_meta: dict[str, Any] | None = None,
    now_utc: datetime | None = None,
    window_days: int = DEFAULT_WINDOW_DAYS,
    min_age_hours: float = DEFAULT_MIN_AGE_HOURS,
    min_channel_videos: int = DEFAULT_MIN_CHANNEL_VIDEOS,
    min_multiplier: float = DEFAULT_MIN_MULTIPLIER,
    min_views: int = DEFAULT_MIN_VIEWS,
    channel_error: str | None = None,
    truncated: bool = False,
) -> dict[str, Any]:
    """Compute recent medians (>=48h mature window) and flag >=4x outliers."""
    now = now_utc or datetime.now(timezone.utc)
    cutoff = now - timedelta(days=window_days)

    mature: list[dict[str, Any]] = []
    immature_count = 0
    missing_views_count = 0
    earliest_dt: datetime | None = None

    for v in videos:
        pub_dt = parse_published_dt(v.get("published_at"))
        if pub_dt is None or pub_dt < cutoff or pub_dt > now:
            continue
        if earliest_dt is None or pub_dt < earliest_dt:
            earliest_dt = pub_dt
        age_h = (now - pub_dt).total_seconds() / 3600.0
        if age_h < min_age_hours:
            immature_count += 1
            continue
        views = v.get("views")
        if views is None:
            missing_views_count += 1
            continue
        enriched = dict(v)
        enriched["age_hours"] = round(age_h, 1)
        mature.append(enriched)

    channel_median = (
        float(statistics.median(v["views"] for v in mature))
        if len(mature) >= min_channel_videos
        else None
    )
    shorts_views = [v["views"] for v in mature if v.get("content_type") == "short"]
    vod_views = [v["views"] for v in mature if v.get("content_type") == "vod"]
    shorts_median = float(statistics.median(shorts_views)) if len(shorts_views) >= min_channel_videos else None
    vod_median = float(statistics.median(vod_views)) if len(vod_views) >= min_channel_videos else None

    if channel_error:
        status = channel_error
    elif channel_median is None:
        status = "insufficient_sample"
    else:
        status = "ok"

    outliers: list[dict[str, Any]] = []
    if status == "ok":
        for v in mature:
            ctype = v.get("content_type", "vod")
            if ctype == "short" and shorts_median is not None:
                baseline = shorts_median
                scope = "cohort_short"
            elif ctype == "vod" and vod_median is not None:
                baseline = vod_median
                scope = "cohort_vod"
            else:
                baseline = channel_median
                scope = "channel"

            if baseline is None or baseline <= 0:
                continue
            ratio = float(v["views"]) / baseline
            if ratio >= min_multiplier and int(v["views"]) >= min_views:
                hook_info = analyze_title_and_hook(
                    v.get("title", ""),
                    v.get("description", ""),
                    content_type=ctype,
                    lang=channel.get("lang", "ar"),
                )
                outliers.append(
                    {
                        "channel_id": channel["channel_id"],
                        "channel_title": channel["title"],
                        "channel_handle": channel.get("handle", ""),
                        "niche": channel["niche"],
                        "lang": channel.get("lang", "ar"),
                        "video_id": v["video_id"],
                        "title": v["title"],
                        "url": v["url"],
                        "published_at": v["published_at"],
                        "age_hours": v["age_hours"],
                        "duration_sec": v.get("duration_sec"),
                        "content_type": ctype,
                        "views": v["views"],
                        "likes": v.get("likes"),
                        "comments": v.get("comments"),
                        "baseline_median": round(baseline, 1),
                        "baseline_scope": scope,
                        "multiplier": round(ratio, 2),
                        "hook_analysis": hook_info,
                    }
                )

    outliers.sort(key=lambda item: (-item["multiplier"], -item["views"]))
    return {
        "channel_id": channel["channel_id"],
        "title": channel["title"],
        "handle": channel.get("handle", ""),
        "niche": channel["niche"],
        "lang": channel.get("lang", "ar"),
        "subscriber_count": (channel_meta or {}).get("subscriber_count"),
        "status": status,
        "truncated": truncated,
        "earliest_scanned_date": earliest_dt.strftime("%Y-%m-%d") if earliest_dt else None,
        "window_days": window_days,
        "mature_videos_in_window": len(mature),
        "immature_excluded": immature_count,
        "missing_views_excluded": missing_views_count,
        "recent_median_views": round(channel_median, 1) if channel_median is not None else None,
        "shorts_count": len(shorts_views),
        "shorts_median_views": round(shorts_median, 1) if shorts_median is not None else None,
        "vod_count": len(vod_views),
        "vod_median_views": round(vod_median, 1) if vod_median is not None else None,
        "outliers_count": len(outliers),
        "outliers": outliers,
    }


def validate_brief_compliance(brief: dict[str, Any]) -> list[str]:
    """Fail-closed check ensuring generated briefs obey all Al-Morabbi redlines."""
    errors: list[str] = []
    slug = str(brief.get("slug") or "<brief>")

    if brief.get("no_faces") is not True:
        errors.append(f"{slug}: no_faces must be True")
    if brief.get("no_prophets_companions_depiction") is not True:
        errors.append(f"{slug}: no_prophets_companions_depiction must be True")
    if brief.get("free_forever") is not True:
        errors.append(f"{slug}: free_forever must be True")

    palette = brief.get("palette") or {}
    for color_key, expected_hex in PAPER_CUT_PALETTE.items():
        if str(palette.get(color_key, "")).upper() != expected_hex:
            errors.append(f"{slug}: missing Paper-Cut color {color_key}={expected_hex}")

    tracked_url = str(brief.get("tracked_url") or "")
    if not tracked_url.startswith("https://tg-api.alsaba.cloud/go?ref="):
        errors.append(f"{slug}: tracked_url missing canonical /go?ref= link")
    elif tracked_url not in str(brief.get("cta") or ""):
        errors.append(f"{slug}: cta must embed the exact tracked_url")

    for field in ("title", "opening_hook", "visual_direction", "cta", "tracked_url"):
        val = str(brief.get(field) or "").strip()
        if not val:
            errors.append(f"{slug}: empty required field {field}")
            continue
        err = catalog._contains_forbidden_text(val)
        if err:
            errors.append(f"{slug} ({field}): {err}")
        if _FORBIDDEN_VISUAL_RE.search(val):
            errors.append(f"{slug} ({field}): forbidden face or sacred depiction wording")

    return errors


_ARCHETYPES: dict[str, dict[str, Any]] = {
    "values_parenting": {
        "short_title": "طفلك يرفض الأمر بعناد؟ ابدأ بهذه الجملة في أول 3 ثوانٍ",
        "short_hook": "لقطة ورق مقصوص دافئة لمنزل هادئ ولعبة مبعثرة: جملة هادئة توقف الصراع فورًا بدون صراخ.",
        "vod_title": "خطة عملية لضبط العناد وبناء القيم في البيت بدون عقاب قاسٍ",
        "vod_hook": "أول 30 ثانية تعرض موقف الرفض اليومي المتكرر وتقدّم 3 خطوات واقعية من بيئتنا الأسرية.",
    },
    "kg_homeschooling": {
        "short_title": "10 دقائق في روضة البيت تغنيك عن التلقين وتبني شغف القراءة",
        "short_hook": "مشهد طاولة خشبية وقنديل ورق مقصوص مع بطاقات الحروف الملموسة في أول 3 ثوانٍ.",
        "vod_title": "جدول أسبوعي عملي لروضة البيت وتأسيس ما قبل المدرسة بدون شاشات",
        "vod_hook": "في أول 30 ثانية: كيف تنظّم ركن تعلم منزلي هادئ خلال 15 دقيقة يوميًا بأدوات البيت.",
    },
    "family_stories_activities": {
        "short_title": "قصة وأثر في دقيقتين: نشاط أسري بلا شاشات يغرس الصدق",
        "short_hook": "كتاب ورق مقصوص يُفتح على مشهد بيت ومصباح ذهبي دافئ مع لغز عائلي سريع في أول 3 ثوانٍ.",
        "vod_title": "حكاية هادفة وألعاب منزلية تجمع العائلة على القيم بلا شاشات",
        "vod_hook": "أول 30 ثانية تبدأ بموقف القصة ثم خطوات نشاط تفاعلي متزامن داخل تطبيق المربّي.",
    },
}


def build_compliant_briefs(
    outliers: list[dict[str, Any]],
    *,
    api_base_url: str = catalog.BASE_GO_URL,
    ref_code: str = DEFAULT_REF_CODE,
    limit: int = 6,
) -> list[dict[str, Any]]:
    """Synthesize next-batch Al-Morabbi Shorts & VOD briefs from detected outlier patterns."""
    base = api_base_url[:-3] if api_base_url.rstrip("/").endswith("/go") else api_base_url
    briefs: list[dict[str, Any]] = []
    seen_buckets: set[tuple[str, str]] = set()

    ordered = outliers if outliers else []
    for item in ordered:
        niche = item.get("niche", "values_parenting")
        ctype = item.get("content_type", "short")
        pattern = (item.get("hook_analysis") or {}).get("primary_pattern", "question_hook")
        if (niche, ctype) in seen_buckets:
            continue
        seen_buckets.add((niche, ctype))
        arch = _ARCHETYPES.get(niche, _ARCHETYPES["values_parenting"])
        idx = len(briefs) + 1
        slug = f"scout_{niche}_{ctype}_{idx:02d}"
        is_short = ctype == "short"
        tracked = buffer_guard.build_go_url(base, ref_code, utm_content=slug)
        brief = {
            "slug": slug,
            "niche": niche,
            "content_type": ctype,
            "inspired_by_pattern": pattern,
            "inspired_by_video_id": item["video_id"],
            "inspired_by_multiplier": item["multiplier"],
            "hook_window": "0-3s" if is_short else "0-30s",
            "title": arch["short_title"] if is_short else arch["vod_title"],
            "opening_hook": arch["short_hook"] if is_short else arch["vod_hook"],
            "visual_direction": (
                "Paper-Cut Layered Illustration (#0F6B5C, #094A40, #FBF1DE, #F7C548, #F4A492), "
                "cozy home silhouettes and silent objects only; zero faces and zero sacred depictions; "
                + (
                    "Arabic Cairo typography centered inside 9:16 Shorts safe-zone."
                    if is_short
                    else "Arabic Cairo typography inside clean 16:9 frame safe-zone."
                )
            ),
            "cta": f"جرّب خطوات المسار والألعاب في تطبيق «المربّي» — مجاني 100% بلا إعلانات ولا اشتراكات: {tracked}",
            "tracked_url": tracked,
            "palette": dict(PAPER_CUT_PALETTE),
            "no_faces": True,
            "no_prophets_companions_depiction": True,
            "free_forever": True,
        }
        errs = validate_brief_compliance(brief)
        if errs:
            raise ValueError("Generated brief failed Al-Morabbi compliance: " + "; ".join(errs))
        briefs.append(brief)
        if len(briefs) >= limit:
            break

    return briefs


def run_scan(
    *,
    watchlist_path: Path = DEFAULT_WATCHLIST_PATH,
    yt_client: Any | None = None,
    fixture_data: dict[str, Any] | None = None,
    api_key: str | None = None,
    token_path: Path | None = None,
    now_utc: datetime | None = None,
    window_days: int = DEFAULT_WINDOW_DAYS,
    min_multiplier: float = DEFAULT_MIN_MULTIPLIER,
    min_views: int = DEFAULT_MIN_VIEWS,
    min_age_hours: float = DEFAULT_MIN_AGE_HOURS,
    min_channel_videos: int = DEFAULT_MIN_CHANNEL_VIDEOS,
    max_pages: int = DEFAULT_MAX_PAGES,
    ref_code: str = DEFAULT_REF_CODE,
    allow_quota_stop: bool = False,
) -> dict[str, Any]:
    """Run an end-to-end Recent Outliers scan (live YouTube Data API v3 or offline fixture)."""
    if not (1 <= window_days <= 90):
        raise ValueError(f"window_days must be in [1, 90] (Latest-only window), got {window_days}")
    now = now_utc or datetime.now(timezone.utc)
    channels = load_watchlist(watchlist_path)

    if fixture_data is not None:
        auth_mode = "fixture"
        meta_by_id = fixture_data.get("channel_meta") or {}
        videos_by_channel = fixture_data.get("videos_by_channel") or {}
        fetch_info = {"api_calls": 0, "quota_stopped": False, "channel_errors": {}, "channel_truncation": {}}
    else:
        if yt_client is None:
            yt_client, auth_mode = resolve_youtube_client(api_key=api_key, token_path=token_path)
        else:
            auth_mode = "injected_client"
        meta_by_id, videos_by_channel, fetch_info = fetch_channel_recent_videos(
            yt_client,
            channels,
            now_utc=now,
            window_days=window_days,
            max_pages=max_pages,
            allow_quota_stop=allow_quota_stop,
        )

    channel_reports: list[dict[str, Any]] = []
    all_outliers: list[dict[str, Any]] = []
    for ch in channels:
        cid = ch["channel_id"]
        rep = analyze_channel_outliers(
            ch,
            videos_by_channel.get(cid, []),
            channel_meta=meta_by_id.get(cid),
            now_utc=now,
            window_days=window_days,
            min_age_hours=min_age_hours,
            min_channel_videos=min_channel_videos,
            min_multiplier=min_multiplier,
            min_views=min_views,
            channel_error=(fetch_info.get("channel_errors") or {}).get(cid),
            truncated=bool((fetch_info.get("channel_truncation") or {}).get(cid, False)),
        )
        channel_reports.append(rep)
        all_outliers.extend(rep["outliers"])

    all_outliers.sort(key=lambda item: (-item["multiplier"], -item["views"]))
    pattern_counts = Counter(
        (o.get("hook_analysis") or {}).get("primary_pattern", "direct_value_statement")
        for o in all_outliers
    )
    briefs = build_compliant_briefs(all_outliers, ref_code=ref_code)

    return {
        "schema": "almorabbi.yt_outliers_report/1",
        "generated_at": now.isoformat().replace("+00:00", "Z"),
        "auth_mode": auth_mode,
        "window_days": window_days,
        "min_multiplier": min_multiplier,
        "min_views": min_views,
        "min_age_hours": min_age_hours,
        "min_channel_videos": min_channel_videos,
        "api_calls": fetch_info.get("api_calls", 0),
        "quota_stopped": bool(fetch_info.get("quota_stopped", False)),
        "channels_total": len(channels),
        "channels_ok": sum(1 for c in channel_reports if c["status"] == "ok"),
        "channels_insufficient": sum(1 for c in channel_reports if c["status"] != "ok"),
        "channels_truncated": sum(1 for c in channel_reports if c.get("truncated")),
        "mature_videos_scanned": sum(c["mature_videos_in_window"] for c in channel_reports),
        "immature_videos_excluded": sum(c["immature_excluded"] for c in channel_reports),
        "outliers_found": len(all_outliers),
        "pattern_summary": dict(pattern_counts.most_common()),
        "channels": channel_reports,
        "outliers": all_outliers,
        "recommended_briefs": briefs,
    }


def _md_cell(value: Any, *, max_len: int | None = None) -> str:
    text = str(value or "").replace("|", r"\|").replace("\r", " ").replace("\n", " ").strip()
    return text[:max_len] if max_len else text


def render_markdown_report(report: dict[str, Any]) -> str:
    """Render an honest Arabic/bilingual Markdown report from scan results."""
    trunc_n = int(report.get("channels_truncated") or 0)
    trunc_note = f" | **Truncated at `max_pages`:** `{trunc_n}` channel(s)" if trunc_n else ""
    lines = [
        "# Al-Morabbi Recent YouTube Outliers Report (`Latest` Only)",
        "",
        f"- **Generated:** `{report['generated_at']}` | **Mode:** `{report['auth_mode']}` | **API calls:** `{report['api_calls']}`",
        f"- **Window:** Last `{report['window_days']}` days (never historical Popular) | **Immature gate:** `< {report['min_age_hours']}h` excluded{trunc_note}",
        f"- **Outlier threshold:** `>= {report['min_multiplier']}x` recent median and `>= {report['min_views']}` views (min `{report['min_channel_videos']}` mature videos/channel)",
        f"- **Coverage:** `{report['channels_ok']}/{report['channels_total']}` channels ready, `{report['mature_videos_scanned']}` mature videos, `{report['immature_videos_excluded']}` immature excluded, **`{report['outliers_found']}` outliers detected**",
        "",
        "## Top Recent Outliers (`>= 4x` Recent Median)",
        "",
        "| # | Channel | Niche | Type | Views | Recent Median | Multiple | Pattern | Title |",
        "|---:|---|---|---|---:|---:|---:|---|---|",
    ]
    outliers = report.get("outliers") or []
    if not outliers:
        lines.append("| — | — | — | — | not measured | not measured | — | — | No >= 4x outliers met threshold in window |")
    else:
        for idx, o in enumerate(outliers[:25], start=1):
            safe_title = _md_cell(o["title"], max_len=72)
            safe_ch = _md_cell(o["channel_title"])
            pat = (o.get("hook_analysis") or {}).get("primary_pattern", "—")
            lines.append(
                f"| {idx} | {safe_ch} | `{o['niche']}` | `{o['content_type']}` | "
                f"{o['views']:,} | {o['baseline_median']:,.0f} (`{o['baseline_scope']}`) | "
                f"**{o['multiplier']}x** | `{pat}` | [{safe_title}]({o['url']}) |"
            )
    lines.append("")

    lines.extend(["## Title & Opening-Hook Patterns", ""])
    psummary = report.get("pattern_summary") or {}
    if not psummary:
        lines.append("- `not measured` (0 outliers matched threshold)")
    else:
        for pat, cnt in psummary.items():
            lines.append(f"- `{pat}`: **{cnt}** outlier(s)")
    lines.append("")

    lines.extend([
        "## Channel Baselines (`Latest` Cohort Medians)",
        "",
        "| Channel | Niche | Status | Window Span | Mature Videos | Immature | Channel Median | Shorts Median | VOD Median | Outliers |",
        "|---|---|---|---|---:|---:|---:|---:|---:|---:|",
    ])
    for ch in report.get("channels") or []:
        cm = f"{ch['recent_median_views']:,.0f}" if ch["recent_median_views"] is not None else "not measured"
        sm = f"{ch['shorts_median_views']:,.0f}" if ch["shorts_median_views"] is not None else "not measured"
        vm = f"{ch['vod_median_views']:,.0f}" if ch["vod_median_views"] is not None else "not measured"
        safe_ch = _md_cell(ch["title"])
        earliest = ch.get("earliest_scanned_date") or "—"
        span = f"partial (>={earliest})" if ch.get("truncated") else f"full (>={earliest})"
        lines.append(
            f"| {safe_ch} (`{ch['lang']}`) | `{ch['niche']}` | `{ch['status']}` | {span} | "
            f"{ch['mature_videos_in_window']} | {ch['immature_excluded']} | {cm} | {sm} | {vm} | {ch['outliers_count']} |"
        )
    lines.append("")

    lines.extend(["## Next-Batch Al-Morabbi Content Briefs (Paper-Cut / Face-Free / `?ref=`)", ""])
    briefs = report.get("recommended_briefs") or []
    if not briefs:
        lines.append("- None generated (0 outliers matched threshold).")
    for b in briefs:
        lines.extend([
            f"### `{b['slug']}` (`{b['niche']}` / `{b['content_type']}` / `{b['hook_window']}`)",
            f"- **Title:** {b['title']}",
            f"- **Opening Hook ({b['hook_window']}):** {b['opening_hook']}",
            f"- **Visuals:** {b['visual_direction']}",
            f"- **Tracked Link:** {b['tracked_url']}",
            "",
        ])
    return "\n".join(lines)


def _atomic_write_text(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(text, encoding="utf-8")
    os.replace(tmp, path)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Al-Morabbi YouTube Recent Outliers Scout")
    parser.add_argument("--watchlist", type=Path, default=DEFAULT_WATCHLIST_PATH)
    parser.add_argument("--window-days", type=int, default=DEFAULT_WINDOW_DAYS)
    parser.add_argument("--min-multiplier", type=float, default=DEFAULT_MIN_MULTIPLIER)
    parser.add_argument("--min-views", type=int, default=DEFAULT_MIN_VIEWS)
    parser.add_argument("--min-age-hours", type=float, default=DEFAULT_MIN_AGE_HOURS)
    parser.add_argument("--min-channel-videos", type=int, default=DEFAULT_MIN_CHANNEL_VIDEOS)
    parser.add_argument("--max-pages", type=int, default=DEFAULT_MAX_PAGES)
    parser.add_argument("--ref-code", default=DEFAULT_REF_CODE)
    parser.add_argument("--token-path", type=Path, default=None)
    parser.add_argument("--api-key", default=None)
    parser.add_argument("--out-json", type=Path, default=DEFAULT_OUT_JSON)
    parser.add_argument("--out-md", type=Path, default=DEFAULT_OUT_MD)
    parser.add_argument("--fixture-json", type=Path, default=None, help="Offline fixture JSON instead of YouTube API")
    parser.add_argument("--allow-quota-stop", action="store_true")
    args = parser.parse_args(argv)

    fixture = (
        json.loads(args.fixture_json.read_text(encoding="utf-8"))
        if args.fixture_json
        else None
    )
    report = run_scan(
        watchlist_path=args.watchlist,
        fixture_data=fixture,
        api_key=args.api_key,
        token_path=args.token_path,
        window_days=args.window_days,
        min_multiplier=args.min_multiplier,
        min_views=args.min_views,
        min_age_hours=args.min_age_hours,
        min_channel_videos=args.min_channel_videos,
        max_pages=args.max_pages,
        ref_code=args.ref_code,
        allow_quota_stop=args.allow_quota_stop,
    )
    md = render_markdown_report(report)
    _atomic_write_text(args.out_json, json.dumps(report, ensure_ascii=False, indent=2))
    _atomic_write_text(args.out_md, md)
    print(
        f"Outliers scan ({report['auth_mode']}): "
        f"{report['channels_ok']}/{report['channels_total']} channels ok, "
        f"{report['mature_videos_scanned']} mature videos, "
        f"{report['outliers_found']} outliers -> {args.out_md}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
