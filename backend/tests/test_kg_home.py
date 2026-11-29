"""«روضة البيت» — the flag, the routes, what is remembered and what is deleted.

The content itself is checked by ops/tools/kg_home/check_kg_home.py (its own
test below runs it); here the server's promises are: nothing is reachable
with the flag off, a family only ever sees its own child, a week that is not
built is a 404 rather than a half page, the check-list stores only what the
week file defines, and deleting a child deletes the record.
"""
import re

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.db.init_db import get_conn
from app.routers import privacy
from app.routers.children import router as children_router
from app.routers.health import router as health_router
from app.routers.kg_home import print_router, router as kg_router
from app.services import kg_home as kg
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
