#!/usr/bin/env python3
"""Isolated YouTube Data API v3 publisher for Al-Morabbi.

Enforces strict GCP OAuth client/token isolation, channel identity guard,
1 Short per UTC day inside the 12:30-14:30 Africa/Cairo window, clean-video
and metadata gates, idempotent ledger writes, post-upload verification, and
interactive SV02 comment posting once videos become public.
"""
from __future__ import annotations

import argparse
from datetime import datetime, timedelta, timezone
import json
import os
import pickle
import sys
import time
from pathlib import Path
from typing import Any
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from ops.tools import buffer_guard
from ops.youtube import catalog

CAIRO_TZ = ZoneInfo("Africa/Cairo")
SCOPES = (
    "https://www.googleapis.com/auth/youtube.upload",
    "https://www.googleapis.com/auth/youtube",
    "https://www.googleapis.com/auth/youtube.force-ssl",
    "https://www.googleapis.com/auth/yt-analytics.readonly",
)

DEFAULT_CLIENT_SECRETS = ROOT / ".secrets" / "almorabbi_client_secrets.json"
DEFAULT_TOKEN_PATH = ROOT / ".secrets" / "almorabbi_yt_token.pickle"
DEFAULT_LEDGER_PATH = ROOT / "ops" / "youtube" / "state" / "yt_ledger.json"

QUOTA_REASONS = frozenset({"quotaExceeded", "uploadLimitExceeded", "dailyLimitExceeded"})


def _load_dotenv_if_present(env_file: Path | None = None) -> None:
    override = str(env_file or os.environ.get("ALMORABBI_ENV_FILE", "")).strip()
    path = Path(override).expanduser() if override else (ROOT / ".env")
    if not path.is_file():
        return
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        os.environ.setdefault(k.strip(), v.strip().strip('"').strip("'"))


def resolve_paths(
    *,
    client_secrets: Path | None = None,
    token_path: Path | None = None,
    ledger_path: Path | None = None,
    media_root: Path | None = None,
) -> dict[str, Path]:
    cs = client_secrets or Path(os.environ.get("ALMORABBI_YT_CLIENT_SECRETS") or DEFAULT_CLIENT_SECRETS)
    tp = token_path or Path(os.environ.get("ALMORABBI_YT_TOKEN") or DEFAULT_TOKEN_PATH)
    lp = ledger_path or Path(os.environ.get("ALMORABBI_YT_LEDGER") or DEFAULT_LEDGER_PATH)
    mr = media_root or Path(os.environ.get("ALMORABBI_MEDIA_ROOT") or (ROOT / "scratch"))
    return {
        "client_secrets": cs.expanduser(),
        "token_path": tp.expanduser(),
        "ledger_path": lp.expanduser(),
        "media_root": mr.expanduser(),
    }


def load_ledger(path: Path) -> dict[str, Any]:
    if not path.is_file():
        return {"channel_id": "", "uploads": {}}
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict) or not isinstance(data.get("uploads", {}), dict):
        raise ValueError(f"Corrupt ledger structure in {path}")
    data.setdefault("channel_id", "")
    data.setdefault("uploads", {})
    return data


def save_ledger(path: Path, ledger: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(ledger, ensure_ascii=False, indent=2), encoding="utf-8")
    os.replace(tmp, path)


def _atomic_write_token(token_path: Path, creds: Any) -> None:
    token_path.parent.mkdir(parents=True, exist_ok=True)
    tmp = token_path.with_suffix(".tmp")
    with tmp.open("wb") as f:
        pickle.dump(creds, f)
    os.chmod(tmp, 0o600)
    os.replace(tmp, token_path)
    os.chmod(token_path, 0o600)


def load_credentials(*, token_path: Path, allow_missing: bool = False) -> Any:
    if not token_path.is_file():
        if allow_missing:
            return None
        raise FileNotFoundError(
            f"Isolated YouTube token missing at {token_path}. Run --auth first with almorabbi.app@gmail.com."
        )
    with token_path.open("rb") as f:
        creds = pickle.load(f)
    if getattr(creds, "expired", False) and getattr(creds, "refresh_token", None):
        from google.auth.transport.requests import Request

        creds.refresh(Request())
        _atomic_write_token(token_path, creds)
    return creds


def build_youtube_services(creds: Any) -> tuple[Any, Any]:
    from googleapiclient.discovery import build

    yt = build("youtube", "v3", credentials=creds, cache_discovery=False)
    yta = build("youtubeAnalytics", "v2", credentials=creds, cache_discovery=False)
    return yt, yta


def assert_right_channel(
    yt: Any,
    expected_channel_id: str | None,
    *,
    require_expected: bool = True,
) -> tuple[str, str]:
    """Fail closed unless the OAuth token owns the exact allowlisted Al-Morabbi channel."""
    resp = yt.channels().list(part="id,snippet", mine=True).execute()
    items = resp.get("items") or []
    if not items:
        raise PermissionError("OAuth token returned zero YouTube channels (no channel attached to account).")
    ch = items[0]
    actual_id = str(ch.get("id") or "").strip()
    title = str((ch.get("snippet") or {}).get("title") or "").strip()
    if not buffer_guard.is_brand_channel_name(title):
        raise PermissionError(
            f"Refusing OAuth channel id={actual_id!r} title={title!r}: fails Al-Morabbi brand check"
        )
    exp = (expected_channel_id or os.environ.get("ALMORABBI_YT_CHANNEL_ID", "")).strip()
    if require_expected and not exp:
        raise PermissionError(
            f"ALMORABBI_YT_CHANNEL_ID / --expected-channel-id not set. Authenticated channel is {actual_id!r} ({title})."
        )
    if exp and actual_id != exp:
        raise PermissionError(
            f"Channel mismatch: authenticated={actual_id!r} ({title}), expected={exp!r}"
        )
    return actual_id, title


def run_oauth_flow(
    *,
    client_secrets: Path,
    token_path: Path,
    expected_channel_id: str | None = None,
) -> tuple[str, str]:
    if not client_secrets.is_file():
        raise FileNotFoundError(
            f"Isolated GCP OAuth file missing at {client_secrets}. "
            "Never reuse another project's client_secrets.json; create an OAuth Desktop client "
            "under almorabbi.app@gmail.com's own GCP project and save it there."
        )
    from google_auth_oauthlib.flow import InstalledAppFlow

    flow = InstalledAppFlow.from_client_secrets_file(str(client_secrets), list(SCOPES))
    creds = flow.run_local_server(port=0, open_browser=False, prompt="consent")
    yt, _ = build_youtube_services(creds)
    ch_id, ch_title = assert_right_channel(yt, expected_channel_id, require_expected=False)
    _atomic_write_token(token_path, creds)
    return ch_id, ch_title


def occupied_short_utc_dates(ledger: dict[str, Any]) -> set[str]:
    dates: set[str] = set()
    for row in (ledger.get("uploads") or {}).values():
        if row.get("content_type") != "short":
            continue
        ts = row.get("publish_at") or row.get("uploaded_at")
        if not ts:
            continue
        dt = datetime.fromisoformat(str(ts).replace("Z", "+00:00")).astimezone(timezone.utc)
        dates.add(dt.date().isoformat())
    return dates


def occupied_vod_utc_dates(ledger: dict[str, Any]) -> set[str]:
    dates: set[str] = set()
    for row in (ledger.get("uploads") or {}).values():
        if row.get("content_type") != "vod":
            continue
        ts = row.get("publish_at") or row.get("uploaded_at")
        if not ts:
            continue
        dt = datetime.fromisoformat(str(ts).replace("Z", "+00:00")).astimezone(timezone.utc)
        dates.add(dt.date().isoformat())
    return dates


def next_short_slot(
    now_utc: datetime,
    taken_utc_dates: set[str],
    *,
    cairo_hour: int = 13,
    cairo_minute: int = 0,
) -> datetime:
    """Return the next UTC slot inside [12:30, 14:30] Africa/Cairo on a free UTC calendar day."""
    assert 12 <= cairo_hour <= 14
    if cairo_hour == 12:
        assert cairo_minute >= 30
    if cairo_hour == 14:
        assert cairo_minute <= 30

    now_cairo = now_utc.astimezone(CAIRO_TZ)
    day_offset = 0
    while day_offset < 180:
        d = (now_cairo + timedelta(days=day_offset)).date()
        cand_cairo = datetime(d.year, d.month, d.day, cairo_hour, cairo_minute, tzinfo=CAIRO_TZ)
        cand_utc = cand_cairo.astimezone(timezone.utc)
        utc_day = cand_utc.date().isoformat()
        # Require >= 20 min buffer for scheduled YouTube publishAt.
        if cand_utc >= now_utc.astimezone(timezone.utc) + timedelta(minutes=20) and utc_day not in taken_utc_dates:
            taken_utc_dates.add(utc_day)
            return cand_utc
        day_offset += 1
    raise RuntimeError("No free Short publish slot found within 180 days")


def next_vod_slot(
    now_utc: datetime,
    taken_vod_utc_dates: set[str],
    *,
    min_lead_days: int = 1,
    cairo_hour: int = 15,
    cairo_minute: int = 0,
) -> datetime:
    """Schedule 16:9 VOD independently of the daily Short slot."""
    now_cairo = now_utc.astimezone(CAIRO_TZ)
    day_offset = max(0, min_lead_days)
    while day_offset < 180:
        d = (now_cairo + timedelta(days=day_offset)).date()
        cand_cairo = datetime(d.year, d.month, d.day, cairo_hour, cairo_minute, tzinfo=CAIRO_TZ)
        cand_utc = cand_cairo.astimezone(timezone.utc)
        utc_day = cand_utc.date().isoformat()
        if cand_utc >= now_utc.astimezone(timezone.utc) + timedelta(minutes=20) and utc_day not in taken_vod_utc_dates:
            # Leave at least 2 days spacing between consecutive VODs.
            taken_vod_utc_dates.add(utc_day)
            taken_vod_utc_dates.add((cand_utc.date() + timedelta(days=1)).isoformat())
            return cand_utc
        day_offset += 1
    raise RuntimeError("No free VOD publish slot found within 180 days")


def _extract_http_error_reason(exc: Exception) -> str:
    content = getattr(exc, "content", b"")
    if isinstance(content, bytes):
        content = content.decode("utf-8", errors="ignore")
    try:
        data = json.loads(content or "{}")
        errs = (data.get("error") or {}).get("errors") or []
        if errs:
            return str(errs[0].get("reason") or "")
    except Exception:
        pass
    return ""


def build_insert_body(
    item: catalog.VideoAsset,
    *,
    publish_at_utc: datetime | None,
    api_base_url: str = catalog.BASE_GO_URL,
    immediate_public: bool = False,
) -> dict[str, Any]:
    """Construct verified YouTube videos.insert payload with synthetic-media declaration."""
    status: dict[str, Any] = {
        "selfDeclaredMadeForKids": False,
        "containsSyntheticMedia": item.contains_synthetic_media,
    }
    if immediate_public:
        status["privacyStatus"] = "public"
    else:
        if publish_at_utc is None:
            raise ValueError("publish_at_utc is required when immediate_public is False")
        status["privacyStatus"] = "private"
        status["publishAt"] = publish_at_utc.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    return {
        "snippet": {
            "title": item.title.strip(),
            "description": item.build_description(api_base_url),
            "tags": list(item.tags),
            "categoryId": item.category_id,
            "defaultLanguage": item.lang,
            "defaultAudioLanguage": item.lang,
        },
        "status": status,
    }


def upload_video(
    yt: Any,
    item: catalog.VideoAsset,
    *,
    media_path: Path,
    publish_at_utc: datetime | None,
    immediate_public: bool = False,
    num_retries: int = 4,
    verify_video_qc: bool = False,
) -> str:
    if catalog.is_item_held(item):
        raise PermissionError(
            f"Refusing to upload held catalog item {item.slug} ({item.video_ref}): {item.hold_reason or 'held'}"
        )

    if verify_video_qc:
        from ops.youtube import video_qc_gate

        video_qc_gate.enforce_video_qc(media_path, channel="almorabbi", extra_context=item.title)

    from googleapiclient.http import MediaFileUpload

    body = build_insert_body(
        item,
        publish_at_utc=publish_at_utc,
        immediate_public=immediate_public,
    )
    media = MediaFileUpload(str(media_path), chunksize=8 * 1024 * 1024, resumable=True)
    request = yt.videos().insert(
        part="snippet,status",
        body=body,
        media_body=media,
    )
    response = None
    while response is None:
        _status, response = request.next_chunk(num_retries=num_retries)
    video_id = str((response or {}).get("id") or "").strip()
    if not video_id:
        raise RuntimeError(f"YouTube upload returned no video id for {item.slug}: {response}")
    return video_id


def verify_uploaded_video(yt: Any, video_id: str) -> dict[str, Any]:
    resp = yt.videos().list(part="status,contentDetails,snippet", id=video_id).execute()
    items = resp.get("items") or []
    if not items:
        raise RuntimeError(f"Post-upload verification failed: {video_id} not returned by videos().list")
    v = items[0]
    status = v.get("status") or {}
    cd = v.get("contentDetails") or {}
    return {
        "upload_status": status.get("uploadStatus"),
        "privacy_status": status.get("privacyStatus"),
        "publish_at": status.get("publishAt"),
        "contains_synthetic_media": status.get("containsSyntheticMedia"),
        "duration_iso": cd.get("duration"),
        "verified_at": datetime.now(timezone.utc).isoformat(),
    }


def post_comment_if_public(
    yt: Any,
    *,
    video_id: str,
    comment_text: str,
) -> tuple[bool, str | None, str]:
    """Post SV02 interactive comment once video privacyStatus is public."""
    resp = yt.videos().list(part="status", id=video_id).execute()
    items = resp.get("items") or []
    if not items:
        return False, None, "missing_video"
    privacy = str((items[0].get("status") or {}).get("privacyStatus") or "").lower()
    if privacy != "public":
        return False, None, f"not_public:{privacy}"
    res = yt.commentThreads().insert(
        part="snippet",
        body={
            "snippet": {
                "videoId": video_id,
                "topLevelComment": {"snippet": {"textOriginal": comment_text}},
            }
        },
    ).execute()
    cid = str(res.get("id") or "").strip()
    if not cid:
        return False, None, "no_comment_id"
    return True, cid, "posted"


def validate_catalog_and_plan(
    *,
    media_root: Path,
    ledger: dict[str, Any],
    now_utc: datetime | None = None,
    require_all_files: bool = False,
) -> tuple[list[dict[str, Any]], list[str]]:
    """Validate all ready clean catalog entries and compute Cairo/UTC slots."""
    now = now_utc or datetime.now(timezone.utc)
    items = catalog.build_video_catalog(include_held=False)
    short_dates = occupied_short_utc_dates(ledger)
    vod_dates = occupied_vod_utc_dates(ledger)
    uploads = ledger.get("uploads") or {}

    errors: list[str] = []
    ready_items: list[catalog.VideoAsset] = []
    planned: list[dict[str, Any]] = []

    for item in sorted(items, key=lambda x: (0 if x.content_type == "short" else 1, x.priority)):
        meta_errs = catalog.validate_metadata(item)
        errors.extend(meta_errs)
        media_path = item.resolve_path(media_root)
        if not media_path.is_file() and not require_all_files:
            continue
        file_errs, specs = catalog.validate_video_file(item, media_root)
        errors.extend(file_errs)
        if file_errs or meta_errs:
            continue
        ready_items.append(item)

        existing = uploads.get(item.slug)
        if existing and existing.get("video_id"):
            slot_utc_str = existing.get("publish_at") or existing.get("uploaded_at")
            slot_cairo_str = (
                datetime.fromisoformat(str(slot_utc_str).replace("Z", "+00:00"))
                .astimezone(CAIRO_TZ)
                .strftime("%Y-%m-%d %H:%M %Z")
                if slot_utc_str
                else "already_uploaded"
            )
            status = f"UPLOADED:{existing['video_id']}"
        else:
            slot_utc = (
                next_short_slot(now, short_dates)
                if item.content_type == "short"
                else next_vod_slot(now, vod_dates)
            )
            slot_utc_str = slot_utc.strftime("%Y-%m-%dT%H:%M:%SZ")
            slot_cairo_str = slot_utc.astimezone(CAIRO_TZ).strftime("%Y-%m-%d %H:%M %Z")
            status = "PENDING"

        planned.append(
            {
                "item": item,
                "path": media_path,
                "specs": specs,
                "status": status,
                "slot_utc": slot_utc_str,
                "slot_cairo": slot_cairo_str,
            }
        )

    errors.extend(catalog.check_unique_clip_groups(ready_items))
    return planned, errors


def run_sync_comments(
    yt: Any,
    ledger: dict[str, Any],
    ledger_path: Path,
    *,
    items_by_slug: dict[str, catalog.VideoAsset],
) -> int:
    posted = 0
    for slug, row in list((ledger.get("uploads") or {}).items()):
        if row.get("comment_posted") or not row.get("video_id"):
            continue
        item = items_by_slug.get(slug)
        if item is None:
            continue
        ok, cid, reason = post_comment_if_public(
            yt,
            video_id=row["video_id"],
            comment_text=item.build_pinned_comment(),
        )
        if ok:
            row["comment_posted"] = True
            row["comment_id"] = cid
            row["comment_posted_at"] = datetime.now(timezone.utc).isoformat()
            save_ledger(ledger_path, ledger)
            posted += 1
            print(f"OK comment posted for {slug} ({row['video_id']}): {cid}")
        else:
            print(f"SKIP comment for {slug} ({row['video_id']}): {reason}")
    return posted


def cmd_plan(args: argparse.Namespace) -> int:
    paths = resolve_paths(
        client_secrets=args.client_secrets,
        token_path=args.token_path,
        ledger_path=args.ledger_path,
        media_root=args.media_root,
    )
    ledger = load_ledger(paths["ledger_path"])
    planned, errors = validate_catalog_and_plan(
        media_root=paths["media_root"],
        ledger=ledger,
        require_all_files=args.require_all,
    )
    shorts = [p for p in planned if p["item"].content_type == "short"]
    vods = [p for p in planned if p["item"].content_type == "vod"]
    print(f"Plan ready: {len(shorts)} Shorts (1/UTC day, 13:00 Africa/Cairo) + {len(vods)} VODs (16:9)")
    held = [i for i in catalog.build_video_catalog(include_held=True) if catalog.is_item_held(i)]
    if held:
        refs = ", ".join(i.video_ref for i in held)
        print(f"Held (deferred until Play release): {len(held)} items ({refs})")
    print(f"Secrets present: {paths['client_secrets'].is_file()} ({paths['client_secrets']})")
    print(f"Token present: {paths['token_path'].is_file()} ({paths['token_path']})")
    for idx, p in enumerate(planned, 1):
        it = p["item"]
        dur = p["specs"].get("duration", 0.0)
        print(
            f"{idx:02d}. [{it.content_type.upper():5s}] [{it.lang}] {it.slug:32s} "
            f"{dur:6.1f}s ref={it.video_ref}/{it.desc_ref} -> {p['slot_cairo']} | {p['status']}"
        )
    if errors:
        print("\nVALIDATION ERRORS:")
        for e in errors:
            print(f"  - {e}")
        return 1
    return 0


def cmd_run(args: argparse.Namespace) -> int:
    paths = resolve_paths(
        client_secrets=args.client_secrets,
        token_path=args.token_path,
        ledger_path=args.ledger_path,
        media_root=args.media_root,
    )
    ledger = load_ledger(paths["ledger_path"])
    planned, errors = validate_catalog_and_plan(
        media_root=paths["media_root"],
        ledger=ledger,
        require_all_files=args.require_all,
    )
    if errors:
        for e in errors:
            print(f"ERROR: {e}", file=sys.stderr)
        return 1

    pending = [p for p in planned if p["status"] == "PENDING"]
    if args.only_slugs:
        wanted = {s.strip() for s in args.only_slugs.split(",") if s.strip()}
        pending = [p for p in pending if p["item"].slug in wanted]

    to_upload = pending[: max(0, args.max_uploads)]
    if args.dry_run:
        print(f"[DRY RUN] Eligible pending items: {len(pending)}; would upload up to {len(to_upload)}")
        print(f"[DRY RUN] Client secrets exists: {paths['client_secrets'].is_file()} ({paths['client_secrets']})")
        print(f"[DRY RUN] Token exists: {paths['token_path'].is_file()} ({paths['token_path']})")
        for idx, p in enumerate(to_upload, 1):
            it = p["item"]
            imm = bool(args.first_immediately and idx == 1 and not ledger.get("uploads"))
            pub_dt = None if imm else datetime.fromisoformat(p["slot_utc"].replace("Z", "+00:00"))
            body = build_insert_body(it, publish_at_utc=pub_dt, immediate_public=imm)
            print(
                f"  -> {it.slug}: {p['path'].name} ({p['specs'].get('duration', 0):.1f}s) "
                f"slot={p['slot_cairo']} privacy={body['status']['privacyStatus']} "
                f"synthetic={body['status']['containsSyntheticMedia']}"
            )
            print(f"     title: {body['snippet']['title']}")
            print(f"     go_url: {it.tracked_url()}")
        return 0

    creds = load_credentials(token_path=paths["token_path"], allow_missing=False)
    yt, _ = build_youtube_services(creds)
    ch_id, ch_title = assert_right_channel(yt, args.expected_channel_id, require_expected=True)
    ledger["channel_id"] = ch_id
    save_ledger(paths["ledger_path"], ledger)
    print(f"Authenticated YouTube channel: {ch_title} ({ch_id})")

    items_by_slug = {it.slug: it for it in catalog.build_video_catalog(include_held=True)}
    uploaded_now = 0
    for idx, p in enumerate(to_upload, 1):
        it: catalog.VideoAsset = p["item"]
        imm = bool(args.first_immediately and idx == 1 and not ledger.get("uploads"))
        pub_dt = None if imm else datetime.fromisoformat(p["slot_utc"].replace("Z", "+00:00"))
        try:
            vid = upload_video(
                yt,
                it,
                media_path=p["path"],
                publish_at_utc=pub_dt,
                immediate_public=imm,
                num_retries=4,
                verify_video_qc=not getattr(args, "skip_video_qc", False),
            )
            # Ledger BEFORE verification / comment posting.
            ledger["uploads"][it.slug] = {
                "video_id": vid,
                "content_type": it.content_type,
                "category": it.category,
                "lang": it.lang,
                "video_ref": it.video_ref,
                "desc_ref": it.desc_ref,
                "publish_at": None if imm else pub_dt.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                "uploaded_at": datetime.now(timezone.utc).isoformat(),
                "sha256": p["specs"].get("sha256"),
                "comment_posted": False,
            }
            save_ledger(paths["ledger_path"], ledger)
            vmeta = verify_uploaded_video(yt, vid)
            ledger["uploads"][it.slug].update(vmeta)
            save_ledger(paths["ledger_path"], ledger)
            print(f"UPLOADED {it.slug} -> https://youtu.be/{vid} ({vmeta['privacy_status']} {vmeta['publish_at'] or 'public'})")
            uploaded_now += 1
        except Exception as exc:
            reason = _extract_http_error_reason(exc)
            if args.allow_quota_stop and reason in QUOTA_REASONS:
                print(f"QUOTA STOP ({reason}) after {uploaded_now} uploads.", file=sys.stderr)
                break
            raise

    run_sync_comments(yt, ledger, paths["ledger_path"], items_by_slug=items_by_slug)
    return 0


def cmd_auth(args: argparse.Namespace) -> int:
    paths = resolve_paths(
        client_secrets=args.client_secrets,
        token_path=args.token_path,
        ledger_path=args.ledger_path,
        media_root=args.media_root,
    )
    ch_id, ch_title = run_oauth_flow(
        client_secrets=paths["client_secrets"],
        token_path=paths["token_path"],
        expected_channel_id=args.expected_channel_id,
    )
    print(f"Authorized isolated YouTube token saved at {paths['token_path']} (mode 0600)")
    print(f"Channel ID: {ch_id} | Title: {ch_title}")
    return 0


def cmd_comments(args: argparse.Namespace) -> int:
    paths = resolve_paths(
        client_secrets=args.client_secrets,
        token_path=args.token_path,
        ledger_path=args.ledger_path,
        media_root=args.media_root,
    )
    ledger = load_ledger(paths["ledger_path"])
    if args.dry_run:
        pending = [s for s, r in (ledger.get("uploads") or {}).items() if not r.get("comment_posted") and r.get("video_id")]
        print(f"[DRY RUN] Ledger videos awaiting public SV02 comment: {pending}")
        return 0
    creds = load_credentials(token_path=paths["token_path"], allow_missing=False)
    yt, _ = build_youtube_services(creds)
    assert_right_channel(yt, args.expected_channel_id, require_expected=True)
    items_by_slug = {it.slug: it for it in catalog.build_video_catalog(include_held=True)}
    posted = run_sync_comments(yt, ledger, paths["ledger_path"], items_by_slug=items_by_slug)
    print(f"Comments posted: {posted}")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Isolated Al-Morabbi YouTube publisher")
    parser.add_argument("--env-file", type=Path, default=None)
    parser.add_argument("--client-secrets", type=Path, default=None)
    parser.add_argument("--token-path", type=Path, default=None)
    parser.add_argument("--ledger-path", type=Path, default=None)
    parser.add_argument("--media-root", type=Path, default=None)
    parser.add_argument("--expected-channel-id", default=None)

    sub = parser.add_subparsers(dest="cmd", required=True)
    p_plan = sub.add_parser("plan", help="Validate catalog & print Cairo/UTC upload schedule")
    p_plan.add_argument("--require-all", action="store_true")

    p_auth = sub.add_parser("auth", help="Run isolated browserless local OAuth for almorabbi.app@gmail.com")

    p_run = sub.add_parser("run", help="Upload queued Shorts/VODs with strict guards")
    p_run.add_argument("--dry-run", action="store_true")
    p_run.add_argument("--max-uploads", type=int, default=3)
    p_run.add_argument("--allow-quota-stop", action="store_true")
    p_run.add_argument("--first-immediately", action="store_true")
    p_run.add_argument("--only-slugs", default="")
    p_run.add_argument("--require-all", action="store_true")
    p_run.add_argument("--skip-video-qc", action="store_true")

    p_com = sub.add_parser("comments", help="Post interactive SV02 comments on newly public videos")
    p_com.add_argument("--dry-run", action="store_true")

    args = parser.parse_args(argv)
    _load_dotenv_if_present(args.env_file)

    if args.cmd == "plan":
        return cmd_plan(args)
    if args.cmd == "auth":
        return cmd_auth(args)
    if args.cmd == "run":
        return cmd_run(args)
    if args.cmd == "comments":
        return cmd_comments(args)
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
