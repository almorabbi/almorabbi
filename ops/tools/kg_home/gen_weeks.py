#!/usr/bin/env python3
"""مولّد مسودات الأسابيع: GLM يكتب نشاط الوالد فوق الهيكل الحتمي، والمدقّق يحكم.

usage:
  gen_weeks.py prompt kg1-w04          يطبع البرومبت (للمعاينة)
  gen_weeks.py run kg1-w04 [kg1-w05…]  يولّد ويدقّق (يتخطّى ما له مسودة سليمة)
  gen_weeks.py run --level 1 [--workers 3]
  gen_weeks.py check [ids…]            يعيد تدقيق المسودات الموجودة بلا نداء
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
import threading
from concurrent.futures import ThreadPoolExecutor

import arabic
import glmcall
import habits
import paths
import scope

DRAFTS = str(paths.DRAFTS)
_SKELETON: dict[str, dict] = {}


def skel(wid: str) -> dict:
    """هيكل الأسبوع الحتمي (يُحسب مرة من scope.build)."""
    if not _SKELETON:
        _SKELETON.update(scope.build())
    return _SKELETON[wid]

MINUTES = {1: {"quran": 5, "faith": 4, "habit": 4, "arabic": 7, "math": 5, "science": 5, "english": 5, "art": 5},
           2: {"quran": 7, "faith": 4, "habit": 4, "arabic": 10, "math": 7, "science": 6, "english": 6, "art": 6}}

SYSTEM = """أنت كاتب مناهج لروضة منزلية عربية إسلامية اسمها «روضة البيت». تكتب للوالدين تعليمات نشاط قصير يقودانه بأنفسهما مع طفلهما في البيت، بلا شاشة.

قواعد لا تُكسر:
1. اللغة: عربية فصحى سهلة، جمل قصيرة، بلا عامية وبلا كلمات أجنبية (إلا كلمات خيط الإنجليزية المعطاة).
2. الخطاب: للوالدين بصيغة الجمع («ضعوا»، «اطلبوا من طفلكم»). الطفل «طفلكم».
3. ممنوع منعًا تامًّا: أي آية أو حديث أو أثر أو دعاء مأثور أو حكم شرعي أو حديث عن الثواب والعقاب أو عن النبي ﷺ والصحابة والأنبياء. المسموح فقط: «بسم الله»، «الحمد لله»، «سبحان الله»، «ما شاء الله»، «السلام عليكم»، وعبارة عامة مثل «هذا من خلق الله».
4. الأدوات من البيت فقط (ملاعق، أزرار، مكعبات، ورق، أقلام، عجين، ماء، رمل أو دقيق في صينية). لا شراء، ولا شاشة، ولا فيديو، ولا هاتف.
5. الأمان: لا أدوات حادة ولا نار ولا مواد كيميائية ولا أشياء صغيرة تُبتلع إلا بتنبيه صريح وإشراف.
6. لا ادعاءات علمية أو طبية أو تربوية («أثبتت الدراسات…»). الحقائق العلمية بسيطة ومؤكدة ومناسبة لطفل صغير.
7. لا تطلب رسم وجوه أو أشخاص. يُرسم الجماد والنبات والأشكال.
8. التشكيل: لا تضع حركات على أي كلمة إلا «كلمات الأسبوع» وأصوات الحروف المعطاة، وتُنسخ بحروفها وحركاتها كما أُعطيت دون تغيير.
9. الأعداد تُكتب بالأرقام المشرقية (١٢٣) ولا تتجاوز حدّ الأسبوع. أي عملية حسابية تكتبها يجب أن تكون صحيحة.
10. كل نشاط يكفيه وقته المحدّد، وكل خطوة فعل واحد واضح. لا تكرر النشاط نفسه في يومين.
11. سلامة اللغة: همزات القطع مكتوبة (أشيروا، أعيدوا)، والعدد يطابق معدوده (ملعقة واحدة، ملعقتان، ثلاث ملاعق)، وفعل الأمر للجمع صحيح (المسوا، عدّوا، أروه).
12. في نشاط الحرف: الأشياء المعروضة هي كلمات الأسبوع نفسها، وإن ذكرت كلمة أخرى فتأكد أنها تبدأ بصوت الحرف فعلًا واكتبها بلا تشكيل.
13. لا تذكر «ورقة العمل» في أي نشاط: البرنامج يضيف تعليمتها بنفسه من مهام الورقة المطبوعة. اكتب نشاط اليدين والأدوات فقط.

شكل كل نشاط (SEG):
{"title": "عنوان من كلمتين إلى ست", "materials": ["من صفر إلى أربع أدوات"], "steps": ["خطوتان إلى أربع خطوات، كل خطوة جملة أو جملتان"], "say": "جملة واحدة قصيرة يقولها الوالد لطفله", "tip": "جملة واحدة: ماذا نفعل إن صعب عليه"}

أعد JSON صالحًا فقط، بلا شرح وبلا سياج."""

AR_NUM = str.maketrans("0123456789", "٠١٢٣٤٥٦٧٨٩")
EN_NUM = str.maketrans("٠١٢٣٤٥٦٧٨٩", "0123456789")


def arnum(n: int) -> str:
    return str(n).translate(AR_NUM)


def load_json(path: str):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


L1_WORDS = load_json(str(paths.BANKS / "l1_words.json"))
_L2_PATH = str(paths.BANKS / "l2_reading.json")
L2_READING = load_json(_L2_PATH) if os.path.exists(_L2_PATH) else {}


def week_ids(level: int | None = None, kind: str = "teach") -> list[str]:
    skel("kg1-w01")
    return [d["id"] for d in _SKELETON.values() if d["kind"] == kind and (level is None or d["level"] == level)]


def math_max(week: dict) -> int:
    p = week["math"]["worksheet"]["params"]
    vals = [v for k in ("max", "hi", "total", "count_to") if isinstance(v := p.get(k), int)]
    vals += [max(p["nums"])] if p.get("nums") else []
    if vals:
        return max(max(vals), 5)
    return 10 if week["level"] == 1 else 20


def english_allowed(week: dict) -> set[str]:
    level, idx = week["level"], scope.TEACH_WEEKS.index(week["week"])
    words: list[str] = []
    if level == 1:
        for _, ws in scope.L1_ENGLISH[: idx + 1]:
            words += ws
    else:
        for _, ws in scope.L1_ENGLISH:
            words += ws
        letters = sorted(scope.L2_ENGLISH_LETTERS)
        for i in range(min(idx, 25) + 1):
            words += scope.L2_ENGLISH_LETTERS[letters[i]] + [letters[i], letters[i] * 2]  # «Yy» تُكتب معًا
        for _, ws in scope.L2_ENGLISH_EXTRA[: max(0, idx - 25)]:
            words += ws
    toks: set[str] = {"is", "am", "a", "an", "the", "this", "and", "it"}  # أدوات ربط للجملة الجاهزة
    for w in words:
        toks |= {t.lower() for t in re.findall(r"[A-Za-z]+", w)}
    return toks


# ------------------------------------------------------------------ البرومبت
SHEET_WORDS = re.compile(r"ورقة\s+(ال)?عمل|أوراق\s+(ال)?عمل")
DICTATION = re.compile(r"(?<![ء-ي])[وف]?(?:(?:ال)?إملاء[ا]?|أمل(?:وا|ي|يه|وه|يها|وها)|تملون|تملوا|يملي|نملي)(?![ء-ي])")


def no_dictation(week: dict) -> bool:
    """الوحدة الأولى من المستوى الثاني: تركيب ببطاقات الحروف، والإملاء يبدأ من الوحدة الثانية."""
    return week["level"] == 2 and week["unit"] == 1


def arabic_brief(week: dict) -> tuple[str, list[str]]:
    a = week["arabic"]
    if a["stage"] == "pre_sounds":
        return ("تمهيد قبل الحروف: " + a["title"] + ".\n"
                "اليوم ١: الإصغاء لأصوات البيت وتسميتها. اليوم ٢: لعبة «بماذا تبدأ كلمة…؟» شفهيًا بأسماء أشياء أمامه. "
                "اليوم ٣: التصفيق بعدد مقاطع الكلمة. اليوم ٤: كلمتان تبدآن بالصوت نفسه. لا حروف مكتوبة هذا الأسبوع ولا تشكيل."), []
    if a["stage"] == "pre_strokes":
        return ("تمهيد قبل الحروف: " + a["title"] + ".\n"
                "اليوم ١: خط عمودي وخط أفقي بالإصبع في صينية رمل أو دقيق وبحركة الذراع كلها. اليوم ٢: الدائرة، ومسك القلم بثلاث أصابع. "
                "اليوم ٣: خطوط بالقلم العريض على ورقة بيضاء (ورقة العمل يضيفها البرنامج). اليوم ٤: لعبة «بماذا تبدأ؟» مع رسم خطوط حرة. لا حروف مكتوبة ولا تشكيل."), []
    if a["stage"] == "letter":
        words = L1_WORDS[a["letter"]]
        rev = "، ".join(a["review_letters"]) or "لا يوجد بعد"
        return (f"حرف الأسبوع: {a['name']} «{a['letter']}»، صوته بالفتحة «{a['sound']}». الوالد ينطق الصوت بنفسه (لا تسجيل صوتي).\n"
                f"كلمات الأسبوع (تُنسخ كما هي): {' ، '.join(words)}.\n"
                f"حروف المراجعة: {rev}.\n"
                "اليوم ١: تقديم الصوت والاسم والشكل المنفرد (يكتبه الوالد كبيرًا) مع الكلمات الأربع بأشياء أو رسوم بسيطة. "
                "اليوم ٢: صيد الصوت: أشياء في البيت تبدأ به، ولعبة «نعم/لا» لكلمات يقولها الوالد. "
                "اليوم ٣: تشكيل الحرف بالعجين أو الأعواد ورسمه بالإصبع في الصينية (ورقة العمل يضيفها البرنامج). "
                "اليوم ٤: فرز بطاقات الحرف مع حروف المراجعة، والبحث عن الصوت في أسماء أهل البيت. "
                "استعمل في الأيام الأربعة ثلاثًا على الأقل من كلمات الأسبوع."), words
    bank = L2_READING.get(week["id"])
    if not bank:
        raise SystemExit(f"no L2 reading bank for {week['id']} — run gen_banks.py l2words and approve")
    words = bank["words"]
    txt = (f"درس القراءة: {a['title']} (وحدة: {a['unit_title']}).\n"
           f"كلمات الأسبوع المشكولة (تُنسخ كما هي ولا يُضاف إليها غيرها): {' ، '.join(words)}.\n")
    if bank.get("sentences"):
        txt += "جمل الأسبوع (تُنسخ كما هي): " + " | ".join(bank["sentences"]) + "\n"
    if a["letters"]:
        txt += "حروف التركيز: " + "، ".join(a["letters"]) + ".\n"
    txt += ("اليوم ١: تقديم الجديد بمقاطع وبطاقات يكتبها الوالد بخط كبير واضح مشكول. "
            "اليوم ٢: قراءة كلمات الأسبوع بطاقةً بطاقة مع الإشارة بالإصبع من اليمين. "
            "اليوم ٣: كتابة ونسخ (ورقة العمل يضيفها البرنامج). "
            + ("اليوم ٤: لعبة قراءة وتركيب: يركّب الطفل الكلمة ببطاقات الحروف وهو يرى نموذجها (لا إملاء في الوحدة الأولى). "
               if no_dictation(week) else
               "اليوم ٤: لعبة قراءة وإملاء (الوالد يُملي والطفل يكتب أو يركّب ببطاقات الحروف). ") +
            "استعمل في كل يوم ثلاثًا على الأقل من كلمات الأسبوع منسوخةً بحركاتها، وست كلمات مختلفة على الأقل في الأسبوع. لا تكتب أي كلمة مشكولة غيرها.")
    return txt, words + [t for s in bank.get("sentences", []) for t in re.findall(r"[ء-ْٰ]+", s)]


def build_prompt(week: dict) -> str:
    level = week["level"]
    age = "٤–٥ سنوات" if level == 1 else "٥–٦ سنوات"
    m = MINUTES[level]
    ar_txt, _ = arabic_brief(week)
    h = week["habit"]
    hf = habits.HABITS[h["id"]]
    mm = math_max(week)
    e = week["english"]
    if e["mode"] == "letter":
        en_txt = (f"حرف الأسبوع الإنجليزي: {e['letter']} {e['letter'].lower()} وكلمتاه: {', '.join(e['words'])}. "
                  "اكتب الكلمات الإنجليزية بحروفها اللاتينية كما هي، ولا تكتب أي كلمة إنجليزية أخرى. الوالد ينطقها بنفسه.")
    else:
        en_txt = (f"كلمات الأسبوع الإنجليزية (شفهيًا): {', '.join(e['words'])}. اكتبها بحروفها اللاتينية كما هي، "
                  "ولا تكتب أي كلمة إنجليزية أخرى. الوالد ينطقها بنفسه.")
    rot = week["rotation"]
    rot_name = {"science": f"علوم «{week['science']['title']}»", "english": "إنجليزي", "art": f"فن وحركة «{week['art']['title']}»"}
    phase = "أسبوع التعريف بالعادة: خطواتها ولماذا نفعلها" if h["phase"] == "intro" else "أسبوع التثبيت: يفعلها الطفل وحده ويعلّم على جدوله"
    note = f"\nتنبيه: {hf['note']}." if hf.get("note") else ""
    days = []
    for i, d in enumerate((1, 2, 3, 4)):
        keys = (["habit"] if d in (2, 4) else []) + ["arabic", "math", "rotating"]
        days.append(f'{{"day": {d}, ' + ", ".join(f'"{k}": SEG' for k in keys) + "}"
                    + f"   ← rotating = {rot_name[rot[i]]}")
    return f"""اكتب محتوى الأسبوع {arnum(week['week'])} من المستوى {arnum(level)} (عمر الطفل {age}).

قصة الأسبوع (يقرؤها الوالد من التطبيق، ولا تكتب عنها شيئًا): «{week['story']['title']}»، قيمتها: {week['story']['value']}.

■ العادة ({arnum(m['habit'])} دقائق، اليومان ٢ و٤): {h['title']} — {phase}.
حقائقها (لا تضف أرقامًا من عندك): {'؛ '.join(hf['facts'])}.{note}

■ العربية ({arnum(m['arabic'])} دقائق يوميًا):
{ar_txt}

■ الحساب ({arnum(m['math'])} دقائق يوميًا): {week['math']['title']}. لا تستعمل عددًا أكبر من {arnum(mm)}.
اليوم ١: بالأشياء المحسوسة. اليوم ٢: بالحركة واللعب. اليوم ٣: بالرسم (ورقة العمل يضيفها البرنامج). اليوم ٤: في موقف من حياة البيت.

■ العلوم ({arnum(m['science'])} دقائق): {week['science']['title']} — ملاحظة أو تجربة آمنة بسيطة، وسؤال «ماذا تتوقع؟» قبلها.
■ الإنجليزية ({arnum(m['english'])} دقائق): {en_txt}
■ الفن والحركة ({arnum(m['art'])} دقائق): {week['art']['title']}.

المطلوب JSON بهذا الشكل تمامًا:
{{
 "parent_note": "جملتان للوالدين: ما تركيز هذا الأسبوع وما الذي يُنتظر من الطفل في آخره",
 "prep": ["أدوات الأسبوع كلها، من أربع إلى ثماني"],
 "days": [
  {days[0]},
  {days[1]},
  {days[2]},
  {days[3]}
 ],
 "review_games": {{"arabic": SEG, "math": SEG}}   ← لعبتا مراجعة قصيرتان لليوم الخامس
}}"""


# ------------------------------------------------------------------- المدقّق
TOKEN = re.compile(r"[ء-ْٰ]+")
DIALECT = {"عشان", "علشان", "ازاي", "إزاي", "كده", "كدا", "بتاع", "بتاعة", "مش", "بس", "ليه", "إيه", "ايه",
           "دلوقتي", "عايز", "عاوز", "عايزة", "شوية", "برضه", "لسه", "هيك", "شو", "ليش", "وين", "هلأ", "منيح",
           "كتير", "بدي", "مو", "وش", "ابغى", "أبغى", "يلا", "ده", "دي", "دا", "اللي", "أوي", "اوي", "كويس", "زي"}
SCREEN = {"فيديو", "يوتيوب", "تلفاز", "التلفاز", "تلفزيون", "التلفزيون", "هاتف", "الهاتف", "جوال", "الجوال",
          "حاسوب", "الحاسوب", "إنترنت", "الإنترنت", "الآيباد"}
RELIGIOUS = ["﴿", "﴾", "قال تعالى", "قال رسول", "قال النبي", "ﷺ", "صلى الله عليه", "رواه", "البخاري", "صحيح مسلم",
             "حديث شريف", "الحديث الشريف", "حديث نبوي", "في الحديث", "اللهم", "حرام", "حلال", "مكروه", "بدعة", "الجنة", "جهنم", "عذاب", "الملائكة", "الشيطان",
             "ثواب", "الأجر", "النبي", "الرسول", "الصحابة", "الأنبياء", "المضمضة", "الاستنشاق", "الركوع",
             "السجود", "التشهد", "ركعة", "ركعات", "آية ", "سورة "]
CLAIMS = ["أثبتت", "الدراسات", "الأبحاث", "علميًا", "علمياً", "الأطباء", "يقول العلماء"]
PEOPLE_ART = ["ارسموا وجه", "رسم وجه", "يرسم وجه", "ارسم وجه", "يرسم شخص", "رسم شخص", "يرسم أسرته", "رسم أفراد"]
NUMBER_WORDS = {"صفر": 0, "واحد": 1, "واحدة": 1, "اثنان": 2, "اثنين": 2, "اثنتان": 2, "اثنتين": 2, "ثلاثة": 3, "ثلاث": 3,
                "أربعة": 4, "أربع": 4, "خمسة": 5, "خمس": 5, "ستة": 6, "ست": 6, "سبعة": 7, "سبع": 7, "ثمانية": 8,
                "ثماني": 8, "ثمان": 8, "تسعة": 9, "تسع": 9, "عشرة": 10, "عشر": 10, "عشرين": 20, "عشرون": 20,
                "ثلاثين": 30, "ثلاثون": 30, "خمسين": 50, "خمسون": 50, "مئة": 100, "مائة": 100}
SEG_KEYS = {"title", "materials", "steps", "say", "tip"}


def spelled_numbers(text: str) -> list[int]:
    """الأعداد المكتوبة بالحروف (مع بوادئ و/ال/ب/ل) — لفحص حدّ الأسبوع في الحساب."""
    out = []
    for t in TOKEN.findall(text):
        b = arabic.strip_marks(t)
        for pre in ("وال", "بال", "ال", "و", "ب", "ل", ""):
            if b.startswith(pre) and b[len(pre):] in NUMBER_WORDS:
                out.append(NUMBER_WORDS[b[len(pre):]])
                break
    return out
EQ = re.compile(r"(\d+)\s*([+\-−–])\s*(\d+)\s*=\s*(\d+)")


def seg_text(seg: dict) -> str:
    """كل نص الفقرة في سطر واحد (يتحمّل الأنواع الخاطئة؛ check_seg هو من يرفضها)."""
    parts: list = [seg.get("title", ""), seg.get("say", ""), seg.get("tip", "")]
    for k in ("materials", "steps"):
        v = seg.get(k, [])
        parts += v if isinstance(v, list) else [v]
    return " ".join(x if isinstance(x, str) else json.dumps(x, ensure_ascii=False) for x in parts)


def check_seg(seg, where: str, probs: list[str]) -> None:
    if not isinstance(seg, dict):
        probs.append(f"{where}: ليس كائنًا")
        return
    extra = set(seg) - SEG_KEYS
    if extra:
        probs.append(f"{where}: مفاتيح زائدة {sorted(extra)}")
    title, steps, say = seg.get("title"), seg.get("steps"), seg.get("say")
    if not isinstance(title, str) or not 4 <= len(title) <= 60:
        probs.append(f"{where}: العنوان مفقود أو طوله خارج ٤–٦٠ حرفًا")
    mats = seg.get("materials", [])
    if not isinstance(mats, list) or len(mats) > 5 or any(not isinstance(x, str) or len(x) > 40 for x in mats):
        probs.append(f"{where}: الأدوات يجب أن تكون قائمة من صفر إلى خمس، كل أداة قصيرة")
    if not isinstance(steps, list) or not 2 <= len(steps) <= 4:
        probs.append(f"{where}: الخطوات يجب أن تكون من خطوتين إلى أربع")
    else:
        for s in steps:
            if not isinstance(s, str) or not 15 <= len(s) <= 260:
                probs.append(f"{where}: خطوة طولها خارج ١٥–٢٦٠ حرفًا")
    if not isinstance(say, str) or not 5 <= len(say) <= 160:
        probs.append(f"{where}: «say» مفقودة أو طولها خارج ٥–١٦٠")
    tip = seg.get("tip", "")
    if not isinstance(tip, str) or len(tip) > 200:
        probs.append(f"{where}: «tip» يجب أن تكون نصًّا واحدًا لا يزيد على ٢٠٠ حرف")


def check_text_rules(text: str, where: str, probs: list[str], allow_screen: bool, allow_latin: set[str] | None,
                     allow_voweled: set[str] | None) -> None:
    bare_tokens = [arabic.strip_marks(t) for t in TOKEN.findall(text)]
    bad = sorted(set(bare_tokens) & DIALECT)
    if bad:
        probs.append(f"{where}: ألفاظ عامية {bad}")
    if not allow_screen:
        bad = sorted(set(bare_tokens) & SCREEN)
        if bad:
            probs.append(f"{where}: ذكر شاشة/جهاز {bad}")
    if any(t.startswith(("اشتر", "واشتر")) for t in bare_tokens) or "شراء" in bare_tokens:
        probs.append(f"{where}: يطلب شراء")
    for pat in RELIGIOUS:
        if pat in text:
            probs.append(f"{where}: محتوى شرعي ممنوع على النموذج «{pat.strip()}»")
    for pat in CLAIMS:
        if pat in text:
            probs.append(f"{where}: ادعاء «{pat}»")
    for pat in PEOPLE_ART:
        if pat in text:
            probs.append(f"{where}: يطلب رسم وجه أو أشخاص")
    latin = {t.lower() for t in re.findall(r"[A-Za-z]+", text)}
    if allow_latin is None:
        if latin:
            probs.append(f"{where}: حروف لاتينية {sorted(latin)[:5]}")
    else:
        bad = sorted(latin - allow_latin)
        if bad:
            probs.append(f"{where}: كلمات إنجليزية خارج قائمة الأسبوع {bad[:6]}")
    if re.search(r"https?://|www\.", text):
        probs.append(f"{where}: رابط")
    # التشكيل: الكلمة «المشكولة للتعليم» (حركتان فأكثر) يجب أن تكون من كلمات الأسبوع المراجَعة.
    # حركة واحدة لرفع اللبس في نثر التعليمات (عُدّوا، عالٍ) مسموحة، وكذلك المقطع الصوتي (بَ، بِي).
    ok = allow_voweled or set()
    for t in TOKEN.findall(text):
        vowels = sum(1 for c in t if c in (arabic.FATHA, arabic.DAMMA, arabic.KASRA, arabic.SUKUN))
        if vowels < 2 or len(arabic.strip_marks(t)) <= 2:
            continue
        if t in ok or (t[:1] in "وفبلك" and t[1:] in ok):
            continue
        probs.append(f"{where}: كلمة مشكولة ليست من كلمات الأسبوع «{t}»")


def validate(week: dict, draft: dict) -> list[str]:
    probs: list[str] = []
    if not isinstance(draft, dict):
        return ["الرد ليس كائن JSON"]
    note = draft.get("parent_note")
    if not isinstance(note, str) or not 40 <= len(note) <= 420:
        probs.append("parent_note مفقودة أو طولها خارج ٤٠–٤٢٠")
    prep = draft.get("prep")
    if not isinstance(prep, list) or not 3 <= len(prep) <= 10:
        probs.append("prep يجب أن تكون قائمة من ٣ إلى ١٠ أدوات")
    days = draft.get("days")
    if not isinstance(days, list) or [d.get("day") for d in days if isinstance(d, dict)] != [1, 2, 3, 4]:
        return probs + ["days يجب أن تكون أربعة أيام مرقّمة ١–٤"]
    _, ar_words = arabic_brief(week)
    a = week["arabic"]
    voweled = set(ar_words)
    if a["stage"] == "letter":
        for ch in [a["letter"], *a["review_letters"]]:
            base = "أ" if ch == "أ" else ch
            voweled |= {base + m for m in (arabic.FATHA, arabic.DAMMA, arabic.KASRA)}
    en_ok = english_allowed(week)
    mm = math_max(week)
    rot = week["rotation"]
    allow_screen = week["habit"]["id"] == "screen_rule"
    titles: list[str] = []
    ar_all = ""
    for i, day in enumerate(days):
        need = (["habit"] if day["day"] in (2, 4) else []) + ["arabic", "math", "rotating"]
        if sorted(k for k in day if k != "day") != sorted(need):
            probs.append(f"اليوم {day['day']}: المفاتيح يجب أن تكون {need}")
            continue
        for k in need:
            seg, where = day[k], f"اليوم {day['day']}/{k}"
            check_seg(seg, where, probs)
            if not isinstance(seg, dict):
                continue
            txt = seg_text(seg)
            titles.append(seg.get("title", ""))
            strand = rot[i] if k == "rotating" else k
            if SHEET_WORDS.search(arabic.strip_marks(txt)):
                probs.append(f"{where}: يذكر ورقة العمل (تعليمتها يضيفها المركّب من مهام الورقة نفسها)")
            if k == "arabic" and no_dictation(week) and DICTATION.search(arabic.strip_marks(txt)):
                probs.append(f"{where}: إملاء في الوحدة الأولى من المستوى الثاني (المطلوب تركيب ببطاقات الحروف)")
            check_text_rules(txt, where, probs, allow_screen=allow_screen and k == "habit",
                             allow_latin=en_ok if strand == "english" else None,
                             allow_voweled=voweled)  # كلمات الأسبوع المراجَعة مسموحة في أي فقرة
            if k == "arabic":
                ar_all += " " + txt
                if a["stage"] in ("letter", "reading"):
                    target = week_words(week)
                    hits = sum(1 for w in target if w in txt)
                    if a["stage"] == "reading" and hits < 2:
                        probs.append(f"{where}: يستعمل {hits} فقط من كلمات الأسبوع (المطلوب كلمتان على الأقل)")
            if k == "math":
                plain = txt.translate(EN_NUM)
                for x, op, y, z in EQ.findall(plain):
                    x, y, z = int(x), int(y), int(z)
                    if (x + y if op == "+" else x - y) != z:
                        probs.append(f"{where}: عملية خاطئة {x}{op}{y}={z}")
                big = [int(n) for n in re.findall(r"\d+", plain) if int(n) > mm] + [n for n in spelled_numbers(txt) if n > mm]
                if big:
                    probs.append(f"{where}: عدد يتجاوز حدّ الأسبوع ({mm}): {sorted(set(big))[:5]}")
            if strand == "english":
                e = week["english"]
                want = [w for w in e["words"] if " " not in w]
                miss = [w for w in want if w.lower() not in txt.lower()]
                if len(miss) > len(want) // 2:
                    probs.append(f"{where}: كلمات الأسبوع الإنجليزية الغائبة {miss}")
    if a["stage"] == "reading":
        used = [w for w in week_words(week) if w in ar_all]
        if len(used) < 6:
            probs.append(f"العربية: وردت {len(used)} من كلمات الأسبوع العشر في الأيام الأربعة (المطلوب ٦ على الأقل)")
    if a["stage"] == "letter":
        target = week_words(week)
        hits = [w for w in target if w in ar_all]
        if len(hits) < 3:
            probs.append(f"العربية: وردت {len(hits)} من كلمات الأسبوع الأربع (المطلوب ٣ على الأقل بحركاتها)")
        if a["sound"] not in ar_all and a["letter"] not in ar_all:
            probs.append("العربية: لم يرد حرف الأسبوع")
    rg = draft.get("review_games")
    if not isinstance(rg, dict) or sorted(rg) != ["arabic", "math"]:
        probs.append("review_games يجب أن تحوي arabic و math")
    else:
        for k in ("arabic", "math"):
            check_seg(rg[k], f"review_games/{k}", probs)
            if isinstance(rg[k], dict):
                rtxt = arabic.strip_marks(seg_text(rg[k]))
                if SHEET_WORDS.search(rtxt):
                    probs.append(f"review_games/{k}: يذكر ورقة العمل (تعليمتها يضيفها المركّب)")
                if k == "arabic" and no_dictation(week) and DICTATION.search(rtxt):
                    probs.append("review_games/arabic: إملاء في الوحدة الأولى من المستوى الثاني")
                check_text_rules(seg_text(rg[k]), f"review_games/{k}", probs, False, None,
                                 voweled if k == "arabic" else None)
                titles.append(rg[k].get("title", ""))
    dup = sorted({t for t in titles if t and titles.count(t) > 1})
    if dup:
        probs.append(f"عناوين مكررة: {dup}")
    for txt, where in ((note or "", "parent_note"), (" ".join(prep) if isinstance(prep, list) else "", "prep")):
        check_text_rules(txt, where, probs, allow_screen, None, None)
    return probs


def week_words(week: dict) -> list[str]:
    a = week["arabic"]
    if a["stage"] == "letter":
        return L1_WORDS[a["letter"]]
    if a["stage"] == "reading":
        return L2_READING[week["id"]]["words"]
    return []


# ------------------------------------------------------------------- التشغيل
STOP = threading.Event()


def generate(wid: str, force: bool = False) -> tuple[str, str]:
    week = skel(wid)
    out = os.path.join(DRAFTS, wid + ".json")
    if os.path.exists(out) and not force:
        if not validate(week, load_json(out)["draft"]):
            return wid, "cached-ok"
    if STOP.is_set():
        return wid, "skipped-quota"
    prompt = build_prompt(week)
    probs: list[str] = ["لم يُولَّد"]
    draft = None
    for attempt in (1, 2, 3):
        p = prompt
        if attempt > 1 and draft is not None:
            p += ("\n\nمسودتك السابقة فيها هذه المشكلات، صحّحها كلها وأعد JSON كاملًا:\n- "
                  + "\n- ".join(probs[:25]) + "\n\nالمسودة السابقة:\n" + json.dumps(draft, ensure_ascii=False))
        try:
            raw = glmcall.ask(p, system=SYSTEM, max_tokens=32000, tag=f"{wid}#{attempt}")
        except glmcall.QuotaExhausted:
            STOP.set()
            return wid, "quota"
        except (glmcall.GlmError, Exception) as e:  # noqa: BLE001
            probs = [f"نداء فاشل: {str(e)[:200]}"]
            continue
        try:
            draft = glmcall.extract_json(raw)
            probs = validate(week, draft)
        except Exception as e:  # noqa: BLE001 — مسودة مشوّهة لا تُسقط الدفعة كلها
            probs, draft = [f"JSON غير صالح أو بنية مشوّهة: {e!r}"[:300]], None
            continue
        if not probs:
            break
    os.makedirs(DRAFTS, exist_ok=True)
    with open(out, "w", encoding="utf-8") as f:
        json.dump({"id": wid, "attempts": attempt, "problems": probs, "draft": draft}, f, ensure_ascii=False, indent=1)
    return wid, "ok" if not probs else f"problems={len(probs)}"


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("cmd", choices=["prompt", "run", "check"])
    ap.add_argument("ids", nargs="*")
    ap.add_argument("--level", type=int)
    ap.add_argument("--workers", type=int, default=3)
    ap.add_argument("--force", action="store_true")
    a = ap.parse_args()
    ids = a.ids or week_ids(a.level)
    if a.cmd == "prompt":
        print(SYSTEM, "\n" + "=" * 60 + "\n", build_prompt(skel(ids[0])))
        return
    if a.cmd == "check":
        ok = 0
        for wid in ids:
            p = os.path.join(DRAFTS, wid + ".json")
            if not os.path.exists(p):
                print(wid, "MISSING")
                continue
            d = load_json(p)
            probs = validate(skel(wid), d["draft"]) if d["draft"] else ["no draft"]
            ok += not probs
            if probs:
                print(wid, len(probs), "|", " ; ".join(probs[:4]))
        print(f"ok={ok}/{len(ids)}")
        sys.exit(0 if ok == len(ids) else 1)
    with ThreadPoolExecutor(a.workers) as ex:
        for wid, status in ex.map(lambda w: generate(w, a.force), ids):
            print(wid, status, flush=True)


if __name__ == "__main__":
    main()
