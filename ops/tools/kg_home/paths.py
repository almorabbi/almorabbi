"""أين تعيش ملفات «روضة البيت» — تخطيط واحد للمستودع وللمجلد الخاص.

في المستودع:  ops/tools/kg_home/*.py  ·  ops/data/kg_home/{banks,reviewed,review,drafts}
              المحتوى النهائي: knowledge_base/curriculum/kg_home/{program.json,kgL-wNN.json}
خارج المستودع (مجلد عمل خاص): كل شيء بجوار السكربتات، وبيانات التطبيق من KG_APP_ROOT.
"""
from __future__ import annotations

import importlib.util
import os
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
_cand = HERE.parents[2] if len(HERE.parents) > 2 else None
REPO = _cand if (_cand and HERE.parent.name == "tools" and (_cand / "knowledge_base" / "curriculum").is_dir()) else None

if REPO:
    APP = REPO
    DATA = REPO / "ops" / "data" / "kg_home"
    CONTENT = REPO / "knowledge_base" / "curriculum" / "kg_home"
    SHEETS = REPO / "backend" / "app" / "services" / "kg_sheets.py"
    MEDIA = REPO / "backend" / "app" / "services" / "kg_media.py"
    MEDIA_MANIFEST = REPO / "docs" / "kg_home" / "manifest.json"
    GLM_LOG = Path(tempfile.gettempdir()) / "kg_home_glm_usage.jsonl"
else:
    APP = Path(os.environ.get("KG_APP_ROOT", "/tmp/kg-main-snap"))
    DATA = HERE
    CONTENT = HERE / "content" / "kg_home"
    SHEETS = HERE / "kg_sheets.py"
    MEDIA = HERE / "kg_media.py"
    MEDIA_MANIFEST = APP / "docs" / "kg_home" / "manifest.json"
    GLM_LOG = HERE / "glm_usage.jsonl"

BANKS = DATA / "banks"
DRAFTS = DATA / "drafts"      # مسودات النموذج قبل المراجعة (لا تدخل المستودع)
REVIEWED = DATA / "reviewed"  # مسودات مرّت بمراجعة نموذج من عائلة أخرى: مدخل التركيب
REVIEW = DATA / "review"      # تعليمات المراجعة وملفات تصحيحاتها
QURAN = APP / "mobile" / "assets" / "data" / "quran.json"
STORIES = APP / "mobile" / "assets" / "data" / "stories.json"


def load_sheets():
    """وحدة أوراق العمل (تعيش في الباك إند لأنه من يخدم صفحة الطباعة)."""
    spec = importlib.util.spec_from_file_location("kg_sheets", SHEETS)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def load_media():
    """وحدة وسائط «روضة البيت» والـmanifest (نفس نمط load_sheets)."""
    spec = importlib.util.spec_from_file_location("kg_media", MEDIA)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod
