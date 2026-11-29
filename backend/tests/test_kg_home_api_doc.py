"""MOBILE_API.md §13 documents every «روضة البيت» endpoint (same rule as §11:
the app is written from that document, so a route missing there is a route the
app will not call). Skips in the backend-only image, which ships no docs."""
import re
from pathlib import Path

import pytest

from app.routers.kg_home import print_router, router

DOC = Path(__file__).resolve().parents[2] / "MOBILE_API.md"
pytestmark = pytest.mark.skipif(not DOC.exists(), reason="MOBILE_API.md not present (backend-only image)")


def _routes():
    for prefix, r in (("/api", router), ("", print_router)):
        for route in r.routes:
            for method in sorted(route.methods - {"HEAD", "OPTIONS"}):
                yield method, prefix + route.path


@pytest.mark.parametrize("method,path", list(_routes()))
def test_every_endpoint_is_in_the_contract(method, path):
    text = DOC.read_text(encoding="utf-8")
    assert re.search(re.escape(f"{method} {path}") + r"(?![\w/{-])", text), f"{method} {path} missing from §13"


def test_the_flag_and_the_error_codes_are_documented():
    text = DOC.read_text(encoding="utf-8")
    for needle in ("KG_HOME_ENABLED", "kg_home_enabled", "kg_home_disabled", "not_enrolled", "week_not_found",
                   "unknown_item", "worksheets_url", "docs/kg_home/manifest.json",
                   "letter_sound_audio", "letter_name_audio", "word_cards", "letter_video"):
        assert needle in text, needle
