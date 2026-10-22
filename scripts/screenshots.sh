#!/bin/bash
# Erzeugt Screenshots aller Demo-Zustände nach docs/screenshots/ (aus dem eigenen Fenster,
# ohne Bildschirmaufnahme-Recht). Die Karte erscheint dabei kurz auf dem Bildschirm.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/ClaudeKarte.app/Contents/MacOS/ClaudeKarte"
OUT="${1:-$ROOT/docs/screenshots}"
PORT="${PORT:-53298}"
[[ -x "$APP" ]] || "$ROOT/scripts/build.sh"
rm -rf "$OUT"
mkdir -p "$ROOT/.work/home"
CLAUDEKARTE_HOME="$ROOT/.work/home" "$APP" --port "$PORT" --no-hotkey --screenshots "$OUT" &
PID=$!
for _ in $(seq 1 90); do
    kill -0 "$PID" 2>/dev/null || break
    sleep 1
done
if kill -0 "$PID" 2>/dev/null; then
    kill "$PID"
    echo "Zeitüberschreitung beim Erzeugen der Screenshots" >&2
    exit 1
fi
wait "$PID"
cat "$OUT/bericht.txt"
