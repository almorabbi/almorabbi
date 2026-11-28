#!/usr/bin/env python3
"""بنوك الكلمات: GLM يقترح، والسكربت يفحص، والمراجعة البشرية تختار."""
from __future__ import annotations

import json
import os
import sys

import arabic
import glmcall
import paths
import scope
from arabic import FATHA  # noqa: F401

HERE = str(paths.DATA)
ALL = {"fatha", "kasra", "damma", "madd_alif", "madd_waw", "madd_ya", "final_sukun", "sukun",
       "taa_marbuta", "shadda", "hamza", "alif_maqsura", "lam_alif"}

L1_PROMPT = """لكل حرف من الحروف الآتية اكتب ٧ كلمات عربية فصيحة تبدأ بهذا الحرف ويعرفها طفل في الرابعة من عمره (اسم محسوس: حيوان، طعام، شيء في البيت، جزء من الجسم، شيء في الطبيعة، لعبة، لباس).

الشروط:
- اسم مفرد نكرة بلا «ال»، من ٣ إلى ٥ أحرف.
- تشكيل كامل صحيح لكل حرف، والحرف الأخير ساكن للوقف (مثل: بَابْ، قَلَمْ، أَرْنَبْ). التاء المربوطة في الآخر تُترك بلا علامة (مثل: بَطَّة، وَرْدَة). حروف المد (ا، و، ي) لا علامة عليها.
- خمس كلمات على الأقل يكون حرفها الأول مفتوحًا.
- لا أسماء أشخاص ولا بلدان، ولا ألفاظ دينية (لا أسماء أنبياء ولا عبادات ولا أسماء الله الحسنى)، ولا كلمات مخيفة أو غير لائقة، ولا كلمات عامية أو أعجمية حديثة.
- حرف الهمزة «أ»: كلمات أولها همزة قطع (أَرْنَبْ، أَسَدْ).
- لا تكرر كلمة في القائمة كلها.

الحروف: {letters}

أعد JSON فقط بلا أي شرح، مفاتيحه الحروف نفسها وقيمه قوائم الكلمات."""


def l1words() -> None:
    letters = scope.L1_LETTERS
    data = {}
    os.makedirs(os.path.join(HERE, "banks/raw"), exist_ok=True)
    for n, part in enumerate((letters[:10], letters[10:19], letters[19:])):
        cache = os.path.join(HERE, f"banks/raw/l1words_{n}.txt")
        if not os.path.exists(cache):
            raw = glmcall.ask(L1_PROMPT.replace("{letters}", " ".join(part)), tag="l1words", max_tokens=24000)
            open(cache, "w", encoding="utf-8").write(raw)
        data.update(glmcall.extract_json(open(cache, encoding="utf-8").read()))
    seen: set[str] = set()
    out, rejects = {}, []
    for ch in letters:
        good = []
        for w in data.get(ch, []):
            w = w.strip()
            bare = arabic.strip_marks(w)
            probs = arabic.check_word(w, ALL)
            if bare[:1] != ch:
                probs.append("wrong first letter")
            if not 3 <= len(bare) <= 5:
                probs.append("length")
            if bare.startswith("ال"):
                probs.append("has ال")
            try:
                tk = arabic.tokens(w)
                if not (arabic.SUKUN in tk[-1][1] or tk[-1][0] in "ةاىوي"):
                    probs.append("last letter not sukun")
            except ValueError:
                pass
            if bare in seen:
                probs.append("duplicate")
            if probs:
                rejects.append((ch, w, probs))
            else:
                seen.add(bare)
                good.append(w)
        out[ch] = good
    json.dump(out, open(os.path.join(HERE, "banks/l1_words_candidates.json"), "w", encoding="utf-8"),
              ensure_ascii=False, indent=1)
    for ch in letters:
        print(ch, len(out[ch]), " ".join(out[ch]))
    print("rejected:", len(rejects))
    for r in rejects:
        print("  ", r[0], r[1], r[2])




# ----------------------------------------------------------------- المستوى الثاني
FEATURE_AR = {
    "fatha": "الفتحة", "kasra": "الكسرة", "damma": "الضمة",
    "madd_alif": "مدّ الألف (فتحة بعدها ألف بلا علامة)", "madd_waw": "مدّ الواو (ضمة بعدها واو بلا علامة)",
    "madd_ya": "مدّ الياء (كسرة بعدها ياء بلا علامة)", "final_sukun": "السكون على آخر الكلمة للوقف",
    "sukun": "السكون وسط الكلمة", "taa_marbuta": "التاء المربوطة في الآخر (بلا علامة قبل درس التنوين)",
    "sight": "الكلمات البصرية: هَذَا هَذِهِ أَنَا هُوَ هِيَ فِي مِنْ إِلَى عَلَى مَعَ لَا مَا يَا",
    "tanween": "التنوين", "shadda": "الشدّة مع حركتها", "al_qamari": "«ال» القمرية (لام ساكنة: الْقَمَرُ)",
    "al_shamsi": "«ال» الشمسية (لام بلا علامة بعدها حرف مشدّد: الشَّمْسُ)", "hamza": "الهمزة بأشكالها",
    "alif_maqsura": "الألف المقصورة", "lam_alif": "لام ألف", "sentence_punct": "النقطة وعلامة الاستفهام",
}
# أمثلة صحيحة لكل أسبوع (كتبتها يدويًا) تثبّت النمط المطلوب.
HINTS = [
    ("كَتَبَ، ثَبَتَ، نَبَتَ", "أفعال ماضية ثلاثية كل حروفها مفتوحة", 0, 0),
    ("جَلَسَ، خَرَجَ، فَتَحَ", "أفعال ماضية ثلاثية كل حروفها مفتوحة", 0, 0),
    ("ذَهَبَ، زَرَعَ، وَرَدَ", "أفعال ماضية ثلاثية كل حروفها مفتوحة", 0, 0),
    ("صَبَرَ، طَلَعَ، شَكَرَ", "أفعال ماضية ثلاثية كل حروفها مفتوحة", 0, 0),
    ("أَكَلَ، حَمَلَ، قَفَلَ", "أفعال ماضية ثلاثية كل حروفها مفتوحة", 0, 0),
    ("سَمِعَ، شَرِبَ، لَعِبَ، بِهِ", "أفعال على وزن فَعِلَ وكلمات من حرفين، بالفتحة والكسرة فقط", 0, 0),
    ("كَبُرَ، حَسُنَ، كُتِبَ، لَهُ", "أفعال على وزن فَعُلَ وفُعِلَ وكلمات من حرفين", 0, 0),
    ("فَهِمَ، رُسِمَ، بَعُدَ، لَكَ", "كلمات تتنوّع فيها الحركات الثلاث", 0, 0),
    ("حَفِظَ، قَرُبَ، فُتِحَ، مَعَهُ", "كلمات من حرفين وثلاثة بالحركات الثلاث", 0, 0),
    ("رَكِبَ، ضَحِكَ، قَفَزَ، سَبَحَ", "أفعال يستطيع الطفل تمثيلها بحركة", 0, 0),
    ("قَالَ، نَامَ، بَابْ، دَارْ، كِتَابْ", "في كل كلمة مدّ ألف، والاسم يُسكَّن آخره", 0, 0),
    ("نُورْ، تُوتْ، سُورْ، خَرُوفْ", "في كل كلمة مدّ واو، والاسم يُسكَّن آخره", 0, 0),
    ("فِيلْ، عِيدْ، سَرِيرْ، كَبِيرْ", "في كل كلمة مدّ ياء، والاسم يُسكَّن آخره", 0, 0),
    ("جَمَلْ، جَمَالْ، سَمَكْ، سَمِيكْ", "أزواج تتقابل فيها الحركة القصيرة والمدّ، وكلمات فيها مدّ واحد", 0, 0),
    ("كِتَابِي، حَلِيبْ، سَلَامْ، دَارِي", "في كل كلمة مدّان أو مدّ وياء المتكلم", 0, 0),
    ("بِنْتْ، كَلْبْ، قَلْبْ، شَمْسْ، بَيْتْ", "أسماء فيها حرف ساكن في الوسط", 0, 0),
    ("مَسْجِدْ، مَكْتَبْ، مَلْعَبْ، أَرْنَبْ، دَفْتَرْ", "أسماء من أربعة أحرف أو خمسة فيها مقطع ساكن", 0, 0),
    ("مَدْرَسَة، شَجَرَة، وَرْدَة، سَاعَة، غُرْفَة", "أسماء آخرها تاء مربوطة", 0, 0),
    ("هَذَا، هَذِهِ، أَنَا، هُوَ، هِيَ، فِي، مِنْ، إِلَى، عَلَى، مَعَ", "الكلمات البصرية العشر كلها ثم أسماء بسيطة", 4, 0),
    ("بَابَا يَكْتُبُ. | مَامَا تَطْبُخُ. | أَنَا أَلْعَبُ بِكُرَتِي. | هَذَا بَيْتِي.", "أفعال مضارعة مرفوعة وأسماء مضافة لياء المتكلم (لا تنوين ولا «ال» بعد)", 5, 0),
    ("كِتَابٌ، قَلَمٌ، وَرْدَةٌ، كِتَابًا، بَيْتٍ", "أسماء منوّنة بالأنواع الثلاثة", 4, 0),
    ("سُكَّرٌ، سُلَّمٌ، جَدِّي، حَمَّامٌ، رُمَّانٌ", "في كل كلمة حرف مشدّد", 4, 0),
    ("الْقَمَرُ، الْبَابُ، الْوَلَدُ، الْكِتَابُ", "أسماء معرّفة بـ«ال» القمرية", 4, 0),
    ("الشَّمْسُ، النُّورُ، الدَّارُ، السَّمَكُ", "أسماء معرّفة بـ«ال» الشمسية", 4, 0),
    ("الْوَلَدُ يَلْعَبُ فِي الْبَيْتِ. | الشَّمْسُ كَبِيرَةٌ. | شَرِبَ الطِّفْلُ الْحَلِيبَ.", "كلمات الجمل، والتركيز على الجمل", 6, 0),
    ("مَاءٌ، سَمَاءٌ، قَرَأَ، فَأْرٌ، عَلَى، مَشَى، لَا", "كلمات فيها همزة أو ألف مقصورة أو لام ألف", 4, 0),
    ("فِي الْحَدِيقَةِ شَجَرَةٌ كَبِيرَةٌ.", "كلمات النص، والتركيز على النص القصير", 3, 1),
    ("قَلَمٌ، بَابٌ، كَتَبَ، دَرَسَ", "كلمات ثلاثية سهلة الإملاء وجمل قصيرة للنسخ", 4, 0),
    ("نُورٌ، عِلْمٌ، كِتَابٌ، قَلَمٌ", "كلمات مراجعة عامة من كل ما سبق (ليست آيات ولا عبارات دينية)", 4, 0),
    ("ذَهَبَ الْوَلَدُ إِلَى الْحَدِيقَةِ. مَاذَا رَأَى؟", "كلمات النص، ونص جديد فيه نقطة وعلامة استفهام", 3, 1),
]

L2_PROMPT = """أنت تعدّ قائمة «كلمات القراءة» لطفل في السادسة يتعلّم قراءة العربية المشكولة، في درس: «{title}».

اكتب {nwords} كلمة عربية فصيحة شائعة يعرف الطفل معناها، مشكولة تشكيلًا كاملًا صحيحًا.
نمط الأسبوع: {pattern}. أمثلة صحيحة على النمط: {examples}
{group}
القيود الإملائية (تُفحص آليًا، والكلمة المخالفة تُرفض):
- المسموح في الكلمة فقط: {allowed}.
- غير المسموح إطلاقًا: {banned}.
- كل حرف عليه حركته أو سكونه، إلا حروف المدّ (ا، و، ي) فلا علامة عليها.
- {final_rule}
- لا «ال» التعريف إلا إن ذُكرت في المسموح. لا همزة وصل في أول الكلمة (مثل: اسم، ابن).
- لا أسماء أشخاص ولا ألفاظ دينية (لا أسماء الله ولا الأنبياء ولا العبادات)، ولا كلمات مخيفة أو غير لائقة لطفل.
- لا تكرر كلمة، وتأكد من صحة كل حركة كما في المعجم.
{sent}
أعد JSON فقط: {schema}"""


def l2_prompt(i: int) -> str:
    title, group, new, allowed = scope.L2_ARABIC[i]
    examples, pattern, nsent, has_text = HINTS[i]
    every = ["fatha", "kasra", "damma", "madd_alif", "madd_waw", "madd_ya", "final_sukun", "sukun", "taa_marbuta",
             "tanween", "shadda", "al_qamari", "al_shamsi", "hamza", "alif_maqsura"]
    banned = [FEATURE_AR[f] for f in every if f not in allowed] or ["لا شيء"]
    final_rule = ("الاسم المفرد يُنوَّن أو يُعرَّف، والفعل بحركته." if "tanween" in allowed else
                  "الاسم يُسكَّن حرفه الأخير للوقف (بَابْ)، والفعل الماضي آخره مفتوح." if "final_sukun" in allowed else
                  "الحرف الأخير متحرك (أفعال ماضية أو كلمات من حرفين).")
    sent, schema = "", '{"words": ["..."]}'
    if nsent:
        sent = (f"\nواكتب أيضًا {nsent} جمل قصيرة (كلمتان إلى أربع) مشكولة كاملًا، كل كلمة فيها تلتزم القيود نفسها، "
                "وتنتهي بنقطة. الجمل عن حياة الطفل اليومية.\n")
        schema = '{"words": ["..."], "sentences": ["..."]}'
    if has_text:
        sent += ("واكتب نصًّا قصيرًا من ثلاث جمل مترابطة مشكولة كاملًا بالقيود نفسها، بعنوان من كلمتين، "
                 "وثلاثة أسئلة فهم غير مشكولة (من؟ ماذا؟ أين؟) جوابها في النص.\n")
        schema = '{"words": ["..."], "sentences": ["..."], "text": {"title": "..", "sentences": ["..", "..", ".."], "questions": ["..", "..", ".."]}}'
    grp = f"حروف التركيز: {'، '.join(group)} — في كل كلمة حرف واحد منها على الأقل.\n" if group else ""
    return (L2_PROMPT.replace("{title}", title).replace("{nwords}", "١٦").replace("{pattern}", pattern)
            .replace("{examples}", examples).replace("{group}", grp)
            .replace("{allowed}", "، ".join(FEATURE_AR[f] for f in allowed if f != "sentence_punct"))
            .replace("{banned}", "، ".join(banned)).replace("{final_rule}", final_rule)
            .replace("{sent}", sent).replace("{schema}", schema))


def check_sentence(s: str, allowed: set[str]) -> list[str]:
    probs = []
    for tok in s.replace(".", " ").replace("؟", " ").replace("،", " ").split():
        p = arabic.check_word(tok, allowed)
        if p:
            probs.append(f"{tok}: {'; '.join(p)}")
    return probs


def l2words(only: list[int] | None = None) -> None:
    from concurrent.futures import ThreadPoolExecutor
    os.makedirs(os.path.join(HERE, "banks/raw"), exist_ok=True)
    idxs = only or list(range(len(scope.L2_ARABIC)))

    def one(i: int):
        cache = os.path.join(HERE, f"banks/raw/l2words_{i:02d}.txt")
        if not os.path.exists(cache):
            raw = glmcall.ask(l2_prompt(i), tag=f"l2words{i:02d}", max_tokens=24000)
            open(cache, "w", encoding="utf-8").write(raw)
        return i, glmcall.extract_json(open(cache, encoding="utf-8").read())

    with ThreadPoolExecutor(3) as ex:
        results = dict(ex.map(one, idxs))
    out = {}
    for i in idxs:
        data = results[i]
        title, group, new, allowed = scope.L2_ARABIC[i]
        al = set(allowed)
        wid = f"kg2-w{scope.TEACH_WEEKS[i]:02d}"
        good, bad, seen = [], [], set()
        for w in data.get("words", []):
            w = w.strip()
            p = arabic.check_word(w, al)
            bare = arabic.strip_marks(w)
            if group and not (set(bare) & set(group)) and not p:
                p = ["no focus letter"]
            if bare in seen:
                p = p + ["duplicate"]
            seen.add(bare)
            (bad if p else good).append((w, p))
        sents = [(s, check_sentence(s, al)) for s in data.get("sentences", [])]
        text = data.get("text")
        tprob = []
        if text:
            for s in text.get("sentences", []):
                tprob += check_sentence(s, al)
        out[wid] = {"title": title, "new": new, "good": [w for w, _ in good], "bad": bad,
                    "sentences": sents, "text": text, "text_problems": tprob}
        print(f"\n{wid} [{new}] {title}")
        print("  ✓", " ".join(w for w, _ in good))
        for w, p in bad:
            print("  ✗", w, "—", "; ".join(p))
        for s, p in sents:
            print("  " + ("✓" if not p else "✗"), s, ("— " + " | ".join(p)) if p else "")
        if text:
            print("  نص:", text.get("title"), "|", " ".join(text.get("sentences", [])), "| مشكلات:", tprob or "لا")
            print("  أسئلة:", text.get("questions"))
    path = os.path.join(HERE, "banks/l2_candidates.json")
    prev = json.load(open(path, encoding="utf-8")) if os.path.exists(path) else {}
    prev.update(out)
    json.dump(prev, open(path, "w", encoding="utf-8"), ensure_ascii=False, indent=1)


if __name__ == "__main__":
    if sys.argv[1] == "l1words":
        l1words()
    elif sys.argv[1] == "l2words":
        l2words([int(x) for x in sys.argv[2:]] or None)
