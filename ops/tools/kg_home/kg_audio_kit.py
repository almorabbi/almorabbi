#!/usr/bin/env python3
"""عدّة إعداد صوت «روضة البيت» (الحروف والكلمات العربية فقط — لا قرآن إطلاقًا).

الوظائف:
  1. inventory         بناء قائمة المقاطع الكاملة من البنك النهائي:
                       28 حرفًا × (فتحة، ضمة، كسرة، سكون، اسم الحرف) = 140 مقطعًا
                       + كلمات البنك النهائي (l1_words واختياريًا l2_reading).
  2. process           معالجة ملف صوت خام عبر ffmpeg: قص الصمت في البداية والنهاية،
                       ضبط الجهارة على -16 LUFS وسقف -2 dBFS (تمريرتان)،
                       التشفير إلى m4a أحادي، وحساب البصمة sha256 والمدة.
  3. generate          توليد دفعة عبر Gemini TTS بصوت راوي القصص الثابت في التطبيق
                       (gemini-3.8-flash-tts / Algieba) بنبرة هادئة وبطيئة، مع:
                       - حظر قطعي لأي نص قرآني (القرآن بقرّاء حقيقيين فقط).
                       - سقف محاولتي إعادة بعد الرفض (3 محاولات إجمالًا كحد أقصى)
                         بصياغات مختلفة، ثم نقل المقطع إلى قائمة «نص بلا صوت».
                       - عدم إدخال أي مقطع في manifest.json قبل موافقة الأذن.
  4. sync-decisions    استيراد قرارات الأذن البشرية من سجل جامع تليجرام فقط
                       (ردّ المراجع الفعلي على رسالة المقطع بـ«تمام» أو «لا + السبب»
                       أو ضغطة زر inline keyboard من الدفعة التالية). ممنوع قبول
                       مقطع من سطر الأوامر وحده بلا ردّ مطابق في السجل.
  5. send-review-batch إرسال دفعة مقاطع إلى تليجرام بزراري قبول/رفض (inline keyboard)
                       وحفظ أرقام الرسائل في telegram_sent.json لربط القرار.
  6. register-approved ترقية المقاطع المقبولة أذنيًا فقط بعد التحقق من تطابقها مع
                       سجل جامع تليجرام إلى manifest.json.
  7. verify            التحقق الشامل: قواعد kg_media.validate_manifest(require_files=True)
                       + مطابقة سجل تليجرام + فحص الجهارة وسقف القمة والمدة.
"""
from __future__ import annotations

import argparse
import base64
import datetime
import hashlib
import io
import json
import math
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
import wave
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import paths  # noqa: E402
import scope  # noqa: E402

# نفس موديل وصوت راوي القصص المعتمد في التطبيق (mobile/tool/gen_story_narration.py)
DEFAULT_TTS_MODEL = "gemini-3.8-flash-tts"
DEFAULT_TTS_VOICE = "Algieba"
RATE_HZ = 24000

TARGET_LUFS = -16.0
TARGET_TP_DBFS = -2.0
TARGET_LRA = 11.0
MAX_RETRIES_AFTER_REJECTION = 2  # محاولة أولى + محاولتان بصياغة مختلفة كحد أقصى = 3 إجمالًا

# رموز لاتينية ثابتة للحروف الـ28 (لأسماء ملفات مستقرة خالية من الرموز الخاصة)
LETTER_SLUGS: dict[str, str] = {
    "أ": "alif", "ب": "ba", "ت": "ta", "ث": "tha", "ج": "jim", "ح": "ha",
    "خ": "kha", "د": "dal", "ذ": "dhal", "ر": "ra", "ز": "zay", "س": "sin",
    "ش": "shin", "ص": "sad", "ض": "dad", "ط": "ta_emph", "ظ": "za_emph",
    "ع": "ayn", "غ": "ghayn", "ف": "fa", "ق": "qaf", "ك": "kaf", "ل": "lam",
    "م": "mim", "ن": "nun", "ه": "ha_soft", "و": "waw", "ي": "ya",
}

# أسماء الحروف مضبوطة بالتشكيل للنطق الفصيح الواضح
LETTER_SPOKEN_NAMES: dict[str, str] = {
    "أ": "أَلِفْ", "ب": "بَاءْ", "ت": "تَاءْ", "ث": "ثَاءْ", "ج": "جِيمْ", "ح": "حَاءْ",
    "خ": "خَاءْ", "د": "دَالْ", "ذ": "ذَالْ", "ر": "رَاءْ", "ز": "زَايْ", "س": "سِينْ",
    "ش": "شِينْ", "ص": "صَادْ", "ض": "ضَادْ", "ط": "طَاءْ", "ظ": "ظَاءْ", "ع": "عَيْنْ",
    "غ": "غَيْنْ", "ف": "فَاءْ", "ق": "قَافْ", "ك": "كَافْ", "ل": "لَامْ", "م": "مِيمْ",
    "ن": "نُونْ", "ه": "هَاءْ", "و": "وَاوْ", "ي": "يَاءْ",
}

VOWEL_FORMS: list[tuple[str, str, str]] = [
    ("fatha", "َ", "فتحة"),
    ("damma", "ُ", "ضمة"),
    ("kasra", "ِ", "كسرة"),
    ("sukun", "ْ", "سكون"),
]

PILOT_LETTERS = ("ب", "م", "ع")
PILOT_WORDS_PER_LETTER = 2

_AR_TRANSLIT = {
    "أ": "a", "إ": "i", "آ": "aa", "ا": "a", "ء": "a", "ؤ": "u", "ئ": "i",
    "ب": "b", "ت": "t", "ث": "th", "ج": "j", "ح": "h", "خ": "kh",
    "د": "d", "ذ": "dh", "ر": "r", "ز": "z", "س": "s", "ش": "sh",
    "ص": "s", "ض": "d", "ط": "t", "ظ": "z", "ع": "a", "غ": "gh",
    "ف": "f", "ق": "q", "ك": "k", "ل": "l", "م": "m", "ن": "n",
    "ه": "h", "ة": "ah", "و": "w", "ي": "y", "ى": "a",
}


class QuranRefusedError(ValueError):
    """القرآن الكريم بقرّاء حقيقيين فقط — يُمنع إرسال أي آية أو تلاوة إلى TTS."""


def assert_not_quran(text: str) -> None:
    """حارس قطعي يمنع تمرير أي آية أو رمز مصحفي إلى محرك TTS."""
    if "﴿" in text or "﴾" in text or "۝" in text:
        raise QuranRefusedError(f"ممنوع توليد أي آية قرآنية بالذكاء الاصطناعي: {text!r}")
    tools_dir = paths.APP / "ops/tools"
    if (tools_dir / "scripture_scan.py").is_file():
        if str(tools_dir) not in sys.path:
            sys.path.insert(0, str(tools_dir))
        try:
            import scripture_scan  # type: ignore

            for finding in scripture_scan.scan_text(text):
                if finding.kind == "quran":
                    raise QuranRefusedError(f"رُصد نص قرآني في مدخل TTS: {finding.quote!r}")
        except ImportError:
            pass


def word_slug(word: str) -> str:
    """اسم ملف لاتيني حتمي وفريد للكلمة المشكولة (لا يتصادم عند اختلاف الحركات)."""
    raw = "".join(_AR_TRANSLIT.get(ch, "") for ch in word)
    raw = re.sub(r"[^a-z0-9]+", "", raw.lower())[:28] or "word"
    h6 = hashlib.sha256(word.encode("utf-8")).hexdigest()[:6]
    return f"{raw}_{h6}"


def sukun_spoken_text(letter: str) -> str:
    """نطق الحرف الساكن على طريقة القاعدة النورانية (بهمزة وصل/قطع مفتوحة قصيرة)."""
    if letter == "أ":
        return "يَأْ"
    return f"أَ{letter}ْ"


def build_prompt_variants(item: dict[str, Any]) -> list[str]:
    """ثلاث صياغات متدرجة لكل مقطع (المحاولة الأولى + محاولتا إعادة عند الرفض)."""
    kind = item["kind"]
    spoken = item["spoken_text"]
    display = item["display_ar"]

    if kind == "letter_sound":
        vname = item["vowel_slug"]
        if vname == "sukun":
            return [
                (
                    "# AUDIO PROFILE: معلمة لغة عربية هادئة لطفل صغير\n"
                    "## DIRECTOR'S NOTES\n"
                    "Style: warm, very calm, gentle Modern Standard Arabic (فصحى). Clear pronunciation of the silent consonant with sukun (سكون) without adding an extra vowel after it. Slow pace. Speak ONLY the single Arabic syllable below, nothing before or after.\n"
                    f"#### TRANSCRIPT\n{spoken}"
                ),
                (
                    "# AUDIO PROFILE: قارئة تعليمية فصيحة للأطفال\n"
                    "## DIRECTOR'S NOTES\n"
                    "Style: soft, slow, unhurried voice teaching Arabic phonics to a 5-year-old. Stop cleanly on the final consonant with sukun (سكون واضح بلا حركة بعده). Say ONLY the exact syllable below.\n"
                    f"#### TRANSCRIPT\n{spoken}."
                ),
                (
                    "# AUDIO PROFILE: صوت تعليمي هادئ للتدريب الصوتي\n"
                    "## DIRECTOR'S NOTES\n"
                    "Style: crisp classical Arabic articulation, calm and gentle. Pronounce the short vowel then stop firmly on the sukun letter. Output ONLY this single syllable.\n"
                    f"#### TRANSCRIPT\n{spoken}،"
                ),
            ]
        vowel_ar = item["vowel_ar"]
        return [
            (
                "# AUDIO PROFILE: معلمة لغة عربية هادئة لطفل صغير\n"
                "## DIRECTOR'S NOTES\n"
                f"Style: warm, calm, gentle Modern Standard Arabic (فصحى). Pronounce ONLY this single short Arabic syllable with a crisp short {vowel_ar} (حركة قصيرة بلا مدّ). Slow, clear, friendly. Say nothing else.\n"
                f"#### TRANSCRIPT\n{spoken}"
            ),
            (
                "# AUDIO PROFILE: قارئة تعليمية فصيحة للأطفال\n"
                "## DIRECTOR'S NOTES\n"
                f"Style: gentle storyteller teaching a 4-year-old Arabic letter sounds. Keep the {vowel_ar} strictly short — do NOT stretch it into a long vowel (لا تمدّ الحركة). Say ONLY this one syllable.\n"
                f"#### TRANSCRIPT\n{spoken}."
            ),
            (
                "# AUDIO PROFILE: صوت تعليمي هادئ للتدريب الصوتي\n"
                "## DIRECTOR'S NOTES\n"
                f"Style: very clear, slow, warm classical Arabic pronunciation. Enunciate the letter and its short {vowel_ar} cleanly in one brief syllable. Output ONLY the text below.\n"
                f"#### TRANSCRIPT\n«{spoken}»"
            ),
        ]

    if kind == "letter_name":
        return [
            (
                "# AUDIO PROFILE: معلمة لغة عربية هادئة لطفل صغير\n"
                "## DIRECTOR'S NOTES\n"
                "Style: warm, calm, gentle Modern Standard Arabic (فصحى). Slow, clear pronunciation of the Arabic letter name alone. Say ONLY the single word below, nothing else.\n"
                f"#### TRANSCRIPT\n{spoken}"
            ),
            (
                "# AUDIO PROFILE: قارئة تعليمية فصيحة للأطفال\n"
                "## DIRECTOR'S NOTES\n"
                "Style: soft, friendly storyteller voice naming one Arabic alphabet letter to a young child. Calm and unhurried. Say ONLY this exact Arabic letter name.\n"
                f"#### TRANSCRIPT\n{spoken}."
            ),
            (
                "# AUDIO PROFILE: صوت تعليمي هادئ للتدريب الصوتي\n"
                "## DIRECTOR'S NOTES\n"
                "Style: crystal-clear classical Arabic diction, slow and warm. Speak ONLY the single letter name shown below.\n"
                f"#### TRANSCRIPT\n«{spoken}»"
            ),
        ]

    # word_audio
    return [
        (
            "# AUDIO PROFILE: معلمة لغة عربية هادئة لطفل صغير\n"
            "## DIRECTOR'S NOTES\n"
            "Style: warm, calm, gentle Modern Standard Arabic (فصحى). Read the single vowelled Arabic word slowly and clearly, honoring every diacritic (التشكيل) exactly as written. Say ONLY this one word.\n"
            f"#### TRANSCRIPT\n{display}"
        ),
        (
            "# AUDIO PROFILE: قارئة تعليمية فصيحة للأطفال\n"
            "## DIRECTOR'S NOTES\n"
            "Style: soft, smiling storyteller teaching a 5-year-old a single Arabic word. Slow, clear syllables, exact diacritics, stop gently on the final sukun/taa marbuta. Say ONLY this word.\n"
            f"#### TRANSCRIPT\n{display}."
        ),
        (
            "# AUDIO PROFILE: صوت تعليمي هادئ للتدريب الصوتي\n"
            "## DIRECTOR'S NOTES\n"
            "Style: crisp, unhurried classical Arabic pronunciation for early readers. Pronounce every vowel mark faithfully. Speak ONLY the word below.\n"
            f"#### TRANSCRIPT\n«{display}»"
        ),
    ]


def build_inventory(*, include_l2: bool = False, pilot_only: bool = False) -> list[dict[str, Any]]:
    """يبني القائمة الكاملة الحتمية للمقاطع الصوتية من التتابع والبنك النهائي."""
    l1_words: dict[str, list[str]] = json.loads((paths.BANKS / "l1_words.json").read_text(encoding="utf-8"))
    l2_reading: dict[str, dict[str, Any]] = json.loads((paths.BANKS / "l2_reading.json").read_text(encoding="utf-8"))

    letters = list(PILOT_LETTERS) if pilot_only else list(scope.L1_LETTERS)
    items: list[dict[str, Any]] = []
    seen_word_keys: set[str] = set()

    # 1) أصوات الحروف (فتحة، ضمة، كسرة، سكون) + اسم الحرف
    for letter in letters:
        slug = LETTER_SLUGS[letter]
        for v_slug, v_mark, v_ar in VOWEL_FORMS:
            key = letter + v_mark
            spoken = sukun_spoken_text(letter) if v_slug == "sukun" else key
            clip_id = f"l_{slug}_{v_slug}"
            items.append({
                "clip_id": clip_id,
                "kind": "letter_sound",
                "key": key,
                "letter": letter,
                "vowel_slug": v_slug,
                "vowel_ar": v_ar,
                "display_ar": f"{key} ({v_ar} {scope.LETTER_NAMES[letter]})" if v_slug != "sukun" else f"{key} ← {spoken} ({v_ar} {scope.LETTER_NAMES[letter]})",
                "spoken_text": spoken,
                "tier": "l1_letters",
                "rel_path": f"docs/kg_home/audio/letters/{slug}_{v_slug}.m4a",
            })
        name_spoken = LETTER_SPOKEN_NAMES[letter]
        items.append({
            "clip_id": f"l_{slug}_name",
            "kind": "letter_name",
            "key": letter,
            "letter": letter,
            "display_ar": f"{name_spoken} (اسم حرف {letter})",
            "spoken_text": name_spoken,
            "tier": "l1_letters",
            "rel_path": f"docs/kg_home/audio/letters/{slug}_name.m4a",
        })

    # 2) كلمات البنك النهائي للمستوى الأول (l1_words.json)
    for letter in letters:
        words = l1_words.get(letter, [])
        if pilot_only:
            words = words[:PILOT_WORDS_PER_LETTER]
        for word in words:
            if word in seen_word_keys:
                continue
            seen_word_keys.add(word)
            wslug = word_slug(word)
            items.append({
                "clip_id": f"w_{wslug}",
                "kind": "word_audio",
                "key": word,
                "letter": letter,
                "display_ar": word,
                "spoken_text": word,
                "tier": "l1_words",
                "rel_path": f"docs/kg_home/audio/words/{wslug}.m4a",
            })

    # 3) كلمات المستوى الثاني (l2_reading.json) عند الطلب
    if include_l2 and not pilot_only:
        for wid in sorted(l2_reading):
            for word in l2_reading[wid].get("words", []):
                if word in seen_word_keys:
                    continue
                seen_word_keys.add(word)
                wslug = word_slug(word)
                items.append({
                    "clip_id": f"w_{wslug}",
                    "kind": "word_audio",
                    "key": word,
                    "week_id": wid,
                    "display_ar": word,
                    "spoken_text": word,
                    "tier": "l2_reading",
                    "rel_path": f"docs/kg_home/audio/words/{wslug}.m4a",
                })

    return items


def _parse_loudnorm_json(stderr_text: str) -> dict[str, Any]:
    matches = re.findall(r"\{[^{}]*\"input_i\"[^{}]*\}", stderr_text, flags=re.S)
    if not matches:
        raise RuntimeError(f"تعذّر استخراج قياس loudnorm من ffmpeg:\n{stderr_text[-400:]}")
    return json.loads(matches[-1])


def _probe_duration(path: Path) -> float:
    ffprobe = shutil.which("ffprobe")
    if not ffprobe:
        raise RuntimeError("ffprobe غير مثبَّت")
    res = subprocess.run(
        [ffprobe, "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(path)],
        capture_output=True, text=True, check=True, timeout=20,
    )
    return round(float(res.stdout.strip()), 3)


def measure_loudness(path: Path) -> dict[str, float]:
    """يقيس الجهارة المتكاملة (LUFS) وسقف القمة الحقيقية (dBFS) لملف صوتي."""
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        raise RuntimeError("ffmpeg غير مثبَّت")
    res = subprocess.run(
        [
            ffmpeg, "-hide_banner", "-nostats", "-i", str(path),
            "-af", f"loudnorm=I={TARGET_LUFS}:TP={TARGET_TP_DBFS}:LRA={TARGET_LRA}:print_format=json",
            "-f", "null", "-",
        ],
        capture_output=True, text=True, check=True, timeout=60,
    )
    info = _parse_loudnorm_json(res.stderr)
    return {
        "integrated_lufs": float(info["input_i"]),
        "true_peak_dbfs": float(info["input_tp"]),
        "lra": float(info["input_lra"]),
        "threshold": float(info["input_thresh"]),
    }


def process_audio_file(
    src_path: Path,
    dst_path: Path,
    *,
    trim_silence: bool = True,
    target_lufs: float = TARGET_LUFS,
    target_tp: float = TARGET_TP_DBFS,
) -> dict[str, Any]:
    """يعالج ملفًا صوتيًا خامًا: قص الصمت + تمريرتا loudnorm (-16 LUFS / -2 dBFS) + AAC m4a."""
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        raise RuntimeError("ffmpeg غير مثبَّت")
    dst_path.parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory() as td:
        trimmed = Path(td) / "trimmed.wav"
        if trim_silence:
            # قص الصمت من البداية والنهاية مع هامش 80ms قبل و200ms بعد حتى لا يُبتر الحرف
            # ويبقى المقطع القصير أعلى من نافذة قياس EBU R128 (400ms) ومشغّلات الهاتف
            af_trim = (
                "silenceremove=start_periods=1:start_duration=0.02:start_threshold=-45dB,"
                "areverse,"
                "silenceremove=start_periods=1:start_duration=0.02:start_threshold=-45dB,"
                "areverse,"
                "adelay=80|80,apad=pad_dur=0.20"
            )
            subprocess.run(
                [ffmpeg, "-y", "-hide_banner", "-loglevel", "error", "-i", str(src_path),
                 "-ac", "1", "-ar", str(RATE_HZ), "-af", af_trim, str(trimmed)],
                check=True, timeout=60,
            )
            # إن كان الملف صمتًا محضًا وقصّه الفلتر إلى شبه صفر، نعود إلى الأصل المعاد تشكيله
            if _probe_duration(trimmed) < 0.15:
                subprocess.run(
                    [ffmpeg, "-y", "-hide_banner", "-loglevel", "error", "-i", str(src_path),
                     "-ac", "1", "-ar", str(RATE_HZ), str(trimmed)],
                    check=True, timeout=60,
                )
        else:
            subprocess.run(
                [ffmpeg, "-y", "-hide_banner", "-loglevel", "error", "-i", str(src_path),
                 "-ac", "1", "-ar", str(RATE_HZ), str(trimmed)],
                check=True, timeout=60,
            )

        # التمريرة الأولى: قياس دقیق قبل التطبيع
        p1 = subprocess.run(
            [
                ffmpeg, "-hide_banner", "-nostats", "-i", str(trimmed),
                "-af", f"loudnorm=I={target_lufs}:TP={target_tp}:LRA={TARGET_LRA}:print_format=json",
                "-f", "null", "-",
            ],
            capture_output=True, text=True, check=True, timeout=60,
        )
        m = _parse_loudnorm_json(p1.stderr)

        # التمريرة الثانية: تطبيع دقيق (إذا كان الإدخال صامتًا جدًا -inf نستخدم loudnorm أحادي التمريرة)
        is_silent_in = str(m.get("input_i", "")).lower() in ("-inf", "inf", "nan")
        if is_silent_in:
            af_norm = f"loudnorm=I={target_lufs}:TP={target_tp}:LRA={TARGET_LRA}"
        else:
            af_norm = (
                f"loudnorm=I={target_lufs}:TP={target_tp}:LRA={TARGET_LRA}:"
                f"measured_I={m['input_i']}:measured_LRA={m['input_lra']}:"
                f"measured_TP={m['input_tp']}:measured_thresh={m['input_thresh']}:"
                f"offset={m['target_offset']}:linear=true:print_format=json"
            )
        p2 = subprocess.run(
            [
                ffmpeg, "-y", "-hide_banner", "-nostats", "-i", str(trimmed),
                "-af", af_norm,
                "-ac", "1", "-ar", str(RATE_HZ),
                "-c:a", "aac", "-b:a", "96k", "-movflags", "+faststart",
                str(dst_path),
            ],
            capture_output=True, text=True, check=True, timeout=60,
        )

    sha = hashlib.sha256(dst_path.read_bytes()).hexdigest()
    dur = _probe_duration(dst_path)
    out_meas = measure_loudness(dst_path)
    lufs_val = out_meas["integrated_lufs"]
    return {
        "file": str(dst_path),
        "bytes": dst_path.stat().st_size,
        "sha256": sha,
        "duration_s": dur,
        "integrated_lufs": None if math.isinf(lufs_val) or math.isnan(lufs_val) else round(lufs_val, 2),
        "true_peak_dbfs": round(out_meas["true_peak_dbfs"], 2),
    }


def _load_gemini_key() -> str:
    key = os.environ.get("GEMINI_API_KEY", "").strip()
    if key:
        return key
    for env in (paths.APP / ".env", Path.cwd() / ".env"):
        if env.is_file():
            for ln in env.read_text(encoding="utf-8", errors="ignore").splitlines():
                if ln.startswith("GEMINI_API_KEY="):
                    val = ln.split("=", 1)[1].strip().strip("'\"")
                    if val:
                        return val
    raise SystemExit("GEMINI_API_KEY غير مضبوط في البيئة أو .env")


def synth_gemini_tts_pcm(
    prompt_text: str,
    *,
    model: str = DEFAULT_TTS_MODEL,
    voice: str = DEFAULT_TTS_VOICE,
    api_key: str | None = None,
) -> bytes:
    """يولّد 16-bit mono PCM بسرعة 24 kHz عبر Gemini TTS (نفس آلية راوي القصص)."""
    assert_not_quran(prompt_text)
    key = api_key or _load_gemini_key()
    body = {
        "contents": [{"parts": [{"text": prompt_text}]}],
        "generationConfig": {
            "responseModalities": ["AUDIO"],
            "speechConfig": {"voiceConfig": {"prebuiltVoiceConfig": {"voiceName": voice}}},
        },
    }
    url = f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"
    last_err: Exception | None = None
    for attempt in range(5):
        req = urllib.request.Request(
            url,
            data=json.dumps(body).encode("utf-8"),
            headers={"x-goog-api-key": key, "Content-Type": "application/json"},
        )
        try:
            with urllib.request.urlopen(req, timeout=180) as resp:
                data = json.load(resp)
            break
        except urllib.error.HTTPError as exc:
            last_err = exc
            if exc.code in (429, 500, 502, 503) and attempt < 4:
                time.sleep(4 * (attempt + 1))
                continue
            detail = exc.read()[:240].decode("utf-8", "replace")
            raise RuntimeError(f"فشل نداء Gemini TTS: HTTP {exc.code} {detail}") from exc
    else:
        raise RuntimeError(f"فشل نداء Gemini TTS بعد 5 محاولات: {last_err}")

    raw = base64.b64decode(data["candidates"][0]["content"]["parts"][0]["inlineData"]["data"])
    if raw[:4] == b"RIFF":
        with wave.open(io.BytesIO(raw)) as w:
            if w.getframerate() != RATE_HZ or w.getnchannels() != 1 or w.getsampwidth() != 2:
                raise RuntimeError("صيغة WAV غير متوقعة من Gemini TTS")
            return w.readframes(w.getnframes())
    return raw


def pcm_to_wav(pcm: bytes, wav_path: Path) -> None:
    wav_path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(wav_path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE_HZ)
        w.writeframes(pcm)


# ── إدارة حالة المراجعة وسقف المحاولات وقائمة «نص بلا صوت» ──────────────────

def load_state(state_path: Path) -> dict[str, Any]:
    if state_path.is_file():
        return json.loads(state_path.read_text(encoding="utf-8"))
    return {
        "schema": "kg_home.audio_review_state/1",
        "model": DEFAULT_TTS_MODEL,
        "voice": DEFAULT_TTS_VOICE,
        "max_retries_after_rejection": MAX_RETRIES_AFTER_REJECTION,
        "clips": {},
        "text_only_list": [],
    }


def save_state(state_path: Path, state: dict[str, Any]) -> None:
    state_path.parent.mkdir(parents=True, exist_ok=True)
    state["text_only_list"] = sorted(
        cid for cid, rec in state["clips"].items() if rec.get("status") == "text_only"
    )
    state_path.write_text(json.dumps(state, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def can_generate_attempt(rec: dict[str, Any] | None) -> tuple[bool, int, str]:
    """يرجع (مسموح، رقم المحاولة التالية 1..3، السبب). السقف = محاولة أولى + محاولتا إعادة."""
    if not rec:
        return True, 1, "initial"
    status = rec.get("status")
    if status == "approved":
        return False, int(rec.get("attempt", 1)), "already_approved"
    if status == "text_only":
        return False, int(rec.get("attempt", 3)), "exhausted_text_only"
    rejections = int(rec.get("rejections", 0))
    next_att = rejections + 1
    if next_att > (1 + MAX_RETRIES_AFTER_REJECTION):
        return False, next_att, "retry_cap_exceeded"
    if status == "pending_ear_review" and int(rec.get("attempt", 0)) >= next_att:
        return False, int(rec["attempt"]), "awaiting_ear_review"
    return True, next_att, "ok"


def load_collector_events(path: Path) -> list[dict[str, Any]]:
    """يقرأ سجل أحداث جامع تليجرام (JSONL أو JSON list)."""
    if not path.is_file():
        raise FileNotFoundError(f"سجل جامع تليجرام غير موجود: {path}")
    text = path.read_text(encoding="utf-8").strip()
    if not text:
        return []
    if text.startswith("["):
        data = json.loads(text)
        if not isinstance(data, list):
            raise ValueError("سجل جامع تليجرام بصيغة JSON يجب أن يكون قائمة")
        return [x for x in data if isinstance(x, dict)]
    events: list[dict[str, Any]] = []
    for ln in text.splitlines():
        ln = ln.strip()
        if not ln:
            continue
        obj = json.loads(ln)
        if isinstance(obj, dict):
            events.append(obj)
    return events


def load_sent_clips(path: Path) -> list[dict[str, Any]]:
    """يقرأ خريطة الرسائل المرسلة (telegram_sent.json) لربط clip_id بـ message_id."""
    if not path.is_file():
        raise FileNotFoundError(f"ملف telegram_sent.json غير موجود: {path}")
    data = json.loads(path.read_text(encoding="utf-8"))
    clips = data.get("clips") if isinstance(data, dict) else data
    if not isinstance(clips, list):
        raise ValueError(f"بنية telegram_sent.json غير صالحة: {path}")
    return [c for c in clips if isinstance(c, dict)]


def build_review_inline_markup(clip_id: str, verdict: str = "") -> dict[str, Any]:
    """زرارا القبول والرفض (inline keyboard) لإرسال دفعات المراجعة من الدفعة القادمة."""
    ok_lbl = "✅ مقبول" if verdict == "approve" else "✅ قبول"
    no_lbl = "❌ مرفوض" if verdict == "reject" else "❌ رفض"
    return {
        "inline_keyboard": [
            [
                {"text": ok_lbl, "callback_data": f"kg_aud:approve:{clip_id}"},
                {"text": no_lbl, "callback_data": f"kg_aud:reject:{clip_id}"},
            ]
        ]
    }


def record_ear_decision(
    state: dict[str, Any],
    clip_id: str,
    *,
    decision: str,
    verified_telegram_record: dict[str, Any] | None = None,
    reason: str = "",
) -> dict[str, Any]:
    """يسجّل قرار الأذن البشرية:
    - القبول (approve) ممنوع تمامًا بدون سجل رد/ضغطة مطابق وموثَّق من جامع تليجرام.
    - الرفض (reject) يُحتسب ضمن سقف محاولتي الإعادة (3 محاولات إجمالًا) ثم نص بلا صوت.
    """
    kg_media = paths.load_media()
    if clip_id not in state["clips"]:
        raise KeyError(f"المقطع {clip_id!r} غير موجود في ملف الحالة")
    rec = state["clips"][clip_id]
    if decision == "approve":
        if not isinstance(verified_telegram_record, dict) or verified_telegram_record.get("decision") != "approve":
            raise ValueError(
                "ممنوع تسجيل موافقة TTS من سطر الأوامر وحدها — يجب ربطها بردّ المراجع الفعلي في سجل جامع تليجرام عبر sync-decisions"
            )
        if verified_telegram_record.get("clip_id") != clip_id:
            raise ValueError(f"سجل الموافقة يخص مقطعًا آخر ({verified_telegram_record.get('clip_id')!r} != {clip_id!r})")
        approval_card_id = verified_telegram_record.get("approval_card_id")
        date_str = verified_telegram_record.get("approved_on")
        clip_msg_id = verified_telegram_record.get("clip_message_id")
        if not kg_media.is_valid_approval_card_id(approval_card_id):
            raise ValueError(f"رقم رسالة الموافقة غير صالح: {approval_card_id!r}")
        if not kg_media.is_valid_iso_date(date_str):
            raise ValueError(f"تاريخ الموافقة غير صالح: {date_str!r}")
        if not isinstance(clip_msg_id, int) or isinstance(clip_msg_id, bool) or clip_msg_id <= 0:
            raise ValueError(f"رقم رسالة المقطع المرجعي غير صالح: {clip_msg_id!r}")
        rec["status"] = "approved"
        rec["ear_approved"] = True
        rec["approval_card_id"] = approval_card_id
        rec["approved_on"] = date_str
        rec["clip_message_id"] = clip_msg_id
        rec["evidence_type"] = verified_telegram_record.get("evidence_type", "reply")
        return rec
    if decision == "reject":
        rec["ear_approved"] = False
        rec["rejections"] = int(rec.get("rejections", 0)) + 1
        rec.setdefault("rejection_reasons", []).append(reason or "rejected_by_ear")
        if rec["rejections"] > MAX_RETRIES_AFTER_REJECTION:
            rec["status"] = "text_only"
        else:
            rec["status"] = "needs_retry"
        return rec
    raise ValueError(f"قرار غير معروف: {decision!r} (المتوقَّع approve أو reject)")


def sync_decisions_from_telegram(
    state: dict[str, Any],
    *,
    collector_events: list[dict[str, Any]],
    sent_clips: list[dict[str, Any]],
    reviewer_chat_id: str,
) -> dict[str, Any]:
    """يقرأ قرارات المراجع الفعلية من سجل جامع تليجرام فقط ويطبّقها على الحالة.

    - ردّ «تمام» على رسالة المقطع -> موافقة مع approval_card_id = رقم رسالة الرد وapproved_on = تاريخها.
    - ردّ «لا + السبب» أو ضغطة زر الرفض -> رفض مع احتساب سقف الإعادة.
    - أي رد غير واضح أو بلا رد مطابق -> يظل pending_ear_review ويُدرج في clarification_needed بلا تأويل.
    """
    kg_media = paths.load_media()
    matched = kg_media.match_telegram_decisions(
        collector_events, sent_clips, reviewer_chat_id=reviewer_chat_id
    )
    approved_now: list[str] = []
    rejected_now: list[str] = []

    for clip_id, history in sorted(matched["history_by_clip"].items()):
        if clip_id not in state["clips"]:
            continue
        rec = state["clips"][clip_id]
        applied: set[str] = set(rec.get("applied_evidence_ids") or [])
        for ev in history:
            ev_id = str(ev.get("evidence_id") or "")
            if ev_id and ev_id in applied:
                continue
            if ev["decision"] == "approve":
                record_ear_decision(state, clip_id, decision="approve", verified_telegram_record=ev)
                approved_now.append(clip_id)
            elif ev["decision"] == "reject":
                record_ear_decision(state, clip_id, decision="reject", reason=ev.get("reason") or "")
                rejected_now.append(clip_id)
            if ev_id:
                applied.add(ev_id)
        rec["applied_evidence_ids"] = sorted(applied)

    state["clarification_needed"] = matched["clarification_needed"]
    pending = sorted(
        cid for cid, r in state["clips"].items() if r.get("status") == "pending_ear_review"
    )
    return {
        "approved_now": approved_now,
        "rejected_now": rejected_now,
        "pending_count": len(pending),
        "clarification_needed": matched["clarification_needed"],
        "ignored_events": matched["ignored_events"],
    }


def register_approved_into_manifest(
    state: dict[str, Any],
    *,
    manifest_path: Path,
    app_root: Path,
    source_root: Path,
    collector_events: list[dict[str, Any]] | None = None,
    sent_clips: list[dict[str, Any]] | None = None,
    reviewer_chat_id: str | None = None,
    copy_files: bool = False,
) -> dict[str, Any]:
    """يُدخل المقاطع المعتمدة أذنيًا فقط بعد مطابقتها مع سجل جامع تليجرام في docs/kg_home/manifest.json."""
    kg_media = paths.load_media()
    if manifest_path.is_file():
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    else:
        manifest = {"schema": kg_media.MANIFEST_SCHEMA, "assets": []}

    approved_candidates = [
        (cid, rec)
        for cid, rec in sorted(state["clips"].items())
        if rec.get("status") == "approved" and rec.get("ear_approved") is True
    ]
    tg_by_clip: dict[str, dict[str, Any]] = {}
    if approved_candidates:
        if collector_events is None or sent_clips is None or not str(reviewer_chat_id or "").strip():
            raise ValueError(
                "ترقية مقاطع TTS إلى manifest.json تتطلب سجل جامع تليجرام وtelegram_sent.json ومعرّف محادثة المراجع"
            )
        tg_by_clip = kg_media.match_telegram_decisions(
            collector_events, sent_clips, reviewer_chat_id=str(reviewer_chat_id)
        )["decisions_by_clip"]

    existing = {(e["kind"], e["key"]): e for e in manifest.get("assets", []) if isinstance(e, dict) and "kind" in e and "key" in e}
    added, skipped = [], []

    for clip_id, rec in sorted(state["clips"].items()):
        if rec.get("status") != "approved" or rec.get("ear_approved") is not True:
            skipped.append((clip_id, rec.get("status", "unapproved")))
            continue
        tg_rec = tg_by_clip.get(clip_id)
        if (
            tg_rec is None
            or tg_rec.get("decision") != "approve"
            or tg_rec.get("approval_card_id") != rec.get("approval_card_id")
            or tg_rec.get("approved_on") != rec.get("approved_on")
        ):
            raise ValueError(
                f"موافقة TTS للمقطع {clip_id!r} لا تطابق ردًا موثَّقًا في سجل جامع تليجرام (رُفضت الترقية)"
            )
        rel = rec["rel_path"]
        dst = app_root / rel
        if copy_files and rec.get("local_file"):
            src = Path(rec["local_file"])
            if not src.is_absolute():
                src = source_root / src
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)
        if not dst.is_file():
            raise FileNotFoundError(f"الملف الصوتي غير موجود على القرص عند {dst}")
        actual_sha = hashlib.sha256(dst.read_bytes()).hexdigest()
        if rec.get("sha256") and actual_sha != rec["sha256"]:
            raise ValueError(f"بصمة {rel} لا تطابق المسجّلة في الحالة")

        entry: dict[str, Any] = {
            "kind": rec["kind"],
            "key": rec["key"],
            "file": rel,
            "sha256": actual_sha,
            "source": "tts",
            "model": rec["model"],
            "voice": rec["voice"],
            "ear_approved": True,
            "approval_card_id": rec["approval_card_id"],
            "approved_on": rec["approved_on"],
        }
        prov_errs = kg_media.audio_provenance_errors(entry, where=clip_id)
        if prov_errs:
            raise ValueError("; ".join(prov_errs))
        existing[(entry["kind"], entry["key"])] = entry
        added.append(clip_id)

    manifest["schema"] = kg_media.MANIFEST_SCHEMA
    manifest["assets"] = [existing[k] for k in sorted(existing)]
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return {"added": added, "skipped": skipped, "total_assets": len(manifest["assets"])}


def verify_registered_audio(
    *,
    manifest_path: Path,
    app_root: Path,
    collector_events: list[dict[str, Any]] | None = None,
    sent_clips: list[dict[str, Any]] | None = None,
    reviewer_chat_id: str | None = None,
    check_loudness: bool = True,
) -> list[str]:
    """يتحقق من صحة manifest.json (القواعد الأربع + سجل جامع تليجرام) وجودة الجهارة/السقف."""
    kg_media = paths.load_media()
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    l1_words = json.loads((paths.BANKS / "l1_words.json").read_text(encoding="utf-8"))
    l2_reading = json.loads((paths.BANKS / "l2_reading.json").read_text(encoding="utf-8"))
    has_tts = any(
        isinstance(e, dict) and e.get("source") in kg_media.TTS_AUDIO_SOURCES
        for e in (manifest.get("assets") or [])
    )
    if has_tts and (collector_events is None or sent_clips is None or not str(reviewer_chat_id or "").strip()):
        return [
            "verify: وجود مقاطع TTS في الـmanifest يتطلب التحقق مقابل سجل جامع تليجرام (collector_events + sent_clips + reviewer_chat_id)"
        ]
    errs = kg_media.validate_manifest(
        manifest,
        app_root=app_root,
        l1_words=l1_words,
        l2_reading=l2_reading,
        letters=scope.L1_LETTERS,
        require_files=True,
        collector_events=collector_events,
        sent_clips=sent_clips,
        reviewer_chat_id=reviewer_chat_id,
    )
    if check_loudness:
        for ent in manifest.get("assets", []):
            if ent.get("kind") not in kg_media.AUDIO_KINDS:
                continue
            fpath = app_root / ent["file"]
            if not fpath.is_file():
                continue
            dur = _probe_duration(fpath)
            if dur <= 0.1 or dur > 15.0:
                errs.append(f"{ent['file']}: مدة صوت غير طبيعية ({dur}ث)")
            meas = measure_loudness(fpath)
            if meas["true_peak_dbfs"] > -1.5:
                errs.append(f"{ent['file']}: القمة الحقيقية تجاوزت السقف ({meas['true_peak_dbfs']:.2f} dBFS > -1.5)")
            lufs = meas["integrated_lufs"]
            if not math.isinf(lufs) and not math.isnan(lufs):
                if not (-22.0 <= lufs <= -12.0):
                    errs.append(f"{ent['file']}: الجهارة خارج النطاق المقبول ({lufs:.2f} LUFS)")
    return errs


def _load_env_var(name: str) -> str:
    val = os.environ.get(name, "").strip()
    if val:
        return val
    for env in (paths.APP / ".env", Path.cwd() / ".env"):
        if env.is_file():
            for ln in env.read_text(encoding="utf-8", errors="ignore").splitlines():
                if ln.startswith(f"{name}="):
                    parsed = ln.split("=", 1)[1].strip().strip("'\"")
                    if parsed:
                        return parsed
    return ""


def send_review_batch_telegram(
    state: dict[str, Any],
    *,
    sent_map_path: Path,
    bot_token: str,
    chat_id: str,
    clip_ids: list[str] | None = None,
    sleep_s: float = 0.35,
) -> dict[str, Any]:
    """يرسل دفعة مقاطع معلَّقة إلى تليجرام بزراري قبول ورفض (inline keyboard) ويسجّل message_id."""
    if sent_map_path.is_file():
        sent_doc = json.loads(sent_map_path.read_text(encoding="utf-8"))
        clips_list = list(sent_doc.get("clips") or [])
    else:
        sent_doc = {
            "sent_at": datetime.datetime.now().isoformat(timespec="seconds"),
            "model": state.get("model", DEFAULT_TTS_MODEL),
            "voice": state.get("voice", DEFAULT_TTS_VOICE),
            "inline_keyboard": True,
            "clips": [],
        }
        clips_list = []

    want = set(clip_ids) if clip_ids else None
    already_sent = {
        (c.get("clip_id"), c.get("m4a_sha256"))
        for c in clips_list
        if isinstance(c, dict) and c.get("clip_id")
    }
    sent_now: list[dict[str, Any]] = []
    skipped_already_sent = 0
    sent_map_path.parent.mkdir(parents=True, exist_ok=True)
    boundary = f"----KgAudioBoundary{int(time.time() * 1000)}"

    for cid, rec in sorted(state.get("clips", {}).items()):
        if want is not None and cid not in want:
            continue
        if rec.get("status") != "pending_ear_review":
            continue
        sha = rec.get("sha256")
        if (cid, sha) in already_sent:
            skipped_already_sent += 1
            continue
        src = Path(rec.get("local_file") or "")
        if not src.is_file():
            raise FileNotFoundError(f"ملف المقطع غير موجود للإرسال: {src}")

        caption = f"🔊 {rec.get('display_ar') or rec.get('key')}\nالنص: {rec.get('spoken_text') or rec.get('key')}\nالمعرّف: {cid} (محاولة {rec.get('attempt', 1)})"
        markup = json.dumps(build_review_inline_markup(cid), ensure_ascii=False)
        fields = {
            "chat_id": str(chat_id),
            "caption": caption,
            "title": str(rec.get("key") or cid),
            "reply_markup": markup,
        }
        body_parts: list[bytes] = []
        for k, v in fields.items():
            body_parts.append(
                f"--{boundary}\r\nContent-Disposition: form-data; name=\"{k}\"\r\n\r\n{v}\r\n".encode("utf-8")
            )
        fname = src.name
        mime = "audio/mp4" if src.suffix.lower() == ".m4a" else "audio/mpeg"
        body_parts.append(
            f"--{boundary}\r\nContent-Disposition: form-data; name=\"audio\"; filename=\"{fname}\"\r\nContent-Type: {mime}\r\n\r\n".encode("utf-8")
            + src.read_bytes()
            + b"\r\n"
        )
        body_parts.append(f"--{boundary}--\r\n".encode("utf-8"))
        payload_bytes = b"".join(body_parts)

        res: dict[str, Any] | None = None
        for attempt in range(6):
            req = urllib.request.Request(
                f"https://api.telegram.org/bot{bot_token}/sendAudio",
                data=payload_bytes,
                headers={"Content-Type": f"multipart/form-data; boundary={boundary}"},
            )
            try:
                with urllib.request.urlopen(req, timeout=60) as resp:
                    res = json.load(resp)
                break
            except urllib.error.HTTPError as exc:
                err_body = exc.read().decode("utf-8", "replace")
                if exc.code == 429 and attempt < 5:
                    wait_s = 5
                    try:
                        parsed = json.loads(err_body)
                        wait_s = int((parsed.get("parameters") or {}).get("retry_after", 5)) + 1
                    except Exception:
                        pass
                    time.sleep(wait_s)
                    continue
                if exc.code in (500, 502, 503, 504) and attempt < 5:
                    time.sleep(2 * (attempt + 1))
                    continue
                raise RuntimeError(f"فشل إرسال المقطع {cid} عبر تليجرام (HTTP {exc.code}): {err_body[:240]}") from exc
        if not res or not res.get("ok"):
            raise RuntimeError(f"فشل إرسال المقطع {cid} عبر تليجرام: {res}")
        msg_id = int(res["result"]["message_id"])
        item_entry = {
            "clip_id": cid,
            "kind": rec["kind"],
            "key": rec["key"],
            "spoken_text": rec.get("spoken_text") or rec["key"],
            "attempt": rec.get("attempt", 1),
            "message_id": msg_id,
            "m4a_sha256": sha,
            "inline_keyboard": True,
        }
        clips_list.append(item_entry)
        already_sent.add((cid, sha))
        sent_now.append(item_entry)
        # Persist after every clip so a mid-batch interruption never loses message_id tracking.
        sent_doc["clips"] = clips_list
        sent_doc["count"] = len(clips_list)
        tmp_sent = sent_map_path.with_suffix(sent_map_path.suffix + ".tmp")
        tmp_sent.write_text(json.dumps(sent_doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        tmp_sent.replace(sent_map_path)
        if sleep_s > 0:
            time.sleep(sleep_s)

    if not sent_map_path.is_file():
        sent_doc["clips"] = clips_list
        sent_doc["count"] = len(clips_list)
        sent_map_path.write_text(json.dumps(sent_doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return {
        "sent_count": len(sent_now),
        "skipped_already_sent": skipped_already_sent,
        "sent_map": str(sent_map_path),
    }


# ── واجهة سطر الأوامر ────────────────────────────────────────────────────────

def main() -> None:
    ap = argparse.ArgumentParser(description="عدّة صوت روضة البيت (قائمة + معالجة + توليد TTS + مزامنة قرارات تليجرام + تحقق)")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p_inv = sub.add_parser("inventory", help="طباعة أو حفظ قائمة المقاطع الكاملة")
    p_inv.add_argument("--include-l2", action="store_true")
    p_inv.add_argument("--pilot", action="store_true", help="عيّنة الـ21 مقطعًا الأولى (ب، م، ع)")
    p_inv.add_argument("--out", type=Path, default=None)

    p_proc = sub.add_parser("process", help="قص الصمت وضبط الجهارة (-16 LUFS / -2 dBFS) لملف واحد")
    p_proc.add_argument("src", type=Path)
    p_proc.add_argument("dst", type=Path)
    p_proc.add_argument("--no-trim", action="store_true")

    p_gen = sub.add_parser("generate", help="توليد دفعة TTS بصوت الراوي الثابت (لا يُدخل manifest قبل القبول)")
    p_gen.add_argument("--out-dir", type=Path, required=True)
    p_gen.add_argument("--state", type=Path, required=True)
    p_gen.add_argument("--pilot", action="store_true")
    p_gen.add_argument("--include-l2", action="store_true")
    p_gen.add_argument("--clip-ids", nargs="*", default=None)
    p_gen.add_argument("--model", default=DEFAULT_TTS_MODEL)
    p_gen.add_argument("--voice", default=DEFAULT_TTS_VOICE)
    p_gen.add_argument("--sleep", type=float, default=0.4)

    p_send = sub.add_parser("send-review-batch", help="إرسال دفعة للمراجعة على تليجرام بزراري قبول/رفض")
    p_send.add_argument("--state", type=Path, required=True)
    p_send.add_argument("--sent-map", type=Path, required=True)
    p_send.add_argument("--chat-id", default=None)
    p_send.add_argument("--clip-ids", nargs="*", default=None)
    p_send.add_argument("--sleep", type=float, default=0.35)

    p_sync = sub.add_parser("sync-decisions", help="قراءة قرارات المراجع الفعلية من سجل جامع تليجرام فقط")
    p_sync.add_argument("--state", type=Path, required=True)
    p_sync.add_argument("--collector-log", type=Path, required=True)
    p_sync.add_argument("--sent-map", type=Path, required=True)
    p_sync.add_argument("--reviewer-chat-id", default=None)

    p_dec = sub.add_parser("record-decision", help="تسجيل رفض يدوي فقط (القبول ممنوع من سطر الأوامر — يُربط بسجل تليجرام عبر sync-decisions)")
    p_dec.add_argument("--state", type=Path, required=True)
    p_dec.add_argument("--clip-id", required=True)
    p_dec.add_argument("--decision", choices=["approve", "reject"], required=True)
    p_dec.add_argument("--reason", default="")

    p_reg = sub.add_parser("register-approved", help="ترقية المقاطع المقبولة أذنيًا فقط بعد مطابقة سجل تليجرام إلى manifest.json")
    p_reg.add_argument("--state", type=Path, required=True)
    p_reg.add_argument("--manifest", type=Path, default=paths.APP / "docs/kg_home/manifest.json")
    p_reg.add_argument("--app-root", type=Path, default=paths.APP)
    p_reg.add_argument("--source-root", type=Path, default=Path.cwd())
    p_reg.add_argument("--collector-log", type=Path, default=None)
    p_reg.add_argument("--sent-map", type=Path, default=None)
    p_reg.add_argument("--reviewer-chat-id", default=None)
    p_reg.add_argument("--copy", action="store_true")

    p_ver = sub.add_parser("verify", help="فحص الـmanifest ومطابقة سجل تليجرام وملفات الصوت المسجَّلة")
    p_ver.add_argument("--manifest", type=Path, default=paths.APP / "docs/kg_home/manifest.json")
    p_ver.add_argument("--app-root", type=Path, default=paths.APP)
    p_ver.add_argument("--collector-log", type=Path, default=None)
    p_ver.add_argument("--sent-map", type=Path, default=None)
    p_ver.add_argument("--reviewer-chat-id", default=None)
    p_ver.add_argument("--skip-loudness", action="store_true")

    a = ap.parse_args()

    if a.cmd == "inventory":
        inv = build_inventory(include_l2=a.include_l2, pilot_only=a.pilot)
        payload = {"count": len(inv), "model": DEFAULT_TTS_MODEL, "voice": DEFAULT_TTS_VOICE, "items": inv}
        text = json.dumps(payload, ensure_ascii=False, indent=2) + "\n"
        if a.out:
            a.out.parent.mkdir(parents=True, exist_ok=True)
            a.out.write_text(text, encoding="utf-8")
            print(f"wrote {len(inv)} clips -> {a.out}")
        else:
            print(text)
        return

    if a.cmd == "process":
        res = process_audio_file(a.src, a.dst, trim_silence=not a.no_trim)
        print(json.dumps(res, ensure_ascii=False, indent=2))
        return

    if a.cmd == "generate":
        inv = build_inventory(include_l2=a.include_l2, pilot_only=a.pilot)
        if a.clip_ids:
            want = set(a.clip_ids)
            inv = [it for it in inv if it["clip_id"] in want]
        state = load_state(a.state)
        state["model"] = a.model
        state["voice"] = a.voice
        a.out_dir.mkdir(parents=True, exist_ok=True)
        generated, skipped = 0, 0
        for item in inv:
            cid = item["clip_id"]
            rec = state["clips"].get(cid)
            ok, att, why = can_generate_attempt(rec)
            if not ok:
                skipped += 1
                print(f"[skip] {cid}: {why} (attempt={att})")
                continue
            prompts = build_prompt_variants(item)
            prompt = prompts[min(att - 1, len(prompts) - 1)]
            pcm = synth_gemini_tts_pcm(prompt, model=a.model, voice=a.voice)
            raw_wav = a.out_dir / "raw" / f"{cid}_a{att}.wav"
            pcm_to_wav(pcm, raw_wav)
            out_m4a = a.out_dir / "processed" / f"{cid}_a{att}.m4a"
            metrics = process_audio_file(raw_wav, out_m4a)
            base_rec = dict(rec or {})
            base_rec.update({
                "clip_id": cid,
                "kind": item["kind"],
                "key": item["key"],
                "display_ar": item["display_ar"],
                "spoken_text": item["spoken_text"],
                "rel_path": item["rel_path"],
                "source": "tts",
                "model": a.model,
                "voice": a.voice,
                "ear_approved": False,
                "status": "pending_ear_review",
                "attempt": att,
                "rejections": int(base_rec.get("rejections", 0)),
                "local_file": str(out_m4a),
                "sha256": metrics["sha256"],
                "bytes": metrics["bytes"],
                "duration_s": metrics["duration_s"],
                "integrated_lufs": metrics["integrated_lufs"],
                "true_peak_dbfs": metrics["true_peak_dbfs"],
            })
            state["clips"][cid] = base_rec
            save_state(a.state, state)
            generated += 1
            print(f"[ok] {cid} (a={att}): {metrics['duration_s']}s {metrics['integrated_lufs']}LUFS TP={metrics['true_peak_dbfs']}dBFS sha={metrics['sha256'][:10]}")
            if a.sleep > 0:
                time.sleep(a.sleep)
        print(f"DONE: generated={generated} skipped={skipped} text_only={len(state['text_only_list'])}")
        return

    if a.cmd == "send-review-batch":
        token = _load_env_var("TELEGRAM_BOT_TOKEN")
        chat_id = a.chat_id or _load_env_var("TELEGRAM_ADMIN_USER_ID") or _load_env_var("TELEGRAM_CHAT_ID")
        if not token or not chat_id:
            raise SystemExit("TELEGRAM_BOT_TOKEN و chat_id مطلوبان لإرسال دفعة المراجعة")
        state = load_state(a.state)
        res = send_review_batch_telegram(
            state, sent_map_path=a.sent_map, bot_token=token, chat_id=chat_id, clip_ids=a.clip_ids, sleep_s=a.sleep
        )
        print(json.dumps(res, ensure_ascii=False, indent=2))
        return

    if a.cmd == "sync-decisions":
        reviewer_id = a.reviewer_chat_id or _load_env_var("KG_REVIEWER_CHAT_ID") or _load_env_var("TELEGRAM_ADMIN_USER_ID")
        if not reviewer_id:
            raise SystemExit("يجب تمرير --reviewer-chat-id أو ضبط KG_REVIEWER_CHAT_ID")
        state = load_state(a.state)
        res = sync_decisions_from_telegram(
            state,
            collector_events=load_collector_events(a.collector_log),
            sent_clips=load_sent_clips(a.sent_map),
            reviewer_chat_id=reviewer_id,
        )
        save_state(a.state, state)
        print(json.dumps(res, ensure_ascii=False, indent=2))
        return

    if a.cmd == "record-decision":
        if a.decision == "approve":
            raise SystemExit(
                "✗ ممنوع تسجيل موافقة TTS من سطر الأوامر وحدها — استخدم sync-decisions لقراءة ردّ المراجع الفعلي من سجل جامع تليجرام."
            )
        state = load_state(a.state)
        rec = record_ear_decision(state, a.clip_id, decision="reject", reason=a.reason)
        save_state(a.state, state)
        print(json.dumps(rec, ensure_ascii=False, indent=2))
        return

    if a.cmd == "register-approved":
        state = load_state(a.state)
        reviewer_id = a.reviewer_chat_id or _load_env_var("KG_REVIEWER_CHAT_ID") or _load_env_var("TELEGRAM_ADMIN_USER_ID")
        events = load_collector_events(a.collector_log) if a.collector_log else None
        sent = load_sent_clips(a.sent_map) if a.sent_map else None
        res = register_approved_into_manifest(
            state,
            manifest_path=a.manifest,
            app_root=a.app_root,
            source_root=a.source_root,
            collector_events=events,
            sent_clips=sent,
            reviewer_chat_id=reviewer_id or None,
            copy_files=a.copy,
        )
        print(json.dumps(res, ensure_ascii=False, indent=2))
        return

    if a.cmd == "verify":
        reviewer_id = a.reviewer_chat_id or _load_env_var("KG_REVIEWER_CHAT_ID") or _load_env_var("TELEGRAM_ADMIN_USER_ID")
        events = load_collector_events(a.collector_log) if a.collector_log else None
        sent = load_sent_clips(a.sent_map) if a.sent_map else None
        errs = verify_registered_audio(
            manifest_path=a.manifest,
            app_root=a.app_root,
            collector_events=events,
            sent_clips=sent,
            reviewer_chat_id=reviewer_id or None,
            check_loudness=not a.skip_loudness,
        )
        if errs:
            for e in errs:
                print("✗", e)
            sys.exit(1)
        print("KG_HOME AUDIO VERIFY OK")


if __name__ == "__main__":
    main()
