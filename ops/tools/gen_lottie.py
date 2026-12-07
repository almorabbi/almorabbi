#!/usr/bin/env python3
"""
gen_lottie — generate lightweight «ورق مقصوص» Lottie celebration animations.

Outputs open JSON files (Lottie v5.5.2 format) rendered with the `lottie`
Flutter package. All motion uses the official «ورق مقصوص — نور والقناديل»
palette (assets/svg/STYLE.md):
  - paper emerald #0F6B5C (primary cardstock)
  - lantern gold  #F7C548 (warm light)
  - warm coral    #F4A492 (horizon sky)
  - sprout green  #7ED3A6 (growth accent)
  - paper ivory   #FBF1DE (warm Canson sheet)

Generated files are intentionally simple (small JSONs) and cover the celebration
surfaces:
  - celebration_stars: gentle paper-cut stars and sparkles.
  - success_check: an ivory checkmark drawn over an emerald paper disc.

Usage:
  python3 ops/tools/gen_lottie.py           # write the JSON files
  python3 ops/tools/gen_lottie.py --check   # verify committed JSONs match
"""
from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "mobile" / "assets" / "animations"


def _hex_to_normalized(hex_color: str) -> list[float]:
    h = hex_color.lstrip("#")
    return [round(int(h[i:i + 2], 16) / 255.0, 4) for i in (0, 2, 4)] + [1.0]


BRAND: dict[str, list[float]] = {
    "emerald": _hex_to_normalized("#0F6B5C"),
    "gold": _hex_to_normalized("#F7C548"),
    "coral": _hex_to_normalized("#F4A492"),
    "sprout": _hex_to_normalized("#7ED3A6"),
    "ivory": _hex_to_normalized("#FBF1DE"),
}


def _layer(shapes: list[dict[str, Any]], name: str) -> dict[str, Any]:
    return {
        "ddd": 0,
        "ind": 1,
        "ty": 4,
        "nm": name,
        "sr": 1,
        "ks": {
            "o": {"a": 0, "k": 100},
            "r": {"a": 0, "k": 0},
            "p": {"a": 0, "k": [0, 0, 0]},
            "a": {"a": 0, "k": [0, 0, 0]},
            "s": {"a": 0, "k": [100, 100, 100]},
        },
        "shapes": shapes,
        "ip": 0,
        "op": 90,
        "st": 0,
    }


def _star_shape(
    x: float,
    y: float,
    radius: float,
    color_key: str,
    start_frame: int,
    end_frame: int,
    rotation_speed: float,
) -> dict[str, Any]:
    points = []
    for i in range(8):
        angle = math.pi / 2 + i * math.pi / 4
        r = radius if i % 2 == 0 else radius * 0.42
        points.append([round(x + r * math.cos(angle), 2), round(y + r * math.sin(angle), 2)])

    return {
        "ty": "gr",
        "nm": f"star_{x}_{y}",
        "it": [
            {
                "ty": "sh",
                "ks": {
                    "a": 0,
                    "k": {
                        "i": [[0, 0]] * len(points),
                        "o": [[0, 0]] * len(points),
                        "v": points,
                        "c": True,
                    },
                },
            },
            {
                "ty": "fl",
                "c": {"a": 0, "k": BRAND[color_key]},
                "o": {"a": 1, "k": [
                    {"i": {"x": [0.833], "y": [0.833]}, "o": {"x": [0.167], "y": [0.167]}, "t": start_frame, "s": [0]},
                    {"i": {"x": [0.833], "y": [0.833]}, "o": {"x": [0.167], "y": [0.167]}, "t": start_frame + 10, "s": [100]},
                    {"i": {"x": [0.833], "y": [0.833]}, "o": {"x": [0.167], "y": [0.167]}, "t": end_frame - 10, "s": [100]},
                    {"t": end_frame, "s": [0]},
                ]},
            },
            {
                "ty": "tr",
                "p": {"a": 0, "k": [0, 0]},
                "a": {"a": 0, "k": [x, y]},
                "s": {"a": 1, "k": [
                    {"i": {"x": [0.667, 0.667], "y": [1, 1]}, "o": {"x": [0.333, 0.333], "y": [0, 0]}, "t": start_frame, "s": [0, 0]},
                    {"i": {"x": [0.667, 0.667], "y": [1, 1]}, "o": {"x": [0.333, 0.333], "y": [0, 0]}, "t": start_frame + 15, "s": [100, 100]},
                    {"t": end_frame, "s": [120 + int(rotation_speed * 10), 120 + int(rotation_speed * 10)]},
                ]},
                "r": {"a": 1, "k": [
                    {"t": start_frame, "s": [0]},
                    {"t": end_frame, "s": [rotation_speed * 90]},
                ]},
                "o": {"a": 0, "k": 0},
            },
        ],
    }


def build_celebration_stars() -> dict[str, Any]:
    width, height = 360, 360
    frames = 90
    stars: list[dict[str, Any]] = []

    specs = [
        (180, 80, 18, "gold", 0, 70, 1.2),
        (120, 140, 12, "ivory", 5, 75, -0.8),
        (240, 130, 14, "coral", 8, 80, 1.0),
        (80, 210, 10, "sprout", 12, 70, -1.1),
        (280, 200, 16, "gold", 15, 85, 0.9),
        (150, 260, 11, "emerald", 18, 78, -0.7),
        (210, 280, 13, "ivory", 22, 82, 1.3),
        (300, 110, 9, "coral", 25, 72, -0.9),
        (60, 120, 10, "sprout", 28, 76, 1.0),
        (180, 180, 20, "gold", 32, 90, 0.6),
        (100, 300, 8, "emerald", 36, 80, -1.2),
        (250, 300, 9, "coral", 40, 84, 1.1),
    ]

    for x, y, r, c, sf, ef, rs in specs:
        stars.append(_star_shape(x, y, r, c, sf, ef, rs))

    return {
        "v": "5.5.2",
        "fr": 30,
        "ip": 0,
        "op": frames,
        "w": width,
        "h": height,
        "nm": "celebration_stars",
        "ddd": 0,
        "assets": [],
        "layers": [_layer(stars, "celebration_stars")],
    }


def build_success_check() -> dict[str, Any]:
    width, height = 240, 240
    frames = 60

    circle = {
        "ty": "gr",
        "it": [
            {
                "ty": "el",
                "d": 1,
                "s": {"a": 0, "k": [200, 200]},
                "p": {"a": 0, "k": [0, 0]},
            },
            {
                "ty": "fl",
                "c": {"a": 0, "k": BRAND["emerald"]},
                "o": {"a": 0, "k": 100},
            },
            {
                "ty": "tr",
                "p": {"a": 0, "k": [120, 120]},
                "a": {"a": 0, "k": [0, 0]},
                "s": {"a": 1, "k": [
                    {"t": 0, "s": [0, 0]},
                    {"i": {"x": [0.667, 0.667], "y": [1, 1]}, "o": {"x": [0.333, 0.333], "y": [0, 0]}, "t": 15, "s": [100, 100]},
                    {"t": 60, "s": [100, 100]},
                ]},
                "r": {"a": 0, "k": 0},
                "o": {"a": 0, "k": 0},
            },
        ],
    }

    check_points = [[45, 125], [95, 175], [180, 75]]
    check = {
        "ty": "gr",
        "it": [
            {
                "ty": "sh",
                "ks": {
                    "a": 0,
                    "k": {
                        "i": [[0, 0], [0, 0], [0, 0]],
                        "o": [[0, 0], [0, 0], [0, 0]],
                        "v": check_points,
                        "c": False,
                    },
                },
            },
            {
                "ty": "st",
                "c": {"a": 0, "k": BRAND["ivory"]},
                "o": {"a": 0, "k": 100},
                "w": {"a": 0, "k": 18},
                "lc": 2,
                "lj": 2,
            },
            {
                "ty": "tr",
                "p": {"a": 0, "k": [0, 0]},
                "a": {"a": 0, "k": [0, 0]},
                "s": {"a": 0, "k": [100, 100]},
                "r": {"a": 0, "k": 0},
                "o": {"a": 0, "k": 0},
            },
            {
                "ty": "tm",
                "s": {"a": 1, "k": [
                    {"t": 10, "s": [0]},
                    {"i": {"x": [0.833], "y": [0.833]}, "o": {"x": [0.167], "y": [0.167]}, "t": 10, "s": [0]},
                    {"t": 35, "s": [0]},
                    {"t": 55, "s": [100]},
                ]},
                "e": {"a": 0, "k": 100},
                "o": {"a": 0, "k": 0},
                "m": 1,
            },
        ],
    }

    return {
        "v": "5.5.2",
        "fr": 30,
        "ip": 0,
        "op": frames,
        "w": width,
        "h": height,
        "nm": "success_check",
        "ddd": 0,
        "assets": [],
        "layers": [_layer([circle, check], "success_check")],
    }


def _all_animations() -> dict[str, dict[str, Any]]:
    return {
        "celebration_stars": build_celebration_stars(),
        "success_check": build_success_check(),
    }


def generate() -> int:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    for name, data in _all_animations().items():
        out = OUT_DIR / f"{name}.json"
        out.write_text(json.dumps(data, separators=(",", ":")), encoding="utf-8")
        print(f"✅ {out.name} ({out.stat().st_size // 1024} KB)")
    print(f"\n💾 saved to {OUT_DIR.relative_to(ROOT)}")
    return 0


def check() -> int:
    problems: list[str] = []
    for name, data in _all_animations().items():
        expected = json.dumps(data, separators=(",", ":"))
        path = OUT_DIR / f"{name}.json"
        if not path.exists():
            problems.append(f"{name}.json: missing ({path})")
            continue
        actual = path.read_text(encoding="utf-8")
        if actual != expected:
            problems.append(f"{name}.json: differs from gen_lottie.py recipe")
        print(f"{name}.json: {len(actual)} B")
    for p in problems:
        print(f"FAIL {p}", file=sys.stderr)
    return 1 if problems else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument(
        "--check",
        action="store_true",
        help="verify committed Lottie JSONs match gen_lottie.py",
    )
    args = ap.parse_args()
    return check() if args.check else generate()


if __name__ == "__main__":
    sys.exit(main())
