#!/usr/bin/env python3
"""يركّب ملفات «روضة البيت» النهائية: هيكل حتمي + قوالب حتمية + مسودات مدقَّقة.

usage: assemble.py [--out DIR]
يكتب: OUT/program.json و OUT/kgL-wNN.json — ولا يكتب أسبوعًا لم تجتز مسودته المدقّق والمراجعة.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os

import gen_weeks
import paths
import program
import scope
from gen_weeks import arnum

kg_sheets = paths.load_sheets()
ALLOW_UNREVIEWED = os.environ.get("KG_ALLOW_UNREVIEWED") == "1"  # للمعاينة فقط
REVIEWED = str(paths.REVIEWED)  # مسودات مرّت بمراجعة النموذج الثاني (تتقدّم على drafts)

FREE_PLAY = [
    "نزهة قصيرة في الخارج: مشي وجري ولعب بالكرة.",
    "لعب حر بالمكعبات أو العجين بلا توجيه.",
    "زيارة قريب أو جار مع طفلكم.",
    "طبخ بسيط مع أحد الوالدين: غسل الخضار وترتيب الطبق.",
    "لعب بالماء أو الرمل في مكان آمن.",
    "رسم حر بالألوان التي يختارها.",
    "ترتيب ركن من البيت معًا ثم لعبة يختارها هو.",
    "حكاية يؤلّفها طفلكم وتكتبونها له.",
    "لعبة حركية: الاختباء أو سباق الحواجز.",
    "العناية بنبتة أو إطعام طائر.",
    "صنع شيء من علب فارغة.",
    "جلسة كتب: يقلّب كتبه ويحكي من الصور.",
]
QURAN_TITLES = {"listen_repeat": "استماع وترديد", "join_recite": "وصل الجديد بما قبله", "tasmee": "تسميع الأسبوع",
                "review_game": "مراجعة المحفوظ", "tasmee_all": "تسميع الوحدة"}
STRAND_TITLES = {"quran": "القرآن", "faith": "الإيمان والأدب", "habit": "عادة الأسبوع", "arabic": "العربية",
                 "math": "الحساب", "science": "العلوم والعالم من حولنا", "english": "الإنجليزية",
                 "art": "الفن والحركة", "assessment": "تقييم الأسبوع", "free_play": "لعب حر"}


def sha(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def ayat_phrase(a: int, b: int) -> str:
    if a == b:
        return f"الآية {arnum(a)}"
    if b == a + 1:
        return f"الآيتين {arnum(a)} و{arnum(b)}"
    return f"الآيات من {arnum(a)} إلى {arnum(b)}"


def unit_pos(week: dict) -> int:
    """موضع الأسبوع داخل وحدته: ١–٥ تعليم، ٦ مراجعة."""
    return (week["week"] - 1) % 6 + 1


def names(surahs: list[int]) -> str:
    return " و".join(scope.SURAH_NAMES[s] for s in surahs)


def quran_segment(week: dict, day: dict) -> dict:
    q, level = week["quran"], week["level"]
    new, mode = q["new"], day["mode"]
    seg = {"strand": "quran", "mode": mode, "title": QURAN_TITLES[mode], "minutes": gen_weeks.MINUTES[level]["quran"],
           "ref": None, "review": [{"surah": s, "name": scope.SURAH_NAMES[s]} for s in day["review"]], "steps": []}
    rev = f"مراجعة: يقرأ طفلكم من حفظه سورة {names(day['review'])}، وأنتم تتابعون في المصحف." if day["review"] else ""
    if new:
        seg["ref"] = {"surah": new["surah"], "name": new["name"], "from": new["from"], "to": new["to"]}
        part = ayat_phrase(new["from"], new["to"])
        if mode == "listen_repeat":
            seg["steps"] = [
                f"افتحوا سورة {new['name']} في مصحف التطبيق، واستمعوا مع طفلكم إلى {part} بصوت القارئ ثلاث مرات.",
                "يردّد طفلكم بعد القارئ آيةً آية، ثم يحاول وحده وأنتم تتابعون في المصحف.",
                ["إن أخطأ فلا تصحّحوا من حفظكم: أعيدوا تشغيل الآية ليسمع النطق الصحيح من القارئ.",
                 "أضيفوا ما حفظه أمس من السورة نفسها، ويقرؤه متصلًا بما حفظه اليوم.",
                 "اطلبوا منه أن يقرأ مقطع الأسبوع كله مرة واحدة من حفظه بلا مساعدة."][day["day"] - 1],
            ]
        elif mode == "join_recite":
            seg["ref"] = {"surah": new["surah"], "name": new["name"], "from": 1, "to": new["to"]}
            seg["steps"] = [
                f"استمعوا مرة واحدة إلى سورة {new['name']} من أولها إلى الآية {arnum(new['to'])} بصوت القارئ.",
                "يقرأ طفلكم المقطع كله متصلًا من حفظه، وأنتم تتابعون في المصحف.",
                "حيث يتوقف أعيدوا تشغيل الآية نفسها، ثم يعيد من الآية التي قبلها.",
            ]
            if level == 2 and unit_pos(week) == 4:  # تمرين المخرج Q3 في أسبوع بنده
                seg["steps"].append("افتحوا السورة في مصحف التطبيق، واطلبوا من طفلكم أن يشير إلى كلمة يستطيع قراءتها.")
        else:  # tasmee
            seg["ref"] = {"surah": new["surah"], "name": new["name"], "from": 1, "to": new["to"]}
            seg["steps"] = [
                f"افتحوا «تسميع مع الوالد» في التطبيق واختاروا سورة {new['name']}.",
                f"يقرأ طفلكم من حفظه من أول السورة إلى الآية {arnum(new['to'])}، والمسوا الكلمة التي يتعثّر عندها واختاروا نوع التعثّر.",
                ("أتمّ طفلكم السورة: علّموا عليها في «حفظ القرآن»، وأسمعوه إياها كاملة بصوت القارئ."
                 if new["completes_surah"] else "احفظوا الخلاصة، وأعيدوا غدًا تشغيل الآيات التي تعثّر فيها."),
            ]
    elif mode == "review_game":
        seg["steps"] = [
            f"اختاروا من محفوظ طفلكم سورة {names(day['review'])}." if day["review"] else "لا محفوظ سابقًا بعد: أعيدوا مقطع الأسبوع الماضي.",
            "لعبة «أكمل الآية»: شغّلوا أول الآية بصوت القارئ ثم أوقفوه، ويكمل طفلكم من حفظه.",
            "ثم يقرأ السورة كاملة من حفظه وأنتم تتابعون في المصحف.",
        ]
        rev = ""
    else:  # tasmee_all
        known = week["quran"]["known"]
        seg["review"] = [{"surah": s, "name": scope.SURAH_NAMES[s]} for s in known]
        seg["steps"] = [
            "افتحوا «تسميع مع الوالد» وسمّعوا لطفلكم كل ما حفظه حتى الآن، سورةً سورة.",
            "السورة التي يتعثّر فيها تعود إلى الاستماع بصوت القارئ في الأسبوع القادم.",
        ]
        rev = ""
    if rev:
        seg["steps"].append(rev)
    return seg


def story_segment(week: dict, story: dict, kind: str) -> dict:
    level = week["level"]
    base = {"strand": "faith", "kind": kind, "minutes": gen_weeks.MINUTES[level]["faith"],
            "story_id": story["id"], "story_title": story["title"], "value": story["category"]}
    if kind == "story":
        iv = story["islamicValue"]
        steps = [f"افتحوا قصة «{story['title']}» من رف الحكايات واقرؤوها على طفلكم.",
                 "اسألوه سؤالًا أو سؤالين مما يأتي، واتركوه يجيب بكلماته."]
        if week["story"].get("revisit"):
            steps.insert(0, "طفلكم يعرف هذه القصة: اطلبوا منه أن يحكي ما يذكره منها أولًا.")
        base.update({"title": f"قصة الأسبوع: {story['title']}", "steps": steps,
                     "questions": list(story["discussionQuestions"]),
                     "scripture": {"text": iv, "source": f"mobile/assets/data/stories.json#{story['id']}.islamicValue",
                                   "sha256": sha(iv)}})
    else:
        ch = story["actionChallenge"]
        base.update({"title": "تحدّي القصة", "steps": [
            f"ذكّروا طفلكم بقصة «{story['title']}»، واطلبوا منه أن يحكيها بكلماته.",
            "اقرؤوا عليه تحدّي القصة واتفقوا متى يفعله اليوم.",
            "في المساء اسألوه: هل فعلت التحدّي؟ وامدحوا المحاولة.",
        ], "challenge": {"text": ch, "source": f"mobile/assets/data/stories.json#{story['id']}.actionChallenge",
                         "sha256": sha(ch)}})
    return base


def glm_segment(seg: dict, strand: str, level: int) -> dict:
    out = {"strand": strand, "minutes": gen_weeks.MINUTES[level][strand], "title": seg["title"].strip(),
           "materials": [m.strip() for m in seg.get("materials", [])], "steps": [s.strip() for s in seg["steps"]],
           "say": seg["say"].strip()}
    if seg.get("tip"):
        out["tip"] = seg["tip"].strip()
    return out


def worksheets(week: dict) -> list[dict]:
    wid, a, out = week["id"], week["arabic"], []
    if a["stage"] == "pre_strokes":
        out.append({"id": f"{wid}-ar", "type": "strokes", "title": "خطوط ما قبل الكتابة", "params": {}})
    elif a["stage"] == "letter":
        out.append({"id": f"{wid}-ar", "type": "letter_trace", "title": f"حرف {a['name']}",
                    "params": {"letter": a["letter"], "words": gen_weeks.L1_WORDS[a["letter"]]}})
    elif a["stage"] == "reading":
        bank = gen_weeks.L2_READING[wid]
        out.append({"id": f"{wid}-ar", "type": "read_write", "title": a["title"],
                    "params": {"words": bank["words"][:8], "sentences": bank.get("sentences", [])[:2]}})
    m = week["math"]
    out.append({"id": f"{wid}-ma", "type": m["worksheet"]["type"], "title": m["title"],
                "params": dict(m["worksheet"]["params"], seed=week["level"] * 100 + week["week"])})
    e = week["english"]
    if e["mode"] == "letter":
        out.append({"id": f"{wid}-en", "type": "en_letter", "title": f"الحرف {e['letter']} {e['letter'].lower()}",
                    "params": {"letter": e["letter"], "words": e["words"]}})
    h = week["habit"]
    out.append({"id": f"{wid}-hb", "type": "habit_chart", "title": f"جدول العادة: {h['title']}",
                "params": {"habit": h["title"]}})
    return out


def sheet_links(week: dict) -> dict[tuple[int, str], str]:
    """أين تُربط كل ورقة: (اليوم، الخيط) ← معرّف الورقة. كل ورقة تُربط بفقرة واحدة."""
    wid, rot = week["id"], week["rotation"]
    links = {(2, "habit"): f"{wid}-hb", (3, "math"): f"{wid}-ma"}
    if week["arabic"]["stage"] != "pre_sounds":
        links[(3, "arabic")] = f"{wid}-ar"
    if week["english"]["mode"] == "letter":
        last = max(i for i, r in enumerate(rot) if r == "english")
        links[(last + 1, "english")] = f"{wid}-en"
    return links


def link_sheet(seg: dict, sheet: dict) -> None:
    """يربط الفقرة بورقتها ويضيف تعليمتها المشتقة من مهام الورقة نفسها (لا من النموذج)."""
    seg["worksheet"] = sheet["id"]
    seg["steps"] = seg["steps"] + [kg_sheets.step(sheet)]


def assessment(week: dict) -> list[dict]:
    wid, items = week["id"], []

    def add(strand: str, outcome: str, text: str) -> None:
        items.append({"id": f"{wid}-a{len(items) + 1}", "strand": strand, "outcome": outcome, "text": text})

    q, pos = week["quran"], unit_pos(week)
    new = q["new"]
    if new:
        add("quran", "Q1", f"يقرأ من حفظه سورة {new['name']} من أولها إلى الآية {arnum(new['to'])}.")
    if pos == 3:
        old = next((s for d in q["days"] for s in d["review"] if not new or s != new["surah"]), None)
        add("quran", "Q2", "يردّد الآية بعد القارئ كما سمعها"
            + (f"، ويقرأ من حفظه سورة {scope.SURAH_NAMES[old]} التي حفظها من قبل." if old else " دون أن يسبقه."))
    if week["level"] == 2 and pos == 4 and new:
        add("quran", "Q3", f"يشير في مصحف التطبيق إلى كلمة يستطيع قراءتها من سورة {new['name']}.")
    st, h, a = week["story"], week["habit"], week["arabic"]
    add("faith", "F2", f"يحكي قصة «{st['title']}» بكلماته.")
    if pos == 2:
        add("faith", "F1", "يذكر نعمة من نعم الله عليه ويقول «الحمد لله»، ويعرف أن الله خلقه ويراه.")
    add("habit", "F3", f"{h['title']}: " + ("يفعلها بتذكير." if h["phase"] == "intro" else "يفعلها بلا تذكير."))
    if pos == 1:
        add("arabic", "A7", f"يصغي إلى قصة «{st['title']}» حتى آخرها، ويجيب عن سؤال من أسئلتها بجملة.")
    if a["stage"] == "pre_sounds":
        add("arabic", "A2", "يذكر أول صوت في كلمة يسمعها.")
    elif a["stage"] == "pre_strokes":
        add("arabic", "P1", "يرسم خطًّا عموديًّا وخطًّا أفقيًّا ودائرة، ويمسك القلم بثلاث أصابع.")
    elif a["stage"] == "letter":
        add("arabic", "A1", f"يسمّي حرف {a['name']} حين يراه وينطق صوته «{a['sound']}».")
        add("arabic", "A2", f"يذكر كلمة تبدأ بصوت {a['name']}.")
        add("arabic", "A5", f"يرسم شكل حرف {a['name']} بإصبعه أو بالقلم.")
    else:
        add("arabic", "A3", f"يقرأ ست كلمات من كلمات الأسبوع ({a['title']}).")
        add("arabic", "A5" if week["unit"] < 6 else "A6", "يكتب أو ينسخ كلمتين من كلمات الأسبوع.")
        if gen_weeks.L2_READING[wid].get("sentences"):
            add("arabic", "A4", "يقرأ جملة من جمل الأسبوع ويفهم معناها.")
    m = week["math"]
    nums = m["worksheet"]["params"].get("nums")
    if m["worksheet"]["type"] == "numeral" and nums:
        for n in nums:
            add("math", "M2", f"يتعرّف الرقم {arnum(n)} ويعدّ {arnum(n)} من الأشياء." if n else "يعرف أن الصفر يعني «لا شيء» ويتعرّف رقمه.")
    else:
        add("math", program.MATH_OUTCOME[m["id"]], f"الحساب: {m['title']}.")
    if m["id"] in program.SUBITIZE:
        add("math", "M11", f"يقول عدد الأصابع التي ترفعونها (حتى {arnum(program.SUBITIZE[m['id']])}) بنظرة واحدة دون أن يعدّها.")
    e = week["english"]
    if e["mode"] == "letter":
        add("english", "E1", f"يسمّي الحرف {e['letter']} {e['letter'].lower()} ويذكر كلمة تبدأ به.")
    else:
        add("english", "E2", "يقول ثلاثًا من كلمات الأسبوع الإنجليزية ويعرف معناها.")
    add("science", "S1", f"يذكر شيئًا واحدًا تعلّمه عن: {week['science']['title']}.")
    art = week["art"]["title"]
    if art in program.ART_OUTCOME:
        add("art", program.ART_OUTCOME[art], f"الفن والحركة: {art}.")
    return items


def arabic_focus(week: dict) -> dict:
    """تركيز العربية كما يعرضه التطبيق: كلمات الأسبوع، ومعها جمل القراءة ونصّها في المستوى الثاني."""
    out = dict(week["arabic"], words=gen_weeks.week_words(week))
    bank = gen_weeks.L2_READING.get(week["id"]) if week["arabic"]["stage"] == "reading" else None
    if bank:
        if bank.get("sentences"):
            out["sentences"] = list(bank["sentences"])
        if bank.get("text"):
            out["text"] = bank["text"]
    return out


def load_draft(wid: str) -> tuple[dict | None, bool]:
    for folder, reviewed in ((REVIEWED, True), (gen_weeks.DRAFTS, False)):
        p = os.path.join(folder, wid + ".json")
        if os.path.exists(p):
            d = gen_weeks.load_json(p)
            return (d.get("draft") or d), reviewed
    return None, False


def build_teach(week: dict, stories: dict) -> dict | None:
    draft, reviewed = load_draft(week["id"])
    if draft is None or gen_weeks.validate(week, draft):
        return None
    if not reviewed and not ALLOW_UNREVIEWED:
        return None  # لا يدخل المنتج أسبوع لم يمرّ بمراجعة النموذج الثاني
    level, story = week["level"], stories[week["story"]["id"]]
    rot = week["rotation"]
    sheets = {sh["id"]: sh for sh in worksheets(week)}
    links = sheet_links(week)
    days = []
    for i, d in enumerate(draft["days"]):
        qday = week["quran"]["days"][i]
        segs = [quran_segment(week, qday)]
        if d["day"] == 1:
            segs.append(story_segment(week, story, "story"))
        elif d["day"] == 3:
            segs.append(story_segment(week, story, "challenge"))
        else:
            segs.append(dict(glm_segment(d["habit"], "habit", level), habit_id=week["habit"]["id"]))
        segs.append(glm_segment(d["arabic"], "arabic", level))
        segs.append(glm_segment(d["math"], "math", level))
        segs.append(glm_segment(d["rotating"], rot[i], level))
        for s in segs:
            sid = links.get((d["day"], s["strand"]))
            if sid:
                link_sheet(s, sheets[sid])
        days.append({"day": d["day"], "minutes": sum(s["minutes"] for s in segs), "segments": segs})
    items = assessment(week)
    rg = draft["review_games"]
    d5 = [quran_segment(week, week["quran"]["days"][4]),
          glm_segment(rg["arabic"], "arabic", level), glm_segment(rg["math"], "math", level),
          {"strand": "assessment", "minutes": 5, "title": "تقييم الأسبوع",
           "steps": ["راجعوا مع طفلكم بنود الأسبوع واحدًا واحدًا بلعب لا بامتحان.",
                     "اختاروا لكل بند: أتقن، يحاول، لم يبدأ. ما لم يُتقنه يعود في أسبوع المراجعة."],
           "items": [it["id"] for it in items]},
          {"strand": "free_play", "minutes": 0, "title": "لعب حر",
           "steps": [FREE_PLAY[(week["week"] + level * 5) % len(FREE_PLAY)]]}]
    days.append({"day": 5, "minutes": sum(s["minutes"] for s in d5), "segments": d5})
    a = week["arabic"]
    focus_ar = a.get("letter") and f"حرف {a['name']}" or a["title"]
    return {
        "schema": "kg_home.week/1", "id": week["id"], "level": level, "week": week["week"], "unit": week["unit"],
        "kind": "teach", "title": f"{focus_ar} · {week['math']['title']}",
        "parent_note": draft["parent_note"].strip(), "prep": [p.strip() for p in draft["prep"]],
        "focus": {"quran": week["quran"]["new"], "story": week["story"], "habit": week["habit"],
                  "arabic": arabic_focus(week), "math": {"id": week["math"]["id"], "title": week["math"]["title"]},
                  "science": week["science"], "english": week["english"], "art": week["art"]},
        "days": days, "worksheets": list(sheets.values()), "assessment": items,
        "provenance": {"skeleton_sha": sha(json.dumps(week, ensure_ascii=False, sort_keys=True)),
                       "draft_model": "glm-5.3", "validated": True, "reviewed": reviewed},
    }


def build_review(week: dict, built: dict[str, dict], stories: dict) -> dict | None:
    level = week["level"]
    covered = [f"kg{level}-w{w:02d}" for w in week["covers_weeks"]]
    if any(c not in built for c in covered):
        return None
    days, all_items = [], []
    for i in range(4):
        src = built[covered[i]]
        st = stories[src["focus"]["story"]["id"]]
        d5 = src["days"][4]["segments"]
        segs = [quran_segment(week, week["quran"]["days"][i]),
                {"strand": "faith", "kind": "retell", "minutes": gen_weeks.MINUTES[level]["faith"],
                 "title": f"أحكي قصة: {st['title']}", "story_id": st["id"], "story_title": st["title"],
                 "steps": [f"اطلبوا من طفلكم أن يحكي قصة «{st['title']}» من ذاكرته.",
                           "اسألوه: ماذا تعلّمنا منها؟ وهل فعلنا مثلها هذا الأسبوع؟"]},
                dict(d5[1]), dict(d5[2]),
                {"strand": "art", "minutes": gen_weeks.MINUTES[level]["art"], "title": "نشاط أحببناه",
                 "steps": [f"اختاروا مع طفلكم نشاطًا أحبّه من أسبوع «{src['title']}» وأعيدوه.",
                           "اتركوه يقود النشاط هذه المرة ويشرح لكم خطواته."]}]
        days.append({"day": i + 1, "minutes": sum(s["minutes"] for s in segs), "segments": segs})
    for c in covered:
        all_items += [dict(it, from_week=c) for it in built[c]["assessment"]]
    last = built[covered[4]]["days"][4]["segments"]
    d5 = [quran_segment(week, week["quran"]["days"][4]), dict(last[1]), dict(last[2]),
          {"strand": "assessment", "minutes": 10, "title": f"تقييم الوحدة {arnum(week['unit'])}",
           "steps": ["مرّوا على بنود الأسابيع الخمسة: ما أتقنه يُعلَّم، وما لم يُتقنه يُكتب في «نعود إليه».",
                     "لا تنتقلوا إلى الوحدة التالية قبل أن يتقن طفلكم أغلب البنود؛ أعيدوا أسبوعًا إن لزم."],
           "items": [it["id"] for it in all_items]},
          {"strand": "free_play", "minutes": 0, "title": "احتفال الوحدة",
           "steps": ["احتفلوا بإتمام الوحدة: نزهة أو طبق يحبه، واعرضوا أعماله على أهل البيت."]}]
    days.append({"day": 5, "minutes": sum(s["minutes"] for s in d5), "segments": d5})
    return {"schema": "kg_home.week/1", "id": week["id"], "level": level, "week": week["week"], "unit": week["unit"],
            "kind": "review", "title": f"مراجعة الوحدة {arnum(week['unit'])} وتقييمها",
            "parent_note": "أسبوع بلا جديد: نراجع ما سبق باللعب، ونسمّع المحفوظ، ونقيّم الوحدة. ما لم يُتقنه طفلكم يُعاد قبل الانتقال.",
            "prep": ["أوراق عمل الأسابيع الخمسة السابقة", "بطاقات الحروف والأعداد التي صنعتموها"],
            "focus": {"covers_weeks": week["covers_weeks"]}, "days": days, "worksheets": [],
            "assessment": all_items,
            "provenance": {"skeleton_sha": sha(json.dumps(week, ensure_ascii=False, sort_keys=True)),
                           "draft_model": None, "validated": True,
                           "reviewed": all(built[c]["provenance"]["reviewed"] for c in covered)}}


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(paths.CONTENT))
    a = ap.parse_args()
    raw = gen_weeks.load_json(str(paths.STORIES))
    stories = {s["id"]: s for s in (raw if isinstance(raw, list) else raw["stories"])}
    weeks = scope.build()
    built: dict[str, dict] = {}
    for wid, wk in weeks.items():
        if wk["kind"] == "teach" and (wk["level"] == 1 or gen_weeks.L2_READING.get(wid)):
            doc = build_teach(wk, stories)
            if doc:
                built[wid] = doc
    for wid, wk in weeks.items():
        if wk["kind"] == "review":
            doc = build_review(wk, built, stories)
            if doc:
                built[wid] = doc
    os.makedirs(a.out, exist_ok=True)
    for old in os.listdir(a.out):
        if old.startswith("kg") and old.endswith(".json"):
            os.unlink(os.path.join(a.out, old))
    for wid, doc in built.items():
        with open(os.path.join(a.out, wid + ".json"), "w", encoding="utf-8") as f:
            json.dump(doc, f, ensure_ascii=False, indent=1)
            f.write("\n")
    index = [{"id": wid, "level": w["level"], "week": w["week"], "unit": w["unit"], "kind": w["kind"],
              "available": wid in built, "title": built[wid]["title"] if wid in built else None}
             for wid, w in weeks.items()]
    program.write(index, a.out)
    n1 = sum(1 for w in built.values() if w["level"] == 1)
    print(f"built {len(built)}/72 (L1 {n1}, L2 {len(built) - n1}); reviewed "
          f"{sum(1 for w in built.values() if w['provenance']['reviewed'])}")


if __name__ == "__main__":
    main()
