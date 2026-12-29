#!/bin/bash
# The whole app, used by made-up fingers. drive.sh build, then drive.sh tour | odd | rest
set -euo pipefail
cd "$(dirname "$0")"
B="${TMPDIR:-/tmp}/padjust-drive"
mkdir -p "$B/shots"
if [ "${1:-}" = build ]; then
  A="$B/PadTest.app/Contents"; mkdir -p "$A/MacOS" "$A/Resources"
  swiftc -O -D DRIVE -swift-version 5 -target arm64-apple-macos13.0 -module-cache-path "$B/mc" *.swift Tests/Drive.swift -o "$A/MacOS/Padjust"
  cp Mac/MacBook.png Icon/Assets.car Icon/AppIcon.icns "$A/Resources/"
  sed -e 's/local.padjust/local.padjust.test/' Padjust.app/Contents/Info.plist > "$A/Info.plist"
  codesign --force --sign - "$B/PadTest.app"
  T="$B/Toy.app/Contents"; mkdir -p "$T/MacOS"
  cat > "$B/toy.swift" <<'S'
import AppKit
let a = NSApplication.shared; a.setActivationPolicy(.regular)
let w = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 300, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: false)
w.title = "Toy"; w.makeKeyAndOrderFront(nil)
a.activate(ignoringOtherApps: true); a.run()
S
  swiftc -swift-version 5 -module-cache-path "$B/mc" "$B/toy.swift" -o "$T/MacOS/Toy"
  cat > "$T/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>local.padjust.toy</string><key>CFBundleName</key><string>Toy</string><key>CFBundleExecutable</key><string>Toy</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>
P
  codesign --force --sign - "$B/Toy.app"
  echo built; exit
fi
echo running > "$B/state"
defaults write local.padjust.test toured -bool false; defaults write local.padjust.test loginAsked -bool true
for k in enabled top bottom; do defaults write local.padjust.test $k -bool true; done; defaults write local.padjust.test pullQuit -bool false
N="${2:-$1}"; mkdir -p "$B/shots-$N"
PLAY="$1" SHOTS="$B/shots-$N" TOY="$B/Toy.app" "$B/PadTest.app/Contents/MacOS/Padjust" "${@:3}" > "$B/$N.log" 2>&1 || true
echo done > "$B/state"
