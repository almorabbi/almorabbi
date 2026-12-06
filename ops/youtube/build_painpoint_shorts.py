#!/usr/bin/env python3
"""Composite 7 Arabic pain-point Paper-Cut Shorts (VD17-VD23) from unique Flow clips + Gemini TTS."""
from __future__ import annotations

import argparse
import base64
import hashlib
import io
import json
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

from PIL import Image, ImageDraw, ImageFont
import qrcode
from qrcode.constants import ERROR_CORRECT_M

ROOT = Path(__file__).resolve().parents[2]
BASE_GO_URL = "https://tg-api.alsaba.cloud/go"
TARGET_LUFS = -16.0
FPS = 30
TRIM = (
    "silenceremove=start_periods=1:start_threshold=-50dB:start_silence=0.04,areverse,"
    "silenceremove=start_periods=1:start_threshold=-50dB:start_silence=0.08,areverse,aresample=44100,"
    "acompressor=threshold=0.1:ratio=3:attack=5:release=120"
)
LIMIT = "alimiter=limit=0.79:attack=3:release=60:level=disabled"

INTERACTIONS_URL = "https://generativelanguage.googleapis.com/v1beta/interactions"
VOICE_STYLE = (
    "Warm, calm, compassionate tone speaking to Muslim parents. "
    "Clear eloquent Modern Standard Arabic, measured confident cadence, zero exaggeration."
)

PAINPOINT_SPECS: list[dict[str, Any]] = [
    {
        "slug": "pp_01_prayer_joy",
        "ref": "VD17",
        "clips": ("pp_01.mp4", "pp_02.mp4"),
        "scenes": [
            {
                "badge": "الصلاة بلا صراخ • ١/٢",
                "title": "لماذا يتهرّب أكثر من نصف الأطفال <span class=\"gold\">من الصلاة؟</span>",
                "sub": "لأنها تصلهم كأمرٍ متشنّج… لا كصحبة دافئة وباب للطمأنينة.",
                "voice": "هل يتهرّب طفلك من الصلاة عند التوجيه؟ الأمر المتشنّج يباعد، بينما السجادة المشتركة تفتح قلبه.",
                "show_qr": False,
            },
            {
                "badge": "خطوة البيت الهادئ • ٢/٢",
                "title": "اجعلها <span class=\"gold\">رفقةً لا تفتيشًا</span>",
                "sub": "ابدأ بدعوة هادئة لركعتين معًا، وتدرّج معه حسب عمره داخل تطبيق المربّي.",
                "voice": "ابدأ بدعوة دافئة لركعتين معًا، واكتشف خطة تحبيب الصلاة لعمر طفلك في تطبيق المربّي — مجانًا لوجه الله.",
                "show_qr": True,
            },
        ],
    },
    {
        "slug": "pp_02_tantrum_calm",
        "ref": "VD18",
        "clips": ("pp_03.mp4", "pp_04.mp4"),
        "scenes": [
            {
                "badge": "الغضب والعناد • ١/٢",
                "title": "في ذروة الصراخ… <span class=\"gold\">عقل طفلك لا يسمع المحاضرات</span>",
                "sub": "٤٤٪ من التوتر اليومي يشتعل لأننا نعظ وقت اشتداد الموجة.",
                "voice": "في ذروة نوبة الغضب والعناد، لا تصل أي موعظة إلى عقل الطفل… الأمان أولًا ثم الحوار.",
                "show_qr": False,
            },
            {
                "badge": "٣ خطوات احتواء • ٢/٢",
                "title": "تنفّس، <span class=\"gold\">انزل لمستوى عينيه</span>، ثم سمّ الشعور",
                "sub": "بعد السكون تأتي القاعدة الحازمة بلا صراخ ولا انكسار في تطبيق المربّي.",
                "voice": "تنفّس، انزل لمستوى عينيه، وسمّ شعوره بهدوء… خطوات الاحتواء العملية لعمره جاهزة في تطبيق المربّي.",
                "show_qr": True,
            },
        ],
    },
    {
        "slug": "pp_03_lying_safety",
        "ref": "VD19",
        "clips": ("pp_05.mp4", "pp_06.mp4"),
        "scenes": [
            {
                "badge": "الكذب عند الصغار • ١/٢",
                "title": "طفلك لا يكذب لسوء خُلُق… <span class=\"gold\">بل خوفًا من ردّة فعلك</span>",
                "sub": "٣١٪ من الأهل يدفعون الصغير للإنكار بسؤال «هل كسرت هذا؟».",
                "voice": "أكثر كذب الصغار ليس سوء خُلُق، بل هروب من الخوف حين نسألهم بغضب: هل أنت من كسر هذا؟",
                "show_qr": False,
            },
            {
                "badge": "افتح باب الأمان • ٢/٢",
                "title": "بدّل التفتيش بـ: <span class=\"gold\">كيف نُصلح ما حدث معًا؟</span>",
                "sub": "الأمان يبني الصدق، والصدق يثمر شجاعة داخل تطبيق المربّي.",
                "voice": "بدّل سؤال التحقيق بجملة: هيا نُصلح ما حدث معًا؛ فالأمان هو المفتاح الأول للصدق. حمّل المربّي مجانًا.",
                "show_qr": True,
            },
        ],
    },
    {
        "slug": "pp_04_five_min_bedtime",
        "ref": "VD20",
        "clips": ("pp_07.mp4", "pp_08.mp4"),
        "scenes": [
            {
                "badge": "٥ دقائق قبل النوم • ١/٢",
                "title": "يوم مزدحم… <span class=\"gold\">هل تكفي ٥ دقائق صادقة قبل النوم؟</span>",
                "sub": "الطفل الذي ينام مطمئنًا يستيقظ أكثر تعاونًا وهدوءًا.",
                "voice": "بعد يومٍ حافل بالضغوط، قد تغيّر خمس دقائق هادئة قبل النوم مزاج طفلك وسلوكه غدًا بالكامل.",
                "show_qr": False,
            },
            {
                "badge": "روتين السكينة • ٢/٢",
                "title": "أغلق الشاشة، <span class=\"gold\">اقرأ سطرين مع دعاء قصير</span>",
                "sub": "عشرون حكاية هادئة وأذكار ما قبل النوم مرتّبة لعمر طفلك في المربّي.",
                "voice": "أغلق الشاشة، وامنحه دعاءً وحكاية قصيرة تبني أمانه. الحكايات اليومية جاهزة لك في تطبيق المربّي مجانًا.",
                "show_qr": True,
            },
        ],
    },
    {
        "slug": "pp_05_screen_handover",
        "ref": "VD21",
        "clips": ("pp_09.mp4", "pp_10.mp4"),
        "scenes": [
            {
                "badge": "سحب الشاشة بهدوء • ١/٢",
                "title": "سحب الهاتف فجأة <span class=\"gold\">يُشعل البكاء كل مرة</span>",
                "sub": "لا تترك فراغًا صامتًا؛ جهّز جسر انتقال من دقيقتين قبل انتهاء الوقت.",
                "voice": "سحب الهاتف فجأة يترك فراغًا يشعل البكاء؛ بينما البديل الحركي أو الورقي ينهي الشاشة بهدوء.",
                "show_qr": False,
            },
            {
                "badge": "جسر في ٣ دقائق • ٢/٢",
                "title": "نبّه قبل النهاية، ثم <span class=\"gold\">اعرض نشاطًا ملموسًا فورًا</span>",
                "sub": "أوراق عمل وأنشطة منزلية بلا شاشة داخل تطبيق المربّي ووضع «روضة البيت».",
                "voice": "نبّهه قبل الإغلاق، ثم انتقل مباشرةً إلى نشاط ملموس من أنشطة المربّي وروضة البيت الخالية من الشاشات.",
                "show_qr": True,
            },
        ],
    },
    {
        "slug": "pp_06_quran_love",
        "ref": "VD22",
        "clips": ("pp_11.mp4", "pp_12.mp4"),
        "scenes": [
            {
                "badge": "القرآن والطفل • ١/٢",
                "title": "تحبيب القرآن <span class=\"gold\">يسبق التنافس على عدد الصفحات</span>",
                "sub": "الضغط والمقارنة مع الآخرين قد ينفّران الصغير قبل أن يتذوّق الآيات.",
                "voice": "تحبيب الطفل في كتاب الله أهم وأسبق من سباق عدد الصفحات والمقارنة المرهقة.",
                "show_qr": False,
            },
            {
                "badge": "سماع يومي وترديد • ٢/٢",
                "title": "ورد قصير <span class=\"gold\">بصوت قرّاء حقيقيين</span> في جوٍّ آمن",
                "sub": "استماع وترديد متدرّج حسب السن مع معاني الآيات في تطبيق المربّي مجانًا.",
                "voice": "ابدأ بسماع وترديد آيات قصيرة بصوت قرّاء حقيقيين في بيتٍ هادئ… متاح مجانًا لوجه الله في المربّي.",
                "show_qr": True,
            },
        ],
    },
    {
        "slug": "pp_07_mistake_punishment",
        "ref": "VD23",
        "clips": ("pp_13.mp4", "pp_14.mp4"),
        "scenes": [
            {
                "badge": "أخطاء التوجيه • ١/٢",
                "title": "التقويم لحظة الغضب <span class=\"gold\">يُعلّم الخوف لا الصواب</span>",
                "sub": "حين يعلو الصراخ يغلق الطفل أذنه ويدافع عن نفسه فقط.",
                "voice": "التوجيه لحظة الانفعال يُعلّم الطفل الخوف من غضبك، ولا يعلّمه لماذا كان الفعل خطأً.",
                "show_qr": False,
            },
            {
                "badge": "التدرّج والرحمة • ٢/٢",
                "title": "أجّل العتاب ١٠ دقائق… <span class=\"gold\">فتصل كلمتك أعمق</span>",
                "sub": "بدائل تأديب هادئة تحفظ كرامة الطفل وهيبة المربّي في تطبيق المربّي.",
                "voice": "توقّف عشر دقائق حتى يهدأ الصوت؛ فالكلمة الرحيمة الحازمة تبقى أثرًا في القلب. حمّل المربّي مجانًا.",
                "show_qr": True,
            },
        ],
    },
]


def load_api_key(env_file: Path | None = None) -> str:
    if os.environ.get("GEMINI_API_KEY"):
        return os.environ["GEMINI_API_KEY"].strip().strip("'\"")
    cand = env_file or (ROOT / ".env")
    if cand.is_file():
        for line in cand.read_text(encoding="utf-8").splitlines():
            if line.strip().startswith("GEMINI_API_KEY="):
                return line.split("=", 1)[1].strip().strip("'\"")
    raise RuntimeError("GEMINI_API_KEY not found in environment or .env")


def chrome_bin() -> str:
    for name in ("google-chrome", "chromium", "chromium-browser"):
        p = shutil.which(name)
        if p:
            return p
    raise RuntimeError("google-chrome / chromium not found")


def qr_svg(url: str) -> str:
    qr = qrcode.QRCode(version=None, error_correction=ERROR_CORRECT_M, box_size=1, border=1)
    qr.add_data(url)
    qr.make(fit=True)
    m = qr.get_matrix()
    n = len(m)
    rects = [
        f'<rect x="{x}" y="{y}" width="1.03" height="1.03" fill="#094A40"/>'
        for y, row in enumerate(m)
        for x, cell in enumerate(row)
        if cell
    ]
    return (
        f'<svg viewBox="0 0 {n} {n}" xmlns="http://www.w3.org/2000/svg">'
        f'<rect width="{n}" height="{n}" fill="#FBF1DE"/>{"".join(rects)}</svg>'
    )


def font_faces(fonts_dir: Path) -> str:
    weights = [
        ("Cairo", 400, "Cairo-Regular.ttf"),
        ("Cairo", 600, "Cairo-SemiBold.ttf"),
        ("Cairo", 700, "Cairo-Bold.ttf"),
        ("Cairo", 800, "Cairo-ExtraBold.ttf"),
        ("Cairo", 900, "Cairo-Black.ttf"),
        ("Tajawal", 700, "Tajawal-Bold.ttf"),
    ]
    blocks = []
    for fam, wt, fn in weights:
        fp = fonts_dir / fn
        if fp.is_file():
            blocks.append(
                f"@font-face {{ font-family: '{fam}'; font-weight: {wt}; "
                f"src: url('{fp.resolve().as_uri()}') format('truetype'); }}"
            )
    return "\n".join(blocks)


def render_transparent_plate(browser: str, html_text: str, out_png: Path, check_y: int) -> None:
    out_png.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        html_file = Path(tmp) / "plate.html"
        html_file.write_text(html_text, encoding="utf-8")
        subprocess.run(
            [
                browser,
                "--headless=new",
                "--no-sandbox",
                "--disable-gpu",
                "--hide-scrollbars",
                "--force-device-scale-factor=1",
                "--window-size=1080,1920",
                "--allow-file-access-from-files",
                "--default-background-color=00000000",
                "--virtual-time-budget=3000",
                f"--screenshot={out_png}",
                html_file.as_uri(),
            ],
            check=True,
            capture_output=True,
        )
    im = Image.open(out_png)
    if im.mode != "RGBA":
        raise RuntimeError(f"Expected RGBA overlay, got {im.mode} on {out_png}")
    alpha_center = im.getpixel((540, check_y))[3]
    if alpha_center > 20:
        raise RuntimeError(f"Transparent center check failed ({alpha_center}) on {out_png}")


def build_overlay_html(spec: dict[str, Any], scene: dict[str, Any], fonts_dir: Path, logo_path: Path) -> str:
    logo_uri = logo_path.resolve().as_uri() if logo_path.is_file() else ""
    logo_img = f'<img src="{logo_uri}" alt="">' if logo_uri else ""
    qr_block = ""
    if scene.get("show_qr"):
        qr = qr_svg(f"{BASE_GO_URL}?ref={spec['ref']}&utm_content={spec['slug']}")
        qr_block = f"""
        <div class="cta-box">
          <div class="qr-card">{qr}</div>
          <div class="cta-t">حمّل تطبيق «المربّي» مجانًا على أندرويد</div>
          <div class="cta-s">مجاني بالكامل لوجه الله • بلا إعلانات ولا اشتراكات ({spec['ref']})</div>
        </div>"""
    return f"""<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head><meta charset="utf-8"><style>
{font_faces(fonts_dir)}
* {{ box-sizing: border-box; margin: 0; padding: 0; }}
html, body {{
  width: 1080px; height: 1920px; overflow: hidden;
  font-family: 'Cairo', 'Tajawal', sans-serif;
  background: transparent !important; color: #FBF1DE;
}}
.plate {{ position: relative; width: 1080px; height: 1920px; background: transparent; }}
.scrim {{
  position: absolute; inset: 0;
  background: linear-gradient(180deg,
    rgba(6,53,46,0.93) 0%,
    rgba(6,53,46,0.72) 23%,
    rgba(6,53,46,0.00) 36%,
    rgba(6,53,46,0.00) 77%,
    rgba(6,53,46,0.88) 91%,
    rgba(6,53,46,0.96) 100%);
}}
.head {{ position: relative; z-index: 2; padding: 108px 70px 0; }}
.badge {{
  display: inline-flex; align-items: center; gap: 12px;
  padding: 10px 24px; border-radius: 999px;
  background: rgba(15,107,92,0.90); border: 1.5px solid rgba(247,197,72,0.75);
  font-size: 25px; font-weight: 700; color: #FCE297; margin-bottom: 18px;
  box-shadow: 0 8px 24px rgba(0,0,0,0.3);
}}
.badge img {{ width: 38px; height: 38px; border-radius: 50%; }}
h1 {{
  font-size: 56px; font-weight: 900; line-height: 1.30; color: #FBF1DE;
  text-shadow: 0 4px 20px rgba(0,0,0,0.75); margin-bottom: 12px;
}}
h1 .gold {{ color: #F7C548; }}
.body {{
  font-size: 30px; font-weight: 600; line-height: 1.44; color: #EADBC0;
  text-shadow: 0 2px 12px rgba(0,0,0,0.68);
}}
.cta-box {{
  position: absolute; left: 92px; right: 92px; bottom: 220px; z-index: 3;
  padding: 26px 28px; border-radius: 28px; text-align: center;
  background: rgba(6,53,46,0.93); border: 2px solid #F7C548;
  box-shadow: 0 24px 60px rgba(0,0,0,0.52);
}}
.qr-card {{
  width: 204px; height: 204px; margin: 0 auto 14px; padding: 10px;
  border-radius: 20px; background: #FBF1DE; border: 3px solid #F7C548;
}}
.qr-card svg {{ width: 100%; height: 100%; display: block; }}
.cta-t {{ font-size: 32px; font-weight: 900; color: #F7C548; margin-bottom: 6px; }}
.cta-s {{ font-size: 22px; font-weight: 600; color: #FBF1DE; }}
.bottom-bar {{
  position: absolute; left: 70px; right: 70px; bottom: 96px; z-index: 3;
  display: flex; align-items: center; justify-content: space-between;
  padding: 16px 26px; border-radius: 20px;
  background: rgba(6,53,46,0.90); border: 1.5px solid rgba(247,197,72,0.45);
  font-size: 23px; font-weight: 700; color: #FCE297;
}}
</style></head>
<body>
<div class="plate">
  <div class="scrim"></div>
  <div class="head">
    <div class="badge">{logo_img}<span>{scene['badge']}</span></div>
    <h1>{scene['title']}</h1>
    <div class="body">{scene['sub']}</div>
  </div>
  {qr_block}
  <div class="bottom-bar">
    <span>تطبيق المربّي • مجاني لوجه الله</span>
    <span>كود: {spec['ref']}</span>
  </div>
</div>
</body></html>"""


def _extract_interactions_audio(data: dict[str, Any]) -> bytes:
    """Extract base64-decoded audio bytes from a Gemini Interactions API response."""
    audio_b64: str | None = None
    for step in data.get("steps") or []:
        if not isinstance(step, dict) or step.get("type") != "model_output":
            continue
        for item in step.get("content") or []:
            if isinstance(item, dict) and item.get("type") == "audio" and item.get("data"):
                audio_b64 = item["data"]
    if not audio_b64:
        raise RuntimeError(f"Gemini Interactions response missing audio data: keys={list(data.keys())}")
    return base64.b64decode(audio_b64)


def _pcm_to_wav(pcm: bytes, out_wav: Path) -> None:
    out_wav.parent.mkdir(parents=True, exist_ok=True)
    if pcm[:4] == b"RIFF":
        with wave.open(io.BytesIO(pcm)) as w:
            if w.getnchannels() == 1 and w.getsampwidth() == 2 and w.getframerate() == 24000:
                frames = w.readframes(w.getnframes())
                with wave.open(str(out_wav), "wb") as out_w:
                    out_w.setnchannels(1)
                    out_w.setsampwidth(2)
                    out_w.setframerate(24000)
                    out_w.writeframes(frames)
                return
        subprocess.run(
            ["ffmpeg", "-v", "error", "-y", "-f", "wav", "-i", "-", "-ar", "24000", "-ac", "1", str(out_wav)],
            input=pcm,
            check=True,
        )
        return
    subprocess.run(
        ["ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", "24000", "-ac", "1", "-i", "-", str(out_wav)],
        input=pcm[: len(pcm) // 2 * 2],
        check=True,
    )


def synth_tts(prompt_text: str, out_raw: Path, api_key: str, voice: str = "Algieba") -> str:
    if out_raw.is_file() and out_raw.stat().st_size > 8000:
        return "cached"
    for model in ("gemini-3.8-flash-tts", "gemini-3.8-flash-lite-tts"):
        body = {
            "model": model,
            "input": [
                {
                    "type": "user_input",
                    "content": [
                        {
                            "type": "text",
                            "text": prompt_text,
                            "annotations": [{"type": "speech_metadata", "style": VOICE_STYLE}],
                        }
                    ],
                }
            ],
            "response_format": {"type": "audio"},
            "generation_config": {"speech_config": [{"voice": voice}]},
        }
        for attempt in range(3):
            try:
                req = urllib.request.Request(
                    INTERACTIONS_URL,
                    data=json.dumps(body).encode("utf-8"),
                    headers={"x-goog-api-key": api_key, "Content-Type": "application/json"},
                )
                with urllib.request.urlopen(req, timeout=120) as resp:
                    data = json.load(resp)
                _pcm_to_wav(_extract_interactions_audio(data), out_raw)
                return model
            except urllib.error.HTTPError as e:
                print(f"TTS {model} HTTP {e.code} attempt {attempt + 1}", file=sys.stderr)
                if e.code in (400, 404, 429):
                    break
                time.sleep(3)
            except Exception as e:
                print(f"TTS {model} err {type(e).__name__}: {e}", file=sys.stderr)
                time.sleep(3)
    raise RuntimeError(f"All TTS models failed for {out_raw.name}")


def _measure_lufs(path: Path, filt: str = "") -> float:
    chain = (filt + "," if filt else "") + "ebur128=peak=true:framelog=quiet"
    err = subprocess.run(
        ["ffmpeg", "-nostats", "-i", str(path), "-af", chain, "-f", "null", "-"],
        capture_output=True,
        text=True,
    ).stderr
    summary = err[err.rfind("Summary:"):]
    m = re.search(r"I:\s+(-?[\d.]+) LUFS", summary)
    return float(m.group(1)) if m else -20.0


def normalize_wav(raw_wav: Path, out_wav: Path) -> float:
    out_wav.parent.mkdir(parents=True, exist_ok=True)
    lufs = _measure_lufs(raw_wav, TRIM)
    gain = TARGET_LUFS - lufs
    lufs2 = _measure_lufs(raw_wav, f"{TRIM},volume={gain:.2f}dB,{LIMIT}")
    gain += TARGET_LUFS - lufs2
    with tempfile.TemporaryDirectory() as tmp:
        tmp_w = Path(tmp) / "norm.wav"
        subprocess.run(
            ["ffmpeg", "-v", "error", "-y", "-i", str(raw_wav), "-af", f"{TRIM},volume={gain:.2f}dB,{LIMIT}", str(tmp_w)],
            check=True,
        )
        dur = probe_duration(tmp_w)
        fade = f"afade=t=in:d=0.02,afade=t=out:st={max(0.0, dur - 0.05):.3f}:d=0.05"
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(tmp_w), "-af", fade, "-ar", "44100", "-ac", "1", str(out_wav)], check=True)
    return dur


def probe_duration(path: Path) -> float:
    out = subprocess.check_output(
        ["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(path)],
        text=True,
    ).strip()
    return float(out)


def verify_unique_raw_clips(raw_dir: Path, specs: list[dict[str, Any]]) -> None:
    expected = [clip for item in specs for clip in item["clips"]]
    assert len(set(expected)) == len(expected), f"Duplicate clip references in specs: {expected}"
    digests: set[str] = set()
    for clip_name in expected:
        cp = raw_dir / clip_name
        if not cp.is_file() or cp.stat().st_size < 100_000:
            raise FileNotFoundError(f"Missing/empty Flow raw clip: {cp}")
        digest = hashlib.sha256(cp.read_bytes()).hexdigest()
        if digest in digests:
            raise ValueError(f"Duplicate raw clip binary sha256 detected for {clip_name}")
        digests.add(digest)


def build_raw_strip(raw_dir: Path, out_png: Path, specs: list[dict[str, Any]]) -> Path:
    verify_unique_raw_clips(raw_dir, specs)
    clips = [raw_dir / clip for item in specs for clip in item["clips"]]
    tw, th, pad, lh = 220, 391, 12, 26
    cols, rows = 7, 2
    sheet = Image.new("RGB", (cols * tw + (cols + 1) * pad, rows * (th + lh) + (rows + 1) * pad), (9, 74, 64))
    draw = ImageDraw.Draw(sheet)
    font = ImageFont.load_default()
    with tempfile.TemporaryDirectory() as tmp:
        for idx, cp in enumerate(clips):
            dur = probe_duration(cp)
            fp = Path(tmp) / f"f_{idx}.png"
            subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", f"{min(4.0, dur * 0.5):.2f}", "-i", str(cp), "-frames:v", "1", str(fp)], check=True)
            im = Image.open(fp).convert("RGB").resize((tw, th), Image.Resampling.LANCZOS)
            c = idx % cols
            r = idx // cols
            x = pad + c * (tw + pad)
            y = pad + r * (th + lh + pad)
            sheet.paste(im, (x, y))
            draw.text((x + 4, y + th + 4), f"{cp.stem} ({dur:.1f}s)", fill=(251, 241, 222), font=font)
    out_png.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out_png, "PNG")
    return out_png


def build_short(
    spec: dict[str, Any],
    *,
    pack_dir: Path,
    fonts_dir: Path,
    logo_path: Path,
    browser: str,
    api_key: str,
) -> Path:
    slug = spec["slug"]
    raw_dir = pack_dir / "raw_clips"
    ov_dir = pack_dir / "overlays" / slug
    voice_dir = pack_dir / "voices" / slug
    reels_dir = pack_dir / "reels"
    reels_dir.mkdir(parents=True, exist_ok=True)
    out_mp4 = reels_dir / f"{slug}.mp4"

    with tempfile.TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)
        segs: list[Path] = []
        for idx, (clip_name, scene) in enumerate(zip(spec["clips"], spec["scenes"]), 1):
            raw_clip = raw_dir / clip_name
            raw_dur = probe_duration(raw_clip)
            raw_wav = voice_dir / f"line_{idx}_raw.wav"
            norm_wav = voice_dir / f"line_{idx}_norm.wav"
            synth_tts(scene["voice"], raw_wav, api_key)
            voice_dur = normalize_wav(raw_wav, norm_wav)
            scene_dur = max(7.5, voice_dur + 1.1)
            ov_png = ov_dir / f"ov_{idx}.png"
            render_transparent_plate(browser, build_overlay_html(spec, scene, fonts_dir, logo_path), ov_png, 760 if scene.get("show_qr") else 1020)

            stretch = max(1.0, (scene_dur + 0.15) / max(1.0, raw_dur))
            seg_mp4 = tmp_dir / f"seg_{idx}.mp4"
            fc = (
                f"[0:v]setpts={stretch:.5f}*PTS,fps={FPS},"
                f"scale=1080:1920:force_original_aspect_ratio=increase:flags=lanczos,"
                f"crop=1080:1920,format=rgba[vid];"
                f"[vid][1:v]overlay=0:0:format=auto,"
                f"fade=t=in:st=0:d=0.25,fade=t=out:st={scene_dur - 0.25:.2f}:d=0.25,format=yuv420p[vout];"
                f"[2:a]adelay=350|350,apad=whole_dur={scene_dur:.3f}[aout]"
            )
            subprocess.run(
                [
                    "ffmpeg", "-v", "error", "-y",
                    "-i", str(raw_clip),
                    "-i", str(ov_png),
                    "-i", str(norm_wav),
                    "-filter_complex", fc,
                    "-map", "[vout]", "-map", "[aout]",
                    "-t", f"{scene_dur:.3f}",
                    "-c:v", "libx264", "-preset", "medium", "-crf", "18", "-pix_fmt", "yuv420p",
                    "-c:a", "aac", "-b:a", "128k", "-ar", "44100", "-ac", "1",
                    str(seg_mp4),
                ],
                check=True,
            )
            segs.append(seg_mp4)

        concat_txt = tmp_dir / "concat.txt"
        concat_txt.write_text("".join(f"file '{s}'\n" for s in segs), encoding="utf-8")
        subprocess.run(
            ["ffmpeg", "-v", "error", "-y", "-f", "concat", "-safe", "0", "-i", str(concat_txt), "-c", "copy", "-movflags", "+faststart", str(out_mp4)],
            check=True,
        )
    print(f"OK Short: {out_mp4.name} ({probe_duration(out_mp4):.1f}s)")
    return out_mp4


def build_storyboard(pack_dir: Path, specs: list[dict[str, Any]], out_png: Path) -> Path:
    tw, th, pad, lh = 220, 391, 12, 26
    cols, rows = 7, 2
    sheet = Image.new("RGB", (cols * tw + (cols + 1) * pad, rows * (th + lh) + (rows + 1) * pad), (9, 74, 64))
    draw = ImageDraw.Draw(sheet)
    font = ImageFont.load_default()
    with tempfile.TemporaryDirectory() as tmp:
        for col, spec in enumerate(specs):
            mp4 = pack_dir / "reels" / f"{spec['slug']}.mp4"
            dur = probe_duration(mp4)
            for row_idx, ts in enumerate((min(2.5, dur * 0.2), max(dur - 2.0, dur * 0.78))):
                fp = Path(tmp) / f"s_{col}_{row_idx}.png"
                subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", f"{ts:.2f}", "-i", str(mp4), "-frames:v", "1", str(fp)], check=True)
                im = Image.open(fp).convert("RGB").resize((tw, th), Image.Resampling.LANCZOS)
                x = pad + col * (tw + pad)
                y = pad + row_idx * (th + lh + pad)
                sheet.paste(im, (x, y))
                draw.text((x + 4, y + th + 4), f"{spec['ref']} {spec['slug'][:14]} ({dur:.1f}s)", fill=(251, 241, 222), font=font)
    out_png.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out_png, "PNG")
    return out_png


def main() -> int:
    parser = argparse.ArgumentParser(description="Build voiced Flow Paper-Cut pain-point Shorts")
    parser.add_argument("--media-root", type=Path, default=ROOT / "scratch")
    parser.add_argument("--env-file", type=Path, default=None)
    parser.add_argument("--only-raw-strip", action="store_true")
    parser.add_argument("--only-tts", action="store_true")
    args = parser.parse_args()

    pack_dir = args.media_root / "launch" / "painpoint_ultra_pack"
    raw_dir = pack_dir / "raw_clips"
    if args.only_tts:
        api_key = load_api_key(args.env_file)
        for spec in PAINPOINT_SPECS:
            voice_dir = pack_dir / "voices" / spec["slug"]
            for idx, scene in enumerate(spec["scenes"], 1):
                raw_wav = voice_dir / f"line_{idx}_raw.wav"
                norm_wav = voice_dir / f"line_{idx}_norm.wav"
                model = synth_tts(scene["voice"], raw_wav, api_key)
                dur = normalize_wav(raw_wav, norm_wav)
                print(f"OK TTS {spec['slug']} line {idx}: {dur:.2f}s ({model})")
        return 0

    strip = build_raw_strip(raw_dir, pack_dir / "frames" / "painpoint_raw_strip.png", PAINPOINT_SPECS)
    print(f"OK raw strip: {strip}")
    if args.only_raw_strip:
        return 0

    api_key = load_api_key(args.env_file)
    browser = chrome_bin()
    fonts_dir = ROOT / "mobile" / "assets" / "google_fonts"
    logo_path = ROOT / "remotion-reels" / "public" / "noor" / "app_logo_round.png"
    for spec in PAINPOINT_SPECS:
        build_short(spec, pack_dir=pack_dir, fonts_dir=fonts_dir, logo_path=logo_path, browser=browser, api_key=api_key)
    sb = build_storyboard(pack_dir, PAINPOINT_SPECS, pack_dir / "frames" / "painpoint_reels_storyboard.png")
    print(f"OK storyboard: {sb}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
