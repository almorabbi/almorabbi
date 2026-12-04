#!/usr/bin/env python3
"""مدقّق محتوى «روضة البيت» النهائي — يُشغَّل على pre-commit وفي CI.

يفحص ملفات الأسابيع المركَّبة قياسًا بمصادر الحقيقة: مصحف التطبيق، قصصه، التتابع الحتمي،
وقواعد النص. لا شبكة ولا نموذج.

usage: check_kg_home.py [--content DIR] [--app DIR] [--selftest]
exit: 0 سليم · 1 مخالفات · 2 اختباره الذاتي فشل (المدقّق نفسه معطوب)
"""
from __future__ import annotations

import argparse
import copy
import hashlib
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

import arabic
import assemble
import gen_weeks
import paths
import scope

kg_sheets = paths.load_sheets()
kg_media = paths.load_media()
GLM_STRANDS = {"arabic", "math", "science", "english", "art", "habit"}
ALL_STRANDS = GLM_STRANDS | {"quran", "faith", "assessment", "free_play"}
DAY_ORDER = {1: ["quran", "faith"], 2: ["quran", "habit"], 3: ["quran", "faith"], 4: ["quran", "habit"]}
QURAN_MARKS = re.compile(r"[﴿﴾ۖ-ۭٱ]")


def sha(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def load(path: str):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


class Checker:
    def __init__(
        self,
        content: str,
        app: str,
        manifest_path: str | None = None,
        require_files: bool = False,
        collector_events: list[dict] | None = None,
        sent_clips: list[dict] | None = None,
        video_events: list[dict] | None = None,
        sent_videos: list[dict] | None = None,
        reviewer_chat_id: str | None = None,
    ):
        self.errors: list[str] = []
        self.content = content
        self.app = Path(app)
        self.require_files = require_files
        self.collector_events = collector_events
        self.sent_clips = sent_clips
        self.video_events = video_events
        self.sent_videos = sent_videos
        self.reviewer_chat_id = reviewer_chat_id
        self.program = load(os.path.join(content, "program.json"))
        self.weeks = {}
        for name in sorted(os.listdir(content)):
            if name.startswith("kg") and name.endswith(".json"):
                self.weeks[name[:-5]] = load(os.path.join(content, name))
        quran = load(os.path.join(app, "mobile/assets/data/quran.json"))
        self.ayat = {int(k): len(v) for k, v in quran.items()}
        raw = load(os.path.join(app, "mobile/assets/data/stories.json"))
        self.stories = {s["id"]: s for s in (raw if isinstance(raw, list) else raw["stories"])}
        self.skeleton = scope.build(app)
        self.outcomes = {o["id"] for o in self.program["outcomes"]}
        self.l1_words = load(str(paths.BANKS / "l1_words.json"))
        self.l2_reading = load(str(paths.BANKS / "l2_reading.json"))
        mpath = Path(manifest_path) if manifest_path else (self.app / kg_media.MANIFEST_REL)
        self.manifest_error: str | None = None
        if not mpath.is_file():
            self.manifest: dict = {"schema": kg_media.MANIFEST_SCHEMA, "assets": []}
            self.manifest_error = f"manifest: ملف {kg_media.MANIFEST_REL} مفقود"
        else:
            try:
                self.manifest = load(str(mpath))
            except (OSError, ValueError) as ex:
                self.manifest = {"schema": kg_media.MANIFEST_SCHEMA, "assets": []}
                self.manifest_error = f"manifest: تعذّر قراءة الـmanifest ({ex})"

    def approved_words(self) -> set[str]:
        """كل الكلمات المشكولة المراجَعة في البنوك (تظهر في ألعاب المراجعة خارج أسبوعها)."""
        if not hasattr(self, "_approved"):
            out: set[str] = set()
            for w in self.weeks.values():
                a = w["focus"].get("arabic") or {}
                out |= set(a.get("words", []))
                if a.get("sound"):
                    out.add(a["sound"])
                lines = list(a.get("sentences", []))
                if a.get("text"):
                    lines += [a["text"]["title"], *a["text"]["sentences"]]
                for line in lines:  # جمل القراءة المراجَعة: كل كلمة فيها معتمدة
                    out |= set(gen_weeks.TOKEN.findall(line))
            self._approved = out
        return self._approved

    def err(self, where: str, msg: str) -> None:
        self.errors.append(f"{where}: {msg}")

    # ------------------------------------------------------------ البرنامج
    def check_program(self) -> None:
        p = self.program
        for o in p["outcomes"]:
            if not o["sources"] or any(s not in p["sources"] for s in o["sources"]):
                self.err(f"outcome {o['id']}", "مخرج بلا مصدر معرَّف")
        for hid, h in p["habits"].items():
            if h["source"] and h["source"] not in p["sources"]:
                self.err(f"habit {hid}", "مصدر غير معرَّف")
            if h["tag"] != "practice" and not h["source"]:
                self.err(f"habit {hid}", "حقيقة رقمية بلا مصدر")
        if p["letters_order"] != scope.L1_LETTERS:
            self.err("program", "ترتيب الحروف لا يطابق التتابع")
        index = {w["id"]: w for w in p["weeks"]}
        if set(index) != set(self.skeleton):
            self.err("program", "فهرس الأسابيع لا يطابق الـ٧٢")
        for wid, w in index.items():
            if w["available"] != (wid in self.weeks):
                self.err(wid, "الفهرس يقول متاح/غير متاح بخلاف الملفات")
        for wid, w in self.weeks.items():
            if w["kind"] == "review":
                for c in w["focus"]["covers_weeks"]:
                    cid = f"kg{w['level']}-w{c:02d}"
                    if cid not in self.weeks:
                        self.err(wid, f"أسبوع مراجعة متاح وأسبوعه {cid} غير متاح")
        teach = [w for w in self.weeks.values() if w["kind"] == "teach"]
        if len(teach) == len(scope.TEACH_WEEKS) * 2:  # البرنامج كاملًا: كل مخرج له بند تقييم واحد على الأقل
            have = {it["outcome"] for w in teach for it in w["assessment"]}
            for oid in sorted(self.outcomes - have):
                self.err(f"outcome {oid}", "مخرج بلا أي بند تقييم: يبقى «لم يُقيَّم بعد» للأبد")
        if "اعتماد" not in p["disclaimer"] or "غير رسمي" not in p["disclaimer"]:
            self.err("program", "تنويه «غير رسمي/بلا اعتماد» مفقود")

    # ------------------------------------------------------------- الأسبوع
    def check_week(self, wid: str, w: dict) -> None:
        sk = self.skeleton.get(wid)
        if sk is None:
            return self.err(wid, "أسبوع خارج التتابع")
        for k in ("level", "week", "unit", "kind"):
            if w.get(k) != sk[k]:
                self.err(wid, f"{k} لا يطابق الهيكل")
        if w.get("schema") != "kg_home.week/1":
            self.err(wid, "schema")
        if not w["provenance"].get("validated"):
            self.err(wid, "غير مدقَّق")
        if [d["day"] for d in w["days"]] != [1, 2, 3, 4, 5]:
            return self.err(wid, "الأيام ليست ١–٥")
        if not isinstance(w.get("parent_note"), str) or len(w["parent_note"]) < 30:
            self.err(wid, "parent_note")
        sheet_ids = set()
        sheets = {sh["id"]: sh for sh in w["worksheets"]}
        for sh in w["worksheets"]:
            if sh["id"] in sheet_ids:
                self.err(wid, f"ورقة مكررة {sh['id']}")
            sheet_ids.add(sh["id"])
            try:
                b = kg_sheets.build(sh)
                if not b["tasks"] or not b["answers"]:
                    self.err(sh["id"], "ورقة بلا مهام أو بلا مفتاح")
            except Exception as ex:  # noqa: BLE001
                self.err(sh["id"], f"الورقة لا تُبنى: {ex!r}"[:160])
        item_ids = [it["id"] for it in w["assessment"]]
        if len(item_ids) != len(set(item_ids)) or not item_ids:
            self.err(wid, "بنود التقييم مكررة أو مفقودة")
        for it in w["assessment"]:
            if it["outcome"] not in self.outcomes:
                self.err(it["id"], f"مخرج غير معرَّف {it['outcome']}")
        en_ok = gen_weeks.english_allowed(sk) if sk["kind"] == "teach" else set()
        voweled = self.approved_words()
        if sk["kind"] == "teach":
            self.check_focus(wid, w, sk)
            if w["worksheets"] != assemble.worksheets(sk):
                self.err(wid, "أوراق الأسبوع لا تطابق ما يولّده التتابع")
            if w["assessment"] != assemble.assessment(sk):
                self.err(wid, "بنود التقييم لا تطابق ما يولّده التتابع")
            want = assemble.sheet_links(sk)
            got = {(d["day"], s["strand"]): s["worksheet"] for d in w["days"] for s in d["segments"] if s.get("worksheet")}
            if got != want:
                self.err(wid, f"ربط الأوراق بالفقرات لا يطابق التتابع: {sorted(set(got.items()) ^ set(want.items()))[:3]}")
            for sid in sorted(sheet_ids - set(got.values())):
                self.err(sid, "ورقة غير مربوطة بأي فقرة يومية")
        for d in w["days"]:
            segs = d["segments"]
            where = f"{wid}/d{d['day']}"
            if d["minutes"] != sum(s["minutes"] for s in segs) or not 10 <= d["minutes"] <= 45:
                self.err(where, f"دقائق اليوم {d['minutes']} خارج ١٠–٤٥ أو لا تساوي مجموع فقراته")
            strands = [s["strand"] for s in segs]
            if any(s not in ALL_STRANDS for s in strands) or strands[0] != "quran":
                self.err(where, f"خيوط غير صحيحة {strands}")
            if sk["kind"] == "teach" and d["day"] <= 4:
                rot = sk["rotation"][d["day"] - 1]
                if strands != DAY_ORDER[d["day"]] + ["arabic", "math", rot]:
                    self.err(where, f"ترتيب الفقرات {strands}")
            for s in segs:
                self.check_segment(f"{where}/{s['strand']}", s, sk, w, sheets, set(item_ids), en_ok, voweled)
        self.errors += kg_media.validate_week_media(
            wid, w, self.manifest, app_root=self.app, l1_words=self.l1_words, l2_reading=self.l2_reading
        )

    def check_media(self) -> None:
        if self.manifest_error:
            self.errors.append(self.manifest_error)
            return
        self.errors += kg_media.validate_manifest(
            self.manifest,
            app_root=self.app,
            l1_words=self.l1_words,
            l2_reading=self.l2_reading,
            letters=scope.L1_LETTERS,
            require_files=self.require_files,
            collector_events=self.collector_events,
            sent_clips=self.sent_clips,
            video_events=self.video_events,
            sent_videos=self.sent_videos,
            reviewer_chat_id=self.reviewer_chat_id,
        )

    def check_focus(self, wid: str, w: dict, sk: dict) -> None:
        a = sk["arabic"]
        words = w["focus"]["arabic"].get("words", [])
        if a["stage"] == "letter":
            if len(words) != 4:
                self.err(wid, "كلمات الحرف ليست أربعًا")
            for wd in words:
                if arabic.strip_marks(wd)[:1] != a["letter"]:
                    self.err(wid, f"كلمة لا تبدأ بحرف الأسبوع: {wd}")
                elif not wd.startswith(a["sound"]):
                    self.err(wid, f"كلمة لا تبدأ بصوت الأسبوع «{a['sound']}»: {wd}")
        if a["stage"] == "reading":
            allowed = set(a["features_allowed"])
            if len(words) < 8:
                self.err(wid, "كلمات القراءة أقل من ثمانٍ")
            lines = list(w["focus"]["arabic"].get("sentences", []))
            text = w["focus"]["arabic"].get("text")
            if text:
                lines += [text["title"], *text["sentences"]]
            for wd in words + [t for line in lines for t in gen_weeks.TOKEN.findall(line)]:
                p = arabic.check_word(wd, allowed)
                if p:
                    self.err(wid, f"كلمة قراءة خارج المدروس: {wd} ({'; '.join(p)})")
        if w["focus"]["story"]["id"] != sk["story"]["id"] or w["focus"]["habit"]["id"] != sk["habit"]["id"]:
            self.err(wid, "القصة أو العادة لا تطابق التتابع")
        if w["focus"]["quran"] != sk["quran"]["new"]:
            self.err(wid, "مقطع القرآن لا يطابق التتابع")

    def check_segment(self, where, s, sk, w, sheets, item_ids, en_ok, voweled) -> None:
        strand = s["strand"]
        steps = list(s.get("steps", []))
        ws = s.get("worksheet")
        if ws and strand in GLM_STRANDS:
            if ws not in sheets:
                return self.err(where, f"ورقة عمل غير معرَّفة {ws}")
            # تعليمة الورقة حتمية: آخر خطوة = ما يُشتق من عناوين مهام الورقة نفسها، فلا تطلب ما ليس فيها.
            try:
                expected = kg_sheets.step(sheets[ws])
            except Exception:  # noqa: BLE001 — ورقة لا تُبنى: سُجّلت في فحص الأوراق
                expected = None
            if not steps or steps[-1] != expected:
                self.err(where, f"تعليمة ورقة العمل لا تطابق مهام الورقة {ws}")
            steps = steps[:-1]
        text = " ".join([s.get("title", ""), *steps, s.get("say", ""), s.get("tip", ""), *s.get("materials", [])])
        if not s.get("title") or not s.get("steps"):
            self.err(where, "فقرة بلا عنوان أو بلا خطوات")
        if strand == "quran":
            ref = s.get("ref")
            if ref:
                n = self.ayat.get(ref["surah"])
                if not n or not 1 <= ref["from"] <= ref["to"] <= n or scope.SURAH_NAMES.get(ref["surah"]) != ref["name"]:
                    self.err(where, f"مرجع قرآني خاطئ {ref}")
            known = set(sk["quran"]["known"])
            for r in s.get("review", []):
                if r["surah"] not in known or scope.SURAH_NAMES.get(r["surah"]) != r["name"]:
                    self.err(where, f"مراجعة سورة لم تُحفظ بعد {r}")
            if QURAN_MARKS.search(text):
                self.err(where, "نص قرآني داخل فقرة القرآن (المسموح مرجع فقط)")
            return
        if strand == "faith":
            st = self.stories.get(s.get("story_id"))
            if not st:
                return self.err(where, "قصة غير موجودة في التطبيق")
            if s["kind"] == "story":
                sc = s["scripture"]
                if sc["text"] != st["islamicValue"] or sc["sha256"] != sha(st["islamicValue"]):
                    self.err(where, "النص الشرعي لا يطابق قصة التطبيق حرفيًا")
                if s["questions"] != st["discussionQuestions"]:
                    self.err(where, "أسئلة النقاش لا تطابق قصة التطبيق")
            elif s["kind"] == "challenge":
                ch = s["challenge"]
                if ch["text"] != st["actionChallenge"] or ch["sha256"] != sha(st["actionChallenge"]):
                    self.err(where, "تحدّي القصة لا يطابق التطبيق حرفيًا")
            if QURAN_MARKS.search(" ".join(s["steps"])):
                self.err(where, "نص شرعي في الخطوات")
            return
        if strand == "assessment":
            if not set(s.get("items", [])) <= item_ids:
                self.err(where, "بند تقييم غير معرَّف")
            return
        if strand == "free_play":
            return
        # فقرات كتبها النموذج (أو قالب نثري في أسابيع المراجعة)
        probs: list[str] = []
        allow_screen = sk["kind"] == "teach" and sk["habit"]["id"] == "screen_rule" and strand == "habit"
        gen_weeks.check_text_rules(text, where, probs, allow_screen, en_ok if strand == "english" else None,
                                   voweled)  # الكلمات المراجَعة مسموحة في أي فقرة
        bare = arabic.strip_marks(text)
        if gen_weeks.SHEET_WORDS.search(bare):
            probs.append(f"{where}: ذكر ورقة العمل خارج تعليمتها الحتمية")
        if strand == "arabic" and gen_weeks.no_dictation(sk) and gen_weeks.DICTATION.search(bare):
            probs.append(f"{where}: إملاء في الوحدة الأولى من المستوى الثاني (المطلوب تركيب ببطاقات الحروف)")
        if strand == "math":
            plain = text.translate(gen_weeks.EN_NUM)
            for x, op, y, z in gen_weeks.EQ.findall(plain):
                if (int(x) + int(y) if op == "+" else int(x) - int(y)) != int(z):
                    probs.append(f"{where}: عملية خاطئة {x}{op}{y}={z}")
        self.errors += [p for p in probs if "كلمات إنجليزية" not in p or sk["kind"] == "teach"]
        if not 2 <= len(steps) <= 4:
            self.err(where, "عدد الخطوات خارج ٢–٤ (دون تعليمة الورقة)")

    def run(self) -> list[str]:
        self.check_program()
        self.check_media()
        for wid, w in self.weeks.items():
            self.check_week(wid, w)
        return self.errors


def _make_box(btype: bytes, body: bytes) -> bytes:
    return struct.pack(">I4s", 8 + len(body), btype) + body


def _write_test_mp4(path: Path, with_silent_audio: bool) -> None:
    """Create a tiny real MP4 for selftest (silent or digital-silence AAC stream, zero speech)."""
    ffmpeg = shutil.which("ffmpeg")
    if ffmpeg:
        cmd = [ffmpeg, "-y", "-v", "error", "-f", "lavfi", "-i", "color=c=black:s=16x16:d=0.1:r=10"]
        if with_silent_audio:
            cmd += ["-f", "lavfi", "-i", "anullsrc=r=8000:cl=mono", "-t", "0.1",
                    "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "16k", "-shortest"]
        else:
            cmd += ["-c:v", "libx264", "-pix_fmt", "yuv420p", "-an"]
        cmd.append(str(path))
        subprocess.run(cmd, check=True)
        return
    # Minimal ISO BMFF container fallback when ffmpeg is absent.
    ftyp = _make_box(b"ftyp", b"isom\x00\x00\x02\x00isom")
    tracks = [_make_box(b"trak", _make_box(b"mdia", _make_box(b"hdlr", b"\x00" * 8 + b"vide" + b"\x00" * 12)))]
    if with_silent_audio:
        tracks.append(_make_box(b"trak", _make_box(b"mdia", _make_box(b"hdlr", b"\x00" * 8 + b"soun" + b"\x00" * 12))))
    path.write_bytes(ftyp + _make_box(b"moov", b"".join(tracks)))


def selftest(content: str, app: str) -> bool:
    """يفسد نسخة في الذاكرة بتخريبات مزروعة، ولكل تخريب رسالة منتظرة: المدقّق الذي لا يمسكها كلها
    (بالرسالة الصحيحة لا بأي خطأ) معطوب."""
    base = Checker(content, app)
    if base.run():
        print("selftest: المحتوى الأساس غير سليم، صحّحه أولًا")
        return False
    teach = next(w for w in base.weeks.values() if w["kind"] == "teach")
    wid = teach["id"]

    def mutated(fn, target: str, needle: str, app_override: Path | None = None) -> bool:
        c = Checker(content, app)
        if app_override is not None:
            c.app = app_override
        c.weeks = copy.deepcopy(base.weeks)
        c.program = copy.deepcopy(base.program)
        c.manifest = copy.deepcopy(base.manifest)
        c.manifest_error = None
        fn(c.weeks[target], c)
        return any(needle in e for e in c.run())

    def first(pred) -> str:
        return next(w["id"] for w in base.weeks.values() if w["kind"] == "teach" and pred(w))

    letter = first(lambda w: w["focus"]["arabic"]["stage"] == "letter")
    l2u1 = first(lambda w: w["level"] == 2 and w["unit"] == 1)

    def retag(c, a: str, b: str) -> None:
        for w in c.weeks.values():
            for it in w["assessment"]:
                if it["outcome"] == a:
                    it["outcome"] = b

    def flip_first_vowel(w) -> None:
        wd = w["focus"]["arabic"]["words"][0]
        w["focus"]["arabic"]["words"][0] = wd[0] + arabic.KASRA + wd[2:]

    def seg(w, strand, day=0):
        return next(s for s in w["days"][day]["segments"] if s["strand"] == strand)

    # الاسم: (التخريب، الأسبوع المستهدف، جزء من الرسالة المنتظرة)
    cases = {
        "حديث محرَّف": (lambda w, c: seg(w, "faith")["scripture"].__setitem__("text", seg(w, "faith")["scripture"]["text"] + " "), wid, "لا يطابق قصة التطبيق"),
        "آية بيد النموذج": (lambda w, c: seg(w, "math")["steps"].__setitem__(0, "قال تعالى ﴿ٱلۡحَمۡدُ لِلَّهِ﴾ ثم عدّوا."), wid, "محتوى شرعي"),
        "مرجع قرآني خارج السورة": (lambda w, c: seg(w, "quran")["ref"].__setitem__("to", 999), wid, "مرجع قرآني خاطئ"),
        "عملية خاطئة": (lambda w, c: seg(w, "math")["steps"].__setitem__(0, "اكتبوا أمامه ٢ + ٢ = ٥ واطلبوا منه العدّ."), wid, "عملية خاطئة"),
        "عامية": (lambda w, c: seg(w, "arabic")["steps"].__setitem__(0, "قولوا له عشان يركّز في الحرف ده كويس."), wid, "عامية"),
        "شاشة": (lambda w, c: seg(w, "arabic")["steps"].__setitem__(0, "شغّلوا له فيديو عن الحرف على الهاتف ثم اسألوه."), wid, "شاشة"),
        "ورقة مفقودة": (lambda w, c: w.__setitem__("worksheets", []), wid, "ورقة عمل غير معرَّفة"),
        "مخرج مجهول": (lambda w, c: w["assessment"][0].__setitem__("outcome", "ZZ"), wid, "مخرج غير معرَّف"),
        "فهرس كاذب": (lambda w, c: c.program["weeks"][0].__setitem__("available", not c.program["weeks"][0]["available"]), wid, "الفهرس يقول"),
        "كلمة حرف بحركة غير صوت الأسبوع": (lambda w, c: flip_first_vowel(w), letter, "لا تبدأ بصوت الأسبوع"),
        "ورقة غير مربوطة بفقرة": (lambda w, c: seg(w, "habit", 1).pop("worksheet"), wid, "ورقة غير مربوطة"),
        "تعليمة ورقة تطلب ما ليس فيها": (lambda w, c: seg(w, "math", 2)["steps"].__setitem__(-1, "أكملوا الورقة: صِلوا كل كلمة بصورتها."), wid, "لا تطابق مهام الورقة"),
        "ورقة بنوع غير نوع الدرس": (lambda w, c: next(sh for sh in w["worksheets"] if sh["id"].endswith("-ma")).__setitem__("type", "pattern"), wid, "أوراق الأسبوع لا تطابق"),
        "ذكر ورقة العمل في نص النموذج": (lambda w, c: seg(w, "math")["steps"].__setitem__(0, "أكملوا ورقة العمل معه ثم عدّوا الأزرار."), wid, "خارج تعليمتها الحتمية"),
        "مخرج بلا بند تقييم": (lambda w, c: retag(c, "M11", "M3"), wid, "مخرج بلا أي بند تقييم"),
        "بند تقييم محذوف": (lambda w, c: w["assessment"].pop(), wid, "بنود التقييم لا تطابق"),
        "إملاء في أول وحدة من المستوى الثاني": (lambda w, c: seg(w, "arabic", 3)["steps"].__setitem__(0, "أملوا على طفلكم كلمتين من كلمات الأسبوع واطلبوا منه كتابتهما."), l2u1, "إملاء في الوحدة الأولى"),
    }
    ok = True
    for name, (fn, target, needle) in cases.items():
        caught = mutated(fn, target, needle)
        ok &= caught
        print(("  ✓ " if caught else "  ✗ لم يُمسَك: ") + name)

    # ── تخريبات الوسائط الأربعة (مع ملفات حقيقية مؤقتة على القرص بلا صوت مولَّد) ──
    with tempfile.TemporaryDirectory() as td:
        tmp_app = Path(td)
        for sub in ("audio/letters", "audio/words", "words", "videos"):
            (tmp_app / "docs/kg_home" / sub).mkdir(parents=True, exist_ok=True)

        w_letter = base.weeks[letter]
        let = w_letter["focus"]["arabic"]["letter"]
        snd = w_letter["focus"]["arabic"]["sound"]
        word0 = w_letter["focus"]["arabic"]["words"][0]
        # Second letter week for human-audio-backed video positive control
        letter2 = first(lambda w: w["focus"]["arabic"]["stage"] == "letter" and w["id"] != letter)
        let2 = base.weeks[letter2]["focus"]["arabic"]["letter"]

        f_sound = tmp_app / "docs/kg_home/audio/letters/l1_sound.m4a"
        f_name = tmp_app / "docs/kg_home/audio/letters/l1_name.m4a"
        f_waud = tmp_app / "docs/kg_home/audio/words/w0.m4a"
        f_wimg = tmp_app / "docs/kg_home/words/w0.webp"
        f_poster = tmp_app / "docs/kg_home/videos/l1_poster.webp"
        f_vid_silent = tmp_app / "docs/kg_home/videos/l1_silent.mp4"
        f_vid_audio = tmp_app / "docs/kg_home/videos/l2_with_audio.mp4"
        f_vid_rebuilt = tmp_app / "docs/kg_home/videos/l1_rebuilt.mp4"

        f_sound.write_bytes(b"\x00" * 64)
        f_name.write_bytes(b"\x00" * 48)
        f_waud.write_bytes(b"\x00" * 56)
        f_wimg.write_bytes(b"RIFF\x00\x00\x00\x00WEBP")
        f_poster.write_bytes(b"RIFF\x00\x00\x00\x00WEBPposter")
        _write_test_mp4(f_vid_silent, with_silent_audio=False)
        _write_test_mp4(f_vid_audio, with_silent_audio=True)
        # Rebuilt silent MP4 with distinct bytes & sha256 (append harmless free box)
        f_vid_rebuilt.write_bytes(f_vid_silent.read_bytes() + _make_box(b"free", b"rebuild-v2"))

        def h(p: Path) -> str:
            return hashlib.sha256(p.read_bytes()).hexdigest()

        sha_vid_silent = h(f_vid_silent)
        sha_vid_audio = h(f_vid_audio)
        sha_vid_rebuilt = h(f_vid_rebuilt)

        valid_reviewer = "reviewer-chat-01"
        valid_sent_clips = [
            {"clip_id": "l1_name_clip", "kind": "letter_name", "key": let, "message_id": 181},
            {"clip_id": "w0_clip", "kind": "word_audio", "key": word0, "message_id": 182},
        ]
        valid_collector_events = [
            {
                "event_type": "reply",
                "update_id": 5001,
                "message_id": 251,
                "reply_to_message_id": 181,
                "chat_id": valid_reviewer,
                "from_id": valid_reviewer,
                "date_iso": "2026-11-29",
                "text": "تمام",
            },
            {
                "event_type": "callback",
                "update_id": 5002,
                "callback_query_id": "9001",
                "message_id": 182,
                "chat_id": valid_reviewer,
                "from_id": valid_reviewer,
                "date_iso": "2026-11-29",
                "data": "kg_aud:approve:w0_clip",
            },
        ]
        valid_sent_videos = [
            {"slug": "l1_let", "letter": let, "message_id": 270, "sha256": sha_vid_silent},
            {"slug": "l2_let", "letter": let2, "message_id": 271, "sha256": sha_vid_audio},
        ]
        valid_video_events = [
            {
                "event_type": "callback",
                "update_id": 6001,
                "callback_query_id": "9101",
                "message_id": 270,
                "chat_id": valid_reviewer,
                "from_id": valid_reviewer,
                "date_iso": "2026-11-29",
                "slug": "l1_let",
                "action": "approve",
                "data": "kg_vid:approve:l1_let",
            },
            {
                "event_type": "callback",
                "update_id": 6002,
                "callback_query_id": "9102",
                "message_id": 271,
                "chat_id": valid_reviewer,
                "from_id": valid_reviewer,
                "date_iso": "2026-11-29",
                "slug": "l2_let",
                "action": "approve",
                "data": "kg_vid:approve:l2_let",
            },
        ]

        valid_manifest = {
            "schema": kg_media.MANIFEST_SCHEMA,
            "point_to_body": ["أَنْفْ"],
            "assets": [
                {"kind": "letter_sound", "key": snd, "file": "docs/kg_home/audio/letters/l1_sound.m4a",
                 "sha256": h(f_sound), "source": "human", "recorder": "reciter-01"},
                {"kind": "letter_name", "key": let, "file": "docs/kg_home/audio/letters/l1_name.m4a",
                 "sha256": h(f_name), "source": "tts", "model": "gemini-3.8-flash-tts",
                 "voice": "Algieba", "ear_approved": True,
                 "approval_card_id": "251", "approved_on": "2026-11-29"},
                {"kind": "word_audio", "key": word0, "file": "docs/kg_home/audio/words/w0.m4a",
                 "sha256": h(f_waud), "source": "tts", "model": "gemini-3.8-flash-tts",
                 "voice": "Algieba", "ear_approved": True,
                 "approval_card_id": "cb:9001", "approved_on": "2026-11-29"},
                {"kind": "word_image", "key": word0, "file": "docs/kg_home/words/w0.webp",
                 "sha256": h(f_wimg), "source": "paper_cut_illustration"},
                {"kind": "letter_video_poster", "key": let, "file": "docs/kg_home/videos/l1_poster.webp",
                 "sha256": h(f_poster), "source": "kg_home_video_poster"},
                {"kind": "letter_video", "key": let, "file": "docs/kg_home/videos/l1_silent.mp4",
                 "sha256": sha_vid_silent, "poster": "docs/kg_home/videos/l1_poster.webp",
                 "duration_s": 70, "source": "kg_home_video", "audio_sources": [],
                 "video_approved": True, "approval_card_id": "kg_vid:cb:9101",
                 "approved_on": "2026-11-29", "approved_sha256": sha_vid_silent},
                {"kind": "letter_video", "key": let2, "file": "docs/kg_home/videos/l2_with_audio.mp4",
                 "sha256": sha_vid_audio, "duration_s": 75, "source": "kg_home_video",
                 "audio_sources": [
                     "docs/kg_home/audio/letters/l1_sound.m4a",
                     "docs/kg_home/audio/letters/l1_name.m4a",
                 ],
                 "video_approved": True, "approval_card_id": "kg_vid:cb:9102",
                 "approved_on": "2026-11-29", "approved_sha256": sha_vid_audio},
            ],
        }

        # شاهد إيجابي: manifest سليم مع وسائط كاملة وسجل تليجرام مطابق للصوت والفيديو يجب أن يمرّ بصفر مخالفات
        pos = Checker(
            content,
            app,
            collector_events=copy.deepcopy(valid_collector_events),
            sent_clips=copy.deepcopy(valid_sent_clips),
            video_events=copy.deepcopy(valid_video_events),
            sent_videos=copy.deepcopy(valid_sent_videos),
            reviewer_chat_id=valid_reviewer,
        )
        pos.app = tmp_app
        pos.weeks = copy.deepcopy(base.weeks)
        pos.program = copy.deepcopy(base.program)
        pos.manifest = copy.deepcopy(valid_manifest)
        pos.manifest_error = None
        ar_pos = pos.weeks[letter]["focus"]["arabic"]
        ar_pos["letter_sound_audio"] = "docs/kg_home/audio/letters/l1_sound.m4a"
        ar_pos["letter_name_audio"] = "docs/kg_home/audio/letters/l1_name.m4a"
        ar_pos["word_cards"] = [{"word": word0, "image": "docs/kg_home/words/w0.webp", "audio": "docs/kg_home/audio/words/w0.m4a"}]
        ar_pos["letter_video"] = {"file": "docs/kg_home/videos/l1_silent.mp4", "poster": "docs/kg_home/videos/l1_poster.webp", "duration_s": 70}
        pos_errs = pos.run()
        if pos_errs:
            ok = False
            print("  ✗ شاهد الوسائط السليم فشل:", pos_errs[:3])
        else:
            print("  ✓ شاهد وسائط سليم (صوت بشري + TTS مربوط بردّ تليجرام + point_to_body + فيديو بموافقة kg_vid على نفس البصمة)")

        def setup_valid(w, c):
            c.manifest = copy.deepcopy(valid_manifest)
            c.collector_events = copy.deepcopy(valid_collector_events)
            c.sent_clips = copy.deepcopy(valid_sent_clips)
            c.video_events = copy.deepcopy(valid_video_events)
            c.sent_videos = copy.deepcopy(valid_sent_videos)
            c.reviewer_chat_id = valid_reviewer

        def fault_unregistered_file(w, c):
            setup_valid(w, c)
            w["focus"]["arabic"]["letter_sound_audio"] = "docs/kg_home/audio/letters/not_in_manifest.m4a"

        def fault_bad_sha(w, c):
            setup_valid(w, c)
            bad = "0" if c.manifest["assets"][3]["sha256"][0] != "0" else "1"
            c.manifest["assets"][3]["sha256"] = bad + c.manifest["assets"][3]["sha256"][1:]

        def fault_card_word_diacritics(w, c):
            setup_valid(w, c)
            w["focus"]["arabic"]["word_cards"] = [
                {"word": arabic.strip_marks(word0), "image": "docs/kg_home/words/w0.webp"}
            ]

        def fault_manifest_word_diacritics(w, c):
            setup_valid(w, c)
            c.manifest["assets"][3]["key"] = arabic.strip_marks(word0)

        def fault_unknown_audio_source(w, c):
            setup_valid(w, c)
            c.manifest["assets"][0]["source"] = "ai_clone"

        def fault_missing_recorder(w, c):
            setup_valid(w, c)
            c.manifest["assets"][0]["recorder"] = ""

        def fault_personal_name_recorder(w, c):
            setup_valid(w, c)
            c.manifest["assets"][0]["recorder"] = "أحمد"

        def fault_tts_ear_approved_false(w, c):
            setup_valid(w, c)
            c.manifest["assets"][1]["ear_approved"] = False

        def fault_tts_ear_approved_missing(w, c):
            setup_valid(w, c)
            c.manifest["assets"][1].pop("ear_approved", None)

        def fault_tts_ear_approved_string(w, c):
            setup_valid(w, c)
            c.manifest["assets"][1]["ear_approved"] = "true"

        def fault_tts_missing_model(w, c):
            setup_valid(w, c)
            c.manifest["assets"][1]["model"] = ""

        def fault_tts_missing_voice(w, c):
            setup_valid(w, c)
            c.manifest["assets"][1]["voice"] = ""

        def fault_tts_missing_card_id(w, c):
            setup_valid(w, c)
            c.manifest["assets"][2]["approval_card_id"] = ""

        def fault_tts_bad_approved_on(w, c):
            setup_valid(w, c)
            c.manifest["assets"][2]["approved_on"] = "2026-13-45"

        def fault_video_undeclared_audio(w, c):
            setup_valid(w, c)
            # الفيديو ذو قناة الصوت الفعلية يدّعي أنه صامت (audio_sources=[])
            c.manifest["assets"][6]["audio_sources"] = []

        def fault_video_unregistered_audio_source(w, c):
            setup_valid(w, c)
            c.manifest["assets"][6]["audio_sources"] = ["docs/kg_home/audio/letters/unregistered_tts.m4a"]

        def fault_video_unapproved_tts_audio_source(w, c):
            setup_valid(w, c)
            c.manifest["assets"][1]["ear_approved"] = False

        def fault_tts_approval_without_matching_reply(w, c):
            setup_valid(w, c)
            # إزالة ردّ المراجع من سجل جامع تليجرام مع بقاء ear_approved=true في الـmanifest
            c.collector_events = [c.collector_events[1]]

        def fault_tts_reply_wrong_message_id(w, c):
            setup_valid(w, c)
            c.collector_events[0]["reply_to_message_id"] = 999

        def fault_tts_reply_unclear_text(w, c):
            setup_valid(w, c)
            c.collector_events[0]["text"] = "ممكن نشوف لاحقًا"

        def fault_tts_reply_wrong_chat(w, c):
            setup_valid(w, c)
            c.collector_events[0]["from_id"] = "stranger-999"

        def fault_point_to_body_bad_word(w, c):
            setup_valid(w, c)
            c.manifest["point_to_body"] = ["انف"]  # بلا تشكيل مخالف للبنك

        def fault_point_to_body_with_image(w, c):
            setup_valid(w, c)
            c.manifest["point_to_body"] = [word0]

        def fault_video_unapproved_false(w, c):
            setup_valid(w, c)
            c.manifest["assets"][5]["video_approved"] = False

        def fault_video_non_kg_vid_card(w, c):
            setup_valid(w, c)
            c.manifest["assets"][5]["approval_card_id"] = "cb:9101"

        def fault_video_approved_sha_mismatch(w, c):
            setup_valid(w, c)
            c.manifest["assets"][5]["approved_sha256"] = sha_vid_rebuilt

        def fault_video_rebuilt_new_sha_without_new_kg_vid(w, c):
            setup_valid(w, c)
            # إعادة بناء الفيديو ببصمة جديدة وتحديث sha256 وapproved_sha256 مع بقاء ضغطة kg_vid القديمة على البصمة القديمة فقط
            c.manifest["assets"][5]["file"] = "docs/kg_home/videos/l1_rebuilt.mp4"
            c.manifest["assets"][5]["sha256"] = sha_vid_rebuilt
            c.manifest["assets"][5]["approved_sha256"] = sha_vid_rebuilt

        def fault_video_missing_kg_vid_event(w, c):
            setup_valid(w, c)
            c.video_events = [c.video_events[1]]

        def fault_video_kg_vid_wrong_chat(w, c):
            setup_valid(w, c)
            c.video_events[0]["from_id"] = "stranger-999"

        def fault_video_kg_vid_rejected(w, c):
            setup_valid(w, c)
            c.video_events.append({
                "event_type": "callback",
                "update_id": 6099,
                "callback_query_id": "9199",
                "message_id": 270,
                "chat_id": valid_reviewer,
                "from_id": valid_reviewer,
                "date_iso": "2026-11-29",
                "slug": "l1_let",
                "action": "reject",
                "data": "kg_vid:reject:l1_let",
            })

        media_cases = {
            "ملف وسائط غير مسجَّل في الـmanifest": (fault_unregistered_file, letter, "غير مسجَّل في الـmanifest"),
            "بصمة ملف وسائط لا تطابق القرص": (fault_bad_sha, letter, "بصمة sha256 لا تطابق الملف"),
            "كلمة في بطاقة بتشكيل مخالف للبنك": (fault_card_word_diacritics, letter, "لا تطابق البنك حرفيًا بالتشكيل"),
            "كلمة في الـmanifest بتشكيل مخالف للبنك": (fault_manifest_word_diacritics, letter, "لا تطابق البنك حرفيًا بالتشكيل"),
            "ملف صوت بمصدر غير مسموح به": (fault_unknown_audio_source, letter, "مصدر الصوت غير مسموح به"),
            "ملف صوت بشري بلا كود المسجِّل": (fault_missing_recorder, letter, "كود مسجِّل محايد"),
            "ملف صوت بشري باسم شخص بدل كود محايد": (fault_personal_name_recorder, letter, "كود مسجِّل محايد"),
            "ملف صوت TTS بلا موافقة أذن (false)": (fault_tts_ear_approved_false, letter, "موافقة أذن صريحة"),
            "ملف صوت TTS بلا حقل ear_approved": (fault_tts_ear_approved_missing, letter, "موافقة أذن صريحة"),
            "ملف صوت TTS بقيمة نصية بدل boolean في ear_approved": (fault_tts_ear_approved_string, letter, "موافقة أذن صريحة"),
            "ملف صوت TTS بلا اسم الموديل": (fault_tts_missing_model, letter, "اسم موديل صالح"),
            "ملف صوت TTS بلا اسم الصوت": (fault_tts_missing_voice, letter, "اسم صوت صالح"),
            "ملف صوت TTS بلا رقم بطاقة الموافقة": (fault_tts_missing_card_id, letter, "رقم بطاقة موافقة صالح"),
            "ملف صوت TTS بتاريخ موافقة غير صالح": (fault_tts_bad_approved_on, letter, "تاريخ موافقة صالح"),
            "موافقة TTS من غير رد مطابق في سجل تليجرام": (fault_tts_approval_without_matching_reply, letter, "بلا رد مطابق من المراجع في سجل جامع تليجرام"),
            "موافقة TTS بردّ على رسالة غير رسالة المقطع": (fault_tts_reply_wrong_message_id, letter, "بلا رد مطابق من المراجع في سجل جامع تليجرام"),
            "موافقة TTS بردّ غير واضح لم يُحسم": (fault_tts_reply_unclear_text, letter, "بلا رد مطابق من المراجع في سجل جامع تليجرام"),
            "موافقة TTS من محادثة غير محادثة المراجع": (fault_tts_reply_wrong_chat, letter, "بلا رد مطابق من المراجع في سجل جامع تليجرام"),
            "كلمة في point_to_body بتشكيل مخالف للبنك": (fault_point_to_body_bad_word, letter, "لا تطابق البنك حرفيًا بالتشكيل"),
            "كلمة في point_to_body معها صورة word_image": (fault_point_to_body_with_image, letter, "مصنَّفة point_to_body ويُمنع إرفاق صورة"),
            "فيديو حرف بلا موافقة صريحة (video_approved=false)": (fault_video_unapproved_false, letter, "بلا موافقة صريحة"),
            "فيديو حرف بمعرّف موافقة ليس kg_vid": (fault_video_non_kg_vid_card, letter, "بلا معرّف موافقة kg_vid صالح"),
            "فيديو حرف ببصمة approved_sha256 لا تطابق sha256": (fault_video_approved_sha_mismatch, letter, "لا تطابق بصمة الفيديو الحالية sha256"),
            "فيديو حرف أُعيد بناؤه ببصمة جديدة بلا مراجعة kg_vid جديدة": (fault_video_rebuilt_new_sha_without_new_kg_vid, letter, "بلا ضغطة kg_vid مطابقة من المراجع على نفس بصمة sha256"),
            "فيديو حرف بلا ضغطة kg_vid في سجل جامع تليجرام": (fault_video_missing_kg_vid_event, letter, "بلا ضغطة kg_vid مطابقة من المراجع على نفس بصمة sha256"),
            "فيديو حرف بضغطة kg_vid من غير محادثة المراجع": (fault_video_kg_vid_wrong_chat, letter, "بلا ضغطة kg_vid مطابقة من المراجع على نفس بصمة sha256"),
            "فيديو حرف رُفض لاحقًا بضغطة kg_vid:reject": (fault_video_kg_vid_rejected, letter, "بلا ضغطة kg_vid مطابقة من المراجع على نفس بصمة sha256"),
            "فيديو حرف فيه قناة صوت غير مصرَّح بها": (fault_video_undeclared_audio, letter, "قناة صوت غير مصرَّح بها"),
            "فيديو حرف بقناة صوت غير مسجَّلة في الـmanifest": (fault_video_unregistered_audio_source, letter, "ليست مقطعًا صوتيًا معتمدًا"),
            "فيديو حرف بقناة صوت TTS غير معتمد": (fault_video_unapproved_tts_audio_source, letter, "ليست مقطعًا صوتيًا معتمدًا"),
        }
        for name, (fn, target, needle) in media_cases.items():
            caught = mutated(fn, target, needle, app_override=tmp_app)
            ok &= caught
            print(("  ✓ " if caught else "  ✗ لم يُمسَك: ") + name)

    return ok


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--content", default=str(paths.CONTENT))
    ap.add_argument("--app", default=str(paths.APP))
    ap.add_argument("--manifest", default=None)
    ap.add_argument("--approval-log", default=None)
    ap.add_argument("--sent-map", default=None)
    ap.add_argument("--video-approval-log", default=None)
    ap.add_argument("--video-sent-map", default=None)
    ap.add_argument("--reviewer-chat-id", default=None)
    ap.add_argument("--require-files", action="store_true")
    ap.add_argument("--selftest", action="store_true")
    a = ap.parse_args()
    if a.selftest:
        sys.exit(0 if selftest(a.content, a.app) else 2)
    collector_events = None
    sent_clips = None
    video_events = None
    sent_videos = None
    if a.approval_log:
        raw_log = Path(a.approval_log).read_text(encoding="utf-8").strip()
        collector_events = (
            json.loads(raw_log)
            if raw_log.startswith("[")
            else [json.loads(ln) for ln in raw_log.splitlines() if ln.strip()]
        )
    if a.sent_map:
        raw_sent = json.loads(Path(a.sent_map).read_text(encoding="utf-8"))
        sent_clips = raw_sent.get("clips") if isinstance(raw_sent, dict) else raw_sent
    if a.video_approval_log:
        raw_vlog = Path(a.video_approval_log).read_text(encoding="utf-8").strip()
        video_events = (
            json.loads(raw_vlog)
            if raw_vlog.startswith("[")
            else [json.loads(ln) for ln in raw_vlog.splitlines() if ln.strip()]
        )
    if a.video_sent_map:
        raw_vsent = json.loads(Path(a.video_sent_map).read_text(encoding="utf-8"))
        sent_videos = raw_vsent.get("videos") if isinstance(raw_vsent, dict) else raw_vsent
    c = Checker(
        a.content,
        a.app,
        manifest_path=a.manifest,
        require_files=a.require_files,
        collector_events=collector_events,
        sent_clips=sent_clips,
        video_events=video_events,
        sent_videos=sent_videos,
        reviewer_chat_id=a.reviewer_chat_id or os.environ.get("KG_REVIEWER_CHAT_ID"),
    )
    errors = c.run()
    for e in errors[:60]:
        print("✗", e)
    n1 = sum(1 for w in c.weeks.values() if w["level"] == 1)
    n_assets = len(c.manifest.get("assets", [])) if isinstance(c.manifest, dict) else 0
    print(f"check_kg_home: weeks={len(c.weeks)} (L1 {n1}, L2 {len(c.weeks) - n1}) media_assets={n_assets} errors={len(errors)}")
    if errors:
        sys.exit(1)
    # على محتوى سليم يُختبر المدقّق نفسه: فحص لا يمسك التخريب فحص لاغٍ (exit 2).
    import contextlib
    import io
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        ok = selftest(a.content, a.app)
    if not ok:
        print(buf.getvalue())
        print("check_kg_home: SELF-TEST FAILED — the checker no longer catches a planted fault")
        sys.exit(2)
    print("KG_HOME OK")
    sys.exit(0)


if __name__ == "__main__":
    main()
