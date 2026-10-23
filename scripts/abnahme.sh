#!/bin/bash
# Erzeugt die Belege für ABNAHME-HAWARA.md in docs/belege/hawara-*.txt (Ausgaben der echten Befehle).
# Die Belege von v1 und v2 (docs/belege/0*.txt, v2-*.txt) bleiben unverändert (PREFIX=v2- erzeugt sie neu).
#   scripts/abnahme.sh          # alles, inkl. Ende-zu-Ende mit claude -p (kostet Kontingent)
#   SKIP_E2E=1 scripts/abnahme.sh
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
OUT="$ROOT/docs/belege"
mkdir -p "$OUT"
P="${PREFIX:-hawara-}"
stamp() { echo "# $(date '+%Y-%m-%d %H:%M:%S') · Commit $(git rev-parse --short HEAD) · $*"; }

echo "1/8 xcodebuild (sauberer Build) …"
{
    stamp "xcodebuild -scheme ClaudeKarte -configuration Release clean build"
    xcodebuild -version
    rm -rf .build/xcode
    xcodebuild -scheme ClaudeKarte -configuration Release -destination 'platform=macOS' \
        -derivedDataPath .build/xcode clean build > .work/xcodebuild-full.log 2>&1
    echo "Exit-Code: $?"
    echo "Fehler (error:) gesamt: $(grep -c 'error:' .work/xcodebuild-full.log)"
    echo "Warnungen (warning:) gesamt: $(grep -c 'warning:' .work/xcodebuild-full.log)"
    echo "Warnungen in eigenen Dateien (Sources/, Tests/): $(grep 'warning:' .work/xcodebuild-full.log | grep -c -E '/claude-karte/(Sources|Tests)/')"
    echo "--- alle Warnungszeilen (falls vorhanden):"
    grep 'warning:' .work/xcodebuild-full.log | sort -u
    echo "--- Ende des Logs:"
    tail -3 .work/xcodebuild-full.log
} > "$OUT/${P}01-xcodebuild.txt" 2>&1

echo "2/8 Tests …"
{
    stamp "xcodebuild test -scheme ClaudeKarte-Package"
    xcodebuild test -scheme ClaudeKarte-Package -destination 'platform=macOS' -derivedDataPath .build/xcode > .work/xcodetest.log 2>&1
    echo "Exit-Code: $?"
    grep -E "^✔ Suite|^✘|Test run with|TEST (SUCCEEDED|FAILED)" .work/xcodetest.log
    echo
    stamp "python3 -m unittest discover -s Tests/scripts -v"
    python3 -W error -m unittest discover -s Tests/scripts -v 2>&1
    echo "Exit-Code: $?"
    echo
    stamp "swift test"
    swift test > .work/swifttest.log 2>&1
    echo "Exit-Code: $?"
    grep -E "^✘|Test run with" .work/swifttest.log
} > "$OUT/${P}02-tests.txt" 2>&1

echo "3/8 App bauen (build/ClaudeKarte.app) …"
scripts/build.sh > .work/build.log 2>&1 || { cat .work/build.log; exit 1; }

if [[ "${SKIP_E2E:-0}" != "1" ]]; then
    echo "4/8 Ende-zu-Ende mit claude -p …"
    {
        stamp "scripts/e2e.py"
        python3 scripts/e2e.py 2>&1
        echo "Exit-Code: $?"
    } > "$OUT/${P}03-e2e.txt" 2>&1
fi

echo "5/8 Screenshots …"
{
    stamp "scripts/screenshots.sh"
    scripts/screenshots.sh 2>&1
    echo "Exit-Code: $?"
} > "$OUT/${P}04-screenshots.txt" 2>&1

echo "6/8 Mod …"
{
    stamp "claude plugin validate mod/karte-send"
    claude --version
    claude plugin validate mod/karte-send 2>&1
    echo "Exit-Code: $?"
    echo
    stamp "claude plugin test mod/karte-send"
    claude plugin test mod/karte-send 2>&1
    echo "Exit-Code: $?"
} > "$OUT/${P}05-mod.txt" 2>&1

echo "7/8 App-Icons …"
{
    stamp "scripts/icon-check.sh"
    scripts/icon-check.sh 2>&1
    echo "Exit-Code: $?"
} > "$OUT/${P}07-icons.txt" 2>&1

echo "8/8 CPU (dauert etwa 6 Minuten) …"
{
    stamp "scripts/cpu.py (je Zustand 60 s), danach dieselbe Messung mit der installierten App zum Vergleich"
    python3 scripts/cpu.py 2>&1
    echo "Exit-Code: $?"
    if [[ -x /Applications/ClaudeKarte.app/Contents/MacOS/ClaudeKarte ]]; then
        echo
        echo "Vergleich: installierte App (/Applications, ohne Hawara)"
        APP=/Applications/ClaudeKarte.app/Contents/MacOS/ClaudeKarte PORT=53296 python3 scripts/cpu.py 2>&1
    fi
} > "$OUT/${P}08-cpu.txt" 2>&1

echo "Fertig: $OUT"
grep -h -E "Exit-Code|Test run with|ERGEBNIS|Warnungen in eigenen|pass$|fail$|Validation|^Ran |^OK" "$OUT"/${P}0*.txt
