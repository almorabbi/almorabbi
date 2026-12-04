#!/usr/bin/env python3
"""ملف تعريف البرنامج program.json: المخرجات بمراجعها، المستويات، العادات بمصادرها،
قائمة «ينتظر تسجيلًا بشريًا»، وفهرس الأسابيع المتاحة. يكتبه assemble.py عبر write()."""
from __future__ import annotations

import json
import os

import habits
import paths
import scope

SOURCES = {
    "ccss_math": ("Common Core — رياضيات الروضة", "https://www.thecorestandards.org/assets/CCSSI_Math%20Standards.pdf", "verified"),
    "ccss_ela": ("Common Core — القراءة التأسيسية للروضة", "https://www.thecorestandards.org/assets/CCSSI_ELA%20Standards.pdf", "verified"),
    "elof": ("Head Start ELOF — مؤشرات ٦٠ شهرًا", "https://headstart.gov/sites/default/files/pdf/ohs-framework.pdf", "verified"),
    "eyfs": ("EYFS البريطاني — أهداف آخر سنة الاستقبال", "https://assets.publishing.service.gov.uk/media/6a5f8e4fb00f3323bf1a23a1/EYFS_group_and_school_based_from_September_2026.pdf", "verified"),
    "sa_g1": ("فهرس «لغتي» للصف الأول الابتدائي (الفصل الأول)", "https://www.katakeet1.com/2025/07/downlood-loghati-Saudi-Arabia.html", "verified"),
    "eef_phonics": ("EEF — تعليم الصوتيات", "https://educationendowmentfoundation.org.uk/education-evidence/teaching-learning-toolkit/phonics", "secondary"),
    "wb_arabic": ("البنك الدولي 2021 — تعليم العربية", "https://documents1.worldbank.org/curated/en/909741624654308046/pdf/Advancing-Arabic-Language-Teaching-and-Learning-A-Path-to-Reducing-Learning-Poverty-in-the-Middle-East-and-North-Africa.pdf", "secondary"),
    "eef_maths": ("EEF — الرياضيات المبكرة", "https://d288jieqo2x7eq.cloudfront.net/e4l-guidance-reports/early-maths/Early-mathematics-Guidance-Report.pdf", "secondary"),
    "dunlosky": ("Dunlosky 2013 — المراجعة المتباعدة والاسترجاع", "https://journals.sagepub.com/doi/abs/10.1177/1529100612453266", "secondary"),
    "wwc_dialogic": ("WWC — القراءة الحوارية", "https://ies.ed.gov/ncee/wwc/Docs/InterventionReports/WWC_Dialogic_Reading_020807.pdf", "secondary"),
    "ot_prewriting": ("تسلسل خطوط ما قبل الكتابة", "https://www.theottoolbox.com/pre-writing-lines-handwriting-activity/", "secondary"),
    "bc_english": ("British Council — الإنجليزية للصغار", "https://www.teachingenglish.org.uk/professional-development/teachers/managing-resources/articles/kids-and-songs", "secondary"),
    "nhs_teeth": ("NHS — تنظيف الأسنان", habits.SRC["nhs_teeth"], "verified"),
    "cdc_hands": ("CDC — غسل اليدين", habits.SRC["cdc_hands"], "secondary"),
    "aasm_sleep": ("AASM — ساعات نوم الأطفال", habits.SRC["aasm_sleep"], "secondary"),
    "who_2019": ("WHO 2019 — الحركة والنوم والشاشة دون الخامسة", habits.SRC["who_2019"], "secondary"),
    "app_stories": ("مكتبة قصص التطبيق (تحت حرّاس المحتوى)", "mobile/assets/data/stories.json", "app"),
    "app_lessons": ("دروس العقيدة في التطبيق", "knowledge_base/curriculum/lessons", "app"),
    "prayer_journey": ("برنامج «رحلة الصلاة» في التطبيق", habits.SRC["prayer_journey"], "app"),
    "app_policy": ("سياسة سطح الطفل", habits.SRC["app_policy"], "app"),
    "own": ("هدف وضعه البرنامج (لا يقابله معيار منشور)", "", "own"),
}

# (المعرّف، الخيط، النص، المراجع، ملاحظة المعيار)
OUTCOMES = [
    ("Q1", "quran", "يحفظ الفاتحة وعشرين سورة قصيرة (من الضحى إلى الناس عدا البينة والعلق) ويقرؤها من حفظه بمتابعة والده.", ["own"], ""),
    ("Q2", "quran", "يستمع للآية من قارئ متقن ويردّدها، ويراجع ما حفظه على فترات.", ["dunlosky"], ""),
    ("Q3", "quran", "يتعرّف في المصحف كلمات من السور التي يحفظها.", ["own"], ""),
    ("F1", "faith", "يعرف أن الله خلقه ورزقه ويحبه ويراه، ويحمده على نعمه.", ["app_lessons"], ""),
    ("F2", "faith", "يحكي بكلماته عشرًا من قصص الأنبياء وأربعًا من السيرة وتسع عشرة حكاية قيمية.", ["app_stories"], ""),
    ("F3", "habit", "يمارس ثلاثين عادة وأدبًا بلا تذكير.", ["nhs_teeth", "cdc_hands", "aasm_sleep", "who_2019", "prayer_journey"], ""),
    ("A1", "arabic", "يسمّي الحروف الثمانية والعشرين وينطق صوت كل حرف بالحركات الثلاث.", ["sa_g1", "ccss_ela"], "الصف الأول يدرّس ١٨ حرفًا في فصله الأول"),
    ("A2", "arabic", "يحدّد الصوت الأول والأخير في الكلمة ويقطّعها إلى مقاطع.", ["ccss_ela", "elof"], "RF.K.2 · P-LIT 1"),
    ("A3", "arabic", "يقرأ كلمات مشكولة فيها مدّ وسكون وتنوين وشدّة و«ال».", ["eef_phonics", "wb_arabic"], ""),
    ("A4", "arabic", "يقرأ جملًا قصيرة مشكولة ويجيب عن: من؟ ماذا؟ أين؟", ["eyfs", "ccss_ela"], "RF.K.4"),
    ("A5", "arabic", "يكتب الحروف بأشكالها وينسخ كلمة وجملة ويكتب اسمه.", ["elof", "ccss_ela", "eyfs"], "P-LIT 6 · L.K.1a"),
    ("A6", "arabic", "يكتب إملاءً كلمات ثلاثية مشكولة.", ["eyfs"], ""),
    ("A7", "arabic", "يصغي لقصة ويعيد حكايتها ويحاور فيها.", ["wwc_dialogic"], ""),
    ("M1", "math", "يعدّ إلى مئة آحادًا وعشرات، ويكمل العدّ من أي عدد.", ["ccss_math"], "K.CC.1–2"),
    ("M2", "math", "يكتب الأعداد من صفر إلى عشرين ويربط الرقم بكميته.", ["ccss_math"], "K.CC.3"),
    ("M3", "math", "يعدّ حتى عشرين شيئًا ويجيب عن «كم؟».", ["ccss_math"], "K.CC.4–5"),
    ("M4", "math", "يقارن مجموعتين وعددين حتى عشرين.", ["ccss_math"], "K.CC.6–7 (المعيار حتى ١٠)"),
    ("M5", "math", "يجمع ويطرح ضمن عشرة بالأشياء ثم بالرسم ثم بالمعادلة.", ["ccss_math", "eef_maths"], "K.OA.1–2"),
    ("M6", "math", "يحلّل الأعداد حتى عشرة إلى جزأين ويجد مكمّل العشرة.", ["ccss_math"], "K.OA.3–4"),
    ("M7", "math", "يجمع ويطرح ضمن خمسة بسرعة ودقة.", ["ccss_math"], "K.OA.5"),
    ("M8", "math", "يركّب الأعداد من أحد عشر إلى تسعة عشر من عشرة وآحاد.", ["ccss_math"], "K.NBT.1"),
    ("M9", "math", "يسمّي الأشكال المسطحة والمجسّمة ويصف المواضع.", ["ccss_math"], "K.G.1–6"),
    ("M10", "math", "يقارن الطول والوزن والسعة، ويصنّف ويعدّ الفئات.", ["ccss_math"], "K.MD.1–3"),
    ("M11", "math", "يعرف كمية حتى خمسة بالنظر دون عدّ.", ["elof"], "P-MATH 2"),
    ("M12", "math", "إثراء: يكمل أنماطًا، ويعدّ قفزًا، ويعرف النصف، ويجد العدد الناقص.", ["own"], "يتجاوز المعيار"),
    ("E1", "english", "يسمّي حروف الإنجليزية الستة والعشرين كبيرةً وصغيرة ويعرف صوتًا شائعًا لكل حرف.", ["ccss_ela"], "RF.K.1d · RF.K.3a"),
    ("E2", "english", "يفهم ويقول نحو مئتي كلمة في ثلاثين موضوعًا مع تحيات وجمل جاهزة.", ["bc_english"], ""),
    ("S1", "science", "يلاحظ ويتوقّع ويجرّب ويصف في ستين موضوعًا من العالم حوله.", ["eyfs"], ""),
    ("P1", "art", "يمسك القلم بثلاث أصابع ويرسم خطوط ما قبل الكتابة حتى المثلث ويقصّ.", ["ot_prewriting"], ""),
    ("P2", "art", "يتوازن ويقفز ويرمي ويلتقط، ويتحرّك كل يوم.", ["who_2019"], ""),
]
# بند «الحساب: …» العام في تقييم الأسبوع يُنسب لمخرج الحساب المناسب بحسب معرّف الدرس.
MATH_OUTCOME = {
    "sort_color_size": "M10", "match_one_to_one": "M3", "more_less_visual": "M4", "compare_to_5": "M4",
    "shapes_circle_square": "M9", "shapes_triangle_rect": "M9", "pattern_ab": "M12", "count_match_10": "M3",
    "compare_to_10": "M4", "order_1_10": "M1", "positions": "M9", "length": "M10", "weight_capacity": "M10",
    "compose_5": "M6", "count_to_20": "M1", "ordinal": "M3", "pattern_aab": "M12", "time_days": "M12",
    "one_more_less": "M3", "data_sort_count": "M10", "review_0_10": "M2", "bonds_5": "M6", "add_within_5": "M7",
    "sub_within_5": "M7", "fluency_5": "M7", "num_11_13": "M8", "num_14_16": "M8", "num_17_20": "M8",
    "compare_to_20": "M4", "number_line_20": "M1", "bonds_6_7": "M6", "bonds_8_9": "M6", "bonds_10": "M6",
    "add_within_10": "M5", "sub_within_10": "M5", "word_problems": "M5", "doubles": "M5", "count_to_50": "M1",
    "count_to_100": "M1", "skip_count": "M12", "shapes_3d": "M9", "shapes_2d_attrs": "M9", "measure_units": "M10",
    "weight_capacity2": "M10", "time_clock": "M12", "halves": "M12", "data_tally": "M10", "pattern_abc": "M12",
    "missing_addend": "M12", "problem_solving": "M5",
}
# بند «الفن والحركة: …» في تقييم الأسبوع: الحركة الكبرى تُنسب إلى P2، ومسكة القلم والخطوط والقصّ إلى P1.
ART_OUTCOME = {
    "خطوط عمودية وأفقية بالإصبع والفرشاة": "P1", "دوائر ولفّات بالطباشير": "P1", "القصّ بالمقص على خط مستقيم": "P1",
    "خطوط مائلة ومتعرّجة": "P1", "رسم الأشكال: دائرة ومربع ومثلث": "P1", "قصّ منحنيات وأشكال": "P1",
    "مسكة القلم الثلاثية وخطوط دقيقة": "P1", "قصّ أشكال مركّبة ولصقها": "P1",
    "المشي على خط والتوازن": "P2", "رمي الكرة والتقاطها": "P2", "القفز والحجل": "P2", "سباق الحواجز في البيت": "P2",
    "الكرة بالقدم والتصويب": "P2", "نطّ الحبل والتوازن على قدم": "P2", "تنطيط الكرة والتمرير": "P2",
    "سباق تتابع وألعاب جماعية": "P2", "تمارين القوة والمرونة": "P2", "ألعاب التصويب والدقة": "P2",
}
# بند الإدراك بالنظر (M11) في أسابيع الأعداد الصغيرة: الحدّ الأعلى للكمية.
SUBITIZE = {"num_3": 3, "num_4": 4, "num_5": 5, "compare_to_5": 5, "compose_5": 5, "bonds_5": 5, "fluency_5": 5}
PENDING_AUDIO = [
    "أصوات الحروف العربية الثمانية والعشرين بالحركات الثلاث والسكون (ينطقها الوالد الآن).",
    "كلمات القراءة في المستوى الثاني (يقرؤها الوالد الآن).",
    "أسماء الحروف الإنجليزية وأصواتها وكلماتها (ينطقها الوالد الآن).",
]


def build(index: list[dict]) -> dict:
    hab_titles = dict(scope.L1_HABITS + scope.L2_HABITS)
    return {
        "program_type": "kg_home", "id": "kg_home", "version": "1.0.0", "is_published": True, "language": "ar",
        "title": "روضة البيت",
        "subtitle": "روضة منزلية يقودها الوالدان: جلسة قصيرة كل يوم",
        "description": ("برنامج لسنتين (من الرابعة إلى السادسة) تقودونه أنتم مع طفلكم في البيت: قرآن بصوت قارئ متقن، "
                        "وإيمان وآداب وعادات، ثم قراءة وكتابة عربية، وحساب، وإنجليزية وعلوم وفن. خمسة أيام في الأسبوع، "
                        "ونحو نصف ساعة في اليوم، بلا شاشة للطفل إلا القصة والتلاوة."),
        "disclaimer": ("روضة البيت برنامج منزلي غير رسمي: لا شهادة فيه ولا اعتماد من أي جهة تعليمية، ولا يغني عن "
                       "تسجيل طفلكم في المدرسة عند سنّ الإلزام. راجعوا شروط القبول في بلدكم إن كانت الروضة شرطًا لمدرستكم."),
        "age": {"min": 4, "max": 6},
        "levels": [
            {"level": 1, "title": "المستوى الأول", "age": "٤–٥ سنوات", "weeks": scope.WEEKS, "daily_minutes": 26,
             "summary": "اثنتا عشرة سورة، الحروف الثمانية والعشرون بأصواتها، الأعداد من صفر إلى عشرة والعدّ إلى عشرين، وخمس عشرة عادة."},
            {"level": 2, "title": "المستوى الثاني", "age": "٥–٦ سنوات", "weeks": scope.WEEKS, "daily_minutes": 34,
             "summary": "تسع سور أخرى، قراءة الكلمات والجمل المشكولة وكتابتها، الجمع والطرح ضمن عشرة والعدّ إلى مئة، وحروف الإنجليزية."},
        ],
        "how_to": [
            "اختاروا وقتًا ثابتًا كل يوم يكون فيه طفلكم مرتاحًا، خمسة أيام في الأسبوع.",
            "اقرؤوا بطاقة اليوم قبل الجلسة وجهّزوا أدواتها من البيت.",
            "ابدؤوا بالقرآن، ثم مرّوا على الفقرات بترتيبها. إن تعب طفلكم فأكملوا لاحقًا.",
            "اليوم الخامس للتسميع والمراجعة وتقييم الأسبوع، والأسبوع السادس من كل وحدة للمراجعة.",
            "لا تنتقلوا إلى أسبوع جديد قبل أن يتقن طفلكم أغلب بنود الأسبوع: الإعادة جزء من الخطة.",
        ],
        "strands": [
            {"id": "quran", "title": "القرآن", "priority": 1}, {"id": "faith", "title": "الإيمان والآداب", "priority": 1},
            {"id": "habit", "title": "العادات", "priority": 1}, {"id": "arabic", "title": "العربية", "priority": 2},
            {"id": "math", "title": "الحساب", "priority": 3}, {"id": "english", "title": "الإنجليزية", "priority": 4},
            {"id": "science", "title": "العلوم والعالم من حولنا", "priority": 4}, {"id": "art", "title": "الفن والحركة", "priority": 4},
        ],
        "outcomes": [{"id": i, "strand": s, "text": t, "sources": src, "benchmark": b} for i, s, t, src, b in OUTCOMES],
        "math_outcome": MATH_OUTCOME,
        "habits": {hid: {"title": hab_titles[hid], "facts": h["facts"], "source": h["source"], "tag": h["tag"]}
                   for hid, h in habits.HABITS.items()},
        "sources": {k: {"label": v[0], "url": v[1], "status": v[2]} for k, v in SOURCES.items()},
        "pending_human_audio": PENDING_AUDIO,
        "letters_order": scope.L1_LETTERS,
        "weeks": index,
    }


def write(index: list[dict], out: str | None = None) -> dict:
    """يكتب program.json بجوار ملفات الأسابيع (يستدعيه assemble.py)."""
    out = out or str(paths.CONTENT)
    doc = build(index)
    for o in doc["outcomes"]:
        assert all(s in SOURCES for s in o["sources"]), o
    for hid, h in doc["habits"].items():
        assert h["source"] is None or h["source"] in SOURCES, hid
    missing = {m[0] for m in scope.L1_MATH + scope.L2_MATH if m[2] != "numeral"} - set(MATH_OUTCOME)
    assert not missing, missing
    assert set(ART_OUTCOME) <= set(scope.L1_ART + scope.L2_ART), set(ART_OUTCOME) - set(scope.L1_ART + scope.L2_ART)
    assert set(SUBITIZE) <= {m[0] for m in scope.L1_MATH + scope.L2_MATH}, SUBITIZE
    with open(os.path.join(out, "program.json"), "w", encoding="utf-8") as f:
        json.dump(doc, f, ensure_ascii=False, indent=1)
        f.write("\n")
    avail = sum(1 for w in index if w["available"])
    print(f"program.json: outcomes={len(doc['outcomes'])} habits={len(doc['habits'])} weeks available={avail}/72")
    return doc
