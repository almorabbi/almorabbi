"""تحليل الكلمة العربية المشكولة: السمات الإملائية المستعملة فيها، واكتمال التشكيل.

يُستعمل لفحص «الكلمات المقروءة» في المستوى الثاني: كل كلمة لا تحمل إلا السمات
التي دُرّست حتى أسبوعها. لا يحكم على صحة التشكيل لغويًا (هذه مراجعة بشرية)،
بل على انضباطه واكتماله.
"""
from __future__ import annotations

import unicodedata

FATHA, DAMMA, KASRA, SUKUN, SHADDA = "َ", "ُ", "ِ", "ْ", "ّ"
TANWEEN = {"ً", "ٌ", "ٍ"}
DAGGER = "ٰ"
MARKS = {FATHA, DAMMA, KASRA, SUKUN, SHADDA, DAGGER} | TANWEEN
HAMZAS = set("ءآؤئإ")
LETTERS = set("ءآأؤإئابةتثجحخدذرزسشصضطظعغفقكلمنهوىي")
SUN = set("تثدذرزسشصضطظلن")

# كلمات بصرية تُحفظ شكلًا (رسمها يخالف نطقها أو تسبق قاعدتها).
SIGHT = {"هَذَا", "هَذِهِ", "أَنَا", "هُوَ", "هِيَ", "فِي", "مِنْ", "إِلَى", "عَلَى", "مَعَ",
         "اللهُ", "اللهِ", "اللهَ", "لَا", "مَا", "يَا"}


def strip_marks(s: str) -> str:
    return "".join(c for c in s if c not in MARKS and c != "ـ")


def tokens(word: str) -> list[tuple[str, str]]:
    """[(حرف، علاماته)] — يرفع خطأً إن وُجد رمز غير عربي."""
    word = unicodedata.normalize("NFC", word)
    out: list[tuple[str, str]] = []
    for c in word:
        if c in MARKS:
            if not out:
                raise ValueError(f"mark before any letter in {word!r}")
            out[-1] = (out[-1][0], out[-1][1] + c)
        elif c in LETTERS:
            out.append((c, ""))
        else:
            raise ValueError(f"unexpected char {c!r} (U+{ord(c):04X}) in {word!r}")
    return out


def analyze(word: str) -> dict:
    """يرجع {'features': set, 'problems': [..], 'letters': [...]}."""
    if word in SIGHT:
        return {"features": {"sight"}, "problems": [], "letters": list(strip_marks(word))}
    tk = tokens(word)
    feats: set[str] = set()
    problems: list[str] = []
    n = len(tk)
    start = 0
    # بادئة مفردة (وَ فَ بِ كَ) قبل «ال»
    pre = 1 if (n >= 4 and tk[0][0] in "وفبك" and tk[0][1] in (FATHA, KASRA)
                and tk[1][0] == "ا" and tk[1][1] == "" and tk[2][0] == "ل") else 0
    if pre:
        feats.add("fatha" if tk[0][1] == FATHA else "kasra")
    # «ال» التعريف
    if n >= pre + 3 and tk[pre][0] == "ا" and tk[pre + 1][0] == "ل" and tk[pre][1] == "":
        if SUKUN in tk[pre + 1][1]:
            feats.add("al_qamari")
            if tk[pre + 2][0] in SUN:
                problems.append("sukun on ال before a sun letter")
            start = pre + 2
        elif tk[pre + 1][1] == "" and SHADDA in tk[pre + 2][1]:
            feats.add("al_shamsi")
            if tk[pre + 2][0] not in SUN:
                problems.append("shadda after ال on a moon letter")
            start = pre + 2
    for i in range(start, n):
        ch, mk = tk[i]
        prev_ch, prev_mk = tk[i - 1] if i > 0 else ("", "")
        last = i == n - 1
        if ch in HAMZAS or (ch == "أ" and i > 0):
            feats.add("hamza")
        if ch == "ى":
            feats.add("alif_maqsura")
        if ch == "ة":
            feats.add("taa_marbuta")
            if not last:
                problems.append("ة not final")
        if ch == "ا" and prev_ch == "ل" and i > 0:
            feats.add("lam_alif")
        if SHADDA in mk:
            feats.add("shadda")
            if not (set(mk) & ({FATHA, DAMMA, KASRA} | TANWEEN)):
                problems.append(f"shadda without vowel on {ch}")
        if set(mk) & TANWEEN:
            feats.add("tanween")
            if not last and not (i == n - 2 and tk[n - 1][0] in "اى" and tk[n - 1][1] == ""):
                problems.append("tanween not at word end")
        for name, m in (("fatha", FATHA), ("damma", DAMMA), ("kasra", KASRA)):
            if m in mk:
                feats.add(name)
        if SUKUN in mk:
            feats.add("final_sukun" if last else "sukun")
        # حروف بلا علامة: مدّ أو حالات مأذونة
        if mk == "" and i >= start:
            if ch == "ا":
                if FATHA in prev_mk:
                    feats.add("madd_alif")
                elif set(prev_mk) & TANWEEN and last:
                    pass  # ألف تنوين النصب
                elif i == 0:
                    problems.append("bare alif at word start")
                else:
                    problems.append("alif not preceded by fatha")
            elif ch == "و" and DAMMA in prev_mk:
                feats.add("madd_waw")
            elif ch == "ي" and KASRA in prev_mk:
                feats.add("madd_ya")
            elif ch == "ى" and (FATHA in prev_mk or set(prev_mk) & TANWEEN):
                pass
            elif ch == "ة" and last:
                pass  # الوقف على التاء المربوطة
            elif ch == "آ":
                feats.add("madd_alif")
            else:
                problems.append(f"letter {ch} has no mark")
    return {"features": feats, "problems": problems, "letters": [c for c, _ in tk]}


def check_word(word: str, allowed: set[str]) -> list[str]:
    """مشكلات الكلمة قياسًا بالسمات المسموحة (قائمة فارغة = سليمة)."""
    try:
        a = analyze(word)
    except ValueError as e:
        return [str(e)]
    out = list(a["problems"])
    extra = a["features"] - allowed
    if extra:
        out.append("features not taught yet: " + ",".join(sorted(extra)))
    return out


def _selftest() -> None:
    A = {"fatha"}
    B = A | {"kasra", "damma"}
    C = B | {"madd_alif", "madd_waw", "madd_ya", "final_sukun"}
    D = C | {"sukun", "taa_marbuta", "sight"}
    E = D | {"tanween", "shadda", "al_qamari", "al_shamsi"}
    good = [("كَتَبَ", A), ("ذَهَبَ", A), ("سَمِعَ", B), ("كُتِبَ", B), ("قَالَ", C), ("بَابْ", C),
            ("نُورْ", C), ("فِيلْ", C), ("بِنْتْ", D), ("مَدْرَسَة", D), ("هَذَا", D), ("كِتَابٌ", E),
            ("كِتَابًا", E), ("سُكَّرْ", E), ("الْقَمَرُ", E), ("الشَّمْسُ", E)]
    good += [("وَالشَّمْسُ", E), ("بِالْقَلَمِ", E), ("فِي", D), ("يَلْعَبُ", D), ("غُرْفَتِي", D), ("مَامَا", C)]
    for w, allowed in good:
        assert check_word(w, allowed) == [], (w, check_word(w, allowed))
    bad = [("سَمِعَ", A), ("بَابْ", B), ("بِنْتْ", C), ("كِتَابٌ", D), ("كتب", A), ("كَتب", A),
           ("الْشَمْسُ", E), ("cat", E), ("مَدْرَسَةٌ", D)]
    for w, allowed in bad:
        assert check_word(w, allowed) != [], w
    print("arabic selftest ok:", len(good), "good,", len(bad), "bad")


if __name__ == "__main__":
    _selftest()
