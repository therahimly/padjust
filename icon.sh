#!/bin/bash
# Turns AppIcon.icon into the files the app carries; only needed after changing the icon.
set -euo pipefail
cd "$(dirname "$0")"; mkdir -p Icon
xcrun actool AppIcon.icon --compile Icon --platform macosx --minimum-deployment-target 13.0 --app-icon AppIcon \
  --output-partial-info-plist Icon/partial.plist --errors --warnings
rm -f Icon/partial.plist; ls -l Icon
