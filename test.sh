#!/bin/bash
# Gesture scenarios; no trackpad needed.
set -euo pipefail
cd "$(dirname "$0")"; B="${TMPDIR:-/tmp}/padjust-tests"; mkdir -p "$B"
swiftc -swift-version 5 -module-cache-path "$B/mc" Tests/main.swift Gesture.swift Strings.swift -o "$B/t" && "$B/t"
