#!/bin/bash
# Installs the latest release of Padjust, or updates it.
#   curl -fsSL https://raw.githubusercontent.com/therahimly/padjust/main/install.sh | bash
# It downloads the disk image, checks it, copies Padjust.app to Applications and opens it.
# It needs no password and changes no security settings. --no-open: only install.
set -euo pipefail

fail() { echo "Padjust: $1" >&2; exit 1; }

# Everything is in here, so that a download that breaks off half way runs nothing.
main() {
  local from="${PADJUST_FROM:-https://github.com/therahimly/padjust/releases/latest/download}"
  local to="${PADJUST_TO:-/Applications}" open=1
  [ "${1:-}" = "--no-open" ] && open=0

  [ "$(uname)" = Darwin ] || fail "this is a Mac app."
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 13 ] || fail "macOS 13 or later is needed."
  [ -w "$to" ] || { to="$HOME/Applications"; mkdir -p "$to"; }

  tmp=$(mktemp -d "${TMPDIR:-/tmp}/padjust.XXXXXX")
  trap 'hdiutil detach -quiet "$tmp/disk" 2>/dev/null || true; rm -rf "$tmp"' EXIT

  echo "Downloading Padjust..."
  curl -fsSL "$from/Padjust.dmg" -o "$tmp/Padjust.dmg" || fail "the download did not work."
  curl -fsSL "$from/Padjust.dmg.sha256" -o "$tmp/Padjust.dmg.sha256" || fail "the checksum could not be downloaded."
  (cd "$tmp" && shasum -a 256 -c Padjust.dmg.sha256 >/dev/null 2>&1) || fail "the download is damaged. Nothing was installed."

  mkdir "$tmp/disk"
  hdiutil attach -quiet -nobrowse -readonly -mountpoint "$tmp/disk" "$tmp/Padjust.dmg" || fail "the disk image could not be opened."
  ditto "$tmp/disk/Padjust.app" "$to/.Padjust-new.app"
  codesign --verify --deep --strict "$to/.Padjust-new.app" 2>/dev/null || { rm -rf "$to/.Padjust-new.app"; fail "the app is damaged. Nothing was installed."; }

  pkill -f "^$to/Padjust.app/Contents/MacOS/Padjust" 2>/dev/null || true
  [ ! -e "$to/Padjust.app" ] || mv "$to/Padjust.app" "$tmp/old.app"
  mv "$to/.Padjust-new.app" "$to/Padjust.app"

  echo "Installed: $to/Padjust.app"
  if [ "$open" = 1 ]; then open "$to/Padjust.app"; fi
  echo "To quit apps by pulling them down, turn on Settings > Pull down to quit."
}

main "$@"
