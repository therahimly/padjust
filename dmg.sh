#!/bin/bash
# Padjust.app on a disk image, next to the Applications folder. Run build.sh first. dmg.sh <out.dmg>
set -euo pipefail
OUT="$1"; cd "$(dirname "$0")"
T=$(mktemp -d); V="/Volumes/Padjust"
[ ! -e "$V" ] || { echo "A disk called Padjust is open already"; exit 1; }
for s in 1 2; do swift DMG/background.swift Lettering.swift "$T/b$s.png" $s; done
mkdir -p "$T/disk/.background"; tiffutil -cathidpicheck "$T/b1.png" "$T/b2.png" -out "$T/disk/.background/background.tiff"
ditto Padjust.app "$T/disk/Padjust.app"; ln -s /Applications "$T/disk/Applications"
hdiutil create -quiet -volname Padjust -srcfolder "$T/disk" -fs HFS+ -format UDRW "$T/rw.dmg"
hdiutil attach -quiet -noautoopen "$T/rw.dmg"
/usr/bin/python3 DMG/layout.py "$V"
sync; sleep 1
hdiutil detach -quiet "$V" || { sleep 3; hdiutil detach -quiet "$V"; }
hdiutil convert -quiet "$T/rw.dmg" -format UDZO -imagekey zlib-level=9 -ov -o "$OUT"
hdiutil verify -quiet "$OUT"; ls -l "$OUT"
