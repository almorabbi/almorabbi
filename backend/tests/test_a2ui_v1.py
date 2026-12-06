"""Tests for A2UI 1.0 declarative surface synthesis, validation, and wire opt-in."""

import json

import pytest
from pydantic import ValidationError

from app.models.api import AssistantReply, UserMessage
from app.routers.assistant import _attach_a2ui, _wants_a2ui, _with_a2ui_prompt
from app.services.a2ui_builder import (
    A2UI_VERSION,
    ALMORABBI_CATALOG_ID,
    ALLOWED_COMPONENT_TYPES,
    action_to_prompt_text,
    build_a2ui_messages,
    update_components_message,
    update_data_model_message,
    validate_a2ui_action,
)


def _assert_valid_create_surface(msg: dict, expected_component: str) -> dict:
    assert msg["version"] == A2UI_VERSION
    assert set(msg.keys()) == {"version", "createSurface"}
    cs = msg["createSurface"]
    assert cs["catalogId"] == ALMORABBI_CATALOG_ID
    assert cs["surfaceId"]
    assert cs["sendDataModel"] is True
    assert isinstance(cs["components"], list) and len(cs["components"]) == 1
    comp = cs["components"][0]
    assert comp["component"] == expected_component
    assert comp["component"] in ALLOWED_COMPONENT_TYPES
    assert isinstance(cs["dataModel"], dict)
    return cs


def test_actionable_plan_card_from_numbered_parenting_steps():
    reply = (
        "إليك خطوات عملية هادئة لوقت النوم:\n"
        "1. خفّت الإضاءة قبل النوم بعشرين دقيقة.\n"
        "2. قراءة قصة قصيرة من «روضة البيت» بصوت هادئ.\n"
        "3. احتضان الطفل والدعاء معه بأذكار النوم."
    )
    msgs = build_a2ui_messages(
        reply_text=reply,
        query_text="طفلي يرفض النوم مبكرًا",
        age_group="3-5",
        domain="sleep",
        child_name="عمر",
        lang="ar",
    )
    assert len(msgs) == 1
    cs = _assert_valid_create_surface(msgs[0], "ActionablePlanCard")
    props = cs["components"][0]["props"]
    assert props["steps"] == {"@path": "/plan/steps"}
    assert props["checked"] == {"@path": "/plan/checked"}
    assert props["submitAction"]["name"] == "plan_progress_submit"
    plan = cs["dataModel"]["plan"]
    assert len(plan["steps"]) == 3
    assert plan["checked"] == [False, False, False]
    assert "عمر" in plan["title"]


@pytest.mark.parametrize(
    ("query", "age_group", "expected_surah", "expected_mode"),
    [
        ("أريد مراجعة وتسميع سورة النبأ مع ابني", "4-6", 78, "baraemKg"),
        ("كيف أراجع سورة الناس للأطفال؟", "3-5", 114, "baraemKg"),
        ("تدريب تجويد وتلاوة سورة العلق", "9-12", 96, "itqanTajweed"),
        ("Please help me practice reciting Surah Al-Fatiha", "9-12", 1, "itqanTajweed"),
    ],
)
def test_surah_practice_card_resolves_all_juz_amma_and_modes(
    query, age_group, expected_surah, expected_mode
):
    msgs = build_a2ui_messages(
        reply_text="ابدأ بقراءة الآيات بتأنٍّ ثم الاستماع وتكرار كل آية ثلاث مرات.",
        query_text=query,
        age_group=age_group,
        domain="quran",
        lang="en" if "Surah" in query else "ar",
    )
    assert len(msgs) == 1
    cs = _assert_valid_create_surface(msgs[0], "SurahPracticeCard")
    practice = cs["dataModel"]["practice"]
    assert practice["surah"] == expected_surah
    assert practice["mode"] == expected_mode
    assert 1 <= practice["fromAyah"] <= practice["toAyah"] <= practice["totalAyat"]
    assert cs["components"][0]["props"]["startAction"]["name"] == "open_tasmee"


def test_comparison_and_kg_activity_cards():
    comp_reply = (
        "- بدلًا من: الصراخ عند رفض الطعام ← جرّب: تقديم خيارين صغيرين بهدوء.\n"
        "- تجنّب: التهديد بالعقاب ← الأفضل: تشجيع المحاولة الأولى."
    )
    comp_msgs = build_a2ui_messages(
        reply_text=comp_reply,
        query_text="كيف أتعامل مع رفض الطعام؟",
        age_group="3-5",
        domain="eating",
    )
    assert len(comp_msgs) == 1
    cs = _assert_valid_create_surface(comp_msgs[0], "ComparisonActivityCard")
    assert cs["dataModel"]["card"]["variant"] == "comparison"
    assert len(cs["dataModel"]["card"]["rows"]) == 2

    kg_reply = (
        "نشاط عملي من روضة البيت لتقوية التركيز:\n"
        "1. جهّز ثلاثة أكواب ملونة وخمس خرزات.\n"
        "2. اطلب من طفلك عدّ الخرزات بهدوء معك."
    )
    kg_msgs = build_a2ui_messages(
        reply_text=kg_reply,
        query_text="اقترح نشاطًا في روضة البيت",
        age_group="4-6",
        domain="kg_home",
    )
    assert len(kg_msgs) == 1
    kg_cs = _assert_valid_create_surface(kg_msgs[0], "ComparisonActivityCard")
    assert kg_cs["dataModel"]["card"]["variant"] == "kg_activity"
    assert len(kg_cs["dataModel"]["card"]["steps"]) == 2
    assert kg_cs["components"][0]["props"]["action"]["name"] == "activity_completed"


@pytest.mark.parametrize(
    ("needs_review", "severity", "mode"),
    [
        (True, "خفيف", "llm_generated"),
        (False, "طارئ", "llm_generated"),
        (False, "خفيف", "banned"),
        (False, "خفيف", "emergency"),
        (False, "خفيف", "fiqh_guard"),
        (False, "خفيف", "refusal"),
        (False, "خفيف", "error"),
        (False, "خفيف", "conversational"),
    ],
)
def test_safety_guard_blocks_a2ui_surfaces(needs_review, severity, mode):
    msgs = build_a2ui_messages(
        reply_text="1. خطوة واحدة\n2. خطوة ثانية",
        query_text="تسميع سورة النبأ",
        age_group="4-6",
        domain="sleep",
        mode=mode,
        needs_human_review=needs_review,
        severity=severity,
    )
    assert msgs == []


def test_update_envelopes_and_action_validation():
    u_comp = update_components_message("plan_surface", [{"id": "x", "component": "ActionablePlanCard"}])
    assert u_comp["version"] == "1.0" and u_comp["updateComponents"]["surfaceId"] == "plan_surface"
    u_data = update_data_model_message("plan_surface", "/plan/checked/0", True)
    assert u_data["version"] == "1.0" and u_data["updateDataModel"]["value"] is True

    valid_env = {
        "version": "1.0",
        "action": {
            "name": "plan_progress_submit",
            "surfaceId": "plan_surface",
            "sourceComponentId": "plan_card_root",
            "timestamp": "2026-12-06T12:00:00Z",
            "context": {
                "steps": ["خطوة ١", "خطوة ٢"],
                "checked": [True, False],
            },
        },
    }
    validated = validate_a2ui_action(valid_env)
    assert validated["action"]["name"] == "plan_progress_submit"
    assert "1 من 2" in action_to_prompt_text(validated, "ar")
    assert "1 of 2" in action_to_prompt_text(validated, "en")

    # Unsupported actions and oversized payloads must fail validation.
    with pytest.raises(ValidationError):
        UserMessage(
            age_group="3-5",
            severity="خفيف",
            a2ui_action={**valid_env, "action": {**valid_env["action"], "name": "exec_shell"}},
        )
    with pytest.raises(ValidationError):
        UserMessage(
            age_group="3-5",
            severity="خفيف",
            a2ui_action={**valid_env, "version": "0.9"},
        )
    huge = json.loads(json.dumps(valid_env))
    huge["action"]["context"]["pad"] = "x" * 9000
    with pytest.raises(ValidationError):
        UserMessage(age_group="3-5", severity="خفيف", a2ui_action=huge)


def test_backward_compatibility_for_legacy_211_and_220_clients():
    class _Req:
        def __init__(self, headers):
            self.headers = headers

    legacy_msg = UserMessage(age_group="4-6", severity="خفيف", message_text="تسميع سورة الفلق")
    assert legacy_msg.supports_a2ui is False
    assert _wants_a2ui(_Req({}), legacy_msg) is False

    reply_legacy = AssistantReply(
        reply_text="1. استمع للسورة.\n2. ردد كل آية.",
        domain="quran",
        severity="خفيف",
        needs_human_review=False,
        mode="llm_generated",
        metadata={"sources": []},
    )
    emitted_legacy = _attach_a2ui(
        reply_legacy,
        user_message=legacy_msg,
        query_text="تسميع سورة الفلق",
        supports_a2ui=False,
    )
    assert emitted_legacy == []
    assert "a2ui" not in (reply_legacy.metadata or {})

    optin_msg = UserMessage(
        age_group="4-6",
        severity="خفيف",
        message_text="تسميع سورة الفلق",
        supports_a2ui=True,
    )
    assert _wants_a2ui(_Req({}), optin_msg) is True
    assert _wants_a2ui(_Req({"X-A2UI-Version": "1.0"}), legacy_msg) is True

    reply_optin = AssistantReply(
        reply_text="1. استمع للسورة.\n2. ردد كل آية.",
        domain="quran",
        severity="خفيف",
        needs_human_review=False,
        mode="llm_generated",
        metadata={"sources": []},
    )
    emitted_optin = _attach_a2ui(
        reply_optin,
        user_message=optin_msg,
        query_text="تسميع سورة الفلق",
        supports_a2ui=True,
    )
    assert len(emitted_optin) == 1
    assert reply_optin.metadata["a2ui"] == emitted_optin

    action_only = UserMessage(
        age_group="4-6",
        severity="خفيف",
        message_text="",
        supports_a2ui=True,
        a2ui_action={
            "version": "1.0",
            "action": {
                "name": "activity_completed",
                "surfaceId": "comparison_activity_surface",
                "sourceComponentId": "kg_activity_card_root",
                "timestamp": "2026-12-06T12:00:00Z",
                "context": {"variant": "kg_activity"},
            },
        },
    )
    synthesized = _with_a2ui_prompt(action_only)
    assert "روضة البيت" in synthesized.message_text


def test_teen_age_group_uses_itqan_and_parenting_prose_never_hijacks_surah():
    # 13-15 teens must get itqanTajweed (not baraemKg via substring '3'/'5').
    teen_surah = build_a2ui_messages(
        reply_text="ابدأ بتلاوة سورة الملك أو النبأ بتجويد متقن.",
        query_text="تسميع سورة النبأ",
        age_group="13-15",
        domain="quran",
    )
    cs_teen = _assert_valid_create_surface(teen_surah[0], "SurahPracticeCard")
    assert cs_teen["dataModel"]["practice"]["mode"] == "itqanTajweed"

    # Parenting question containing 'الناس' + numbered plan must emit ActionablePlanCard, not Surah 114.
    shy_plan = build_a2ui_messages(
        reply_text="1. شجّع الطفل تدريجيًا على التحية.\n2. لا تجبره على الحديث أمام الحضور.",
        query_text="ابني يخجل من الكلام أمام الناس فماذا أفعل؟",
        age_group="4-6",
        domain="parenting",
    )
    assert len(shy_plan) == 1
    _assert_valid_create_surface(shy_plan[0], "ActionablePlanCard")


def test_malformed_action_context_rejected_cleanly_without_500():
    bad_checked = {
        "version": "1.0",
        "action": {
            "name": "plan_progress_submit",
            "surfaceId": "plan_surface",
            "sourceComponentId": "plan_card_root",
            "timestamp": "2026-12-06T12:00:00Z",
            "context": {"checked": 123},
        },
    }
    with pytest.raises(ValidationError):
        UserMessage(age_group="4-6", severity="خفيف", a2ui_action=bad_checked)

    # action_to_prompt_text stays safe and honors lang='en' fallback.
    open_env = {
        "version": "1.0",
        "action": {
            "name": "open_tasmee",
            "surfaceId": "surah_practice_112",
            "sourceComponentId": "surah_card_root",
            "timestamp": "2026-12-06T12:00:00Z",
            "context": {},
        },
    }
    assert "interactive card" in action_to_prompt_text(open_env, "en")
