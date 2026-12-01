#!/usr/bin/env python3
"""Build 16:9 Blender 3D Paper-Cut stage long-form VODs for KG at Home parent podcasts (VD41-VD42)."""
from __future__ import annotations

import argparse
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
from typing import Any

from PIL import Image
import qrcode
from qrcode.constants import ERROR_CORRECT_M

ROOT = Path(__file__).resolve().parents[2]
BASE_GO_URL = "https://tg-api.alsaba.cloud/go"

VOD_SPECS: list[dict[str, Any]] = [
    {
        "slug": "kg_parent_podcast_ar_16x9",
        "lang": "ar",
        "ref": "VD41",
        "audio_rel": "launch/kg_home_ultra_pack/nlm/kg_parent_podcast_ar.m4a",
        "transcript_rel": "launch/kg_home_ultra_pack/nlm/kg_parent_podcast_ar_raw.m4a.txt",
        "out_rel": "launch/kg_home_ultra_pack/vod/kg_parent_podcast_ar_16x9.mp4",
        "badge": "بودكاست الأهل • روضة البيت — من المربّي",
        "title": "تأسيس سن&nbsp;٤–٦ <span class=\"gold\" style=\"white-space:nowrap\">بدون شاشة للطفل</span>",
        "sub": "حوار تطبيقي للأم والأب حول منهج ٧٢ أسبوعًا في ٢٦ دقيقة يوميًا: قرآن بقراء حقيقيين، حروف وأوراق طباعة.",
        "bullets": (
            "١ · الهاتف بيد الأهل دائمًا والطفل يتعلّم بالحوار والورق",
            "٢ · مرونة «اليوم المضغوط» لأوقات العمل والانشغال",
            "٣ · أوراق تتبّع وتلوين + أيقونة «روضة البيت» مجانًا لوجه الله",
        ),
        "qr_title": "افتح «روضة البيت» على أندرويد",
        "qr_sub": "برنامج منزلي غير رسمي • مجاني بالكامل بلا إعلانات ولا اشتراكات",
    },
    {
        "slug": "kg_parent_podcast_en_16x9",
        "lang": "en",
        "ref": "VD42",
        "audio_rel": "launch/kg_home_ultra_pack/nlm/kg_parent_podcast_en.m4a",
        "transcript_rel": "launch/kg_home_ultra_pack/nlm/kg_parent_podcast_en_raw.m4a.txt",
        "out_rel": "launch/kg_home_ultra_pack/vod/kg_parent_podcast_en_16x9.mp4",
        "badge": "Parent Podcast • KG at Home by Al-Morabbi",
        "title": "Screen-Free Home Routine <span class=\"gold\" style=\"white-space:nowrap\">(Ages 4–6)</span>",
        "sub": "A calm walkthrough of the 72-week home path—Quran listen-and-repeat, Arabic phonics, and printable sheets.",
        "bullets": (
            "1 · Phone stays with parents—children stay screen-free",
            "2 · 26–34 min a day + 3-block Compact Day for busy weeks",
            "3 · Printable worksheets & 1-tap shortcut, 100% free forever",
        ),
        "qr_title": "Open KG at Home on Android",
        "qr_sub": "Unofficial home companion • Free forever • Zero ads & no subscriptions",
    },
]


def _chrome_bin() -> str:
    for name in ("google-chrome", "chromium", "chromium-browser"):
        p = shutil.which(name)
        if p:
            return p
    raise RuntimeError("google-chrome / chromium not found")


def _qr_svg(url: str) -> str:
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


def _font_faces(fonts_dir: Path) -> str:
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


def build_wide_overlay_html(spec: dict[str, Any], fonts_dir: Path, logo_path: Path) -> str:
    lang = spec["lang"]
    dir_attr = "rtl" if lang == "ar" else "ltr"
    url = f"{BASE_GO_URL}?ref={spec['ref']}{ '&lang=en' if lang == 'en' else '' }&dest=kg_home&utm_content={spec['slug']}"
    qr = _qr_svg(url)
    logo_uri = logo_path.resolve().as_uri() if logo_path.is_file() else ""
    logo_img = f'<img src="{logo_uri}" alt="">' if logo_uri else ""
    bullets_html = "".join(f"<li>{b}</li>" for b in spec["bullets"])
    return f"""<!DOCTYPE html>
<html lang="{lang}" dir="{dir_attr}">
<head><meta charset="utf-8"><style>
{_font_faces(fonts_dir)}
* {{ box-sizing: border-box; margin: 0; padding: 0; }}
html, body {{
  width: 1920px; height: 1080px; overflow: hidden;
  font-family: 'Cairo', 'Tajawal', sans-serif;
  background: transparent !important; color: #FBF1DE;
}}
.stage {{ position: relative; width: 1920px; height: 1080px; background: transparent; }}
/* Leave x=0..855 open for Noor, the book, lantern & plant; keep x=1735..1920 open for minaret. */
.panel {{
  position: absolute; left: 856px; top: 68px; width: 852px; bottom: 68px;
  padding: 36px 38px; border-radius: 32px;
  background: rgba(6, 53, 46, 0.90);
  border: 2px solid rgba(247, 197, 72, 0.65);
  box-shadow: 0 24px 60px rgba(0,0,0,0.42);
  display: flex; flex-direction: column; justify-content: space-between;
}}
.badge {{
  display: inline-flex; align-items: center; gap: 12px; align-self: flex-start;
  padding: 8px 20px; border-radius: 999px;
  background: rgba(15, 107, 92, 0.92); border: 1.5px solid rgba(247, 197, 72, 0.72);
  font-size: 22px; font-weight: 700; color: #FCE297;
}}
.badge img {{ width: 34px; height: 34px; border-radius: 50%; }}
h1 {{
  font-size: 46px; font-weight: 900; line-height: 1.28; color: #FBF1DE; margin: 12px 0 10px;
}}
h1 .gold {{ color: #F7C548; }}
.sub {{ font-size: 24px; font-weight: 600; line-height: 1.48; color: #EADBC0; }}
.bullets {{
  list-style: none; display: flex; flex-direction: column; gap: 12px;
  background: rgba(251, 241, 222, 0.08); border-radius: 22px; padding: 20px 24px;
  border: 1px solid rgba(251, 241, 222, 0.16);
}}
.bullets li {{ font-size: 23px; font-weight: 700; color: #FBF1DE; line-height: 1.4; }}
.footer {{
  display: flex; align-items: center; gap: 22px;
  padding: 18px 22px; border-radius: 24px;
  background: rgba(4, 38, 33, 0.94); border: 2px solid #F7C548;
}}
.qr-card {{
  width: 146px; height: 146px; flex: 0 0 146px; padding: 9px;
  border-radius: 16px; background: #FBF1DE; border: 3px solid #F7C548;
}}
.qr-card svg {{ width: 100%; height: 100%; display: block; }}
.qr-t {{ font-size: 28px; font-weight: 900; color: #F7C548; margin-bottom: 6px; }}
.qr-s {{ font-size: 20px; font-weight: 600; line-height: 1.4; color: #FBF1DE; }}
</style></head>
<body>
<div class="stage">
  <div class="panel">
    <div>
      <div class="badge">{logo_img}<span>{spec['badge']}</span></div>
      <h1>{spec['title']}</h1>
      <div class="sub">{spec['sub']}</div>
    </div>
    <ul class="bullets">{bullets_html}</ul>
    <div class="footer">
      <div class="qr-card">{qr}</div>
      <div>
        <div class="qr-t">{spec['qr_title']}</div>
        <div class="qr-s">{spec['qr_sub']} • <b>{spec['ref']}</b></div>
      </div>
    </div>
  </div>
</div>
</body></html>"""


def render_overlay_and_preview(
    spec: dict[str, Any],
    *,
    bg_video: Path,
    fonts_dir: Path,
    logo_path: Path,
    overlay_png: Path,
    preview_png: Path,
) -> None:
    overlay_png.parent.mkdir(parents=True, exist_ok=True)
    preview_png.parent.mkdir(parents=True, exist_ok=True)
    browser = _chrome_bin()
    with tempfile.TemporaryDirectory() as tmp:
        html_file = Path(tmp) / "vod.html"
        html_file.write_text(build_wide_overlay_html(spec, fonts_dir, logo_path), encoding="utf-8")
        subprocess.run(
            [
                browser,
                "--headless=new",
                "--no-sandbox",
                "--disable-gpu",
                "--hide-scrollbars",
                "--force-device-scale-factor=1",
                "--window-size=1920,1080",
                "--allow-file-access-from-files",
                "--default-background-color=00000000",
                "--virtual-time-budget=3000",
                f"--screenshot={overlay_png}",
                html_file.as_uri(),
            ],
            check=True,
            capture_output=True,
        )
    im = Image.open(overlay_png)
    if im.mode != "RGBA" or im.getpixel((420, 420))[3] > 20:
        raise RuntimeError(f"Left Blender stage area must stay transparent in {overlay_png}")
    subprocess.run(
        [
            "ffmpeg", "-v", "error", "-y",
            "-i", str(bg_video), "-i", str(overlay_png),
            "-filter_complex", "[0:v][1:v]overlay=0:0:format=auto",
            "-frames:v", "1", str(preview_png),
        ],
        check=True,
    )


def audit_transcript(path: Path) -> None:
    if not path.is_file():
        return
    txt = path.read_text(encoding="utf-8").lower()
    blocked = [t.strip().lower() for t in os.environ.get("ALMORABBI_BLOCKED_NAMES", "").split(",") if t.strip()]
    for term in blocked:
        if term in txt:
            raise ValueError(f"Transcript {path.name} contains blocked personal term")


def _sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def encode_vod(
    *,
    bg_video: Path,
    overlay_png: Path,
    audio_path: Path,
    out_mp4: Path,
    remote_host: str | None = None,
) -> dict[str, Any]:
    out_mp4.parent.mkdir(parents=True, exist_ok=True)
    dur = float(
        subprocess.check_output(
            ["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(audio_path)],
            text=True,
        ).strip()
    )
    if not remote_host:
        subprocess.run(
            [
                "ffmpeg", "-v", "error", "-y",
                "-stream_loop", "-1", "-i", str(bg_video),
                "-i", str(overlay_png),
                "-i", str(audio_path),
                "-filter_complex", "[0:v][1:v]overlay=0:0:format=auto,format=yuv420p[vout]",
                "-map", "[vout]", "-map", "2:a",
                "-t", f"{dur:.3f}",
                "-c:v", "libx264", "-preset", "veryfast", "-crf", "22", "-r", "24", "-g", "48",
                "-c:a", "aac", "-b:a", "160k", "-movflags", "+faststart",
                str(out_mp4),
            ],
            check=True,
        )
    else:
        rdir = f"/tmp/almo_vod_{out_mp4.stem}"
        subprocess.run(["ssh", "-o", "BatchMode=yes", remote_host, f"mkdir -p {rdir}"], check=True)
        subprocess.run(
            ["scp", "-q", str(bg_video), str(overlay_png), str(audio_path), f"{remote_host}:{rdir}/"],
            check=True,
        )
        remote_cmd = (
            f"nice -n 19 ffmpeg -v error -y "
            f"-stream_loop -1 -i {rdir}/{bg_video.name} "
            f"-i {rdir}/{overlay_png.name} "
            f"-i {rdir}/{audio_path.name} "
            f"-filter_complex '[0:v][1:v]overlay=0:0:format=auto,format=yuv420p[vout]' "
            f"-map '[vout]' -map '2:a' -t {dur:.3f} "
            f"-c:v libx264 -preset veryfast -crf 22 -r 24 -g 48 "
            f"-c:a aac -b:a 160k -movflags +faststart {rdir}/{out_mp4.name} && "
            f"sha256sum {rdir}/{out_mp4.name}"
        )
        remote_hash_line = subprocess.check_output(
            ["ssh", "-o", "BatchMode=yes", remote_host, remote_cmd],
            text=True,
        ).strip().splitlines()[-1]
        expected_sha = remote_hash_line.split()[0]
        subprocess.run(["scp", "-q", f"{remote_host}:{rdir}/{out_mp4.name}", str(out_mp4)], check=True)
        actual_sha = _sha256_file(out_mp4)
        if actual_sha != expected_sha:
            raise RuntimeError(f"Checksum mismatch after scp from {remote_host}: {actual_sha} != {expected_sha}")
        subprocess.run(["ssh", "-o", "BatchMode=yes", remote_host, f"rm -rf {rdir}"], check=False)

    return {
        "file": str(out_mp4),
        "duration": dur,
        "bytes": out_mp4.stat().st_size,
        "sha256": _sha256_file(out_mp4),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Build 16:9 Blender 3D podcast VODs")
    parser.add_argument("--media-root", type=Path, default=ROOT / "scratch")
    parser.add_argument("--remote-host", default="", help="Optional SSH host (e.g. tg-home) for nice -n 19 ffmpeg encode")
    parser.add_argument("--only-preview", action="store_true")
    args = parser.parse_args()

    bg_video = args.media_root / "blender_asset_library" / "v2" / "renders" / "loop_wide_16x9.mp4"
    if not bg_video.is_file():
        raise FileNotFoundError(f"Missing 16:9 Blender loop video: {bg_video}")

    fonts_dir = ROOT / "mobile" / "assets" / "google_fonts"
    logo_path = ROOT / "remotion-reels" / "public" / "noor" / "app_logo_round.png"
    vod_dir = args.media_root / "launch" / "kg_home_ultra_pack" / "vod"

    for spec in VOD_SPECS:
        audit_transcript(args.media_root / spec["transcript_rel"])
        overlay_png = vod_dir / f"{spec['slug']}_overlay.png"
        preview_png = vod_dir / f"{spec['slug']}_preview.png"
        render_overlay_and_preview(
            spec,
            bg_video=bg_video,
            fonts_dir=fonts_dir,
            logo_path=logo_path,
            overlay_png=overlay_png,
            preview_png=preview_png,
        )
        print(f"OK VOD preview: {preview_png}")
        if not args.only_preview:
            info = encode_vod(
                bg_video=bg_video,
                overlay_png=overlay_png,
                audio_path=args.media_root / spec["audio_rel"],
                out_mp4=args.media_root / spec["out_rel"],
                remote_host=args.remote_host or None,
            )
            print(f"OK VOD encoded: {info}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
