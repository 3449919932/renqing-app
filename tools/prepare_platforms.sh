#!/usr/bin/env bash
# 在源码仓库里生成/准备 iOS 与 Android 平台工程（GitHub Actions 与本地克隆后都先跑这一步）。
# 前置：已运行 flutter create --platforms=ios,android --org cn.renqing --project-name renqing_app .
set -euo pipefail
cd "$(dirname "$0")/.."

python3 - <<'PY'
from pathlib import Path

# Android：联网权限 + 应用名
p = Path('android/app/src/main/AndroidManifest.xml')
if p.exists():
    s = p.read_text(encoding='utf-8')
    if 'android.permission.INTERNET' not in s:
        s = s.replace(
            '<manifest xmlns:android="http://schemas.android.com/apk/res/android">',
            '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n    <uses-permission android:name="android.permission.INTERNET"/>',
        )
    s = s.replace('android:label="renqing_app"', 'android:label="人情簿"')
    p.write_text(s, encoding='utf-8')

# iOS：应用显示名
p = Path('ios/Runner/Info.plist')
if p.exists():
    s = p.read_text(encoding='utf-8')
    s = s.replace('<key>CFBundleDisplayName</key>\n\t<string>Renqing App</string>',
                  '<key>CFBundleDisplayName</key>\n\t<string>人情簿</string>')
    s = s.replace('<key>CFBundleName</key>\n\t<string>renqing_app</string>',
                  '<key>CFBundleName</key>\n\t<string>人情簿</string>')
    p.write_text(s, encoding='utf-8')
PY

if command -v sips >/dev/null 2>&1; then
  echo "== macOS: 用 sips 还原图标 =="
  python3 - <<'PY'
import base64, pathlib
src = pathlib.Path('tools/app_icon_256.png.b64')
pathlib.Path('tools/app_icon_256.png').write_bytes(base64.b64decode(src.read_text(encoding='ascii')))
PY
  DIR=ios/Runner/Assets.xcassets/AppIcon.appiconset
  for pair in \
    "Icon-App-20x20@1x.png:20" "Icon-App-20x20@2x.png:40" "Icon-App-20x20@3x.png:60" \
    "Icon-App-29x29@1x.png:29" "Icon-App-29x29@2x.png:58" "Icon-App-29x29@3x.png:87" \
    "Icon-App-40x40@1x.png:40" "Icon-App-40x40@2x.png:80" "Icon-App-40x40@3x.png:120" \
    "Icon-App-60x60@2x.png:120" "Icon-App-60x60@3x.png:180" \
    "Icon-App-76x76@1x.png:76" "Icon-App-76x76@2x.png:152" "Icon-App-83.5x83.5@2x.png:167" \
    "Icon-App-1024x1024@1x.png:1024"; do
    f="${pair%%:*}"; s="${pair##*:}"
    sips -z "$s" "$s" tools/app_icon_256.png --out "$DIR/$f" >/dev/null
  done
  python3 - <<'PY'
import base64, pathlib
png = base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==')
d = pathlib.Path('ios/Runner/Assets.xcassets/LaunchImage.imageset')
d.mkdir(parents=True, exist_ok=True)
for n in ('LaunchImage.png', 'LaunchImage@2x.png', 'LaunchImage@3x.png'):
    (d / n).write_bytes(png)
PY
elif python3 -c "import PIL" >/dev/null 2>&1; then
  echo "== Python Pillow: 生成图标 =="
  python3 tools/generate_icons.py
else
  echo "未找到 sips 或 Pillow，跳过图标生成（iOS 资源目录需含 PNG 图标）" >&2
fi

echo "platform files prepared"
