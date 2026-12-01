"""«روضة البيت» — the flag, the routes, what is remembered and what is deleted.

The content itself is checked by ops/tools/kg_home/check_kg_home.py (its own
test below runs it); here the server's promises are: nothing is reachable
with the flag off, a family only ever sees its own child, a week that is not
built is a 404 rather than a half page, the check-list stores only what the
week file defines, and deleting a child deletes the record.
"""
import hashlib
import json
import re
import shutil
import struct
import subprocess

import pytest
from fastapi import FastAPI
from fastapi.staticfiles import StaticFiles
from fastapi.testclient import TestClient

from app.db.init_db import get_conn
from app.routers import privacy
from app.routers.children import router as children_router
from app.routers.health import router as health_router
from app.routers.kg_home import print_router, router as kg_router
from app.services import kg_home as kg
from app.services import kg_media
from tests.programs_support import DEVICE, OTHER, _AuthStub, add_child

WEEK = "kg1-w04"


@pytest.fixture
def c(monkeypatch):
    monkeypatch.setenv("KG_HOME_ENABLED", "1")
    app = FastAPI()
    app.add_middleware(_AuthStub)
    app.include_router(children_router, prefix="/api")
    app.include_router(kg_router, prefix="/api")
    app.include_router(print_router)
    app.include_router(health_router)
    return TestClient(app)


def _count(table: str, cid: int) -> int:
    conn = get_conn()
    try:
        return conn.execute(f"SELECT COUNT(*) FROM {table} WHERE child_id = ?", (cid,)).fetchone()[0]
    finally:
        conn.close()


def test_everything_is_404_with_the_flag_off(c, monkeypatch):
    cid = add_child(c, age_group="4-6")
    monkeypatch.setenv("KG_HOME_ENABLED", "0")
    assert c.get("/api/app-config").json()["kg_home_enabled"] is False
    for method, path in [("get", f"/api/children/{cid}/kg-home"),
                         ("get", f"/api/children/{cid}/kg-home/weeks/{WEEK}"),
                         ("get", f"/api/children/{cid}/kg-home/readiness"),
                         ("post", f"/api/children/{cid}/kg-home/weeks/{WEEK}/days/1"),
                         ("get", f"/print/kg/{WEEK}")]:
        r = getattr(c, method)(path)
        assert r.status_code == 404, (path, r.status_code)
    r = c.put(f"/api/children/{cid}/kg-home/level", json={"level": 1})
    assert r.status_code == 404 and r.json()["detail"]["error"] == "kg_home_disabled"
    monkeypatch.delenv("KG_HOME_ENABLED")
    assert kg.enabled() is False, "the default must be off"


def test_overview_lists_72_weeks_and_never_promises_a_missing_one(c):
    cid = add_child(c, age_group="4-6")
    assert c.get("/api/app-config").json()["kg_home_enabled"] is True
    body = c.get(f"/api/children/{cid}/kg-home").json()
    assert body["program"]["title"] == "روضة البيت"
    assert "غير رسمي" in body["program"]["disclaimer"]
    assert body["recommended"] is True and body["enrolment"] is None and body["current"] is None
    assert len(body["weeks"]) == 72 == body["counts"]["total"]
    for w in body["weeks"]:
        there = (kg.WEEKS_DIR / f"{w['id']}.json").exists()
        assert w["available"] == there, w["id"]
    assert body["counts"]["available"] >= 36


def test_level_then_days_then_current_moves_on(c):
    cid = add_child(c, age_group="4-6")
    assert c.post(f"/api/children/{cid}/kg-home/weeks/kg1-w01/days/1").status_code == 409  # not enrolled
    assert c.put(f"/api/children/{cid}/kg-home/level", json={"level": 3}).status_code == 422
    assert c.put(f"/api/children/{cid}/kg-home/level", json={"level": 1}).json() == {"level": 1}
    body = c.get(f"/api/children/{cid}/kg-home").json()
    assert body["current"] == {"week_id": "kg1-w01", "day": 1}
    for day in (1, 2, 2, 3):  # marking twice is one row
        assert c.post(f"/api/children/{cid}/kg-home/weeks/kg1-w01/days/{day}").status_code == 200
    assert _count("kg_home_days", cid) == 3
    assert c.get(f"/api/children/{cid}/kg-home").json()["current"] == {"week_id": "kg1-w01", "day": 4}
    r = c.delete(f"/api/children/{cid}/kg-home/weeks/kg1-w01/days/2").json()
    assert r["days_done"] == [1, 3] and r["complete"] is False
    assert c.post(f"/api/children/{cid}/kg-home/weeks/kg1-w01/days/6").status_code == 422
    for day in (2, 4, 5):
        c.post(f"/api/children/{cid}/kg-home/weeks/kg1-w01/days/{day}")
    body = c.get(f"/api/children/{cid}/kg-home").json()
    assert body["current"]["week_id"] == "kg1-w02" and body["counts"]["complete"] == 1


def test_a_week_is_five_days_and_quran_is_a_reference_never_text(c):
    cid = add_child(c, age_group="4-6")
    body = c.get(f"/api/children/{cid}/kg-home/weeks/{WEEK}").json()
    week = body["week"]
    assert [d["day"] for d in week["days"]] == [1, 2, 3, 4, 5]
    assert body["worksheets_url"] == f"/print/kg/{WEEK}"
    for day in week["days"]:
        q = day["segments"][0]
        assert q["strand"] == "quran"
        text = " ".join(q["steps"])
        assert not re.search("[﴿﴾ٱۖ-ۭ]", text), "Qur'an text must not be in the week file"
    story = week["days"][0]["segments"][1]
    assert story["kind"] == "story" and story["scripture"]["source"].startswith("mobile/assets/data/stories.json#")
    for bad in ("kg1-w99", "kg3-w01", "../kg_home", "kg1-w4", "x"):
        assert c.get(f"/api/children/{cid}/kg-home/weeks/{bad}").status_code in (404, 422), bad


def test_assessment_stores_only_what_the_week_defines(c):
    cid = add_child(c, age_group="4-6")
    c.put(f"/api/children/{cid}/kg-home/level", json={"level": 1})
    week = c.get(f"/api/children/{cid}/kg-home/weeks/{WEEK}").json()["week"]
    ids = [it["id"] for it in week["assessment"]]
    url = f"/api/children/{cid}/kg-home/weeks/{WEEK}/assessment"
    assert c.put(url, json={"items": {"kg1-w04-a99": "mastered"}}).status_code == 422
    assert c.put(url, json={"items": {ids[0]: "perfect"}}).status_code == 422
    assert c.put(url, json={"items": {}}).status_code == 422
    r = c.put(url, json={"items": {ids[0]: "mastered", ids[1]: "trying", ids[2]: "not_yet"}})
    assert r.status_code == 200 and r.json()["assessment"][ids[0]] == "mastered"
    r = c.put(url, json={"items": {ids[1]: "mastered", ids[2]: None}}).json()
    assert r["assessment"] == {ids[0]: "mastered", ids[1]: "mastered"}
    assert _count("kg_home_assessments", cid) == 2
    back = c.get(f"/api/children/{cid}/kg-home/weeks/{WEEK}").json()["progress"]["assessment"]
    assert back == {ids[0]: "mastered", ids[1]: "mastered"}


def test_readiness_counts_rated_items_and_guesses_nothing(c):
    cid = add_child(c, age_group="4-6")
    c.put(f"/api/children/{cid}/kg-home/level", json={"level": 1})
    before = c.get(f"/api/children/{cid}/kg-home/readiness").json()
    assert len(before["outcomes"]) == 30
    assert {o["state"] for o in before["outcomes"]} == {"unrated", "other_level"}
    assert all(o["sources"] and all("label" in s for s in o["sources"]) for o in before["outcomes"])
    week = c.get(f"/api/children/{cid}/kg-home/weeks/{WEEK}").json()["week"]
    item = next(it for it in week["assessment"] if it["outcome"] == "A1")
    c.put(f"/api/children/{cid}/kg-home/weeks/{WEEK}/assessment", json={"items": {item["id"]: "mastered"}})
    after = c.get(f"/api/children/{cid}/kg-home/readiness").json()
    a1 = next(o for o in after["outcomes"] if o["id"] == "A1")
    assert a1["items"]["mastered"] == 1 and a1["state"] == "in_progress"  # one letter is not the alphabet
    assert sum(after["summary"].values()) == 30


def test_readiness_counts_only_the_levels_the_family_worked_in(c):
    """A level-1 parent was shown «لم يُقيَّم بعد: 59» for Q1 — 29 of them level-2
    items they had never been asked to rate."""
    cid = add_child(c, age_group="4-6")
    c.put(f"/api/children/{cid}/kg-home/level", json={"level": 1})
    r1 = c.get(f"/api/children/{cid}/kg-home/readiness").json()
    by = {o["id"]: o for o in r1["outcomes"]}
    assert r1["levels"] == [1]
    assert sum(by["Q1"]["items"].values()) == 30  # one per level-1 teaching week
    for level2_only in ("A3", "A4", "A6", "E1", "Q3"):
        assert by[level2_only]["state"] == "other_level", level2_only
        assert sum(by[level2_only]["items"].values()) == 0
    assert r1["summary"]["other_level"] == sum(1 for o in r1["outcomes"] if o["state"] == "other_level") > 0
    # a mark made in level 1 keeps that level in view after moving up
    week = c.get(f"/api/children/{cid}/kg-home/weeks/{WEEK}").json()["week"]
    c.put(f"/api/children/{cid}/kg-home/weeks/{WEEK}/assessment",
          json={"items": {week["assessment"][0]["id"]: "mastered"}})
    c.put(f"/api/children/{cid}/kg-home/level", json={"level": 2})
    r2 = c.get(f"/api/children/{cid}/kg-home/readiness").json()
    assert r2["levels"] == [1, 2]
    assert sum(next(o for o in r2["outcomes"] if o["id"] == "Q1")["items"].values()) == 60
    assert all(o["state"] != "other_level" for o in r2["outcomes"])


def test_every_outcome_has_a_checklist_item_somewhere(c):
    """Six outcomes had no item in any of the 72 weeks, so they could never
    leave «لم يُقيَّم بعد» however well the child did."""
    cid = add_child(c, age_group="4-6")
    c.put(f"/api/children/{cid}/kg-home/level", json={"level": 1})
    week = c.get(f"/api/children/{cid}/kg-home/weeks/{WEEK}").json()["week"]
    c.put(f"/api/children/{cid}/kg-home/weeks/{WEEK}/assessment",
          json={"items": {week["assessment"][0]["id"]: "trying"}})
    c.put(f"/api/children/{cid}/kg-home/level", json={"level": 2})
    both = c.get(f"/api/children/{cid}/kg-home/readiness").json()
    empty = [o["id"] for o in both["outcomes"] if sum(o["items"].values()) == 0]
    assert empty == []


def test_another_device_cannot_read_or_write_this_child(c):
    cid = add_child(c, age_group="4-6")
    c.put(f"/api/children/{cid}/kg-home/level", json={"level": 1})
    other = {"X-Test-Device": OTHER}
    assert c.get(f"/api/children/{cid}/kg-home", headers=other).status_code == 404
    assert c.post(f"/api/children/{cid}/kg-home/weeks/kg1-w01/days/1", headers=other).status_code == 404
    assert c.delete(f"/api/children/{cid}/kg-home", headers=other).status_code == 404
    assert _count("kg_home_days", cid) == 0 and _count("kg_home_enrolments", cid) == 1


def test_leaving_and_deleting_the_child_leave_no_rows(c):
    cid = add_child(c, age_group="4-6")
    week = c.get(f"/api/children/{cid}/kg-home/weeks/{WEEK}").json()["week"]

    def fill():
        c.put(f"/api/children/{cid}/kg-home/level", json={"level": 1})
        c.post(f"/api/children/{cid}/kg-home/weeks/{WEEK}/days/1")
        c.put(f"/api/children/{cid}/kg-home/weeks/{WEEK}/assessment",
              json={"items": {week["assessment"][0]["id"]: "trying"}})

    tables = ("kg_home_enrolments", "kg_home_days", "kg_home_assessments")
    fill()
    assert [_count(t, cid) for t in tables] == [1, 1, 1]
    assert c.delete(f"/api/children/{cid}/kg-home").json() == {"deleted": 3}
    assert [_count(t, cid) for t in tables] == [0, 0, 0]
    fill()
    deleted = privacy.erase_child(DEVICE, cid)  # the discovery-based delete path
    assert all(deleted.get(t) == 1 for t in tables), deleted
    assert [_count(t, cid) for t in tables] == [0, 0, 0]


def test_worksheets_page_is_plain_printable_html(c):
    r = c.get(f"/print/kg/{WEEK}")
    assert r.status_code == 200 and r.headers["content-type"].startswith("text/html")
    html = r.text
    assert html.count('<section class="sheet"') == 3  # the letter sheet, the number sheet, the habit chart
    assert 'id="kg1-w04-hb"' in html
    assert "<script" not in html.lower() and "http://" not in html and "https://" not in html
    assert "للوالد" in html, "every sheet prints its computed answer key"
    assert c.get("/print/kg/kg1-w99").status_code == 404
    assert c.get("/print/kg/kg1-w06").status_code == 404  # a review week has no sheets


# ── Optional human audio, word cards, and letter video (docs/kg_home/manifest.json) ──

def _make_mp4(path, *, with_silent_audio: bool) -> None:
    """Tiny valid MP4 for tests (0 audio streams OR digital-silence AAC stream, zero speech)."""
    ffmpeg = shutil.which("ffmpeg")
    if ffmpeg:
        cmd = [ffmpeg, "-y", "-v", "error", "-f", "lavfi", "-i", "color=c=black:s=16x16:d=0.1:r=10"]
        if with_silent_audio:
            cmd += ["-f", "lavfi", "-i", "anullsrc=r=8000:cl=mono", "-t", "0.1",
                    "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "16k", "-shortest"]
        else:
            cmd += ["-c:v", "libx264", "-pix_fmt", "yuv420p", "-an"]
        cmd.append(str(path))
        subprocess.run(cmd, check=True)
        return
    def box(t: bytes, b: bytes) -> bytes:
        return struct.pack(">I4s", 8 + len(b), t) + b
    tracks = [box(b"trak", box(b"mdia", box(b"hdlr", b"\x00" * 8 + b"vide" + b"\x00" * 12)))]
    if with_silent_audio:
        tracks.append(box(b"trak", box(b"mdia", box(b"hdlr", b"\x00" * 8 + b"soun" + b"\x00" * 12))))
    path.write_bytes(box(b"ftyp", b"isom\x00\x00\x02\x00isom") + box(b"moov", b"".join(tracks)))


def _sha256(path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def _vid_approval(sha_hex: str, card_id: str = "kg_vid:cb:9101", approved_on: str = "2026-11-29") -> dict:
    return {
        "video_approved": True,
        "approval_card_id": card_id,
        "approved_on": approved_on,
        "approved_sha256": sha_hex,
    }


def _write_manifest(root, assets):
    mpath = root / "docs" / "kg_home" / "manifest.json"
    mpath.parent.mkdir(parents=True, exist_ok=True)
    mpath.write_text(
        json.dumps({"schema": kg_media.MANIFEST_SCHEMA, "assets": assets}, ensure_ascii=False, indent=1),
        encoding="utf-8",
    )
    return mpath


def test_missing_media_omits_all_optional_fields_completely(c, tmp_path, monkeypatch):
    """Empty manifest: zero dead URLs, zero nulls, zero placeholders."""
    empty_manifest = _write_manifest(tmp_path, [])
    monkeypatch.setattr(kg, "MEDIA_ROOT", tmp_path)
    monkeypatch.setattr(kg, "MEDIA_MANIFEST", empty_manifest)
    cid = add_child(c, age_group="4-6")
    ar = c.get(f"/api/children/{cid}/kg-home/weeks/{WEEK}").json()["week"]["focus"]["arabic"]
    for field in ("letter_sound_audio", "letter_name_audio", "word_cards", "letter_video"):
        assert field not in ar, f"{field} must be omitted when unavailable"


def test_available_media_is_attached_and_served_from_docs_mount(tmp_path, monkeypatch):
    """Available verified assets attach under focus.arabic and serve via existing /docs StaticFiles."""
    monkeypatch.setenv("KG_HOME_ENABLED", "1")
    for sub in ("audio/letters", "audio/words", "words", "videos"):
        (tmp_path / "docs/kg_home" / sub).mkdir(parents=True, exist_ok=True)

    f_sound = tmp_path / "docs/kg_home/audio/letters/ba_sound.m4a"
    f_name = tmp_path / "docs/kg_home/audio/letters/ba_name.m4a"
    f_bab_img = tmp_path / "docs/kg_home/words/bab.webp"
    f_bab_aud = tmp_path / "docs/kg_home/audio/words/bab.m4a"
    f_bayt_img = tmp_path / "docs/kg_home/words/bayt.webp"
    f_poster = tmp_path / "docs/kg_home/videos/ba_poster.webp"
    f_video = tmp_path / "docs/kg_home/videos/ba_letter.mp4"

    f_sound.write_bytes(b"\x00" * 40)
    f_name.write_bytes(b"\x00" * 44)
    f_bab_img.write_bytes(b"RIFF\x00\x00\x00\x00WEBPbab")
    f_bab_aud.write_bytes(b"\x00" * 48)
    f_bayt_img.write_bytes(b"RIFF\x00\x00\x00\x00WEBPbayt")
    f_poster.write_bytes(b"RIFF\x00\x00\x00\x00WEBPposter")
    _make_mp4(f_video, with_silent_audio=False)

    mpath = _write_manifest(tmp_path, [
        {"kind": "letter_sound", "key": "بَ", "file": "docs/kg_home/audio/letters/ba_sound.m4a",
         "sha256": _sha256(f_sound), "source": "human", "recorder": "reciter-01"},
        {"kind": "letter_name", "key": "ب", "file": "docs/kg_home/audio/letters/ba_name.m4a",
         "sha256": _sha256(f_name), "source": "tts", "model": "gemini-3.8-flash-tts",
         "voice": "Algieba", "ear_approved": True,
         "approval_card_id": "kg_tts_001", "approved_on": "2026-11-29"},
        {"kind": "word_image", "key": "بَابْ", "file": "docs/kg_home/words/bab.webp",
         "sha256": _sha256(f_bab_img), "source": "paper_cut_illustration"},
        {"kind": "word_audio", "key": "بَابْ", "file": "docs/kg_home/audio/words/bab.m4a",
         "sha256": _sha256(f_bab_aud), "source": "human", "recorder": "reciter-02"},
        {"kind": "word_image", "key": "بَيْتْ", "file": "docs/kg_home/words/bayt.webp",
         "sha256": _sha256(f_bayt_img), "source": "paper_cut_illustration"},
        {"kind": "letter_video_poster", "key": "ب", "file": "docs/kg_home/videos/ba_poster.webp",
         "sha256": _sha256(f_poster), "source": "kg_home_video_poster"},
        {"kind": "letter_video", "key": "ب", "file": "docs/kg_home/videos/ba_letter.mp4",
         "sha256": _sha256(f_video), "poster": "docs/kg_home/videos/ba_poster.webp",
         "duration_s": 72, "source": "kg_home_video", "audio_sources": [],
         **_vid_approval(_sha256(f_video))},
    ])
    monkeypatch.setattr(kg, "MEDIA_ROOT", tmp_path)
    monkeypatch.setattr(kg, "MEDIA_MANIFEST", mpath)

    app = FastAPI()
    app.add_middleware(_AuthStub)
    app.include_router(children_router, prefix="/api")
    app.include_router(kg_router, prefix="/api")
    app.mount("/docs", StaticFiles(directory=str(tmp_path / "docs")), name="docs")
    client = TestClient(app)

    cid = add_child(client, age_group="4-6")
    ar = client.get(f"/api/children/{cid}/kg-home/weeks/{WEEK}").json()["week"]["focus"]["arabic"]

    assert ar["letter_sound_audio"] == "docs/kg_home/audio/letters/ba_sound.m4a"
    assert ar["letter_name_audio"] == "docs/kg_home/audio/letters/ba_name.m4a"
    assert ar["letter_video"] == {
        "file": "docs/kg_home/videos/ba_letter.mp4",
        "poster": "docs/kg_home/videos/ba_poster.webp",
        "duration_s": 72,
    }
    assert ar["word_cards"] == [
        {"word": "بَابْ", "image": "docs/kg_home/words/bab.webp", "audio": "docs/kg_home/audio/words/bab.m4a"},
        {"word": "بَيْتْ", "image": "docs/kg_home/words/bayt.webp"},
        {"word": "بَطَّة"},
        {"word": "بَقَرَة"},
    ]
    # StaticFiles serves every returned path directly under /docs (same as lesson-assets).
    for rel in (
        ar["letter_sound_audio"],
        ar["letter_name_audio"],
        ar["word_cards"][0]["image"],
        ar["word_cards"][0]["audio"],
        ar["letter_video"]["file"],
        ar["letter_video"]["poster"],
    ):
        r = client.get(f"/{rel}")
        assert r.status_code == 200 and len(r.content) > 0, rel


def test_runtime_drops_missing_tampered_nonhuman_and_unauthorized_video_media(c, tmp_path, monkeypatch):
    """Fail-closed at serve time: missing files, bad sha256, TTS audio, and unauthorized video audio are omitted."""
    for sub in ("audio/letters", "audio/words", "words", "videos"):
        (tmp_path / "docs/kg_home" / sub).mkdir(parents=True, exist_ok=True)

    f_tts = tmp_path / "docs/kg_home/audio/letters/ba_tts.m4a"
    f_norec = tmp_path / "docs/kg_home/audio/letters/ba_norec.m4a"
    f_tampered = tmp_path / "docs/kg_home/words/bab.webp"
    f_badvid = tmp_path / "docs/kg_home/videos/ba_sneaky.mp4"
    f_tts.write_bytes(b"\x00" * 32)
    f_norec.write_bytes(b"\x00" * 32)
    f_tampered.write_bytes(b"RIFF\x00\x00\x00\x00WEBPoriginal")
    _make_mp4(f_badvid, with_silent_audio=True)

    mpath = _write_manifest(tmp_path, [
        {"kind": "letter_sound", "key": "بَ", "file": "docs/kg_home/audio/letters/ba_tts.m4a",
         "sha256": _sha256(f_tts), "source": "tts", "model": "gemini-3.8-flash-tts",
         "voice": "Algieba", "ear_approved": False,
         "approval_card_id": "kg_tts_010", "approved_on": "2026-11-29"},  # ear_approved=False refused
        {"kind": "letter_name", "key": "ب", "file": "docs/kg_home/audio/letters/ba_norec.m4a",
         "sha256": _sha256(f_norec), "source": "human", "recorder": "أحمد"},  # personal name forbidden
        {"kind": "word_image", "key": "بَابْ", "file": "docs/kg_home/words/bab.webp",
         "sha256": "0" * 64, "source": "paper_cut_illustration"},  # wrong hash
        {"kind": "word_image", "key": "بَيْتْ", "file": "docs/kg_home/words/ghost.webp",
         "sha256": "a" * 64, "source": "paper_cut_illustration"},  # missing on disk
        {"kind": "letter_video", "key": "ب", "file": "docs/kg_home/videos/ba_sneaky.mp4",
         "sha256": _sha256(f_badvid), "duration_s": 70, "source": "kg_home_video", "audio_sources": [],
         **_vid_approval(_sha256(f_badvid))},
    ])
    monkeypatch.setattr(kg, "MEDIA_ROOT", tmp_path)
    monkeypatch.setattr(kg, "MEDIA_MANIFEST", mpath)

    cid = add_child(c, age_group="4-6")
    ar = c.get(f"/api/children/{cid}/kg-home/weeks/{WEEK}").json()["week"]["focus"]["arabic"]
    for field in ("letter_sound_audio", "letter_name_audio", "word_cards", "letter_video"):
        assert field not in ar, f"unsafe/missing {field} leaked into API response"


def test_human_audio_backed_video_and_l2_word_audio_serve_cleanly(c, tmp_path, monkeypatch):
    """A video whose audio stream comes from registered human audio and L2 word audio both serve cleanly."""
    for sub in ("audio/letters", "audio/words", "videos"):
        (tmp_path / "docs/kg_home" / sub).mkdir(parents=True, exist_ok=True)

    f_sound = tmp_path / "docs/kg_home/audio/letters/ba_sound.m4a"
    f_l2word = tmp_path / "docs/kg_home/audio/words/kataba.m4a"
    f_vid = tmp_path / "docs/kg_home/videos/ba_human_audio.mp4"
    f_sound.write_bytes(b"\x00" * 36)
    f_l2word.write_bytes(b"\x00" * 42)
    _make_mp4(f_vid, with_silent_audio=True)

    mpath = _write_manifest(tmp_path, [
        {"kind": "letter_sound", "key": "بَ", "file": "docs/kg_home/audio/letters/ba_sound.m4a",
         "sha256": _sha256(f_sound), "source": "human", "recorder": "reciter-01"},
        {"kind": "word_audio", "key": "كَتَبَ", "file": "docs/kg_home/audio/words/kataba.m4a",
         "sha256": _sha256(f_l2word), "source": "tts", "model": "gemini-3.8-flash-tts",
         "voice": "Algieba", "ear_approved": True,
         "approval_card_id": "kg_tts_l2_01", "approved_on": "2026-11-29"},
        {"kind": "letter_video", "key": "ب", "file": "docs/kg_home/videos/ba_human_audio.mp4",
         "sha256": _sha256(f_vid), "duration_s": 80, "source": "kg_home_video",
         "audio_sources": ["docs/kg_home/audio/letters/ba_sound.m4a"],
         **_vid_approval(_sha256(f_vid))},
    ])
    monkeypatch.setattr(kg, "MEDIA_ROOT", tmp_path)
    monkeypatch.setattr(kg, "MEDIA_MANIFEST", mpath)

    cid = add_child(c, age_group="4-6")
    ar1 = c.get(f"/api/children/{cid}/kg-home/weeks/{WEEK}").json()["week"]["focus"]["arabic"]
    assert ar1["letter_video"] == {"file": "docs/kg_home/videos/ba_human_audio.mp4", "duration_s": 80}
    assert "poster" not in ar1["letter_video"]  # missing poster omitted, never null

    ar2 = c.get(f"/api/children/{cid}/kg-home/weeks/kg2-w01").json()["week"]["focus"]["arabic"]
    assert ar2["word_cards"][0] == {"word": "كَتَبَ", "audio": "docs/kg_home/audio/words/kataba.m4a"}
    assert "image" not in ar2["word_cards"][0]
    assert ar2["word_cards"][1] == {"word": "ثَبَتَ"}


def test_recorder_must_be_neutral_code_never_a_person_name():
    assert kg_media.is_valid_human_recorder("reciter-01") is True
    assert kg_media.is_valid_human_recorder("reciter-123") is True
    for bad in ("", "أحمد", "أبو عمر", "reciter-1", "reciter_01", "RECITER-01", "tts", "reciter-01 ", None):
        assert kg_media.is_valid_human_recorder(bad) is False, bad
    assert kg_media._cached_file_sha256.cache_info().maxsize == 2048


def test_fail_closed_site1_usable_file_refuses_when_absent_on_disk(tmp_path):
    """Site 1 (_usable_file): even if media_exists_fn says True, a missing disk file is refused."""
    mpath = _write_manifest(tmp_path, [
        {"kind": "letter_sound", "key": "بَ", "file": "docs/kg_home/audio/letters/missing.m4a",
         "sha256": "a" * 64, "source": "human", "recorder": "reciter-01"},
        {"kind": "word_image", "key": "بَابْ", "file": "docs/kg_home/words/missing.webp",
         "sha256": "b" * 64, "source": "paper_cut_illustration"},
    ])
    enriched = kg_media.enrich_week(
        kg.week_doc(WEEK),
        root=tmp_path,
        manifest_path=mpath,
        media_exists_fn=lambda _p: True,
    )
    ar = enriched["focus"]["arabic"]
    assert "letter_sound_audio" not in ar
    assert "word_cards" not in ar


def test_fail_closed_site2_video_stream_check_refuses_when_vpath_absent(tmp_path, monkeypatch):
    """Site 2 (video stream check): if vpath is missing on disk, letter_video is refused fail-closed."""
    mpath = _write_manifest(tmp_path, [
        {"kind": "letter_video", "key": "ب", "file": "docs/kg_home/videos/missing_vid.mp4",
         "sha256": "c" * 64, "duration_s": 70, "source": "kg_home_video", "audio_sources": [],
         **_vid_approval("c" * 64)},
    ])
    # Bypass _usable_file specifically to prove the vpath guard itself fails closed.
    monkeypatch.setattr(kg_media, "_usable_file", lambda ent, **_kw: ent["file"])
    enriched = kg_media.enrich_week(
        kg.week_doc(WEEK),
        root=tmp_path,
        manifest_path=mpath,
        media_exists_fn=lambda _p: True,
    )
    assert "letter_video" not in enriched["focus"]["arabic"]


def test_fail_closed_site3_video_audio_src_refuses_when_audio_file_absent(tmp_path):
    """Site 3 (_audio_src_ok): if a declared audio_sources file is absent on disk, letter_video is refused."""
    (tmp_path / "docs/kg_home/videos").mkdir(parents=True, exist_ok=True)
    f_vid = tmp_path / "docs/kg_home/videos/ba_vid.mp4"
    _make_mp4(f_vid, with_silent_audio=True)

    mpath = _write_manifest(tmp_path, [
        {"kind": "letter_sound", "key": "بَ", "file": "docs/kg_home/audio/letters/absent_src.m4a",
         "sha256": "d" * 64, "source": "human", "recorder": "reciter-01"},
        {"kind": "letter_video", "key": "ب", "file": "docs/kg_home/videos/ba_vid.mp4",
         "sha256": _sha256(f_vid), "duration_s": 75, "source": "kg_home_video",
         "audio_sources": ["docs/kg_home/audio/letters/absent_src.m4a"],
         **_vid_approval(_sha256(f_vid))},
    ])
    enriched = kg_media.enrich_week(
        kg.week_doc(WEEK),
        root=tmp_path,
        manifest_path=mpath,
        media_exists_fn=lambda _p: True,
    )
    assert "letter_video" not in enriched["focus"]["arabic"]


def test_video_audio_streams_fallback_without_ffprobe(tmp_path, monkeypatch):
    """Production Docker image (python:3.11-slim) has no ffprobe; force fallback on real MP4s."""
    for sub in ("audio/letters", "videos"):
        (tmp_path / "docs/kg_home" / sub).mkdir(parents=True, exist_ok=True)

    p_silent = tmp_path / "docs/kg_home/videos/silent.mp4"
    p_audio = tmp_path / "docs/kg_home/videos/with_audio.mp4"
    p_corrupt = tmp_path / "docs/kg_home/videos/corrupt.mp4"
    f_sound = tmp_path / "docs/kg_home/audio/letters/ba_sound.m4a"
    _make_mp4(p_silent, with_silent_audio=False)
    _make_mp4(p_audio, with_silent_audio=True)
    p_corrupt.write_bytes(b"not-a-valid-mp4")
    f_sound.write_bytes(b"\x00" * 32)

    kg_media._cached_video_audio_streams.cache_clear()
    monkeypatch.setattr(kg_media.shutil, "which", lambda _cmd: None)

    assert kg_media.video_audio_streams(p_silent) == 0
    assert kg_media.video_audio_streams(p_audio) == 1
    assert kg_media.video_audio_streams(p_corrupt) is None

    # End-to-end enrich_week under fallback (no ffprobe):
    # 1) Silent MP4 with audio_sources=[] passes.
    m1 = tmp_path / "m1.json"
    m1.write_text(json.dumps({"schema": kg_media.MANIFEST_SCHEMA, "assets": [
        {"kind": "letter_video", "key": "ب", "file": "docs/kg_home/videos/silent.mp4",
         "sha256": _sha256(p_silent), "duration_s": 70, "source": "kg_home_video", "audio_sources": [],
         **_vid_approval(_sha256(p_silent))},
    ]}), encoding="utf-8")
    ar1 = kg_media.enrich_week(kg.week_doc(WEEK), root=tmp_path, manifest_path=m1)["focus"]["arabic"]
    assert ar1["letter_video"] == {"file": "docs/kg_home/videos/silent.mp4", "duration_s": 70}

    # 2) Audio-bearing MP4 claiming audio_sources=[] is rejected by fallback.
    m2 = tmp_path / "m2.json"
    m2.write_text(json.dumps({"schema": kg_media.MANIFEST_SCHEMA, "assets": [
        {"kind": "letter_video", "key": "ب", "file": "docs/kg_home/videos/with_audio.mp4",
         "sha256": _sha256(p_audio), "duration_s": 70, "source": "kg_home_video", "audio_sources": [],
         **_vid_approval(_sha256(p_audio))},
    ]}), encoding="utf-8")
    ar2 = kg_media.enrich_week(kg.week_doc(WEEK), root=tmp_path, manifest_path=m2)["focus"]["arabic"]
    assert "letter_video" not in ar2

    # 3) Audio-bearing MP4 backed by registered approved audio passes under fallback.
    m3 = tmp_path / "m3.json"
    m3.write_text(json.dumps({"schema": kg_media.MANIFEST_SCHEMA, "assets": [
        {"kind": "letter_sound", "key": "بَ", "file": "docs/kg_home/audio/letters/ba_sound.m4a",
         "sha256": _sha256(f_sound), "source": "human", "recorder": "reciter-01"},
        {"kind": "letter_video", "key": "ب", "file": "docs/kg_home/videos/with_audio.mp4",
         "sha256": _sha256(p_audio), "duration_s": 75, "source": "kg_home_video",
         "audio_sources": ["docs/kg_home/audio/letters/ba_sound.m4a"],
         **_vid_approval(_sha256(p_audio))},
    ]}), encoding="utf-8")
    ar3 = kg_media.enrich_week(kg.week_doc(WEEK), root=tmp_path, manifest_path=m3)["focus"]["arabic"]
    assert ar3["letter_video"] == {"file": "docs/kg_home/videos/with_audio.mp4", "duration_s": 75}


def test_tts_audio_requires_every_ear_approval_field_and_blocks_video_too(tmp_path):
    """Rule 3 & Rule 4: any missing/invalid TTS field refuses both the clip and any video citing it."""
    for sub in ("audio/letters", "videos"):
        (tmp_path / "docs/kg_home" / sub).mkdir(parents=True, exist_ok=True)
    f_aud = tmp_path / "docs/kg_home/audio/letters/ba_tts.m4a"
    f_vid = tmp_path / "docs/kg_home/videos/ba_tts_vid.mp4"
    f_aud.write_bytes(b"\x00" * 48)
    _make_mp4(f_vid, with_silent_audio=True)

    base_tts = {
        "kind": "letter_sound",
        "key": "بَ",
        "file": "docs/kg_home/audio/letters/ba_tts.m4a",
        "sha256": _sha256(f_aud),
        "source": "tts",
        "model": "gemini-3.8-flash-tts",
        "voice": "Algieba",
        "ear_approved": True,
        "approval_card_id": "kg_tts_101",
        "approved_on": "2026-11-29",
    }
    vid_entry = {
        "kind": "letter_video",
        "key": "ب",
        "file": "docs/kg_home/videos/ba_tts_vid.mp4",
        "sha256": _sha256(f_vid),
        "duration_s": 72,
        "source": "kg_home_video",
        "audio_sources": ["docs/kg_home/audio/letters/ba_tts.m4a"],
        **_vid_approval(_sha256(f_vid)),
    }

    # Control: valid ear-approved TTS serves both audio and the video referencing it.
    m_ok = _write_manifest(tmp_path, [base_tts, vid_entry])
    ar_ok = kg_media.enrich_week(kg.week_doc(WEEK), root=tmp_path, manifest_path=m_ok)["focus"]["arabic"]
    assert ar_ok["letter_sound_audio"] == base_tts["file"]
    assert ar_ok["letter_video"] == {"file": vid_entry["file"], "duration_s": 72}

    # Every broken TTS variant MUST be refused for BOTH audio and video.
    bad_mutations = [
        {"ear_approved": False},
        {"ear_approved": None},
        {"ear_approved": "true"},
        {"ear_approved": 1},
        {"model": ""},
        {"voice": ""},
        {"approval_card_id": ""},
        {"approved_on": ""},
        {"approved_on": "2026-13-45"},
        {"source": "human_recording"},  # legacy unnormalized source rejected
    ]
    for i, patch in enumerate(bad_mutations):
        bad_ent = dict(base_tts)
        for k, v in patch.items():
            if v is None:
                bad_ent.pop(k, None)
            else:
                bad_ent[k] = v
        m_bad = tmp_path / f"bad_{i}.json"
        m_bad.write_text(json.dumps({"schema": kg_media.MANIFEST_SCHEMA, "assets": [bad_ent, vid_entry]}), encoding="utf-8")
        ar_bad = kg_media.enrich_week(kg.week_doc(WEEK), root=tmp_path, manifest_path=m_bad)["focus"]["arabic"]
        assert "letter_sound_audio" not in ar_bad, f"leaked audio for {patch}"
        assert "letter_video" not in ar_bad, f"leaked video citing unapproved audio for {patch}"


def test_point_to_body_ten_words_vs_text_only_person_words(c, tmp_path):
    """The 10 body-part words emit point_to_body=true (no image); وَلَدْ & ضَيْفْ stay text-only."""
    manifest = kg_media.load_manifest()
    expected_ten = [
        "أَنْفْ", "أَسْنَانْ", "رَأْسْ", "رَقَبَة", "يَدْ",
        "شَعْرْ", "عَيْنْ", "ذَقَنْ", "ضَفِيرَة", "ظَهْرْ",
    ]
    assert manifest.get("point_to_body") == expected_ten
    assert "وَلَدْ" not in manifest["point_to_body"]
    assert "ضَيْفْ" not in manifest["point_to_body"]

    cid = add_child(c, age_group="4-6")

    # Week 3 (أ): أَنْفْ & أَسْنَانْ carry point_to_body=true (never an image); أَسَدْ has no point_to_body.
    ar_w03 = c.get(f"/api/children/{cid}/kg-home/weeks/kg1-w03").json()["week"]["focus"]["arabic"]
    by_word_w03 = {card["word"]: card for card in ar_w03["word_cards"]}
    assert by_word_w03["أَنْفْ"]["word"] == "أَنْفْ"
    assert by_word_w03["أَنْفْ"]["point_to_body"] is True
    assert "image" not in by_word_w03["أَنْفْ"]
    assert by_word_w03["أَسْنَانْ"]["word"] == "أَسْنَانْ"
    assert by_word_w03["أَسْنَانْ"]["point_to_body"] is True
    assert "image" not in by_word_w03["أَسْنَانْ"]
    assert "point_to_body" not in by_word_w03["أَسَدْ"]

    # Week 14 (و): وَلَدْ is NOT a body part and has no image (audio may attach when promoted on disk).
    ar_w14 = c.get(f"/api/children/{cid}/kg-home/weeks/kg1-w14").json()["week"]["focus"]["arabic"]
    assert "وَلَدْ" in ar_w14["words"]
    if "word_cards" in ar_w14:
        walad = next((card for card in ar_w14["word_cards"] if card["word"] == "وَلَدْ"), None)
        if walad is not None:
            assert "image" not in walad
            assert "point_to_body" not in walad

    # Week 34 (ض): ضَفِيرَة has point_to_body=true (no image), while ضَيْفْ has no image or point_to_body.
    ar_w34 = c.get(f"/api/children/{cid}/kg-home/weeks/kg1-w34").json()["week"]["focus"]["arabic"]
    by_word_w34 = {card["word"]: card for card in ar_w34["word_cards"]}
    assert by_word_w34["ضَفِيرَة"]["word"] == "ضَفِيرَة"
    assert by_word_w34["ضَفِيرَة"]["point_to_body"] is True
    assert "image" not in by_word_w34["ضَفِيرَة"]
    assert "point_to_body" not in by_word_w34["ضَيْفْ"]
    assert "image" not in by_word_w34["ضَيْفْ"]

    # Even if a manifest wrongly attaches a word_image to a point_to_body word, runtime drops the image.
    (tmp_path / "docs/kg_home/words").mkdir(parents=True, exist_ok=True)
    f_img = tmp_path / "docs/kg_home/words/anf.webp"
    f_img.write_bytes(b"RIFF\x00\x00\x00\x00WEBPanf")
    m_mix = tmp_path / "docs/kg_home/manifest.json"
    m_mix.write_text(json.dumps({
        "schema": kg_media.MANIFEST_SCHEMA,
        "point_to_body": ["أَنْفْ"],
        "assets": [{"kind": "word_image", "key": "أَنْفْ", "file": "docs/kg_home/words/anf.webp",
                    "sha256": _sha256(f_img), "source": "paper_cut_illustration"}],
    }, ensure_ascii=False), encoding="utf-8")
    ar_mix = kg_media.enrich_week(kg.week_doc("kg1-w03"), root=tmp_path, manifest_path=m_mix)["focus"]["arabic"]
    anf_card = next(x for x in ar_mix["word_cards"] if x["word"] == "أَنْفْ")
    assert anf_card == {"word": "أَنْفْ", "point_to_body": True}


def test_video_requires_sha256_bound_kg_vid_approval_at_runtime(tmp_path):
    """Runtime service refuses any letter_video lacking sha256-bound kg_vid approval or rebuilt on disk."""
    (tmp_path / "docs/kg_home/videos").mkdir(parents=True, exist_ok=True)
    f_vid = tmp_path / "docs/kg_home/videos/ba_letter.mp4"
    _make_mp4(f_vid, with_silent_audio=False)
    sha_v1 = _sha256(f_vid)

    base_vid = {
        "kind": "letter_video",
        "key": "ب",
        "file": "docs/kg_home/videos/ba_letter.mp4",
        "sha256": sha_v1,
        "duration_s": 76,
        "source": "kg_home_video",
        "audio_sources": [],
        **_vid_approval(sha_v1, card_id="kg_vid:cb:4201"),
    }

    # Control: valid sha256-bound approval serves cleanly.
    m_ok = _write_manifest(tmp_path, [base_vid])
    ar_ok = kg_media.enrich_week(kg.week_doc(WEEK), root=tmp_path, manifest_path=m_ok)["focus"]["arabic"]
    assert ar_ok["letter_video"] == {"file": "docs/kg_home/videos/ba_letter.mp4", "duration_s": 76}

    # Every broken approval variant MUST be refused fail-closed at runtime.
    bad_mutations = [
        {"video_approved": False},
        {"video_approved": None},
        {"video_approved": "true"},
        {"video_approved": 1},
        {"approval_card_id": ""},
        {"approval_card_id": None},
        {"approval_card_id": "cb:4201"},  # audio card prefix — NOT kg_vid:
        {"approval_card_id": "kg_aud:cb:4201"},
        {"approved_on": ""},
        {"approved_on": "2026-13-45"},
        {"approved_sha256": None},
        {"approved_sha256": "not-a-hash"},
        {"approved_sha256": "0" * 64},  # stale hash from prior build
    ]
    for i, patch in enumerate(bad_mutations):
        bad_ent = dict(base_vid)
        for k, v in patch.items():
            if v is None:
                bad_ent.pop(k, None)
            else:
                bad_ent[k] = v
        m_bad = tmp_path / f"bad_vid_{i}.json"
        m_bad.write_text(json.dumps({"schema": kg_media.MANIFEST_SCHEMA, "assets": [bad_ent]}), encoding="utf-8")
        ar_bad = kg_media.enrich_week(kg.week_doc(WEEK), root=tmp_path, manifest_path=m_bad)["focus"]["arabic"]
        assert "letter_video" not in ar_bad, f"leaked unapproved/mismatched video for {patch}"

    # Rebuilding the video file on disk invalidates the previous approval immediately.
    f_vid.write_bytes(f_vid.read_bytes() + struct.pack(">I4s", 16, b"free") + b"rebuilt!")
    sha_v2 = _sha256(f_vid)
    assert sha_v2 != sha_v1
    # 1) Old manifest untouched -> disk sha256 mismatch refused.
    ar_rebuilt_1 = kg_media.enrich_week(kg.week_doc(WEEK), root=tmp_path, manifest_path=m_ok)["focus"]["arabic"]
    assert "letter_video" not in ar_rebuilt_1
    # 2) Manifest sha256 updated to v2 while approved_sha256 stays v1 -> refused.
    m_stale = tmp_path / "stale_vid.json"
    m_stale.write_text(
        json.dumps({"schema": kg_media.MANIFEST_SCHEMA, "assets": [{**base_vid, "sha256": sha_v2}]}),
        encoding="utf-8",
    )
    ar_rebuilt_2 = kg_media.enrich_week(kg.week_doc(WEEK), root=tmp_path, manifest_path=m_stale)["focus"]["arabic"]
    assert "letter_video" not in ar_rebuilt_2


def test_validate_manifest_binds_kg_vid_approval_to_exact_sha256_and_rejects_rebuild(tmp_path):
    """Guard binds kg_vid Telegram callbacks strictly to exact (letter, sha256): rebuild requires new review."""
    (tmp_path / "docs/kg_home/videos").mkdir(parents=True, exist_ok=True)
    f_v1 = tmp_path / "docs/kg_home/videos/ba_v1.mp4"
    f_v2 = tmp_path / "docs/kg_home/videos/ba_v2.mp4"
    _make_mp4(f_v1, with_silent_audio=False)
    f_v2.write_bytes(f_v1.read_bytes() + struct.pack(">I4s", 18, b"free") + b"rebuild-v2")
    sha_v1 = _sha256(f_v1)
    sha_v2 = _sha256(f_v2)
    assert sha_v1 != sha_v2

    reviewer = "reviewer-chat-01"
    sent_v1 = [{"slug": "ba", "letter": "ب", "message_id": 270, "sha256": sha_v1}]
    ev_v1_approve = [{
        "event_type": "callback",
        "update_id": 7001,
        "callback_query_id": "5501",
        "message_id": 270,
        "chat_id": reviewer,
        "from_id": reviewer,
        "date_iso": "2026-11-29",
        "slug": "ba",
        "action": "approve",
        "data": "kg_vid:approve:ba",
    }]

    def _check(manifest_dict, video_events, sent_videos, rev=reviewer):
        return kg_media.validate_manifest(
            manifest_dict,
            app_root=tmp_path,
            l1_words={"ب": ["بَابْ"]},
            l2_reading={},
            letters=["ب"],
            require_files=True,
            video_events=video_events,
            sent_videos=sent_videos,
            reviewer_chat_id=rev,
        )

    man_v1 = {"schema": kg_media.MANIFEST_SCHEMA, "assets": [{
        "kind": "letter_video",
        "key": "ب",
        "file": "docs/kg_home/videos/ba_v1.mp4",
        "sha256": sha_v1,
        "duration_s": 76,
        "source": "kg_home_video",
        "audio_sources": [],
        **_vid_approval(sha_v1, card_id="kg_vid:cb:5501"),
    }]}
    assert _check(man_v1, ev_v1_approve, sent_v1) == []

    # Rebuild (v2) trying to carry over v1's kg_vid approval (even if approved_sha256 is forged to sha_v2): REFUSED.
    man_v2_forged = {"schema": kg_media.MANIFEST_SCHEMA, "assets": [{
        "kind": "letter_video",
        "key": "ب",
        "file": "docs/kg_home/videos/ba_v2.mp4",
        "sha256": sha_v2,
        "duration_s": 76,
        "source": "kg_home_video",
        "audio_sources": [],
        **_vid_approval(sha_v2, card_id="kg_vid:cb:5501"),
    }]}
    errs_rebuild_unsent = _check(man_v2_forged, ev_v1_approve, sent_v1)
    assert any("بلا ضغطة kg_vid مطابقة" in e for e in errs_rebuild_unsent), errs_rebuild_unsent

    # Rebuild (v2) sent on Telegram as msg 310, NOT clicked yet (only v1 msg 270 clicked): STILL REFUSED.
    sent_v1_v2 = [*sent_v1, {"slug": "ba", "letter": "ب", "message_id": 310, "sha256": sha_v2}]
    errs_rebuild_unclicked = _check(man_v2_forged, ev_v1_approve, sent_v1_v2)
    assert any("بلا ضغطة kg_vid مطابقة" in e for e in errs_rebuild_unclicked), errs_rebuild_unclicked

    # Reviewer clicks kg_vid:approve:ba on the NEW msg 310 -> now v2 passes with its NEW card_id.
    ev_v2_approve = [*ev_v1_approve, {
        "event_type": "callback",
        "update_id": 7002,
        "callback_query_id": "5502",
        "message_id": 310,
        "chat_id": reviewer,
        "from_id": reviewer,
        "date_iso": "2026-11-30",
        "slug": "ba",
        "action": "approve",
        "data": "kg_vid:approve:ba",
    }]
    man_v2_ok = {"schema": kg_media.MANIFEST_SCHEMA, "assets": [{
        "kind": "letter_video",
        "key": "ب",
        "file": "docs/kg_home/videos/ba_v2.mp4",
        "sha256": sha_v2,
        "duration_s": 76,
        "source": "kg_home_video",
        "audio_sources": [],
        **_vid_approval(sha_v2, card_id="kg_vid:cb:5502", approved_on="2026-11-30"),
    }]}
    assert _check(man_v2_ok, ev_v2_approve, sent_v1_v2) == []

    # Later kg_vid:reject:ba on msg 310 revokes v2 approval -> REFUSED.
    ev_v2_revoked = [*ev_v2_approve, {
        "event_type": "callback",
        "update_id": 7003,
        "callback_query_id": "5503",
        "message_id": 310,
        "chat_id": reviewer,
        "from_id": reviewer,
        "date_iso": "2026-11-30",
        "slug": "ba",
        "action": "reject",
        "data": "kg_vid:reject:ba",
    }]
    errs_revoked = _check(man_v2_ok, ev_v2_revoked, sent_v1_v2)
    assert any("بلا ضغطة kg_vid مطابقة" in e for e in errs_revoked), errs_revoked

    # Non-reviewer, kg_aud prefix, slug mismatch, or ambiguous duplicate message_id -> ALL REFUSED.
    for bad_ev in (
        [{**ev_v1_approve[0], "from_id": "other-user"}],
        [{**ev_v1_approve[0], "chat_id": "other-chat"}],
        [{**ev_v1_approve[0], "data": "kg_aud:approve:ba"}],
        [{**ev_v1_approve[0], "data": "kg_vid:approve:mim"}],
    ):
        errs = _check(man_v1, bad_ev, sent_v1)
        assert any("بلا ضغطة kg_vid مطابقة" in e for e in errs), (bad_ev, errs)

    ambiguous_sent = [*sent_v1, {"slug": "ba", "letter": "ب", "message_id": 270, "sha256": sha_v2}]
    errs_ambig = _check(man_v1, ev_v1_approve, ambiguous_sent)
    assert any("بلا ضغطة kg_vid مطابقة" in e for e in errs_ambig), errs_ambig



