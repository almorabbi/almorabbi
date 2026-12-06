"""Declarative A2UI 1.0 surface synthesis and action validation.

Emits spec-compliant `A2UI 1.0` `agent_to_renderer` envelopes
(`createSurface`, `updateComponents`, `updateDataModel`) strictly scoped to
the Almorabbi «نور والقناديل» component catalog, and validates inbound
`renderer_to_agent` `action` payloads with zero arbitrary code execution.

All A2UI output is strictly additive and opted-in (`supports_a2ui=True` or
header `X-A2UI-Version: 1.0`) so existing `2.1.1` and `2.2.0` mobile clients
keep receiving unchanged text + JSON payloads.
"""

from __future__ import annotations

import json
import re
from typing import Any

A2UI_VERSION = "1.0"
ALMORABBI_CATALOG_ID = "https://tg-api.alsaba.cloud/a2ui/almorabbi/v1"
MAX_ACTION_BYTES = 8192

ALLOWED_COMPONENT_TYPES = frozenset({
    "ActionablePlanCard",
    "SurahPracticeCard",
    "ComparisonActivityCard",
})

ALLOWED_ACTION_NAMES = frozenset({
    "plan_progress_submit",
    "open_tasmee",
    "activity_completed",
    "ask_variant",
})

_UNSAFE_MODES = frozenset({
    "banned",
    "emergency",
    "refusal",
    "error",
    "conversational",
    "fiqh_guard",
})

# Exact verse counts matching mobile/assets/data/tasmee_juz_amma_ref.json
_TASMEE_SURAHS: dict[int, tuple[str, str, int]] = {
    1: ("الفاتحة", "Al-Fatiha", 7),
    78: ("النبأ", "An-Naba", 40),
    79: ("النازعات", "An-Nazi'at", 46),
    80: ("عبس", "Abasa", 42),
    81: ("التكوير", "At-Takwir", 29),
    82: ("الانفطار", "Al-Infitar", 19),
    83: ("المطففين", "Al-Mutaffifin", 36),
    84: ("الانشقاق", "Al-Inshiqaq", 25),
    85: ("البروج", "Al-Buruj", 22),
    86: ("الطارق", "At-Tariq", 17),
    87: ("الأعلى", "Al-A'la", 19),
    88: ("الغاشية", "Al-Ghashiyah", 26),
    89: ("الفجر", "Al-Fajr", 30),
    90: ("البلد", "Al-Balad", 20),
    91: ("الشمس", "Ash-Shams", 15),
    92: ("الليل", "Al-Layl", 21),
    93: ("الضحى", "Ad-Duhaa", 11),
    94: ("الشرح", "Ash-Sharh", 8),
    95: ("التين", "At-Tin", 8),
    96: ("العلق", "Al-Alaq", 19),
    9600: ("اقرأ", "Iqra", 19),  # alias handled cleanly in lookup
    97: ("القدر", "Al-Qadr", 5),
    98: ("البينة", "Al-Bayyinah", 8),
    99: ("الزلزلة", "Az-Zalzalah", 8),
    100: ("العاديات", "Al-Adiyat", 11),
    101: ("القارعة", "Al-Qari'ah", 11),
    102: ("التكاثر", "At-Takathur", 8),
    103: ("العصر", "Al-Asr", 3),
    104: ("الهمزة", "Al-Humazah", 9),
    105: ("الفيل", "Al-Fil", 5),
    106: ("قريش", "Quraysh", 4),
    107: ("الماعون", "Al-Ma'un", 7),
    108: ("الكوثر", "Al-Kawthar", 3),
    109: ("الكافرون", "Al-Kafirun", 6),
    110: ("النصر", "An-Nasr", 3),
    111: ("المسد", "Al-Masad", 5),
    112: ("الإخلاص", "Al-Ikhlas", 4),
    113: ("الفلق", "Al-Falaq", 5),
    114: ("الناس", "An-Nas", 6),
}

_BARAEEM_AGES = frozenset({"0-3", "3-5", "4-6", "6-9", "kg", "روضة", "طفولة_مبكرة"})

_NUMBERED_OR_BULLET_RE = re.compile(
    r"^\s*(?:[-•*]|\d+[.)]|[\u0660-\u0669]+[.)])\s+(.+?)\s*$"
)
_BOLD_MD_RE = re.compile(r"\*\*(.+?)\*\*")
_SOURCE_LINE_RE = re.compile(r"^\s*(?:📚|المصدر|Sources?:)", re.I)

_AR_TASMEE_KEYWORDS = (
    "تسميع", "تلاوه", "حفظ", "تجويد", "سوره", "ايه", "مراجعه", "اراجع", "نراجع", "اقرا", "ترديد",
)
_EN_TASMEE_KEYWORDS = (
    "recit", "memoriz", "tajweed", "surah", "ayah", "juz amma", "tasmee",
)
_KG_KEYWORDS = (
    "روضه البيت", "نشاط", "لعبه", "ركن", "تلوين", "قصه", "activity", "game", "routine",
)
_COMPARE_PAIR_RE = re.compile(
    r"(?:بدل(?:ًا|ا)?\s*(?:من)?|تجنّب|تجنب|لا تقل)\s*[:：]?\s*(.+?)\s*(?:←|->|/|؛|\||،?\s*(?:جرّب|جرب|قل|استبدل(?:ه|ها)? بـ?|الأفضل))\s*[:：]?\s*(.+)",
    re.I,
)
_EN_COMPARE_PAIR_RE = re.compile(
    r"(?:instead of|avoid|don't say)\s*[:：]?\s*(.+?)\s*(?:->|/|;|\||,?\s*(?:try|say|use))\s*[:：]?\s*(.+)",
    re.I,
)


def _strip_md(text: str) -> str:
    return _BOLD_MD_RE.sub(r"\1", text).strip()


def _norm_ar(text: str) -> str:
    return (
        text.replace("أ", "ا")
        .replace("إ", "ا")
        .replace("آ", "ا")
        .replace("ى", "ي")
        .replace("ة", "ه")
        .lower()
    )


def create_surface_message(
    surface_id: str,
    components: list[dict[str, Any]],
    data_model: dict[str, Any],
    *,
    send_data_model: bool = True,
) -> dict[str, Any]:
    """Build a valid A2UI 1.0 `createSurface` message envelope."""
    return {
        "version": A2UI_VERSION,
        "createSurface": {
            "surfaceId": surface_id,
            "catalogId": ALMORABBI_CATALOG_ID,
            "components": components,
            "dataModel": data_model,
            "sendDataModel": send_data_model,
        },
    }


def update_components_message(
    surface_id: str,
    components: list[dict[str, Any]],
) -> dict[str, Any]:
    """Build a valid A2UI 1.0 `updateComponents` message envelope."""
    return {
        "version": A2UI_VERSION,
        "updateComponents": {
            "surfaceId": surface_id,
            "components": components,
        },
    }


def update_data_model_message(
    surface_id: str,
    path: str,
    value: Any,
) -> dict[str, Any]:
    """Build a valid A2UI 1.0 `updateDataModel` message envelope."""
    if not path.startswith("/"):
        raise ValueError("JSON Pointer path must start with '/'")
    return {
        "version": A2UI_VERSION,
        "updateDataModel": {
            "surfaceId": surface_id,
            "path": path,
            "value": value,
        },
    }


def _extract_steps(reply_text: str) -> list[str]:
    steps: list[str] = []
    for line in reply_text.splitlines():
        if _SOURCE_LINE_RE.match(line):
            continue
        m = _NUMBERED_OR_BULLET_RE.match(line)
        if not m:
            continue
        cleaned = _strip_md(m.group(1))
        if len(cleaned) >= 8 and cleaned not in steps:
            steps.append(cleaned[:180])
        if len(steps) >= 6:
            break
    return steps if len(steps) >= 2 else []


def _extract_comparison_rows(reply_text: str) -> list[dict[str, str]]:
    rows: list[dict[str, str]] = []
    for line in reply_text.splitlines():
        clean = _strip_md(line.lstrip("-•*0123456789. "))
        if not clean or _SOURCE_LINE_RE.match(clean):
            continue
        m = _COMPARE_PAIR_RE.search(clean) or _EN_COMPARE_PAIR_RE.search(clean)
        if m:
            avoid = m.group(1).strip(" :-،.")
            try_instead = m.group(2).strip(" :-،.")
            if avoid and try_instead:
                rows.append({"avoid": avoid[:120], "tryInstead": try_instead[:120]})
        elif "|" in clean and not clean.startswith("---"):
            parts = [p.strip(" |") for p in clean.split("|") if p.strip(" |")]
            if (
                len(parts) == 2
                and not parts[0].startswith("---")
                and parts[0].lower() not in {"بدلًا من", "تجنّب", "avoid", "الخطأ"}
            ):
                rows.append({"avoid": parts[0][:120], "tryInstead": parts[1][:120]})
        if len(rows) >= 4:
            break
    return rows


_STRONG_AR_TASMEE_KEYWORDS = (
    "تسميع", "تلاوه", "حفظ", "تجويد", "مراجعه سوره", "ترديد",
)
_AMBIGUOUS_AR_SURAHS = frozenset({
    "الناس", "العصر", "الفجر", "البلد", "الشمس", "الليل", "الضحي",
    "التين", "القدر", "الفيل", "قريش", "النصر", "الشرح", "العلق", "البينه",
})


def _detect_tasmee_surah(query_text: str, reply_text: str) -> tuple[int, str, str, int] | None:
    combined = f"{query_text}\n{reply_text}"
    norm = _norm_ar(combined)
    norm_query = _norm_ar(query_text)
    has_strong_intent = (
        any(k in norm for k in _STRONG_AR_TASMEE_KEYWORDS)
        or any(k in norm for k in _EN_TASMEE_KEYWORDS)
        or "سوره " in norm
    )
    if not has_strong_intent:
        return None

    # Prefer explicit "سورة <name>" / "surah <name>"; ambiguous nouns like
    # "الناس" or "العصر" require "سورة <name>" so parenting prose ("أمام الناس")
    # never hijacks an ActionablePlanCard.
    for num, (ar_name, en_name, total_ayat) in _TASMEE_SURAHS.items():
        canon_num = 96 if num == 9600 else num
        ar_norm = _norm_ar(ar_name)
        en_norm = en_name.lower()
        explicit_ar = f"سوره {ar_norm}" in norm or f"سورة {ar_name}" in combined
        explicit_en = f"surah {en_norm}" in norm or en_norm in norm_query
        standalone_ar = (
            ar_norm not in _AMBIGUOUS_AR_SURAHS
            and re.search(rf"(?<!\w){re.escape(ar_norm)}(?!\w)", norm_query) is not None
        )
        if explicit_ar or explicit_en or standalone_ar:
            _, final_ar, final_en, final_ayat = (
                canon_num, *_TASMEE_SURAHS[canon_num]
            )
            return canon_num, final_ar, final_en, final_ayat

    if "جزء عم" in norm or "juz amma" in norm:
        return 78, *_TASMEE_SURAHS[78]
    return None


def _build_plan_surface(
    *,
    steps: list[str],
    age_group: str,
    child_name: str | None,
    lang: str,
) -> dict[str, Any]:
    surface_id = "plan_surface"
    is_ar = lang == "ar"
    title = (
        f"خطة عملية لـ {child_name}"
        if is_ar and child_name
        else ("خطة تربوية عملية" if is_ar else (f"Action plan for {child_name}" if child_name else "Actionable Parenting Plan"))
    )
    subtitle = (
        "أشّر على الخطوات التي أتممتها ثم شارك النتيجة للمتابعة"
        if is_ar
        else "Check the steps you completed, then share your progress"
    )
    return create_surface_message(
        surface_id,
        components=[
            {
                "id": "plan_card_root",
                "component": "ActionablePlanCard",
                "props": {
                    "title": {"@path": "/plan/title"},
                    "subtitle": {"@path": "/plan/subtitle"},
                    "steps": {"@path": "/plan/steps"},
                    "checked": {"@path": "/plan/checked"},
                    "childName": {"@path": "/plan/childName"},
                    "submitAction": {
                        "name": "plan_progress_submit",
                        "context": {
                            "title": {"@path": "/plan/title"},
                            "steps": {"@path": "/plan/steps"},
                            "checked": {"@path": "/plan/checked"},
                        },
                    },
                },
            }
        ],
        data_model={
            "plan": {
                "title": title,
                "subtitle": subtitle,
                "steps": steps,
                "checked": [False] * len(steps),
                "childName": child_name or "",
                "ageGroup": age_group,
            }
        },
    )


def _build_surah_surface(
    *,
    surah_num: int,
    ar_name: str,
    en_name: str,
    total_ayat: int,
    age_group: str,
    lang: str,
) -> dict[str, Any]:
    surface_id = f"surah_practice_{surah_num}"
    is_ar = lang == "ar"
    norm_age = (age_group or "").strip().lower()
    exact_baraem_ages = _BARAEEM_AGES | {"3-6", "3-4", "4-5", "0-2", "2-3"}
    baraem = (
        norm_age in exact_baraem_ages
        or "روضه" in _norm_ar(age_group or "")
        or "kg" in norm_age
        or "براعم" in norm_age
    )
    mode = "baraemKg" if baraem else "itqanTajweed"
    to_ayah = min(total_ayat, 10 if total_ayat > 20 else total_ayat)
    tip = (
        "اسمع الآيات مرة واحدة بتأنٍّ ثم ابدأ التسميع الأوفلاين على الجهاز بدون رفع الصوت."
        if is_ar
        else "Listen calmly once, then open offline recitation right on your device."
    )
    return create_surface_message(
        surface_id,
        components=[
            {
                "id": "surah_card_root",
                "component": "SurahPracticeCard",
                "props": {
                    "surah": {"@path": "/practice/surah"},
                    "surahNameAr": {"@path": "/practice/surahNameAr"},
                    "surahNameEn": {"@path": "/practice/surahNameEn"},
                    "fromAyah": {"@path": "/practice/fromAyah"},
                    "toAyah": {"@path": "/practice/toAyah"},
                    "totalAyat": {"@path": "/practice/totalAyat"},
                    "mode": {"@path": "/practice/mode"},
                    "tip": {"@path": "/practice/tip"},
                    "startAction": {
                        "name": "open_tasmee",
                        "context": {
                            "surah": {"@path": "/practice/surah"},
                            "fromAyah": {"@path": "/practice/fromAyah"},
                            "toAyah": {"@path": "/practice/toAyah"},
                            "mode": {"@path": "/practice/mode"},
                        },
                    },
                },
            }
        ],
        data_model={
            "practice": {
                "surah": surah_num,
                "surahNameAr": ar_name,
                "surahNameEn": en_name,
                "fromAyah": 1,
                "toAyah": to_ayah,
                "totalAyat": total_ayat,
                "mode": mode,
                "tip": tip,
            }
        },
    )


def _build_comparison_or_kg_surface(
    *,
    rows: list[dict[str, str]],
    steps: list[str],
    age_group: str,
    domain: str,
    lang: str,
) -> dict[str, Any]:
    surface_id = "comparison_activity_surface"
    is_ar = lang == "ar"
    if rows:
        title = "مقارنة سريعة: بدلًا من ← جرّب" if is_ar else "Quick Switch: Avoid -> Try Instead"
        return create_surface_message(
            surface_id,
            components=[
                {
                    "id": "comparison_card_root",
                    "component": "ComparisonActivityCard",
                    "props": {
                        "variant": {"@path": "/card/variant"},
                        "title": {"@path": "/card/title"},
                        "ageLabel": {"@path": "/card/ageLabel"},
                        "rows": {"@path": "/card/rows"},
                        "action": {
                            "name": "ask_variant",
                            "context": {
                                "variant": "comparison",
                                "title": {"@path": "/card/title"},
                            },
                        },
                    },
                }
            ],
            data_model={
                "card": {
                    "variant": "comparison",
                    "title": title,
                    "ageLabel": age_group or ("عام" if is_ar else "General"),
                    "rows": rows,
                }
            },
        )

    title = "بطاقة نشاط عملي — روضة البيت" if is_ar else "KG Home Activity Card"
    summary_steps = steps[:4] if steps else [
        "تهيئة مكان هادئ ٥ دقائق مع الطفل." if is_ar else "Set up a calm 5-minute space together.",
        "تنفيذ النشاط بلطف وملاحظة تفاعل الطفل." if is_ar else "Try the activity gently and celebrate effort.",
    ]
    return create_surface_message(
        surface_id,
        components=[
            {
                "id": "kg_activity_card_root",
                "component": "ComparisonActivityCard",
                "props": {
                    "variant": {"@path": "/card/variant"},
                    "title": {"@path": "/card/title"},
                    "ageLabel": {"@path": "/card/ageLabel"},
                    "duration": {"@path": "/card/duration"},
                    "domain": {"@path": "/card/domain"},
                    "steps": {"@path": "/card/steps"},
                    "action": {
                        "name": "activity_completed",
                        "context": {
                            "variant": "kg_activity",
                            "title": {"@path": "/card/title"},
                        },
                    },
                },
            }
        ],
        data_model={
            "card": {
                "variant": "kg_activity",
                "title": title,
                "ageLabel": age_group or ("٣–٦ سنوات" if is_ar else "3-6 yrs"),
                "duration": "١٠ دقائق" if is_ar else "10 min",
                "domain": domain,
                "steps": summary_steps,
            }
        },
    )


def build_a2ui_messages(
    *,
    reply_text: str,
    query_text: str,
    age_group: str = "unspecified",
    domain: str = "general",
    mode: str = "llm_generated",
    needs_human_review: bool = False,
    severity: str = "خفيف",
    child_name: str | None = None,
    lang: str = "ar",
) -> list[dict[str, Any]]:
    """Synthesize zero-risk A2UI 1.0 surface envelopes for a guardrailed reply."""
    if (
        needs_human_review
        or severity in ("طارئ", "emergency")
        or mode in _UNSAFE_MODES
        or not (reply_text or "").strip()
    ):
        return []

    messages: list[dict[str, Any]] = []

    surah_match = _detect_tasmee_surah(query_text, reply_text)
    if surah_match is not None:
        surah_num, ar_name, en_name, total_ayat = surah_match
        messages.append(
            _build_surah_surface(
                surah_num=surah_num,
                ar_name=ar_name,
                en_name=en_name,
                total_ayat=total_ayat,
                age_group=age_group,
                lang=lang,
            )
        )

    steps = _extract_steps(reply_text)
    compare_rows = _extract_comparison_rows(reply_text)
    norm_query = _norm_ar(query_text)
    is_kg_activity = domain in {"kg_home", "early_childhood"} or any(
        k in norm_query for k in _KG_KEYWORDS
    )

    if compare_rows or (is_kg_activity and surah_match is None):
        messages.append(
            _build_comparison_or_kg_surface(
                rows=compare_rows,
                steps=steps,
                age_group=age_group,
                domain=domain,
                lang=lang,
            )
        )
    elif steps and surah_match is None:
        messages.append(
            _build_plan_surface(
                steps=steps,
                age_group=age_group,
                child_name=child_name,
                lang=lang,
            )
        )

    return messages


def validate_a2ui_action(raw: Any) -> dict[str, Any]:
    """Validate an A2UI 1.0 `renderer_to_agent` action envelope."""
    if not isinstance(raw, dict):
        raise ValueError("a2ui_action must be a JSON object")
    encoded = json.dumps(raw, ensure_ascii=False)
    if len(encoded.encode("utf-8")) > MAX_ACTION_BYTES:
        raise ValueError(f"a2ui_action exceeds {MAX_ACTION_BYTES} bytes")
    if raw.get("version") != A2UI_VERSION:
        raise ValueError("a2ui_action version must be '1.0'")
    action = raw.get("action")
    if not isinstance(action, dict):
        raise ValueError("a2ui_action missing 'action' object")
    for req in ("name", "surfaceId", "sourceComponentId", "timestamp"):
        val = action.get(req)
        if not isinstance(val, str) or not val.strip():
            raise ValueError(f"a2ui_action.action.{req} must be a non-empty string")
    if action["name"] not in ALLOWED_ACTION_NAMES:
        raise ValueError(f"unsupported a2ui action '{action['name']}'")
    ctx = action.get("context")
    if not isinstance(ctx, dict):
        raise ValueError("a2ui_action.action.context must be an object")
    if "steps" in ctx and (
        not isinstance(ctx["steps"], list)
        or not all(isinstance(s, str) for s in ctx["steps"])
    ):
        raise ValueError("a2ui_action.action.context.steps must be a list of strings")
    if "checked" in ctx and (
        not isinstance(ctx["checked"], list)
        or not all(isinstance(b, bool) for b in ctx["checked"])
    ):
        raise ValueError("a2ui_action.action.context.checked must be a list of booleans")
    user_msg = action.get("userMessage")
    if user_msg is not None and not isinstance(user_msg, str):
        raise ValueError("a2ui_action.action.userMessage must be a string")
    return raw


def action_to_prompt_text(action_env: dict[str, Any], lang: str = "ar") -> str:
    """Convert a validated A2UI action into safe natural-language turn context."""
    action = action_env["action"]
    user_msg = (action.get("userMessage") or "").strip()
    if user_msg:
        return user_msg[:1000]
    name = action["name"]
    ctx = action.get("context")
    if not isinstance(ctx, dict):
        ctx = {}
    if name == "plan_progress_submit":
        raw_steps = ctx.get("steps")
        raw_checked = ctx.get("checked")
        steps = raw_steps if isinstance(raw_steps, list) else []
        checked = raw_checked if isinstance(raw_checked, list) else []
        done = sum(1 for item in checked if item is True)
        total = len(steps) if steps else len(checked)
        if lang == "en":
            return f"I completed {done} of {total} steps from the plan. What should we focus on next?"
        return f"أتممت {done} من {total} خطوات في الخطة التربوية، ما الخطوة التالية المناسبة؟"
    if name == "activity_completed":
        if lang == "en":
            return "We completed this KG Home activity together. Suggest the next gentle step."
        return "جرّبنا هذا النشاط من روضة البيت مع طفلنا، اقترح لنا الخطوة التالية."
    if name == "ask_variant":
        if lang == "en":
            return "Please suggest a simpler alternative suited to our child's age."
        return "اقترح بديلًا أبسط مناسبًا لعمر طفلنا."
    if lang == "en":
        return "Continuing from the interactive card."
    return "تم التفاعل مع البطاقة التفاعلية."
