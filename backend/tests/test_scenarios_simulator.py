"""Tests for the «5 مواقف في بيتنا» interactive parenting simulator (/scenarios).

Verifies:
1. HTTP 200 on GET and HEAD (/scenarios, /scenarios?lang=en, /ui/scenarios.html),
   plus prominent invite cards from / and /go and sitemap inclusion.
2. Zero server-side storage / zero LLM cost (client-side deterministic engine).
3. All 5 everyday home scenarios, 3 response styles each, live 0–100 meters,
   2-line warm whisper, downloadable <canvas> card, and tracked CTA
   https://tg-api.alsaba.cloud/go?ref=SIM01 (end-to-end SIM01 claimable).
4. Sharia, anonymity, copy, third-party isolation, and security header guards:
   zero faces/people/emojis, zero founder identifiers, zero reward promises.
"""
from __future__ import annotations

import html as _html
import re

import pytest
from fastapi.testclient import TestClient

from app.db.init_db import get_conn
from app.main import app

_NGINX_PEER = ("172.18.0.5", 50000)

# Unicode ranges covering human/face/hand emojis — never allowed on /scenarios.
_FACE_OR_PERSON_EMOJI_RE = re.compile(
    "[\U0001F600-\U0001F64F"  # emoticons / faces
    "\U0001F910-\U0001F93F"   # supplemental faces / gestures
    "\U0001F970-\U0001F97A"   # warm/pleading faces
    "\U0001F466-\U0001F487"   # boys, girls, men, women, family
    "\U0001F9D1-\U0001F9DF]"  # person/child/elder symbols
)

_FORBIDDEN_WORDS_RE = re.compile(
    r"أجر|ثواب|حسنات|مكافأة|مكافآت|جائزة|جوائز|\brewards?\b|\bprizes?\b|"
    r"[\w.+-]+@(?:gmail|yahoo|hotmail|outlook)\.com",
    re.IGNORECASE,
)


@pytest.fixture
def client():
    with TestClient(app, client=_NGINX_PEER) as c:
        yield c


def test_scenarios_get_and_head_return_200_with_security_headers(client):
    r_get = client.get("/scenarios")
    assert r_get.status_code == 200
    assert r_get.headers["content-type"].startswith("text/html")
    assert "accept-language" in r_get.headers.get("vary", "").lower()
    assert "{{" not in r_get.text

    # Security headers enforced on /scenarios
    assert r_get.headers["x-content-type-options"] == "nosniff"
    assert r_get.headers["x-frame-options"] == "SAMEORIGIN"
    assert r_get.headers["referrer-policy"] == "strict-origin-when-cross-origin"
    assert "max-age=" in r_get.headers["strict-transport-security"]
    assert "camera=()" in r_get.headers["permissions-policy"]
    assert "frame-ancestors 'self'" in r_get.headers["content-security-policy"]

    # HEAD (used by curl -I) must also answer 200 cleanly
    r_head = client.head("/scenarios")
    assert r_head.status_code == 200
    assert r_head.headers["x-content-type-options"] == "nosniff"

    # Static template path renders cleanly without raw placeholders
    r_ui = client.get("/ui/scenarios.html")
    assert r_ui.status_code == 200
    assert "{{" not in r_ui.text


def test_scenarios_arabic_and_english_initial_render(client):
    ar = client.get("/scenarios").text
    assert '<html lang="ar" dir="rtl">' in ar
    assert "5 مواقف في بيتنا — قرار واحد يغيّر يوم طفلك" in ar
    assert '<link rel="canonical" href="http://testserver/scenarios">' in ar

    en = client.get("/scenarios", params={"lang": "en"}).text
    assert '<html lang="en" dir="ltr">' in en
    assert "5 Moments at Home" in en
    assert '<link rel="canonical" href="http://testserver/scenarios?lang=en">' in en

    en_hdr = client.get("/scenarios", headers={"accept-language": "en-US,en;q=0.9"}).text
    assert '<html lang="en" dir="ltr">' in en_hdr


def test_scenarios_has_all_five_moments_meters_canvas_and_tracked_cta(client):
    html = client.get("/scenarios").text

    # 5 required home scenarios in Arabic & English inside the client-side engine
    for phrase in (
        "لحظة سحب الشاشة أو التابلت ونوبة البكاء والغضب",
        "طفلك كسر شيئًا في البيت وأنكر خوفًا من العقاب",
        "شجار وغيرة حادة بين الأخوين على لعبة واحدة",
        "رفض النوم والمماطلة المتكررة آخر الليل",
        "سؤال فطري كبير ومفاجئ من الطفل على العشاء",
        "Putting the Tablet Away",
        "Breaking Something at Home",
        "Between Siblings Over One Toy",
        "Bedtime Refusal",
        "Wonder Question at Dinner",
    ):
        assert phrase in html, phrase

    # Two live 0–100 meters + 2-line warm whisper + downloadable PNG canvas
    assert "رصيد الأمان النفسي والصدق" in html
    assert "الهدوء والتعاون في البيت" in html
    assert 'id="meter-safety"' in html and 'max="100"' in html
    assert 'id="meter-calm"' in html and 'max="100"' in html
    assert "همسة تربوية دافئة" in html
    assert '<canvas id="result-canvas" width="1080" height="1350"' in html
    assert "بطاقة أسلوب بيتنا التربوي" in html

    # Exact tracked install CTA required
    assert 'href="https://tg-api.alsaba.cloud/go?ref=SIM01"' in html
    assert "حمّل تطبيق المربّي مجانًا بالكامل لوجه الله — بلا إعلانات ولا اشتراكات" in html


def test_scenarios_has_zero_faces_zero_personal_names_and_zero_third_party_loads(client):
    html = client.get("/scenarios").text

    # No Noor face symbols, no face/person emojis, no founder names or reward claims
    assert "noor-happy" not in html
    assert "noor-reading" not in html
    assert not _FACE_OR_PERSON_EMOJI_RE.search(html)
    m = _FORBIDDEN_WORDS_RE.search(html)
    assert not m, f"forbidden term found: {m.group(0)}"

    # Self-hosted fonts only; no external scripts, stylesheets, images, or iframes
    stripped = re.sub(r'<link rel="(?:canonical|alternate)"[^>]*>', "", html)
    assert not re.search(
        r'<(?:link|script|img|iframe)[^>]+(?:src|href)="(?:https?:)?//', stripped
    )
    for host in ("fonts.googleapis", "cdn.tailwindcss", "cdnjs", "jsdelivr"):
        assert host not in html


def test_scenarios_writes_nothing_to_server_database(client, monkeypatch):
    from app.db import init_db

    real_get_conn = init_db.get_conn
    writes: list[str] = []

    def traced_conn():
        conn = real_get_conn()
        conn.set_trace_callback(
            lambda sql: writes.append(sql)
            if sql.lstrip().upper().startswith(("INSERT", "UPDATE", "DELETE")) else None
        )
        return conn

    monkeypatch.setattr(init_db, "get_conn", traced_conn)
    assert client.get("/scenarios").status_code == 200
    assert client.get("/scenarios?lang=en").status_code == 200
    assert writes == []


def test_landing_page_links_prominently_to_scenarios_and_sitemap_lists_it(client):
    home_ar = client.get("/").text
    assert 'id="scenarios-invite"' in home_ar
    assert 'href="/scenarios"' in home_ar

    home_en = client.get("/go?lang=en").text
    assert 'id="scenarios-invite"' in home_en
    assert 'href="/scenarios?lang=en"' in home_en

    sitemap = client.get("/sitemap.xml").text
    assert "/scenarios</loc>" in sitemap


def test_sim01_tracked_link_attributes_clicks_and_installs_end_to_end(client):
    ip_hdr = {"cf-connecting-ip": "203.0.113.199"}
    r = client.get("/go", params={"ref": "SIM01"}, headers=ip_hdr)
    assert r.status_code == 200
    body = _html.unescape(r.text)
    assert "referrer=ref_SIM01%26utm_source%3Dscenarios%255Fsim%26utm_medium%3Dweb%26utm_campaign%3DSIM01" in body

    conn = get_conn()
    try:
        clicks = [(row["ip"], row["code"]) for row in conn.execute("SELECT ip, code FROM referral_clicks")]
    finally:
        conn.close()
    assert ("203.0.113.199", "SIM01") in clicks

    # And when the Android app installs from SIM01, POST /api/referral/claim succeeds (not 404)
    tok = client.post("/api/chat/sessions", json={"device_id": "sim01-new-device"}).json()["token"]
    claim = client.post(
        "/api/referral/claim",
        json={"code": "SIM01"},
        headers={"Authorization": f"Bearer {tok}"},
    )
    assert claim.status_code == 200
    assert claim.json()["ok"] is True
