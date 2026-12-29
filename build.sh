#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
APP=Padjust.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# For Macs with Apple's chips and with Intel's.
T="${TMPDIR:-/tmp}/padjust-build"; mkdir -p "$T"
make() { swiftc -O -swift-version 5 -target "$1-apple-macos13.0" -module-cache-path "$T/mc-$1" \
  main.swift Gesture.swift Controls.swift Trackpad.swift HUD.swift NativeKeys.swift Switcher.swift Strings.swift Settings.swift Pad.swift Field.swift Matter.swift Tour.swift Workshop.swift Lettering.swift Crumble.swift Home.swift -o "$T/Padjust-$1"; }
make arm64 & A=$!; make x86_64 & B=$!; wait $A; wait $B
lipo -create "$T/Padjust-arm64" "$T/Padjust-x86_64" -output "$APP/Contents/MacOS/Padjust"
LANGS=$(sed -nE 's/^        "([A-Za-z-]+)": \[.*/<string>\1<\/string>/p' Strings.swift | tr -d '\n')
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.padjust</string>
<key>CFBundleName</key><string>Padjust</string>
<key>CFBundleExecutable</key><string>Padjust</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>$(date +%Y%m%d%H%M)</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>CFBundleIconName</key><string>AppIcon</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array>$LANGS</array>
</dict></plist>
P
cp Mac/MacBook.png Icon/Assets.car Icon/AppIcon.icns "$APP/Contents/Resources/"      # made by icon.sh
codesign --force --sign - "$APP"
echo "OK: $APP"
