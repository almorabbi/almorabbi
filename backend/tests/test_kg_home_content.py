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
    assert r.stdout.count("✓") >= 27 and "✗" not in r.stdout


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
        "habit_chart": {"habit": "تنظيف الأسنان صباحًا ومساءً"},
    }
    assert set(samples) | {"count_match", "add", "sub", "addsub"} == set(kg_sheets.GENERATORS)
    for kind, params in samples.items():
        sheet = {"id": f"s-{kind}", "type": kind, "title": "ورقة", "params": dict(params, seed=7)}
        one, two = kg_sheets.build(sheet), kg_sheets.build(sheet)
        assert one == two, kind
        assert one["tasks"] and one["answers"], kind
        page = kg_sheets.page([sheet])
        assert "<script" not in page.lower() and "للوالد" in page
        # the parent's instruction is the sheet's own printed task titles, nothing else
        step, titles = kg_sheets.step(sheet), kg_sheets.task_titles(sheet)
        assert titles and all(t in step for t in titles) and "«ورقة»" in step, kind
        assert all(f"<h3>{kg_sheets.e(t)}</h3>" in page for t in titles), kind


# ── what an outside review found (2026-11-29), pinned on the shipped files ──

WEEKS_DIR = ROOT / "knowledge_base" / "curriculum" / "kg_home"


def _weeks() -> dict:
    import json
    return {p.stem: json.loads(p.read_text(encoding="utf-8")) for p in sorted(WEEKS_DIR.glob("kg[12]-w*.json"))}


def test_level1_letter_words_start_with_the_sound_the_week_teaches():
    """24 of 112 words began with a damma or a kasra while the week taught the
    letter with a fatha («لَ» with «لِسَانْ»)."""
    seen = 0
    for wid, w in _weeks().items():
        a = (w.get("focus") or {}).get("arabic") or {}
        if a.get("stage") != "letter":
            continue
        assert len(a["words"]) == 4, wid
        for word in a["words"]:
            seen += 1
            assert word.startswith(a["sound"]), (wid, word, a["sound"])
    assert seen == 112


def test_every_sheet_is_linked_from_one_segment_whose_last_step_is_the_sheets_own_tasks():
    """26 English letter sheets were linked from nowhere; day-3 text asked for
    things its sheet did not have («وصل الكلمة إلى صورتها» on a copy sheet);
    51 habit segments pointed at a chart no sheet provided."""
    sheets = links = 0
    for wid, w in _weeks().items():
        by_id = {s["id"]: s for s in w["worksheets"]}
        sheets += len(by_id)
        linked = []
        for day in w["days"]:
            for seg in day["segments"]:
                steps = list(seg.get("steps", []))
                sid = seg.get("worksheet")
                if sid:
                    linked.append(sid)
                    assert steps[-1] == kg_sheets.step(by_id[sid]), (wid, day["day"], seg["strand"])
                    steps = steps[:-1]
                text = " ".join(steps + [seg.get("say", ""), seg.get("tip", "")] + seg.get("materials", []))
                assert not re.search(r"ورقة\s+(ال)?عمل", kg_sheets._strip(text)), (wid, day["day"], seg["strand"])
        assert sorted(linked) == sorted(by_id), wid
        links += len(linked)
        if w["kind"] == "teach":
            assert any(s["type"] == "habit_chart" for s in by_id.values()), wid
    assert sheets == links == 205


def test_every_outcome_has_a_checklist_item_in_the_shipped_weeks():
    import json
    outcomes = {o["id"] for o in json.loads((WEEKS_DIR / "program.json").read_text(encoding="utf-8"))["outcomes"]}
    have = {it["outcome"] for w in _weeks().values() if w["kind"] == "teach" for it in w["assessment"]}
    assert len(outcomes) == 30 and outcomes - have == set()


def test_no_dictation_in_the_first_reading_unit():
    """Level 2 opened with free dictation in its very first week."""
    dictation = re.compile(r"(?<![ء-ي])[وف]?(?:(?:ال)?إملاء|أمل(?:وا|ي|يه|وه)|يملي|تملون)(?![ء-ي])")
    for wid, w in _weeks().items():
        if w["level"] != 2 or w["unit"] != 1:
            continue
        for day in w["days"]:
            for seg in day["segments"]:
                if seg["strand"] == "arabic":
                    text = kg_sheets._strip(" ".join([seg["title"], *seg["steps"], seg.get("say", ""), seg.get("tip", "")]))
                    assert not dictation.search(text), (wid, day["day"])


def test_all_28_arabic_letter_trace_sheets_have_vector_strokes_and_arrows():
    """Every Level-1 Arabic letter_trace worksheet must render Noto Naskh vector
    outlines, hand-authored start dots, directional arrows, and stroke guidance
    offline with zero scripts or external URLs."""
    data = kg_sheets.letter_strokes_data()
    letters = data.get("letters") or {}
    assert len(letters) == 28
    assert data.get("meta", {}).get("font_license") == "SIL Open Font License 1.1 (OFL-1.1)"

    seen_letters = set()
    for wid, w in _weeks().items():
        for sh in w.get("worksheets") or []:
            if sh.get("type") != "letter_trace":
                continue
            ch = sh["params"]["letter"]
            seen_letters.add(ch)
            assert ch in letters, (wid, ch)
            spec = letters[ch]
            assert spec["glyph_d"].startswith("M") and len(spec["glyph_d"]) > 20
            assert spec["strokes"], ch
            assert "جرّة ١" not in spec["summary_badge"], (ch, spec["summary_badge"])
            assert "U+" not in spec["table_line_ar"], (ch, spec["table_line_ar"])

            html_page = kg_sheets.page([sh], label=wid)
            assert "<script" not in html_page.lower()
            assert "http://" not in html_page and "https://" not in html_page
            assert f'data-letter="{ch}"' in html_page
            assert 'data-role="glyph"' in html_page
            assert 'data-role="stroke"' in html_page
            assert 'data-role="arrow"' in html_page
            assert 'data-role="start-dot"' in html_page
            assert 'class="lguide"' in html_page
            assert kg_sheets.e(spec["table_line_ar"]) in html_page
            # Model box + 4 practice boxes = 5 vector boxes per sheet
            assert html_page.count('class="trace ltrace') == 5, ch
            # Dots check: letters with dots get dot guides and a numbered dot step badge
            if spec["dots"]:
                assert 'data-role="dot-guide"' in html_page, ch
                assert 'data-role="step-badge"' in html_page, ch

    assert len(seen_letters) == 28


