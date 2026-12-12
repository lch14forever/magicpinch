#!/bin/bash
# Builds build/MagicPinch.app. Usage: ./build.sh
set -euo pipefail
cd "$(dirname "$0")"

APP=build/MagicPinch.app
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"

swiftc -O -swift-version 5 Sources/*.swift \
    -o "$APP/Contents/MacOS/MagicPinch"

# App icon: the binary draws it (Sources/Icons.swift), then it is packed
# into an .icns at every size macOS wants.
"$APP/Contents/MacOS/MagicPinch" --render-icons build/icons
SET=build/AppIcon.iconset
rm -rf "$SET" && mkdir -p "$SET" "$APP/Contents/Resources"
for s in 16 32 128 256 512; do
    sips -z $s $s build/icons/AppIcon-1024.png --out "$SET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s * 2)) $((s * 2)) build/icons/AppIcon-1024.png --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$APP/Contents/Resources/AppIcon.icns"

# Ad-hoc signature. macOS ties the Accessibility grant to this signature, so
# after a rebuild you must remove and re-add the app under
# System Settings > Privacy & Security > Accessibility.
codesign --force --sign - "$APP"
echo "Built $APP"
