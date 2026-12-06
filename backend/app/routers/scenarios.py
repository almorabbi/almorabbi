"""Public interactive parenting simulator — «5 مواقف في بيتنا».

Client-side deterministic parenting simulator ($0 API/LLM cost, zero server
storage of visitor choices or personal data). Supports Arabic (RTL) and
English (LTR) both on initial render and via instant client-side switching,
and links to the tracked install landing `/go?ref=SIM01`.

Routes:
  GET, HEAD /scenarios
  GET /ui/scenarios.html (renders template so raw placeholders are never exposed)
"""
from __future__ import annotations

import html
from pathlib import Path

from fastapi import APIRouter, Request
from fastapi.responses import HTMLResponse

from app.routers.web import _abs, landing_language
from app.services.attribution import cache_control

router = APIRouter(tags=["web"])

_TEMPLATE = Path(__file__).resolve().parents[3] / "frontend" / "scenarios.html"
_OG_IMAGE_AR = "/ui/assets/og_noor.png"
_OG_IMAGE_EN = "/ui/assets/og_noor_en.png"

_META = {
    "ar": {
        "dir": "rtl",
        "locale": "ar_AR",
        "alt_locale": "en_US",
        "site_name": "المربّي",
        "title": "5 مواقف في بيتنا — قرار واحد يغيّر يوم طفلك | المربّي",
        "desc": (
            "تجربة تربوية تفاعلية مجانية في دقيقة واحدة: 5 مواقف بيتية يومية "
            "لاختبار أثر كلماتنا في رصيد الأمان النفسي والهدوء في البيت — "
            "مجانًا بالكامل لوجه الله بلا إعلانات ولا اشتراكات وبخصوصية تامة."
        ),
        "og_alt": "فانوس ورقي مضيء وتلال من الورق المقصوص بألوان نور والقناديل",
    },
    "en": {
        "dir": "ltr",
        "locale": "en_US",
        "alt_locale": "ar_AR",
        "site_name": "Al-Morabbi",
        "title": "5 Moments at Home — One Choice Changes Your Child's Day | Al-Morabbi",
        "desc": (
            "A free 1-minute interactive parenting experience: 5 everyday home "
            "moments showing how our words shape emotional safety and calm at home — "
            "100% free, no ads, no subscriptions, and zero data stored."
        ),
        "og_alt": "A glowing paper-cut lantern above layered emerald paper hills",
    },
}


@router.get("/scenarios", response_class=HTMLResponse)
@router.get("/ui/scenarios.html", response_class=HTMLResponse, include_in_schema=False)
def scenarios_page(request: Request) -> HTMLResponse:
    """Render the zero-cost client-side 5 Home Scenarios interactive experience."""
    lang = landing_language(request)
    if lang not in _META:
        lang = "ar"
    meta = _META[lang]

    if not _TEMPLATE.is_file():
        return HTMLResponse("<h1>المربّي — الصفحة تحت التحديث</h1>", status_code=503)

    doc = _TEMPLATE.read_text(encoding="utf-8")
    raw_url = str(request.url)
    alt_ar = _abs(raw_url, "/scenarios")
    alt_en = _abs(raw_url, "/scenarios?lang=en")
    canonical = alt_en if lang == "en" else alt_ar
    og_img = _abs(raw_url, _OG_IMAGE_EN if lang == "en" else _OG_IMAGE_AR)

    replacements = (
        ("{{HTML_LANG}}", lang),
        ("{{HTML_DIR}}", meta["dir"]),
        ("{{PAGE_TITLE}}", meta["title"]),
        ("{{PAGE_DESC}}", meta["desc"]),
        ("{{OG_SITE_NAME}}", meta["site_name"]),
        ("{{OG_LOCALE}}", meta["locale"]),
        ("{{OG_ALT_LOCALE}}", meta["alt_locale"]),
        ("{{OG_IMAGE}}", og_img),
        ("{{OG_IMAGE_ALT}}", meta["og_alt"]),
        ("{{CANONICAL_URL}}", canonical),
        ("{{ALT_AR_URL}}", alt_ar),
        ("{{ALT_EN_URL}}", alt_en),
    )
    for key, val in replacements:
        doc = doc.replace(key, html.escape(val))

    headers = {
        "Vary": "Accept-Language",
        "Cache-Control": cache_control(request.query_params),
    }
    return HTMLResponse(content=doc, status_code=200, headers=headers)


@router.head("/scenarios", response_class=HTMLResponse, include_in_schema=False)
def scenarios_head(request: Request) -> HTMLResponse:
    """HEAD support for curl -I health/readiness probes."""
    if not _TEMPLATE.is_file():
        return HTMLResponse(content="", status_code=503)
    return HTMLResponse(
        content="",
        status_code=200,
        headers={
            "Vary": "Accept-Language",
            "Cache-Control": cache_control(request.query_params),
        },
    )
