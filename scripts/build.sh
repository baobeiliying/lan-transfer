#!/bin/bash
# 编译并打包成“局域快传.app”。要在 Mac 上运行，装有 Xcode 或命令行开发者工具。
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP="dist/局域快传.app"
rm -rf dist && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/zh-Hans.lproj"
cp "$(swift build -c release --show-bin-path)/LanTransfer" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
printf 'CFBundleDisplayName = "局域快传";\n' > "$APP/Contents/Resources/zh-Hans.lproj/InfoPlist.strings"
SET="$(mktemp -d)/AppIcon.iconset" && mkdir "$SET"
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/icon.png --out "$SET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) Resources/icon.png --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP"
codesign --verify --strict --verbose=2 "$APP"
ditto -c -k --keepParent "$APP" dist/lan-transfer.zip
