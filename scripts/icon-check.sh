#!/bin/bash
# Prüft die App-Icons: Inhalt der .icns (alle Größen bis 1024), je ICON=A…D ein Build mit gültiger Signatur
# und dem Icon, das macOS für das Bundle zeigt, und ob NSWorkspace.setIcon die Signatur bricht (an einer Kopie).
# Am Ende ist build/ClaudeKarte.app wieder mit Icon A gebaut.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
WORK="$ROOT/.work/icon-check"
rm -rf "$WORK"; mkdir -p "$WORK"
swiftc -o "$WORK/icon-probe" scripts/icon-probe.swift || exit 1
fail=0

echo "== Inhalt der .icns (iconutil -c iconset)"
for k in A B C D; do
    iconutil -c iconset Resources/AppIcon-$k.icns -o "$WORK/AppIcon-$k.iconset" || fail=1
    echo "AppIcon-$k.icns: $(ls "$WORK/AppIcon-$k.iconset" | while read f; do sips -g pixelWidth "$WORK/AppIcon-$k.iconset/$f" | awk -v f="$f" '/pixelWidth/ {printf "%s=%s ", f, $2}'; done)"
done

echo; echo "== Build je Icon"
for k in A B C D; do
    ICON=$k scripts/build.sh > "$WORK/build-$k.log" 2>&1 || { echo "Build $k fehlgeschlagen"; fail=1; continue; }
    plist=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIconFile" build/ClaudeKarte.app/Contents/Info.plist)
    sig=$(codesign --verify --deep --strict build/ClaudeKarte.app 2>&1 && echo gültig)
    "$WORK/icon-probe" icon "$ROOT/build/ClaudeKarte.app" "$WORK/finder-$k.png" > /dev/null
    echo "ICON=$k: CFBundleIconFile=$plist, Signatur: $sig, Icons im Bundle: $(ls build/ClaudeKarte.app/Contents/Resources | tr '\n' ' ')"
    [[ "$plist" == "AppIcon-$k" && "$sig" == "gültig" ]] || fail=1
done
ICON=X scripts/build.sh > /dev/null 2>&1; echo "ICON=X: Exit-Code $? (erwartet 2)"

echo; echo "== NSWorkspace.setIcon an einer Kopie"
ICON=A scripts/build.sh > "$WORK/build-final.log" 2>&1 || fail=1
cp -R build/ClaudeKarte.app "$WORK/Kopie.app"
codesign --verify --deep --strict "$WORK/Kopie.app" 2>&1 && echo "vorher: Signatur gültig"
"$WORK/icon-probe" seticon "$WORK/Kopie.app"
echo "danach im Bundle: $(ls -A "$WORK/Kopie.app" | tr '\n' ' ')· Attribute: $(xattr "$WORK/Kopie.app" | tr '\n' ' ')"
if codesign --verify --deep --strict "$WORK/Kopie.app" 2>&1; then
    echo "ERGEBNIS: setIcon lässt die Signatur gültig"
else
    echo "ERGEBNIS: setIcon bricht die Signatur → Wahl über ICON=A…D scripts/build.sh, im Menü nur der Hinweis"
fi
echo; echo "build/ClaudeKarte.app wieder mit Icon $(/usr/libexec/PlistBuddy -c "Print :CFBundleIconFile" build/ClaudeKarte.app/Contents/Info.plist)"
exit $fail
