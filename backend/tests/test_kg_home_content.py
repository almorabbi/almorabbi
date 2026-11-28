"""«روضة البيت»: the shipped content passes its guard, the guard has teeth, and
the generated worksheets say what they draw.

The guard (ops/tools/kg_home/check_kg_home.py) is the same command the
pre-commit hook and CI run. Skips in the backend-only image, which ships
neither ops/ nor the mobile assets the guard compares against.
"""
import importlib.util
import re
import subprocess
import sys
from pathlib import Path

import pytest

from app.services import kg_sheets

ROOT = Path(__file__).resolve().parents[2]
TOOL = ROOT / "ops" / "tools" / "kg_home" / "check_kg_home.py"
needs_repo = pytest.mark.skipif(not TOOL.exists() or not (ROOT / "mobile" / "assets" / "data" / "quran.json").exists(),
                                reason="needs ops/ and mobile assets (not in the backend-only image)")


@needs_repo
def test_shipped_content_passes_the_guard_and_the_guard_self_tests():
    r = subprocess.run([sys.executable, str(TOOL)], capture_output=True, text=True, cwd=ROOT)
    assert r.returncode == 0, r.stdout[-2000:] + r.stderr[-1000:]
    assert "KG_HOME OK" in r.stdout and "errors=0" in r.stdout


@needs_repo
def test_the_guard_catches_every_planted_fault():
    r = subprocess.run([sys.executable, str(TOOL), "--selftest"], capture_output=True, text=True, cwd=ROOT)
    assert r.returncode == 0, r.stdout
    assert r.stdout.count("✓") >= 9 and "✗" not in r.stdout


@needs_repo
def test_no_week_ships_unreviewed_and_the_sequence_is_sound():
    spec = importlib.util.spec_from_file_location("kg_scope", TOOL.parent / "scope.py")
    sys.path.insert(0, str(TOOL.parent))
    try:
        scope = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(scope)
        weeks = scope.build(str(ROOT))
    finally:
        sys.path.remove(str(TOOL.parent))
    assert len(weeks) == 72 and sum(1 for w in weeks.values() if w["kind"] == "teach") == 60
    assert sorted(scope.L1_LETTERS) == sorted(scope.LETTER_NAMES) and len(scope.L1_LETTERS) == 28
    import json
    for path in sorted((ROOT / "knowledge_base" / "curriculum" / "kg_home").glob("kg*-w*.json")):
        doc = json.loads(path.read_text(encoding="utf-8"))
        assert doc["provenance"]["validated"] and doc["provenance"]["reviewed"], path.name


def _shapes(html: str) -> int:
    return html.count('<svg class="shp"')


def test_counting_sheets_draw_exactly_what_their_key_says():
    digits = str.maketrans("٠١٢٣٤٥٦٧٨٩", "0123456789")
    for seed in range(1, 25):
        sheet = {"id": f"t-{seed}", "type": "count_match", "title": "t", "params": {"max": 10, "seed": seed}}
        built = kg_sheets.build(sheet)
        rows = re.findall(r'<div class="row">(.*?)</div>', built["tasks"][0], re.S)
        key = [int(x) for x in re.findall(r"\d+", built["answers"][0].translate(digits))]
        assert [_shapes(r) for r in rows] == key


def test_sums_on_the_sheets_match_their_key():
    digits = str.maketrans("٠١٢٣٤٥٦٧٨٩", "0123456789")
    for kind in ("add", "sub", "addsub"):
        for seed in range(1, 15):
            built = kg_sheets.build({"id": f"{kind}-{seed}", "type": kind, "title": "t", "params": {"max": 10, "seed": seed}})
            plain = re.sub(r"<[^>]+>", " ", built["tasks"][1]).translate(digits)
            sums = re.findall(r"(\d+)\s*([+−])\s*(\d+)\s*=", plain)
            key = [int(x) for x in re.findall(r"\d+", built["answers"][1].translate(digits))]
            assert len(sums) == len(key) == 6
            for (a, op, b), want in zip(sums, key):
                got = int(a) + int(b) if op == "+" else int(a) - int(b)
                assert got == want and 0 <= got <= 10, (kind, seed, a, op, b, want)


def test_every_sheet_type_is_deterministic_and_has_a_key():
    samples = {
        "numeral": {"nums": [3], "count_to": 3}, "match_sets": {"max": 5}, "compare_sets": {"max": 5},
        "compare_nums": {"max": 20}, "sequence": {"lo": 1, "hi": 20}, "bonds": {"total": 10}, "missing": {"max": 10},
        "doubles": {"max": 5}, "teen": {"nums": [11, 12]}, "one_more_less": {"max": 10}, "skip": {"steps": [2, 5]},
        "halves": {}, "pattern": {"unit": "AAB"}, "shapes": {"shapes": ["circle", "square"]}, "sort": {},
        "positions": {}, "measure": {"attr": "length"}, "ordinal": {}, "time": {}, "data": {"max": 6},
        "strokes": {}, "letter_trace": {"letter": "ب", "words": ["بَابْ", "بَيْتْ", "بَطَّة", "بَقَرَة"]},
        "read_write": {"words": ["قَالَ", "نَامَ", "بَابْ", "دَارْ"], "sentences": []},
        "en_letter": {"letter": "C", "words": ["cat", "cup"]},
    }
    assert set(samples) | {"count_match", "add", "sub", "addsub"} == set(kg_sheets.GENERATORS)
    for kind, params in samples.items():
        sheet = {"id": f"s-{kind}", "type": kind, "title": "ورقة", "params": dict(params, seed=7)}
        one, two = kg_sheets.build(sheet), kg_sheets.build(sheet)
        assert one == two, kind
        assert one["tasks"] and one["answers"], kind
        page = kg_sheets.page([sheet])
        assert "<script" not in page.lower() and "للوالد" in page
