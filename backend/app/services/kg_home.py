"""«روضة البيت» — a parent-led home kindergarten (ages 4–6), behind KG_HOME_ENABLED.

Content-first, like the other family programs: every sentence a parent reads
comes from `knowledge_base/curriculum/kg_home/program.json` and the week
files beside it (built and checked by `ops/tools/kg_home/`). It lives in its
own curriculum folder, not in `programs/`: those ship Arabic and English
together, and this one is Arabic first (translations overlay later at
`curriculum/i18n/<lang>/kg_home/`, the same convention).
This module only picks the right week, remembers what a family finished and
adds the weekly check-list up into the «جاهزية الصف الأول» view. It never
authors text and never quotes Qur'an: the Qur'an segments carry a
surah/ayah reference and the app renders it from its own mushaf.

Three tables (schema v40), each with `device_id` and `child_id` so the
delete paths (privacy.erase_child / erase_account) reach them by discovery
(no CHECK constraints: values are validated here, and the account-deletion
suite seeds every table with generic rows):

* kg_home_enrolments — one row per child: the level the family chose.
* kg_home_days       — a day of a week marked done.
* kg_home_assessments — one row per check-list item: mastered/trying/not_yet.

Nothing here is a reward loop: no coins, no streaks. A week is «done» when
the parent says so.
"""
from __future__ import annotations

import json
import logging
import os
import re
import sqlite3
from datetime import datetime, timezone
from functools import lru_cache
from pathlib import Path
from typing import Any, Optional

from app.db.init_db import get_conn
from app.services import content_lang
from app.services import kg_media
from app.services import programs_common as pc

logger = logging.getLogger(__name__)

PROGRAM = "kg_home"
WEEKS_DIR = pc.PROGRAMS_DIR.parent / PROGRAM
MEDIA_ROOT = kg_media.REPO_ROOT
MEDIA_MANIFEST = MEDIA_ROOT / kg_media.MANIFEST_REL
WEEK_ID = re.compile(r"^kg[12]-w(0[1-9]|[12][0-9]|3[0-6])$")
STATUSES = ("mastered", "trying", "not_yet")
LEVELS = (1, 2)

CREATE_TABLES = """
CREATE TABLE IF NOT EXISTS kg_home_enrolments (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    device_id   TEXT    NOT NULL,
    child_id    INTEGER NOT NULL,
    level       INTEGER NOT NULL,
    started_at  TEXT    NOT NULL,
    updated_at  TEXT    NOT NULL,
    UNIQUE (child_id)
);
CREATE INDEX IF NOT EXISTS ix_kg_home_enrolments_device ON kg_home_enrolments (device_id, child_id);

CREATE TABLE IF NOT EXISTS kg_home_days (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    device_id   TEXT    NOT NULL,
    child_id    INTEGER NOT NULL,
    week_id     TEXT    NOT NULL,
    day         INTEGER NOT NULL,
    done_at     TEXT    NOT NULL,
    UNIQUE (child_id, week_id, day)
);
CREATE INDEX IF NOT EXISTS ix_kg_home_days_device ON kg_home_days (device_id, child_id);

CREATE TABLE IF NOT EXISTS kg_home_assessments (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    device_id   TEXT    NOT NULL,
    child_id    INTEGER NOT NULL,
    week_id     TEXT    NOT NULL,
    item_id     TEXT    NOT NULL,
    status      TEXT    NOT NULL,
    updated_at  TEXT    NOT NULL,
    UNIQUE (child_id, item_id)
);
CREATE INDEX IF NOT EXISTS ix_kg_home_assessments_device ON kg_home_assessments (device_id, child_id);
"""


class KgHomeError(Exception):
    def __init__(self, status: int, code: str, **extra: Any):
        super().__init__(code)
        self.status, self.code, self.extra = status, code, extra


def enabled() -> bool:
    """KG_HOME_ENABLED — off unless the operator turns it on. Off means the
    routes answer 404 and the app never shows the entry."""
    return os.environ.get("KG_HOME_ENABLED", "0").strip().lower() in ("1", "true", "yes", "on")


# v42: one row per segment of a day card the parent ticked. A day with two of
# its segments ticked is a day they started — it says nothing about the day
# being done («أتممنا جلسة اليوم» is its own mark, in kg_home_days).
CREATE_SEGMENTS = """
CREATE TABLE IF NOT EXISTS kg_home_segments (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    device_id   TEXT    NOT NULL,
    child_id    INTEGER NOT NULL,
    week_id     TEXT    NOT NULL,
    day         INTEGER NOT NULL,
    seg         INTEGER NOT NULL,
    done_at     TEXT    NOT NULL,
    UNIQUE (child_id, week_id, day, seg)
);
CREATE INDEX IF NOT EXISTS ix_kg_home_segments_device ON kg_home_segments (device_id, child_id);
"""


def ensure_tables(conn: sqlite3.Connection) -> None:
    conn.executescript(CREATE_TABLES)
    ensure_day_mode(conn)
    conn.executescript(CREATE_SEGMENTS)


# A day is done either in full or as «يوم مضغوط»: three segments of the same
# card (Qur'an, the story or the habit, Arabic). Both count as the day done.
DAY_MODES = ("full", "compact")


def ensure_day_mode(conn: sqlite3.Connection) -> None:
    """v41: `kg_home_days.mode` — how the day was done. Additive; a row from
    before the column reads `full`."""
    cols = {r[1] for r in conn.execute("PRAGMA table_info(kg_home_days)")}
    if cols and "mode" not in cols:
        conn.execute("ALTER TABLE kg_home_days ADD COLUMN mode TEXT NOT NULL DEFAULT 'full'")


def compact_segments(day: dict) -> list[int]:
    """Which segments of a day card make its compact version, by position:
    the Qur'an, then the story or the habit (the week's check-list on a day
    that has neither), then Arabic. Nothing is written for it — the three are
    taken from the card the parent already has."""
    segs = day.get("segments", [])

    def first(*strands: str) -> Optional[int]:
        return next((i for i, s in enumerate(segs) if s.get("strand") in strands), None)

    middle = first("faith", "habit")
    picks = [first("quran"), middle if middle is not None else first("assessment"), first("arabic")]
    return sorted(i for i in picks if i is not None)


def compact_days(doc: dict) -> dict[str, dict]:
    """`{day: {segments: [positions], minutes}}` for every day of a week."""
    out = {}
    for day in doc.get("days", []):
        idx = compact_segments(day)
        segs = day.get("segments", [])
        out[str(day["day"])] = {"segments": idx, "minutes": sum(int(segs[i].get("minutes") or 0) for i in idx)}
    return out


def _segments_done(conn: sqlite3.Connection, device_id: str, child_id: int, week_id: str) -> dict[str, list[int]]:
    out: dict[str, list[int]] = {}
    for r in conn.execute(
            "SELECT day, seg FROM kg_home_segments WHERE child_id = ? AND device_id = ? AND week_id = ? "
            "ORDER BY day, seg", (child_id, device_id, week_id)):
        out.setdefault(str(r["day"]), []).append(r["seg"])
    return out


def mark_segment(device_id: str, child_id: int, week_id: str, day: int, seg: int, done: bool) -> dict:
    """Tick (or un-tick) one segment of a day card. Only a position the week
    file has is accepted. It never marks the day done and never un-marks it."""
    doc = week_doc(week_id)  # 404 for a week that does not exist
    card = next((d for d in doc.get("days", []) if d.get("day") == day), None)
    if card is None:
        raise KgHomeError(422, "invalid_day")
    if not 0 <= seg < len(card.get("segments", [])):
        raise KgHomeError(422, "invalid_segment")
    conn = get_conn()
    try:
        ensure_tables(conn)
        if _enrolment(conn, device_id, child_id) is None:
            raise KgHomeError(409, "not_enrolled")
        if done:
            conn.execute(
                "INSERT OR IGNORE INTO kg_home_segments (device_id, child_id, week_id, day, seg, done_at) "
                "VALUES (?, ?, ?, ?, ?, ?)", (device_id, child_id, week_id, day, seg, _now()))
        else:
            conn.execute(
                "DELETE FROM kg_home_segments WHERE child_id = ? AND device_id = ? AND week_id = ? AND day = ? AND seg = ?",
                (child_id, device_id, week_id, day, seg))
        conn.commit()
        ticked = _segments_done(conn, device_id, child_id, week_id).get(str(day), [])
    finally:
        conn.close()
    return {"week_id": week_id, "day": day, "segments_done": ticked}


def _compact_done(conn: sqlite3.Connection, device_id: str, child_id: int, week_id: str) -> list[int]:
    return [r["day"] for r in conn.execute(
        "SELECT day FROM kg_home_days WHERE child_id = ? AND device_id = ? AND week_id = ? AND mode = 'compact' "
        "ORDER BY day", (child_id, device_id, week_id))]


def _now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


# ── Content ───────────────────────────────────────────────────────────────

@lru_cache(maxsize=96)
def _parse(path: str, mtime_ns: int) -> dict:  # noqa: ARG001 — mtime keys the cache
    return json.loads(Path(path).read_text(encoding="utf-8"))


def _read(base: Path, name: str, lang: Optional[str]) -> Optional[dict]:
    """The file in the reader's language, else Arabic; None when unreadable."""
    for path in dict.fromkeys((content_lang.localised(base, name, lang), base / name)):
        try:
            return _parse(str(path), path.stat().st_mtime_ns)
        except (OSError, ValueError) as exc:
            logger.warning("kg_home file unreadable: %s (%s)", path.name, exc)
    return None


def program(lang: Optional[str] = None) -> dict:
    doc = _read(WEEKS_DIR, "program.json", lang)
    if doc is None or not doc.get("is_published", False):
        raise KgHomeError(503, "program_unavailable")
    return doc


def week_doc(week_id: str, lang: Optional[str] = None) -> dict:
    """The week file in the reader's language, else Arabic. 404 for an id that
    is not a week, or a week that is not built yet — the app never sees a
    half-written week because the builder never writes one."""
    if not WEEK_ID.match(week_id or ""):
        raise KgHomeError(404, "week_not_found")
    doc = _read(WEEKS_DIR, f"{week_id}.json", lang) if (WEEKS_DIR / f"{week_id}.json").exists() else None
    if doc is None:
        raise KgHomeError(404, "week_not_found")
    return doc


def available_weeks(doc: dict) -> list[dict]:
    """The program's week index, trusting the file system over the index: a
    week listed as available whose file is missing is reported unavailable."""
    out = []
    for w in doc.get("weeks", []):
        there = bool(w.get("available")) and (WEEKS_DIR / f"{w['id']}.json").exists()
        out.append({**w, "available": there})
    return out


# ── Progress ──────────────────────────────────────────────────────────────

def _enrolment(conn: sqlite3.Connection, device_id: str, child_id: int) -> Optional[sqlite3.Row]:
    return conn.execute(
        "SELECT * FROM kg_home_enrolments WHERE child_id = ? AND device_id = ?",
        (child_id, device_id)).fetchone()


def _days(conn: sqlite3.Connection, device_id: str, child_id: int) -> dict[str, list[int]]:
    out: dict[str, list[int]] = {}
    for r in conn.execute(
            "SELECT week_id, day FROM kg_home_days WHERE child_id = ? AND device_id = ? ORDER BY day",
            (child_id, device_id)):
        out.setdefault(r["week_id"], []).append(r["day"])
    return out


def _marks(conn: sqlite3.Connection, device_id: str, child_id: int,
           week_id: Optional[str] = None) -> dict[str, str]:
    sql = "SELECT item_id, status FROM kg_home_assessments WHERE child_id = ? AND device_id = ?"
    args: list[Any] = [child_id, device_id]
    if week_id:
        sql += " AND week_id = ?"
        args.append(week_id)
    return {r["item_id"]: r["status"] for r in conn.execute(sql, args)}


def suggested_level(age_group: Optional[str], birth_month: Optional[str] = None) -> Optional[int]:
    """Level 1 for a 4-year-old, level 2 for a 5–6-year-old when the birth
    month says so; None when the band alone cannot tell (the parent picks)."""
    try:
        age = pc.age_in_months(birth_month, datetime.now(timezone.utc).date()) if birth_month else None
    except Exception:  # noqa: BLE001 — a malformed month is just "unknown"
        age = None
    if age is not None:
        if 42 <= age < 60:
            return 1
        if 60 <= age < 84:
            return 2
    return None


def overview(device_id: str, child: sqlite3.Row, lang: Optional[str]) -> dict:
    doc = program(lang)
    weeks = available_weeks(doc)
    conn = get_conn()
    try:
        ensure_tables(conn)
        enrol = _enrolment(conn, device_id, child["id"])
        days = _days(conn, device_id, child["id"])
        marks = _marks(conn, device_id, child["id"])
    finally:
        conn.close()
    assessed = {i.rsplit("-a", 1)[0] for i in marks}
    level = enrol["level"] if enrol else None
    listed, current = [], None
    for w in weeks:
        done = days.get(w["id"], [])
        entry = {"id": w["id"], "level": w["level"], "week": w["week"], "unit": w["unit"], "kind": w["kind"],
                 "title": w.get("title"), "available": w["available"], "days_done": done,
                 "complete": len(done) >= 5, "assessed": w["id"] in assessed}
        listed.append(entry)
        if current is None and level == w["level"] and w["available"] and len(done) < 5:
            current = {"week_id": w["id"], "day": next(d for d in range(1, 6) if d not in done)}
    keys = set(child.keys())
    return {
        "program": {k: doc.get(k) for k in ("id", "version", "title", "subtitle", "description", "disclaimer",
                                             "how_to", "levels", "strands", "pending_human_audio")},
        "child": {"id": child["id"], "name": child["name"], "age_group": child["age_group"]},
        "recommended": child["age_group"] == "4-6",
        "suggested_level": suggested_level(child["age_group"],
                                           child["birth_month"] if "birth_month" in keys else None),
        "enrolment": ({"level": enrol["level"], "started_at": enrol["started_at"]} if enrol else None),
        "current": current,
        "weeks": listed,
        "counts": {"available": sum(1 for w in listed if w["available"]),
                   "complete": sum(1 for w in listed if w["complete"]), "total": len(listed)},
    }


def set_level(device_id: str, child_id: int, level: int) -> dict:
    if level not in LEVELS:
        raise KgHomeError(422, "invalid_level")
    now = _now()
    conn = get_conn()
    try:
        ensure_tables(conn)
        conn.execute(
            "INSERT INTO kg_home_enrolments (device_id, child_id, level, started_at, updated_at) "
            "VALUES (?, ?, ?, ?, ?) ON CONFLICT(child_id) DO UPDATE SET level = excluded.level, "
            "device_id = excluded.device_id, updated_at = excluded.updated_at",
            (device_id, child_id, level, now, now))
        conn.commit()
    finally:
        conn.close()
    return {"level": level}


def leave(device_id: str, child_id: int) -> dict:
    """Stop the program for this child and forget what was recorded."""
    conn = get_conn()
    try:
        ensure_tables(conn)
        n = 0
        for table in ("kg_home_enrolments", "kg_home_days", "kg_home_assessments", "kg_home_segments"):
            n += conn.execute(f"DELETE FROM {table} WHERE child_id = ? AND device_id = ?",
                              (child_id, device_id)).rowcount
        conn.commit()
    finally:
        conn.close()
    return {"deleted": n}


def week_view(device_id: str, child_id: int, week_id: str, lang: Optional[str]) -> dict:
    doc = kg_media.enrich_week(
        week_doc(week_id, lang),
        root=MEDIA_ROOT,
        manifest_path=MEDIA_MANIFEST,
    )
    conn = get_conn()
    try:
        ensure_tables(conn)
        done = _days(conn, device_id, child_id).get(week_id, [])
        marks = _marks(conn, device_id, child_id, None if doc.get("kind") == "review" else week_id)
        compact_done = _compact_done(conn, device_id, child_id, week_id)
        ticked = _segments_done(conn, device_id, child_id, week_id)
    finally:
        conn.close()
    item_ids = {it["id"] for it in doc.get("assessment", [])}
    return {
        "week": doc,
        "progress": {"days_done": done, "complete": len(done) >= 5,
                     "assessment": {i: s for i, s in marks.items() if i in item_ids},
                     "compact_days": compact_done, "segments_done": ticked},
        "worksheets_url": f"/print/kg/{week_id}" if doc.get("worksheets") else None,
        "compact": compact_days(doc),
    }


def mark_day(device_id: str, child_id: int, week_id: str, day: int, done: bool, mode: str = "full") -> dict:
    week_doc(week_id)  # 404 for a week that does not exist
    if day not in range(1, 6):
        raise KgHomeError(422, "invalid_day")
    if mode not in DAY_MODES:
        raise KgHomeError(422, "invalid_mode")
    conn = get_conn()
    try:
        ensure_tables(conn)
        if _enrolment(conn, device_id, child_id) is None:
            raise KgHomeError(409, "not_enrolled")
        if done:
            # Marking again keeps the first `done_at` and records how it was done this time.
            conn.execute(
                "INSERT INTO kg_home_days (device_id, child_id, week_id, day, done_at, mode) "
                "VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT(child_id, week_id, day) DO UPDATE SET "
                "mode = excluded.mode, device_id = excluded.device_id",
                (device_id, child_id, week_id, day, _now(), mode))
        else:
            conn.execute("DELETE FROM kg_home_days WHERE child_id = ? AND device_id = ? AND week_id = ? AND day = ?",
                         (child_id, device_id, week_id, day))
        conn.commit()
        days = _days(conn, device_id, child_id).get(week_id, [])
        compact_done = _compact_done(conn, device_id, child_id, week_id)
    finally:
        conn.close()
    return {"week_id": week_id, "days_done": days, "complete": len(days) >= 5, "compact_days": compact_done}


def save_assessment(device_id: str, child_id: int, week_id: str, items: dict[str, Optional[str]]) -> dict:
    """Record the parent's three-way mark for check-list items of a week.
    `null` clears a mark. Unknown items and unknown statuses are refused —
    nothing is stored that the week file does not define."""
    doc = week_doc(week_id)
    known = {it["id"]: it for it in doc.get("assessment", [])}
    bad = [i for i in items if i not in known]
    if bad:
        raise KgHomeError(422, "unknown_item", items=bad[:5])
    if any(s is not None and s not in STATUSES for s in items.values()):
        raise KgHomeError(422, "invalid_status")
    now = _now()
    conn = get_conn()
    try:
        ensure_tables(conn)
        if _enrolment(conn, device_id, child_id) is None:
            raise KgHomeError(409, "not_enrolled")
        for item_id, status in items.items():
            if status is None:
                conn.execute("DELETE FROM kg_home_assessments WHERE child_id = ? AND device_id = ? AND item_id = ?",
                             (child_id, device_id, item_id))
                continue
            # A review week re-marks items of the weeks it covers: the row keeps
            # the item's own week so the readiness view counts it once.
            own_week = known[item_id].get("from_week") or week_id
            conn.execute(
                "INSERT INTO kg_home_assessments (device_id, child_id, week_id, item_id, status, updated_at) "
                "VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT(child_id, item_id) DO UPDATE SET "
                "status = excluded.status, updated_at = excluded.updated_at, device_id = excluded.device_id",
                (device_id, child_id, own_week, item_id, status, now))
        conn.commit()
        marks = _marks(conn, device_id, child_id)
    finally:
        conn.close()
    return {"week_id": week_id, "assessment": {i: s for i, s in marks.items() if i in known}}


def readiness(device_id: str, child_id: int, lang: Optional[str]) -> dict:
    """«جاهزية الصف الأول»: every end-of-kindergarten outcome with how the
    child's check-list items for it stand. An outcome with no rated item is
    `unrated` — never guessed.

    Only the levels the family has worked in are counted: the enrolled level,
    plus any level that already holds a mark. A level-1 family is not shown
    dozens of unrated level-2 items; an outcome whose items all sit in another
    level is `other_level`."""
    doc = program(lang)
    conn = get_conn()
    try:
        ensure_tables(conn)
        marks = _marks(conn, device_id, child_id)
        enrol = _enrolment(conn, device_id, child_id)
    finally:
        conn.close()
    levels = {int(i[2]) for i in marks if i[:2] == "kg" and i[2:3] in ("1", "2")}
    if enrol:
        levels.add(int(enrol["level"]))
    if not levels:
        levels = {1, 2}
    by_outcome: dict[str, dict[str, int]] = {}
    for w in available_weeks(doc):
        if not w["available"] or w["kind"] != "teach" or w["level"] not in levels:
            continue
        try:
            week = week_doc(w["id"], lang)
        except KgHomeError:
            continue
        for it in week.get("assessment", []):
            c = by_outcome.setdefault(it["outcome"], {"mastered": 0, "trying": 0, "not_yet": 0, "unrated": 0})
            c[marks.get(it["id"], "unrated")] += 1
    out = []
    for o in doc.get("outcomes", []):
        c = by_outcome.get(o["id"], {"mastered": 0, "trying": 0, "not_yet": 0, "unrated": 0})
        rated = c["mastered"] + c["trying"] + c["not_yet"]
        total = rated + c["unrated"]
        if total == 0:
            state = "other_level"
        elif rated == 0:
            state = "unrated"
        elif c["mastered"] == total:
            state = "mastered"
        elif c["mastered"] * 2 >= total:
            state = "mostly"
        else:
            state = "in_progress"
        out.append({"id": o["id"], "strand": o["strand"], "text": o["text"], "benchmark": o.get("benchmark", ""),
                    "sources": [{"id": s, **doc.get("sources", {}).get(s, {})} for s in o.get("sources", [])],
                    "items": c, "state": state})
    return {"outcomes": out, "strands": doc.get("strands", []), "levels": sorted(levels),
            "summary": {s: sum(1 for o in out if o["state"] == s)
                        for s in ("mastered", "mostly", "in_progress", "unrated", "other_level")},
            "disclaimer": doc.get("disclaimer")}
