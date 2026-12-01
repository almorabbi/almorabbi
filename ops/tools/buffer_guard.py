"""Strict allowlist, fail-closed brand guard, and tracked /go attribution for Buffer.

Every Buffer write (`social_media_autoposter.py`, `publish_reels_to_buffer.py`)
must pass through this module so personal accounts can never receive posts and
every published caption carries a channel-specific tracked `/go?ref=<CODE>` URL.
"""
from __future__ import annotations

import html
import re
import unicodedata
from collections.abc import Iterable, Mapping
from typing import Any
from urllib.parse import quote

# Strictly allowlisted Almorabbi Buffer channel IDs:
#   6ae821d7e29c69a17133afb0 -> facebook («المربّي الذكي»)
#   6ae82196e29c69a17133ab9a -> instagram («almorabbi»)
ALLOWED_BUFFER_CHANNEL_IDS: frozenset[str] = frozenset({
    "6ae821d7e29c69a17133afb0",
    "6ae82196e29c69a17133ab9a",
})

BUFFER_CHANNEL_SPECS: dict[str, dict[str, str]] = {
    "6ae821d7e29c69a17133afb0": {
        "service": "facebook",
        "ref_code": "SV04",
        "label": "المربّي الذكي",
    },
    "6ae82196e29c69a17133ab9a": {
        "service": "instagram",
        "ref_code": "SV03",
        "label": "almorabbi",
    },
}

DEFAULT_TELEGRAM_REF_CODE = "OT01"
_CAMPAIGN_CODE_RE = re.compile(r"^[A-Z]{2}[0-9]{2}$")
_BRAND_TOKENS = ("المرب", "almorab", "al-morab")
_AR_DIACRITICS_RE = re.compile(r"[\u064b-\u065f\u0670\u0640]")
_RAW_PLAY_URL_RE = re.compile(
    r"https?://play\.google\.com/store/apps/details\?[^\s<>\"']*id=com\.alsaba\.almorabbi[^\s<>\"']*"
)
_GO_URL_RE = re.compile(r"https?://tg-api\.alsaba\.cloud/go\?[^\s<>\"']*")


def normalize_channel_label(name: str | None) -> str:
    """Strip Arabic diacritics/tatweel and normalize whitespace for brand matching."""
    text = unicodedata.normalize("NFKC", str(name or ""))
    text = _AR_DIACRITICS_RE.sub("", text)
    return " ".join(text.strip().lower().split())


def is_brand_channel_name(
    name: str | None,
    extra_blocked: Iterable[str] = (),
) -> bool:
    """Fail-closed positive brand check: channel name must identify Almorabbi."""
    norm = normalize_channel_label(name)
    if not norm:
        return False
    for blocked in extra_blocked:
        b = normalize_channel_label(blocked)
        if b and b in norm:
            return False
    compact = norm.replace(" ", "").replace("_", "")
    return any(tok in norm or tok in compact for tok in _BRAND_TOKENS)


def validate_buffer_channel(
    channel: Mapping[str, Any],
    *,
    allowed_ids: frozenset[str] = ALLOWED_BUFFER_CHANNEL_IDS,
    extra_blocked: Iterable[str] = (),
) -> dict[str, Any]:
    """Verify a Buffer channel is explicitly allowlisted and brand-matched."""
    cid = str(channel.get("id") or "").strip()
    service = str(channel.get("service") or "").strip().lower()
    name = str(channel.get("name") or channel.get("formatted_username") or "").strip()
    if cid not in allowed_ids:
        raise PermissionError(
            f"Refusing non-allowlisted Buffer channel id={cid!r} service={service!r}"
        )
    spec = BUFFER_CHANNEL_SPECS.get(cid)
    if spec and service != spec["service"]:
        raise ValueError(
            f"Buffer channel {cid!r} service mismatch: got {service!r}, expected {spec['service']!r}"
        )
    if not is_brand_channel_name(name, extra_blocked=extra_blocked):
        raise PermissionError(
            f"Refusing Buffer channel {cid!r} whose name {name!r} fails Almorabbi brand check"
        )
    return dict(channel)


def filter_safe_buffer_channels(
    channels: Iterable[Mapping[str, Any]],
    *,
    allowed_ids: frozenset[str] = ALLOWED_BUFFER_CHANNEL_IDS,
    extra_blocked: Iterable[str] = (),
) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    """Partition Buffer channels into (safe_allowed, skipped_disallowed).

    Non-allowlisted channels (e.g. a personal channel connected to the same org)
    are skipped so they never receive posts; allowlisted IDs whose service or
    name drifted fail closed with PermissionError/ValueError.
    """
    safe: list[dict[str, Any]] = []
    rejected: list[dict[str, Any]] = []
    for raw in channels:
        cid = str(raw.get("id") or "").strip()
        if cid not in allowed_ids:
            rejected.append(dict(raw))
            continue
        safe.append(
            validate_buffer_channel(
                raw, allowed_ids=allowed_ids, extra_blocked=extra_blocked
            )
        )
    return safe, rejected


def channel_ref_code(channel: Mapping[str, Any]) -> str:
    """Return the registered SV campaign code for an allowlisted Buffer channel."""
    validated = validate_buffer_channel(channel)
    cid = str(validated["id"]).strip()
    spec = BUFFER_CHANNEL_SPECS.get(cid)
    if not spec:
        raise ValueError(f"No tracking ref_code configured for Buffer channel {cid!r}")
    return spec["ref_code"]


def build_go_url(
    api_base_url: str,
    ref_code: str,
    *,
    utm_content: str | None = None,
    lang: str | None = None,
) -> str:
    """Build a canonical https://.../go?ref=<CODE> URL without utm_campaign overrides."""
    code = str(ref_code or "").strip().upper()
    if not _CAMPAIGN_CODE_RE.match(code):
        raise ValueError(f"Invalid campaign code {ref_code!r}; expected [A-Z]{{2}}[0-9]{{2}}")
    base = str(api_base_url or "https://tg-api.alsaba.cloud").strip().rstrip("/")
    params = [f"ref={code}"]
    if lang and lang.strip().lower() == "en":
        params.append("lang=en")
    if utm_content:
        clean_content = re.sub(r"[^A-Za-z0-9_.\-]+", "_", str(utm_content).strip()).strip("_")
        if clean_content:
            params.append(f"utm_content={quote(clean_content[:80], safe='_-')}")
    return f"{base}/go?" + "&".join(params)


def strip_telegram_html(text: str) -> str:
    """Convert Telegram HTML-formatted text into clean plain text for social feeds."""
    plain = re.sub(r"</?b>", "", str(text or ""))
    return html.unescape(plain)


def rewrite_links_for_channel(
    text: str,
    *,
    api_base_url: str,
    ref_code: str,
    utm_content: str | None = None,
    lang: str | None = None,
) -> str:
    """Replace any raw Play Store URL or mismatched /go URL with the channel's tracked URL."""
    target_url = build_go_url(api_base_url, ref_code, utm_content=utm_content, lang=lang)
    body = str(text or "").strip()
    replaced = False
    if _RAW_PLAY_URL_RE.search(body):
        body = _RAW_PLAY_URL_RE.sub(target_url, body)
        replaced = True
    if _GO_URL_RE.search(body):
        body = _GO_URL_RE.sub(target_url, body)
        replaced = True
    if not replaced:
        body = f"{body}\n\n👉 {target_url}" if body else target_url
    return body
