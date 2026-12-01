"""Clean-media catalog, metadata builders, and pre-upload validation for Al-Morabbi YouTube.

Only Category 1 (verified face-free in-app media), Category 2 (Blender 3D Paper-Cut),
and Category 3 (Google Flow Paper-Cut motion reels) are admitted here. Flat 2D
slides, faces, background music, personal identifiers, and raw Play links are rejected.
"""
from __future__ import annotations

from dataclasses import dataclass
import hashlib
import json
import os
import re
import subprocess
from pathlib import Path
from typing import Any, Iterable, Literal

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT) not in os.sys.path:
    os.sys.path.insert(0, str(ROOT))

from ops.tools import buffer_guard

BASE_GO_URL = "https://tg-api.alsaba.cloud/go"
FORBIDDEN_URL_TOKENS = ("play.google.com", "utm_campaign=")
DEPRECATED_PATH_TOKENS = (
    "noor-campaign",
    "reels_output",
    "reels_v2",
    "story-alive",
    "anbiya",
    "quarantine_faces_rejected",
    "_15s",
    "papercut_ar",
    "v2_almorabbi",
)
# Positive paid/subscription phrasing without flagging negation ("بلا اشتراكات" / "zero subscriptions").
_PAID_PITCH_RE = re.compile(
    r"(?<!بلا\s)(?<!بدون\s)(?<!zero\s)(?<!no\s)\b(اشتراك\s*مدفوع|خصم\s*خاص|سعر\s*الباقة|paid\s+plan|pro\s+tier)\b",
    re.IGNORECASE,
)
_REWARD_PROMISE_RE = re.compile(r"(ثواب\s+مضمون|أجر\s+كبير|نضمن\s+لك\s+الأجر|guaranteed\s+reward)", re.IGNORECASE)
HELD_VIDEO_REFS = frozenset({"VD35", "VD36", "VD37", "VD38", "VD39", "VD40", "VD41", "VD42"})


@dataclass(frozen=True)
class VideoAsset:
    """Single curated YouTube Short or 16:9 VOD entry."""

    slug: str
    content_type: Literal["short", "vod"]
    category: Literal["cat1_app", "cat2_blender", "cat3_flow"]
    lang: Literal["ar", "en"]
    rel_path: str
    clip_group: str
    video_ref: str
    desc_ref: str
    title: str
    hook: str
    summary: str
    question: str
    tags: tuple[str, ...]
    priority: int
    contains_synthetic_media: bool = True
    category_id: str = "27"  # Education
    kg_disclaimer: bool = False
    hold_reason: str | None = None

    def resolve_path(self, media_root: Path) -> Path:
        return media_root / self.rel_path

    def tracked_url(self, api_base_url: str = BASE_GO_URL) -> str:
        base_api = api_base_url.rstrip("/")
        if base_api.endswith("/go"):
            base_api = base_api[:-3]
        return buffer_guard.build_go_url(
            base_api,
            self.desc_ref,
            utm_content=self.slug,
            lang="en" if self.lang == "en" else None,
        )

    def build_description(self, api_base_url: str = BASE_GO_URL) -> str:
        url = self.tracked_url(api_base_url)
        if self.lang == "ar":
            disclaimer = (
                "ملاحظة: «روضة البيت» برنامج منزلي غير رسمي يُعين الأهل في التأسيس ولا يغني عن المدرسة أو التقييم المختص.\n"
                if self.kg_disclaimer
                else ""
            )
            short_tag = "\n#Shorts #المربّي #تربية_إسلامية" if self.content_type == "short" else "\n#المربّي #روضة_البيت #تربية_الأطفال"
            return (
                f"{self.summary}\n\n"
                f"حمّل تطبيق «المربّي» للأندرويد مجانًا بالكامل لوجه الله — بلا إعلانات ولا اشتراكات:\n"
                f"{url}\n\n"
                f"{disclaimer}"
                f"كود الفيديو: {self.video_ref} | مصدر التتبع: {self.desc_ref}"
                f"{short_tag}"
            ).strip()
        disclaimer = (
            "Note: KG at Home is an unofficial parent-guided home companion and does not replace formal schooling.\n"
            if self.kg_disclaimer
            else ""
        )
        short_tag = "\n#Shorts #AlMorabbi #MuslimParenting" if self.content_type == "short" else "\n#AlMorabbi #KGatHome #ScreenFreeKids"
        return (
            f"{self.summary}\n\n"
            f"Download Al-Morabbi free forever on Android — zero ads and zero subscriptions:\n"
            f"{url}\n\n"
            f"{disclaimer}"
            f"Video ref: {self.video_ref} | Channel ref: {self.desc_ref}"
            f"{short_tag}"
        ).strip()

    def build_pinned_comment(self, api_base_url: str = BASE_GO_URL) -> str:
        url = self.tracked_url(api_base_url)
        if self.lang == "ar":
            return (
                f"{self.question}\n\n"
                f"تطبيق «المربّي» مجاني بالكامل لوجه الله بلا إعلانات ولا اشتراكات — رابط التحميل المباشر:\n"
                f"{url}"
            )
        return (
            f"{self.question}\n\n"
            f"Al-Morabbi is 100% free forever with zero ads or subscriptions — Android link:\n"
            f"{url}"
        )


def _blocked_terms() -> tuple[str, ...]:
    extra = [t.strip().lower() for t in os.environ.get("ALMORABBI_BLOCKED_NAMES", "").split(",") if t.strip()]
    return tuple(extra)


def _contains_forbidden_text(text: str) -> str | None:
    if "<" in text or ">" in text:
        return "angle brackets (< or >) are rejected by YouTube API"
    low = text.lower()
    for tok in FORBIDDEN_URL_TOKENS:
        if tok in low:
            return f"forbidden URL/tracking token {tok!r}"
    for term in _blocked_terms():
        if term in low:
            return f"blocked personal term matched"
    if _PAID_PITCH_RE.search(text):
        return "commercial pitch phrasing detected"
    if _REWARD_PROMISE_RE.search(text):
        return "reward promise detected"
    return None


def validate_metadata(item: VideoAsset, api_base_url: str = BASE_GO_URL) -> list[str]:
    """Validate metadata strings against YouTube limits and Al-Morabbi rules."""
    errors: list[str] = []
    title = item.title.strip()
    desc = item.build_description(api_base_url)
    comment = item.build_pinned_comment(api_base_url)
    norm_path = item.rel_path.lower()

    for bad_seg in DEPRECATED_PATH_TOKENS:
        if bad_seg in norm_path:
            errors.append(f"{item.slug}: path uses deprecated/forbidden token {bad_seg!r}")

    if not (1 <= len(title) <= 100):
        errors.append(f"{item.slug}: title length {len(title)} out of [1, 100]")
    if len(desc) > 5000:
        errors.append(f"{item.slug}: description length {len(desc)} exceeds 5000")
    joined_tags = ",".join(item.tags)
    if len(joined_tags) > 500:
        errors.append(f"{item.slug}: tags joined length {len(joined_tags)} exceeds 500")
    if not item.contains_synthetic_media:
        errors.append(f"{item.slug}: contains_synthetic_media must be True")

    for field_name, value in (("title", title), ("description", desc), ("comment", comment), ("tags", joined_tags)):
        err = _contains_forbidden_text(value)
        if err:
            errors.append(f"{item.slug} ({field_name}): {err}")

    if "https://tg-api.alsaba.cloud/go?ref=" not in desc:
        errors.append(f"{item.slug}: description missing tracked /go?ref= URL")
    if "https://tg-api.alsaba.cloud/go?ref=" not in comment:
        errors.append(f"{item.slug}: pinned comment missing tracked /go?ref= URL")
    return errors


def probe_video_specs(path: Path) -> dict[str, Any]:
    """Probe MP4 streams, duration, and sha256 via ffprobe."""
    out = subprocess.check_output(
        [
            "ffprobe",
            "-v",
            "error",
            "-show_entries",
            "format=duration,size:stream=codec_type,codec_name,width,height,pix_fmt",
            "-of",
            "json",
            str(path),
        ],
        text=True,
    )
    data = json.loads(out)
    fmt = data.get("format", {})
    streams = data.get("streams", [])
    v_streams = [s for s in streams if s.get("codec_type") == "video"]
    a_streams = [s for s in streams if s.get("codec_type") == "audio"]
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    v0 = v_streams[0] if v_streams else {}
    return {
        "duration": float(fmt.get("duration") or 0.0),
        "size": int(fmt.get("size") or path.stat().st_size),
        "width": int(v0.get("width") or 0),
        "height": int(v0.get("height") or 0),
        "video_codec": str(v0.get("codec_name") or ""),
        "pix_fmt": str(v0.get("pix_fmt") or ""),
        "has_audio": len(a_streams) > 0,
        "audio_codec": str(a_streams[0].get("codec_name") or "") if a_streams else "",
        "sha256": h.hexdigest(),
    }


def validate_video_file(item: VideoAsset, media_root: Path) -> tuple[list[str], dict[str, Any]]:
    """Verify local MP4 exists and conforms to Short/VOD geometric and audio gates."""
    path = item.resolve_path(media_root)
    if not path.is_file():
        return [f"{item.slug}: missing video file {path}"], {}
    if path.stat().st_size < 50_000:
        return [f"{item.slug}: suspiciously tiny video file ({path.stat().st_size} bytes)"], {}
    specs = probe_video_specs(path)
    errors: list[str] = []
    if not specs["has_audio"]:
        errors.append(f"{item.slug}: missing audio stream")
    if item.content_type == "short":
        if not (0.5 <= specs["duration"] <= 60.0):
            errors.append(f"{item.slug}: Short duration {specs['duration']:.2f}s must be <= 60s")
        if specs["height"] < specs["width"] or specs["width"] <= 0:
            errors.append(f"{item.slug}: Short must be vertical (got {specs['width']}x{specs['height']})")
    else:
        if specs["duration"] <= 60.0:
            errors.append(f"{item.slug}: VOD duration {specs['duration']:.2f}s must be > 60s")
        if specs["width"] <= specs["height"] or specs["height"] <= 0:
            errors.append(f"{item.slug}: VOD must be landscape 16:9 (got {specs['width']}x{specs['height']})")
    return errors, specs


def check_unique_clip_groups(items: Iterable[VideoAsset]) -> list[str]:
    """Ensure no two scheduled Shorts share an underlying clip group."""
    seen: dict[str, str] = {}
    dups: list[str] = []
    for item in items:
        if item.clip_group in seen:
            dups.append(
                f"duplicate clip_group {item.clip_group!r}: {seen[item.clip_group]} and {item.slug}"
            )
        else:
            seen[item.clip_group] = item.slug
    return dups


def is_item_held(item: VideoAsset) -> bool:
    """Return True when an asset is deferred (e.g., pending Google Play release)."""
    return bool(item.hold_reason) or item.video_ref.upper() in HELD_VIDEO_REFS


def build_video_catalog(*, include_held: bool = False) -> list[VideoAsset]:
    """Return ordered Shorts + 16:9 VOD lineup prioritizing empirically proven pain points."""
    all_items = [
        # --- Days 1-7: Core Arabic Parenting Pain-Point Flow Shorts (Unique Flow Clips) ---
        VideoAsset(
            slug="pp_01_prayer_joy",
            content_type="short",
            category="cat3_flow",
            lang="ar",
            rel_path="launch/painpoint_ultra_pack/reels/pp_01_prayer_joy.mp4",
            clip_group="flow_pp_prayer_01_02",
            video_ref="VD17",
            desc_ref="SV02",
            title="كيف يحبّ طفلك الصلاة بدون صراخ؟ | قاعدة البيت الهادئ #Shorts",
            hook="لماذا يتهرّب أكثر من نصف الأطفال من الصلاة وقت الأمر المباشر؟",
            summary="حين تتحوّل الصلاة من أمرٍ متشنّج إلى صحبة دافئة، يسبقك الطفل إلى السجادة.",
            question="ما أكثر وقت تتعبون فيه عند تذكير طفلكم بالصلاة؟ اكتبوا عمره في التعليقات لنرشّح لكم خطوة مناسبة.",
            tags=("التربية الإسلامية", "الصلاة للأطفال", "تربية الأبناء", "المربّي", "نصائح للأهل"),
            priority=1,
        ),
        VideoAsset(
            slug="pp_02_tantrum_calm",
            content_type="short",
            category="cat3_flow",
            lang="ar",
            rel_path="launch/painpoint_ultra_pack/reels/pp_02_tantrum_calm.mp4",
            clip_group="flow_pp_tantrum_03_04",
            video_ref="VD18",
            desc_ref="SV02",
            title="نوبة الغضب والعناد: ٣ خطوات تهدئ طفلك في دقيقتين #Shorts",
            hook="في ذروة الصراخ والغضب… عقل طفلك لا يسمع المحاضرات.",
            summary="خطوات عملية مجرّبة لاحتواء نوبة الغضب والعناد دون كسر نفس الطفل أو فقدان السيطرة.",
            question="هل يشتدّ عناد طفلكم عند الرفض أم وقت التعب والجوع؟ شاركونا عمره.",
            tags=("العناد عند الأطفال", "نوبات الغضب", "التربية الإيجابية", "المربّي", "تربية"),
            priority=2,
        ),
        VideoAsset(
            slug="pp_03_lying_safety",
            content_type="short",
            category="cat3_flow",
            lang="ar",
            rel_path="launch/painpoint_ultra_pack/reels/pp_03_lying_safety.mp4",
            clip_group="flow_pp_lying_05_06",
            video_ref="VD19",
            desc_ref="SV02",
            title="لماذا يكذب الطفل؟ جملة تفتح له الأمان بدل العقاب #Shorts",
            hook="معظم كذب الصغار خوف من ردّة فعلك… لا سوء خُلُق.",
            summary="كيف توقف فخ «هل كسرت هذا؟» وتبني الصدق بالسكينة والأمان داخل البيت.",
            question="كيف تتصرّفون إذا أخطأ الطفل وأنكر الخطأ أمامكم؟",
            tags=("الكذب عند الأطفال", "تعديل السلوك", "تربية إسلامية", "المربّي", "الصدق"),
            priority=3,
        ),
        VideoAsset(
            slug="pp_04_five_min_bedtime",
            content_type="short",
            category="cat3_flow",
            lang="ar",
            rel_path="launch/painpoint_ultra_pack/reels/pp_04_five_min_bedtime.mp4",
            clip_group="flow_pp_bedtime_07_08",
            video_ref="VD20",
            desc_ref="SV02",
            title="٥ دقائق قبل النوم تصنع أمان طفلك طوال الأسبوع #Shorts",
            hook="يوم مزدحم ومهام لا تنتهي… هل تكفي ٥ دقائق صادقة قبل النوم؟",
            summary="روتين قصير من حكاية هادئة ودعاء واحتواء يغني عن ساعات من الموعظة.",
            question="ما أجمل عادة قبل النوم نجحت مع أطفالكم؟",
            tags=("قبل النوم", "روتين الطفل", "الترابط الأسري", "المربّي", "تربية"),
            priority=4,
        ),
        VideoAsset(
            slug="pp_05_screen_handover",
            content_type="short",
            category="cat3_flow",
            lang="ar",
            rel_path="launch/painpoint_ultra_pack/reels/pp_05_screen_handover.mp4",
            clip_group="flow_pp_screens_09_10",
            video_ref="VD21",
            desc_ref="SV02",
            title="سحب الشاشة من الطفل بلا دموع ولا معركة يومية #Shorts",
            hook="سحب الهاتف فجأة يُشعل نوبة غضب؛ البديل الصغير يُنهي الشاشة بهدوء.",
            summary="جسر الانتقال من الشاشة إلى نشاط ورقي أو حركي في أقل من ٣ دقائق.",
            question="كم ساعة تقريبًا يقضيها طفلكم أمام الشاشة يوميًا، وما أصعب وقت للإغلاق؟",
            tags=("ادمان الشاشات", "الهاتف للأطفال", "أنشطة بدون شاشة", "المربّي", "تربية"),
            priority=5,
        ),
        VideoAsset(
            slug="pp_06_quran_love",
            content_type="short",
            category="cat3_flow",
            lang="ar",
            rel_path="launch/painpoint_ultra_pack/reels/pp_06_quran_love.mp4",
            clip_group="flow_pp_quran_11_12",
            video_ref="VD22",
            desc_ref="SV02",
            title="كيف يحبّ طفلك القرآن قبل أن نطالبه بالحفظ الكثيف؟ #Shorts",
            hook="الربط الدافئ بالقرآن يسبق عدد الصفحات المحفوظة.",
            summary="الاستماع اليومي وترديد الآيات مع قرّاء حقيقيين في البيت يغرس حب القرآن بلا ضغط.",
            question="في أي سن بدأتم إسماع أطفالكم قصار السور يوميًا؟",
            tags=("تحفيظ القرآن للأطفال", "القرآن والطفل", "تربية إسلامية", "المربّي", "أطفال"),
            priority=6,
        ),
        VideoAsset(
            slug="pp_07_mistake_punishment",
            content_type="short",
            category="cat3_flow",
            lang="ar",
            rel_path="launch/painpoint_ultra_pack/reels/pp_07_mistake_punishment.mp4",
            clip_group="flow_pp_punish_13_14",
            video_ref="VD23",
            desc_ref="SV02",
            title="أكبر خطأ يفسد أثر التوجيه وقت الغضب في البيت #Shorts",
            hook="التأديب لحظة الانفعال يُعلّم الخوف… ولا يُعلّم الصواب.",
            summary="أجّل التوجيه حتى يهدأ صوتك؛ فالكلمة الهادئة بعد السكون تصل أعمق وتبقى أطول.",
            question="ما أكثر موقف يجعلكم ترفعون صوتكم دون قصد ثم تندمون؟",
            tags=("أخطاء التربية", "العقاب التربوي", "هدوء الوالدين", "المربّي", "تربية"),
            priority=7,
        ),
        # --- Days 8-10: KG at Home Flow Launch Shorts (Unique Flow Clips 1-12) ---
        VideoAsset(
            slug="kg_reel_01_ar_concept",
            content_type="short",
            category="cat3_flow",
            lang="ar",
            rel_path="launch/kg_home_ultra_pack/reels/kg_reel_01_ar_concept.mp4",
            clip_group="flow_kg_01_03",
            video_ref="VD35",
            desc_ref="SV02",
            title="روضة متكاملة في البيت… بدون شاشة للطفل | روضة البيت #Shorts",
            hook="الهاتف بيد الأهل فقط… والطفل يتعلّم بالحوار والورق في ٢٦ دقيقة يوميًا.",
            summary="وضع «روضة البيت» لسن ٤–٦ سنوات داخل تطبيق المربّي — ٧٢ أسبوعًا متكاملة بدون شاشة للطفل.",
            question="هل تبحثون عن تأسيس منزلي لسن ٤–٦ بدون وضع الهاتف في يد الطفل؟",
            tags=("روضة البيت", "رياض الأطفال", "بدون شاشة", "تأسيس أطفال", "المربّي"),
            priority=8,
            kg_disclaimer=True,
            hold_reason="pending_kg_home_play_release",
        ),
        VideoAsset(
            slug="kg_reel_02_ar_curriculum",
            content_type="short",
            category="cat3_flow",
            lang="ar",
            rel_path="launch/kg_home_ultra_pack/reels/kg_reel_02_ar_curriculum.mp4",
            clip_group="flow_kg_04_06",
            video_ref="VD36",
            desc_ref="SV02",
            title="منهج ٧٢ أسبوعًا في بيتك: قرآن وحروف وأوراق للطباعة #Shorts",
            hook="قصار السور بقراء حقيقيين، ٢٨ حرفًا بأصواتها، وأوراق عمل جاهزة للطباعة.",
            summary="كل ما يحتاجه طفلك في مرحلتي روضة ١ وروضة ٢ بجلسة يومية منسّقة ومرونة لليوم المزدحم.",
            question="أي جزء يهمّكم أكثر لسن ٤–٦: القرآن، الحروف، أم العادات والأخلاق؟",
            tags=("منهج روضة", "أوراق عمل أطفال", "تعليم الحروف", "قرآن للأطفال", "المربّي"),
            priority=9,
            kg_disclaimer=True,
            hold_reason="pending_kg_home_play_release",
        ),
        VideoAsset(
            slug="kg_reel_03_ar_free_gift",
            content_type="short",
            category="cat3_flow",
            lang="ar",
            rel_path="launch/kg_home_ultra_pack/reels/kg_reel_03_ar_free_gift.mp4",
            clip_group="flow_kg_07_09",
            video_ref="VD37",
            desc_ref="SV02",
            title="أيقونة روضة البيت على هاتفك — مجانًا لوجه الله بلا إعلانات #Shorts",
            hook="لا اشتراكات ولا إعلانات؛ افتح «روضة البيت» من أيقونة مستقلة على هاتفك.",
            summary="ميزة مخصّصة للأهل لقيادة تعلّم أطفالهم وجهًا لوجه بدل تركهم للشاشات.",
            question="من أي بلد تتابعوننا وهل جرّبتم وضع روضة البيت على الأندرويد؟",
            tags=("المربّي", "روضة البيت", "تطبيق مجاني", "تربية إسلامية", "بدون إعلانات"),
            priority=10,
            kg_disclaimer=True,
            hold_reason="pending_kg_home_play_release",
        ),
        # --- Days 11-13: Core Blender 3D + Flow AI AR Launch Shorts ---
        VideoAsset(
            slug="promo_ar_overview",
            content_type="short",
            category="cat2_blender",
            lang="ar",
            rel_path="promo_2026-11-18/promo_ar_overview.mp4",
            clip_group="blender_promo_overview_ar",
            video_ref="VD11",
            desc_ref="SV02",
            title="مربٍّ يعرف عمر طفلك ويقترح خطوة اليوم في البيت #Shorts",
            hook="خطة واضحة حسب سن طفلك من الولادة حتى ١٨ سنة مع مرشد حواري في جيبك.",
            summary="استكشف كيف يرتّب تطبيق «المربّي» خطة الأسبوع، المواقف التربوية، والمنهج المتكامل لكل عمر.",
            question="ما أعمار أطفالكم حاليًا؟ شاركونا لنشارككم ما يناسب مرحلتهم.",
            tags=("المربّي", "تطبيق تربية", "التربية الإسلامية", "أطفال", "مراهقون"),
            priority=11,
        ),
        VideoAsset(
            slug="reel_v2_flow_ai_ar_vo",
            content_type="short",
            category="cat3_flow",
            lang="ar",
            rel_path="launch/v2_ultra_pack/reels/reel_v2_flow_ai_ar_vo.mp4",
            clip_group="flow_v2_suite_ar",
            video_ref="SV02",
            desc_ref="SV02",
            title="تائه بين عشرات النصائح؟ خطة أسبوعية من ٣ خطوات لعمر طفلك #Shorts",
            hook="أربع دقائق بالليل أو صباح الجمعة تكفيك بدل تشتّت النصائح الطويلة.",
            summary="نور يرافقك في خطة ٣ خطوات أسبوعية، حلول فورية للغضب والعناد، وحكايات بعيدًا عن الشاشة.",
            question="هل تفضّلون خطة أسبوعية من ٣ خطوات أم نصيحة سريعة وقت الموقف؟",
            tags=("تربية الأبناء", "خطة تربوية", "المربّي", "قصص أطفال", "أخلاق"),
            priority=12,
        ),
        VideoAsset(
            slug="promo_ar_ramadan",
            content_type="short",
            category="cat2_blender",
            lang="ar",
            rel_path="promo_2026-11-18/promo_ar_ramadan.mp4",
            clip_group="blender_promo_ramadan_ar",
            video_ref="VD12",
            desc_ref="SV02",
            title="أجواء رمضان والتربية الإيمانية الدافئة في البيت | المربّي #Shorts",
            hook="أفكار ورقية وحكايات إيمانية تزرع حب العبادة في بيتكم بهدوء.",
            summary="نظرة سريعة على الأنشطة الورقية، الفوازير، والتدرّج المناسب لكل مرحلة عمرية في البيت.",
            question="ما أجمل نشاط أسري إيماني تحبّون تكراره مع أطفالكم؟",
            tags=("تربية إيمانية", "أنشطة أسرية", "المربّي", "أوراق مطبوعة", "قصص"),
            priority=13,
        ),
        # --- Days 14-18: Individual Paper-Cut Flow Activity Shorts ---
        VideoAsset(
            slug="reel_ramadan_01_shaban_ar",
            content_type="short",
            category="cat3_flow",
            lang="ar",
            rel_path="launch/ramadan_v2_media/reels/reel_ramadan_01_shaban_ar.mp4",
            clip_group="flow_ramadan_01",
            video_ref="VD05",
            desc_ref="SV02",
            title="هيّئ بيتك للعبادة والأجواء الدافئة في ٥ دقائق | أنشطة المربّي #Shorts",
            hook="باترون فانوس ثلاثي الأبعاد وخريطة قناديل للطباعة في البيت.",
            summary="أنشطة مطبوعة جاهزة في تطبيق المربّي تُحيي البيت بمهام أسرية دافئة دون شاشات.",
            question="هل يحبّ أطفالكم قص ولصق الأنشطة الورقية في البيت؟",
            tags=("أنشطة ورقية", "المربّي", "فانوس ورقي", "تربية إسلامية", "أطفال"),
            priority=14,
        ),
        VideoAsset(
            slug="reel_ramadan_02_fawazir_30_ar",
            content_type="short",
            category="cat3_flow",
            lang="ar",
            rel_path="launch/ramadan_v2_media/reels/reel_ramadan_02_fawazir_30_ar.mp4",
            clip_group="flow_ramadan_02",
            video_ref="VD05",
            desc_ref="SV02",
            title="٣٠ ليلة فوازير وذكاء مع طفلك — بلا إعلانات | المربّي #Shorts",
            hook="لغز هادئ كل ليلة يجمع العائلة ويفتح حوارًا ذكيًا في ٣ دقائق.",
            summary="سلسلة فوازير وأسئلة تفكير أسرية خالية من الإعلانات والمشتّتات.",
            question="هل تفضّلون الألغاز السمعية أم أسئلة النقاش العائلية مع أطفالكم؟",
            tags=("فوازير أطفال", "ذكاء الأطفال", "المربّي", "نشاط عائلي", "بدون إعلانات"),
            priority=15,
        ),
        VideoAsset(
            slug="reel_ramadan_03_hakawati_ar",
            content_type="short",
            category="cat3_flow",
            lang="ar",
            rel_path="launch/ramadan_v2_media/reels/reel_ramadan_03_hakawati_ar.mp4",
            clip_group="flow_ramadan_03",
            video_ref="VD05",
            desc_ref="SV02",
            title="هدوء المساء بحكاية مسموعة بدون شاشة | حكواتي المربّي #Shorts",
            hook="أطفئ الشاشة واكتفِ بصوت هادئ وقصة قصيرة تجمع أطفالك.",
            summary="حكايات مسموعة ومكتوبة بلسان هادئ تغني عن المقاطع السريعة المشتتة.",
            question="كم مرة في الأسبوع تقرؤون أو تسمعون قصة قبل النوم؟",
            tags=("حكايات أطفال", "بدون شاشة", "المربّي", "قصص مسموعة", "تربية"),
            priority=16,
        ),
        VideoAsset(
            slug="reel_ramadan_04_quran_wird_ar",
            content_type="short",
            category="cat3_flow",
            lang="ar",
            rel_path="launch/ramadan_v2_media/reels/reel_ramadan_04_quran_wird_ar.mp4",
            clip_group="flow_ramadan_04",
            video_ref="VD05",
            desc_ref="SV02",
            title="تدرّج رحيم في العبادة والقرآن بلا مقارنة بين الإخوة #Shorts",
            hook="لا مقارنة محبطة… لكل عمر خطوته الآمنة مع القرآن والسيرة.",
            summary="متابعة رحيمة لما أُنجز مع الطفل في القرآن والسيرة داخل تطبيق المربّي.",
            question="كيف تشجّعون الطفل على ورد القرآن دون مقارنة مع غيره؟",
            tags=("ورد القرآن", "القرآن للأطفال", "بدون مقارنة", "المربّي", "تربية"),
            priority=17,
        ),
        VideoAsset(
            slug="reel_ramadan_05_eid_harmony_ar",
            content_type="short",
            category="cat3_flow",
            lang="ar",
            rel_path="launch/ramadan_v2_media/reels/reel_ramadan_05_eid_harmony_ar.mp4",
            clip_group="flow_ramadan_05",
            video_ref="VD05",
            desc_ref="SV02",
            title="تناغم بين الأب والأم على خطة واحدة في البيت | المربّي #Shorts",
            hook="اتفاق الوالدين على أسلوب هادئ يمنح الطفل أمانًا حقيقيًا.",
            summary="تطبيق المربّي يساعد الوالدين على توحيد المنهج التربوي مجانًا لوجه الله.",
            question="هل تستخدمون معًا في البيت خطة موحدة في التوجيه والمتابعة؟",
            tags=("تناغم الوالدين", "الأبوة والأمومة", "المربّي", "تربية إسلامية", "أسرة"),
            priority=18,
        ),
        # --- Days 19-21: English Shorts ---
        VideoAsset(
            slug="promo_en_overview",
            content_type="short",
            category="cat2_blender",
            lang="en",
            rel_path="promo_2026-11-18/promo_en_overview.mp4",
            clip_group="blender_promo_overview_en",
            video_ref="VD13",
            desc_ref="SV02",
            title="Calm Islamic Parenting Guidance Matched to Your Child's Age #Shorts",
            hook="One practical parenting plan for ages 0–18—free forever with zero ads.",
            summary="See how Al-Morabbi builds your weekly parenting plan, calm scripts, and age-matched guidance.",
            question="What age stage are you raising right now? Share in the comments.",
            tags=("Muslim Parenting", "Islamic Parenting", "Al-Morabbi", "Parenting App", "Shorts"),
            priority=19,
        ),
        VideoAsset(
            slug="kg_reel_04_en_overview",
            content_type="short",
            category="cat3_flow",
            lang="en",
            rel_path="launch/kg_home_ultra_pack/reels/kg_reel_04_en_overview.mp4",
            clip_group="flow_kg_10_12",
            video_ref="VD38",
            desc_ref="SV02",
            title="KG at Home (Ages 4–6): Screen-Free Parent-Led Learning #Shorts",
            hook="Parents hold the phone—children learn Quran, Arabic phonics & printable sheets offline.",
            summary="Discover KG at Home inside Al-Morabbi: 72 calm weeks in 26 minutes a day with printable worksheets.",
            question="Would your family prefer 26-minute calm daily cards instead of kids' screen apps?",
            tags=("KG at Home", "Muslim Kids", "Screen Free Learning", "Al-Morabbi", "Homeschool"),
            priority=20,
            kg_disclaimer=True,
            hold_reason="pending_kg_home_play_release",
        ),
        VideoAsset(
            slug="promo_en_ramadan",
            content_type="short",
            category="cat2_blender",
            lang="en",
            rel_path="promo_2026-11-18/promo_en_ramadan.mp4",
            clip_group="blender_promo_ramadan_en",
            video_ref="VD14",
            desc_ref="SV02",
            title="Prepare a Peaceful Muslim Home Without Extra Screens | Al-Morabbi #Shorts",
            hook="Printable family crafts, calm stories, and age-matched Islamic habits at home.",
            summary="Explore screen-free home activities and gentle Islamic character routines in Al-Morabbi.",
            question="What screen-free family habit works best in your home?",
            tags=("Muslim Family", "Islamic Habits", "Screen Free", "Al-Morabbi", "Parenting"),
            priority=21,
        ),
        # --- Long-Form 16:9 VODs (Parallel to Shorts — Builds 4,000h Watch Time + Search) ---
        VideoAsset(
            slug="kg_parent_podcast_ar_vod",
            content_type="vod",
            category="cat2_blender",
            lang="ar",
            rel_path="launch/kg_home_ultra_pack/vod/kg_parent_podcast_ar_16x9.mp4",
            clip_group="blender_wide_stage_podcast_ar",
            video_ref="VD41",
            desc_ref="VD41",
            title="كيف تطبّق «روضة البيت» لسن ٤–٦ بدون شاشة للطفل؟ | بودكاست المربّي للأهل",
            hook="حوار تطبيقي شامل مع الأهل حول قيادة تعلّم سن ٤–٦ بالبيت بدون شاشة في ٢٦ دقيقة يوميًا.",
            summary=(
                "حلقة حوارية مفصّلة تشرح للأم والأب كيف تطبّقان «روضة البيت» داخل تطبيق المربّي:\n"
                "• لماذا الهاتف بيد الأهل لا بيد الطفل؟\n"
                "• كيف يعمل منهج الـ٧٢ أسبوعًا (عربي وحروف، قرآن بقراء حقيقيين، حساب، وآداب) مع مرونة اليوم المضغوط؟\n"
                "• طريقة الاستفادة من أوراق العمل والكتابة وجداول العادات الأسبوعية.\n"
                "• كيفية تثبيت أيقونة «روضة البيت» المستقلة على الأندرويد مجانًا لوجه الله."
            ),
            question="ما أكثر سؤال يشغلكم قبل بدء «روضة البيت» مع طفلكم في سن ٤–٦؟ اكتبوه في التعليقات.",
            tags=("روضة البيت", "تأسيس منزلي", "بودكاست تربية", "تعليم بدون شاشة", "المربّي", "سن ٤-٦"),
            priority=1,
            kg_disclaimer=True,
            hold_reason="pending_kg_home_play_release",
        ),
        VideoAsset(
            slug="kg_parent_podcast_en_vod",
            content_type="vod",
            category="cat2_blender",
            lang="en",
            rel_path="launch/kg_home_ultra_pack/vod/kg_parent_podcast_en_16x9.mp4",
            clip_group="blender_wide_stage_podcast_en",
            video_ref="VD42",
            desc_ref="VD42",
            title="KG at Home Parent Guide (Ages 4–6): Screen-Free Home Routine | Al-Morabbi Podcast",
            hook="A complete parent walkthrough of KG at Home—screen-free Quran, Arabic phonics, and printable sheets.",
            summary=(
                "An in-depth parent audio guide with Al-Morabbi's 3D Paper-Cut stage covering:\n"
                "• Why the phone stays in the parent's hand while the child learns face to face.\n"
                "• How the 72-week, two-level curriculum covers Quran with real reciters, 28 Arabic letters, math, and daily adab in 26–34 minutes.\n"
                "• Compact busy-day mode and printable home worksheets & habit charts."
            ),
            question="Which area would help your 4–6 year old most right now: Quran listening, Arabic phonics, or calm routines?",
            tags=("KG at Home", "Muslim Homeschool", "Islamic Parenting", "Al-Morabbi", "Parent Podcast", "Ages 4-6"),
            priority=2,
            kg_disclaimer=True,
            hold_reason="pending_kg_home_play_release",
        ),
    ]
    if include_held:
        return all_items
    return [item for item in all_items if not is_item_held(item)]
