#!/bin/bash
# Baut ClaudeKarte und legt build/ClaudeKarte.app an (nichts wird installiert).
#
# Bevorzugt xcodebuild. Fehlt die einmalige Xcode-Einrichtung
# (`sudo xcodebuild -runFirstLaunch`), wird mit `swift build` gebaut,
# der den gleichen Compiler aus Xcode benutzt.
#
#   scripts/build.sh            # Release
#   CONFIG=debug scripts/build.sh
#   BUILDER=xcodebuild scripts/build.sh   # xcodebuild erzwingen
#   ICON=C scripts/build.sh               # App-Icon A–D (Standard A, siehe Resources/AppIcon-*.icns)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CONFIG="${CONFIG:-release}"
BUILDER="${BUILDER:-auto}"
ICON="${ICON:-A}"
[[ "$ICON" =~ ^[ABCD]$ ]] || { echo "ICON muss A, B, C oder D sein (nicht '$ICON')." >&2; exit 2; }
APP="$ROOT/build/ClaudeKarte.app"

if [[ "$BUILDER" == "auto" ]]; then
    if xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
        BUILDER=xcodebuild
    else
        BUILDER=swift
        echo "Hinweis: xcodebuild ist nicht eingerichtet (sudo xcodebuild -runFirstLaunch fehlt), baue mit swift build." >&2
    fi
fi

if [[ "$BUILDER" == "xcodebuild" ]]; then
    XC_CONFIG="Release"; [[ "$CONFIG" == "debug" ]] && XC_CONFIG="Debug"
    xcodebuild -scheme ClaudeKarte -configuration "$XC_CONFIG" \
        -destination 'platform=macOS' -derivedDataPath "$ROOT/.build/xcode" build
    BIN="$ROOT/.build/xcode/Build/Products/$XC_CONFIG/ClaudeKarte"
else
    swift build -c "$CONFIG" --product ClaudeKarte
    BIN="$(swift build -c "$CONFIG" --show-bin-path)/ClaudeKarte"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ClaudeKarte"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
# Alle vier Icons ins Bundle (das Menü zeigt sie), gewählt wird eins über CFBundleIconFile.
# Nicht NSWorkspace.setIcon: das legt Dateien ins Bundle und bricht die Signatur.
cp "$ROOT"/Resources/AppIcon-[ABCD].icns "$APP/Contents/Resources/"
/usr/libexec/PlistBuddy -c "Set :CFBundleIconFile AppIcon-$ICON" "$APP/Contents/Info.plist"
# Küche: Anrichten mit Vorlagen ins Bundle (das Menü „Küche“ ruft es mit /usr/bin/python3 auf).
mkdir -p "$APP/Contents/Resources/kueche"
cp "$ROOT/kueche/anrichten.py" "$ROOT/kueche/codex_abgeben.py" "$ROOT/kueche/brigade.json" "$APP/Contents/Resources/kueche/"
rsync -a --exclude '__pycache__' "$ROOT/kueche/vorlagen" "$APP/Contents/Resources/kueche/"

# Lokal signieren: mit eigenem Zertifikat, falls angegeben, sonst ad hoc.
IDENTITY="${CLAUDEKARTE_SIGN_IDENTITY:--}"
codesign --force --sign "$IDENTITY" --timestamp=none "$APP" >/dev/null
echo "Fertig: $APP (gebaut mit $BUILDER, App-Icon $ICON, signiert mit '${IDENTITY}')"
