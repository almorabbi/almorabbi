"""أوراق عمل «روضة البيت»: HTML/SVG مولَّد برمجيًا، ومفاتيح الإجابة محسوبة.

لا نص من نموذج ولا صور: أشكال هندسية فقط (لا وجوه). كل ورقة حتمية ببذرتها.
الواجهة:  build(sheet) -> {"title", "tasks": [html...], "answers": [str...]}
          page(sheet, lang_dir="rtl") -> صفحة HTML كاملة A4 (للمعاينة والطباعة)
"""
from __future__ import annotations

import functools
import html
import json
import random
import re
from pathlib import Path

AR = str.maketrans("0123456789", "٠١٢٣٤٥٦٧٨٩")
INK, SOFT, GOLD, CORAL, CREAM = "#0F6B5C", "#9DB8B2", "#F7C548", "#F4A492", "#FBF1DE"
DAYS = ["السبت", "الأحد", "الاثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة"]
SHAPE_AR = {"circle": "دائرة", "square": "مربع", "triangle": "مثلث", "rectangle": "مستطيل", "star": "نجمة",
            "diamond": "معيّن", "sphere": "كرة", "cube": "مكعب", "cylinder": "أسطوانة", "cone": "مخروط"}
SIDES = {"circle": 0, "square": 4, "triangle": 3, "rectangle": 4}
_LETTER_STROKES_PATH = Path(__file__).resolve().parent.parent / "data" / "kg_letter_strokes.json"


@functools.lru_cache(maxsize=1)
def letter_strokes_data() -> dict:
    """جدول مسارات كتابة الـ٢٨ حرفًا المنفردة (خط Noto Naskh Arabic OFL + جدول يدوي لنقاط البداية والأسهم)."""
    if not _LETTER_STROKES_PATH.is_file():
        return {"meta": {}, "letters": {}}
    return json.loads(_LETTER_STROKES_PATH.read_text(encoding="utf-8"))


def n(x) -> str:
    return str(x).translate(AR)


def e(s: str) -> str:
    return html.escape(str(s))


# ------------------------------------------------------------------ أشكال
def shape(kind: str, size: int = 26, fill: str = "none", stroke: str = INK) -> str:
    s, h = size, size / 2
    a = f'fill="{fill}" stroke="{stroke}" stroke-width="2" stroke-linejoin="round"'
    if kind == "circle":
        body = f'<circle cx="{h}" cy="{h}" r="{h - 2}" {a}/>'
    elif kind == "square":
        body = f'<rect x="2" y="2" width="{s - 4}" height="{s - 4}" rx="2" {a}/>'
    elif kind == "rectangle":
        body = f'<rect x="2" y="{s * .25}" width="{s - 4}" height="{s * .5}" rx="2" {a}/>'
    elif kind == "triangle":
        body = f'<polygon points="{h},3 {s - 3},{s - 3} 3,{s - 3}" {a}/>'
    elif kind == "diamond":
        body = f'<polygon points="{h},2 {s - 2},{h} {h},{s - 2} 2,{h}" {a}/>'
    elif kind == "star":
        import math
        pts = []
        for i in range(10):
            r = (h - 2) if i % 2 == 0 else (h - 2) * .42
            ang = -math.pi / 2 + i * math.pi / 5
            pts.append(f"{h + r * math.cos(ang):.1f},{h + r * math.sin(ang):.1f}")
        body = f'<polygon points="{" ".join(pts)}" {a}/>'
    elif kind == "sphere":
        body = (f'<circle cx="{h}" cy="{h}" r="{h - 2}" {a}/>'
                f'<ellipse cx="{h}" cy="{h}" rx="{h - 2}" ry="{h * .35}" fill="none" stroke="{stroke}" stroke-width="1" stroke-dasharray="3 3"/>')
    elif kind == "cube":
        q = s * .28
        body = (f'<rect x="2" y="{q}" width="{s - q - 2}" height="{s - q - 2}" {a}/>'
                f'<polygon points="2,{q} {q + 2},2 {s - 2},2 {s - q},{q}" {a}/>'
                f'<polygon points="{s - q},{q} {s - 2},2 {s - 2},{s - q - 2} {s - q},{s - 2}" {a}/>')
    elif kind == "cylinder":
        r = s * .16
        body = (f'<path d="M{s * .2},{r + 2} V{s - r - 2} A{s * .3},{r} 0 0 0 {s * .8},{s - r - 2} V{r + 2}" {a}/>'
                f'<ellipse cx="{h}" cy="{r + 2}" rx="{s * .3}" ry="{r}" {a}/>')
    elif kind == "cone":
        r = s * .16
        body = (f'<path d="M{h},3 L{s * .85},{s - r - 2} A{s * .35},{r} 0 0 1 {s * .15},{s - r - 2} Z" {a}/>')
    else:
        raise ValueError(kind)
    return f'<svg class="shp" width="{s}" height="{s}" viewBox="0 0 {s} {s}">{body}</svg>'


def group(count: int, kind: str = "circle", size: int = 26) -> str:
    return '<span class="grp">' + "".join(shape(kind, size) for _ in range(count)) + "</span>"


def box(w: int = 44) -> str:
    return f'<span class="box" style="width:{w}px"></span>'


def trace(text: str, size: int = 64, width: int | None = None, font: str = "'KG Naskh', 'Noto Naskh Arabic', Amiri, Cairo", solid: bool = False) -> str:
    """نص بحدود منقّطة للتتبّع (أو مصمت كنموذج) فوق سطر."""
    w = width or int(size * 0.75 * max(1, len(text)) + 24)
    h = int(size * 1.5)
    style = (f'fill="{INK}"' if solid else f'fill="none" stroke="{SOFT}" stroke-width="1.6" stroke-dasharray="3 4"')
    return (f'<svg class="trace" width="{w}" height="{h}" viewBox="0 0 {w} {h}">'
            f'<line x1="0" y1="{h * .78}" x2="{w}" y2="{h * .78}" stroke="{CORAL}" stroke-width="1"/>'
            f'<text x="{w / 2}" y="{h * .74}" text-anchor="middle" font-family="{font}, sans-serif" font-size="{size}" '
            f'font-weight="800" {style}>{e(text)}</text></svg>')


def lines(count: int = 2) -> str:
    return "".join('<div class="wline"></div>' for _ in range(count))


def task(title: str, body: str) -> str:
    return f'<div class="task"><h3>{e(title)}</h3><div class="tb">{body}</div></div>'


def ten_frame(filled: int) -> str:
    cells = "".join(f'<rect x="{2 + (i % 5) * 26}" y="{2 + (i // 5) * 26}" width="26" height="26" fill="none" stroke="{INK}" stroke-width="1.5"/>'
                    + (f'<circle cx="{15 + (i % 5) * 26}" cy="{15 + (i // 5) * 26}" r="8" fill="{GOLD}" stroke="{INK}"/>' if i < filled else "")
                    for i in range(10))
    return f'<svg class="tf" width="134" height="56" viewBox="0 0 134 56">{cells}</svg>'


# ------------------------------------------------------------- مولّدات الحساب
def _numeral(p, rnd):
    nums, top = p["nums"], p.get("count_to") or max(p["nums"])
    tasks, ans = [], []
    for x in nums:
        tasks.append(task(f"تتبَّع الرقم {n(x)} ثم اكتبه", trace(n(x), 84, 90, solid=True)
                          + "".join(trace(n(x), 84, 90) for _ in range(5)) + lines(1)))
    counts = [rnd.randint(0 if 0 in nums else 1, max(1, top)) for _ in range(4)]
    counts[0] = nums[-1]
    kinds = ["circle", "star", "triangle", "square"]
    rows = "".join(f'<div class="row">{group(c, kinds[i]) or ""}<span class="sp"></span>{box()}</div>' for i, c in enumerate(counts))
    tasks.append(task("عُدَّ واكتب العدد في المربع", rows))
    ans.append("العدّ: " + "، ".join(n(c) for c in counts))
    return tasks, ans


def _count_match(p, rnd):
    top = p["max"]
    counts = rnd.sample(range(1, top + 1), min(6, top))
    kinds = ["circle", "star", "triangle", "square", "diamond", "circle"]
    rows = "".join(f'<div class="row">{group(c, kinds[i], 22)}<span class="sp"></span>{box()}</div>' for i, c in enumerate(counts))
    return [task("عُدَّ كل مجموعة واكتب عددها", rows)], ["العدّ: " + "، ".join(n(c) for c in counts)]


def _match_sets(p, rnd):
    top = p["max"]
    counts = rnd.sample(range(1, top + 1), min(4, top))
    right = counts[:]
    rnd.shuffle(right)
    rows = "".join(f'<div class="row">{group(a, "circle")}<span class="sp dotl"></span>{group(b, "star")}</div>'
                   for a, b in zip(counts, right))
    return [task("صِل كل مجموعة بالمجموعة التي تساويها في العدد", rows)], \
           ["التوصيل (يمين ← يسار): " + "، ".join(f"{n(a)}←{n(a)}" for a in counts)]


def _compare_sets(p, rnd):
    top = p["max"]
    pairs = []
    for i in range(5):
        a = rnd.randint(1, top)
        b = a if i == 3 else rnd.choice([x for x in range(1, top + 1) if x != a])
        pairs.append((a, b))
    rows = "".join(f'<div class="row two"><span class="cell">{group(a, "circle", 20)}</span><span class="cell">{group(b, "circle", 20)}</span></div>'
                   for a, b in pairs)
    key = ["اليمنى" if a > b else "اليسرى" if b > a else "متساويتان" for a, b in pairs]
    return [task("لوِّن المجموعة الأكثر. وإن تساوتا فضع علامة = بينهما", rows)], ["الأكثر: " + "، ".join(key)]


def _compare_nums(p, rnd):
    top = p["max"]
    pairs = [(rnd.randint(0, top), rnd.randint(0, top)) for _ in range(8)]
    pairs = [(a, b if b != a else (a + 1) % (top + 1)) for a, b in pairs]
    rows = "".join(f'<span class="pair"><b>{n(a)}</b>{box(34)}<b>{n(b)}</b></span>' for a, b in pairs)
    order = sorted(rnd.sample(range(0, top + 1), 5))
    shuf = order[:]
    rnd.shuffle(shuf)
    t2 = task("رتِّب من الأصغر إلى الأكبر", '<div class="row">' + " ".join(f"<b class='num'>{n(x)}</b>" for x in shuf)
              + '</div><div class="row">' + "".join(box() for _ in order) + "</div>")
    return [task("ضع دائرة حول العدد الأكبر في كل زوج", f'<div class="pairs">{rows}</div>'), t2], \
           ["الأكبر: " + "، ".join(n(max(a, b)) for a, b in pairs), "الترتيب: " + "، ".join(n(x) for x in order)]


def _sequence(p, rnd):
    lo, hi = p["lo"], p["hi"]
    seq = list(range(lo, hi + 1))
    k = 3 if hi <= 20 else 4
    start = rnd.randint(1, k - 1)
    blanks = {x for i, x in enumerate(seq) if i % k == start and i not in (0,)}
    cells = "".join(f'<span class="cellnum">{"" if x in blanks else n(x)}</span>' for x in seq)
    cls = "grid10" if hi > 20 else "strip"
    tasks = [task(f"أكمل الأعداد الناقصة من {n(lo)} إلى {n(hi)}", f'<div class="{cls}">{cells}</div>')]
    ans = ["الناقص: " + "، ".join(n(x) for x in sorted(blanks))]
    if hi <= 20:
        qs = rnd.sample(range(max(lo + 1, 1), hi), 4)
        tasks.append(task("اكتب العدد الذي قبله والذي بعده", "".join(
            f'<span class="pair">{box(34)}<b>{n(x)}</b>{box(34)}</span>' for x in qs)))
        ans.append("قبل/بعد: " + "، ".join(f"{n(x - 1)}·{n(x)}·{n(x + 1)}" for x in qs))
    return tasks, ans


def _bonds(p, rnd):
    total = p["total"]
    totals = [total] if total <= 5 or total == 10 else [total - 1, total]
    tasks, ans = [], []
    for t in totals:
        parts = [(a, t - a) for a in range(0, t + 1)]
        rnd.shuffle(parts)
        parts = parts[:6]
        rows = "".join(f'<span class="pair"><b>{n(a)}</b> و {box(34)} = <b>{n(t)}</b></span>' for a, _ in parts)
        extra = ten_frame(0) if t == 10 else ""
        tasks.append(task(f"روابط العدد {n(t)}: أكمل الجزء الناقص", extra + f'<div class="pairs">{rows}</div>'))
        ans.append(f"روابط {n(t)}: " + "، ".join(f"{n(a)}+{n(b)}" for a, b in parts))
    return tasks, ans


def _ops(p, rnd, kinds):
    top = p["max"]
    probs, seen = [], set()
    while len(probs) < 8:
        op = rnd.choice(kinds)
        if op == "+":
            a = rnd.randint(0, top)
            b = rnd.randint(0, top - a)
            c = a + b
        else:
            a = rnd.randint(1, top)
            b = rnd.randint(0, a)
            c = a - b
        if (a, op, b) in seen:
            continue
        seen.add((a, op, b))
        probs.append((a, op, b, c))
    pics = ""
    for a, op, b, c in probs[:2]:
        if op == "+":
            pics += f'<div class="row">{group(a, "circle", 20)} <b class="op">+</b> {group(b, "star", 20)} <b class="op">=</b> {box()}</div>'
        else:
            pics += (f'<div class="row"><span class="grp">' + "".join(shape("circle", 20, fill=CREAM) for _ in range(a - b))
                     + "".join(f'<span class="x">{shape("circle", 20)}</span>' for _ in range(b))
                     + f'</span> <b class="op">=</b> {box()}</div>')
    rows = "".join(f'<span class="pair"><b>{n(a)}</b> {"+" if op == "+" else "−"} <b>{n(b)}</b> = {box(34)}</span>' for a, op, b, c in probs[2:])
    return [task("انظر إلى الصورة واكتب الناتج", pics), task("احسب", f'<div class="pairs">{rows}</div>')], \
           ["الصور: " + "، ".join(n(c) for *_, c in probs[:2]), "احسب: " + "، ".join(n(c) for *_, c in probs[2:])]


def _add(p, rnd): return _ops(p, rnd, ["+"])
def _sub(p, rnd): return _ops(p, rnd, ["-"])
def _addsub(p, rnd): return _ops(p, rnd, ["+", "-"])


def _missing(p, rnd):
    top = p["max"]
    probs = []
    while len(probs) < 8:
        c = rnd.randint(2, top)
        a = rnd.randint(0, c)
        probs.append((a, c - a, c, rnd.choice("+-")))
    rows = ""
    for a, b, c, op in probs:
        rows += (f'<span class="pair"><b>{n(a)}</b> + {box(34)} = <b>{n(c)}</b></span>' if op == "+"
                 else f'<span class="pair"><b>{n(c)}</b> − {box(34)} = <b>{n(a)}</b></span>')
    return [task("اكتب العدد الناقص", f'<div class="pairs">{rows}</div>')], ["الناقص: " + "، ".join(n(b) for _, b, _, _ in probs)]


def _doubles(p, rnd):
    top = p["max"]
    xs = list(range(1, top + 1))
    rnd.shuffle(xs)
    rows = "".join(f'<div class="row">{group(x, "circle", 20)} <b class="op">+</b> {group(x, "circle", 20)} <b class="op">=</b> {box()}</div>' for x in xs)
    return [task("الضِّعف: اجمع العدد مع نفسه", rows)], ["الضعف: " + "، ".join(f"{n(x)}+{n(x)}={n(2 * x)}" for x in xs)]


def _teen(p, rnd):
    tasks, ans = [], []
    for x in p["nums"]:
        body = (f'<div class="row">{ten_frame(10)} {ten_frame(x - 10)}</div>'
                f'<div class="row"><span class="pair"><b>{n(10)}</b> + {box(34)} = <b>{n(x)}</b></span>'
                f'{trace(n(x), 56, 110, solid=True)}{trace(n(x), 56, 110)}{trace(n(x), 56, 110)}</div>')
        tasks.append(task(f"العدد {n(x)}: عشرة وكم؟", body))
        ans.append(f"{n(x)} = {n(10)} + {n(x - 10)}")
    return tasks, ["، ".join(ans)]


def _one_more_less(p, rnd):
    top = p["max"]
    xs = rnd.sample(range(1, top), min(6, top - 1))
    rows = "".join(f'<span class="pair">{box(34)}<b>{n(x)}</b>{box(34)}</span>' for x in xs)
    return [task("اكتب العدد الأقل بواحد (يمينًا) والأكثر بواحد (يسارًا)", f'<div class="pairs">{rows}</div>')], \
           ["أقل·العدد·أكثر: " + "، ".join(f"{n(x - 1)}·{n(x)}·{n(x + 1)}" for x in xs)]


def _skip(p, rnd):
    tasks, ans = [], []
    for step in p["steps"]:
        seq = list(range(step, step * 10 + 1, step))
        blanks = set(rnd.sample(seq[2:], 4))
        cells = "".join(f'<span class="cellnum">{"" if x in blanks else n(x)}</span>' for x in seq)
        tasks.append(task(f"العدّ القفزي {n(step)} {n(step)}: أكمل", f'<div class="strip">{cells}</div>'))
        ans.append(f"قفز {n(step)}: " + "، ".join(n(x) for x in sorted(blanks)))
    return tasks, ans


def _halves(p, rnd):
    shapes_row = "".join(
        f'<svg width="70" height="70" viewBox="0 0 70 70">{inner}<line x1="35" y1="4" x2="35" y2="66" stroke="{INK}" stroke-dasharray="4 3"/></svg>'
        for inner in (f'<circle cx="35" cy="35" r="30" fill="none" stroke="{INK}" stroke-width="2"/>',
                      f'<rect x="5" y="5" width="60" height="60" fill="none" stroke="{INK}" stroke-width="2"/>',
                      f'<rect x="5" y="18" width="60" height="34" fill="none" stroke="{INK}" stroke-width="2"/>'))
    evens = rnd.sample([2, 4, 6, 8, 10], 4)
    rows = "".join(f'<div class="row">{group(x, "circle", 20)}<span class="sp"></span>لكلٍّ {box(34)}</div>' for x in evens)
    return [task("لوِّن نصف كل شكل", f'<div class="row">{shapes_row}</div>'),
            task("اقسم الأشياء بالتساوي بين طفلين: كم يأخذ كل واحد؟", rows)], \
           ["القسمة: " + "، ".join(f"{n(x)}←{n(x // 2)}" for x in evens)]


def _pattern(p, rnd):
    unit = p["unit"]
    pool = ["circle", "square", "triangle", "star", "diamond"]
    tasks, ans = [], []
    for _ in range(4):
        letters = sorted(set(unit))
        ks = rnd.sample(pool, len(letters))
        m = dict(zip(letters, ks))
        u = unit if rnd.random() < .6 or unit == "AB" else unit[0] + unit[-1] * 2 if unit == "AAB" else unit
        seq = [m[c] for c in (u * 4)[: len(u) * 3 + 1]]
        nxt = [m[c] for c in (u * 5)[len(seq): len(seq) + 2]]
        tasks.append('<div class="row">' + "".join(shape(k, 28, fill=CREAM) for k in seq)
                     + "".join(f'<span class="slot"></span>' for _ in nxt) + "</div>")
        ans.append(" ثم ".join(SHAPE_AR[k] for k in nxt))
    return [task("أكمل النمط: ارسم الشكلين التاليين", "".join(tasks))], ["الأنماط: " + " | ".join(ans)]


def _shapes(p, rnd):
    kinds = p["shapes"]
    rows = "".join(f'<div class="row">{shape(k, 64)}<span class="lbl">{SHAPE_AR[k]}</span>'
                   + (f'<span class="sp"></span>عدد الأضلاع {box(34)}' if k in SIDES else "") + "</div>" for k in kinds)
    mix = [rnd.choice(kinds + ["star", "diamond"] if all(k in SIDES for k in kinds) else kinds) for _ in range(14)]
    target = kinds[0]
    if target not in mix:
        mix[0] = target
    hunt = "".join(shape(k, 30) for k in mix)
    ans = [f"عدد «{SHAPE_AR[target]}» في الصف: {n(mix.count(target))}"]
    if all(k in SIDES for k in kinds):
        ans.append("الأضلاع: " + "، ".join(f"{SHAPE_AR[k]} {n(SIDES[k])}" for k in kinds))
    return [task("سمِّ كل شكل" + (" وعُدَّ أضلاعه" if all(k in SIDES for k in kinds) else ""), rows),
            task(f"لوِّن كل «{SHAPE_AR[target]}» تجده", f'<div class="row wrap">{hunt}</div>')], ans


def _sort(p, rnd):
    items = [(rnd.choice(["circle", "square"]), rnd.choice([18, 34])) for _ in range(14)]
    row = "".join(shape(k, s) for k, s in items)
    big = sum(1 for _, s in items if s == 34)
    circ = sum(1 for k, _ in items if k == "circle")
    return [task("لوِّن الأشكال الكبيرة بلون، والصغيرة بلون آخر", f'<div class="row wrap">{row}</div>'),
            task("كم دائرة؟ وكم مربعًا؟", f'<div class="row">دوائر {box()} <span class="sp"></span> مربعات {box()}</div>')], \
           [f"الكبيرة {n(big)} والصغيرة {n(len(items) - big)}", f"الدوائر {n(circ)} والمربعات {n(len(items) - circ)}"]


def _positions(p, rnd):
    words = ["فوق", "تحت", "بجانب", "داخل"]
    rows = "".join(f'<div class="cellbox"><svg width="120" height="110" viewBox="0 0 120 110">'
                   f'<rect x="35" y="40" width="50" height="40" fill="none" stroke="{INK}" stroke-width="2"/></svg>'
                   f'<span>ارسم كرة <b>{w}</b> الصندوق</span></div>' for w in words)
    return [task("ارسم الكرة في المكان المطلوب", f'<div class="row wrap">{rows}</div>')], ["يُصحَّح بالنظر: " + "، ".join(words)]


def _measure(p, rnd):
    if p["attr"] == "length":
        pairs = [(rnd.randint(40, 110), rnd.randint(120, 220)) for _ in range(4)]
        rows, key = "", []
        for a, b in pairs:
            first, second = (a, b) if rnd.random() < .5 else (b, a)
            rows += (f'<div class="bars"><svg width="240" height="16"><rect width="{first}" height="12" y="2" fill="{CREAM}" stroke="{INK}"/></svg>'
                     f'<svg width="240" height="16"><rect width="{second}" height="12" y="2" fill="{CREAM}" stroke="{INK}"/></svg></div>')
            key.append("الأعلى" if first > second else "الأسفل")
        return [task("لوِّن الشريط الأطول في كل زوج", rows)], ["الأطول: " + "، ".join(key)]
    rows, key = "", []
    for _ in range(4):
        left_heavy = rnd.random() < .5
        y1, y2 = (62, 38) if left_heavy else (38, 62)
        rows += (f'<svg width="170" height="90" viewBox="0 0 170 90"><line x1="20" y1="{y1}" x2="150" y2="{y2}" stroke="{INK}" stroke-width="3"/>'
                 f'<polygon points="85,52 72,84 98,84" fill="{GOLD}" stroke="{INK}"/>'
                 f'<rect x="12" y="{y1 - 26}" width="24" height="24" fill="{CREAM}" stroke="{INK}"/>'
                 f'<circle cx="146" cy="{y2 - 14}" r="12" fill="{CREAM}" stroke="{INK}"/></svg>')
        key.append("المربع" if left_heavy else "الدائرة")
    return [task("الميزان: لوِّن الشيء الأثقل (الكفّة النازلة)", f'<div class="row wrap">{rows}</div>')], ["الأثقل: " + "، ".join(key)]


def _ordinal(p, rnd):
    asks = [("الأول", 0), ("الثالث", 2), ("الأخير", 4), ("الثاني", 1)]
    rows = "".join(f'<div class="row"><span class="lbl">لوِّن {w}</span><span class="grp">→ ' + "".join(shape(k, 30) for _ in range(5)) + "</span></div>"
                   for (w, _), k in zip(asks, ["circle", "square", "triangle", "star"]))
    return [task("لوِّن الشكل المطلوب في كل صف (الترتيب يبدأ من اليمين)", rows)], ["يُصحَّح بالنظر: الأول من اليمين، ثم الثاني، ثم الثالث، والأخير أقصى اليسار"]


def _time(p, rnd):
    blanks = set(rnd.sample(range(1, 7), 3))
    cells = "".join(f'<span class="cellnum wide">{"" if i in blanks else DAYS[i]}</span>' for i in range(7))
    tasks = [task("أيام الأسبوع: أكمل اليوم الناقص", f'<div class="strip">{cells}</div>')]
    ans = ["الأيام: " + "، ".join(DAYS[i] for i in sorted(blanks))]
    hours = rnd.sample(range(1, 13), 4)
    import math
    clocks = ""
    for h in hours:
        ang = math.radians(h * 30 - 90)
        clocks += (f'<span class="clock"><svg width="92" height="92" viewBox="0 0 92 92"><circle cx="46" cy="46" r="42" fill="none" stroke="{INK}" stroke-width="2"/>'
                   + "".join(f'<circle cx="{46 + 36 * math.cos(math.radians(i * 30 - 90)):.1f}" cy="{46 + 36 * math.sin(math.radians(i * 30 - 90)):.1f}" r="2" fill="{INK}"/>' for i in range(12))
                   + f'<line x1="46" y1="46" x2="46" y2="14" stroke="{INK}" stroke-width="2"/>'
                   f'<line x1="46" y1="46" x2="{46 + 22 * math.cos(ang):.1f}" y2="{46 + 22 * math.sin(ang):.1f}" stroke="{CORAL}" stroke-width="4" stroke-linecap="round"/></svg>{box(40)}</span>')
    tasks.append(task("كم الساعة؟ (العقرب القصير يدلّ على الساعة)", f'<div class="row wrap">{clocks}</div>'))
    ans.append("الساعات: " + "، ".join(n(h) for h in hours))
    return tasks, ans


def _data(p, rnd):
    top = p["max"]
    kinds = ["circle", "star", "triangle"]
    counts = rnd.sample(range(1, top + 1), 3)
    rows = "".join(f'<div class="row">{shape(k, 26)}<span class="sp"></span>{group(c, k, 20)}<span class="sp"></span>{box()}</div>'
                   for k, c in zip(kinds, counts))
    most = SHAPE_AR[kinds[counts.index(max(counts))]]
    least = SHAPE_AR[kinds[counts.index(min(counts))]]
    return [task("عُدَّ كل نوع واكتب عدده، ثم لوِّن الصف الأكثر", rows),
            task("أيّها الأكثر؟ وأيّها الأقل؟", f'<div class="row">الأكثر: <span class="wline short"></span> الأقل: <span class="wline short"></span></div>')], \
           ["الأعداد: " + "، ".join(n(c) for c in counts), f"الأكثر {most} والأقل {least}"]


# ------------------------------------------------------------ العربية والإنجليزية
def _strokes(p, rnd):
    def row(d: str) -> str:
        return (f'<svg width="640" height="70" viewBox="0 0 640 70">'
                + "".join(f'<g transform="translate({20 + i * 76},5)">{d}</g>' for i in range(8)) + "</svg>")
    dash = f'fill="none" stroke="{SOFT}" stroke-width="3" stroke-dasharray="4 5" stroke-linecap="round"'
    return [task("تتبَّع الخطوط من أعلى إلى أسفل", row(f'<line x1="25" y1="2" x2="25" y2="58" {dash}/>')),
            task("تتبَّع الخطوط من اليمين إلى اليسار", row(f'<line x1="50" y1="30" x2="2" y2="30" {dash}/>')),
            task("تتبَّع الدائرة كاملة", row(f'<circle cx="26" cy="30" r="24" {dash}/>')),
            task("تتبَّع الخط المائل", row(f'<line x1="48" y1="4" x2="4" y2="56" {dash}/>'))], ["تتبّع حر: يُصحَّح بالنظر"]


def _strip(word: str) -> str:
    return "".join(c for c in word if not ("ً" <= c <= "ْ" or c == "ٰ"))


def letter_trace_box(ch: str, size: int = 124, *, model: bool = False, arrows: bool = True) -> str:
    """مربع تتبّع متّجهي للحرف العربي المنفرد بنقطة بداية ورقم جرّة وأسهم اتجاه (بدون اعتماد على خط النظام)."""
    data = letter_strokes_data()
    spec = data.get("letters", {}).get(ch)
    if not spec:
        return trace(ch, 96, 110, solid=model)

    meta = data.get("meta", {})
    c = int(meta.get("canvas", 600))
    by = float(meta.get("baseline_y", 360))
    ay = float(meta.get("ascender_y", 190))
    dy = float(meta.get("descender_y", 485))

    bg = CREAM if model else "#FFFFFF"
    border = "#DFD2B8" if model else "#CBDAD6"
    glyph_fill = "#B8D6CE" if model else "#E4F0EC"
    glyph_op = "0.78" if model else "0.70"
    glyph_stroke = "none" if model else f'stroke="{SOFT}" stroke-width="4" stroke-dasharray="10 10"'

    # Tight viewBox around the inked glyph span (x: 60..540, y: 20..530) so letters
    # appear ~25% larger and easier for 4–6 year old hands to trace on A4 paper.
    vx, vy, vw, vh = 60, 20, 480, 510
    parts = [
        f'<svg class="trace ltrace{" ltrace-model" if model else ""}" width="{size}" height="{int(size * vh / vw)}" '
        f'viewBox="{vx} {vy} {vw} {vh}" data-letter="{e(ch)}" role="img" aria-label="{e(spec["name"])}">',
        f'<rect x="{vx + 6}" y="{vy + 6}" width="{vw - 12}" height="{vh - 12}" rx="30" fill="{bg}" stroke="{border}" stroke-width="5"/>',
        f'<line x1="{vx + 22}" y1="{ay:.0f}" x2="{vx + vw - 22}" y2="{ay:.0f}" stroke="{INK}" stroke-opacity="0.16" stroke-width="3" stroke-dasharray="12 12"/>',
        f'<line x1="{vx + 22}" y1="{by:.0f}" x2="{vx + vw - 22}" y2="{by:.0f}" stroke="{CORAL}" stroke-opacity="0.72" stroke-width="5"/>',
        f'<line x1="{vx + 22}" y1="{dy:.0f}" x2="{vx + vw - 22}" y2="{dy:.0f}" stroke="{INK}" stroke-opacity="0.16" stroke-width="3" stroke-dasharray="12 12"/>',
        f'<path data-role="glyph" d="{spec["glyph_d"]}" fill="{glyph_fill}" fill-opacity="{glyph_op}" {glyph_stroke}/>',
    ]

    # Dashed centerlines and directional arrows
    for st in spec["strokes"]:
        col = INK if st["num"] == 1 else "#1F5D7A"
        sw = "8" if model else "6"
        op = "0.95" if (model or arrows) else "0.55"
        parts.append(
            f'<path data-role="stroke" d="{st["d"]}" fill="none" stroke="{col}" stroke-opacity="{op}" '
            f'stroke-width="{sw}" stroke-linecap="round" stroke-linejoin="round" stroke-dasharray="18 14"/>'
        )
        if model or arrows:
            for a in st["arrows"]:
                parts.append(
                    f'<g data-role="arrow" transform="translate({a["x"]:.1f},{a["y"]:.1f}) rotate({a["deg"]})">'
                    f'<polygon points="22,0 -13,-14 -6,0 -13,14" fill="{col}" fill-opacity="{op}"/></g>'
                )

    # Dots (and numbered dot step badge on the guided model)
    dots = spec.get("dots") or []
    if dots:
        for d in dots:
            dr = max(13.0, float(d["r"]) * 0.72)
            parts.append(
                f'<circle data-role="dot-guide" cx="{d["cx"]:.1f}" cy="{d["cy"]:.1f}" r="{dr:.1f}" '
                f'fill="none" stroke="{INK}" stroke-width="5" stroke-dasharray="8 7"/>'
                f'<circle cx="{d["cx"]:.1f}" cy="{d["cy"]:.1f}" r="7" fill="#E07A5F"/>'
            )
        if model and spec.get("dot_step_num"):
            d0 = dots[0]
            bx = min(c - 34.0, float(d0["cx"]) + 38.0)
            by_d = max(34.0, float(d0["cy"]) - 28.0)
            parts.append(
                f'<circle data-role="step-badge" cx="{bx:.1f}" cy="{by_d:.1f}" r="22" fill="{GOLD}" stroke="#094A40" stroke-width="4"/>'
                f'<text x="{bx:.1f}" y="{by_d + 11:.1f}" text-anchor="middle" font-size="31" font-weight="800" fill="#094A40">{n(spec["dot_step_num"])}</text>'
            )

    # Numbered start dots
    for st in spec["strokes"]:
        sx, sy = float(st["start"]["x"]), float(st["start"]["y"])
        fill_c = "#E07A5F" if st["num"] == 1 else "#D9822B"
        if model:
            parts.append(
                f'<circle data-role="start-dot" cx="{sx:.1f}" cy="{sy:.1f}" r="22" fill="{fill_c}" stroke="{CREAM}" stroke-width="5"/>'
                f'<text x="{sx:.1f}" y="{sy + 11:.1f}" text-anchor="middle" font-size="30" font-weight="800" fill="#FFFFFF">{n(st["num"])}</text>'
            )
        else:
            parts.append(
                f'<circle data-role="start-dot" cx="{sx:.1f}" cy="{sy:.1f}" r="14" fill="{fill_c}" fill-opacity="0.88" stroke="#FFFFFF" stroke-width="3"/>'
            )

    parts.append("</svg>")
    return "".join(parts)


def _letter_trace(p, rnd):
    ch, words = p["letter"], p["words"]
    pool = [c for c in "ابتجدرسكلمنهوي" if c != ch and not (ch == "أ" and c == "ا")]
    grid = [rnd.choice(pool) for _ in range(24)]
    for i in rnd.sample(range(24), rnd.randint(5, 8)):
        grid[i] = ch
    cells = "".join(f'<span class="cellnum big">{c}</span>' for c in grid)
    wl = " ".join(f'<span class="word">{e(w)}</span>' for w in words)

    spec = letter_strokes_data().get("letters", {}).get(ch)
    if spec:
        boxes = (
            letter_trace_box(ch, 132, model=True, arrows=True)
            + letter_trace_box(ch, 122, model=False, arrows=True)
            + letter_trace_box(ch, 122, model=False, arrows=True)
            + letter_trace_box(ch, 122, model=False, arrows=False)
            + letter_trace_box(ch, 122, model=False, arrows=False)
        )
        guide = f'<p class="lguide"><b>اتجاه الكتابة ({e(spec["summary_badge"])}):</b> {e(spec["table_line_ar"])}</p>'
        trace_block = f'<div class="ltrace-row">{boxes}</div>{guide}' + lines(1)
    else:
        trace_block = trace(ch, 96, 110, solid=True) + "".join(trace(ch, 96, 110) for _ in range(4)) + lines(1)

    return [task("تتبَّع الحرف ثم اكتبه", trace_block),
            task("ضع دائرة حول الحرف كلما وجدته", f'<div class="grid8">{cells}</div>'),
            task("ضع دائرة حول الحرف في أول كل كلمة، وانطق صوته", f'<div class="row words">{wl}</div>')], \
           [f"الحرف في الشبكة: {n(grid.count(ch))} مرات", f"الحرف في أول الكلمات: {n(len(words))}"]


def _read_write(p, rnd):
    words, sents = p["words"], p.get("sentences", [])
    wl = " ".join(f'<span class="word">{e(w)}</span>' for w in words)
    # التتبّع لرسم الحروف: بلا حركات (منقّطها يتراكب ويشوّش)، والكلمة المشكولة فوقها للقراءة.
    tr = "".join(trace(_strip(w), 44, max(120, 34 * len(_strip(w)) + 30)) for w in words[:4])
    tasks = [task("اقرأ الكلمات بصوتك وأشر بإصبعك من اليمين", f'<div class="row words">{wl}</div>'),
             task("تتبَّع ثم انسخ", f'<div class="row wrap">{tr}</div>' + lines(2))]
    if sents:
        tasks.append(task("اقرأ الجملة ثم انسخها", "".join(f'<p class="sent">{e(s)}</p>' for s in sents) + lines(2)))
    return tasks, ["قراءة ونسخ: يُصحَّحان بمطابقة الكلمة المكتوبة أعلاه"]


def _en_letter(p, rnd):
    L, words = p["letter"], p["words"]
    pool = [c for c in "abcdefghijklmnopqrstuvwxyz" if c != L.lower()]
    grid = [rnd.choice(pool) for _ in range(24)]
    for i in rnd.sample(range(24), rnd.randint(5, 8)):
        grid[i] = L.lower() if rnd.random() < .6 else L
    cells = "".join(f'<span class="cellnum big en">{c}</span>' for c in grid)
    hits = sum(1 for c in grid if c.lower() == L.lower())
    wl = " ".join(f'<span class="word en">{e(w)}</span>' for w in words)
    return [task(f"تتبَّع الحرف {L} {L.lower()} ثم اكتبه", '<div dir="ltr">' + trace(L, 84, 96, solid=True) + "".join(trace(L, 84, 96) for _ in range(3))
                 + trace(L.lower(), 84, 96, solid=True) + "".join(trace(L.lower(), 84, 96) for _ in range(3)) + "</div>" + lines(1)),
            task(f"ضع دائرة حول الحرف {L} {L.lower()}", f'<div class="grid8" dir="ltr">{cells}</div>'),
            task("اقرأ مع والدك وضع خطًّا تحت الحرف", f'<div class="row words" dir="ltr">{wl}</div>')], \
           [f"الحرف في الشبكة: {n(hits)} مرات"]


def _habit_chart(p, rnd):
    """جدول متابعة عادة الأسبوع: سبعة أيام، نجمتان لكل يوم (تكفيان عادةً تُفعل مرتين)."""
    cells = "".join(f'<span class="hday"><b>{d}</b>{shape("star", 34)}{shape("star", 34)}</span>' for d in DAYS)
    return [task("لوِّن نجمة كل مرة تفعل فيها العادة",
                 f'<div class="hweek">{cells}</div>'),
            task("في آخر الأسبوع: عُدَّ نجومك الملوَّنة واكتب عددها", f'<div class="row">{box(60)}</div>')], \
           ["جدول متابعة يملؤه الطفل: لا مفتاح له"]


GENERATORS = {
    "numeral": _numeral, "count_match": _count_match, "match_sets": _match_sets, "compare_sets": _compare_sets,
    "compare_nums": _compare_nums, "sequence": _sequence, "bonds": _bonds, "add": _add, "sub": _sub,
    "addsub": _addsub, "missing": _missing, "doubles": _doubles, "teen": _teen, "one_more_less": _one_more_less,
    "skip": _skip, "halves": _halves, "pattern": _pattern, "shapes": _shapes, "sort": _sort,
    "positions": _positions, "measure": _measure, "ordinal": _ordinal, "time": _time, "data": _data,
    "strokes": _strokes, "letter_trace": _letter_trace, "read_write": _read_write, "en_letter": _en_letter,
    "habit_chart": _habit_chart,
}

# A4 on paper; on a phone screen the sheet narrows to the viewport (it was cut off at
# 186mm in the first device run) — the parent previews there, then prints.
CSS = """
@font-face{font-family:Cairo;font-weight:400;src:url(/ui/assets/fonts/cairo-regular.woff2) format("woff2")}
@font-face{font-family:Cairo;font-weight:800;src:url(/ui/assets/fonts/cairo-extrabold.woff2) format("woff2")}
@page{size:A4;margin:12mm}
*{box-sizing:border-box}body{margin:0;font-family:Cairo,sans-serif;color:#094A40;background:#fff}
.sheet{width:186mm;max-width:100%;min-height:270mm;margin:0 auto;padding:4mm 2mm;page-break-after:always;display:flex;flex-direction:column}
.sh-head{display:flex;justify-content:space-between;font-size:11px;color:#0F6B5C;border-bottom:2px solid #F7C548;padding-bottom:4px}
h2{font-size:22px;margin:8px 0 2px}.who{font-size:12px;display:flex;gap:18px;margin-bottom:6px}
.who span{flex:1;border-bottom:1px dotted #9DB8B2;padding-bottom:2px}
.task{border:1.5px solid #9DB8B2;border-radius:10px;padding:6px 10px 8px;margin:5px 0;break-inside:avoid}
.task h3{font-size:14px;margin:0 0 4px;color:#0F6B5C}
.row{display:flex;align-items:center;gap:8px;margin:5px 0;flex-wrap:nowrap}.row.wrap,.pairs{flex-wrap:wrap}
.row.two{justify-content:space-around}.cell{border:1px dashed #9DB8B2;border-radius:8px;padding:4px 8px;min-width:40%}
.grp{display:inline-flex;gap:3px;flex-wrap:wrap;max-width:300px}.sp{flex:1}.sp.dotl{border-bottom:1px dotted #9DB8B2;height:1px}
.box{display:inline-block;height:38px;border:2px solid #0F6B5C;border-radius:6px;vertical-align:middle;margin:0 4px}
.pairs{display:flex;gap:10px 22px}.pair{display:inline-flex;align-items:center;gap:4px;font-size:22px;font-weight:800}
.op{font-size:22px}.num{font-size:24px;margin:0 8px}.x{position:relative;opacity:.45}
.x:after{content:"";position:absolute;inset:0;background:linear-gradient(to top left,transparent 46%,#094A40 46%,#094A40 54%,transparent 54%)}
.strip,.grid10,.grid8{display:grid;gap:3px}.strip{grid-template-columns:repeat(10,1fr)}.grid10{grid-template-columns:repeat(10,1fr)}
.grid8{grid-template-columns:repeat(8,1fr)}
.cellnum{border:1.5px solid #9DB8B2;border-radius:6px;min-height:30px;display:flex;align-items:center;justify-content:center;font-weight:800;font-size:16px}
.cellnum.big{font-size:26px;min-height:42px}.cellnum.wide{font-size:13px}.strip:has(.wide){grid-template-columns:repeat(7,1fr)}
.wline{border-bottom:1.5px solid #F4A492;height:34px;margin:2px 0}.wline.short{display:inline-block;width:110px;height:22px;margin:0 8px}
.ltrace-row{display:flex;align-items:center;justify-content:space-between;gap:6px;flex-wrap:wrap;margin:4px 0}
.ltrace{display:block;flex:0 0 auto}
.lguide{font-size:11.5px;line-height:1.55;color:#094A40;background:#FBF1DE;border-right:3px solid #E07A5F;border-radius:6px;padding:4px 8px;margin:6px 0 4px}
.slot{width:28px;height:28px;border:2px dashed #F4A492;border-radius:6px;display:inline-block;margin:0 2px}
.lbl{font-weight:800;min-width:74px}.word{font-size:30px;font-weight:800;margin:0 12px}.sent{font-size:26px;font-weight:800;margin:4px 0}
.en{font-family:Cairo,Arial,sans-serif}.cellbox{display:inline-flex;flex-direction:column;align-items:center;font-size:13px;margin:0 6px}
.clock{display:inline-flex;flex-direction:column;align-items:center;gap:3px;margin:0 8px}.bars{margin:6px 0;display:flex;flex-direction:column;gap:3px}
.hweek{display:grid;grid-template-columns:repeat(7,1fr);gap:4px}
.hday{border:1.5px solid #9DB8B2;border-radius:8px;display:flex;flex-direction:column;align-items:center;gap:4px;padding:6px 2px;font-size:13px}
.key{margin-top:auto;border-top:1px dashed #9DB8B2;padding-top:4px;font-size:10px;color:#5b7f78}
.foot{font-size:10px;color:#5b7f78;display:flex;justify-content:space-between;margin-top:3px}
@media screen{body{background:#eef3f1}.sheet{background:#fff;margin:10px auto;box-shadow:0 1px 6px #0002;min-height:0;padding:4mm 3mm}
.row{flex-wrap:wrap}.task svg{max-width:100%;height:auto}.grp{max-width:100%}.pair{font-size:19px}.word{font-size:26px;margin:0 8px}}
@media print{.sheet{max-width:none}}
"""


def build(sheet: dict) -> dict:
    gen = GENERATORS[sheet["type"]]
    params = dict(sheet.get("params") or {})
    rnd = random.Random(f'{sheet["id"]}|{params.pop("seed", 0)}')
    tasks, answers = gen(params, rnd)
    return {"id": sheet["id"], "title": sheet["title"], "tasks": tasks, "answers": answers}


_H3 = re.compile(r"<h3>(.*?)</h3>")
STEP_LEAD = "أعطوا طفلكم ورقة العمل «{title}» واقرؤوا له مهامها واحدةً واحدة: "
STEP_LEADS = {"habit_chart": "علّقوا «{title}» من أوراق الأسبوع حيث يراه طفلكم، واشرحوا له مهمتيه: "}


def task_titles(sheet: dict) -> list[str]:
    """عناوين مهام الورقة كما تُطبع حرفيًا، بلا تكرار."""
    out: list[str] = []
    for t in _H3.findall("".join(build(sheet)["tasks"])):
        t = html.unescape(t)
        if t not in out:
            out.append(t)
    return out


def step(sheet: dict) -> str:
    """تعليمة الوالد لورقة العمل. تُشتق من عناوين مهام الورقة نفسها، فلا تطلب ما ليس فيها."""
    titles = task_titles(sheet)
    if not titles:
        raise ValueError(f"sheet {sheet.get('id')} has no task titles")
    return STEP_LEADS.get(sheet["type"], STEP_LEAD).format(title=sheet["title"]) + "؛ ".join(titles) + "."


def section(sheet: dict, label: str = "") -> str:
    b = build(sheet)
    return (f'<section class="sheet" id="{e(b["id"])}"><header class="sh-head"><span>روضة البيت · المربّي</span><span>{e(label)}</span></header>'
            f'<h2>{e(b["title"])}</h2><div class="who"><span>الاسم:</span><span>التاريخ:</span></div>'
            + "".join(b["tasks"])
            + f'<div class="key">للوالد — {e(" · ".join(b["answers"]))}</div>'
            f'<div class="foot"><span>مجاني بالكامل لوجه الله، بلا إعلانات ولا اشتراكات</span><span>{e(b["id"])}</span></div></section>')


def page(sheets: list[dict], title: str = "أوراق عمل روضة البيت", label: str = "", font_base: str = "") -> str:
    css = CSS.replace("/ui/assets/fonts/", font_base) if font_base else CSS
    return (f'<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><title>{e(title)}</title>'
            f'<meta name="viewport" content="width=device-width,initial-scale=1"><style>{css}</style></head><body>'
            + "".join(section(s, label) for s in sheets) + "</body></html>")
