#!/usr/bin/env python3
"""
shamela_mcp.py — جسر وصلة الشاملة (shamela.link/mcp) وحارس التأصيل الشرعي لـ Tutor Guardian
=============================================================================================

يربط هذا الملف خادم «وصلة الشاملة» (`https://shamela.link/mcp`) ببيئتي:
  1. Antigravity IDE / CLI (عبر `~/.gemini/config/mcp_config.json` بوضع `bridge` على stdio).
  2. Hermes Agent (عبر مشاركة ملفات OAuth 2.1 PKCE في `mcp-tokens/shamela.*`).
  3. أدوات سطر الأوامر في `ops/tools/` للتحقق المحلي والبحث الهجين وتدقيق وحدات المعرفة.

المبادئ المعمارية:
  - لا يُستخدم هذا الخادم في وقت تشغيل تطبيق المستخدم النهائي (`backend/app/`) بسبب حدود
    الحصة اليومية (Rate Limits) واعتماده على OAuth، ولأن الإنتاج يعتمد حصريًّا على وحدات
    معرفة مدققة مسبقًا ومحروسة بـ CI.
  - يدمج الجسر أدوات «وصلة الشاملة» (34 أداة للبحث في المتون والتفاسير وتخريج الحديث والعزو)
    مع حراس المشروع المحليين (`check_hadith_citations.py`، `check_quran_citations.py`،
    `scripture_scan.py`، `check_kb_fidelity.py`، `check_kb_integrity.py`).
  - يدعم التسجيل الديناميكي للعميل (RFC 7591 + SEP-837 `application_type: "native"`) مع
    PKCE (`S256`) وتجديد الرمز (`refresh_token`) بقفل ملفات مشترك (`.refresh.lock`).
"""
from __future__ import annotations

import argparse
import base64
import contextlib
import fcntl
import hashlib
import html
import json
import os
import re
import secrets
import stat
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from typing import Any

TOOLS_DIR = Path(__file__).resolve().parent
ROOT = TOOLS_DIR.parents[1]
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import check_hadith_citations as hadith_guard  # noqa: E402
import check_kb_fidelity as fidelity_guard  # noqa: E402
import check_quran_citations as quran_guard  # noqa: E402
import scripture_scan  # noqa: E402

SHAMELA_MCP_URL = "https://shamela.link/mcp"
SHAMELA_ISSUER = "https://shamela.link/api/auth"
SHAMELA_METADATA_URL = "https://shamela.link/api/auth/.well-known/oauth-authorization-server"
SHAMELA_REGISTER_URL = "https://shamela.link/api/auth/oauth2/register"
SHAMELA_AUTHORIZE_URL = "https://shamela.link/api/auth/oauth2/authorize"
SHAMELA_TOKEN_URL = "https://shamela.link/api/auth/oauth2/token"

DEFAULT_CALLBACK_HOST = "127.0.0.1"
DEFAULT_CALLBACK_PORT = 28971
DEFAULT_SCOPE = "openid profile email offline_access"
SERVER_NAME = "shamela"
MCP_PROTOCOL_VERSION = "2025-03-26"

# Character ranges forbidden in Tutor Guardian content (mirrors check_kb_integrity.py)
FORBIDDEN_SCRIPTS_RE = re.compile(
    r"[\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af\u0400-\u04ff\u0590-\u05ff]"
)


def _token_dirs() -> list[Path]:
    """All token directories kept in sync (Tutor Guardian config + Hermes profiles)."""
    home = Path(os.environ.get("HOME") or Path.home())
    dirs = [home / ".config" / "tutor-guardian" / "shamela-oauth"]
    hermes_root = home / ".hermes"
    if hermes_root.is_dir():
        dirs.append(hermes_root / "mcp-tokens")
        active_prof = hermes_root / "active_profile"
        if active_prof.is_file():
            prof_name = active_prof.read_text(encoding="utf-8").strip()
            if prof_name:
                dirs.append(hermes_root / "profiles" / prof_name / "mcp-tokens")
        research_prof = hermes_root / "profiles" / "research" / "mcp-tokens"
        if research_prof not in dirs and (hermes_root / "profiles" / "research").is_dir():
            dirs.append(research_prof)
    return dirs


def _atomic_write_json(path: Path, payload: dict[str, Any]) -> None:
    """Write JSON atomically with 0600 permissions."""
    path.parent.mkdir(parents=True, exist_ok=True)
    with contextlib.suppress(OSError):
        os.chmod(path.parent, 0o700)
    fd, tmp_name = tempfile.mkstemp(prefix=f".{path.name}.", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(payload, f, ensure_ascii=False, indent=2)
            f.write("\n")
        os.chmod(tmp_name, stat.S_IRUSR | stat.S_IWUSR)
        os.replace(tmp_name, path)
    except BaseException:
        with contextlib.suppress(OSError):
            os.unlink(tmp_name)
        raise


def _read_first_json(filename: str) -> dict[str, Any] | None:
    """Read the newest valid JSON file matching `filename` across synced token dirs."""
    candidates: list[tuple[float, dict[str, Any]]] = []
    for d in _token_dirs():
        p = d / filename
        if p.is_file():
            try:
                data = json.loads(p.read_text(encoding="utf-8"))
                if isinstance(data, dict):
                    candidates.append((p.stat().st_mtime, data))
            except (OSError, json.JSONDecodeError):
                continue
    if not candidates:
        return None
    candidates.sort(key=lambda item: item[0], reverse=True)
    return candidates[0][1]


def _write_all_json(filename: str, payload: dict[str, Any]) -> list[Path]:
    """Write `payload` to `filename` in all synced token directories."""
    written: list[Path] = []
    for d in _token_dirs():
        p = d / filename
        try:
            _atomic_write_json(p, payload)
            written.append(p)
        except OSError:
            continue
    return written


# ── OAuth 2.1 + PKCE (S256) + SEP-837 DCR ───────────────────────────────────


def _pkce_pair() -> tuple[str, str]:
    """Return `(code_verifier, code_challenge)` for PKCE S256."""
    verifier = secrets.token_urlsafe(48)
    digest = hashlib.sha256(verifier.encode("ascii")).digest()
    challenge = base64.urlsafe_b64encode(digest).rstrip(b"=").decode("ascii")
    return verifier, challenge


def fetch_oauth_metadata(timeout: float = 10.0) -> dict[str, Any]:
    """Fetch and persist OAuth authorization server metadata from shamela.link."""
    cached = _read_first_json(f"{SERVER_NAME}.meta.json")
    req = urllib.request.Request(
        SHAMELA_METADATA_URL,
        headers={"Accept": "application/json", "User-Agent": "TutorGuardian-MCP/1.0"},
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            meta = json.loads(resp.read().decode("utf-8"))
            if isinstance(meta, dict) and meta.get("issuer"):
                _write_all_json(f"{SERVER_NAME}.meta.json", meta)
                return meta
    except Exception:
        if cached:
            return cached
    return cached or {
        "issuer": SHAMELA_ISSUER,
        "authorization_endpoint": SHAMELA_AUTHORIZE_URL,
        "token_endpoint": SHAMELA_TOKEN_URL,
        "registration_endpoint": SHAMELA_REGISTER_URL,
        "scopes_supported": ["openid", "profile", "email", "offline_access"],
        "response_types_supported": ["code"],
        "grant_types_supported": ["authorization_code", "refresh_token"],
        "token_endpoint_auth_methods_supported": ["none"],
        "code_challenge_methods_supported": ["S256"],
    }


def ensure_registered_client(
    callback_port: int = DEFAULT_CALLBACK_PORT,
    force_new: bool = False,
    timeout: float = 10.0,
) -> dict[str, Any]:
    """Register (or reuse) an OAuth 2.1 public native client with shamela.link."""
    redirect_uri = f"http://{DEFAULT_CALLBACK_HOST}:{callback_port}/callback"
    if not force_new:
        existing = _read_first_json(f"{SERVER_NAME}.client.json")
        if (
            isinstance(existing, dict)
            and existing.get("client_id")
            and redirect_uri in (existing.get("redirect_uris") or [])
        ):
            # Ensure synced to all dirs
            _write_all_json(f"{SERVER_NAME}.client.json", existing)
            return existing

    meta = fetch_oauth_metadata(timeout=timeout)
    reg_url = meta.get("registration_endpoint") or SHAMELA_REGISTER_URL
    payload = {
        "client_name": "Tutor Guardian & Hermes (Shamela MCP)",
        "application_type": "native",  # Required by shamela.link OIDC loopback policy (SEP-837)
        "redirect_uris": [redirect_uri],
        "grant_types": ["authorization_code", "refresh_token"],
        "response_types": ["code"],
        "token_endpoint_auth_method": "none",
        "scope": DEFAULT_SCOPE,
    }
    req = urllib.request.Request(
        reg_url,
        data=json.dumps(payload).encode("utf-8"),
        headers={
            "Content-Type": "application/json",
            "Accept": "application/json",
            "User-Agent": "TutorGuardian-MCP/1.0",
        },
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        reg = json.loads(resp.read().decode("utf-8"))

    client_doc = {
        "client_id": reg["client_id"],
        "client_id_issued_at": reg.get("client_id_issued_at", int(time.time())),
        "client_name": reg.get("client_name", payload["client_name"]),
        "redirect_uris": reg.get("redirect_uris", [redirect_uri]),
        "grant_types": reg.get("grant_types", payload["grant_types"]),
        "response_types": reg.get("response_types", payload["response_types"]),
        "token_endpoint_auth_method": reg.get("token_endpoint_auth_method", "none"),
        "application_type": "native",
        "issuer": meta.get("issuer", SHAMELA_ISSUER),
    }
    if reg.get("client_secret"):
        client_doc["client_secret"] = reg["client_secret"]
    _write_all_json(f"{SERVER_NAME}.client.json", client_doc)
    return client_doc


def create_authorization_request(callback_port: int = DEFAULT_CALLBACK_PORT) -> dict[str, Any]:
    """Create and persist a PKCE authorization request and return the login URL."""
    meta = fetch_oauth_metadata()
    client = ensure_registered_client(callback_port=callback_port)
    redirect_uri = client["redirect_uris"][0]
    verifier, challenge = _pkce_pair()
    state = secrets.token_urlsafe(24)

    params = {
        "response_type": "code",
        "client_id": client["client_id"],
        "redirect_uri": redirect_uri,
        "scope": DEFAULT_SCOPE,
        "code_challenge": challenge,
        "code_challenge_method": "S256",
        "state": state,
        "resource": SHAMELA_MCP_URL,
    }
    auth_endpoint = meta.get("authorization_endpoint") or SHAMELA_AUTHORIZE_URL
    auth_url = f"{auth_endpoint}?{urllib.parse.urlencode(params)}"

    pending = {
        "client_id": client["client_id"],
        "redirect_uri": redirect_uri,
        "code_verifier": verifier,
        "code_challenge": challenge,
        "state": state,
        "created_at": time.time(),
        "authorization_url": auth_url,
    }
    _write_all_json(f"{SERVER_NAME}.pending_pkce.json", pending)
    return pending


def exchange_code_for_tokens(
    code_or_url: str,
    expected_state: str | None = None,
    timeout: float = 15.0,
) -> dict[str, Any]:
    """Exchange an authorization code (or full callback URL) for OAuth tokens."""
    raw = code_or_url.strip()
    code = raw
    returned_state: str | None = None
    is_callback_input = "://" in raw or raw.startswith("/callback") or "code=" in raw
    if is_callback_input:
        parsed = urllib.parse.urlparse(raw)
        qs = urllib.parse.parse_qs(parsed.query or raw.lstrip("?"))
        if "error" in qs:
            err = qs.get("error", ["unknown"])[0]
            desc = qs.get("error_description", [""])[0]
            raise RuntimeError(f"OAuth authorization error: {err} ({desc})")
        if "code" not in qs or not qs["code"]:
            raise ValueError("لم يُعثر على المعامل `code=` في الرابط المدخل.")
        code = qs["code"][0]
        if "state" in qs and qs["state"]:
            returned_state = qs["state"][0]

    pending = _read_first_json(f"{SERVER_NAME}.pending_pkce.json")
    if not pending:
        raise RuntimeError(
            "لا توجد جلسة PKCE معلّقة. شغّل `shamela_auth_start` أو `python ops/tools/shamela_mcp.py auth` أولًا."
        )

    state_to_check = expected_state or pending.get("state")
    if state_to_check and is_callback_input and returned_state != state_to_check:
        raise RuntimeError("عدم تطابق معامل `state` في استجابة OAuth.")

    meta = fetch_oauth_metadata(timeout=timeout)
    token_url = meta.get("token_endpoint") or SHAMELA_TOKEN_URL
    form = {
        "grant_type": "authorization_code",
        "code": code,
        "redirect_uri": pending["redirect_uri"],
        "client_id": pending["client_id"],
        "code_verifier": pending["code_verifier"],
    }
    req = urllib.request.Request(
        token_url,
        data=urllib.parse.urlencode(form).encode("utf-8"),
        headers={
            "Content-Type": "application/x-www-form-urlencoded",
            "Accept": "application/json",
            "User-Agent": "TutorGuardian-MCP/1.0",
        },
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            tok = json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        body = exc.read().decode("utf-8", errors="replace")
        raise RuntimeError(f"فشل تبديل رمز OAuth (HTTP {exc.code}): {body}") from exc

    return _save_token_response(tok, issuer=meta.get("issuer", SHAMELA_ISSUER))


def _save_token_response(tok: dict[str, Any], issuer: str = SHAMELA_ISSUER) -> dict[str, Any]:
    """Normalize and persist an OAuth token payload in Hermes-compatible format."""
    now = time.time()
    expires_in = int(tok.get("expires_in") or 3600)
    existing = _read_first_json(f"{SERVER_NAME}.json") or {}
    payload: dict[str, Any] = {
        "access_token": tok["access_token"],
        "token_type": tok.get("token_type", "Bearer"),
        "expires_in": expires_in,
        "expires_at": now + expires_in,
        "scope": tok.get("scope", DEFAULT_SCOPE),
        "hermes_issuer": issuer,
    }
    refresh_token = tok.get("refresh_token") or existing.get("refresh_token")
    if refresh_token:
        payload["refresh_token"] = refresh_token
    _write_all_json(f"{SERVER_NAME}.json", payload)
    return payload


def get_valid_access_token(force_refresh: bool = False, timeout: float = 12.0) -> str | None:
    """Return a valid Bearer token, refreshing automatically via `refresh_token` if expired."""
    tok = _read_first_json(f"{SERVER_NAME}.json")
    if not tok or not tok.get("access_token"):
        return None

    now = time.time()
    expires_at = tok.get("expires_at")
    if expires_at is None and tok.get("expires_in"):
        expires_at = now + int(tok["expires_in"])

    if not force_refresh and expires_at and expires_at > now + 45:
        return str(tok["access_token"])

    refresh_tok = tok.get("refresh_token")
    if not refresh_tok:
        return str(tok["access_token"]) if not force_refresh else None

    client = _read_first_json(f"{SERVER_NAME}.client.json")
    if not client or not client.get("client_id"):
        return str(tok["access_token"]) if not force_refresh else None

    lock_dir = _token_dirs()[0]
    lock_dir.mkdir(parents=True, exist_ok=True)
    lock_path = lock_dir / f"{SERVER_NAME}.json.refresh.lock"
    fd = os.open(lock_path, os.O_RDWR | os.O_CREAT, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        # Re-read inside lock in case another process just refreshed it
        fresh = _read_first_json(f"{SERVER_NAME}.json")
        if (
            not force_refresh
            and fresh
            and fresh.get("expires_at", 0) > time.time() + 45
            and fresh.get("access_token")
        ):
            return str(fresh["access_token"])

        meta = fetch_oauth_metadata(timeout=timeout)
        token_url = meta.get("token_endpoint") or SHAMELA_TOKEN_URL
        form = {
            "grant_type": "refresh_token",
            "refresh_token": (fresh or tok).get("refresh_token", refresh_tok),
            "client_id": client["client_id"],
        }
        req = urllib.request.Request(
            token_url,
            data=urllib.parse.urlencode(form).encode("utf-8"),
            headers={
                "Content-Type": "application/x-www-form-urlencoded",
                "Accept": "application/json",
                "User-Agent": "TutorGuardian-MCP/1.0",
            },
            method="POST",
        )
        try:
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                refreshed = json.loads(resp.read().decode("utf-8"))
            saved = _save_token_response(refreshed, issuer=meta.get("issuer", SHAMELA_ISSUER))
            return str(saved["access_token"])
        except Exception:
            return str(tok["access_token"]) if not force_refresh else None
    finally:
        with contextlib.suppress(OSError):
            fcntl.flock(fd, fcntl.LOCK_UN)
        with contextlib.suppress(OSError):
            os.close(fd)


def run_oauth_callback_listener(
    callback_port: int = DEFAULT_CALLBACK_PORT,
    listen_seconds: int = 300,
) -> dict[str, Any]:
    """Listen on `127.0.0.1:<callback_port>/callback` for the OAuth redirect and exchange code."""
    result: dict[str, Any] = {"ok": False}
    done_event = threading.Event()

    class CallbackHandler(BaseHTTPRequestHandler):
        def log_message(self, format: str, *args: Any) -> None:  # noqa: A002
            return

        def do_GET(self) -> None:  # noqa: N802
            if not self.path.startswith("/callback"):
                self.send_response(404)
                self.end_headers()
                return
            try:
                tok = exchange_code_for_tokens(self.path)
                result["ok"] = True
                result["token_saved"] = True
                result["expires_in"] = tok.get("expires_in")
                body = (
                    "<!doctype html><html lang='ar' dir='rtl'><head><meta charset='utf-8'>"
                    "<title>تم الربط بنجاح — وصلة الشاملة</title>"
                    "<style>body{font-family:system-ui,sans-serif;background:#f7f9f7;color:#1b2e1e;"
                    "display:flex;align-items:center;justify-content:center;height:100vh;margin:0}"
                    ".card{background:#fff;padding:2rem 2.5rem;border-radius:16px;"
                    "box-shadow:0 8px 24px rgba(0,0,0,.08);max-width:460px;text-align:center}"
                    "h1{color:#157347;margin-top:0}p{line-height:1.7}</style></head><body>"
                    "<div class='card'><h1>تم ربط «وصلة الشاملة» بنجاح</h1>"
                    "<p>تم حفظ رمز المصادقة لكلٍّ من <strong>Antigravity</strong> و<strong>Hermes</strong> "
                    "وأدوات <strong>Tutor Guardian</strong>. يمكنك إغلاق هذه النافذة الآن.</p>"
                    "</div></body></html>"
                )
                self.send_response(200)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.end_headers()
                self.wfile.write(body.encode("utf-8"))
            except Exception as exc:
                result["error"] = str(exc)
                msg = html.escape(str(exc))
                body = (
                    f"<!doctype html><html lang='ar' dir='rtl'><head><meta charset='utf-8'></head>"
                    f"<body><h2>تعذّر إكمال الربط</h2><pre>{msg}</pre></body></html>"
                )
                self.send_response(400)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.end_headers()
                self.wfile.write(body.encode("utf-8"))
            finally:
                done_event.set()

    HTTPServer.allow_reuse_address = True
    server = HTTPServer((DEFAULT_CALLBACK_HOST, callback_port), CallbackHandler)
    server.timeout = 1.0
    deadline = time.monotonic() + listen_seconds
    try:
        while not done_event.is_set() and time.monotonic() < deadline:
            server.handle_request()
    finally:
        server.server_close()

    if not result.get("ok") and "error" not in result:
        result["error"] = "انتهت مهلة انتظار الاستجابة من المتصفح."
    return result


# ── Streamable HTTP Client for https://shamela.link/mcp ─────────────────────


def parse_streamable_http_response(raw_bytes: bytes, content_type: str) -> dict[str, Any]:
    """Parse either `application/json` or `text/event-stream` MCP response payload."""
    text = raw_bytes.decode("utf-8", errors="replace").strip()
    if not text:
        return {}
    if "text/event-stream" in content_type.lower() or text.startswith("event:") or text.startswith("data:"):
        last_json: dict[str, Any] = {}
        data_lines: list[str] = []
        for line in text.splitlines():
            line_s = line.strip()
            if line_s.startswith("data:"):
                payload_str = line_s[5:].strip()
                if payload_str:
                    data_lines.append(payload_str)
                    with contextlib.suppress(json.JSONDecodeError):
                        parsed = json.loads(payload_str)
                        if isinstance(parsed, dict):
                            last_json = parsed
            elif not line_s and data_lines:
                joined = "\n".join(data_lines)
                with contextlib.suppress(json.JSONDecodeError):
                    parsed = json.loads(joined)
                    if isinstance(parsed, dict):
                        last_json = parsed
                data_lines.clear()
        if last_json:
            return last_json
    parsed = json.loads(text)
    if isinstance(parsed, list) and parsed:
        return parsed[-1] if isinstance(parsed[-1], dict) else {"result": parsed}
    return parsed if isinstance(parsed, dict) else {"result": parsed}


class ShamelaRemoteClient:
    """Stateless/Session-aware Streamable HTTP client for `https://shamela.link/mcp`."""

    def __init__(self, endpoint: str = SHAMELA_MCP_URL) -> None:
        self.endpoint = endpoint
        self.session_id: str | None = None
        self._remote_tools_cache: list[dict[str, Any]] | None = None
        self._cache_time: float = 0.0

    def request(
        self,
        method: str,
        params: dict[str, Any] | None = None,
        timeout: float = 25.0,
    ) -> dict[str, Any]:
        token = get_valid_access_token()
        if not token:
            raise PermissionError(
                "لم يتم تسجيل الدخول إلى «وصلة الشاملة» بعد. استخدم أداة `shamela_auth_start` "
                "أو شغّل `python ops/tools/shamela_mcp.py auth` لإتمام الربط."
            )
        return self._post_rpc(method, params, token=token, retry_on_401=True, timeout=timeout)

    def _post_rpc(
        self,
        method: str,
        params: dict[str, Any] | None,
        token: str,
        retry_on_401: bool,
        timeout: float,
    ) -> dict[str, Any]:
        rpc_body: dict[str, Any] = {
            "jsonrpc": "2.0",
            "id": int(time.time() * 1000) % 1_000_000,
            "method": method,
        }
        if params is not None:
            rpc_body["params"] = params

        headers = {
            "Authorization": f"Bearer {token}",
            "Content-Type": "application/json",
            "Accept": "application/json, text/event-stream",
            "User-Agent": "TutorGuardian-MCP/1.0",
        }
        if self.session_id:
            headers["Mcp-Session-Id"] = self.session_id

        req = urllib.request.Request(
            self.endpoint,
            data=json.dumps(rpc_body, ensure_ascii=False).encode("utf-8"),
            headers=headers,
            method="POST",
        )
        try:
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                sid = resp.headers.get("Mcp-Session-Id") or resp.headers.get("mcp-session-id")
                if sid:
                    self.session_id = sid
                ctype = resp.headers.get("Content-Type", "application/json")
                data = parse_streamable_http_response(resp.read(), ctype)
                if "error" in data and data["error"]:
                    err = data["error"]
                    msg = err.get("message", str(err)) if isinstance(err, dict) else str(err)
                    raise RuntimeError(f"خطأ من خادم الشاملة: {msg}")
                return data.get("result", data)
        except urllib.error.HTTPError as exc:
            if exc.code == 401 and retry_on_401:
                refreshed = get_valid_access_token(force_refresh=True, timeout=timeout)
                if refreshed and refreshed != token:
                    return self._post_rpc(method, params, token=refreshed, retry_on_401=False, timeout=timeout)
                raise PermissionError(
                    "انتهت صلاحية جلسة «وصلة الشاملة» (HTTP 401). شغّل `shamela_auth_start` لإعادة المصادقة."
                ) from exc
            if exc.code == 429:
                retry_after = exc.headers.get("Retry-After", "غير محدد")
                body_err = exc.read().decode("utf-8", errors="replace")
                raise RuntimeError(
                    f"تم تجاوز حد الطلبات (Rate Limit HTTP 429) في «وصلة الشاملة». "
                    f"العودة بعد: {retry_after}. التفاصيل: {body_err}"
                ) from exc
            body_err = exc.read().decode("utf-8", errors="replace")
            raise RuntimeError(f"HTTP {exc.code} من خادم الشاملة: {body_err}") from exc

    def list_remote_tools(self, force: bool = False) -> list[dict[str, Any]]:
        if (
            not force
            and self._remote_tools_cache is not None
            and (time.time() - self._cache_time) < 300
        ):
            return self._remote_tools_cache
        token = get_valid_access_token()
        if not token:
            return []
        try:
            res = self.request("tools/list", {})
            tools = res.get("tools", []) if isinstance(res, dict) else []
            if isinstance(tools, list):
                self._remote_tools_cache = tools
                self._cache_time = time.time()
                return tools
        except Exception:
            return []
        return []

    def call_remote_tool(self, name: str, arguments: dict[str, Any]) -> dict[str, Any]:
        return self.request("tools/call", {"name": name, "arguments": arguments})


# ── Local Tutor Guardian Scripture, KB Fidelity & Audit Tools ───────────────


def local_search_hadith(query: str, max_results: int = 10, include_others: bool = True) -> dict[str, Any]:
    """Search Sahih al-Bukhari, Sahih Muslim (Abd al-Baqi), and the 5 other books by Arabic phrase."""
    frag = hadith_guard.skeleton(query)
    if not frag or len(frag) < 3:
        return {"error": "النص قصير جدًّا للبحث بعد التطبيع الصرفي."}

    books, others, _ = scripture_scan.corpora()
    sahihayn_hits: list[dict[str, Any]] = []
    for book_name in ("البخاري", "مسلم"):
        book_entries = books.get(book_name, {})
        for num_str in sorted(book_entries, key=float):
            narrations = hadith_guard._narrations(book_entries[num_str])
            for idx, narr in enumerate(narrations):
                if frag in narr:
                    num_int = int(float(num_str))
                    sahihayn_hits.append(
                        {
                            "book": f"صحيح {book_name}",
                            "number": num_int,
                            "canonical_citation": hadith_guard.cite(book_name, num_int),
                            "chain_index": idx + 1,
                            "allowed_for_direct_quote": True,
                        }
                    )
                    break
            if len(sahihayn_hits) >= max_results:
                break
        if len(sahihayn_hits) >= max_results:
            break

    other_hits: list[dict[str, Any]] = []
    if include_others and len(sahihayn_hits) < max_results:
        for book_name, entries in others.items():
            for num_str, text_skel in entries.items():
                if frag in text_skel:
                    other_hits.append(
                        {
                            "book": book_name,
                            "number": num_str,
                            "allowed_for_direct_quote": False,
                            "note": "موجود خارج الصحيحين — لا يُقتبس لفظًا مباشرًا في التطبيق؛ يُذكر معناه دون عزو لفظي أو يُستبدل بحديث من الصحيحين.",
                        }
                    )
                    if len(other_hits) >= max_results:
                        break
            if len(other_hits) >= max_results:
                break

    return {
        "query": query,
        "normalized_skeleton": frag,
        "sahihayn_matches": sahihayn_hits,
        "non_sahihayn_matches": other_hits,
        "policy_note": (
            "التطبيق يقتبس الأحاديث النبوية المباشرة من صحيح البخاري وصحيح مسلم فقط "
            "(بترقيم فتح الباري للبخاري وترقيم فؤاد عبد الباقي لمسلم)."
        ),
    }


def local_verify_hadith_citation(text: str, source: str) -> dict[str, Any]:
    """Verify a hadith text and citation string against Sahih al-Bukhari & Sahih Muslim."""
    idx = hadith_guard._load_index()
    err = hadith_guard.check_one(idx["books"], text, source)
    if err is None:
        return {
            "verdict": "ok",
            "text": text,
            "source": source,
            "message": "مطابق للصحيحين لفظًا ورقمًا.",
        }
    return {
        "verdict": "violation",
        "text": text,
        "source": source,
        "reason": err,
    }


def local_verify_quran_quote(text: str, surah_name: str | None = None, ayah_number: int | None = None) -> dict[str, Any]:
    """Verify a Quranic verse snippet against the Mushaf and locate its Surah and Ayah."""
    frags = scripture_scan._fragments(text)
    if not frags:
        return {"verdict": "violation", "reason": "النص فارغ بعد التطبيع."}
    where = scripture_scan.quran_locate(frags)
    if where is None:
        return {
            "verdict": "violation",
            "text": text,
            "reason": "النص لا يطابق رسم المصحف الشريف.",
        }
    found_surah_idx, found_ayah = where
    found_surah_name = quran_guard.SURAHS[found_surah_idx - 1]
    raw_quran = json.loads(quran_guard.QURAN.read_text(encoding="utf-8"))
    ayah_list = raw_quran.get(str(found_surah_idx), [])
    mushaf_text = next((v["text"] for v in ayah_list if v.get("verse") == found_ayah), "")

    if surah_name:
        clean_name = re.sub(r"^\s*سورة\s+", "", surah_name.strip())
        canonical_name = quran_guard.ALIAS.get(clean_name, clean_name)
        if canonical_name not in quran_guard.SURAHS:
            return {
                "verdict": "violation",
                "text": text,
                "reason": (
                    f"اسم السورة المذكور ({surah_name}) غير معروف؛ موضع الآية في المصحف "
                    f"({found_surah_name}: {found_ayah})."
                ),
                "correct_surah": found_surah_name,
                "correct_surah_number": found_surah_idx,
                "correct_ayah": found_ayah,
                "mushaf_text": mushaf_text,
            }
        expected_idx = quran_guard.SURAHS.index(canonical_name) + 1
        if expected_idx != found_surah_idx or (ayah_number is not None and ayah_number != found_ayah):
            return {
                "verdict": "violation",
                "text": text,
                "reason": (
                    f"الإحالة المذكورة ({canonical_name}: {ayah_number}) لا تطابق موضع الآية في المصحف "
                    f"({found_surah_name}: {found_ayah})."
                ),
                "correct_surah": found_surah_name,
                "correct_surah_number": found_surah_idx,
                "correct_ayah": found_ayah,
                "mushaf_text": mushaf_text,
            }
    elif ayah_number is not None and ayah_number != found_ayah:
        return {
            "verdict": "violation",
            "text": text,
            "reason": (
                f"رقم الآية المذكور ({ayah_number}) لا يطابق موضع الآية في المصحف "
                f"({found_surah_name}: {found_ayah})."
            ),
            "correct_surah": found_surah_name,
            "correct_surah_number": found_surah_idx,
            "correct_ayah": found_ayah,
            "mushaf_text": mushaf_text,
        }

    ar_num = str(found_ayah).translate(hadith_guard._AR_NUM)
    return {
        "verdict": "ok",
        "surah": found_surah_name,
        "surah_number": found_surah_idx,
        "ayah": found_ayah,
        "canonical_citation": f"سورة {found_surah_name} — آية {ar_num}",
        "mushaf_text": mushaf_text,
    }


def local_scan_text_scripture(text: str) -> dict[str, Any]:
    """Scan any Arabic prose for quoted Quran verses or Hadiths and return verdicts."""
    findings = scripture_scan.scan_text(text)
    serialized = [
        {
            "kind": f.kind,
            "verdict": f.verdict,
            "quote": f.quote,
            "why": f.why,
            "suggested_fix": f.fix,
        }
        for f in findings
    ]
    violations = [x for x in serialized if x["verdict"] != "ok"]
    return {
        "ok": len(violations) == 0,
        "total_claims_detected": len(serialized),
        "violations_count": len(violations),
        "findings": serialized,
    }


def local_validate_kb_unit(unit_or_path: dict[str, Any] | str) -> dict[str, Any]:
    """Validate a Knowledge Unit against schema, CJK gate, scripture scan, and KB fidelity."""
    if isinstance(unit_or_path, str):
        p = Path(unit_or_path)
        if not p.is_Absolute() if hasattr(p, "is_Absolute") else not p.is_absolute():
            p = ROOT / p
        unit = json.loads(p.read_text(encoding="utf-8"))
        file_label = p.name
    else:
        unit = unit_or_path
        file_label = str(unit.get("id") or "candidate.json")

    errors: list[str] = []
    warnings: list[str] = []

    schema_path = ROOT / "knowledge_base" / "schema" / "knowledge_unit.schema.json"
    schema = json.loads(schema_path.read_text(encoding="utf-8"))
    for req_field in schema.get("required", []):
        if req_field not in unit:
            errors.append(f"SCHEMA: الحقل الإلزامي `{req_field}` مفقود.")

    try:
        from jsonschema import Draft202012Validator

        validator = Draft202012Validator(schema)
        for err in validator.iter_errors(unit):
            loc = "/".join(str(x) for x in err.absolute_path) or "(root)"
            errors.append(f"SCHEMA [{loc}]: {err.message}")
    except ImportError:
        pass

    for opt in ("reference_type", "version", "updated_at"):
        if opt not in unit:
            warnings.append(f"METADATA: الحقل الاختياري الموصى به `{opt}` غير موجود.")

    ref_info = str(unit.get("reference_info") or "").strip()
    if not ref_info or ref_info == "كتاب إسلامي":
        errors.append("PROVENANCE: الحقل `reference_info` فارغ أو عام جدًّا («كتاب إسلامي») — اذكر اسم الكتاب والمؤلف والجزء/الصفحة.")

    raw_str = json.dumps(unit, ensure_ascii=False)
    bad_chars = FORBIDDEN_SCRIPTS_RE.findall(raw_str)
    if bad_chars:
        errors.append(f"CJK_PURITY: يحتوي النص على حروف غير مسموحة ({bad_chars[:3]}).")

    # Scripture scan on served fields (title + text_simplified)
    served_findings = []
    for field_name in ("title", "text_simplified"):
        val = str(unit.get(field_name) or "")
        for f in scripture_scan.scan_text(val):
            served_findings.append({"field": field_name, "kind": f.kind, "verdict": f.verdict, "quote": f.quote, "why": f.why, "fix": f.fix})
            if f.verdict != "ok":
                errors.append(f"SCRIPTURE [{field_name}]: «{f.quote}» — {f.why} {f.fix}".strip())

    # Fidelity check between text_original and text_simplified
    fidelity_verdict = fidelity_guard.judge_unit(unit, file_label)
    if fidelity_verdict.flagged:
        errors.append(
            f"FIDELITY: علامات عدم مطابقة المصدر {fidelity_verdict.flags} "
            f"(score={fidelity_verdict.score}, glyph_ratio={fidelity_verdict.glyph_ratio})"
        )

    return {
        "valid": len(errors) == 0,
        "id": unit.get("id"),
        "fingerprint": fidelity_guard.unit_fingerprint(unit),
        "errors": errors,
        "warnings": warnings,
        "scripture_findings": served_findings,
        "fidelity_flags": fidelity_verdict.flags,
    }


def local_quarantine_remediation_queue(limit: int = 20, domain_filter: str = "islamic") -> dict[str, Any]:
    """Return top quarantined units from `ops/data/kb_fidelity/quarantined.json` for Shamela remediation."""
    q_path = ROOT / "ops" / "data" / "kb_fidelity" / "quarantined.json"
    if not q_path.is_file():
        return {"total": 0, "items": []}
    data = json.loads(q_path.read_text(encoding="utf-8"))
    units = data.get("units", [])
    filtered = []
    for u in units:
        uid = str(u.get("id") or "")
        src = str(u.get("source_file") or "")
        if domain_filter == "islamic" and not (
            uid.startswith("isl-")
            or uid.startswith("aqe-")
            or "Alukah" in src
            or "Islamic" in src
            or "Quran" in src
            or "Minhaj" in src
            or "Tarbiyat" in src
        ):
            continue
        filtered.append(
            {
                "id": uid,
                "title": u.get("title"),
                "retrieved_in_prod": u.get("retrieved", 0),
                "source_file": src,
                "flags": u.get("flags", []),
                "quarantine_reason": u.get("reason"),
                "archive_path": (u.get("files") or [{}])[0].get("to"),
            }
        )
    filtered.sort(key=lambda x: x["retrieved_in_prod"], reverse=True)
    return {
        "total_matching_quarantined": len(filtered),
        "showing": min(limit, len(filtered)),
        "items": filtered[:limit],
        "workflow_hint": (
            "لإصلاح وحدة محجورة وإعادتها: ابحث عن موضوعها في «وصلة الشاملة» لجلب نص أصلي محقق "
            "مع عزوه الدقيق (الكتاب، المؤلف، الجزء، الصفحة)، ثم اكتب `text_simplified` أمينًا للنص، "
            "وتحقق منه بأداة `tg_validate_kb_unit`."
        ),
    }


def audit_kb_and_reviews(limit: int = 25) -> dict[str, Any]:
    """Comprehensive audit of Islamic/Aqeedah KB units, quarantined units, and Sharia review reports."""
    units_dir = ROOT / "knowledge_base" / "units"
    vague_reference_units: list[dict[str, Any]] = []
    missing_ref_type_units: list[str] = []
    domain_ref_mismatch: list[dict[str, Any]] = []

    for fp in sorted(units_dir.glob("*.json")):
        try:
            u = json.loads(fp.read_text(encoding="utf-8"))
        except Exception:
            continue
        dom = u.get("domain")
        if dom not in ("islamic_parenting", "aqeedah"):
            continue
        if "reference_type" not in u:
            missing_ref_type_units.append(fp.name)
        ref = str(u.get("reference_info") or "").strip()
        if not ref or ref == "كتاب إسلامي":
            vague_reference_units.append(
                {
                    "file": fp.name,
                    "id": u.get("id"),
                    "domain": dom,
                    "reference_info": ref,
                    "source_file": u.get("source_file"),
                    "title": u.get("title"),
                }
            )
        elif "HealthyChildren" in ref or "WHO Child Health" in ref:
            domain_ref_mismatch.append(
                {
                    "file": fp.name,
                    "id": u.get("id"),
                    "domain": dom,
                    "reference_info": ref,
                    "title": u.get("title"),
                }
            )

    # Verify the false positive in sharia_review_report_10-12_13-15.md against Sahih Muslim 2664
    muslim_2664_check = local_verify_hadith_citation(
        "قدر الله وما شاء فعل",
        "صحيح مسلم — حديث ٢٦٦٤",
    )

    quarantine_summary = local_quarantine_remediation_queue(limit=limit, domain_filter="islamic")
    return {
        "islamic_units_with_vague_or_empty_reference_info_count": len(vague_reference_units),
        "islamic_units_with_vague_or_empty_reference_info": vague_reference_units[:limit],
        "islamic_units_with_medical_reference_mismatch_count": len(domain_ref_mismatch),
        "islamic_units_with_medical_reference_mismatch": domain_ref_mismatch,
        "islamic_units_missing_reference_type_count": len(missing_ref_type_units),
        "sharia_review_10_12_verification": {
            "quote": "قدر الله وما شاء فعل",
            "lesson_file": "knowledge_base/curriculum/lessons/lesson_10-12_aqeedah_growth_03.json",
            "sahih_muslim_2664_verification": muslim_2664_check,
            "note": (
                "التقرير القديم `sharia_review_report_10-12_13-15.md` ادّعى خطأً أن عبارة "
                "«قدّر الله وما شاء فعل» لا أصل لها في الكتب الستة، بينما هي ثابتة حرفيًّا "
                "في صحيح مسلم (حديث ٢٦٦٤) وقد تم إسنادها في ملف الدرس بالفعل."
            ),
        },
        "quarantined_islamic_remediation_queue": quarantine_summary,
    }


# ── Provenance Upgrade Map & Classical Citation Verification ─────────────────

LIVE_PROVENANCE_UPGRADE_RULES: dict[str, dict[str, Any]] = {
    "0f0b0373-517a-42b4-a306-c295bc84e578": {
        "reference_info": "لمحات في تربية البنات — سليمان بن محمد الشدي (ص ٢)",
        "source_meta": {
            "source_title": "لمحات في تربية البنات",
            "source_author": "سليمان بن محمد الشدي",
        },
    },
    "0f8e1ff3-7aa9-4a2c-9a6d-c0c2475c2152": {
        "reference_info": "ركائز في تربية الأبناء — عبد الرزاق بن عبد المحسن البدر (ص ١٥)",
        "source_meta": {
            "source_title": "ركائز في تربية الأبناء",
            "source_author": "عبد الرزاق بن عبد المحسن البدر",
        },
    },
    "1c519127-2129-447d-bff6-6937524da1f8": {
        "reference_info": "ركائز في تربية الأبناء — عبد الرزاق بن عبد المحسن البدر (ص ٨)",
        "source_meta": {
            "source_title": "ركائز في تربية الأبناء",
            "source_author": "عبد الرزاق بن عبد المحسن البدر",
        },
    },
}

SOURCE_FILE_PROVENANCE_RULES: dict[str, dict[str, Any]] = {
    "Al_Minhaj_Al_Nabawi.pdf": {
        "reference_info": "منهج النبي محمد ﷺ في تربية الطفل — محمد علي ناصر مهدلي",
        "source_meta": {
            "source_title": "منهج النبي محمد ﷺ في تربية الطفل",
            "source_author": "محمد علي ناصر مهدلي",
        },
    },
    "Al_Hady_Al_Nabawi.pdf": {
        "reference_info": "كيف تربي ولدك (الهدي النبوي في تربية الأولاد) — ليلى بنت عبد الرحمن الجريبة",
        "source_meta": {
            "source_title": "كيف تربي ولدك (الهدي النبوي في تربية الأولاد)",
            "source_author": "ليلى بنت عبد الرحمن الجريبة",
        },
    },
}


def local_upgrade_live_provenance(dry_run: bool = True) -> dict[str, Any]:
    """Upgrade empty or generic ('كتاب إسلامي') reference_info & source_meta on live Islamic KB units.

    Strictly preserves `title`, `text_simplified`, `text_original`, and `keywords` so that
    `check_kb_fidelity.py` fingerprints and `review_en_parity.py` content_sha256 seals remain intact.
    """
    units_dir = ROOT / "knowledge_base" / "units"
    upgraded: list[dict[str, Any]] = []

    for fp in sorted(units_dir.glob("*.json")):
        try:
            u = json.loads(fp.read_text(encoding="utf-8"))
        except Exception:
            continue
        if u.get("domain") not in ("islamic_parenting", "aqeedah"):
            continue
        ref = str(u.get("reference_info") or "").strip()
        if ref and ref != "كتاب إسلامي":
            continue

        uid = str(u.get("id") or "")
        base_id = uid[:-4] if uid.endswith("__en") else uid
        src_file = str(u.get("source_file") or "")

        rule = LIVE_PROVENANCE_UPGRADE_RULES.get(base_id) or SOURCE_FILE_PROVENANCE_RULES.get(src_file)
        if not rule:
            continue

        old_ref = ref
        new_ref = rule["reference_info"]
        new_meta = dict(rule["source_meta"])
        u["reference_info"] = new_ref
        u["source_meta"] = new_meta

        if not dry_run:
            fp.write_text(json.dumps(u, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

        upgraded.append(
            {
                "file": fp.name,
                "id": uid,
                "old_reference_info": old_ref,
                "new_reference_info": new_ref,
                "source_meta": new_meta,
            }
        )

    return {
        "dry_run": dry_run,
        "upgraded_count": len(upgraded),
        "upgraded_units": upgraded,
    }


def local_verify_classical_citation(
    quote: str,
    book_id: int | None = None,
    author: str | None = None,
    remote: ShamelaRemoteClient | None = None,
) -> dict[str, Any]:
    """Verify a classical Islamic quote using local scripture guards and Shamela remote `shamela_verify_quote`."""
    cleaned_quote = (quote or "").strip()
    if not cleaned_quote:
        return {"ok": False, "error": "النص المقتبس فارغ."}

    scripture_scan = local_scan_text_scripture(cleaned_quote)
    remote_verification: dict[str, Any] | None = None
    client = remote or ShamelaRemoteClient()

    if get_valid_access_token():
        args: dict[str, Any] = {"quote": cleaned_quote}
        if book_id is not None:
            args["book_id"] = int(book_id)
        if author:
            args["author"] = str(author)
        try:
            remote_res = client.call_remote_tool("shamela_verify_quote", args)
            remote_verification = remote_res
        except Exception as exc:
            remote_verification = {"error": str(exc)}

    return {
        "ok": bool(scripture_scan.get("ok")),
        "quote": cleaned_quote,
        "book_id": book_id,
        "author": author,
        "local_scripture_scan": scripture_scan,
        "remote_shamela_verification": remote_verification,
    }


def verify_shamela_pack_citations(check_remote: bool = False) -> dict[str, Any]:
    """Verify all units in `ops/data/shamela_verified_units/manifest.json` and `scholarly_gems_pack.json`."""
    pack_dir = ROOT / "ops" / "data" / "shamela_verified_units"
    manifest_path = pack_dir / "manifest.json"
    gems_path = pack_dir / "scholarly_gems_pack.json"

    unit_results: list[dict[str, Any]] = []
    gem_results: list[dict[str, Any]] = []
    errors: list[str] = []

    if manifest_path.exists():
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        for item in manifest.get("units", []):
            rel_file = str(item.get("file") or item.get("path") or "")
            unit_fp = (ROOT / rel_file) if rel_file.startswith("ops/") else (pack_dir / rel_file)
            val = local_validate_kb_unit(str(unit_fp.relative_to(ROOT)))
            u_data = json.loads(unit_fp.read_text(encoding="utf-8"))
            s_meta = u_data.get("source_meta") or {}
            src_url = str(s_meta.get("source_url") or "")
            has_shamela_url = src_url.startswith(("https://shamela.link", "https://shamela.ws/book/"))
            ok = bool(val.get("valid")) and has_shamela_url
            if not ok:
                errors.append(f"Unit {item.get('id')} failed validation or missing Shamela URL")
            unit_results.append(
                {
                    "id": item.get("id"),
                    "file": rel_file,
                    "valid": val.get("valid"),
                    "has_shamela_url": has_shamela_url,
                    "source_url": s_meta.get("source_url"),
                    "errors": val.get("errors", []),
                }
            )

    if gems_path.exists():
        gems_pack = json.loads(gems_path.read_text(encoding="utf-8"))
        for g in gems_pack.get("gems", []):
            gid = g.get("gem_id", "")
            scan = local_scan_text_scripture(str(g.get("parent_gem_ar") or ""))
            has_url = str(g.get("shamela_url") or "").startswith("https://shamela.ws/book/")
            ok = bool(scan.get("ok")) and has_url and bool(g.get("shamela_book_id"))
            remote_res = None
            if check_remote and get_valid_access_token():
                remote_res = local_verify_classical_citation(
                    quote=str(g.get("excerpt_original") or ""),
                    book_id=g.get("shamela_book_id"),
                ).get("remote_shamela_verification")
            if not ok:
                errors.append(f"Gem {gid} failed scripture scan or missing Shamela metadata")
            gem_results.append(
                {
                    "gem_id": gid,
                    "ok": ok,
                    "shamela_book_id": g.get("shamela_book_id"),
                    "shamela_citation": g.get("shamela_citation"),
                    "violations_count": scan.get("violations_count", 0),
                    "remote_verification": remote_res,
                }
            )

    return {
        "all_valid": len(errors) == 0,
        "units_checked": len(unit_results),
        "gems_checked": len(gem_results),
        "errors": errors,
        "unit_results": unit_results,
        "gem_results": gem_results,
    }


# ── MCP Local Tool Definitions ───────────────────────────────────────────────

LOCAL_TOOLS: list[dict[str, Any]] = [
    {
        "name": "shamela_auth_status",
        "description": (
            "فحص حالة الاتصال والمصادقة (OAuth 2.1) مع خادم «وصلة الشاملة» (https://shamela.link/mcp) "
            "ومعرفة عدد الأدوات المتاحة."
        ),
        "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False},
    },
    {
        "name": "shamela_auth_start",
        "description": (
            "بدء عملية الربط والمصادقة (OAuth 2.1 PKCE) مع «وصلة الشاملة» (shamela.link/mcp). "
            "يسجّل العميل تلقائيًّا (application_type=native) ويولّد رابط تفويض جاهزًا للفتح في المتصفح."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "listen_seconds": {
                    "type": "integer",
                    "description": "عدد الثواني لانتظار رد المتصفح تلقائيًّا على المنفذ المحلي (0 = إرجاع الرابط فورًا دون انتظار).",
                    "default": 0,
                }
            },
            "additionalProperties": False,
        },
    },
    {
        "name": "shamela_auth_complete",
        "description": (
            "إكمال مصادقة OAuth 2.1 مع «وصلة الشاملة» عبر تمرير رابط العودة (Callback URL) "
            "أو رمز التفويض (`code`) بعد الموافقة في المتصفح."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "callback_url_or_code": {
                    "type": "string",
                    "description": "رابط العودة الكامل من شريط عنوان المتصفح (http://127.0.0.1:28971/callback?code=...) أو قيمة code.",
                }
            },
            "required": ["callback_url_or_code"],
            "additionalProperties": False,
        },
    },
    {
        "name": "shamela_call_remote",
        "description": (
            "استدعاء أي أداة من أدوات خادم «وصلة الشاملة» (https://shamela.link/mcp) مباشرةً بالاسم والمعاملات، "
            "أو عرض قائمة الأدوات الـ 34 المتاحة في الخادم عند تمرير `tool_name='__list__'`. "
            "مفيد حتى لو تم إكمال تسجيل الدخول أثناء الجلسة الحالية."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "tool_name": {
                    "type": "string",
                    "description": "اسم الأداة في خادم الشاملة (أو `__list__` لعرض كل أدوات الشاملة ومخططاتها).",
                },
                "arguments": {
                    "type": "object",
                    "description": "معاملات الأداة بصيغة JSON object.",
                    "default": {},
                },
            },
            "required": ["tool_name"],
            "additionalProperties": False,
        },
    },
    {
        "name": "tg_search_hadith",
        "description": (
            "البحث في فهرس الأحاديث المحلي المعتمد في Tutor Guardian (صحيح البخاري 7554 حديثًا + صحيح مسلم 3016 "
            "حديثًا بترقيم فؤاد عبد الباقي + الكتب الخمسة للكشف) وإرجاع صيغة العزو المعتمدة في التطبيق."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "query": {"type": "string", "description": "جزء من متن الحديث للبحث عنه بالعربية."},
                "max_results": {"type": "integer", "default": 10},
                "include_others": {"type": "boolean", "default": True},
            },
            "required": ["query"],
            "additionalProperties": False,
        },
    },
    {
        "name": "tg_verify_hadith_citation",
        "description": (
            "التحقق الصارم من مطابقة متن الحديث ورقمه لطبعة الصحيحين المعتمدة في Tutor Guardian "
            "(`صحيح البخاري — حديث ...` أو `صحيح مسلم — حديث ...`)."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "text": {"type": "string", "description": "نص الحديث المقتبس."},
                "source": {"type": "string", "description": "الإسناد مثل: صحيح مسلم — حديث ٢٦٦٤"},
            },
            "required": ["text", "source"],
            "additionalProperties": False,
        },
    },
    {
        "name": "tg_verify_quran_quote",
        "description": (
            "التحقق من مطابقة آية قرآنية لرسم المصحف الشريف في التطبيق وتحديد اسم السورة ورقم الآية."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "text": {"type": "string", "description": "النص القرآني المقتبس."},
                "surah_name": {"type": "string", "description": "اختياري: اسم السورة للتحقق من صحة العزو."},
                "ayah_number": {"type": "integer", "description": "اختياري: رقم الآية للتحقق من صحة العزو."},
            },
            "required": ["text"],
            "additionalProperties": False,
        },
    },
    {
        "name": "tg_scan_text_scripture",
        "description": (
            "فحص أي نص حر (ملخص درس، قصة، بطاقة، وحدة معرفة) عبر حارس النصوص الشرعية `scripture_scan.py` "
            "لاكتشاف أي اقتباس حديثي أو قرآني غير مسند أو خارج الصحيحين."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "text": {"type": "string", "description": "النص العربي المراد فحصه."}
            },
            "required": ["text"],
            "additionalProperties": False,
        },
    },
    {
        "name": "tg_validate_kb_unit",
        "description": (
            "فحص شامل لوحدة معرفة (Knowledge Unit JSON أو مسار ملف) مقابل مخطط JSON، ونقاء الحروف (CJK)، "
            "وحارس الآيات والأحاديث (`scripture_scan`)، وحارس أمانة النقل عن المصدر (`check_kb_fidelity`)."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "unit": {
                    "type": "object",
                    "description": "كائن JSON لوحدة المعرفة (أو مرّر `path` بدلًا منه).",
                },
                "path": {
                    "type": "string",
                    "description": "مسار ملف وحدة المعرفة نسبيًّا لجذر المشروع.",
                },
            },
            "additionalProperties": False,
        },
    },
    {
        "name": "tg_quarantine_remediation_queue",
        "description": (
            "عرض قائمة وحدات المعرفة الإسلامية المحجورة في `ops/data/kb_fidelity/quarantined.json` "
            "مرتبةً حسب الأكثر استرجاعًا في الإنتاج، لإعادة بنائها بمصادر محققة من «وصلة الشاملة»."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "limit": {"type": "integer", "default": 20},
                "domain_filter": {"type": "string", "default": "islamic"},
            },
            "additionalProperties": False,
        },
    },
    {
        "name": "tg_verify_classical_citation",
        "description": (
            "التحقق المزدوج من نص تراثي أو شرح حديثي: يفحص الآيات والأحاديث المضمّنة فيه عبر حراس Tutor Guardian "
            "المحليين، ويتحقق من نسبة النص في كتب «وصلة الشاملة» (`shamela_verify_quote`)."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "quote": {"type": "string", "description": "النص أو الاقتباس المراد التحقق منه."},
                "book_id": {"type": "integer", "description": "اختياري: معرّف الكتاب في الشاملة."},
                "author": {"type": "string", "description": "اختياري: اسم المؤلف."},
            },
            "required": ["quote"],
            "additionalProperties": False,
        },
    },
    {
        "name": "tg_upgrade_live_provenance",
        "description": (
            "ترقية حقلَي `reference_info` و`source_meta` للوحدات الإسلامية الحية التي تحمل عزوًا فارغًا أو عامًّا "
            "(«كتاب إسلامي») دون المساس بالنص أو البصمات (`check_kb_fidelity` / `review_en_parity`)."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "dry_run": {
                    "type": "boolean",
                    "default": True,
                    "description": "إذا كان true يعرض التغييرات دون كتابتها على القرص.",
                }
            },
            "additionalProperties": False,
        },
    },
]


class HybridShamelaMCPBridge:
    """Stdio MCP server combining local Tutor Guardian scripture guards with remote Shamela Link MCP."""

    def __init__(self, remote: ShamelaRemoteClient | None = None) -> None:
        self.remote = remote or ShamelaRemoteClient()

    def get_all_tools(self) -> list[dict[str, Any]]:
        tools = list(LOCAL_TOOLS)
        local_names = {t["name"] for t in tools}
        for rt in self.remote.list_remote_tools():
            rname = rt.get("name")
            if rname and rname not in local_names:
                tools.append(rt)
        return tools

    def dispatch_tool(self, name: str, arguments: dict[str, Any]) -> dict[str, Any]:
        if name == "shamela_auth_status":
            tok = _read_first_json(f"{SERVER_NAME}.json")
            client = _read_first_json(f"{SERVER_NAME}.client.json")
            pending = _read_first_json(f"{SERVER_NAME}.pending_pkce.json")
            valid_tok = get_valid_access_token()
            remote_tools = self.remote.list_remote_tools(force=True) if valid_tok else []
            status_payload: dict[str, Any] = {
                "authenticated": bool(valid_tok),
                "endpoint": SHAMELA_MCP_URL,
                "client_registered": bool(client and client.get("client_id")),
                "client_id": client.get("client_id") if client else None,
                "token_expires_at": tok.get("expires_at") if tok else None,
                "remote_tools_discovered": len(remote_tools),
                "remote_tool_names": [t.get("name") for t in remote_tools],
                "local_tg_tools_count": len(LOCAL_TOOLS),
            }
            if not valid_tok and pending and pending.get("authorization_url"):
                status_payload["pending_authorization_url"] = pending["authorization_url"]
                status_payload["next_step"] = (
                    "افتح الرابط في `pending_authorization_url` وسجّل الدخول ووافق، "
                    "أو استدعِ `shamela_auth_start`."
                )
            return self._ok(status_payload)

        if name == "shamela_auth_start":
            listen_sec = int(arguments.get("listen_seconds") or 0)
            pending = create_authorization_request()
            if listen_sec > 0:
                cb_res = run_oauth_callback_listener(listen_seconds=listen_sec)
                remote_tools = self.remote.list_remote_tools(force=True) if cb_res.get("ok") else []
                return self._ok(
                    {
                        "authorization_url": pending["authorization_url"],
                        "callback_result": cb_res,
                        "remote_tools_unlocked": len(remote_tools),
                    }
                )
            return self._ok(
                {
                    "authorization_url": pending["authorization_url"],
                    "redirect_uri": pending["redirect_uri"],
                    "instructions_ar": (
                        "1. افتح رابط `authorization_url` في متصفحك وسجّل الدخول في وصلة الشاملة واضغط «أذَن» (Allow).\n"
                        "2. إذا كان المستمع المحلي يعمل ستُحفظ الجلسة تلقائيًّا؛ وإلا انسخ رابط العودة من شريط عنوان "
                        "المتصفح (`http://127.0.0.1:28971/callback?code=...`) ومرّره إلى أداة `shamela_auth_complete`."
                    ),
                }
            )

        if name == "shamela_auth_complete":
            code_or_url = str(arguments.get("callback_url_or_code") or "")
            tok = exchange_code_for_tokens(code_or_url)
            remote_tools = self.remote.list_remote_tools(force=True)
            return self._ok(
                {
                    "authenticated": True,
                    "expires_in": tok.get("expires_in"),
                    "remote_tools_count": len(remote_tools),
                    "remote_tools": [t.get("name") for t in remote_tools],
                }
            )

        if name == "shamela_call_remote":
            target_tool = str(arguments.get("tool_name") or "").strip()
            if target_tool == "__list__":
                rtools = self.remote.list_remote_tools(force=True)
                return self._ok({"count": len(rtools), "tools": rtools})
            sub_args = arguments.get("arguments") or {}
            res = self.remote.call_remote_tool(target_tool, sub_args)
            if isinstance(res, dict) and "content" in res:
                return res
            return self._ok(res)

        if name == "tg_search_hadith":
            return self._ok(
                local_search_hadith(
                    query=str(arguments.get("query") or ""),
                    max_results=int(arguments.get("max_results") or 10),
                    include_others=bool(arguments.get("include_others", True)),
                )
            )

        if name == "tg_verify_hadith_citation":
            return self._ok(
                local_verify_hadith_citation(
                    text=str(arguments.get("text") or ""),
                    source=str(arguments.get("source") or ""),
                )
            )

        if name == "tg_verify_quran_quote":
            ayah_arg = arguments.get("ayah_number")
            return self._ok(
                local_verify_quran_quote(
                    text=str(arguments.get("text") or ""),
                    surah_name=arguments.get("surah_name"),
                    ayah_number=int(ayah_arg) if ayah_arg is not None else None,
                )
            )

        if name == "tg_scan_text_scripture":
            return self._ok(local_scan_text_scripture(str(arguments.get("text") or "")))

        if name == "tg_validate_kb_unit":
            target = arguments.get("unit") or arguments.get("path")
            if not target:
                return self._err("مرّر إما كائن `unit` أو مسار `path`.")
            return self._ok(local_validate_kb_unit(target))

        if name == "tg_quarantine_remediation_queue":
            return self._ok(
                local_quarantine_remediation_queue(
                    limit=int(arguments.get("limit") or 20),
                    domain_filter=str(arguments.get("domain_filter") or "islamic"),
                )
            )

        if name == "tg_verify_classical_citation":
            bid = arguments.get("book_id")
            return self._ok(
                local_verify_classical_citation(
                    quote=str(arguments.get("quote") or ""),
                    book_id=int(bid) if bid is not None else None,
                    author=arguments.get("author"),
                    remote=self.remote,
                )
            )

        if name == "tg_upgrade_live_provenance":
            return self._ok(
                local_upgrade_live_provenance(
                    dry_run=bool(arguments.get("dry_run", True)),
                )
            )

        # Forward to remote shamela.link/mcp tool
        res = self.remote.call_remote_tool(name, arguments)
        if isinstance(res, dict) and "content" in res:
            return res
        return self._ok(res)

    @staticmethod
    def _ok(payload: Any) -> dict[str, Any]:
        text = payload if isinstance(payload, str) else json.dumps(payload, ensure_ascii=False, indent=2)
        return {"content": [{"type": "text", "text": text}], "isError": False}

    @staticmethod
    def _err(message: str) -> dict[str, Any]:
        return {"content": [{"type": "text", "text": message}], "isError": True}

    def handle_rpc(self, msg: dict[str, Any]) -> dict[str, Any] | None:
        method = msg.get("method", "")
        msg_id = msg.get("id")
        params = msg.get("params") or {}

        # Notifications have no id and expect no response
        if msg_id is None:
            return None

        try:
            if method == "initialize":
                client_proto = params.get("protocolVersion") or MCP_PROTOCOL_VERSION
                return {
                    "jsonrpc": "2.0",
                    "id": msg_id,
                    "result": {
                        "protocolVersion": client_proto,
                        "capabilities": {"tools": {"listChanged": True}},
                        "serverInfo": {
                            "name": "tutor-guardian-shamela-mcp",
                            "version": "1.0.0",
                        },
                    },
                }
            if method == "ping":
                return {"jsonrpc": "2.0", "id": msg_id, "result": {}}
            if method == "tools/list":
                return {
                    "jsonrpc": "2.0",
                    "id": msg_id,
                    "result": {"tools": self.get_all_tools()},
                }
            if method == "resources/list":
                return {"jsonrpc": "2.0", "id": msg_id, "result": {"resources": []}}
            if method == "prompts/list":
                return {"jsonrpc": "2.0", "id": msg_id, "result": {"prompts": []}}
            if method == "tools/call":
                tname = str(params.get("name") or "")
                targs = params.get("arguments") or {}
                res = self.dispatch_tool(tname, targs)
                return {"jsonrpc": "2.0", "id": msg_id, "result": res}

            return {
                "jsonrpc": "2.0",
                "id": msg_id,
                "error": {"code": -32601, "message": f"Method not found: {method}"},
            }
        except Exception as exc:
            if method == "tools/call":
                return {
                    "jsonrpc": "2.0",
                    "id": msg_id,
                    "result": self._err(str(exc)),
                }
            return {
                "jsonrpc": "2.0",
                "id": msg_id,
                "error": {"code": -32000, "message": str(exc)},
            }

    def serve_stdio(self) -> int:
        for raw_line in sys.stdin:
            line = raw_line.strip()
            if not line:
                continue
            try:
                msg = json.loads(line)
            except json.JSONDecodeError:
                continue
            resp = self.handle_rpc(msg)
            if resp is not None:
                sys.stdout.write(json.dumps(resp, ensure_ascii=False) + "\n")
                sys.stdout.flush()
        return 0


# ── CLI Entrypoint ───────────────────────────────────────────────────────────


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(
        description="Shamela Link MCP Bridge & Tutor Guardian Scripture Guard CLI"
    )
    sub = ap.add_subparsers(dest="cmd")

    sub.add_parser("bridge", help="Run as an MCP stdio server (for Antigravity mcp_config.json)")
    sub.add_parser("status", help="Show OAuth & MCP connection status")

    ap_auth = sub.add_parser("auth", help="Start OAuth 2.1 PKCE login flow for shamela.link/mcp")
    ap_auth.add_argument("--listen-seconds", type=int, default=0, help="Listen on 127.0.0.1:28971 for callback")
    ap_auth.add_argument("--port", type=int, default=DEFAULT_CALLBACK_PORT)

    ap_comp = sub.add_parser("complete", help="Complete OAuth 2.1 flow with callback URL or code")
    ap_comp.add_argument("callback_url_or_code", help="Callback URL or authorization code")

    sub.add_parser("tools", help="List all available MCP tools (local + remote Shamela)")

    ap_call = sub.add_parser("call", help="Call any local or remote tool")
    ap_call.add_argument("tool_name", help="Tool name")
    ap_call.add_argument("json_args", nargs="?", default="{}", help="JSON arguments object")

    ap_audit = sub.add_parser("audit-kb", help="Audit Islamic KB units, quarantined units, and Sharia reports")
    ap_audit.add_argument("--limit", type=int, default=25)
    ap_audit.add_argument("--out", type=str, default="", help="Optional path to write JSON report")

    ap_upg = sub.add_parser("upgrade-live-provenance", help="Upgrade empty/generic reference_info on live Islamic KB units")
    ap_upg.add_argument("--apply", action="store_true", help="Write changes to disk (default is dry-run)")

    ap_ver = sub.add_parser("verify-citations", help="Verify all Shamela verified units and scholarly gems")
    ap_ver.add_argument("--remote", action="store_true", help="Also call shamela_verify_quote remotely")

    args = ap.parse_args(argv)
    bridge = HybridShamelaMCPBridge()

    if args.cmd == "bridge":
        return bridge.serve_stdio()

    if args.cmd in (None, "status"):
        res = bridge.dispatch_tool("shamela_auth_status", {})
        print(res["content"][0]["text"])
        return 0

    if args.cmd == "auth":
        pending = create_authorization_request(callback_port=args.port)
        public_pending = {
            "client_id": pending["client_id"],
            "redirect_uri": pending["redirect_uri"],
            "authorization_url": pending["authorization_url"],
        }
        print(json.dumps(public_pending, ensure_ascii=False, indent=2))
        if args.listen_seconds > 0:
            cb = run_oauth_callback_listener(callback_port=args.port, listen_seconds=args.listen_seconds)
            print(json.dumps(cb, ensure_ascii=False, indent=2))
            return 0 if cb.get("ok") else 1
        return 0

    if args.cmd == "complete":
        res = bridge.dispatch_tool("shamela_auth_complete", {"callback_url_or_code": args.callback_url_or_code})
        print(res["content"][0]["text"])
        return 0 if not res.get("isError") else 1

    if args.cmd == "tools":
        tools = bridge.get_all_tools()
        print(json.dumps({"count": len(tools), "tools": tools}, ensure_ascii=False, indent=2))
        return 0

    if args.cmd == "call":
        parsed_args = json.loads(args.json_args)
        res = bridge.dispatch_tool(args.tool_name, parsed_args)
        print(res["content"][0]["text"])
        return 0 if not res.get("isError") else 1

    if args.cmd == "audit-kb":
        report = audit_kb_and_reviews(limit=args.limit)
        text = json.dumps(report, ensure_ascii=False, indent=2)
        if args.out:
            out_path = Path(args.out)
            out_path.parent.mkdir(parents=True, exist_ok=True)
            out_path.write_text(text + "\n", encoding="utf-8")
        print(text)
        return 0

    if args.cmd == "upgrade-live-provenance":
        res = local_upgrade_live_provenance(dry_run=not args.apply)
        print(json.dumps(res, ensure_ascii=False, indent=2))
        return 0

    if args.cmd == "verify-citations":
        res = verify_shamela_pack_citations(check_remote=args.remote)
        print(json.dumps(res, ensure_ascii=False, indent=2))
        return 0 if res.get("all_valid") else 1

    return 0


if __name__ == "__main__":
    sys.exit(main())
