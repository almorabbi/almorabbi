#!/usr/bin/env python3
"""«روضة البيت» — النطاق والتتابع (مصدر الحقيقة الوحيد للسنتين).

يولّد هيكل كل أسبوع (skeleton) لمستويين × 36 أسبوعًا. كل ما هنا حتمي:
لا نص قرآني (مراجع سورة/آية فقط)، ولا نص من نموذج. النماذج تكتب لاحقًا
نشاط الوالد فوق هذا الهيكل، والمدقّق يطابق ما كتبته بهذا الهيكل.

usage: scope.py [--snap DIR] [--out DIR]   (يطبع ملخّصًا ويفشل إن اختلّ قيد)
"""
from __future__ import annotations

import argparse
import json
import os
import sys

import paths

WEEKS = 36
REVIEW_WEEKS = (6, 12, 18, 24, 30, 36)
TEACH_WEEKS = [w for w in range(1, WEEKS + 1) if w not in REVIEW_WEEKS]  # 30

SURAH_NAMES = {
    1: "الفاتحة", 93: "الضحى", 94: "الشرح", 95: "التين", 97: "القدر",
    99: "الزلزلة", 100: "العاديات", 101: "القارعة", 102: "التكاثر",
    103: "العصر", 104: "الهمزة", 105: "الفيل", 106: "قريش", 107: "الماعون",
    108: "الكوثر", 109: "الكافرون", 110: "النصر", 111: "المسد",
    112: "الإخلاص", 113: "الفلق", 114: "الناس",
}

# (سورة، عدد أسابيع الحفظ). المجموع = 30 أسبوع تعليم لكل مستوى.
QURAN_PLAN = {
    1: [(1, 4), (112, 2), (113, 3), (114, 3), (108, 1), (103, 2), (110, 2),
        (111, 3), (106, 2), (109, 3), (105, 3), (107, 2)],
    2: [(104, 3), (102, 3), (101, 4), (100, 4), (99, 4), (97, 3), (95, 3),
        (94, 3), (93, 3)],
}

# ---------------------------------------------------------------- العربية
LETTER_NAMES = {
    "أ": "الألف (الهمزة)", "ب": "الباء", "ت": "التاء", "ث": "الثاء",
    "ج": "الجيم", "ح": "الحاء", "خ": "الخاء", "د": "الدال", "ذ": "الذال",
    "ر": "الراء", "ز": "الزاي", "س": "السين", "ش": "الشين", "ص": "الصاد",
    "ض": "الضاد", "ط": "الطاء", "ظ": "الظاء", "ع": "العين", "غ": "الغين",
    "ف": "الفاء", "ق": "القاف", "ك": "الكاف", "ل": "اللام", "م": "الميم",
    "ن": "النون", "ه": "الهاء", "و": "الواو", "ي": "الياء",
}
# تسلسلنا الخاص للمستوى الأول: الأسهل نطقًا والأوضح شكلًا أولًا، والمتشابهات
# في الرسم لا تتجاور، وحروف الإطباق والحلق العسيرة آخرًا.
L1_LETTERS = list("أبملدنرسكوتفيهجشزعحقصطخثذغضظ")
LOOKALIKE = [set("بتثني"), set("جحخ"), set("دذ"), set("رز"), set("سش"),
             set("صض"), set("طظ"), set("عغ"), set("فق")]
HARD_LAST = set("صطخثذغضظ")  # تأتي في الثلث الأخير
NON_CONNECTING = list("أدذرزو")

FATHA, DAMMA, KASRA, SUKUN, SHADDA = "َ", "ُ", "ِ", "ْ", "ّ"

# المستوى الثاني: (عنوان، حروف التركيز، السمة الجديدة، السمات المسموحة للكلمات)
_A = ["fatha"]
_B = _A + ["kasra", "damma"]
_C0 = _B + ["madd_alif", "final_sukun", "lam_alif"]
_C = _C0 + ["madd_waw", "madd_ya"]
_D = _C + ["sukun", "taa_marbuta", "sight"]
_E = _D + ["tanween", "shadda", "al_qamari", "al_shamsi"]
_F = _E + ["hamza", "alif_maqsura", "lam_alif", "sentence_punct"]
L2_ARABIC = [
    ("الحروف بالفتحة: مجموعة (أ ب ت ث ن ي) وأشكالها في أول الكلمة ووسطها وآخرها", "أبتثني", "fatha", _A),
    ("الحروف بالفتحة: مجموعة (ج ح خ ع غ ه) وأشكالها", "جحخعغه", "fatha", _A),
    ("الحروف بالفتحة: مجموعة (د ذ ر ز و) والحروف التي لا تتصل بما بعدها", "دذرزو", "fatha", _A),
    ("الحروف بالفتحة: مجموعة (س ش ص ض ط ظ) وأشكالها", "سشصضطظ", "fatha", _A),
    ("الحروف بالفتحة: مجموعة (ف ق ك ل م) وقراءة كلمة من ثلاثة أحرف مفتوحة", "فقكلم", "fatha", _A),
    ("الكسرة: المقطع المكسور وكلمات تجمع الفتحة والكسرة", "", "kasra", _A + ["kasra"]),
    ("الضمة: المقطع المضموم وكلمات تجمع الحركات", "", "damma", _B),
    ("التمييز بين الحركات الثلاث سماعًا وقراءة", "", "damma", _B),
    ("قراءة كلمات من حرفين وثلاثة بالحركات الثلاث وكتابة مقاطعها", "", "damma", _B),
    ("ربط الكلمة المقروءة بمعناها (فعل يمثّله الطفل) ومراجعة أشكال الحروف", "", "damma", _B),
    ("مدّ الألف، والوقف على آخر الكلمة بالسكون", "", "madd_alif", _C0),
    ("مدّ الواو", "", "madd_waw", _C0 + ["madd_waw"]),
    ("مدّ الياء", "", "madd_ya", _C),
    ("التمييز بين الحركة القصيرة والمدّ", "", "madd_ya", _C),
    ("كلمات فيها أكثر من مدّ", "", "madd_ya", _C),
    ("السكون في وسط الكلمة", "", "sukun", _C + ["sukun"]),
    ("كلمات أطول فيها مقطع ساكن", "", "sukun", _C + ["sukun"]),
    ("التاء المربوطة والهاء في آخر الكلمة", "", "taa_marbuta", _C + ["sukun", "taa_marbuta"]),
    ("الكلمات البصرية الشائعة (هذا، هذه، أنا، هو، هي، في، من، إلى، على، مع)", "", "sight", _D),
    ("الجملة القصيرة من كلمتين وثلاث", "", "sight", _D),
    ("التنوين بأنواعه الثلاثة", "", "tanween", _D + ["tanween"]),
    ("الشدّة", "", "shadda", _D + ["tanween", "shadda"]),
    ("«ال» القمرية", "", "al_qamari", _D + ["tanween", "shadda", "al_qamari"]),
    ("«ال» الشمسية", "", "al_shamsi", _E),
    ("جمل اسمية وفعلية قصيرة مشكولة", "", "al_shamsi", _E),
    ("الهمزة في أول الكلمة وآخرها، والألف المقصورة، ولام ألف", "", "hamza", _F),
    ("نص قصير مشكول من ثلاث جمل وأسئلة فهم (من؟ ماذا؟ أين؟)", "", "sentence_punct", _F),
    ("النسخ والإملاء: كتابة الاسم، ونسخ جملة، وإملاء كلمات ثلاثية", "", "sentence_punct", _F),
    ("القراءة في المصحف: تعرّف كلمات من السور المحفوظة", "", "sentence_punct", _F),
    ("قراءة حرة لنص جديد وعلامتا النقطة والاستفهام", "", "sentence_punct", _F),
]
L2_ARABIC_UNITS = ["الحروف بالفتحة ووصلها", "الكسرة والضمة", "المدود والوقف",
                   "السكون والجملة الأولى", "التنوين والشدّة و«ال»", "الطلاقة والكتابة"]

L1_ARABIC_PRE = [
    ("الإصغاء للأصوات: أصوات البيت والطبيعة، وأول صوت في الكلمة", "pre_sounds"),
    ("خطوط ما قبل الكتابة (عمودي، أفقي، دائرة) ومسك القلم، ولعبة «بماذا تبدأ؟»", "pre_strokes"),
]

# ----------------------------------------------------------------- الحساب
# (المعرّف، العنوان، نوع ورقة العمل، معاملاتها) — الأرقام بالهندية (١٢٣) كما في مدارسنا.
L1_MATH = [
    ("sort_color_size", "التصنيف بحسب اللون والحجم", "sort", {}),
    ("match_one_to_one", "المطابقة واحدًا بواحد", "match_sets", {"max": 5}),
    ("more_less_visual", "أكثر وأقل بالنظر والمقابلة", "compare_sets", {"max": 5}),
    ("num_1_2", "العددان ١ و٢", "numeral", {"nums": [1, 2]}),
    ("num_3", "العدد ٣", "numeral", {"nums": [3], "count_to": 3}),
    ("num_4", "العدد ٤", "numeral", {"nums": [4], "count_to": 4}),
    ("num_5", "العدد ٥", "numeral", {"nums": [5], "count_to": 5}),
    ("num_0", "الصفر: لا شيء", "numeral", {"nums": [0], "count_to": 5}),
    ("compare_to_5", "المقارنة حتى ٥: أكثر، أقل، يساوي", "compare_sets", {"max": 5}),
    ("shapes_circle_square", "الدائرة والمربع", "shapes", {"shapes": ["circle", "square"]}),
    ("num_6", "العدد ٦", "numeral", {"nums": [6], "count_to": 6}),
    ("num_7", "العدد ٧", "numeral", {"nums": [7], "count_to": 7}),
    ("num_8", "العدد ٨", "numeral", {"nums": [8], "count_to": 8}),
    ("shapes_triangle_rect", "المثلث والمستطيل", "shapes", {"shapes": ["triangle", "rectangle"]}),
    ("pattern_ab", "النمط الثنائي (أ ب أ ب)", "pattern", {"unit": "AB"}),
    ("num_9", "العدد ٩", "numeral", {"nums": [9], "count_to": 9}),
    ("num_10", "العدد ١٠", "numeral", {"nums": [10], "count_to": 10}),
    ("count_match_10", "عدّ المجموعات حتى ١٠ ومطابقتها بالرقم", "count_match", {"max": 10}),
    ("compare_to_10", "المقارنة حتى ١٠", "compare_sets", {"max": 10}),
    ("order_1_10", "ترتيب الأعداد ١–١٠: قبل وبعد", "sequence", {"lo": 1, "hi": 10}),
    ("positions", "المواضع: فوق، تحت، بجانب، داخل، خارج، أمام، خلف", "positions", {}),
    ("length", "الطول: طويل وقصير، أطول وأقصر", "measure", {"attr": "length"}),
    ("weight_capacity", "ثقيل وخفيف، ممتلئ وفارغ", "measure", {"attr": "weight"}),
    ("compose_5", "تكوين العدد ٥ من جزأين", "bonds", {"total": 5}),
    ("count_to_20", "العدّ الشفهي حتى ٢٠", "sequence", {"lo": 1, "hi": 20}),
    ("ordinal", "الترتيب: الأول، الثاني، الثالث، الأخير", "ordinal", {}),
    ("pattern_aab", "أنماط (أ أ ب) و(أ ب ب)", "pattern", {"unit": "AAB"}),
    ("time_days", "أوقات اليوم، وأمس واليوم وغدًا، وأيام الأسبوع", "time", {}),
    ("one_more_less", "واحد أكثر وواحد أقل حتى ١٠", "one_more_less", {"max": 10}),
    ("data_sort_count", "نجمع ونصنّف ونعدّ ونقارن", "data", {"max": 6}),
]
L2_MATH = [
    ("review_0_10", "مراجعة الأعداد ٠–١٠ كتابةً وكميةً", "count_match", {"max": 10}),
    ("bonds_5", "روابط العدد ٥", "bonds", {"total": 5}),
    ("add_within_5", "الجمع ضمن ٥ بالأشياء", "add", {"max": 5}),
    ("sub_within_5", "الطرح ضمن ٥ بالأشياء", "sub", {"max": 5}),
    ("fluency_5", "السرعة والدقة في الجمع والطرح ضمن ٥", "addsub", {"max": 5}),
    ("num_11_13", "الأعداد ١١–١٣: عشرة وآحاد", "teen", {"nums": [11, 12, 13]}),
    ("num_14_16", "الأعداد ١٤–١٦", "teen", {"nums": [14, 15, 16]}),
    ("num_17_20", "الأعداد ١٧–٢٠", "teen", {"nums": [17, 18, 19, 20]}),
    ("compare_to_20", "مقارنة الأعداد وترتيبها حتى ٢٠", "compare_nums", {"max": 20}),
    ("number_line_20", "خط الأعداد حتى ٢٠: قبل، بعد، بين", "sequence", {"lo": 0, "hi": 20}),
    ("bonds_6_7", "روابط العددين ٦ و٧", "bonds", {"total": 7}),
    ("bonds_8_9", "روابط العددين ٨ و٩", "bonds", {"total": 9}),
    ("bonds_10", "روابط العدد ١٠ وإطار العشرة", "bonds", {"total": 10}),
    ("add_within_10", "الجمع ضمن ١٠ وعلامتا + و=", "add", {"max": 10}),
    ("sub_within_10", "الطرح ضمن ١٠ وعلامة −", "sub", {"max": 10}),
    ("word_problems", "مسائل من الحياة: جمع وطرح ضمن ١٠", "addsub", {"max": 10}),
    ("doubles", "الضِّعف: ١+١ حتى ٥+٥", "doubles", {"max": 5}),
    ("count_to_50", "العدّ حتى ٥٠ والعشرات", "sequence", {"lo": 1, "hi": 50}),
    ("count_to_100", "العدّ حتى ١٠٠ آحادًا وعشرات", "sequence", {"lo": 1, "hi": 100}),
    ("skip_count", "العدّ القفزي: اثنين اثنين، وخمسة خمسة", "skip", {"steps": [2, 5]}),
    ("shapes_3d", "المجسّمات: كرة، مكعب، أسطوانة، مخروط", "shapes", {"shapes": ["sphere", "cube", "cylinder", "cone"]}),
    ("shapes_2d_attrs", "صفات الأشكال: الأضلاع والزوايا، وتركيب شكل من أشكال", "shapes", {"shapes": ["circle", "square", "triangle", "rectangle"]}),
    ("measure_units", "القياس بوحدة غير قياسية (الشبر، المشبك)", "measure", {"attr": "length"}),
    ("weight_capacity2", "الوزن والسعة: أثقل وأخف، يسع أكثر ويسع أقل", "measure", {"attr": "weight"}),
    ("time_clock", "الوقت: أيام الأسبوع، الشهور، والساعة الكاملة", "time", {}),
    ("halves", "النصف والقسمة بالتساوي", "halves", {}),
    ("data_tally", "الجدول والتمثيل بالصور", "data", {"max": 10}),
    ("pattern_abc", "أنماط ثلاثية وأنماط تكبر", "pattern", {"unit": "ABC"}),
    ("missing_addend", "العدد الناقص في الجمع والطرح ضمن ١٠", "missing", {"max": 10}),
    ("problem_solving", "حل مسائل منوّعة ومراجعة الحساب", "addsub", {"max": 10}),
]

# ------------------------------------------------------- القصة والقيمة
L1_STORIES = [
    "abdullah_bismillah", "layla_star", "noor_clean", "fatima_parents", "maryam_toys",
    "badr_broken_toy", "kitten_kindness", "sarah_basil_sprout", "noura_sharing_box", "anbiya_nuh_young",
    "anbiya_yunus_young", "sira_abu_umair_young", "aisha_permission", "anbiya_sulayman_naml_young", "tamim_anger_volcano",
    "anbiya_ibrahim_nar_young", "sira_masjid_young", "khadija_neighbor", "anbiya_bayt_young", "saleh_bird",
    "anbiya_musa_tabut_young", "sira_jidh_young", "hope_sprout", "anbiya_musa_bahr_young", "bilal_forgiveness",
    "anbiya_yusuf_young", "sira_ghar_young", "salman_secret_trust", "anbiya_ayyub_young", "anbiya_zakariya_young",
]
L2_STORIES = [
    "omar_prayer", "yaseen_creation", "hamza_truth", "abdullah_bismillah", "fatima_parents",
    "anbiya_bayt_young", "sira_masjid_young", "noor_clean", "saleh_bird", "anbiya_nuh_young",
    "sira_ghar_young", "badr_broken_toy", "anbiya_ibrahim_nar_young", "khadija_neighbor", "anbiya_musa_tabut_young",
    "tamim_anger_volcano", "anbiya_musa_bahr_young", "aisha_permission", "sira_jidh_young", "noura_sharing_box",
    "anbiya_yusuf_young", "bilal_forgiveness", "anbiya_sulayman_naml_young", "salman_secret_trust", "anbiya_yunus_young",
    "hope_sprout", "anbiya_ayyub_young", "sira_abu_umair_young", "kitten_kindness", "anbiya_zakariya_young",
]

# -------------------------------------------------------------- العادات
# عادة لكل أسبوعين (تعريف ثم تثبيت). 15 لكل مستوى.
L1_HABITS = [
    ("handwashing", "غسل اليدين قبل الطعام وبعد الخلاء"),
    ("table_manners", "التسمية والأكل باليمين وآداب المائدة"),
    ("teeth", "تنظيف الأسنان صباحًا ومساءً"),
    ("toilet_hygiene", "النظافة بعد قضاء الحاجة"),
    ("tidy_toys", "إعادة الألعاب إلى مكانها"),
    ("sleep_routine", "روتين النوم المبكر"),
    ("greeting", "إلقاء السلام وردّه"),
    ("water_fruit", "شرب الماء وأكل الفاكهة والخضار"),
    ("dress_self", "لبس الملابس والحذاء وحده"),
    ("kind_words", "من فضلك، شكرًا، آسف"),
    ("cover_cough", "تغطية الفم عند العطاس والسعال وتنظيف الأنف"),
    ("ask_permission", "الاستئذان قبل الدخول وقبل الأخذ"),
    ("help_at_home", "المساعدة في عمل من أعمال البيت"),
    ("active_play", "الحركة واللعب في الخارج كل يوم"),
    ("screen_rule", "قاعدة الشاشة ووداعها بهدوء"),
]
L2_HABITS = [
    ("wudu_with_parent", "الوضوء مع الوالد خطوةً خطوة"),
    ("pray_beside_parent", "الوقوف للصلاة بجانب الوالدين"),
    ("make_bed", "ترتيب السرير والغرفة"),
    ("pack_bag", "تجهيز الأدوات والحقيبة قبل النوم"),
    ("body_care", "الاستحمام والعناية بالأظافر والشعر"),
    ("simple_meal", "إعداد وجبة صحية بسيطة مع الوالد"),
    ("listen_dont_interrupt", "الإصغاء وعدم المقاطعة"),
    ("weekly_sadaqa", "صدقة الأسبوع من صندوقه"),
    ("save_water_power", "حفظ الماء والكهرباء"),
    ("road_home_safety", "سلامة الطريق والبيت"),
    ("body_safety", "حدود جسدي وكلمة «لا»"),
    ("calm_down", "التهدئة عند الغضب"),
    ("daily_duty", "مسؤولية يومية ثابتة (نبتة أو مائدة)"),
    ("morning_routine", "روتين الصباح بلا تذكير"),
    ("bedtime_book", "كتاب قبل النوم كل ليلة"),
]

# ------------------------------------------------------ العلوم والعالم
L1_SCIENCE = [
    "جسمي وأعضاؤه", "حاسة البصر", "حاسة السمع", "حاسة اللمس", "حاستا الشم والذوق",
    "أسرتي وبيتي", "الحيوانات الأليفة", "حيوانات المزرعة", "الطيور", "الحشرات والنمل",
    "البذرة والنبتة", "الأشجار والثمار", "الماء من حولنا", "يطفو أم يغوص؟", "الهواء والريح",
    "الشمس والظل", "الليل والنهار", "القمر والنجوم", "الطقس: حار وبارد وممطر", "فصول السنة",
    "الطعام الصحي", "من أين يأتي طعامنا؟", "الألوان ومزجها", "خشن وناعم، صلب وليّن", "المغناطيس",
    "المهن وأصحابها", "وسائل النقل", "السلامة في البيت", "حيوانات البحر", "نحافظ على ما خلق الله",
]
L2_SCIENCE = [
    "أعضاء جسمي من الداخل: القلب والرئتان", "العظام والعضلات", "الأسنان والجراثيم", "الحواس الخمس تعمل معًا", "الغذاء المتوازن",
    "دورة حياة النبات", "أجزاء النبتة وحاجاتها", "دورة حياة الفراشة", "دورة حياة الدجاجة", "تصنيف الحيوانات",
    "مساكن الحيوانات: صحراء وبحر وغابة", "الماء: سائل وثلج وبخار", "دورة المطر", "الهواء حولنا", "المواد: خشب ومعدن وبلاستيك وزجاج",
    "الضوء والظل", "الصوت والاهتزاز", "المغناطيس وما يجذبه", "الدفع والسحب والمنحدر", "العجلة والآلات البسيطة",
    "الأرض: يابسة وماء", "الشمس والأرض: الليل والنهار", "أوجه القمر والشهر الهجري", "الفصول الأربعة والطقس", "خريطة بيتي وحيّي",
    "بلدي ومكة والمدينة على الخريطة", "المسجد والسوق والمستشفى", "لا إسراف: نعيد الاستعمال", "التجربة العلمية: أتوقّع وأجرّب وأسجّل", "معرض ما تعلّمته",
]

# ----------------------------------------------------------- الإنجليزية
L1_ENGLISH = [
    ("greetings", ["hello", "goodbye", "yes", "no", "please"]), ("my_name", ["I", "my", "name", "boy", "girl"]),
    ("colors1", ["red", "blue", "green", "yellow"]), ("colors2", ["black", "white", "orange", "pink"]),
    ("numbers_1_5", ["one", "two", "three", "four", "five"]), ("numbers_6_10", ["six", "seven", "eight", "nine", "ten"]),
    ("family", ["mother", "father", "sister", "brother", "baby"]), ("body1", ["head", "hand", "foot", "eye", "ear"]),
    ("body2", ["nose", "mouth", "hair", "arm", "leg"]), ("pets", ["cat", "bird", "fish", "rabbit"]),
    ("farm", ["cow", "sheep", "goat", "hen", "horse"]), ("fruits", ["apple", "banana", "orange", "date", "grape"]),
    ("food", ["bread", "milk", "water", "egg", "rice"]), ("home", ["house", "door", "window", "room", "bed"]),
    ("toys", ["ball", "car", "doll", "blocks", "kite"]), ("clothes", ["shirt", "shoes", "hat", "socks", "dress"]),
    ("actions1", ["sit", "stand", "run", "jump", "stop"]), ("actions2", ["eat", "drink", "sleep", "wash", "open"]),
    ("sky", ["sun", "moon", "star", "sky", "cloud"]), ("weather", ["hot", "cold", "rain", "wind"]),
    ("shapes", ["circle", "square", "triangle", "star"]), ("sizes", ["big", "small", "long", "short"]),
    ("nature", ["tree", "flower", "sea", "sand", "rock"]), ("kitchen", ["cup", "spoon", "plate", "table", "chair"]),
    ("school_things", ["book", "pen", "bag", "paper", "desk"]), ("feelings", ["happy", "sad", "angry", "tired"]),
    ("transport", ["bus", "train", "plane", "boat", "bike"]), ("wild_animals", ["lion", "camel", "elephant", "monkey"]),
    ("times", ["day", "night", "morning", "today"]), ("review_song", ["thank you", "good", "friend", "play"]),
]
L2_ENGLISH_EXTRA = [
    ("numbers_11_20", ["eleven", "twelve", "twenty"]), ("this_is", ["this", "is", "a", "my"]),
    ("i_can", ["I can", "I like", "I have"]), ("review_all", ["alphabet", "word", "read", "write"]),
]
L2_ENGLISH_LETTERS = {
    "A": ["apple", "ant"], "B": ["ball", "bed"], "C": ["cat", "cup"], "D": ["door", "date"],
    "E": ["egg", "elephant"], "F": ["fish", "foot"], "G": ["goat", "grape"], "H": ["hat", "hand"],
    "I": ["ink", "insect"], "J": ["jam", "jug"], "K": ["kite", "key"], "L": ["lion", "leg"],
    "M": ["moon", "milk"], "N": ["nose", "nest"], "O": ["orange", "ox"], "P": ["pen", "plate"],
    "Q": ["queen", "quiet"], "R": ["rain", "rabbit"], "S": ["sun", "sea"], "T": ["tree", "table"],
    "U": ["up", "umbrella"], "V": ["van", "vase"], "W": ["water", "window"], "X": ["box", "fox"],
    "Y": ["yellow", "yes"], "Z": ["zebra", "zero"],
}

# -------------------------------------------------------- الفن والحركة
L1_ART = [
    "خطوط عمودية وأفقية بالإصبع والفرشاة", "دوائر ولفّات بالطباشير", "تمزيق الورق ولصقه", "عجين: كرات وثعابين", "تلوين داخل حدود واسعة",
    "القصّ بالمقص على خط مستقيم", "نظم الخرز والمكرونة", "المشي على خط والتوازن", "رمي الكرة والتقاطها", "الطباعة بالخضار والإسفنج",
    "خطوط مائلة ومتعرّجة", "رسم الشمس والبيت والشجرة", "طيّ الورق طيّة وطيّتين", "القفز والحجل", "اللصق والتركيب (كولاج الورق)",
    "رسم الأشكال: دائرة ومربع ومثلث", "مشابك الغسيل والملاقط", "بناء برج وجسر بالمكعبات", "الرسم بالماء والألوان المائية", "ألعاب الظل باليدين",
    "قصّ منحنيات وأشكال", "تشكيل الحروف بالعجين", "سباق الحواجز في البيت", "صنع بطاقة هدية", "التلوين الدقيق والتظليل",
    "نسيج الورق البسيط", "رسم ما أراه في الخارج", "الكرة بالقدم والتصويب", "مجسّم من علب فارغة", "معرض أعمالي",
]
L2_ART = [
    "مسكة القلم الثلاثية وخطوط دقيقة", "رسم بالمسطرة وتوصيل النقاط", "قصّ أشكال مركّبة ولصقها", "طيّ ورق: قارب وطائرة", "زخرفة هندسية بسيطة بالتكرار",
    "رسم نبتة من الطبيعة", "نموذج بالعجين: حيوان ومسكنه", "نطّ الحبل والتوازن على قدم", "تنطيط الكرة والتمرير", "الخياطة ببطاقة مثقوبة",
    "خط عربي: نسخ كلمة بقلم عريض", "ألوان أساسية وثانوية", "صنع كتاب صغير مطويّ", "سباق تتابع وألعاب جماعية", "مجسّم دورة حياة",
    "رسم خريطة غرفتي", "التطريز الورقي ونسج الخيوط", "بناء جسر يحمل وزنًا", "الرسم بالملاحظة: فاكهة أمامي", "مسرح الظل",
    "لوحة فسيفساء من الورق", "تصميم بطاقة عيد بزخرفة", "تمارين القوة والمرونة", "طائرة ورقية أو مروحة", "رسم قصة في ثلاث لوحات",
    "تشكيل الأرقام والحروف بالأسلاك", "رسم السماء ليلًا", "ألعاب التصويب والدقة", "مجسّم حيّي من الكرتون", "معرض السنة",
]


# ------------------------------------------------------------------ أدوات
def fail(msg: str) -> None:
    sys.exit(f"scope: FAIL: {msg}")


def split_ayat(n_ayat: int, parts: int) -> list[tuple[int, int]]:
    """يقسم آيات السورة على أسابيعها بأقرب ما يكون للتساوي، آيات كاملة."""
    base, extra = divmod(n_ayat, parts)
    out, start = [], 1
    for i in range(parts):
        size = base + (1 if i < extra else 0)
        out.append((start, start + size - 1))
        start += size
    return out


def quran_schedule(level: int, ayah_counts: dict[int, int]) -> dict[int, dict]:
    plan = QURAN_PLAN[level]
    if sum(w for _, w in plan) != len(TEACH_WEEKS):
        fail(f"quran weeks L{level} != {len(TEACH_WEEKS)}")
    sched, it = {}, iter(TEACH_WEEKS)
    done: list[int] = [] if level == 1 else [s for s, _ in QURAN_PLAN[1]]
    for surah, weeks in plan:
        n = ayah_counts[surah]
        if weeks > n:
            fail(f"surah {surah}: weeks > ayat")
        chunks = split_ayat(n, weeks)
        for i, (a, b) in enumerate(chunks):
            w = next(it)
            sched[w] = {"new": {"surah": surah, "name": SURAH_NAMES[surah], "from": a, "to": b,
                                "completes_surah": i == len(chunks) - 1,
                                "so_far": {"from": 1, "to": b}},
                        "known": list(done)}
        done.append(surah)
    for w in REVIEW_WEEKS:
        known = []
        for tw in TEACH_WEEKS:
            if tw < w and sched[tw]["new"]["completes_surah"]:
                known.append(sched[tw]["new"]["surah"])
        prev = [s for s, _ in QURAN_PLAN[1]] if level == 2 else []
        sched[w] = {"new": None, "known": prev + known}
    return sched


def review_rotation(known: list[int], week: int, day: int, k: int = 1) -> list[int]:
    """مراجعة متباعدة بسيطة: الأحدث يتكرر أكثر، والأقدم يدور."""
    if not known:
        return []
    recent, old = known[-2:], known[:-2]
    picks = []
    if day % 2 == 1 or not old:
        picks.append(recent[(week + day) % len(recent)])
    else:
        picks.append(old[(week * 4 + day) % len(old)])
    if k > 1 and old:
        extra = old[(week * 7 + day * 3) % len(old)]
        if extra not in picks:
            picks.append(extra)
    return picks


def check_letters() -> None:
    if sorted(L1_LETTERS) != sorted(LETTER_NAMES) or len(set(L1_LETTERS)) != 28:
        fail("L1 letters are not exactly the 28")
    for a, b in zip(L1_LETTERS, L1_LETTERS[1:]):
        if any(a in g and b in g for g in LOOKALIKE):
            fail(f"lookalike letters adjacent: {a} {b}")
    third = L1_LETTERS[: len(L1_LETTERS) * 2 // 3]
    early_hard = [c for c in third if c in HARD_LAST]
    if early_hard:
        fail(f"hard letters too early: {early_hard}")
    grouped = "".join(g for _, g, _, _ in L2_ARABIC[:5])
    if sorted(grouped.replace("أ", "أ")) != sorted(LETTER_NAMES):
        fail("L2 unit A groups do not cover the 28 letters exactly once")
    seen: list[str] = []
    for title, _, new, allowed in L2_ARABIC:
        if new not in allowed:
            fail(f"L2 arabic: new feature {new} not allowed in '{title}'")
        if not set(seen) <= set(allowed):
            fail(f"L2 arabic: features regress at '{title}'")
        seen = list(allowed)


def check_lists() -> None:
    n = len(TEACH_WEEKS)
    for name, lst in [("L1_MATH", L1_MATH), ("L2_MATH", L2_MATH), ("L1_STORIES", L1_STORIES),
                      ("L2_STORIES", L2_STORIES), ("L1_SCIENCE", L1_SCIENCE), ("L2_SCIENCE", L2_SCIENCE),
                      ("L1_ENGLISH", L1_ENGLISH), ("L1_ART", L1_ART), ("L2_ART", L2_ART),
                      ("L2_ARABIC", L2_ARABIC)]:
        if len(lst) != n:
            fail(f"{name}: {len(lst)} != {n}")
    for name, lst in [("L1_HABITS", L1_HABITS), ("L2_HABITS", L2_HABITS)]:
        if len(lst) * 2 != n:
            fail(f"{name}: {len(lst)}*2 != {n}")
    if len(L2_ENGLISH_LETTERS) != 26 or len(L2_ENGLISH_LETTERS) + len(L2_ENGLISH_EXTRA) != n:
        fail("L2 english != 30")
    for letter, words in L2_ENGLISH_LETTERS.items():
        for wd in words:
            if letter.lower() not in wd.lower():
                fail(f"english word {wd} lacks letter {letter}")
            if letter != "X" and not wd.lower().startswith(letter.lower()):
                fail(f"english word {wd} does not start with {letter}")
    for name, lst in [("L1_STORIES", L1_STORIES), ("L1_SCIENCE", L1_SCIENCE), ("L2_SCIENCE", L2_SCIENCE),
                      ("L1_ART", L1_ART), ("L2_ART", L2_ART), ("L2_STORIES", L2_STORIES)]:
        if len(set(lst)) != len(lst):
            fail(f"{name}: duplicates")
    ids = [m[0] for m in L1_MATH + L2_MATH]
    if len(set(ids)) != len(ids):
        fail("math ids duplicate")


def build(snap: str | None = None) -> dict[str, dict]:
    snap = str(snap or paths.APP)
    check_letters()
    check_lists()
    quran = json.load(open(os.path.join(snap, "mobile/assets/data/quran.json"), encoding="utf-8"))
    ayah_counts = {int(k): len(v) for k, v in quran.items()}
    stories_raw = json.load(open(os.path.join(snap, "mobile/assets/data/stories.json"), encoding="utf-8"))
    stories_raw = stories_raw if isinstance(stories_raw, list) else stories_raw["stories"]
    stories = {s["id"]: s for s in stories_raw}
    for sid in L1_STORIES + L2_STORIES:
        if sid not in stories:
            fail(f"story id not in app data: {sid}")
        if stories[sid]["ageGroup"] == "7-12 سنة":
            fail(f"story {sid} is for 7-12")

    out: dict[str, dict] = {}
    for level in (1, 2):
        qs = quran_schedule(level, ayah_counts)
        math = L1_MATH if level == 1 else L2_MATH
        story_ids = L1_STORIES if level == 1 else L2_STORIES
        habits = L1_HABITS if level == 1 else L2_HABITS
        science = L1_SCIENCE if level == 1 else L2_SCIENCE
        art = L1_ART if level == 1 else L2_ART
        letters_done: list[str] = []
        for w in range(1, WEEKS + 1):
            unit = (w - 1) // 6 + 1
            wid = f"kg{level}-w{w:02d}"
            base = {"id": wid, "level": level, "week": w, "unit": unit,
                    "kind": "review" if w in REVIEW_WEEKS else "teach"}
            q = qs[w]
            days = []
            for d in range(1, 6):
                if q["new"] is None:
                    mode = "tasmee_all" if d == 5 else "review_game"
                elif d <= 3:
                    mode = "listen_repeat"
                elif d == 4:
                    mode = "join_recite"
                else:
                    mode = "tasmee"
                days.append({"day": d, "mode": mode,
                             "review": review_rotation(q["known"], w, d, k=2 if level == 2 else 1)})
            base["quran"] = {"new": q["new"], "known": q["known"], "days": days}
            if base["kind"] == "review":
                base["covers_weeks"] = [x for x in range(w - 5, w)]
                out[wid] = base
                continue
            i = TEACH_WEEKS.index(w)
            st = stories[story_ids[i]]
            base["story"] = {"id": st["id"], "title": st["title"], "value": st["category"],
                             "revisit": level == 2 and st["id"] in L1_STORIES}
            hid, htitle = habits[i // 2]
            base["habit"] = {"id": hid, "title": htitle, "phase": "intro" if i % 2 == 0 else "consolidate"}
            if level == 1:
                if i < 2:
                    title, stage = L1_ARABIC_PRE[i]
                    base["arabic"] = {"stage": stage, "title": title}
                else:
                    ch = L1_LETTERS[i - 2]
                    base["arabic"] = {"stage": "letter", "letter": ch, "name": LETTER_NAMES[ch],
                                      "sound": ("أَ" if ch == "أ" else ch + FATHA),
                                      "title": f"حرف {LETTER_NAMES[ch]}: صوته وشكله",
                                      "review_letters": letters_done[-3:],
                                      "known_letters": list(letters_done)}
                    letters_done.append(ch)
            else:
                title, group, new, allowed = L2_ARABIC[i]
                base["arabic"] = {"stage": "reading", "title": title, "unit_title": L2_ARABIC_UNITS[unit - 1],
                                  "letters": list(group), "new_feature": new, "features_allowed": allowed}
            mid, mtitle, wtype, params = math[i]
            base["math"] = {"id": mid, "title": mtitle, "worksheet": {"type": wtype, "params": params}}
            base["science"] = {"title": science[i]}
            if level == 1:
                eid, words = L1_ENGLISH[i]
                base["english"] = {"mode": "oral", "id": eid, "words": words}
            elif i < 26:
                letter = sorted(L2_ENGLISH_LETTERS)[i]
                base["english"] = {"mode": "letter", "letter": letter, "words": L2_ENGLISH_LETTERS[letter]}
            else:
                eid, words = L2_ENGLISH_EXTRA[i - 26]
                base["english"] = {"mode": "oral", "id": eid, "words": words}
            base["art"] = {"title": art[i]}
            base["rotation"] = (["science", "english", "art", "science"] if level == 1
                                else ["science", "english", "art", "english"])
            out[wid] = base
    return out


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--snap", default=str(paths.APP))
    ap.add_argument("--out", default=str(paths.DATA / "skeleton"))
    a = ap.parse_args()
    weeks = build(a.snap)
    os.makedirs(a.out, exist_ok=True)
    for wid, data in weeks.items():
        with open(os.path.join(a.out, wid + ".json"), "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=1)
    teach = sum(1 for v in weeks.values() if v["kind"] == "teach")
    print(f"weeks={len(weeks)} teach={teach} review={len(weeks) - teach}")
    for level in (1, 2):
        surahs = [SURAH_NAMES[s] for s, _ in QURAN_PLAN[level]]
        print(f"L{level} quran ({len(surahs)}): " + "، ".join(surahs))
    print("L1 letters: " + " ".join(L1_LETTERS))


if __name__ == "__main__":
    main()
