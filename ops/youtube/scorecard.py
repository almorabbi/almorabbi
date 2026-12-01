#!/usr/bin/env python3
"""YouTube Shorts/VOD + /go attribution scorecard for Al-Morabbi."""
from __future__ import annotations

import argparse
from datetime import datetime, timedelta, timezone
import json
from pathlib import Path
import sys
from typing import Any

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from ops.youtube import almorabbi_yt_publish as pub

MIN_AGE_HOURS = 48.0
DEFAULT_SCORECARD_PATH = ROOT / "ops" / "youtube" / "state" / "SCORECARD.md"


def age_hours(published_iso: str | None, *, now_utc: datetime | None = None) -> float | None:
    if not published_iso:
        return None
    now = now_utc or datetime.now(timezone.utc)
    dt = datetime.fromisoformat(str(published_iso).replace("Z", "+00:00")).astimezone(timezone.utc)
    return max(0.0, (now - dt).total_seconds() / 3600.0)


def compute_video_kpis(
    row: dict[str, Any],
    *,
    now_utc: datetime | None = None,
) -> dict[str, Any]:
    """Compute empirically tracked YouTube KPIs without fabricating missing values as 0."""
    views = row.get("views")
    engaged = row.get("engaged_views")
    avd_sec = row.get("avd_sec")
    subs = row.get("subs_gained")
    comments = row.get("comments")
    day1_views = row.get("day1_views")
    published = row.get("publish_at") or row.get("published_at") or row.get("uploaded_at")
    hrs = age_hours(published, now_utc=now_utc)

    engaged_ratio = (
        round(float(engaged) / float(views), 4)
        if views and engaged is not None and views > 0
        else None
    )
    subs_per_1k = (
        round(float(subs) / float(views) * 1000.0, 2)
        if views and subs is not None and views > 0
        else None
    )
    comments_per_1k = (
        round(float(comments) / float(views) * 1000.0, 2)
        if views and comments is not None and views > 0
        else None
    )
    mature = hrs is not None and hrs >= MIN_AGE_HOURS and row.get("privacy_status") == "public"

    return {
        "slug": row.get("slug"),
        "video_id": row.get("video_id"),
        "content_type": row.get("content_type", "short"),
        "video_ref": row.get("video_ref", ""),
        "desc_ref": row.get("desc_ref", ""),
        "views": views,
        "engaged_views": engaged,
        "engaged_ratio": engaged_ratio,
        "avd_sec": round(float(avd_sec), 1) if avd_sec is not None else None,
        "day1_views": day1_views,
        "subs_per_1k": subs_per_1k,
        "comments_per_1k": comments_per_1k,
        "age_hours": round(hrs, 1) if hrs is not None else None,
        "mature": mature,
    }


def fetch_analytics_rows(
    yt: Any,
    yta: Any,
    ledger: dict[str, Any],
    *,
    now_utc: datetime | None = None,
) -> list[dict[str, Any]]:
    """Query YouTube Data API v3 + Analytics API v2 per video without mixing cohorts."""
    now = now_utc or datetime.now(timezone.utc)
    uploads = ledger.get("uploads") or {}
    vid_to_slug = {r["video_id"]: slug for slug, r in uploads.items() if r.get("video_id")}
    if not vid_to_slug:
        return []

    v_ids = list(vid_to_slug.keys())
    v_meta: dict[str, dict[str, Any]] = {}
    for start in range(0, len(v_ids), 50):
        resp = yt.videos().list(part="snippet,status,statistics", id=",".join(v_ids[start : start + 50])).execute()
        for item in resp.get("items") or []:
            v_meta[item["id"]] = item

    start_date = (now - timedelta(days=90)).strftime("%Y-%m-%d")
    end_date = now.strftime("%Y-%m-%d")

    analytics_by_vid: dict[str, dict[str, Any]] = {}
    for cohort_filter in ("creatorContentType==SHORTS", "creatorContentType==VIDEO_ON_DEMAND"):
        try:
            ares = yta.reports().query(
                ids="channel==MINE",
                startDate=start_date,
                endDate=end_date,
                metrics="views,engagedViews,averageViewDuration,subscribersGained,comments",
                dimensions="video",
                filters=cohort_filter,
                maxResults=200,
                sort="-views",
            ).execute()
            headers = [h["name"] for h in (ares.get("columnHeaders") or [])]
            for r in ares.get("rows") or []:
                rec = dict(zip(headers, r))
                analytics_by_vid[str(rec["video"])] = rec
        except Exception:
            # Retry without engagedViews if an older video/cohort omits the Shorts metric.
            ares = yta.reports().query(
                ids="channel==MINE",
                startDate=start_date,
                endDate=end_date,
                metrics="views,averageViewDuration,subscribersGained,comments",
                dimensions="video",
                filters=cohort_filter,
                maxResults=200,
                sort="-views",
            ).execute()
            headers = [h["name"] for h in (ares.get("columnHeaders") or [])]
            for r in ares.get("rows") or []:
                rec = dict(zip(headers, r))
                analytics_by_vid[str(rec["video"])] = rec

    rows: list[dict[str, Any]] = []
    for vid, slug in vid_to_slug.items():
        lrow = uploads[slug]
        vm = v_meta.get(vid, {})
        st = vm.get("status") or {}
        sn = vm.get("snippet") or {}
        stats = vm.get("statistics") or {}
        an = analytics_by_vid.get(vid, {})
        pub_at = st.get("publishAt") or sn.get("publishedAt") or lrow.get("publish_at") or lrow.get("uploaded_at")

        day1_views = None
        if pub_at and str(st.get("privacyStatus", "")).lower() == "public":
            pub_day = datetime.fromisoformat(str(pub_at).replace("Z", "+00:00")).astimezone(timezone.utc).date()
            d1_start = pub_day.strftime("%Y-%m-%d")
            d1_end = (pub_day + timedelta(days=1)).strftime("%Y-%m-%d")
            try:
                d1 = yta.reports().query(
                    ids="channel==MINE",
                    startDate=d1_start,
                    endDate=d1_end,
                    metrics="views",
                    filters=f"video=={vid}",
                ).execute()
                if d1.get("rows"):
                    day1_views = int(d1["rows"][0][0])
            except Exception:
                day1_views = None

        views_val = an.get("views")
        if views_val is None and "viewCount" in stats:
            views_val = int(stats["viewCount"])
        comments_val = an.get("comments")
        if comments_val is None and "commentCount" in stats:
            comments_val = int(stats["commentCount"])

        rows.append(
            {
                "slug": slug,
                "video_id": vid,
                "content_type": lrow.get("content_type", "short"),
                "video_ref": lrow.get("video_ref", ""),
                "desc_ref": lrow.get("desc_ref", ""),
                "privacy_status": st.get("privacyStatus") or lrow.get("privacy_status"),
                "publish_at": pub_at,
                "views": int(views_val) if views_val is not None else None,
                "engaged_views": int(an["engagedViews"]) if "engagedViews" in an else None,
                "avd_sec": float(an["averageViewDuration"]) if "averageViewDuration" in an else None,
                "subs_gained": int(an["subscribersGained"]) if "subscribersGained" in an else None,
                "comments": int(comments_val) if comments_val is not None else None,
                "day1_views": day1_views,
            }
        )
    return rows


def _fmt(val: Any, suffix: str = "") -> str:
    if val is None:
        return "not measured"
    return f"{val}{suffix}"


def render_scorecard_markdown(
    kpis: list[dict[str, Any]],
    *,
    go_clicks: dict[str, int] | None = None,
    now_utc: datetime | None = None,
) -> str:
    now = (now_utc or datetime.now(timezone.utc)).strftime("%Y-%m-%d %H:%M UTC")
    shorts = [k for k in kpis if k["content_type"] == "short"]
    vods = [k for k in kpis if k["content_type"] == "vod"]
    lines = [
        "# Al-Morabbi YouTube Launch Scorecard",
        "",
        f"Generated: `{now}` | Maturation gate: `{int(MIN_AGE_HOURS)}h` (`not measured` never coerced to `0`).",
        "",
    ]

    for title, cohort in (("## Shorts Cohort (`creatorContentType==SHORTS`)", shorts), ("## 16:9 VOD Cohort (`creatorContentType==VIDEO_ON_DEMAND`)", vods)):
        lines.extend([
            title,
            "",
            "| Slug | Video ID | Status | Views | Engaged/Views | AVD (s) | Day-1 | Subs/1kV | Comments/1kV |",
            "|---|---|---|---:|---:|---:|---:|---:|---:|",
        ])
        if not cohort:
            lines.append("| (none yet) | — | pending | not measured | not measured | not measured | not measured | not measured | not measured |")
        for k in cohort:
            state = "mature (>=48h)" if k["mature"] else f"immature ({_fmt(k['age_hours'], 'h')})"
            er = f"{k['engaged_ratio']:.1%}" if k["engaged_ratio"] is not None else "not measured"
            lines.append(
                f"| `{k['slug']}` | `{k['video_id']}` | {state} | "
                f"{_fmt(k['views'])} | {er} | {_fmt(k['avd_sec'])} | "
                f"{_fmt(k['day1_views'])} | {_fmt(k['subs_per_1k'])} | {_fmt(k['comments_per_1k'])} |"
            )
        lines.append("")

    lines.append("## `/go` Referral Attribution (`campaign_report` snapshot)")
    lines.append("")
    if go_clicks:
        for code in sorted(go_clicks):
            lines.append(f"- `{code}`: {go_clicks[code]} clicks")
    else:
        lines.append("- `/go` clicks snapshot: `not measured` (run live `campaign_report.py` on VPS)")
    lines.append("")
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Render Al-Morabbi YouTube Scorecard")
    parser.add_argument("--ledger-path", type=Path, default=None)
    parser.add_argument("--token-path", type=Path, default=None)
    parser.add_argument("--expected-channel-id", default=None)
    parser.add_argument("--out", type=Path, default=DEFAULT_SCORECARD_PATH)
    parser.add_argument("--go-json", type=Path, default=None, help="Optional JSON mapping {ref_code: clicks}")
    parser.add_argument("--dry-run", action="store_true", help="Compute scorecard from ledger/fixtures without network")
    args = parser.parse_args(argv)

    paths = pub.resolve_paths(token_path=args.token_path, ledger_path=args.ledger_path)
    ledger = pub.load_ledger(paths["ledger_path"])
    go_clicks = json.loads(args.go_json.read_text(encoding="utf-8")) if args.go_json and args.go_json.is_file() else None

    if args.dry_run:
        rows = [
            {"slug": slug, **row}
            for slug, row in (ledger.get("uploads") or {}).items()
            if row.get("video_id")
        ]
    else:
        creds = pub.load_credentials(token_path=paths["token_path"], allow_missing=False)
        yt, yta = pub.build_youtube_services(creds)
        pub.assert_right_channel(yt, args.expected_channel_id, require_expected=True)
        rows = fetch_analytics_rows(yt, yta, ledger)

    kpis = [compute_video_kpis(r) for r in rows]
    md = render_scorecard_markdown(kpis, go_clicks=go_clicks)
    if args.dry_run:
        print(md)
        return 0
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(md, encoding="utf-8")
    print(f"Wrote scorecard: {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
