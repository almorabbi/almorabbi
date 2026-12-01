#!/usr/bin/env python3
"""Publish generated tutor-guardian reels to Buffer (Instagram/TikTok/Facebook).

Flow:
  1. Read reels manifest at docs/marketing/reels_output/manifest.json.
  2. Pick the oldest reel with status != 'posted'.
  3. Parse caption from captions.md by matching the reel filename.
  4. Copy the MP4 to the remote VPS docs/marketing/reels_output/ so it has a public URL.
  5. Schedule the reel via Buffer GraphQL API to all connected channels.
  6. Mark the reel as posted in the local manifest.
"""
import argparse
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Optional

import requests

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from ops.tools import buffer_guard

REELS_DIR = ROOT / "docs" / "marketing" / "reels_output"
CAPTIONS_FILE = REELS_DIR / "captions.md"
MANIFEST_FILE = REELS_DIR / "manifest.json"
REMOTE_HOST = os.environ.get("TUTOR_VPS_HOST", "root@72.62.44.131")
# The public URL is built from this too, so the two can never drift apart and
# hand Buffer a link to a file that was uploaded somewhere else.
REMOTE_REL = "docs/marketing/reels_output"
REMOTE_DIR = f"/root/tutor-guardian/{REMOTE_REL}"
PUBLIC_BASE_URL = os.environ.get("API_BASE_URL", "https://tg-api.alsaba.cloud").strip()


def load_env(env_file: Path | str | None = None) -> dict:
    env = {}
    override = str(env_file or os.environ.get("ALMORABBI_ENV_FILE", "")).strip()
    env_path = Path(override).expanduser() if override else ROOT / ".env"
    if env_path.exists():
        with open(env_path, "r", encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                env[k.strip()] = v.strip().strip('"').strip("'")
    return env


def configure_env(env_file: Path | str | None = None) -> None:
    global _ENV, BUFFER_TOKEN, PUBLIC_BASE_URL
    _ENV = load_env(env_file)
    BUFFER_TOKEN = (_ENV.get("BUFFER_ACCESS_TOKEN") or os.environ.get("BUFFER_ACCESS_TOKEN", "")).strip()
    PUBLIC_BASE_URL = (
        _ENV.get("API_BASE_URL") or os.environ.get("API_BASE_URL", "https://tg-api.alsaba.cloud")
    ).strip()


_ENV: dict = {}
BUFFER_TOKEN = ""
configure_env()


def buffer_headers() -> dict:
    if not BUFFER_TOKEN:
        raise RuntimeError("BUFFER_ACCESS_TOKEN not configured")
    return {"Authorization": f"Bearer {BUFFER_TOKEN}", "Content-Type": "application/json"}


def get_buffer_org_id() -> str:
    url = "https://api.buffer.com"
    org_query = {"query": "query { account { organizations { id } } }"}
    resp = requests.post(url, headers=buffer_headers(), json=org_query, timeout=15)
    resp.raise_for_status()
    orgs = resp.json().get("data", {}).get("account", {}).get("organizations", [])
    if not orgs:
        raise RuntimeError("No Buffer organization found")
    return orgs[0]["id"]


def get_buffer_channels(*, include_disallowed: bool = False) -> list[dict]:
    org_id = get_buffer_org_id()
    url = "https://api.buffer.com"
    channels_query = {
        "query": "query GetChannels($orgId: OrganizationId!) { channels(input: { organizationId: $orgId }) { id service name } }",
        "variables": {"orgId": org_id},
    }
    resp = requests.post(url, headers=buffer_headers(), json=channels_query, timeout=15)
    resp.raise_for_status()
    raw_channels = resp.json().get("data", {}).get("channels", [])
    if include_disallowed:
        return list(raw_channels)
    safe, skipped = buffer_guard.filter_safe_buffer_channels(raw_channels)
    for ch in skipped:
        print(
            f"🛡️ تم استبعاد قناة Buffer غير مصرح بها: id={ch.get('id')} "
            f"service={ch.get('service')}"
        )
    return safe

def parse_captions() -> dict[str, dict]:
    """Return {reel_filename_slug: {title, hook, caption, hashtags}}."""
    if not CAPTIONS_FILE.exists():
        return {}
    text = CAPTIONS_FILE.read_text(encoding="utf-8")
    out = {}
    current = None
    for line in text.splitlines():
        m = re.match(r"^## \d+\) ([^—]+)—(.+)", line.strip())
        if m:
            if current:
                key = re.sub(r"[^\w\-]", "_", current.get("title", "")).strip("_")[:80]
                if key:
                    out[key] = current
            current = {"title": m.group(1).strip(), "hook": m.group(2).strip()}
            continue
        if current is None:
            continue
        if line.startswith("**الهوك:**"):
            current["hook"] = line.replace("**الهوك:**", "").strip()
        elif line.startswith("**الكابشن:**"):
            current["caption"] = ""
        elif line.startswith("**هاشتاجات:**"):
            current["hashtags"] = line.replace("**هاشتاجات:**", "").strip()
        elif "caption" in current and current["caption"] == "" and line and not line.startswith("**"):
            current["caption"] = line.strip()
    if current:
        key = re.sub(r"[^\w\-]", "_", current.get("title", "")).strip("_")[:80]
        if key:
            out[key] = current
    return out

def find_caption_for_reel(filename: str, captions: dict) -> Optional[dict]:
    slug = Path(filename).stem.replace("reel_", "")
    for key, cap in captions.items():
        if key in slug or slug in key:
            return cap
    return None

def build_caption(
    cap: dict,
    *,
    ref_code: str = "SV03",
    api_base_url: str | None = None,
    utm_content: str | None = None,
    lang: str | None = None,
) -> str:
    lines = []
    if "hook" in cap:
        lines.append(cap["hook"])
    if "caption" in cap:
        lines.append(cap["caption"])
    tracked_url = buffer_guard.build_go_url(
        api_base_url or PUBLIC_BASE_URL,
        ref_code,
        utm_content=utm_content,
        lang=lang,
    )
    lines.append(f"حمّل «المربّي الذكي» مجانًا على Google Play 🤍\n👉 {tracked_url}")
    if "hashtags" in cap:
        lines.append(cap["hashtags"])
    return "\n\n".join(lines)


def format_caption_for_channel(
    caption: str,
    channel: dict,
    *,
    slug: str | None = None,
    lang: str | None = None,
    api_base_url: str | None = None,
) -> str:
    """Validate target channel, strip any HTML tags, and inject channel /go link."""
    validated = buffer_guard.validate_buffer_channel(channel)
    ref_code = buffer_guard.channel_ref_code(validated)
    plain = buffer_guard.strip_telegram_html(caption)
    return buffer_guard.rewrite_links_for_channel(
        plain,
        api_base_url=api_base_url or PUBLIC_BASE_URL,
        ref_code=ref_code,
        utm_content=slug,
        lang=lang,
    )


def sync_to_vps(local_path: Path) -> str:
    """Copy local MP4 to remote VPS static dir and return public URL."""
    remote_path = f"{REMOTE_DIR}/{local_path.name}"
    subprocess.run(
        ["scp", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", str(local_path), f"{REMOTE_HOST}:{remote_path}"],
        check=True,
    )
    return f"{PUBLIC_BASE_URL}/{REMOTE_REL}/{local_path.name}"


def publish_to_buffer(
    video_url: str,
    caption: str,
    channels: list[dict],
    dry_run: bool = False,
    *,
    slug: str | None = None,
    lang: str | None = None,
) -> dict[str, str]:
    validated_channels = [buffer_guard.validate_buffer_channel(c) for c in channels]
    if not validated_channels:
        raise ValueError("No allowlisted Buffer channels available to publish to")
    if dry_run:
        results = {}
        for ch in validated_channels:
            ch_caption = format_caption_for_channel(caption, ch, slug=slug, lang=lang)
            ref_code = buffer_guard.channel_ref_code(ch)
            print(
                f"[DRY RUN] {ch['service']} ({ref_code}) {video_url}\n"
                f"{ch_caption[:260]}"
            )
            results[ch["id"]] = "dry-run"
        return results
    url = "https://api.buffer.com"
    mutation = """
    mutation CreatePost($input: CreatePostInput!) {
      createPost(input: $input) {
        ... on PostActionSuccess { post { id status } }
        ... on MutationError { message }
      }
    }
    """
    results = {}
    for ch in validated_channels:
        service = ch["service"]
        ch_caption = format_caption_for_channel(caption, ch, slug=slug, lang=lang)
        metadata = {}
        if service == "instagram":
            metadata = {"instagram": {"type": "reel", "shouldShareToFeed": True}}
        elif service == "tiktok":
            metadata = {"tiktok": {}}
        elif service == "facebook":
            metadata = {"facebook": {"type": "reel"}}
        post_input = {
            "text": ch_caption,
            "channelId": ch["id"],
            "schedulingType": "automatic",
            "mode": "addToQueue",
            "assets": [{"video": {"url": video_url}}],
            "metadata": metadata,
        }
        payload = {"query": mutation, "variables": {"input": post_input}}
        try:
            resp = requests.post(url, headers=buffer_headers(), json=payload, timeout=30)
            resp.raise_for_status()
            data = resp.json()
            if data.get("errors"):
                results[ch["id"]] = f"error: {data['errors'][0]['message']}"
            else:
                res = data.get("data", {}).get("createPost", {})
                post_id = (res.get("post") or {}).get("id")
                # A MutationError comes back inside a 200 with a `message`
                # instead of a post — treat it as the failure it is rather
                # than storing the sentence as if it were an id.
                results[ch["id"]] = post_id or f"error: {res.get('message', 'no post id returned')}"

        except Exception as e:
            results[ch["id"]] = f"error: {e}"
    return results


def list_buffer_posts(
    statuses: tuple[str, ...] = ("scheduled", "error", "draft", "needs_approval", "sending"),
) -> list[dict]:
    org_id = get_buffer_org_id()
    query = """
    query ListPosts($input: PostsInput!) {
      posts(input: $input, first: 50) {
        edges {
          node {
            id
            channelId
            channelService
            status
            dueAt
            createdAt
            text
          }
        }
      }
    }
    """
    all_posts: list[dict] = []
    for st in statuses:
        resp = requests.post(
            "https://api.buffer.com",
            headers=buffer_headers(),
            json={"query": query, "variables": {"input": {"organizationId": org_id, "filter": {"status": [st]}}}},
            timeout=20,
        )
        resp.raise_for_status()
        payload = resp.json()
        if payload.get("errors"):
            raise RuntimeError(f"Buffer posts query failed for {st}: {payload['errors']}")
        edges = payload.get("data", {}).get("posts", {}).get("edges", [])
        for edge in edges:
            node = edge.get("node")
            if node:
                all_posts.append(node)
    return all_posts


def delete_buffer_post(post_id: str) -> tuple[bool, str]:
    mutation = """
    mutation DeletePost($input: DeletePostInput!) {
      deletePost(input: $input) {
        ... on DeletePostSuccess { id }
        ... on VoidMutationError { message }
      }
    }
    """
    resp = requests.post(
        "https://api.buffer.com",
        headers=buffer_headers(),
        json={"query": mutation, "variables": {"input": {"id": post_id}}},
        timeout=20,
    )
    resp.raise_for_status()
    data = resp.json()
    if data.get("errors"):
        return False, data["errors"][0].get("message", "graphql error")
    res = data.get("data", {}).get("deletePost", {})
    deleted_id = res.get("id")
    if deleted_id:
        return True, deleted_id
    return False, res.get("message", "deletePost failed without id")

def _infer_remote_rel(d: Path) -> str:
    try:
        return d.relative_to(ROOT).as_posix()
    except ValueError:
        parts = d.parts
        for anchor in ("docs", "scratch"):
            if anchor in parts:
                return Path(*parts[parts.index(anchor) :]).as_posix()
        return f"docs/marketing/{d.name}"


def use_dir(d: Path) -> None:
    """Point every path at another reels directory.

    The remote path mirrors the repo-relative layout so the public URL keeps
    matching the file that was actually uploaded, even when run from a worktree.
    """
    global REELS_DIR, CAPTIONS_FILE, MANIFEST_FILE, REMOTE_DIR, REMOTE_REL
    REELS_DIR = d
    CAPTIONS_FILE = d / "captions.md"
    MANIFEST_FILE = d / "manifest.json"
    REMOTE_REL = _infer_remote_rel(d)
    REMOTE_DIR = f"/root/tutor-guardian/{REMOTE_REL}"


def _infer_lang(filename: str, entry: dict) -> Optional[str]:
    lang = str(entry.get("lang") or "").strip().lower()
    if lang in ("ar", "en"):
        return lang
    stem = Path(filename).stem.lower()
    if re.search(r"(^|_)en(_|$)", stem):
        return "en"
    return None


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--limit", type=int, default=1, help="Max reels to publish per run")
    parser.add_argument("--dir", type=Path, help="مجلد الريلز (افتراضي: reels_output)")
    parser.add_argument("--env-file", type=Path, help="مسار بديل لملف .env")
    parser.add_argument("--inspect-queue", action="store_true", help="عرض طابور Buffer والحالات المعلّقة والفاشلة")
    parser.add_argument("--clean-errors", action="store_true", help="حذف المنشورات الفاشلة على قنوات المربّي المصرح بها")
    parser.add_argument("--delete-ids", help="معرّفات منشورات Buffer مفصولة بفاصلة للحذف")
    parser.add_argument("--apply", action="store_true", help="تنفيذ الحذف فعليًا (بدونه يكون معاينة فقط)")
    args = parser.parse_args()

    if args.env_file:
        configure_env(args.env_file)

    if args.inspect_queue or args.clean_errors or args.delete_ids:
        all_channels = get_buffer_channels(include_disallowed=True)
        ch_by_id = {c["id"]: c for c in all_channels}
        posts = list_buffer_posts()
        if args.inspect_queue:
            print(f"Queue total across statuses: {len(posts)}")
            for p in posts:
                cid = p.get("channelId", "")
                ch = ch_by_id.get(cid, {})
                tag = "ALLOW" if cid in buffer_guard.ALLOWED_BUFFER_CHANNEL_IDS else "OTHER"
                snippet = (p.get("text") or "").replace("\n", " ")[:80]
                print(f"  [{p.get('status')}] [{tag}] {p.get('id')} {p.get('channelService')} ({ch.get('name', '?')}) due={p.get('dueAt')} | {snippet}")
        target_ids: list[str] = []
        if args.clean_errors:
            for p in posts:
                if p.get("status") == "error" and p.get("channelId") in buffer_guard.ALLOWED_BUFFER_CHANNEL_IDS:
                    target_ids.append(p["id"])
        if args.delete_ids:
            for raw_id in args.delete_ids.split(","):
                pid = raw_id.strip()
                if pid and pid not in target_ids:
                    target_ids.append(pid)
        if target_ids:
            posts_by_id = {p["id"]: p for p in posts}
            for pid in target_ids:
                post = posts_by_id.get(pid)
                if post and post.get("channelId") not in buffer_guard.ALLOWED_BUFFER_CHANNEL_IDS:
                    print(f"SKIP {pid}: belongs to non-Almorabbi channel {post.get('channelId')}")
                    continue
                if not args.apply:
                    print(f"[DRY CLEAN] Would delete post {pid} ({post.get('channelService') if post else '?'})")
                else:
                    ok, msg = delete_buffer_post(pid)
                    print(f"{'DELETED' if ok else 'FAILED'} {pid}: {msg}")
        return 0

    if args.dir:
        use_dir(args.dir if args.dir.is_absolute() else ROOT / args.dir)

    if not MANIFEST_FILE.exists():
        print(f"لا يوجد مانيفست في {REELS_DIR} — ولّد ريلًا أولًا:"
              f"\n  scripts/reel --batch 3 --montage 6 --duration 30")
        return

    manifest = json.loads(MANIFEST_FILE.read_text(encoding="utf-8"))
    rendered = manifest.get("rendered", [])
    captions = parse_captions()
    channels = get_buffer_channels()
    print(f"Buffer channels: {[(c['service'], c.get('name')) for c in channels]}")
    if not channels:
        print("❌ لا توجد قنوات Buffer مصرح بها للمربّي.")
        return 1

    posted_count = 0
    failures: list[str] = []
    for entry in rendered:
        # "posted" is the historical value; "queued" is what a successful run
        # writes now. A "failed" entry is deliberately retried.
        if entry.get("status") in ("posted", "queued"):
            continue
        if posted_count >= args.limit:
            break
        filename = entry.get("file")
        local_path = REELS_DIR / filename
        if not local_path.exists():
            print(f"SKIP: {filename} not found locally")
            continue
        # The generator writes a caption naming the reel's actual subject. Only
        # fall back to the boilerplate when there isn't one — every reel posted
        # before carried the same generic text regardless of its content.
        cap = find_caption_for_reel(filename, captions)
        slug = Path(filename).stem
        lang = _infer_lang(filename, entry)
        default_url = buffer_guard.build_go_url(PUBLIC_BASE_URL, "SV03", utm_content=slug, lang=lang)
        caption_text = entry.get("caption") or (
            build_caption(cap, ref_code="SV03", utm_content=slug, lang=lang) if cap else (
                "💡 نصيحة تربوية من «المربّي الذكي»\n\n"
                "حمّل «المربّي الذكي» مجانًا على Google Play 🤍\n"
                f"👉 {default_url}"
            )
        )
        print(f"Publishing: {filename}")
        if not args.dry_run:
            video_url = sync_to_vps(local_path)
        else:
            video_url = f"{PUBLIC_BASE_URL}/{REMOTE_REL}/{filename}"
        results = publish_to_buffer(
            video_url,
            caption_text,
            channels,
            dry_run=args.dry_run,
            slug=slug,
            lang=lang,
        )
        print(f"Results: {results}")

        # Which channels actually accepted it. Anything that is not a post id
        # is a failure, however politely Buffer phrased it.
        accepted = {k: v for k, v in results.items() if not str(v).startswith("error:")}
        refused = {k: v for k, v in results.items() if str(v).startswith("error:")}
        for ch_id, msg in refused.items():
            name = next((c.get("name") or c["service"] for c in channels if c["id"] == ch_id), ch_id)
            print(f"  ✗ {name}: {msg}")

        if not args.dry_run:
            # "queued", not "posted": Buffer accepting a post means it entered
            # the queue, not that the network published it. Recording "posted"
            # here is why 21 manifest entries claimed success while Buffer's
            # queue held 31 failures nobody saw for six weeks.
            entry["status"] = "queued" if accepted else "failed"
            entry["queued_at"] = datetime.now(timezone.utc).isoformat()
            entry["buffer_results"] = results
            MANIFEST_FILE.write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
            print(f"  {filename}: {len(accepted)}/{len(results)} channels accepted → {entry['status']}")
            if not accepted:
                failures.append(filename)
        posted_count += 1

    if failures:
        print(f"\n{len(failures)} reel(s) refused by every channel:")
        for f in failures:
            print(f"  - {f}")
        return 1
    return 0

if __name__ == "__main__":
    sys.exit(main())

