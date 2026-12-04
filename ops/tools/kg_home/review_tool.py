#!/usr/bin/env python3
"""أداة مراجعة المسودات بنموذج من عائلة أخرى: عرض بعناوين ثابتة، ثم تطبيق تصحيحات معنونة.

  review_tool.py show 1 2            يعرض مسودات المستوى ١ الوحدة ٢ سطرًا سطرًا بعنوان لكل سطر
  review_tool.py apply FILE.json     يطبّق تصحيحات [{addr, new, why}] (أو {addr, delete: true, why}) ويكتب reviewed/ ويعيد التدقيق
العنوان:  kg1-w07|d2|arabic|steps[1]   أو   kg1-w07|note   أو   kg1-w07|prep[3]   أو   kg1-w07|rg|math|say
"""
from __future__ import annotations

import json
import os
import re
import sys

import gen_weeks
import paths
import scope

REVIEWED = str(paths.REVIEWED)
WHY = {"lang", "fact", "align", "safety", "age", "religion", "clarity"}


def unit_weeks(level: int, unit: int) -> list[str]:
    return [f"kg{level}-w{w:02d}" for w in range((unit - 1) * 6 + 1, unit * 6) if w in scope.TEACH_WEEKS]


def source(wid: str) -> dict:
    for folder in (REVIEWED, gen_weeks.DRAFTS):
        p = os.path.join(folder, wid + ".json")
        if os.path.exists(p):
            d = gen_weeks.load_json(p)
            return d.get("draft") or d
    raise SystemExit(f"no draft for {wid}")


def rows(wid: str, draft: dict):
    yield f"{wid}|note", draft["parent_note"]
    for i, x in enumerate(draft["prep"]):
        yield f"{wid}|prep[{i}]", x
    blocks = [(f"d{d['day']}", k, d[k]) for d in draft["days"] for k in d if k != "day"]
    blocks += [("rg", k, draft["review_games"][k]) for k in ("arabic", "math")]
    for day, key, seg in blocks:
        base = f"{wid}|{day}|{key}"
        yield f"{base}|title", seg["title"]
        for i, m in enumerate(seg.get("materials", [])):
            yield f"{base}|materials[{i}]", m
        for i, s in enumerate(seg["steps"]):
            yield f"{base}|steps[{i}]", s
        yield f"{base}|say", seg["say"]
        if seg.get("tip"):
            yield f"{base}|tip", seg["tip"]


def show(level: int, unit: int) -> None:
    for wid in unit_weeks(level, unit):
        sk = gen_weeks.skel(wid)
        a, e = sk["arabic"], sk["english"]
        rot = sk["rotation"]
        print(f"\n##### {wid} — عمر {'٤–٥' if level == 1 else '٥–٦'} | عربي: {a['title']} | كلمات الأسبوع: "
              f"{' ، '.join(gen_weeks.week_words(sk)) or '—'} | حساب: {sk['math']['title']} (حدّ الأعداد {gen_weeks.math_max(sk)})"
              f" | علوم: {sk['science']['title']} | إنجليزي: {', '.join(e['words'])} | فن: {sk['art']['title']}"
              f" | عادة: {sk['habit']['title']} ({sk['habit']['phase']}) | rotating: d1={rot[0]} d2={rot[1]} d3={rot[2]} d4={rot[3]}")
        for addr, text in rows(wid, source(wid)):
            print(f"{addr} :: {text}")


def set_addr(draft: dict, addr: str, new: str) -> None:
    parts = addr.split("|")[1:]
    if parts == ["note"]:
        draft["parent_note"] = new
        return
    m = re.fullmatch(r"prep\[(\d+)\]", parts[0])
    if m:
        draft["prep"][int(m.group(1))] = new
        return
    day, key, field = parts
    seg = draft["review_games"][key] if day == "rg" else next(d for d in draft["days"] if f"d{d['day']}" == day)[key]
    m = re.fullmatch(r"(steps|materials)\[(\d+)\]", field)
    if m:
        seg[m.group(1)][int(m.group(2))] = new
    elif field in ("title", "say", "tip"):
        seg[field] = new
    else:
        raise KeyError(field)


def del_addr(draft: dict, addr: str) -> None:
    """يحذف عنصرًا من قائمة (خطوة أو أداة أو بند تحضير)."""
    parts = addr.split("|")[1:]
    m = re.fullmatch(r"prep\[(\d+)\]", parts[0])
    if m:
        del draft["prep"][int(m.group(1))]
        return
    day, key, field = parts
    seg = draft["review_games"][key] if day == "rg" else next(d for d in draft["days"] if f"d{d['day']}" == day)[key]
    m = re.fullmatch(r"(steps|materials)\[(\d+)\]", field)
    if not m:
        raise KeyError(f"cannot delete {addr}")
    del seg[m.group(1)][int(m.group(2))]


def _index(addr: str) -> int:
    return int(re.search(r"\[(\d+)\]$", addr).group(1))


def apply(path: str) -> None:
    """يطبّق رقعة: {addr, new, why} للاستبدال أو {addr, delete: true, why} للحذف. العناوين كلها تُحسب
    على النص قبل الرقعة؛ الحذف يُنفَّذ بعد الاستبدال ومن الفهرس الأكبر إلى الأصغر."""
    patches = json.load(open(path, encoding="utf-8"))
    meta = patches.get("meta", {}) if isinstance(patches, dict) else {}
    edits = patches["edits"] if isinstance(patches, dict) else patches
    weeks = meta.get("weeks") or sorted({e["addr"].split("|")[0] for e in edits})
    by_week: dict[str, list[dict]] = {w: [] for w in weeks}
    for e in edits:
        if e.get("why") not in WHY:
            raise SystemExit(f"bad why in {e.get('addr')}: {e.get('why')} (allowed {sorted(WHY)})")
        by_week.setdefault(e["addr"].split("|")[0], []).append(e)
    os.makedirs(REVIEWED, exist_ok=True)
    bad = 0
    for wid, es in by_week.items():
        if not es:
            continue
        prev = {}
        rp = os.path.join(REVIEWED, wid + ".json")
        if os.path.exists(rp):
            prev = gen_weeks.load_json(rp).get("review") or {}
        draft = source(wid)
        valid_addrs = {a for a, _ in rows(wid, draft)}
        seen: set[str] = set()
        for e in es:
            if e["addr"] not in valid_addrs:
                raise SystemExit(f"unknown addr {e['addr']}")
            if e["addr"] in seen:
                raise SystemExit(f"duplicate addr {e['addr']}")
            seen.add(e["addr"])
        for e in es:
            if not e.get("delete"):
                set_addr(draft, e["addr"], e["new"])
        for e in sorted((e for e in es if e.get("delete")), key=lambda e: _index(e["addr"]), reverse=True):
            del_addr(draft, e["addr"])
        sk = gen_weeks.skel(wid)
        probs = gen_weeks.validate(sk, draft)
        if probs:
            bad += 1
            print(f"✗ {wid}: " + " ; ".join(probs[:6]))
            continue
        this = {"patch": os.path.basename(path), "model": meta.get("model", "claude"), "edits": len(es),
                "by_why": {w: sum(1 for e in es if e["why"] == w) for w in sorted({e["why"] for e in es})}}
        if prev:  # جولة لاحقة: سجلّ المراجعة الأولى يبقى، وتُضاف الجولة إلى «fixes»
            review = dict(prev, fixes=[*prev.get("fixes", []), this])
        else:
            review = {k: this[k] for k in ("model", "edits", "by_why")}
        with open(rp, "w", encoding="utf-8") as f:
            json.dump({"id": wid, "draft": draft, "review": review}, f, ensure_ascii=False, indent=1)
        print(f"✓ {wid}: {len(es)} edits")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    if sys.argv[1] == "show":
        show(int(sys.argv[2]), int(sys.argv[3]))
    elif sys.argv[1] == "apply":
        apply(sys.argv[2])
