#!/bin/bash
# drive.sh, and at the same time what its main thread is doing
(sleep 1; sample Padjust 28 5 -file "${TMPDIR:-/tmp}/padjust-drive/sample.txt" >/dev/null 2>&1) &
bash "$(dirname "$0")/drive.sh" "$@"; wait
