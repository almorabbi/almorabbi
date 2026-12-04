"""غلاف لنداء GLM النصّي (glm ask). لا يطبع المفتاح ولا يلمسه."""
from __future__ import annotations

import json
import os
import re
import subprocess
import tempfile
import time


class QuotaExhausted(RuntimeError):
    pass


class GlmError(RuntimeError):
    pass


import paths  # noqa: E402

LOG = str(paths.GLM_LOG)


def ask(prompt: str, system: str | None = None, model: str | None = None,
        max_tokens: int = 16000, think: bool = False, tag: str = "") -> str:
    with tempfile.NamedTemporaryFile("r", suffix=".txt", delete=False) as f:
        out = f.name
    cmd = ["glm", "ask", "-o", out, "--max-tokens", str(max_tokens)]
    if not think:
        cmd.append("--no-think")
    if model:
        cmd += ["-m", model]
    if system:
        cmd += ["-s", system]
    t0 = time.time()
    for wait in (0, 15, 30, 60, 120, 240):
        if wait:
            time.sleep(wait)  # 1302 = حدّ معدّل الطلبات (ليس نفاد الحصة): انتظار ثم محاولة
        r = subprocess.run(cmd, input=prompt, text=True, capture_output=True, timeout=1000)
        err = r.stderr or ""
        if r.returncode == 0 or "1302" not in err:
            break
    if r.returncode != 0:
        if "1113" in err or "quota" in err.lower():
            raise QuotaExhausted(err[-300:])
        raise GlmError(err[-400:])
    text = open(out, encoding="utf-8").read()
    os.unlink(out)
    m = re.search(r"in=(\d+) out=(\d+) stop=(\w+)", err)
    rec = {"t": round(time.time()), "tag": tag, "model": model or "default", "secs": round(time.time() - t0, 1),
           "in": int(m.group(1)) if m else None, "out": int(m.group(2)) if m else None,
           "stop": m.group(3) if m else None}
    with open(LOG, "a", encoding="utf-8") as f:
        f.write(json.dumps(rec) + "\n")
    if rec["stop"] == "max_tokens":
        os.makedirs(os.path.join(os.path.dirname(LOG), "debug"), exist_ok=True)
        open(os.path.join(os.path.dirname(LOG), "debug", f"truncated_{tag or 'x'}.txt"), "w", encoding="utf-8").write(text)
        raise GlmError("output truncated at max_tokens")
    return text


def extract_json(text: str):
    """يستخرج أول كائن/مصفوفة JSON من ردّ قد يحيط به سياج كود."""
    t = text.strip()
    m = re.search(r"```(?:json)?\s*(.*?)```", t, re.S)
    if m:
        t = m.group(1).strip()
    i = min([x for x in (t.find("{"), t.find("[")) if x >= 0], default=-1)
    if i < 0:
        raise ValueError("no JSON in reply")
    dec = json.JSONDecoder()
    obj, _ = dec.raw_decode(t[i:])
    return obj
