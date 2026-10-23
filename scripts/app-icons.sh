#!/bin/bash
# Erzeugt die vier App-Icons (A–D aus design/hawara/AppIcons.dc.html) als Resources/AppIcon-<A–D>.icns
# und eine Vorschau in docs/screenshots/. Übersetzt dazu scripts/app-icons.swift zusammen mit dem Sprite-Kern.
#   scripts/app-icons.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$ROOT/.work/app-icons"
mkdir -p "$WORK"
swiftc -O -parse-as-library -o "$WORK/app-icons" "$ROOT/scripts/app-icons.swift" "$ROOT/Sources/KarteCore/HawaraSprite.swift"
"$WORK/app-icons" "$ROOT/Resources" "$WORK" "${PREVIEW:-$ROOT/docs/screenshots/16-app-icons.png}"
