"""«روضة البيت» — the compact day and the per-segment ticks.

A parent who cannot do the whole card does three of its segments («يوم
مضغوط») and the day still counts; and a parent who stops after two segments
finds them ticked when they come back. Neither adds content: the compact day
is three segments of the card the week file already has.
"""
import sqlite3

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.db.init_db import SCHEMA_VERSION, get_conn
from app.routers.children import router as children_router
from app.routers.kg_home import router as kg_router
from app.services import kg_home as kg
from tests.programs_support import OTHER, _AuthStub, add_child

WEEK = "kg1-w04"       # a teaching week of level 1
REVIEW = "kg1-w06"     # the review week of the same unit


@pytest.fixture
def c(monkeypatch):
    monkeypatch.setenv("KG_HOME_ENABLED", "1")
    app = FastAPI()
    app.add_middleware(_AuthStub)
    app.include_router(children_router, prefix="/api")
    app.include_router(kg_router, prefix="/api")
    return TestClient(app)


def _enrolled(c, level: int = 1) -> int:
    cid = add_child(c, age_group="4-6")
    assert c.put(f"/api/children/{cid}/kg-home/level", json={"level": level}).status_code == 200
    return cid


def _row(cid: int, week: str, day: int):
    conn = get_conn()
    try:
        return conn.execute("SELECT mode, done_at FROM kg_home_days WHERE child_id = ? AND week_id = ? AND day = ?",
                            (cid, week, day)).fetchone()
    finally:
        conn.close()


# ── the compact day ─────────────────────────────────────────────────────────

def test_the_compact_day_is_three_segments_of_the_same_card(c):
    cid = _enrolled(c)
    body = c.get(f"/api/children/{cid}/kg-home/weeks/{WEEK}").json()
    days = {d["day"]: d for d in body["week"]["days"]}
    assert set(body["compact"]) == {"1", "2", "3", "4", "5"}
    want_middle = {1: "faith", 2: "habit", 3: "faith", 4: "habit", 5: "assessment"}
    for day, plan in body["compact"].items():
        segs = days[int(day)]["segments"]
        strands = [segs[i]["strand"] for i in plan["segments"]]
        assert sorted(strands) == sorted(["quran", want_middle[int(day)], "arabic"]), day
        assert plan["segments"] == sorted(plan["segments"]), "card order is kept"
        assert plan["minutes"] == sum(segs[i]["minutes"] for i in plan["segments"])
        assert 0 < plan["minutes"] < days[int(day)]["minutes"]


def test_a_review_week_has_a_compact_day_too(c):
    cid = _enrolled(c)
    body = c.get(f"/api/children/{cid}/kg-home/weeks/{REVIEW}").json()
    for d in body["week"]["days"]:
        plan = body["compact"][str(d["day"])]
        strands = {d["segments"][i]["strand"] for i in plan["segments"]}
        assert len(plan["segments"]) == 3 and {"quran", "arabic"} <= strands, d["day"]


def test_a_compact_day_counts_as_the_day_done_and_is_remembered_as_compact(c):
    cid = _enrolled(c)
    url = f"/api/children/{cid}/kg-home/weeks/{WEEK}/days"
    r = c.post(f"{url}/1", json={"mode": "compact"})
    assert r.status_code == 200
    assert r.json()["days_done"] == [1] and r.json()["compact_days"] == [1]
    assert _row(cid, WEEK, 1)["mode"] == "compact"
    # a build that sends no body means the full day, as before
    r = c.post(f"{url}/2")
    assert r.status_code == 200 and r.json()["days_done"] == [1, 2] and r.json()["compact_days"] == [1]
    assert _row(cid, WEEK, 2)["mode"] == "full"
    progress = c.get(f"/api/children/{cid}/kg-home/weeks/{WEEK}").json()["progress"]
    assert progress["days_done"] == [1, 2] and progress["compact_days"] == [1]
    # five days, however each was done, complete the week
    for day, mode in ((3, "compact"), (4, "full"), (5, "compact")):
        last = c.post(f"{url}/{day}", json={"mode": mode}).json()
    assert last["complete"] is True and last["compact_days"] == [1, 3, 5]


def test_marking_again_changes_how_the_day_was_done_and_keeps_when(c):
    cid = _enrolled(c)
    url = f"/api/children/{cid}/kg-home/weeks/{WEEK}/days/3"
    c.post(url, json={"mode": "compact"})
    first = _row(cid, WEEK, 3)["done_at"]
    r = c.post(url, json={"mode": "full"}).json()
    assert r["days_done"] == [3] and r["compact_days"] == []
    row = _row(cid, WEEK, 3)
    assert row["mode"] == "full" and row["done_at"] == first
    assert c.delete(url).json() == {"week_id": WEEK, "days_done": [], "complete": False, "compact_days": []}


def test_an_unknown_mode_is_refused_and_nothing_is_stored(c):
    cid = _enrolled(c)
    r = c.post(f"/api/children/{cid}/kg-home/weeks/{WEEK}/days/1", json={"mode": "half"})
    assert r.status_code == 422 and r.json()["detail"]["error"] == "invalid_mode"
    assert _row(cid, WEEK, 1) is None


def test_another_device_cannot_mark_this_childs_day_compact(c):
    cid = _enrolled(c)
    r = c.post(f"/api/children/{cid}/kg-home/weeks/{WEEK}/days/1", json={"mode": "compact"},
               headers={"X-Test-Device": OTHER})
    assert r.status_code in (403, 404)
    assert _row(cid, WEEK, 1) is None


def test_a_store_from_before_the_column_gets_it_and_its_rows_read_full():
    """v41 on a v40 store: the column is added, old rows are full days."""
    assert SCHEMA_VERSION >= 41
    conn = sqlite3.connect(":memory:")
    conn.row_factory = sqlite3.Row
    conn.executescript(kg.CREATE_TABLES)  # the v40 shape: no `mode`
    assert "mode" not in {r[1] for r in conn.execute("PRAGMA table_info(kg_home_days)")}
    conn.execute("INSERT INTO kg_home_days (device_id, child_id, week_id, day, done_at) VALUES ('d', 1, 'kg1-w01', 1, 't')")
    kg.ensure_day_mode(conn)
    kg.ensure_day_mode(conn)  # idempotent
    assert conn.execute("SELECT mode FROM kg_home_days").fetchone()["mode"] == "full"
    conn.close()


# ── a tick per segment ──────────────────────────────────────────────────────

def _seg(cid: int, week: str, day: int, seg: int) -> str:
    return f"/api/children/{cid}/kg-home/weeks/{week}/days/{day}/segments/{seg}"


def _ticks(cid: int) -> list[tuple]:
    conn = get_conn()
    try:
        return [tuple(r) for r in conn.execute(
            "SELECT week_id, day, seg FROM kg_home_segments WHERE child_id = ? ORDER BY week_id, day, seg", (cid,))]
    finally:
        conn.close()


def test_ticking_a_segment_is_remembered_and_comes_back_with_the_week(c):
    cid = _enrolled(c)
    r = c.post(_seg(cid, WEEK, 1, 0))
    assert r.status_code == 200 and r.json() == {"week_id": WEEK, "day": 1, "segments_done": [0]}
    assert c.post(_seg(cid, WEEK, 1, 2)).json()["segments_done"] == [0, 2]
    assert c.post(_seg(cid, WEEK, 1, 2)).json()["segments_done"] == [0, 2]  # idempotent
    assert c.post(_seg(cid, WEEK, 3, 1)).json() == {"week_id": WEEK, "day": 3, "segments_done": [1]}
    progress = c.get(f"/api/children/{cid}/kg-home/weeks/{WEEK}").json()["progress"]
    assert progress["segments_done"] == {"1": [0, 2], "3": [1]}
    assert _ticks(cid) == [(WEEK, 1, 0), (WEEK, 1, 2), (WEEK, 3, 1)]
    assert c.delete(_seg(cid, WEEK, 1, 0)).json()["segments_done"] == [2]
    assert c.delete(_seg(cid, WEEK, 1, 0)).json()["segments_done"] == [2]  # un-ticking twice is fine


def test_two_segments_of_three_is_not_a_verdict_and_the_day_mark_is_its_own(c):
    """Ticks never mark the day done, the day mark never needs them, and no
    response grades a part-done day."""
    cid = _enrolled(c)
    c.post(_seg(cid, WEEK, 2, 0))
    c.post(_seg(cid, WEEK, 2, 1))
    view = c.get(f"/api/children/{cid}/kg-home/weeks/{WEEK}").json()
    assert view["progress"]["days_done"] == [] and view["progress"]["complete"] is False
    assert set(view["progress"]) == {"days_done", "complete", "assessment", "compact_days", "segments_done"}
    # «أتممنا جلسة اليوم» with only two ticks: accepted as it always was
    assert c.post(f"/api/children/{cid}/kg-home/weeks/{WEEK}/days/2").json()["days_done"] == [2]
    assert _ticks(cid) == [(WEEK, 2, 0), (WEEK, 2, 1)]
    # un-marking the day keeps what was ticked
    assert c.delete(f"/api/children/{cid}/kg-home/weeks/{WEEK}/days/2").json()["days_done"] == []
    assert _ticks(cid) == [(WEEK, 2, 0), (WEEK, 2, 1)]
    # a day done with no ticks at all is just as done
    assert c.post(f"/api/children/{cid}/kg-home/weeks/{WEEK}/days/4").json()["days_done"] == [4]


def test_only_a_segment_the_card_has_can_be_ticked(c):
    cid = _enrolled(c)
    card = c.get(f"/api/children/{cid}/kg-home/weeks/{WEEK}").json()["week"]["days"][0]
    n = len(card["segments"])
    assert c.post(_seg(cid, WEEK, 1, n - 1)).status_code == 200
    for bad in (n, 99, -1):
        r = c.post(_seg(cid, WEEK, 1, bad))
        assert r.status_code == 422 and r.json()["detail"]["error"] == "invalid_segment", bad
    assert c.post(_seg(cid, WEEK, 6, 0)).json()["detail"]["error"] == "invalid_day"
    assert c.post(_seg(cid, "kg1-w99", 1, 0)).status_code in (404, 422)
    assert c.post(_seg(cid, WEEK, 1, 0) + "x").status_code == 422  # not a number
    assert _ticks(cid) == [(WEEK, 1, n - 1)]


def test_ticks_need_enrolment_and_belong_to_the_family(c):
    cid = add_child(c, age_group="4-6")
    r = c.post(_seg(cid, WEEK, 1, 0))
    assert r.status_code == 409 and r.json()["detail"]["error"] == "not_enrolled"
    c.put(f"/api/children/{cid}/kg-home/level", json={"level": 1})
    other = {"X-Test-Device": OTHER}
    assert c.post(_seg(cid, WEEK, 1, 0), headers=other).status_code in (403, 404)
    assert c.delete(_seg(cid, WEEK, 1, 0), headers=other).status_code in (403, 404)
    assert _ticks(cid) == []


def test_tick_routes_are_404_with_the_flag_off(c, monkeypatch):
    cid = _enrolled(c)
    monkeypatch.setenv("KG_HOME_ENABLED", "0")
    for call in (c.post, c.delete):
        r = call(_seg(cid, WEEK, 1, 0))
        assert r.status_code == 404 and r.json()["detail"]["error"] == "kg_home_disabled"
    assert _ticks(cid) == []


def test_leaving_and_deleting_the_child_forget_the_ticks(c):
    from app.routers import privacy
    from tests.programs_support import DEVICE
    cid = _enrolled(c)
    c.post(_seg(cid, WEEK, 1, 0))
    c.post(_seg(cid, WEEK, 1, 1))
    assert c.delete(f"/api/children/{cid}/kg-home").json() == {"deleted": 3}  # the enrolment and two ticks
    assert _ticks(cid) == []
    c.put(f"/api/children/{cid}/kg-home/level", json={"level": 1})
    c.post(_seg(cid, WEEK, 2, 0))
    assert _ticks(cid) == [(WEEK, 2, 0)]
    privacy.erase_child(DEVICE, cid)  # the discovery-based delete path
    assert _ticks(cid) == []


def test_a_store_from_before_the_table_gets_it():
    assert SCHEMA_VERSION >= 42
    conn = sqlite3.connect(":memory:")
    conn.executescript(kg.CREATE_TABLES)
    kg.ensure_tables(conn)
    kg.ensure_tables(conn)  # idempotent
    cols = {r[1] for r in conn.execute("PRAGMA table_info(kg_home_segments)")}
    assert {"device_id", "child_id", "week_id", "day", "seg", "done_at"} <= cols
    conn.close()
