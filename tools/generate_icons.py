#!/usr/bin/env python3
"""从 tools/app_icon_256.png.b64 生成 iOS / Android 各尺寸图标（本机/云端 Linux 构建用，需要 Pillow）。

用法：python3 tools/generate_icons.py
注意：GitHub Actions 的 iOS 工作流不依赖本脚本，直接用 macOS 自带的 sips 从同一份 base64 图标放大生成。
"""
from pathlib import Path
import base64
import io
import json

from PIL import Image

root = Path(__file__).resolve().parent.parent
icon_b64 = (root / "tools" / "app_icon_256.png.b64").read_text(encoding="ascii")
icon = Image.open(io.BytesIO(base64.b64decode(icon_b64))).convert("RGB")

# iOS AppIcon：按 Contents.json 里的文件名和尺寸生成
appicon_dir = root / "ios" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
contents = json.loads((appicon_dir / "Contents.json").read_text(encoding="utf-8"))
seen = set()
for item in contents.get("images", []):
    fn = item.get("filename")
    if not fn or fn in seen:
        continue
    seen.add(fn)
    px = int(round(float(item["size"].split("x")[0]) * int(item["scale"].replace("x", ""))))
    icon.resize((px, px), Image.LANCZOS).save(appicon_dir / fn, optimize=True)

# Android launcher icons
sizes = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
for density, px in sizes.items():
    target = root / "android" / "app" / "src" / "main" / "res" / f"mipmap-{density}" / "ic_launcher.png"
    target.parent.mkdir(parents=True, exist_ok=True)
    icon.resize((px, px), Image.LANCZOS).save(target, optimize=True)

print("icons generated")
