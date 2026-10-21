#!/bin/bash
# Trägt die ClaudeKarte-Hooks in ~/.claude/settings.json ein.
# Ohne --apply nur Vorschau (Trockenlauf). Mit --apply: Sicherung, Rückfrage, Schreiben.
# Kopiert NICHTS nach /Applications und legt kein Anmeldeobjekt an (siehe README.md).
set -euo pipefail
exec /usr/bin/env python3 -I "$(cd "$(dirname "$0")" && pwd)/settings_tool.py" install "$@"
