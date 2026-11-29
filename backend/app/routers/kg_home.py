"""«روضة البيت» — parent endpoints and the printable worksheets.

Everything here is behind `KG_HOME_ENABLED` (default off): with the flag off
every route answers 404 `kg_home_disabled`, and `GET /api/app-config` says
`kg_home_enabled: false` so no installed build shows the entry.

Parent routes sit under `/api/children/{child_id}/kg-home` (a protected
prefix: Bearer token; the handler checks the child belongs to the device).
The worksheets page is public HTML like `/print/ramadan` — it carries no
family data, only the week's generated sheets.
"""
from __future__ import annotations

from typing import Optional

from fastapi import APIRouter, HTTPException, Query, Request
from fastapi.responses import HTMLResponse
from pydantic import BaseModel, Field

from app.services import kg_home as kg
from app.services import kg_sheets
from app.services import programs_common as pc

router = APIRouter(tags=["kg-home"])
print_router = APIRouter()


def _gate() -> None:
    if not kg.enabled():
        raise HTTPException(status_code=404, detail={"error": "kg_home_disabled"})


def _device(request: Request) -> str:
    device_id = getattr(request.state, "device_id", None)
    if not device_id:
        raise HTTPException(status_code=401, detail="مطلوب توثيق.")
    return device_id


def _child(request: Request, child_id: int):
    _gate()
    device_id = _device(request)
    try:
        return device_id, pc.owned_child(device_id, child_id)
    except pc.ChildNotFound:
        raise HTTPException(status_code=404, detail={"error": "child_not_found"}) from None


def _refuse(exc: kg.KgHomeError) -> HTTPException:
    return HTTPException(status_code=exc.status, detail={"error": exc.code, **exc.extra})


class LevelBody(BaseModel):
    level: int = Field(..., ge=1, le=2)


class AssessmentBody(BaseModel):
    # item id → "mastered" | "trying" | "not_yet" | null (clear)
    items: dict[str, Optional[str]] = Field(..., min_length=1, max_length=80)


@router.get("/children/{child_id}/kg-home", summary="«روضة البيت»: the program and this child's place in it")
def kg_overview(child_id: int, request: Request, lang: Optional[str] = Query(None)):
    device_id, child = _child(request, child_id)
    try:
        return kg.overview(device_id, child, lang)
    except kg.KgHomeError as exc:
        raise _refuse(exc) from None


@router.put("/children/{child_id}/kg-home/level", summary="Start «روضة البيت» at a level, or change it")
def kg_set_level(child_id: int, body: LevelBody, request: Request):
    device_id, _ = _child(request, child_id)
    try:
        return kg.set_level(device_id, child_id, body.level)
    except kg.KgHomeError as exc:
        raise _refuse(exc) from None


@router.delete("/children/{child_id}/kg-home", summary="Leave «روضة البيت» and forget this child's record")
def kg_leave(child_id: int, request: Request):
    device_id, _ = _child(request, child_id)
    return kg.leave(device_id, child_id)


@router.get("/children/{child_id}/kg-home/weeks/{week_id}", summary="One week: five day cards, sheets, check-list")
def kg_week(child_id: int, week_id: str, request: Request, lang: Optional[str] = Query(None)):
    device_id, _ = _child(request, child_id)
    try:
        return kg.week_view(device_id, child_id, week_id, lang)
    except kg.KgHomeError as exc:
        raise _refuse(exc) from None


class DayBody(BaseModel):
    # «يوم مضغوط»: three segments of the same card. A build that sends no body means the full day.
    mode: str = Field("full", max_length=16)


@router.post("/children/{child_id}/kg-home/weeks/{week_id}/days/{day}", summary="Mark a day done (in full or compact)")
def kg_day_done(child_id: int, week_id: str, day: int, request: Request, body: Optional[DayBody] = None):
    device_id, _ = _child(request, child_id)
    try:
        return kg.mark_day(device_id, child_id, week_id, day, done=True, mode=body.mode if body else "full")
    except kg.KgHomeError as exc:
        raise _refuse(exc) from None


@router.post("/children/{child_id}/kg-home/weeks/{week_id}/days/{day}/segments/{seg}",
             summary="Tick one segment of a day card")
def kg_segment_done(child_id: int, week_id: str, day: int, seg: int, request: Request):
    device_id, _ = _child(request, child_id)
    try:
        return kg.mark_segment(device_id, child_id, week_id, day, seg, done=True)
    except kg.KgHomeError as exc:
        raise _refuse(exc) from None


@router.delete("/children/{child_id}/kg-home/weeks/{week_id}/days/{day}/segments/{seg}",
               summary="Un-tick a segment")
def kg_segment_undo(child_id: int, week_id: str, day: int, seg: int, request: Request):
    device_id, _ = _child(request, child_id)
    try:
        return kg.mark_segment(device_id, child_id, week_id, day, seg, done=False)
    except kg.KgHomeError as exc:
        raise _refuse(exc) from None


@router.delete("/children/{child_id}/kg-home/weeks/{week_id}/days/{day}", summary="Un-mark a day")
def kg_day_undo(child_id: int, week_id: str, day: int, request: Request):
    device_id, _ = _child(request, child_id)
    try:
        return kg.mark_day(device_id, child_id, week_id, day, done=False)
    except kg.KgHomeError as exc:
        raise _refuse(exc) from None


@router.put("/children/{child_id}/kg-home/weeks/{week_id}/assessment", summary="Save the week's check-list marks")
def kg_assessment(child_id: int, week_id: str, body: AssessmentBody, request: Request):
    device_id, _ = _child(request, child_id)
    try:
        return kg.save_assessment(device_id, child_id, week_id, body.items)
    except kg.KgHomeError as exc:
        raise _refuse(exc) from None


@router.get("/children/{child_id}/kg-home/readiness", summary="«جاهزية الصف الأول»: outcomes and where the child stands")
def kg_readiness(child_id: int, request: Request, lang: Optional[str] = Query(None)):
    device_id, _ = _child(request, child_id)
    try:
        return kg.readiness(device_id, child_id, lang)
    except kg.KgHomeError as exc:
        raise _refuse(exc) from None


@print_router.get("/print/kg/{week_id}", response_class=HTMLResponse, include_in_schema=False)
def kg_week_sheets(week_id: str) -> HTMLResponse:
    """The week's worksheets as A4 pages: generated SVG, no family data."""
    _gate()
    try:
        week = kg.week_doc(week_id)
    except kg.KgHomeError as exc:
        raise HTTPException(status_code=exc.status, detail={"error": exc.code}) from None
    sheets = week.get("worksheets") or []
    if not sheets:
        raise HTTPException(status_code=404, detail={"error": "no_worksheets"})
    label = f"المستوى {pc.arabic_digits(str(week['level']))} · الأسبوع {pc.arabic_digits(str(week['week']))}"
    return HTMLResponse(kg_sheets.page(sheets, title=f"أوراق عمل: {week['title']}", label=label),
                        headers={"Cache-Control": "public, max-age=3600"})
